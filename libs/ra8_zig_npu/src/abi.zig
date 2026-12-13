//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI migration shim for `ra8_zig_npu` (RA8FW-1616). Exposes zero-alloc,
//! caller-owned static handles so `npu_infer` and `translate_eval*` targets
//! can cut over from TFLite-Micro / FlatBuffers / gemmlowp / ruy /
//! `ra8_ethosu_kernel` without C++ runtime dependencies.

const std = @import("std");
const npu = @import("ra8_zig_npu");

pub const Status = enum(i32) {
    ok = 0,
    invalid_arg = -1,
    parse_error = -2,
    arena_too_small = -3,
    unregistered_op = -4,
    unsupported_op = -5,
    npu_not_configured = -6,
    hw_fault = -7,
    invalid_stream = -8,
};

pub const CJob = extern struct {
    cmd_stream: [*]const u8,
    cmd_stream_bytes: u32,
    region_count: u8,
    _pad: [3]u8 = .{ 0, 0, 0 },
    region_base: [8]u64,
};

pub const CDispatchFn = *const fn (user_ctx: ?*anyopaque, job: *const CJob) callconv(.c) i32;

/// Caller-owned opaque storage for one `Interpreter` instance (zero malloc).
pub const Context = extern struct {
    initialized: u8 = 0,
    _pad: [7]u8 = .{ 0, 0, 0, 0, 0, 0, 0 },
    storage: [storage_bytes]u8 align(16) = undefined,

    pub const storage_bytes: usize = 3072;
};

comptime {
    if (@sizeOf(npu.runner.Interpreter) > Context.storage_bytes) {
        @compileError("Context.storage_bytes is smaller than Interpreter");
    }
    if (@alignOf(npu.runner.Interpreter) > 16) {
        @compileError("Interpreter alignment exceeds 16 bytes");
    }
}

fn mapError(err: npu.runner.Error) i32 {
    return @backingInt(switch (err) {
        error.ArenaTooSmall => Status.arena_too_small,
        error.UnregisteredOperator => Status.unregistered_op,
        error.UnsupportedOperator => Status.unsupported_op,
        error.NpuNotConfigured => Status.npu_not_configured,
        error.BusError,
        error.CmdParseError,
        error.WeightDecoderFault,
        error.EccFault,
        error.HardwareFault,
        error.JobTimeout,
        error.ResetTimeout,
        => Status.hw_fault,
        error.BadFourcc,
        error.MissingCommandStream,
        error.MultipleCommandStreams,
        error.UnknownDriverAction,
        error.MissingStop,
        error.UnknownOpcode,
        error.UnknownMode,
        error.InvalidRegionIndex,
        => Status.invalid_stream,
        else => Status.parse_error,
    });
}

fn interpPtr(ctx: *Context) *npu.runner.Interpreter {
    return @ptrCast(@alignCast(&ctx.storage));
}

fn interpConstPtr(ctx: *const Context) *const npu.runner.Interpreter {
    return @ptrCast(@alignCast(&ctx.storage));
}

pub export fn ra8_zig_npu_version_major() callconv(.c) u32 {
    return 0;
}

pub export fn ra8_zig_npu_version_minor() callconv(.c) u32 {
    return 1;
}

/// Drop-in status probe replacing `ra8_ethosu_kernel_available()` for `npu_infer`.
/// Returns 1 when an Ethos-U55 dispatcher is bound or compiled for RA8P1, 0 otherwise.
pub export fn ra8_zig_npu_ethosu_available(has_hardware_npu: bool) callconv(.c) i32 {
    return if (has_hardware_npu) 1 else 0;
}

pub export fn ra8_zig_npu_init(
    ctx_opt: ?*Context,
    model_ptr: ?[*]const u8,
    model_len: usize,
    arena_ptr: ?[*]u8,
    arena_len: usize,
    allow_npu: bool,
) callconv(.c) i32 {
    const ctx = ctx_opt orelse return @backingInt(Status.invalid_arg);
    const mptr = model_ptr orelse return @backingInt(Status.invalid_arg);
    const aptr = arena_ptr orelse return @backingInt(Status.invalid_arg);
    ctx.initialized = 0;

    const interp = npu.runner.Interpreter.init(
        mptr[0..model_len],
        aptr[0..arena_len],
        .{ .allow_npu = allow_npu },
    ) catch |err| return mapError(err);

    interpPtr(ctx).* = interp;
    ctx.initialized = 1;
    return @backingInt(Status.ok);
}

pub export fn ra8_zig_npu_invoke(
    ctx_opt: ?*Context,
    dispatch_cb: ?CDispatchFn,
    user_ctx: ?*anyopaque,
) callconv(.c) i32 {
    const ctx = ctx_opt orelse return @backingInt(Status.invalid_arg);
    if (ctx.initialized == 0) return @backingInt(Status.invalid_arg);

    const Bridge = struct {
        cb: CDispatchFn,
        user: ?*anyopaque,

        fn run(raw: *anyopaque, job: npu.mmio.Job) npu.mmio.Error!npu.mmio.Status {
            const self: *@This() = @ptrCast(@alignCast(raw));
            const cjob = CJob{
                .cmd_stream = @ptrFromInt(@as(usize, @intCast(job.cmd_stream_addr))),
                .cmd_stream_bytes = job.cmd_stream_bytes,
                .region_count = job.region_count,
                .region_base = job.region_base,
            };
            if (self.cb(self.user, &cjob) != 0) return error.HardwareFault;
            return npu.mmio.Status.decode(npu.mmio.status_cmd_end_bit);
        }
    };

    var bridge: Bridge = undefined;
    const dispatcher: ?npu.runner.NpuDispatcher = if (dispatch_cb) |cb| blk: {
        bridge = .{ .cb = cb, .user = user_ctx };
        break :blk .{ .ctx = @ptrCast(&bridge), .dispatch_fn = Bridge.run };
    } else null;

    interpPtr(ctx).invoke(dispatcher) catch |err| return mapError(err);
    return @backingInt(Status.ok);
}

pub export fn ra8_zig_npu_arena_used(ctx_opt: ?*const Context) callconv(.c) usize {
    const ctx = ctx_opt orelse return 0;
    if (ctx.initialized == 0) return 0;
    return interpConstPtr(ctx).arenaUsedBytes();
}

pub export fn ra8_zig_npu_input_bytes(
    ctx_opt: ?*Context,
    input_idx: usize,
    out_len: ?*usize,
) callconv(.c) ?[*]u8 {
    const ctx = ctx_opt orelse return null;
    if (ctx.initialized == 0) return null;
    const slice = interpPtr(ctx).inputBytes(input_idx) catch return null;
    if (out_len) |lp| lp.* = slice.len;
    return slice.ptr;
}

pub export fn ra8_zig_npu_output_bytes(
    ctx_opt: ?*const Context,
    output_idx: usize,
    out_len: ?*usize,
) callconv(.c) ?[*]const u8 {
    const ctx = ctx_opt orelse return null;
    if (ctx.initialized == 0) return null;
    const slice = interpConstPtr(ctx).outputBytes(output_idx) catch return null;
    if (out_len) |lp| lp.* = slice.len;
    return slice.ptr;
}

pub export fn ra8_zig_npu_validate_vela_cop1(
    payload_ptr: ?[*]const u8,
    payload_len: usize,
    out_cmd_ops: ?*u32,
) callconv(.c) i32 {
    const ptr = payload_ptr orelse return @backingInt(Status.invalid_arg);
    const cop1 = npu.vela.unwrapCop1(ptr[0..payload_len]) catch |err| return mapError(err);
    const summary = npu.vela.validateCommandStream(cop1.command_stream) catch |err| return mapError(err);
    if (out_cmd_ops) |p| p.* = @intCast(summary.totalComputeOps());
    return @backingInt(Status.ok);
}

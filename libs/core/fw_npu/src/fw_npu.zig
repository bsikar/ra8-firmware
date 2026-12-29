//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-alloc static-context facade for `fw_npu` (RA8FW-1616). Exposes zero-alloc,
//! caller-owned static handles so `npu_infer` targets
//! can cut over from TFLite-Micro / FlatBuffers / gemmlowp / ruy /
//! `ra8_ethosu_kernel` without C++ runtime dependencies.

const std = @import("std");
const npu = @import("fw_npu");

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

pub const CDispatchFn = *const fn (user_ctx: ?*anyopaque, job: *const CJob) i32;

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

pub fn fw_npu_version_major() u32 {
    return 0;
}

pub fn fw_npu_version_minor() u32 {
    return 1;
}

/// Drop-in status probe replacing `ra8_ethosu_kernel_available()` for `npu_infer`.
/// Returns 1 when an Ethos-U55 dispatcher is bound or compiled for RA8P1, 0 otherwise.
pub fn fw_npu_ethosu_available(has_hardware_npu: bool) i32 {
    return if (has_hardware_npu) 1 else 0;
}

pub fn fw_npu_init(
    ctx_opt: ?*Context,
    model_ptr: ?[*]const u8,
    model_len: usize,
    arena_ptr: ?[*]u8,
    arena_len: usize,
    allow_npu: bool,
) i32 {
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

pub fn fw_npu_invoke(
    ctx_opt: ?*Context,
    dispatch_cb: ?CDispatchFn,
    user_ctx: ?*anyopaque,
) i32 {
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

pub fn fw_npu_arena_used(ctx_opt: ?*const Context) usize {
    const ctx = ctx_opt orelse return 0;
    if (ctx.initialized == 0) return 0;
    return interpConstPtr(ctx).arenaUsedBytes();
}

pub fn fw_npu_input_bytes(
    ctx_opt: ?*Context,
    input_idx: usize,
    out_len: ?*usize,
) ?[*]u8 {
    const ctx = ctx_opt orelse return null;
    if (ctx.initialized == 0) return null;
    const slice = interpPtr(ctx).inputBytes(input_idx) catch return null;
    if (out_len) |lp| lp.* = slice.len;
    return slice.ptr;
}

pub fn fw_npu_output_bytes(
    ctx_opt: ?*const Context,
    output_idx: usize,
    out_len: ?*usize,
) ?[*]const u8 {
    const ctx = ctx_opt orelse return null;
    if (ctx.initialized == 0) return null;
    const slice = interpConstPtr(ctx).outputBytes(output_idx) catch return null;
    if (out_len) |lp| lp.* = slice.len;
    return slice.ptr;
}

pub fn fw_npu_validate_vela_cop1(
    payload_ptr: ?[*]const u8,
    payload_len: usize,
    out_cmd_ops: ?*u32,
) i32 {
    const ptr = payload_ptr orelse return @backingInt(Status.invalid_arg);
    const cop1 = npu.vela.unwrapCop1(ptr[0..payload_len]) catch |err| return mapError(err);
    const summary = npu.vela.validateCommandStream(cop1.command_stream) catch |err| return mapError(err);
    if (out_cmd_ops) |p| p.* = std.math.cast(u32, summary.totalComputeOps()) orelse std.math.maxInt(u32);
    return @backingInt(Status.ok);
}

test "parity: bit-exact 256/256 output against TFLite-Micro conv_int8_vela_golden.zig" {
    var model_buf: [4096]u8 = undefined;
    const raw = buildConvInt8GoldenModel(&model_buf);

    var arena: [1024]u8 align(16) = undefined;
    var interp = try runner.Interpreter.init(raw, &arena, .{});
    try std.testing.expectEqual(@as(usize, 512), interp.arenaUsedBytes());

    const in_bytes = try interp.inputBytes(0);
    try std.testing.expectEqual(@as(usize, 256), in_bytes.len);
    for (conv_golden.input, 0..) |v, i| {
        in_bytes[i] = @bitCast(v);
    }

    try interp.invoke(null);

    const out_bytes = try interp.outputBytes(0);
    try std.testing.expectEqual(@as(usize, 256), out_bytes.len);
    for (conv_golden.output, 0..) |expected, i| {
        const actual: i8 = @bitCast(out_bytes[i]);
        try std.testing.expectEqual(expected, actual);
    }
}

/// Build the exact graph from `tests/misc/src/test_ra8_tflm_interpreter.cc`.
fn buildTflmInterpreterFixture(backing: []u8, with_reshape: bool) []const u8 {
    const weights = [_]u8{ 1, 2, 3, @bitCast(@as(i8, -1)) };
    const bias_bytes = packI32Slice(2, .{ 4, -5 });
    const reshape_shape = packI32Slice(1, .{8});

    var b = fb_builder.Builder.init(backing);
    const buf0 = b.createBuffer(&.{});
    const buf_w = b.createBuffer(&weights);
    const buf_b = b.createBuffer(&bias_bytes);
    const buf_rs = b.createBuffer(&reshape_shape);

    const q_in = b.createQuant(&.{0.5}, &.{0}, 0);
    const q_w = b.createQuant(&.{ 0.5, 0.5 }, &.{ 0, 0 }, 0);
    const q_out = b.createQuant(&.{0.25}, &.{0}, 0);

    const t_in = b.createTensor(&.{ 1, 2, 2, 2 }, .int8, 0, "in", q_in);
    const t_w = b.createTensor(&.{ 2, 1, 1, 2 }, .int8, 1, "w", q_w);
    const t_b = b.createTensor(&.{2}, .int32, 2, "b", 0);
    const t_conv_out = b.createTensor(&.{ 1, 2, 2, 2 }, .int8, 0, "conv_out", q_out);

    const oc_conv = b.createOperatorCode(.conv_2d, null);
    const c_opt = b.createConv2DOptions(.valid, 1, 1, .none);
    const op_conv = b.createOperator(0, &.{ 0, 1, 2 }, &.{3}, .conv_2d, c_opt);

    if (!with_reshape) {
        const sg = b.createSubGraph(&.{ t_in, t_w, t_b, t_conv_out }, &.{0}, &.{3}, &.{op_conv}, "main");
        const m = b.createModel(&.{oc_conv}, &.{sg}, &.{ buf0, buf_w, buf_b }, &.{}, "tflm_conv");
        return b.finish(m, tflite.file_identifier);
    }

    const t_shape = b.createTensor(&.{1}, .int32, 3, "new_shape", 0);
    const t_final = b.createTensor(&.{8}, .int8, 0, "final_out", q_out);
    const oc_rs = b.createOperatorCode(.reshape, null);
    const rs_opt = b.createReshapeOptions(&.{8});
    const op_rs = b.createOperator(1, &.{ 3, 4 }, &.{5}, .reshape, rs_opt);
    const sg = b.createSubGraph(
        &.{ t_in, t_w, t_b, t_conv_out, t_shape, t_final },
        &.{0},
        &.{5},
        &.{ op_conv, op_rs },
        "main",
    );
    const m = b.createModel(&.{ oc_conv, oc_rs }, &.{sg}, &.{ buf0, buf_w, buf_b, buf_rs }, &.{}, "tflm_conv_reshape");
    return b.finish(m, tflite.file_identifier);
}

test "parity: mirrors test_ra8_tflm_interpreter.cc (conv, re-invoke, conv+reshape, arena, op refusal)" {
    const sample_input = [_]i8{ 1, 2, 3, 4, 5, 6, -7, 8 };
    const expected_output = [_]i8{ 9, -4, 15, 0, 21, 4, 13, -34 };

    var model_buf: [4096]u8 = undefined;
    var arena: [512]u8 align(16) = undefined;

    // 1. Exact INT8 CONV_2D
    const conv_raw = buildTflmInterpreterFixture(&model_buf, false);
    var interp = try runner.Interpreter.init(conv_raw, &arena, .{});
    const in0 = try interp.inputBytes(0);
    for (sample_input, 0..) |v, i| in0[i] = @bitCast(v);
    try interp.invoke(null);
    const out0 = try interp.outputBytes(0);
    for (expected_output, 0..) |exp, i| try std.testing.expectEqual(exp, @as(i8, @bitCast(out0[i])));

    // 2. Second invoke recomputes on mutated input (all zeros -> bias {4, -5} repeated)
    @memset(in0, 0);
    try interp.invoke(null);
    for (0..4) |pos| {
        try std.testing.expectEqual(@as(i8, 4), @as(i8, @bitCast(out0[pos * 2])));
        try std.testing.expectEqual(@as(i8, -5), @as(i8, @bitCast(out0[pos * 2 + 1])));
    }

    // 3. Two-node CONV_2D -> RESHAPE graph
    var model_buf2: [4096]u8 = undefined;
    const rs_raw = buildTflmInterpreterFixture(&model_buf2, true);
    var interp2 = try runner.Interpreter.init(rs_raw, &arena, .{});
    const in2 = try interp2.inputBytes(0);
    for (sample_input, 0..) |v, i| in2[i] = @bitCast(v);
    try interp2.invoke(null);
    const out2 = try interp2.outputBytes(0);
    for (expected_output, 0..) |exp, i| try std.testing.expectEqual(exp, @as(i8, @bitCast(out2[i])));

    // 4. Undersized arena refused
    var tiny_arena: [8]u8 align(16) = undefined;
    try std.testing.expectError(error.ArenaTooSmall, runner.Interpreter.init(conv_raw, &tiny_arena, .{}));

    // 5. Unregistered operator refused (CONV_2D enabled, RESHAPE disabled)
    var conv_only = runner.OpMask.none();
    conv_only.conv_2d = true;
    try std.testing.expectError(
        error.UnregisteredOperator,
        runner.Interpreter.init(rs_raw, &arena, .{ .enabled_ops = conv_only }),
    );
}

fn wrapInCop1(stream: []const u8, out_buf: []u8) []const u8 {
    const words: u32 = @intCast(stream.len / 4);
    std.mem.writeInt(u32, out_buf[0..4], vela.cop_fourcc, .little);
    std.mem.writeInt(u32, out_buf[4..8], @as(u32, vela.cop_action_command_stream) | (words << 16), .little);
    @memcpy(out_buf[8 .. 8 + stream.len], stream);
    return out_buf[0 .. 8 + stream.len];
}

fn buildEthosUModel(backing: []u8, cop1_payload: []const u8, with_softmax: bool) []const u8 {
    const weights = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0x11, 0x22, 0x33, 0x44 };
    // OfflineMemoryAllocation: ver=0, sg=0, count=5, offsets: cmd=-1, w=-1, scratch=0, in=64, out=0
    const offline_meta = packI32Slice(8, .{ 0, 0, 5, -1, -1, 0, 64, 0 });

    var b = fb_builder.Builder.init(backing);
    const buf0 = b.createBuffer(&.{});
    const buf_cmd = b.createBuffer(cop1_payload);
    const buf_w = b.createBuffer(&weights);
    const buf_meta = b.createBuffer(&offline_meta);

    const q_io = b.createQuant(&.{0.1}, &.{0}, 0);
    const q_sm = b.createQuant(&.{1.0 / 256.0}, &.{-128}, 0);

    const t_cmd = b.createTensor(&.{@intCast(cop1_payload.len)}, .int8, 1, "ethos_u_command_stream", 0);
    const t_w = b.createTensor(&.{8}, .int8, 2, "read_only_weights", 0);
    const t_scratch = b.createTensor(&.{128}, .int8, 0, "scratch", 0);
    const t_in = b.createTensor(&.{ 1, 4 }, .int8, 0, "ifm", q_io);
    const t_out = b.createTensor(&.{ 1, 4 }, .int8, 0, "ofm", q_io);

    const oc_npu = b.createOperatorCode(.custom, "ethos-u");
    const op_npu = b.createOperator(0, &.{ 0, 1, 2, 3 }, &.{4}, .none, 0);
    const meta = b.createMetadata(vela.offline_alloc_metadata_name, 3);

    if (!with_softmax) {
        const sg = b.createSubGraph(&.{ t_cmd, t_w, t_scratch, t_in, t_out }, &.{3}, &.{4}, &.{op_npu}, "main");
        const m = b.createModel(&.{oc_npu}, &.{sg}, &.{ buf0, buf_cmd, buf_w, buf_meta }, &.{meta}, "vela_npu");
        return b.finish(m, tflite.file_identifier);
    }

    const t_prob = b.createTensor(&.{ 1, 4 }, .int8, 0, "probs", q_sm);
    const oc_sm = b.createOperatorCode(.softmax, null);
    const sm_opt = b.createSoftmaxOptions(1.0);
    const op_sm = b.createOperator(1, &.{4}, &.{5}, .softmax, sm_opt);
    const sg = b.createSubGraph(
        &.{ t_cmd, t_w, t_scratch, t_in, t_out, t_prob },
        &.{3},
        &.{5},
        &.{ op_npu, op_sm },
        "main",
    );
    const m = b.createModel(&.{ oc_npu, oc_sm }, &.{sg}, &.{ buf0, buf_cmd, buf_w, buf_meta }, &.{meta}, "vela_mixed");
    return b.finish(m, tflite.file_identifier);
}

test "parity: ethos-u custom op refused off-target, dispatched via Vela COP1 + MMIO on-target" {
    const npub = try vela.parseNpub(&conv_model.bytes);
    var cop1_buf: [512]u8 = undefined;
    const cop1 = wrapInCop1(npub.cmd_stream, &cop1_buf);

    var model_buf: [4096]u8 = undefined;
    const raw = buildEthosUModel(&model_buf, cop1, false);
    var arena: [512]u8 align(16) = undefined;

    // Off-target refusal (allow_npu = false matches test_ethosu_graph_is_refused_off_target)
    try std.testing.expectError(
        error.UnregisteredOperator,
        runner.Interpreter.init(raw, &arena, .{ .allow_npu = false }),
    );

    // On-target MMIO dispatch with real Vela command stream + region/offset patching
    var patch_buf: [512]u8 = undefined;
    var pcfg = vela.PatchConfig{};
    pcfg.region_map[1] = 2;
    pcfg.region_offset_delta[1] = 16;

    var interp = try runner.Interpreter.init(raw, &arena, .{
        .allow_npu = true,
        .patch_config = pcfg,
        .patch_buffer = &patch_buf,
    });

    var bus = mmio.MockBus{ .run_busy_polls = 1 };
    var drv = mmio.Driver(*mmio.MockBus).init(&bus);
    try drv.reset(8);

    try interp.invoke(runner.NpuDispatcher.fromDriver(*mmio.MockBus, &drv));
    try std.testing.expectEqual(@as(usize, 1), interp.npu_dispatches);
    try std.testing.expectEqual(@as(u32, 1), bus.run_count);
    try std.testing.expectEqual(@as(u32, @intCast(npub.cmd_stream.len)), bus.qsize);
    try std.testing.expectEqual(@as(u64, @intFromPtr(&patch_buf)), bus.qbase64());
    // BASEP0 = weights, BASEP1 = scratch (arena+0), BASEP2 = input (arena+64), BASEP3 = output (arena+0)
    try std.testing.expectEqual(@as(u64, @intFromPtr(&arena) + 0), bus.basep64(1));
    try std.testing.expectEqual(@as(u64, @intFromPtr(&arena) + 64), bus.basep64(2));
    try std.testing.expectEqual(@as(u64, @intFromPtr(&arena) + 0), bus.basep64(3));
}

test "parity: mixed Ethos-U NPU + CPU Softmax graph executes end to end" {
    const npub = try vela.parseNpub(&conv_model.bytes);
    var cop1_buf: [512]u8 = undefined;
    const cop1 = wrapInCop1(npub.cmd_stream, &cop1_buf);

    var model_buf: [4096]u8 = undefined;
    const raw = buildEthosUModel(&model_buf, cop1, true);
    var arena: [512]u8 align(16) = undefined;

    var interp = try runner.Interpreter.init(raw, &arena, .{ .allow_npu = true });

    // Mock Ethos-U callback writes logits { -10, 0, 10, 30 } to BASEP3 (OFM) when NPU runs.
    const MockRun = struct {
        fn onRun(bus: *mmio.MockBus) void {
            const ofm_ptr: [*]i8 = @ptrFromInt(@as(usize, @intCast(bus.basep64(3))));
            ofm_ptr[0] = -10;
            ofm_ptr[1] = 0;
            ofm_ptr[2] = 10;
            ofm_ptr[3] = 30;
        }
    };
    var bus = mmio.MockBus{ .on_run = MockRun.onRun, .run_busy_polls = 0 };
    var drv = mmio.Driver(*mmio.MockBus).init(&bus);
    try drv.reset(4);

    try interp.invoke(runner.NpuDispatcher.fromDriver(*mmio.MockBus, &drv));
    try std.testing.expectEqual(@as(usize, 1), interp.npu_dispatches);

    const probs = try interp.outputBytes(0);
    try std.testing.expectEqual(@as(usize, 4), probs.len);
    const p0: i8 = @bitCast(probs[0]);
    const p1: i8 = @bitCast(probs[1]);
    const p2: i8 = @bitCast(probs[2]);
    const p3: i8 = @bitCast(probs[3]);
    try std.testing.expect(p0 <= p1 and p1 <= p2 and p2 < p3);
    try std.testing.expect(p3 > 80);
}

test "migration: C ABI shim executes conv_int8 golden and validates Vela COP1" {
    try std.testing.expectEqual(@as(i32, 1), abi.fw_npu_ethosu_available(true));
    try std.testing.expectEqual(@as(i32, 0), abi.fw_npu_ethosu_available(false));

    var model_buf: [4096]u8 = undefined;
    const raw = buildConvInt8GoldenModel(&model_buf);
    var arena: [1024]u8 align(16) = undefined;
    var ctx: abi.Context = .{};

    try std.testing.expectEqual(
        @as(i32, 0),
        abi.fw_npu_init(&ctx, raw.ptr, raw.len, &arena, arena.len, false),
    );
    try std.testing.expectEqual(@as(usize, 512), abi.fw_npu_arena_used(&ctx));

    var in_len: usize = 0;
    const in_ptr = abi.fw_npu_input_bytes(&ctx, 0, &in_len).?;
    try std.testing.expectEqual(@as(usize, 256), in_len);
    for (conv_golden.input, 0..) |v, i| in_ptr[i] = @bitCast(v);

    try std.testing.expectEqual(@as(i32, 0), abi.fw_npu_invoke(&ctx, null, null));

    var out_len: usize = 0;
    const out_ptr = abi.fw_npu_output_bytes(&ctx, 0, &out_len).?;
    try std.testing.expectEqual(@as(usize, 256), out_len);
    for (conv_golden.output, 0..) |exp, i| {
        try std.testing.expectEqual(exp, @as(i8, @bitCast(out_ptr[i])));
    }

    // Validate real Vela COP1 payload through C ABI.
    const npub = try vela.parseNpub(&conv_model.bytes);
    var cop1_buf: [512]u8 = undefined;
    const cop1 = wrapInCop1(npub.cmd_stream, &cop1_buf);
    var compute_ops: u32 = 0;
    try std.testing.expectEqual(
        @as(i32, 0),
        abi.fw_npu_validate_vela_cop1(cop1.ptr, cop1.len, &compute_ops),
    );
    try std.testing.expectEqual(@as(u32, 1), compute_ops);
}

test "parity: multi-op CPU fallback graph (DEPTHWISE -> MAX_POOL -> FULLY_CONNECTED -> SOFTMAX)" {
    // Input [1,2,2,2] -> Depthwise 1x1 [1,1,1,2] (weights [2, -1], bias [1, 3])
    // -> MaxPool 2x2 -> [1,1,1,2] -> FullyConnected [2 -> 2] -> Softmax [1,2].
    const dw_w = [_]u8{ 2, @bitCast(@as(i8, -1)) };
    const dw_b = packI32Slice(2, .{ 1, 3 });
    const fc_w = [_]u8{
        1, 1, // out0 = ch0 + ch1
        2, 0, // out1 = 2 * ch0
    };
    const fc_b = packI32Slice(2, .{ 0, 0 });

    var model_buf: [4096]u8 = undefined;
    var b = fb_builder.Builder.init(&model_buf);
    const buf0 = b.createBuffer(&.{});
    const buf_dww = b.createBuffer(&dw_w);
    const buf_dwb = b.createBuffer(&dw_b);
    const buf_fcw = b.createBuffer(&fc_w);
    const buf_fcb = b.createBuffer(&fc_b);

    const q_half = b.createQuant(&.{0.5}, &.{0}, 0);
    const q_qtr = b.createQuant(&.{0.25}, &.{0}, 0);
    const q_eighth = b.createQuant(&.{0.125}, &.{0}, 0);
    const q_sm = b.createQuant(&.{1.0 / 256.0}, &.{-128}, 0);

    const t_in = b.createTensor(&.{ 1, 2, 2, 2 }, .int8, 0, "in", q_half);
    const t_dww = b.createTensor(&.{ 1, 1, 1, 2 }, .int8, 1, "dw_w", q_half);
    const t_dwb = b.createTensor(&.{2}, .int32, 2, "dw_b", 0);
    const t_dw_out = b.createTensor(&.{ 1, 2, 2, 2 }, .int8, 0, "dw_out", q_qtr);
    const t_pool_out = b.createTensor(&.{ 1, 1, 1, 2 }, .int8, 0, "pool_out", q_qtr);
    const t_fcw = b.createTensor(&.{ 2, 2 }, .int8, 3, "fc_w", q_half);
    const t_fcb = b.createTensor(&.{2}, .int32, 4, "fc_b", 0);
    const t_fc_out = b.createTensor(&.{ 1, 2 }, .int8, 0, "fc_out", q_eighth);
    const t_sm_out = b.createTensor(&.{ 1, 2 }, .int8, 0, "sm_out", q_sm);

    const oc_dw = b.createOperatorCode(.depthwise_conv_2d, null);
    const oc_pool = b.createOperatorCode(.max_pool_2d, null);
    const oc_fc = b.createOperatorCode(.fully_connected, null);
    const oc_sm = b.createOperatorCode(.softmax, null);

    const op_dw = b.createOperator(0, &.{ 0, 1, 2 }, &.{3}, .depthwise_conv_2d, b.createDepthwiseConv2DOptions(.valid, 1, 1, 1, .none));
    const op_pool = b.createOperator(1, &.{3}, &.{4}, .pool_2d, b.createPool2DOptions(.valid, 2, 2, 2, 2, .none));
    const op_fc = b.createOperator(2, &.{ 4, 5, 6 }, &.{7}, .fully_connected, b.createFullyConnectedOptions(.none));
    const op_sm = b.createOperator(3, &.{7}, &.{8}, .softmax, b.createSoftmaxOptions(1.0));

    const sg = b.createSubGraph(
        &.{ t_in, t_dww, t_dwb, t_dw_out, t_pool_out, t_fcw, t_fcb, t_fc_out, t_sm_out },
        &.{0},
        &.{8},
        &.{ op_dw, op_pool, op_fc, op_sm },
        "main",
    );
    const m = b.createModel(
        &.{ oc_dw, oc_pool, oc_fc, oc_sm },
        &.{sg},
        &.{ buf0, buf_dww, buf_dwb, buf_fcw, buf_fcb },
        &.{},
        "cpu_fallback_chain",
    );
    const raw = b.finish(m, tflite.file_identifier);

    var arena: [512]u8 align(16) = undefined;
    var interp = try runner.Interpreter.init(raw, &arena, .{});

    // Input: 4 pixels of 2 channels -> ch0 max is 5 -> dw ch0 max = 2*5+1 = 11
    // ch1 min is -2 -> dw ch1 max = -(-2)+3 = 5.
    // MaxPool -> [11, 5]. FC -> [11+5=16, 2*11=22]. Softmax -> p1 > p0.
    const in_vals = [_]i8{ 1, 2, 5, -2, 3, 0, -1, 4 };
    const in_bytes = try interp.inputBytes(0);
    for (in_vals, 0..) |v, i| in_bytes[i] = @bitCast(v);

    try interp.invoke(null);

    const out_bytes = try interp.outputBytes(0);
    const p0: i8 = @bitCast(out_bytes[0]);
    const p1: i8 = @bitCast(out_bytes[1]);
    try std.testing.expect(p1 > p0);
    try std.testing.expect(p1 > 0);
}

const abi = @This();
const fb_builder = @import("fb_builder").For(npu.tflite);
const conv_model = @import("conv_int8_vela_model");
const conv_golden = @import("conv_int8_vela_golden");
const mmio = npu.mmio;
const runner = npu.runner;
const tflite = npu.tflite;
const vela = npu.vela;

fn packI32Slice(comptime n: usize, vals: [n]i32) [n * 4]u8 {
    var out: [n * 4]u8 = undefined;
    for (vals, 0..) |v, i| {
        std.mem.writeInt(i32, out[i * 4 ..][0..4], v, .little);
    }
    return out;
}

/// Build the exact `.tflite` binary specified by `tools/vela/models/conv_int8_fixture.py`:
/// 1x1 INT8 CONV_2D, 8x8x4 -> 8x8x4, per-axis weights, INT32 bias.
fn buildConvInt8GoldenModel(backing: []u8) []const u8 {
    var weights: [16]u8 = undefined;
    for (0..16) |i| {
        const w: i8 = @intCast(@as(i32, @intCast((i * 5 + 1) % 127)) - 63);
        weights[i] = @bitCast(w);
    }
    const bias_bytes = packI32Slice(4, .{ 100, 200, 300, 400 });

    var b = fb_builder.Builder.init(backing);
    const buf0 = b.createBuffer(&.{});
    const buf1 = b.createBuffer(&.{});
    const buf2 = b.createBuffer(&weights);
    const buf3 = b.createBuffer(&bias_bytes);
    const buf4 = b.createBuffer(&.{});

    const q_in = b.createQuant(&.{0.05}, &.{-1}, 0);
    const q_w = b.createQuant(&.{ 0.01, 0.01, 0.01, 0.01 }, &.{ 0, 0, 0, 0 }, 0);
    const q_b = b.createQuant(&.{ 0.0005, 0.0005, 0.0005, 0.0005 }, &.{ 0, 0, 0, 0 }, 0);
    const q_out = b.createQuant(&.{0.1}, &.{0}, 0);

    const t_in = b.createTensor(&.{ 1, 8, 8, 4 }, .int8, 1, "input", q_in);
    const t_w = b.createTensor(&.{ 4, 1, 1, 4 }, .int8, 2, "weights", q_w);
    const t_b = b.createTensor(&.{4}, .int32, 3, "bias", q_b);
    const t_out = b.createTensor(&.{ 1, 8, 8, 4 }, .int8, 4, "output", q_out);

    const oc0 = b.createOperatorCode(.conv_2d, null);
    const opt = b.createConv2DOptions(.valid, 1, 1, .none);
    const op0 = b.createOperator(0, &.{ 0, 1, 2 }, &.{3}, .conv_2d, opt);

    const sg = b.createSubGraph(&.{ t_in, t_w, t_b, t_out }, &.{0}, &.{3}, &.{op0}, "main");
    const m = b.createModel(&.{oc0}, &.{sg}, &.{ buf0, buf1, buf2, buf3, buf4 }, &.{}, "conv_int8");
    return b.finish(m, tflite.file_identifier);
}

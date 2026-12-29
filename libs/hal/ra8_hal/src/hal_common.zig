//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared by every `ra8_hal` unit: status codes (`u16`), shared `MmioBus` /
//! zero-cost MMIO helpers, `Log(tag)` / `Ops(tag)` / `BaseOps(tag, base)`
//! helpers, and `ra8_log` / `ra8_mstp` declarations. Pure declarations and
//! inline/generic helpers add no code or strings to any object unless used.

const builtin = @import("builtin");
const root = @This();

pub const mmio = @import("internal/mmio_bus.zig");
pub const MmioBus = mmio.MmioBus;
pub const AbsMmio = mmio.AbsMmio;
pub const FixedMmio = mmio.FixedMmio;
pub const OffsetMmio = mmio.OffsetMmio;

pub const ok: u16 = 0;
pub const fail: u16 = 0x101;
pub const err_no_mem: u16 = 0x102;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_invalid_size: u16 = 0x105;
pub const err_not_supported: u16 = 0x107;
pub const err_no_data: u16 = 0x10A;
pub const err_exists: u16 = 0x10C;
pub const err_not_initialized: u16 = 0x10F;
pub const err_hw_init_failed: u16 = 0x201;
pub const err_hw_timeout: u16 = 0x203;
pub const err_hw_error: u16 = 0x204;
pub const err_out_of_range: u16 = 0x208;
pub const err_validation_failed: u16 = 0x501;
pub const err_checksum_mismatch: u16 = 0x502;
pub const err_null_ptr: u16 = 0x504;

const hal_options = @import("ra8_hal_options");
pub const has_core_arch = @hasDecl(hal_options, "has_core_arch") and hal_options.has_core_arch;

pub const ErrorLogHook = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
var error_log_hook: ?ErrorLogHook = null;

pub fn setErrorLogHook(hook: ?ErrorLogHook) void {
    error_log_hook = hook;
}

pub inline fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (comptime has_core_arch) @import("fw_core").log.emitWarn(tag, message);
}
pub inline fn ra8_log_emit_warn_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
    if (comptime has_core_arch) @import("fw_core").log.emitWarnVal(tag, message, value);
}
pub inline fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (comptime has_core_arch) @import("fw_core").log.emitInfo(tag, message);
}
pub inline fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
    if (comptime has_core_arch) @import("fw_core").log.emitInfoVal(tag, message, value);
}
pub inline fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (error_log_hook) |cb| {
        cb(tag, message);
        return;
    }
    if (comptime has_core_arch) @import("fw_core").log.emitError(tag, message);
}
pub inline fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
    if (comptime has_core_arch) @import("fw_core").log.emitErrorVal(tag, message, value);
}

pub inline fn delayMs(ms: u32) void {
    if (comptime has_core_arch) @import("fw_core").time.delayMs(ms);
}
pub inline fn timeMs() u32 {
    if (comptime has_core_arch) return @import("fw_core").time.ms();
    return 0;
}
pub inline fn pinClaim(pin: u16, owner: [*:0]const u8) u16 {
    if (comptime has_core_arch) return @import("fw_core").pin_validator.claim(pin, owner);
    return ok;
}
pub inline fn pinRelease(pin: u16) u16 {
    if (comptime has_core_arch) return @import("fw_core").pin_validator.release(pin);
    return ok;
}
pub inline fn zeroSdramBss() u16 {
    if (comptime has_core_arch) return @import("fw_core").boot.zeroSdramBss();
    return ok;
}
pub inline fn ctEqual(a: *const anyopaque, b: *const anyopaque, len: usize) bool {
    if (comptime has_core_arch) return @import("fw_core").secure.ctEqual(a, b, len);
    const lhs: [*]const u8 = @ptrCast(a);
    const rhs: [*]const u8 = @ptrCast(b);
    var diff: u8 = 0;
    for (0..len) |i| diff |= lhs[i] ^ rhs[i];
    return diff == 0;
}
pub inline fn scbSetVtor(base: usize) void {
    if (comptime has_core_arch) @import("fw_arch_armv8m").scb.setVtor(base);
}
pub inline fn hwNop() void {
    if (comptime on_arm_target) asm volatile ("nop");
}
pub inline fn hwWfi() void {
    if (comptime on_arm_target) asm volatile ("wfi" ::: .{ .memory = true });
}
pub inline fn hwWaitForReset() void {
    if (comptime on_arm_target) {
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
        while (true) {}
    }
}
pub inline fn hwIrqEnable() void {
    if (comptime on_arm_target) asm volatile ("cpsie i" ::: .{ .memory = true });
}
pub inline fn hwIrqDisable() void {
    if (comptime on_arm_target) asm volatile ("cpsid i" ::: .{ .memory = true });
}

pub inline fn ra8_mstp_enable(id: u16) u16 {
    return @import("mstp.zig").ra8_mstp_enable(id);
}
pub inline fn ra8_mstp_disable(id: u16) u16 {
    return @import("mstp.zig").ra8_mstp_disable(id);
}

pub inline fn logWarn(tag: [:0]const u8, message: [:0]const u8) void {
    ra8_log_emit_warn(tag.ptr, message.ptr);
}
pub inline fn logWarnVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    ra8_log_emit_warn_val(tag.ptr, message.ptr, value);
}
pub inline fn logInfo(tag: [:0]const u8, message: [:0]const u8) void {
    ra8_log_emit_info(tag.ptr, message.ptr);
}
pub inline fn logInfoVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    ra8_log_emit_info_val(tag.ptr, message.ptr, value);
}
pub inline fn logError(tag: [:0]const u8, message: [:0]const u8) void {
    ra8_log_emit_error(tag.ptr, message.ptr);
}
pub inline fn logErrorVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    ra8_log_emit_error_val(tag.ptr, message.ptr, value);
}
pub inline fn nullPtr(tag: [:0]const u8, message: [:0]const u8) u16 {
    logError(tag, message);
    return err_null_ptr;
}
pub inline fn failLog(tag: [:0]const u8, code: u16, message: [:0]const u8) u16 {
    logError(tag, message);
    logErrorVal(tag, "Error", code);
    return code;
}

/// Tag-bound logger and MSTP helper (zero-size type).
/// Methods take `_: anytype` so custom HAL `Hw`/`Ops` structs can re-export
/// them directly via `pub const errVal = common.Log(tag).errVal;`.
pub fn Log(comptime tag: [:0]const u8) type {
    return struct {
        pub inline fn err(_: anytype, msg: [:0]const u8) void {
            root.logError(tag, msg);
        }
        pub inline fn logError(_: anytype, msg: [:0]const u8) void {
            root.logError(tag, msg);
        }
        pub inline fn errVal(_: anytype, msg: [:0]const u8, val: u32) void {
            root.logErrorVal(tag, msg, val);
        }
        pub inline fn logErrorVal(_: anytype, msg: [:0]const u8, val: u32) void {
            root.logErrorVal(tag, msg, val);
        }
        pub inline fn warn(_: anytype, msg: [:0]const u8) void {
            root.logWarn(tag, msg);
        }
        pub inline fn logWarn(_: anytype, msg: [:0]const u8) void {
            root.logWarn(tag, msg);
        }
        pub inline fn warnVal(_: anytype, msg: [:0]const u8, val: u32) void {
            root.logWarnVal(tag, msg, val);
        }
        pub inline fn logWarnVal(_: anytype, msg: [:0]const u8, val: u32) void {
            root.logWarnVal(tag, msg, val);
        }
        pub inline fn info(_: anytype, msg: [:0]const u8) void {
            root.logInfo(tag, msg);
        }
        pub inline fn logInfo(_: anytype, msg: [:0]const u8) void {
            root.logInfo(tag, msg);
        }
        pub inline fn infoVal(_: anytype, msg: [:0]const u8, val: u32) void {
            root.logInfoVal(tag, msg, val);
        }
        pub inline fn logInfoVal(_: anytype, msg: [:0]const u8, val: u32) void {
            root.logInfoVal(tag, msg, val);
        }
        pub inline fn nullPtr(_: anytype, msg: [:0]const u8) u16 {
            return root.nullPtr(tag, msg);
        }
        pub inline fn fail(_: anytype, code: u16, msg: [:0]const u8) u16 {
            return root.failLog(tag, code, msg);
        }
        pub inline fn mstpEnable(_: anytype, id: u16) u16 {
            return root.ra8_mstp_enable(id);
        }
        pub inline fn mstpDisable(_: anytype, id: u16) u16 {
            return root.ra8_mstp_disable(id);
        }
    };
}

/// Tag-bound zero-size HAL ops combining absolute volatile MMIO, MSTP, logging,
/// barriers, and wait polling. Methods take `_: anytype` for zero-cost
/// `pub const` method aliasing in custom HAL driver structs.
pub fn Ops(comptime tag: [:0]const u8) type {
    const L = Log(tag);
    return struct {
        pub const read8 = AbsMmio.read8;
        pub const write8 = AbsMmio.write8;
        pub const read16 = AbsMmio.read16;
        pub const write16 = AbsMmio.write16;
        pub const read32 = AbsMmio.read32;
        pub const write32 = AbsMmio.write32;
        pub const rmw8 = AbsMmio.rmw8;
        pub const rmw16 = AbsMmio.rmw16;
        pub const rmw32 = AbsMmio.rmw32;
        pub const mstpEnable = L.mstpEnable;
        pub const mstpDisable = L.mstpDisable;
        pub const err = L.err;
        pub const logError = L.logError;
        pub const errVal = L.errVal;
        pub const logErrorVal = L.logErrorVal;
        pub const warn = L.warn;
        pub const logWarn = L.logWarn;
        pub const warnVal = L.warnVal;
        pub const logWarnVal = L.logWarnVal;
        pub const info = L.info;
        pub const logInfo = L.logInfo;
        pub const infoVal = L.infoVal;
        pub const logInfoVal = L.logInfoVal;
        pub const nullPtr = L.nullPtr;
        pub const fail = L.fail;
        pub inline fn dsb(_: anytype) void {
            root.dsb();
        }
        pub inline fn isb(_: anytype) void {
            root.isb();
        }
        pub inline fn irqSave(_: anytype) u32 {
            return root.irqSave();
        }
        pub inline fn irqRestore(_: anytype, saved: u32) void {
            root.irqRestore(saved);
        }
        pub inline fn waitEval(_: anytype, reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) bool {
            return root.waitEval(reg, iter, real_cond);
        }
        pub inline fn mmioPoll(_: anytype, reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool {
            return root.mmioPoll(reg, iter, flag_set);
        }
    };
}

/// Tag-bound zero-size HAL ops with a fixed MMIO peripheral base address.
pub fn BaseOps(comptime tag: [:0]const u8, comptime base: usize) type {
    const M = FixedMmio(base);
    const L = Log(tag);
    return struct {
        pub const read8 = M.read8;
        pub const write8 = M.write8;
        pub const read16 = M.read16;
        pub const write16 = M.write16;
        pub const read32 = M.read32;
        pub const write32 = M.write32;
        pub const rmw8 = M.rmw8;
        pub const rmw16 = M.rmw16;
        pub const rmw32 = M.rmw32;
        pub const mstpEnable = L.mstpEnable;
        pub const mstpDisable = L.mstpDisable;
        pub const err = L.err;
        pub const logError = L.logError;
        pub const errVal = L.errVal;
        pub const logErrorVal = L.logErrorVal;
        pub const warn = L.warn;
        pub const logWarn = L.logWarn;
        pub const info = L.info;
        pub const logInfo = L.logInfo;
        pub const infoVal = L.infoVal;
        pub const logInfoVal = L.logInfoVal;
        pub const nullPtr = L.nullPtr;
        pub const fail = L.fail;
        pub inline fn dsb(_: anytype) void {
            root.dsb();
        }
        pub inline fn isb(_: anytype) void {
            root.isb();
        }
    };
}

/// True when building host tests/simulators rather than freestanding Arm firmware.
pub const hosted = builtin.os.tag != .freestanding;
pub const on_arm_target = builtin.os.tag == .freestanding and builtin.cpu.arch.isArm();

pub inline fn irqSave() u32 {
    if (comptime on_arm_target) {
        const saved = asm volatile ("mrs %[r], primask"
            : [r] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return saved;
    }
    return 0;
}

pub inline fn irqRestore(saved: u32) void {
    if (comptime on_arm_target) {
        asm volatile ("msr primask, %[s]"
            :
            : [s] "r" (saved),
            : .{ .memory = true });
    }
}

pub inline fn dsb() void {
    if (comptime on_arm_target) {
        asm volatile ("dsb sy" ::: .{ .memory = true });
    }
}

pub inline fn isb() void {
    if (comptime on_arm_target) {
        asm volatile ("isb sy" ::: .{ .memory = true });
    }
}

pub const WaitEvalFn = *const fn (reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) bool;
pub const MmioPollFn = *const fn (reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool;

const test_hooks = if (builtin.is_test) struct {
    var wait_eval: ?WaitEvalFn = null;
    var mmio_poll: ?MmioPollFn = null;
} else struct {};

/// Configure host unit-test wait/poll hooks without linking `ra8_fake_mmap.o`.
pub fn setTestWaitHooks(wait_fn: ?WaitEvalFn, poll_fn: ?MmioPollFn) void {
    if (!builtin.is_test) @compileError("test-only hook setter");
    test_hooks.wait_eval = wait_fn;
    test_hooks.mmio_poll = poll_fn;
}

pub const ReadToSet32Fn = *const fn (reg: ?*volatile u32, set_mask: u32) u32;
pub const Write1Clear32Fn = *const fn (reg: ?*volatile u32, w1c_mask: u32, value: u32) void;

pub const FakeMmioHooks = struct {
    wait_eval: ?WaitEvalFn = null,
    poll: ?MmioPollFn = null,
    read_to_set32: ?ReadToSet32Fn = null,
    write1_clear32: ?Write1Clear32Fn = null,
};

var fake_mmio_hooks: FakeMmioHooks = .{};

/// Install host-side programmable MMIO fault hooks (pure-Zig DI seam).
pub fn setFakeMmioHooks(hooks: FakeMmioHooks) void {
    fake_mmio_hooks = hooks;
}

/// Evaluate a bounded MMIO wait poll:
/// - freestanding Arm: returns `real_cond` directly;
/// - hosted builds: invokes test/DI hook, defaulting to `true` (unfaulted host MMIO).
pub fn waitEval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) bool {
    if (comptime !hosted) return real_cond;
    if (comptime builtin.is_test) {
        if (test_hooks.wait_eval) |f| return f(reg, iter, real_cond);
    }
    if (fake_mmio_hooks.wait_eval) |f| return f(reg, iter, real_cond);
    return true;
}

/// Evaluate a bounded MMIO flag poll:
/// - freestanding Arm: returns `flag_set` directly;
/// - hosted builds: invokes test/DI hook, defaulting to `flag_set`.
pub fn mmioPoll(reg: *const volatile anyopaque, iter: u32, flag_set: bool) bool {
    if (comptime !hosted) return flag_set;
    if (comptime builtin.is_test) {
        if (test_hooks.mmio_poll) |f| return f(reg, iter, flag_set);
    }
    if (fake_mmio_hooks.poll) |f| return f(reg, iter, flag_set);
    return flag_set;
}

pub fn fakeMmioReadToSet32(reg: *volatile u32, set_mask: u32) u32 {
    if (fake_mmio_hooks.read_to_set32) |f| return f(reg, set_mask);
    const prev = reg.*;
    reg.* = prev | set_mask;
    return prev;
}

pub fn fakeMmioWrite1Clear32(reg: *volatile u32, w1c_mask: u32, value: u32) void {
    if (fake_mmio_hooks.write1_clear32) |f| {
        f(reg, w1c_mask, value);
        return;
    }
    const prev = reg.*;
    reg.* = (prev & ~(value & w1c_mask)) | (value & ~w1c_mask);
}

/// Pure-Zig single-unit singleton storage (zero `@export` / `@extern`).
pub fn SharedVarAligned(
    comptime T: type,
    comptime align_bytes: ?usize,
    comptime sym_name: []const u8,
    comptime init_val: T,
) type {
    const A = align_bytes orelse @alignOf(T);
    return struct {
        pub const name: []const u8 = sym_name;
        var storage: T align(A) = init_val;
        pub inline fn ptr() *align(A) T {
            comptime {
                if (name.len == 0) @compileError("SharedVarAligned requires non-empty name");
            }
            return &storage;
        }
    };
}

pub fn SharedVar(comptime T: type, comptime sym_name: []const u8, comptime init_val: T) type {
    return SharedVarAligned(T, null, sym_name, init_val);
}

pub fn SharedExternVar(comptime T: type, comptime sym_name: []const u8, comptime init_val: T) type {
    return SharedVar(T, sym_name, init_val);
}

pub inline fn castPtr(comptime Child: type, v: anytype) Child {
    if (@typeInfo(@TypeOf(v)) == .@"fn") {
        return @ptrCast(&v);
    }
    const ci = @typeInfo(Child);
    if (ci == .pointer and ci.pointer.child == anyopaque) {
        return @ptrCast(v);
    }
    return @ptrCast(@alignCast(v));
}

pub inline fn coerceArg(comptime T: type, val: anytype) T {
    const V = @TypeOf(val);
    if (V == T) return val;
    if (V == @TypeOf(null)) return null;
    if (@typeInfo(T) == .@"enum" and @typeInfo(V) == .int) {
        return @fromBackingInt(@intCast(val));
    }
    if (@typeInfo(T) == .int and @typeInfo(V) == .@"enum") {
        return @backingInt(val);
    }
    if (@typeInfo(T) == .optional) {
        const Inner = @typeInfo(T).optional.child;
        if (@typeInfo(V) == .optional) {
            return if (val) |v| castPtr(Inner, v) else null;
        }
        return castPtr(Inner, val);
    }
    return castPtr(T, val);
}

pub inline fn coerceRet(comptime T: type, val: anytype) T {
    return coerceArg(T, val);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared status codes, logging, delay, wait-hook, and ABI pointer coercion
//! helpers for off-chip IC drivers in `ra8_ext_ic`.

const builtin = @import("builtin");
const fw_core = @import("fw_core");
const ext_options = @import("ra8_ext_ic_options");

const root = @This();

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

pub const hosted: bool = if (@hasDecl(ext_options, "off_target"))
    ext_options.off_target
else
    builtin.os.tag != .freestanding;

pub const has_core_arch: bool = if (@hasDecl(ext_options, "has_core_arch"))
    ext_options.has_core_arch
else
    true;

pub inline fn logWarn(tag: [:0]const u8, message: [:0]const u8) void {
    if (comptime has_core_arch) fw_core.log.emitWarn(tag.ptr, message.ptr);
}

pub inline fn logWarnVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    if (comptime has_core_arch) fw_core.log.emitWarnVal(tag.ptr, message.ptr, value);
}

pub inline fn logInfo(tag: [:0]const u8, message: [:0]const u8) void {
    if (comptime has_core_arch) fw_core.log.emitInfo(tag.ptr, message.ptr);
}

pub inline fn logInfoVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    if (comptime has_core_arch) fw_core.log.emitInfoVal(tag.ptr, message.ptr, value);
}

pub inline fn logError(tag: [:0]const u8, message: [:0]const u8) void {
    if (comptime has_core_arch) fw_core.log.emitError(tag.ptr, message.ptr);
}

pub inline fn logErrorVal(tag: [:0]const u8, message: [:0]const u8, value: u32) void {
    if (comptime has_core_arch) fw_core.log.emitErrorVal(tag.ptr, message.ptr, value);
}

pub inline fn nullPtr(tag: [:0]const u8, message: [:0]const u8) u16 {
    logError(tag, message);
    return err_null_ptr;
}

pub inline fn delayMs(ms: u32) void {
    if (comptime has_core_arch) fw_core.time.delayMs(ms);
}

pub inline fn waitEval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) bool {
    return @import("ra8_hal").waitEval(reg, iter, real_cond);
}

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
        pub inline fn warn(_: anytype, msg: [:0]const u8) void {
            root.logWarn(tag, msg);
        }
        pub inline fn logWarn(_: anytype, msg: [:0]const u8) void {
            root.logWarn(tag, msg);
        }
        pub inline fn warnVal(_: anytype, msg: [:0]const u8, val: u32) void {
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
    };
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

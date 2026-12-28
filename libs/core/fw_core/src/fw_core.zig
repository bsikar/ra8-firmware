//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `fw_core`: exports stateless core modules and
//! pure-Zig DI seams (`di`, `Logger`, `Clock`, `Assert`, `ErrorSink`,
//! `Services`, `err`, `decomp`, `secure`) directly, plus thin compatibility
//! bindings for archive singletons until final integration retires the C ABI
//! archive boundary.

const zig_api = @import("zig_api");
const secure_internal = @import("secure");

pub const di = @import("di.zig");
pub const Logger = di.Logger;
pub const Clock = di.Clock;
pub const Assert = di.Assert;
pub const ErrorSink = di.ErrorSink;
pub const Services = di.Services;

pub const err = @import("err");
pub const decomp = @import("decomp");

// COMPAT(@fw-final-integrator): archive-singleton bindings remain routed
// through `zig_api` while `build/workspace/custom_pkgs.zig` wires `zig_api_mod`
// and external libraries link against `libfw_core_zig.a`.
pub const boot_region = zig_api.boot_region;
pub const crashlog = zig_api.crashlog;
pub const error_interface = zig_api.error_interface;
pub const infrastructure = zig_api.infrastructure;
pub const pin_validator = zig_api.pin_validator;
pub const sbrk = zig_api.sbrk;
pub const time_interface = zig_api.time_interface;

/// Constant-time comparison and volatile memory scrub, routed directly to
/// native Zig implementations without a C-ABI extern roundtrip.
pub const secure = struct {
    pub const compare = secure_internal.compare;
    pub const scrub = secure_internal.scrub;
    pub const zeroize = secure_internal.zeroize;

    pub fn ctEqual(a: ?*const anyopaque, b: ?*const anyopaque, len: usize) bool {
        const lhs = a orelse return false;
        const rhs = b orelse return false;
        const first: [*]const u8 = @ptrCast(lhs);
        const second: [*]const u8 = @ptrCast(rhs);
        return secure_internal.compare.equal(first[0..len], second[0..len]);
    }

    pub fn memzero(ptr: ?*anyopaque, len: usize) void {
        const target = ptr orelse return;
        const bytes: [*]u8 = @ptrCast(target);
        secure_internal.scrub.zeroize(bytes[0..len]);
    }
};

/// COMPAT(@fw-final-integrator): thin compat facade over the legacy link-time
/// weak `ra8_log_emit_*` symbols. New Zig code should accept `fw_core.Logger`.
pub const log = struct {
    pub const ByteSinkFn = *const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) void;

    extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
    extern fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
    extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
    extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;
    extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;
    extern fn ra8_log_init() callconv(.c) void;
    extern fn ra8_log_emit_debug(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
    extern fn ra8_log_set_byte_sink(sink: ?ByteSinkFn, ctx: ?*anyopaque) callconv(.c) void;

    pub const init = ra8_log_init;
    pub const emitError = ra8_log_emit_error;
    pub const emitWarn = ra8_log_emit_warn;
    pub const emitInfo = ra8_log_emit_info;
    pub const emitErrorVal = ra8_log_emit_error_val;
    pub const emitInfoVal = ra8_log_emit_info_val;
    pub const emitDebug = ra8_log_emit_debug;
    pub const setByteSink = ra8_log_set_byte_sink;

    pub inline fn errToStr(code: err.Err) [*:0]const u8 {
        return err.toStr(code).ptr;
    }

    pub fn compatLogger() Logger {
        return Logger.externCompat();
    }
};

pub inline fn errToStr(code: err.Err) [*:0]const u8 {
    return log.errToStr(code);
}

/// Boot region facade.
pub const boot = struct {
    pub inline fn zeroSdramBss() err.Err {
        return zig_api.boot_region.zeroSdramBss();
    }
};

/// COMPAT(@fw-final-integrator): thin compat facade over the legacy link-time
/// weak `ra8_time_*` symbols. New Zig code should accept `fw_core.Clock`.
pub const time = struct {
    extern fn ra8_time_init(cpuclk_hz: u32) callconv(.c) err.Err;
    extern fn ra8_time_ms() callconv(.c) u32;
    extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
    extern fn ra8_time_on_tick() callconv(.c) void;

    pub inline fn init(cpuclk_hz: u32) err.Err {
        return ra8_time_init(cpuclk_hz);
    }
    pub inline fn ms() u32 {
        return ra8_time_ms();
    }
    pub inline fn delayMs(duration_ms: u32) void {
        ra8_delay_ms(duration_ms);
    }
    pub inline fn onTick() void {
        ra8_time_on_tick();
    }
    pub fn compatClock() Clock {
        return Clock.systickCompat();
    }
};

/// COMPAT(@fw-final-integrator): alias retained for callers using
/// `fw_core.secure_abi.memzero`; routed directly to native Zig `secure.memzero`.
pub const secure_abi = struct {
    pub inline fn memzero(ptr: ?*anyopaque, len: usize) void {
        secure.memzero(ptr, len);
    }
};

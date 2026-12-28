//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `fw_core`: zero `export fn`, zero `extern fn`.

const zig_api = @import("zig_api");
const secure_internal = @import("secure");

pub const di = zig_api.di;
pub const Logger = di.Logger;
pub const Clock = di.Clock;
pub const Assert = di.Assert;
pub const ErrorSink = di.ErrorSink;
pub const Services = di.Services;

pub const err = @import("err");
pub const decomp = @import("decomp");

pub const boot_region = zig_api.boot_region;
pub const crashlog = zig_api.crashlog;
pub const error_interface = zig_api.error_interface;
pub const fatal = zig_api.runtime.fatal;
pub const infrastructure = zig_api.infrastructure;
pub const pin_validator = zig_api.pin_validator;
pub const sbrk = zig_api.sbrk;
pub const time_interface = zig_api.time_interface;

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

pub const log = struct {
    pub const ByteSinkFn = zig_api.runtime.log.ByteSink;

    pub const init = zig_api.runtime.log.init;
    pub const emitError = zig_api.runtime.log.emitError;
    pub const emitWarn = zig_api.runtime.log.emitWarn;
    pub const emitInfo = zig_api.runtime.log.emitInfo;
    pub const emitErrorVal = zig_api.runtime.log.emitErrorVal;
    pub const emitWarnVal = zig_api.runtime.log.emitWarnVal;
    pub const emitInfoVal = zig_api.runtime.log.emitInfoVal;
    pub const emitDebug = zig_api.runtime.log.emitDebug;
    pub const emitDebugVal = zig_api.runtime.log.emitDebugVal;
    pub const setByteSink = zig_api.runtime.log.setByteSink;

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

pub const boot = struct {
    pub inline fn zeroSdramBss() err.Err {
        return zig_api.boot_region.zeroSdramBss();
    }
};

pub const time = struct {
    pub const HwHooks = zig_api.runtime.time.HwHooks;
    pub const setHwHooks = zig_api.runtime.time.setHwHooks;
    pub const resetHwHooks = zig_api.runtime.time.resetHwHooks;
    pub const setRtosTickHook = zig_api.runtime.time.setRtosTickHook;
    pub const setUsbHook = zig_api.runtime.time.setUsbHook;

    pub inline fn init(cpuclk_hz: u32) err.Err {
        return zig_api.runtime.time.init(cpuclk_hz);
    }
    pub inline fn ms() u32 {
        return zig_api.runtime.time.ms();
    }
    pub inline fn delayMs(duration_ms: u32) void {
        zig_api.runtime.time.delayMs(duration_ms);
    }
    pub inline fn onTick() void {
        zig_api.runtime.time.onTick();
    }
    pub inline fn systickHandler() void {
        zig_api.runtime.time.systickHandler();
    }
    pub fn compatClock() Clock {
        return Clock.systickCompat();
    }
};

pub const secure_abi = secure;

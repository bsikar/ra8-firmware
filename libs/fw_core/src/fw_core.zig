//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `fw_core`: exports stateless core modules
//! directly (`err`, `decomp`, `secure`) and typed Zig bindings for singleton
//! runtime facilities (`log`, `pin_validator`, `boot`, `time`) owned by the
//! linked `libra8_core` / `libra8_core_zig` archive.

const zig_api = @import("zig_api");
const secure_internal = @import("secure");
pub const err = @import("err");
pub const decomp = @import("decomp");
pub const boot_region = zig_api.boot_region;
pub const crashlog = zig_api.crashlog;
pub const error_interface = zig_api.error_interface;
pub const infrastructure = zig_api.infrastructure;
pub const sbrk = zig_api.sbrk;
pub const time_interface = zig_api.time_interface;
pub const secure = struct {
    pub const compare = secure_internal.compare;
    pub const scrub = secure_internal.scrub;
    pub const zeroize = secure_internal.zeroize;
    pub const ctEqual = zig_api.secure.ctEqual;
    pub const memzero = zig_api.secure.memzero;
};

pub const ra8_err_t = err.ra8_err_t;

/// Log facade over the single global `ra8_log` backend / weak test hooks.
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
    extern fn ra8_err_to_str(code: c_int) callconv(.c) [*:0]const u8;

    pub const init = ra8_log_init;
    pub const emitError = ra8_log_emit_error;
    pub const emitWarn = ra8_log_emit_warn;
    pub const emitInfo = ra8_log_emit_info;
    pub const emitErrorVal = ra8_log_emit_error_val;
    pub const emitInfoVal = ra8_log_emit_info_val;
    pub const emitDebug = ra8_log_emit_debug;
    pub const setByteSink = ra8_log_set_byte_sink;
    pub inline fn errToStr(code: ra8_err_t) [*:0]const u8 {
        return ra8_err_to_str(@intCast(code));
    }
};

pub inline fn errToStr(code: ra8_err_t) [*:0]const u8 {
    return log.errToStr(code);
}

/// Pin-claim validator facade over the global `ra8_pin_validator` registry.
pub const pin_validator = struct {
    extern fn ra8_pin_validator_claim(pin: u16, owner: ?*const anyopaque) callconv(.c) ra8_err_t;
    extern fn ra8_pin_validator_release(pin: u16) callconv(.c) ra8_err_t;
    extern fn ra8_pin_validator_is_claimed(pin: u16) callconv(.c) bool;
    extern fn ra8_pin_validator_reset() callconv(.c) void;

    pub inline fn claim(pin: u16, owner: ?*const anyopaque) ra8_err_t {
        return ra8_pin_validator_claim(pin, owner);
    }

    pub inline fn release(pin: u16) ra8_err_t {
        return ra8_pin_validator_release(pin);
    }

    pub inline fn isClaimed(pin: u16) bool {
        return ra8_pin_validator_is_claimed(pin);
    }

    pub inline fn reset() void {
        ra8_pin_validator_reset();
    }
};

/// Boot region facade.
pub const boot = struct {
    extern fn ra8_boot_zero_sdram_bss() callconv(.c) ra8_err_t;

    pub inline fn zeroSdramBss() ra8_err_t {
        return ra8_boot_zero_sdram_bss();
    }
};

pub const time = struct {
    extern fn ra8_time_init(cpuclk_hz: u32) callconv(.c) ra8_err_t;
    extern fn ra8_time_ms() callconv(.c) u32;
    extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
    extern fn ra8_time_on_tick() callconv(.c) void;

    pub inline fn init(cpuclk_hz: u32) ra8_err_t {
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
};

pub const secure_abi = struct {
    extern fn ra8_secure_memzero(ptr: ?*anyopaque, len: usize) callconv(.c) void;
    pub inline fn memzero(ptr: ?*anyopaque, len: usize) void {
        ra8_secure_memzero(ptr, len);
    }
};

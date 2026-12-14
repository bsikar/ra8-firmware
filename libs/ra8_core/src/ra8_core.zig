//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package facade for `ra8_core`: exports stateless core modules
//! directly (`err`, `decomp`, `secure`) and typed Zig bindings for singleton
//! runtime facilities (`log`, `pin_validator`, `boot`, `time`) owned by the
//! linked `libra8_core` / `libra8_core_zig` archive.

pub const err = @import("err");
pub const decomp = @import("decomp");
pub const secure = @import("secure");

pub const ra8_err_t = err.ra8_err_t;

/// Log facade over the single global `ra8_log` backend / weak test hooks.
pub const log = struct {
    pub const ByteSinkFn = *const fn (ctx: ?*anyopaque, data: [*]const u8, len: usize) callconv(.c) void;

    extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
    extern fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
    extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
    extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;
    extern fn ra8_log_emit_debug(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
    extern fn ra8_log_set_byte_sink(sink: ?ByteSinkFn, ctx: ?*anyopaque) callconv(.c) void;

    pub inline fn emitError(tag: [*:0]const u8, message: [*:0]const u8) void {
        ra8_log_emit_error(tag, message);
    }

    pub inline fn emitWarn(tag: [*:0]const u8, message: [*:0]const u8) void {
        ra8_log_emit_warn(tag, message);
    }

    pub inline fn emitInfo(tag: [*:0]const u8, message: [*:0]const u8) void {
        ra8_log_emit_info(tag, message);
    }

    pub inline fn emitErrorVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        ra8_log_emit_error_val(tag, message, value);
    }

    pub inline fn emitDebug(tag: [*:0]const u8, message: [*:0]const u8) void {
        ra8_log_emit_debug(tag, message);
    }

    pub inline fn setByteSink(sink: ?ByteSinkFn, ctx: ?*anyopaque) void {
        ra8_log_set_byte_sink(sink, ctx);
    }
};

/// Pin-claim validator facade over the global `ra8_pin_validator` registry.
pub const pin_validator = struct {
    extern fn ra8_pin_validator_claim(pin: u16, owner: ?*const anyopaque) callconv(.c) c_int;
    extern fn ra8_pin_validator_release(pin: u16) callconv(.c) c_int;
    extern fn ra8_pin_validator_is_claimed(pin: u16) callconv(.c) bool;
    extern fn ra8_pin_validator_reset() callconv(.c) void;

    pub inline fn claim(pin: u16, owner: ?*const anyopaque) ra8_err_t {
        return @intCast(ra8_pin_validator_claim(pin, owner));
    }

    pub inline fn release(pin: u16) ra8_err_t {
        return @intCast(ra8_pin_validator_release(pin));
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

    pub inline fn init(cpuclk_hz: u32) ra8_err_t { return ra8_time_init(cpuclk_hz); }
    pub inline fn ms() u32 { return ra8_time_ms(); }
    pub inline fn delayMs(duration_ms: u32) void { ra8_delay_ms(duration_ms); }
};

pub const secure_abi = struct {
    extern fn ra8_secure_memzero(ptr: ?*anyopaque, len: usize) callconv(.c) void;
    pub inline fn memzero(ptr: ?*anyopaque, len: usize) void { ra8_secure_memzero(ptr, len); }
};

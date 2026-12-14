//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig facade over the `ra8_core` static archive (`libra8_core_zig.a` on
//! host, `libra8_core.a` on freestanding ARM). Every symbol declared here binds
//! via C ABI externs to the single linked archive instance so stateful modules
//! (`pin_validator`, `crashlog`) share one backing store across C and Zig.

const builtin = @import("builtin");
const fault_crashlog = @import("fault_crashlog");
const fault_record = @import("fault_record");

/// Canonical `ra8_err_t` constants (C23 `uint16_t` enum values from `ra8_err.h`).
pub const err = struct {
    pub const ok: u16 = 0;
    pub const fail: u16 = 0x101;
    pub const no_mem: u16 = 0x102;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const invalid_size: u16 = 0x105;
    pub const not_found: u16 = 0x106;
    pub const not_supported: u16 = 0x107;
    pub const timeout: u16 = 0x108;
    pub const busy: u16 = 0x109;
    pub const not_initialized: u16 = 0x10F;
    pub const hw_init_failed: u16 = 0x201;
    pub const hw_timeout: u16 = 0x203;
    pub const gpio_conflict: u16 = 0x205;
    pub const crc_mismatch: u16 = 0x405;
    pub const nack: u16 = 0x407;
    pub const validation_failed: u16 = 0x501;
    pub const null_ptr: u16 = 0x504;
};

pub const boot_region = struct {
    extern fn ra8_boot_zero_region(start: ?*anyopaque, end: ?*const anyopaque) callconv(.c) u16;
    extern fn ra8_boot_zero_sdram_bss() callconv(.c) u16;
    extern fn ra8_boot_test_sdram_window(out_bytes: ?*usize) callconv(.c) ?[*]u8;

    pub fn zeroRegion(start: ?*anyopaque, end: ?*const anyopaque) u16 {
        return ra8_boot_zero_region(start, end);
    }

    pub fn zeroSdramBss() u16 {
        return ra8_boot_zero_sdram_bss();
    }

    pub fn testSdramWindow(out_bytes: ?*usize) ?[*]u8 {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("boot_region.testSdramWindow is off-target only");
        }
        return ra8_boot_test_sdram_window(out_bytes);
    }
};

pub const crashlog = struct {
    pub const Record = fault_crashlog.Record;
    pub const ExceptionLast = fault_record.Last;
    pub const ExceptionFrame = fault_record.Frame;
    pub const ExceptionDiagnostics = fault_record.Diagnostics;
    pub const magic_valid: u32 = fault_crashlog.magic.valid;
    pub const exc_magic_valid: u32 = fault_record.magic.valid;
    pub const loop_threshold: u32 = fault_crashlog.limits.loop_threshold;
    pub const reserve_bytes: u32 = fault_crashlog.limits.reserve_bytes;

    extern fn ra8_crashlog_install() callconv(.c) void;
    extern fn ra8_crashlog_record_fault(decoded: ?*const volatile ExceptionLast) callconv(.c) void;
    extern fn ra8_crashlog_peek(out: ?*Record) callconv(.c) bool;
    extern fn ra8_crashlog_claim() callconv(.c) void;
    extern fn ra8_crashlog_safe_mode_requested() callconv(.c) bool;
    extern fn ra8_crashlog_test_record() callconv(.c) *volatile Record;
    extern fn ra8_crashlog_test_wipe() callconv(.c) void;

    pub fn install() void {
        ra8_crashlog_install();
    }

    pub fn recordFault(decoded: ?*const volatile ExceptionLast) void {
        ra8_crashlog_record_fault(decoded);
    }

    pub fn peek(out: ?*Record) bool {
        return ra8_crashlog_peek(out);
    }

    pub fn claim() void {
        ra8_crashlog_claim();
    }

    pub fn safeModeRequested() bool {
        return ra8_crashlog_safe_mode_requested();
    }

    pub fn testRecord() *volatile Record {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("crashlog.testRecord is off-target only");
        }
        return ra8_crashlog_test_record();
    }

    pub fn testWipe() void {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("crashlog.testWipe is off-target only");
        }
        ra8_crashlog_test_wipe();
    }
};

pub const error_interface = struct {
    pub const ErrorInterface = extern struct {
        report: ?*const fn (ctx: ?*anyopaque, tag: ?[*:0]const u8, msg: ?[*:0]const u8, err: u16) callconv(.c) void,
        ctx: ?*anyopaque,
    };

    pub extern const g_ra8_error_sink_log: ErrorInterface;

    pub fn logSink() *const ErrorInterface {
        return &g_ra8_error_sink_log;
    }
};

pub const infrastructure = struct {
    extern fn ra8_infrastructure_init() callconv(.c) void;
    extern fn ra8_stack_canary_check() callconv(.c) u16;

    pub fn init() void {
        ra8_infrastructure_init();
    }

    pub fn stackCanaryCheck() u16 {
        return ra8_stack_canary_check();
    }
};

pub const pin_validator = struct {
    extern fn ra8_pin_validator_claim(pin: u16, owner: ?[*:0]const u8) callconv(.c) c_int;
    extern fn ra8_pin_validator_release(pin: u16) callconv(.c) c_int;
    extern fn ra8_pin_validator_is_claimed(pin: u16) callconv(.c) bool;
    extern fn ra8_pin_validator_reset() callconv(.c) void;

    pub fn claim(pin: u16, owner: ?[*:0]const u8) u16 {
        return @intCast(ra8_pin_validator_claim(pin, owner));
    }

    pub fn release(pin: u16) u16 {
        return @intCast(ra8_pin_validator_release(pin));
    }

    pub fn isClaimed(pin: u16) bool {
        return ra8_pin_validator_is_claimed(pin);
    }

    pub fn reset() void {
        ra8_pin_validator_reset();
    }
};

pub const sbrk = struct {
    extern fn _sbrk(incr: isize) callconv(.c) ?*anyopaque;

    pub fn trap(incr: isize) ?*anyopaque {
        return _sbrk(incr);
    }
};

pub const secure = struct {
    extern fn ra8_ct_equal(a: ?*const anyopaque, b: ?*const anyopaque, len: usize) callconv(.c) bool;
    extern fn ra8_secure_memzero(ptr: ?*anyopaque, len: usize) callconv(.c) void;

    pub fn ctEqual(a: ?*const anyopaque, b: ?*const anyopaque, len: usize) bool {
        return ra8_ct_equal(a, b, len);
    }

    pub fn memzero(ptr: ?*anyopaque, len: usize) void {
        ra8_secure_memzero(ptr, len);
    }
};

pub const time_interface = struct {
    pub const TimeInterface = extern struct {
        now_ms: ?*const fn (ctx: ?*anyopaque) callconv(.c) u32,
        delay_ms: ?*const fn (ctx: ?*anyopaque, ms: u32) callconv(.c) void,
        ctx: ?*anyopaque,
    };

    pub extern const g_ra8_time_interface_systick: TimeInterface;

    pub fn systick() *const TimeInterface {
        return &g_ra8_time_interface_systick;
    }
};

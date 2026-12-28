//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! COMPAT(@fw-final-integrator): thin archive-singleton facade kept ONLY while
//! `build/workspace/custom_pkgs.zig` wires `zig_api_mod` into `fw_core` and
//! external libraries still share singleton backing stores (`pin_validator`,
//! `crashlog`, `boot_region`, `infrastructure`, `sbrk`, `error_interface`,
//! `time_interface`) through the linked static archive.
//!
//! Stateless modules (`err`, `decomp`, `secure`, `di`) bypass this file
//! completely in `src/fw_core.zig`.

const builtin = @import("builtin");
const fault_crashlog = @import("fault_crashlog");
const fault_record = @import("fault_record");

pub const boot_region = struct {
    extern fn ra8_boot_zero_region(start: ?*anyopaque, end: ?*const anyopaque) callconv(.c) u16;
    extern fn ra8_boot_zero_sdram_bss() callconv(.c) u16;
    extern fn ra8_boot_test_sdram_window(out_bytes: ?*usize) callconv(.c) ?[*]u8;

    pub inline fn zeroRegion(start: ?*anyopaque, end: ?*const anyopaque) u16 {
        return ra8_boot_zero_region(start, end);
    }

    pub inline fn zeroSdramBss() u16 {
        return ra8_boot_zero_sdram_bss();
    }

    pub inline fn testSdramWindow(out_bytes: ?*usize) ?[*]u8 {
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

    pub inline fn install() void {
        ra8_crashlog_install();
    }

    pub inline fn recordFault(decoded: ?*const volatile ExceptionLast) void {
        ra8_crashlog_record_fault(decoded);
    }

    pub inline fn peek(out: ?*Record) bool {
        return ra8_crashlog_peek(out);
    }

    pub inline fn claim() void {
        ra8_crashlog_claim();
    }

    pub inline fn safeModeRequested() bool {
        return ra8_crashlog_safe_mode_requested();
    }

    pub inline fn testRecord() *volatile Record {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("crashlog.testRecord is off-target only");
        }
        return ra8_crashlog_test_record();
    }

    pub inline fn testWipe() void {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("crashlog.testWipe is off-target only");
        }
        ra8_crashlog_test_wipe();
    }
};

/// COMPAT(@fw-final-integrator): prefer `fw_core.ErrorSink` / `fw_core.Assert`.
pub const error_interface = struct {
    pub const ErrorInterface = extern struct {
        report: ?*const fn (ctx: ?*anyopaque, tag: ?[*:0]const u8, msg: ?[*:0]const u8, err: u16) callconv(.c) void,
        ctx: ?*anyopaque,
    };

    pub extern const g_ra8_error_sink_log: ErrorInterface;

    pub inline fn logSink() *const ErrorInterface {
        return &g_ra8_error_sink_log;
    }
};

pub const infrastructure = struct {
    extern fn ra8_infrastructure_init() callconv(.c) void;
    extern fn ra8_stack_canary_check() callconv(.c) u16;

    pub inline fn init() void {
        ra8_infrastructure_init();
    }

    pub inline fn stackCanaryCheck() u16 {
        return ra8_stack_canary_check();
    }
};

pub const pin_validator = struct {
    extern fn ra8_pin_validator_claim(pin: u16, owner: ?*const anyopaque) callconv(.c) u16;
    extern fn ra8_pin_validator_release(pin: u16) callconv(.c) u16;
    extern fn ra8_pin_validator_is_claimed(pin: u16) callconv(.c) bool;
    extern fn ra8_pin_validator_reset() callconv(.c) void;

    pub inline fn claim(pin: u16, owner: ?*const anyopaque) u16 {
        return ra8_pin_validator_claim(pin, owner);
    }

    pub inline fn release(pin: u16) u16 {
        return ra8_pin_validator_release(pin);
    }

    pub inline fn isClaimed(pin: u16) bool {
        return ra8_pin_validator_is_claimed(pin);
    }

    pub inline fn reset() void {
        ra8_pin_validator_reset();
    }
};

pub const sbrk = struct {
    extern fn _sbrk(incr: isize) callconv(.c) ?*anyopaque;

    pub inline fn trap(incr: isize) ?*anyopaque {
        return _sbrk(incr);
    }
};

/// COMPAT(@fw-final-integrator): prefer `fw_core.Clock`.
pub const time_interface = struct {
    pub const TimeInterface = extern struct {
        now_ms: ?*const fn (ctx: ?*anyopaque) callconv(.c) u32,
        delay_ms: ?*const fn (ctx: ?*anyopaque, ms: u32) callconv(.c) void,
        ctx: ?*anyopaque,
    };

    pub extern const g_ra8_time_interface_systick: TimeInterface;

    pub inline fn systick() *const TimeInterface {
        return &g_ra8_time_interface_systick;
    }
};

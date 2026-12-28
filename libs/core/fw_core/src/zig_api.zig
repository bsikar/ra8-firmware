//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig `fw_core` runtime facade (zero `export fn`, zero `extern fn`).

const builtin = @import("builtin");
const fault_crashlog = @import("fault_crashlog");
const fault_record = @import("fault_record");

pub const runtime = @import("core_runtime.zig");
pub const di = @import("di.zig");

pub const boot_region = struct {
    pub inline fn zeroRegion(start: ?*anyopaque, end: ?*const anyopaque) u16 {
        return runtime.boot_region.zeroRegion(start, end);
    }

    pub inline fn zeroSdramBss() u16 {
        return runtime.boot_region.zeroSdramBss();
    }

    pub inline fn testSdramWindow(out_bytes: ?*usize) ?[*]u8 {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("boot_region.testSdramWindow is off-target only");
        }
        return runtime.boot_region.testSdramWindow(out_bytes);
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

    pub const PersistFn = *const fn (decoded: *const volatile ExceptionLast) void;
    pub const PersistRegistrarFn = *const fn (hook: ?PersistFn) void;

    const on_target = builtin.target.os.tag == .freestanding;
    const storage = if (on_target) struct {
        pub var cell: Record linksection(".noinit") = undefined;
    } else struct {
        pub var cell: Record = .{};
    };

    const rec: *volatile Record = &storage.cell;
    var persist_registrar: ?PersistRegistrarFn = null;

    pub fn setPersistRegistrar(registrar: ?PersistRegistrarFn) void {
        persist_registrar = registrar;
    }

    fn persistCallback(decoded: *const volatile ExceptionLast) void {
        fault_crashlog.recordFault(rec, decoded);
    }

    pub fn install() void {
        if (persist_registrar) |reg| reg(&persistCallback);
    }

    pub fn recordFault(decoded: ?*const volatile ExceptionLast) void {
        const snapshot = decoded orelse return;
        fault_crashlog.recordFault(rec, snapshot);
    }

    pub fn peek(out: ?*Record) bool {
        const slot = out orelse return false;
        return fault_crashlog.peek(rec, slot);
    }

    pub fn claim() void {
        fault_crashlog.claim(rec);
    }

    pub fn safeModeRequested() bool {
        return fault_crashlog.safeModeRequested(rec);
    }

    pub fn testRecord() *volatile Record {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("crashlog.testRecord is off-target only");
        }
        return rec;
    }

    pub fn testWipe() void {
        if (builtin.target.os.tag == .freestanding) {
            @compileError("crashlog.testWipe is off-target only");
        }
        fault_crashlog.wipe(rec);
    }
};

pub const error_interface = struct {
    pub const ErrorInterface = runtime.error_sink.Interface;

    pub inline fn logSink() *const ErrorInterface {
        return &runtime.error_sink.log_sink;
    }
};

pub const infrastructure = struct {
    pub inline fn init() void {
        runtime.infrastructure.init();
    }

    pub inline fn stackCanaryCheck() u16 {
        return runtime.infrastructure.stackCanaryCheck();
    }
};

pub const pin_validator = struct {
    pub inline fn claim(pin: u16, owner: ?*const anyopaque) u16 {
        return runtime.pin_validator.claim(pin, owner);
    }

    pub inline fn release(pin: u16) u16 {
        return runtime.pin_validator.release(pin);
    }

    pub inline fn isClaimed(pin: u16) bool {
        return runtime.pin_validator.isClaimed(pin);
    }

    pub inline fn reset() void {
        runtime.pin_validator.reset();
    }
};

pub const sbrk = struct {
    pub inline fn trap(incr: isize) ?*anyopaque {
        return runtime.sbrk.trap(incr);
    }
};

pub const time_interface = struct {
    pub const TimeInterface = runtime.time_interface.TimeInterface;

    pub inline fn systick() *const TimeInterface {
        return &runtime.time_interface.systick;
    }
};

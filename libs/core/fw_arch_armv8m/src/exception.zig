//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI exports.
//!
//! This is the fault path itself, so the ORDER below is the contract, not a
//! style choice:
//!
//!   1. Everything goes into the fixed-SRAM snapshot FIRST, before any call
//!      that could itself fault, and `magic` is written last. A secondary
//!      fault inside the log backend then costs the log line, never the
//!      record.
//!   2. The persistence hook runs next, while the snapshot is complete and
//!      nothing risky has run yet, so a field unit's post-mortem survives
//!      the coming reset (see `crashlog.zig`).
//!   3. Logging is best effort and strictly after both.
//!   4. The halt is last, and on target it is the named `wfi` loop rather
//!      than `ra8_fatal_error`: that path issues `bkpt #0`, which on a board
//!      with no debugger attached re-enters HardFault and escalates to
//!      LOCKUP at PC=0xEFFFFFFE. Host builds keep the overridable fatal hook
//!      so `tests/misc/tests/ra8_exception.zig` can trap/longjmp out.
//!
//! Every write to the snapshot goes through a volatile pointer, which is
//! what stops the compiler folding the invalidate-then-validate window that
//! ordering depends on.

const halt = @import("fault_halt");
const decode = @import("fault_decode");
const record = @import("fault_record");
const scb = @import("fault_scb");
const arch_options = @import("arch_options");

pub const Last = record.Last;
pub const Frame = record.Frame;
pub const Diagnostics = record.Diagnostics;

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
pub const ErrorLogValFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;
pub const FatalErrorFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8, err: u32) noreturn;

var log_error_hook: ?ErrorLogFn = null;
var log_error_val_hook: ?ErrorLogValFn = null;
var fatal_error_hook: ?FatalErrorFn = null;

pub fn setLogErrorHook(hook: ?ErrorLogFn) void {
    log_error_hook = hook;
}

pub fn setLogErrorValHook(hook: ?ErrorLogValFn) void {
    log_error_val_hook = hook;
}

pub fn setFatalErrorHook(hook: ?FatalErrorFn) void {
    fatal_error_hook = hook;
}

fn emitError(tag_str: [*:0]const u8, message: [*:0]const u8) void {
    if (log_error_hook) |hook| {
        hook(tag_str, message);
        return;
    }
    if (comptime arch_options.has_fw_core) {
        @import("fw_core").log.emitError(tag_str, message);
    }
}

fn emitErrorVal(tag_str: [*:0]const u8, message: [*:0]const u8, value: u32) void {
    if (log_error_val_hook) |hook| {
        hook(tag_str, message, value);
        return;
    }
    if (comptime arch_options.has_fw_core) {
        @import("fw_core").log.emitErrorVal(tag_str, message, value);
    }
}

fn fatalError(tag_str: [*:0]const u8, message: [*:0]const u8, err: u32) noreturn {
    if (fatal_error_hook) |hook| hook(tag_str, message, err);
    if (comptime arch_options.has_fw_core) {
        @import("fw_core").fatal.fatalError(tag_str, message, err);
    }
    @panic("ra8_fatal_error");
}

const tag: [*:0]const u8 = "EXC";

/// Pure-Zig post-decode persistence sink invoked after the SRAM snapshot is complete.
pub const PersistFn = *const fn (decoded: *const volatile record.Last) void;

/// Permanent ARMv8-M linker/debugger symbol: the one fixed-SRAM fault snapshot,
/// at a linker-stable address a debugger or emulator reads by name with zero
/// code running.
pub export var g_ra8_exception_last: record.Last = .{};

/// The snapshot as the fault path touches it: every access volatile, so the
/// write order survives optimisation.
const last: *volatile record.Last = &g_ra8_exception_last;

/// ICU cause staged by the NMI entry point for the common path to fold in.
///
/// `ra8_exception_report` owns the snapshot write order, so the NMI entry
/// cannot write the record directly without racing it. A plain SRAM store
/// here cannot fault; the common path copies it into the record and clears
/// the stage so a later non-NMI record never inherits a stale cause.
var nmi_stage: u32 = 0;
const nmi_stage_cell: *volatile u32 = &nmi_stage;

/// Registered sink, or null when disarmed. Lives in `.bss`, zeroed by every
/// reset, so a consumer re-arms it early on each boot. Left null unless an
/// app opts into persistence, so the default fault path pulls in no
/// crash-log code.
var persist: ?PersistFn = null;

pub fn setPersistHook(hook: ?PersistFn) void {
    persist = hook;
}

pub fn captureDiagnostics(out: ?*record.Diagnostics) void {
    // A null argument is tolerated and returns silently: the fault path must
    // never log from here.
    const slot = out orelse return;
    const fs = scb.readFaultStatus();
    slot.* = record.diagnosticsFrom(
        fs.cfsr,
        fs.hfsr,
        fs.dfsr,
        fs.mmfar,
        fs.bfar,
        fs.afsr,
        fs.sfsr,
        fs.sfar,
    );
}

/// Best-effort dump of a captured record. Runs strictly after the snapshot
/// is complete, so a secondary fault in the log backend can no longer lose
/// the record. On the default ITM backend a fault context drops every byte;
/// a registered byte sink still emits.
/// Emit a decoded fault dump through any Zig logger providing `err` and `errVal`
/// (e.g. `fw_core.Logger` or a comptime test double).
pub fn logFaultDumpWith(
    logger: anytype,
    frame: ?*const record.Frame,
    exc_number: u32,
    diag: *const record.Diagnostics,
    nmisr: u32,
) void {
    const tag_slice: []const u8 = "EXC";
    logger.errVal(tag_slice, "exception", exc_number);

    if (frame) |f| {
        logger.errVal(tag_slice, "stacked_pc", f.pc);
        logger.errVal(tag_slice, "lr  ", f.lr);
        logger.errVal(tag_slice, "xpsr", f.xpsr);
        logger.errVal(tag_slice, "r0  ", f.r0);
        logger.errVal(tag_slice, "r1  ", f.r1);
        logger.errVal(tag_slice, "r2  ", f.r2);
        logger.errVal(tag_slice, "r3  ", f.r3);
        logger.errVal(tag_slice, "r12 ", f.r12);
    }

    logger.errVal(tag_slice, "cfsr ", diag.cfsr);
    for (decode.causes) |cause| {
        if (cause.asserted(diag.cfsr)) logger.err(tag_slice, cause.message);
    }
    if (decode.mmFaultAddress(diag.cfsr, diag.mmfar)) |address| {
        logger.errVal(tag_slice, "mm_fault_addr", address);
    }
    if (decode.busFaultAddress(diag.cfsr, diag.bfar)) |address| {
        logger.errVal(tag_slice, "bus_fault_addr", address);
    }
    logger.errVal(tag_slice, "hfsr ", diag.hfsr);
    logger.errVal(tag_slice, "sfsr ", diag.sfsr);
    logger.errVal(tag_slice, "sfar ", diag.sfar);
    if (exc_number == record.exc.nmi) {
        logger.errVal(tag_slice, "nmisr", nmisr);
    }
}

fn logFaultDump(
    frame: ?*const record.Frame,
    exc_number: u32,
    diag: *const record.Diagnostics,
    nmisr: u32,
) void {
    const CompatSink = struct {
        pub fn err(_: @This(), _: []const u8, message: [:0]const u8) void {
            emitError(tag, message.ptr);
        }
        pub fn errVal(_: @This(), _: []const u8, message: [:0]const u8, value: u32) void {
            emitErrorVal(tag, message.ptr, value);
        }
    };
    logFaultDumpWith(CompatSink{}, frame, exc_number, diag, nmisr);
}

/// Step 1: capture EVERYTHING into fixed SRAM before any call that might
/// itself fault, so a debugger can still recover the original fault context
/// even if the log backend, ITM, or anything else takes a secondary fault.
fn snapshot(frame: ?*const record.Frame, exc_number: u32) record.Diagnostics {
    last.magic = 0;
    last.exc_number = exc_number;
    last.frame_ptr = @intFromPtr(frame);
    if (frame) |f| last.frame = f.*;

    var diag: record.Diagnostics = undefined;
    captureDiagnostics(&diag);
    last.diag = diag;

    last.nmisr = nmi_stage_cell.*;
    nmi_stage_cell.* = 0;
    last.magic = record.magic.valid;
    return diag;
}

/// Permanent ARMv8-M ISR vector entry point called from assembly fault
/// handlers (`vector_table.zig`, `secure_exception.zig`) following AAPCS.
pub export fn ra8_exception_report(
    frame: ?*const record.Frame,
    exc_number: u32,
) callconv(.c) noreturn {
    const diag = snapshot(frame, exc_number);

    // Step 1b: persist the completed snapshot across the coming reset, if a
    // sink is armed. A plain SRAM copy, so it is fault-context safe.
    if (persist) |hook| hook(last);

    // Step 2: best-effort logging, strictly after the snapshot.
    logFaultDump(frame, exc_number, &diag, last.nmisr);

    // Step 3: halt at a named symbol on target; through the injectable/weak
    // fatal hook on host so unit tests can trap/longjmp out.
    if (comptime halt.on_target) halt.spin();
    fatalError(tag, "fault", exc_number);
}

/// Permanent ARMv8-M ISR vector entry point called from the assembly NMI
/// handler (`nmi_exception.zig`) following AAPCS.
pub export fn ra8_exception_report_nmi(
    frame: ?*const record.Frame,
    nmisr: u32,
) callconv(.c) noreturn {
    // Plain SRAM store first (it cannot fault), so even a secondary fault
    // inside the common path leaves the cause recoverable: the stage is
    // copied into the record before `magic` is set.
    nmi_stage_cell.* = nmisr;
    ra8_exception_report(frame, record.exc.nmi);
}

test "record layouts match the fixed-SRAM fault ABI" {
    try testing.expectEqual(@as(usize, 32), @sizeOf(record.Frame));
    try testing.expectEqual(@as(usize, 32), @sizeOf(record.Diagnostics));
    try testing.expectEqual(@as(usize, 0), @offsetOf(record.Last, "magic"));
    try testing.expectEqual(@as(usize, 4), @offsetOf(record.Last, "exc_number"));
    try testing.expectEqual(@as(usize, 8), @offsetOf(record.Last, "frame"));
    try testing.expectEqual(@as(usize, 40), @offsetOf(record.Last, "diag"));
}

test "diagnosticsFrom puts bfar before mmfar, which is not the SCB order" {
    const diag = record.diagnosticsFrom(1, 2, 3, 4, 5, 6, 7, 8);
    try testing.expectEqual(@as(u32, 4), diag.mmfar);
    try testing.expectEqual(@as(u32, 5), diag.bfar);
    try testing.expect(@offsetOf(record.Diagnostics, "bfar") < @offsetOf(record.Diagnostics, "mmfar"));
    try testing.expect(@offsetOf(scb.FaultStatus, "mmfar") < @offsetOf(scb.FaultStatus, "bfar"));
}

test "CFSR decoder names every asserted cause in architectural order" {
    const cfsr: u32 = (1 << 0) | (1 << 9) | (1 << 25);
    const expected = [_][]const u8{
        "cause=IACCVIOL",
        "cause=PRECISERR",
        "cause=DIVBYZERO",
    };

    var index: usize = 0;
    for (decode.causes) |cause| {
        if (!cause.asserted(cfsr)) continue;
        try testing.expect(index < expected.len);
        try testing.expectEqualStrings(expected[index], cause.message);
        index += 1;
    }
    try testing.expectEqual(expected.len, index);
}

test "CFSR cause masks are unique and exclude address validity bits" {
    var seen: u32 = 0;
    for (decode.causes) |cause| {
        try testing.expectEqual(@as(u32, 0), seen & cause.mask);
        seen |= cause.mask;
    }
    try testing.expectEqual(@as(u32, 0), seen & (decode.valid.mmfar | decode.valid.bfar));
}

test "fault addresses are present only when CFSR marks them valid" {
    const mmfar: u32 = 0x2000_1234;
    const bfar: u32 = 0x3000_5678;

    try testing.expectEqual(@as(?u32, null), decode.mmFaultAddress(1 << 1, mmfar));
    try testing.expectEqual(@as(?u32, null), decode.busFaultAddress(1 << 9, bfar));
    try testing.expectEqual(@as(?u32, mmfar), decode.mmFaultAddress(decode.valid.mmfar, mmfar));
    try testing.expectEqual(@as(?u32, bfar), decode.busFaultAddress(decode.valid.bfar, bfar));
}

test "SCB addresses match the Arm v8-M PPB window" {
    try testing.expectEqual(@as(usize, 0xE000_ED08), scb.addr.vtor);
    try testing.expectEqual(@as(usize, 0xE000_ED28), scb.addr.cfsr);
    try testing.expectEqual(@as(usize, 0xE000_ED2C), scb.addr.hfsr);
    try testing.expectEqual(@as(usize, 0xE000_ED30), scb.addr.dfsr);
    try testing.expectEqual(@as(usize, 0xE000_ED34), scb.addr.mmfar);
    try testing.expectEqual(@as(usize, 0xE000_ED38), scb.addr.bfar);
    try testing.expectEqual(@as(usize, 0xE000_ED3C), scb.addr.afsr);
    try testing.expectEqual(@as(usize, 0xE000_EDE4), scb.addr.sfsr);
    try testing.expectEqual(@as(usize, 0xE000_EDE8), scb.addr.sfar);
    try testing.expectEqual(@as(usize, 0xE000_EDFC), scb.addr.demcr);
}

test "TRCENA is DEMCR bit 24" {
    try testing.expectEqual(@as(u32, 0x0100_0000), scb.bits.demcr_trcena);
}

const testing = @import("std").testing;

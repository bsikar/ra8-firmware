//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig cross-reset crashlog unit (zero `export fn`, zero `extern fn`).
//! Preserves permanent `.noinit` linker section boundary on target builds.

const builtin = @import("builtin");

pub const crashlog = @import("fault_crashlog");
pub const record = @import("fault_record");

pub const on_target = builtin.target.os.tag == .freestanding;

const storage = if (on_target) struct {
    pub var cell: crashlog.Record linksection(".noinit") = undefined;
} else struct {
    pub var cell: crashlog.Record = .{};
};

const rec: *volatile crashlog.Record = &storage.cell;

pub const PersistFn = *const fn (decoded: *const volatile record.Last) void;
pub const PersistRegistrarFn = *const fn (hook: ?PersistFn) void;

pub var persist_registrar: ?PersistRegistrarFn = null;

fn persistCallback(decoded: *const volatile record.Last) void {
    crashlog.recordFault(rec, decoded);
}

pub fn install() void {
    if (persist_registrar) |reg| reg(&persistCallback);
}

pub fn recordFault(decoded: ?*const volatile record.Last) void {
    const snapshot = decoded orelse return;
    crashlog.recordFault(rec, snapshot);
}

pub fn peek(out: ?*crashlog.Record) bool {
    const slot = out orelse return false;
    return crashlog.peek(rec, slot);
}

pub fn claim() void {
    crashlog.claim(rec);
}

pub fn safeModeRequested() bool {
    return crashlog.safeModeRequested(rec);
}

pub fn testRecord() *volatile crashlog.Record {
    return rec;
}

pub fn testWipe() void {
    crashlog.wipe(rec);
}

test "record layouts match the C header" {
    try testing.expectEqual(@as(usize, 32), @sizeOf(record.Frame));
    try testing.expectEqual(@as(usize, 32), @sizeOf(record.Diagnostics));
    try testing.expectEqual(@as(usize, 0), @offsetOf(record.Last, "magic"));
    try testing.expectEqual(@as(usize, 4), @offsetOf(record.Last, "exc_number"));
    try testing.expectEqual(@as(usize, 8), @offsetOf(record.Last, "frame"));
    try testing.expectEqual(@as(usize, 40), @offsetOf(record.Last, "diag"));
}

test "the crash record fits the linker reserve with magic and crc outside the payload" {
    try testing.expect(@sizeOf(crashlog.Record) <= crashlog.limits.reserve_bytes);
    try testing.expectEqual(@as(usize, 0), @offsetOf(crashlog.Record, "magic"));
    try testing.expectEqual(@as(usize, 4), @offsetOf(crashlog.Record, "crc"));
    try testing.expectEqual(@as(usize, 8), @offsetOf(crashlog.Record, "boot_loops"));
}

// ---- the CRC --------------------------------------------------------------

test "crc32 matches known reflected CRC-32 vectors" {
    try testing.expectEqual(@as(u32, 0), crc32.compute(""));
    try testing.expectEqual(@as(u32, 0xCBF4_3926), crc32.compute("123456789"));
    try testing.expectEqual(@as(u32, 0x414F_A339), crc32.compute("The quick brown fox jumps over the lazy dog"));
}

test "crc32 agrees with the standard implementation on record-sized data" {
    var bytes: [128]u8 = undefined;
    for (&bytes, 0..) |*b, i| b.* = @truncate(i *% 7 +% 3);
    try testing.expectEqual(std.hash.Crc32.hash(&bytes), crc32.compute(&bytes));
}

// ---- validity -------------------------------------------------------------

test "a zeroed record is not valid" {
    var test_rec = emptyRecord();
    try testing.expect(!crashlog.isValid(&test_rec));
}

test "a recorded fault validates and reads back" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x0800_1234);
    crashlog.recordFault(&test_rec, &fault);

    try testing.expect(crashlog.isValid(&test_rec));
    try testing.expectEqual(crashlog.magic.valid, test_rec.magic);
    try testing.expectEqual(@as(u32, 1), test_rec.boot_loops);

    var out = emptyRecord();
    try testing.expect(crashlog.peek(&test_rec, &out));
    try testing.expectEqual(@as(u32, 0x0800_1234), out.fault.frame.pc);
    try testing.expectEqual(@as(u32, 0xDEAD_BEEF), out.fault.frame.lr);
}

test "the magic alone does not validate a record" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x1000);
    crashlog.recordFault(&test_rec, &fault);
    test_rec.crc +%= 1;
    try testing.expect(!crashlog.isValid(&test_rec));
    try testing.expect(!crashlog.peek(&test_rec, &test_rec));
}

test "the crc alone does not validate a record" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x1000);
    crashlog.recordFault(&test_rec, &fault);
    test_rec.magic = 0;
    try testing.expect(!crashlog.isValid(&test_rec));
}

test "a payload edit after the write invalidates the record" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x2000);
    crashlog.recordFault(&test_rec, &fault);
    test_rec.fault.frame.pc = 0x3000;
    try testing.expect(!crashlog.isValid(&test_rec));
}

// ---- the loop counter -----------------------------------------------------

test "boot_loops counts consecutive recorded faults" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x4000);
    for (1..6) |expected| {
        crashlog.recordFault(&test_rec, &fault);
        try testing.expectEqual(@as(u32, @intCast(expected)), test_rec.boot_loops);
    }
}

test "boot_loops saturates instead of wrapping past the threshold" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x5000);
    crashlog.recordFault(&test_rec, &fault);
    test_rec.boot_loops = crashlog.limits.loops_max;
    test_rec.crc = crashlog.payloadCrc(&test_rec);

    crashlog.recordFault(&test_rec, &fault);
    try testing.expectEqual(crashlog.limits.loops_max, test_rec.boot_loops);
    try testing.expect(crashlog.isValid(&test_rec));
}

test "an invalid prior record restarts the count at one" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x6000);
    crashlog.recordFault(&test_rec, &fault);
    crashlog.recordFault(&test_rec, &fault);
    try testing.expectEqual(@as(u32, 2), test_rec.boot_loops);

    test_rec.magic = 0xFFFF_FFFF; // cold-boot SRAM garbage
    crashlog.recordFault(&test_rec, &fault);
    try testing.expectEqual(@as(u32, 1), test_rec.boot_loops);
}

// ---- safe mode and claim --------------------------------------------------

test "safe mode is requested only once the count exceeds the threshold" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x7000);
    for (0..crashlog.limits.loop_threshold) |_| {
        crashlog.recordFault(&test_rec, &fault);
        try testing.expect(!crashlog.safeModeRequested(&test_rec));
    }
    crashlog.recordFault(&test_rec, &fault);
    try testing.expect(crashlog.safeModeRequested(&test_rec));
}

test "claim clears the record and the guard" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x8000);
    for (0..5) |_| crashlog.recordFault(&test_rec, &fault);
    try testing.expect(crashlog.safeModeRequested(&test_rec));

    crashlog.claim(&test_rec);
    try testing.expect(!crashlog.isValid(&test_rec));
    try testing.expect(!crashlog.safeModeRequested(&test_rec));
    try testing.expectEqual(@as(u32, 0), test_rec.boot_loops);

    // A claim is not a wipe: the post-mortem payload is still readable by a
    // debugger, it just no longer validates.
    try testing.expectEqual(@as(u32, 0x8000), test_rec.fault.frame.pc);
}

test "wipe zeroes every byte of the record" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0x9000);
    crashlog.recordFault(&test_rec, &fault);
    crashlog.wipe(&test_rec);

    const bytes: [*]const u8 = @ptrCast(&test_rec);
    for (bytes[0..@sizeOf(crashlog.Record)]) |byte| {
        try testing.expectEqual(@as(u8, 0), byte);
    }
}

test "peek leaves the stored record untouched" {
    var test_rec = emptyRecord();
    const fault = sampleFault(0xA000);
    crashlog.recordFault(&test_rec, &fault);
    const before = test_rec;

    var out = emptyRecord();
    try testing.expect(crashlog.peek(&test_rec, &out));
    try testing.expectEqual(before.crc, test_rec.crc);
    try testing.expectEqual(before.magic, test_rec.magic);
    try testing.expectEqual(before.boot_loops, test_rec.boot_loops);
}

const std = @import("std");
const testing = std.testing;
const crc32 = @import("fault_crc32");

fn emptyRecord() crashlog.Record {
    return .{};
}

fn sampleFault(pc: u32) record.Last {
    var last: record.Last = .{};
    last.magic = record.magic.valid;
    last.exc_number = 3;
    last.frame.pc = pc;
    last.frame.lr = 0xDEAD_BEEF;
    last.diag.cfsr = 0x0000_0082;
    last.frame_ptr = 0x2000_1000;
    return last;
}

// ---- layouts the C ABI pins ----------------------------------------------

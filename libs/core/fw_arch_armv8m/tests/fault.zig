//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tests for the Armv8-M fault primitives: record layouts pinned by
//! the exception record ABI, CFSR cause decoding, and the SCB register window.

const std = @import("std");
const testing = std.testing;

const decode = @import("fault_decode");
const record = @import("fault_record");
const scb = @import("fault_scb");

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

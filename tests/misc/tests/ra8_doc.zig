// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_doc`.

const std = @import("std");
const err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");

const doc_probe_docr: u8 = 0xFF;
const doc_probe_dodir: u16 = 0xAAAA;
const doc_probe_dodsr0: u16 = 0x5555;
const ra8_doc_test_a: u16 = 0x1234;
const ra8_doc_test_b: u16 = 0x00FF;

fn docRegs() *volatile soc.doc.RDocRegs {
    return @ptrCast(soc.doc.ra8_doc());
}

test "doc init clears regs" {
    mocks.ra8_fake_mmap_reset();

    const reg = docRegs();
    reg.DOCR = doc_probe_docr;
    reg.DODIR = doc_probe_dodir;
    reg.DODSR0 = doc_probe_dodsr0;

    try std.testing.expectEqual(err.ok, hal.sys.doc.ra8_doc_init());
    try std.testing.expectEqual(@as(u8, 0), reg.DOCR);
    try std.testing.expectEqual(@as(u16, 0), reg.DODIR);
    try std.testing.expectEqual(@as(u16, 0), reg.DODSR0);
}

test "doc add16 programs the add-mode register trace" {
    mocks.ra8_fake_mmap_reset();

    var sum: u16 = 0;
    try std.testing.expectEqual(err.ok, hal.sys.doc.ra8_doc_add16(ra8_doc_test_a, ra8_doc_test_b, &sum));

    const reg = docRegs();
    try std.testing.expectEqual(@as(u8, soc.doc.ra8_doc_mode_add), reg.DOCR & @as(u8, soc.doc.ra8_doc_mask_oms));
    const dodir: *volatile u16 = @ptrCast(&reg.DODIR);
    try std.testing.expectEqual(ra8_doc_test_b, dodir.*);
    const dodsr0: *volatile u16 = @ptrCast(&reg.DODSR0);
    try std.testing.expectEqual(ra8_doc_test_a, dodsr0.*);
    try std.testing.expectEqual(ra8_doc_test_a, sum);
}

test "doc add16 null out" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.null_ptr, hal.sys.doc.ra8_doc_add16(1, 2, null));
}

test "doc sub16 programs the subtract-mode register trace" {
    mocks.ra8_fake_mmap_reset();

    var diff: u16 = 0;
    try std.testing.expectEqual(err.ok, hal.sys.doc.ra8_doc_sub16(ra8_doc_test_a, ra8_doc_test_b, &diff));

    const reg = docRegs();
    try std.testing.expectEqual(@as(u8, soc.doc.ra8_doc_mode_subtract), reg.DOCR & @as(u8, soc.doc.ra8_doc_mask_oms));
    const dodir: *volatile u16 = @ptrCast(&reg.DODIR);
    try std.testing.expectEqual(ra8_doc_test_b, dodir.*);
    const dodsr0: *volatile u16 = @ptrCast(&reg.DODSR0);
    try std.testing.expectEqual(ra8_doc_test_a, dodsr0.*);
    try std.testing.expectEqual(ra8_doc_test_a, diff);
}

test "doc sub16 null out" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.null_ptr, hal.sys.doc.ra8_doc_sub16(10, 4, null));
}

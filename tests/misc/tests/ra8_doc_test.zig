// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_doc.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const hal = @import("ra8_hal");
const soc = @import("soc_ra8");

const k_doc_probe_docr: u8 = 0xFF;
const k_doc_probe_dodir: u16 = 0xAAAA;
const k_doc_probe_dodsr0: u16 = 0x5555;
const k_ra8_doc_test_a: u16 = 0x1234;
const k_ra8_doc_test_b: u16 = 0x00FF;

fn docRegs() *volatile soc.doc.r_doc_regs_t {
    return @ptrCast(soc.doc.ra8_doc());
}

test "doc init clears regs" {
    c.ra8_fake_mmap_reset();

    const reg = docRegs();
    reg.DOCR = k_doc_probe_docr;
    reg.DODIR = k_doc_probe_dodir;
    reg.DODSR0 = k_doc_probe_dodsr0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_init());
    try std.testing.expectEqual(@as(u8, 0), reg.DOCR);
    try std.testing.expectEqual(@as(u16, 0), reg.DODIR);
    try std.testing.expectEqual(@as(u16, 0), reg.DODSR0);
}

test "doc add16 programs the add-mode register trace" {
    c.ra8_fake_mmap_reset();

    var sum: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_add16(k_ra8_doc_test_a, k_ra8_doc_test_b, &sum));

    const reg = docRegs();
    try std.testing.expectEqual(@as(u8, soc.doc.k_ra8_doc_mode_add), reg.DOCR & @as(u8, soc.doc.k_ra8_doc_mask_oms));
    const dodir: *volatile u16 = @ptrCast(&reg.DODIR);
    try std.testing.expectEqual(k_ra8_doc_test_b, dodir.*);
    const dodsr0: *volatile u16 = @ptrCast(&reg.DODSR0);
    try std.testing.expectEqual(k_ra8_doc_test_a, dodsr0.*);
    try std.testing.expectEqual(k_ra8_doc_test_a, sum);
}

test "doc add16 null out" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.doc.ra8_doc_add16(1, 2, null));
}

test "doc sub16 programs the subtract-mode register trace" {
    c.ra8_fake_mmap_reset();

    var diff: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_sub16(k_ra8_doc_test_a, k_ra8_doc_test_b, &diff));

    const reg = docRegs();
    try std.testing.expectEqual(@as(u8, soc.doc.k_ra8_doc_mode_subtract), reg.DOCR & @as(u8, soc.doc.k_ra8_doc_mask_oms));
    const dodir: *volatile u16 = @ptrCast(&reg.DODIR);
    try std.testing.expectEqual(k_ra8_doc_test_b, dodir.*);
    const dodsr0: *volatile u16 = @ptrCast(&reg.DODSR0);
    try std.testing.expectEqual(k_ra8_doc_test_a, dodsr0.*);
    try std.testing.expectEqual(k_ra8_doc_test_a, diff);
}

test "doc sub16 null out" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.doc.ra8_doc_sub16(10, 4, null));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_doc_window.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const hal = @import("ra8_hal");
const soc = @import("soc_ra8");

const k_doc_wt_lower: u16 = 0x1000;
const k_doc_wt_upper: u16 = 0x2000;
const k_doc_wt_mid: u16 = 0x1800;
const k_doc_wt_bad_polarity: u8 = 2;

fn docRegs() *volatile soc.doc.r_doc_regs_t {
    return @ptrCast(soc.doc.ra8_doc());
}

fn prepWindow() void {
    c.ra8_fake_mmap_reset();
    _ = hal.sys.doc.ra8_doc_init();
}

test "doc set_window inside -> DOCR/DODSR0/DODSR1" {
    prepWindow();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_lower, k_doc_wt_upper, hal.sys.doc.window_inside),
    );

    const reg = docRegs();
    try std.testing.expectEqual(@as(u8, 0x40), reg.DOCR);
    const dodsr0: *volatile u16 = @ptrCast(&reg.DODSR0);
    const dodsr1: *volatile u16 = @ptrCast(&reg.DODSR1);
    try std.testing.expectEqual(k_doc_wt_lower, dodsr0.*);
    try std.testing.expectEqual(k_doc_wt_upper, dodsr1.*);
    try std.testing.expectEqual(@as(u8, 0), reg.DOSR & @as(u8, soc.doc.k_ra8_doc_mask_dopcf));
}

test "doc set_window outside -> DOCR DCSEL=101b" {
    prepWindow();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_lower, k_doc_wt_upper, hal.sys.doc.window_outside),
    );

    const reg = docRegs();
    try std.testing.expectEqual(@as(u8, 0x50), reg.DOCR);
}

test "doc window_compare: staged DOPCF set -> flag true + trace" {
    prepWindow();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_lower, k_doc_wt_upper, hal.sys.doc.window_inside),
    );

    const reg = docRegs();
    reg.DOSR = @as(u8, soc.doc.k_ra8_doc_mask_dopcf);

    var flag: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_window_compare(k_doc_wt_mid, &flag));
    try std.testing.expect(flag);
    const dodir: *volatile u16 = @ptrCast(&reg.DODIR);
    try std.testing.expectEqual(k_doc_wt_mid, dodir.*);
    try std.testing.expectEqual(@as(u8, soc.doc.k_ra8_doc_mask_dopcfcl), reg.DOSCR);
}

test "doc window_compare: DOSR clear -> flag false" {
    prepWindow();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_lower, k_doc_wt_upper, hal.sys.doc.window_inside),
    );

    const reg = docRegs();
    reg.DOSR = 0;

    var flag: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_window_compare(k_doc_wt_mid, &flag));
    try std.testing.expect(!flag);
}

test "doc window_compare: each call re-reads DOSR" {
    prepWindow();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_lower, k_doc_wt_upper, hal.sys.doc.window_inside),
    );

    const reg = docRegs();
    reg.DOSR = @as(u8, soc.doc.k_ra8_doc_mask_dopcf);
    var flag: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_window_compare(k_doc_wt_mid, &flag));
    try std.testing.expect(flag);

    reg.DOSR = 0;
    flag = true;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.doc.ra8_doc_window_compare(k_doc_wt_lower, &flag));
    try std.testing.expect(!flag);
}

test "doc set_window lower > upper -> k_ra8_err_invalid_arg" {
    prepWindow();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_upper, k_doc_wt_lower, hal.sys.doc.window_inside),
    );
}

test "doc set_window lower == upper -> k_ra8_err_invalid_arg" {
    prepWindow();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_lower, k_doc_wt_lower, hal.sys.doc.window_inside),
    );
}

test "doc set_window bad polarity -> k_ra8_err_invalid_arg" {
    prepWindow();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_lower, k_doc_wt_upper, @as(u8, k_doc_wt_bad_polarity)),
    );
}

test "doc window_compare null out_flag -> k_ra8_err_null_ptr" {
    prepWindow();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.doc.ra8_doc_set_window(k_doc_wt_lower, k_doc_wt_upper, hal.sys.doc.window_inside),
    );
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.doc.ra8_doc_window_compare(k_doc_wt_mid, null));
}

test "doc window_compare OMS!=0 -> k_ra8_err_invalid_state" {
    prepWindow();
    const reg = docRegs();
    reg.DOCR = @as(u8, soc.doc.k_ra8_doc_mode_add);

    var flag: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.sys.doc.ra8_doc_window_compare(k_doc_wt_mid, &flag));
}

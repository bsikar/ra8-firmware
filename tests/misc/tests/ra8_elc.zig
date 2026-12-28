// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_elc`.

const std = @import("std");
const c = @import("misc_part1_api");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const elc_probe_elsr: u16 = 0x123;
const ra8_elc_test_slot_first: u8 = 0;
const ra8_elc_test_slot_mid: u8 = 10;
const ra8_elc_test_slot_last: u8 = 52;
const ra8_elc_test_slot_bad: u8 = 53;
const ra8_elc_test_slot_huge: u8 = 200;
const ra8_elc_test_seg_bad: u8 = 4;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn testElcr() *volatile u8 {
    return @ptrFromInt(soc.elc.k_ra8_elc_base_addr + soc.elc.k_ra8_elc_off_elcr);
}

fn testElsr(index: u8) *volatile u16 {
    return @ptrFromInt(
        soc.elc.k_ra8_elc_base_addr + soc.elc.k_ra8_elc_off_elsr0 +
            (@as(usize, index) * @as(usize, soc.elc.k_ra8_elc_elsr_stride)),
    );
}

fn testElsegr(group: u8) *volatile u8 {
    return @ptrFromInt(
        soc.elc.k_ra8_elc_base_addr + soc.elc.k_ra8_elc_off_elsegr0 +
            (@as(usize, group) * @as(usize, soc.elc.k_ra8_elc_elsegr_stride)),
    );
}

test "elc link first slot" {
    prep();
    const err = hal.sys.elc.ra8_elc_link(ra8_elc_test_slot_first, soc.elc.k_ra8_elc_event_icu_irq0);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u16, soc.elc.k_ra8_elc_event_icu_irq0), testElsr(ra8_elc_test_slot_first).*);
}

test "elc link mid slot" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.elc.ra8_elc_link(ra8_elc_test_slot_mid, soc.elc.k_ra8_elc_event_icu_irq1),
    );
    try std.testing.expectEqual(@as(u16, soc.elc.k_ra8_elc_event_icu_irq1), testElsr(ra8_elc_test_slot_mid).*);
}

test "elc link last valid slot" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.elc.ra8_elc_link(ra8_elc_test_slot_last, soc.elc.k_ra8_elc_event_icu_irq15),
    );
}

test "elc link bad slot" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.sys.elc.ra8_elc_link(ra8_elc_test_slot_bad, soc.elc.k_ra8_elc_event_none),
    );
}

test "elc link huge slot" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        hal.sys.elc.ra8_elc_link(ra8_elc_test_slot_huge, soc.elc.k_ra8_elc_event_none),
    );
}

test "ra8_elc_init: ELSR cleared + ELCON set" {
    prep();
    testElsr(0).* = elc_probe_elsr;

    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expectEqual(@as(u8, 1 << soc.elc.k_ra8_elcr_bit_elcon), testElcr().*);
    try std.testing.expectEqual(@as(u16, 0), testElsr(0).*);

    var enabled: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_is_enabled(&enabled));
    try std.testing.expect(enabled);
}

test "ra8_elc_deinit: ELCON cleared" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_deinit());
    try std.testing.expectEqual(@as(u8, 0), testElcr().*);

    var enabled: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_is_enabled(&enabled));
    try std.testing.expect(!enabled);
}

test "ra8_elc_unlink: slot zeroed" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.sys.elc.ra8_elc_link(ra8_elc_test_slot_mid, soc.elc.k_ra8_elc_event_icu_irq1),
    );
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_unlink(ra8_elc_test_slot_mid));
    try std.testing.expectEqual(@as(u16, 0), testElsr(ra8_elc_test_slot_mid).*);

    try std.testing.expectEqual(c.k_ra8_err_out_of_range, hal.sys.elc.ra8_elc_unlink(ra8_elc_test_slot_bad));
}

test "ra8_elc_software_trigger: 3-step sequence latches 0x41" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_software_trigger(0));
    try std.testing.expectEqual(@as(u8, soc.elc.k_ra8_elc_elsegr_step_trigger), testElsegr(0).*);

    try std.testing.expectEqual(c.k_ra8_ok, hal.sys.elc.ra8_elc_software_trigger(3));
    try std.testing.expectEqual(@as(u8, soc.elc.k_ra8_elc_elsegr_step_trigger), testElsegr(3).*);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.sys.elc.ra8_elc_software_trigger(ra8_elc_test_seg_bad));
}

test "ra8_elc_is_enabled: NULL out rejected" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.sys.elc.ra8_elc_is_enabled(null));
}

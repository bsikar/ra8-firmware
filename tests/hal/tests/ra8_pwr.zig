//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the LPM + clock-domain wrapper (ra8_pwr).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const t_wupen0_pattern: u32 = 0xDEADBEEF;
const t_wupen1_pattern: u32 = 0xCAFEBABE;

fn wupen0Ptr() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(c.k_ra8_system_base_addr)) + @as(usize, @intCast(c.k_ra8_lpm_wupen0_off)));
}

fn wupen1Ptr() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(c.k_ra8_system_base_addr)) + @as(usize, @intCast(c.k_ra8_lpm_wupen1_off)));
}

test "ra8_pwr_init: WUPEN0/1 cleared, MSTP table reset" {
    c.ra8_fake_mmap_reset();

    wupen0Ptr().* = t_wupen0_pattern;
    wupen1Ptr().* = t_wupen1_pattern;

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());
    try std.testing.expectEqual(@as(u32, 0), wupen0Ptr().*);
    try std.testing.expectEqual(@as(u32, 0), wupen1Ptr().*);

    try std.testing.expectEqual(@as(u32, 0xFFFFFFF0), c.ra8_mstp().*.MSTPCRA);
}

test "ra8_pwr_module_request / release: round trip" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_module_request(c.k_ra8_mstp_sci0));

    var ref: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 1), ref);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_module_release(c.k_ra8_mstp_sci0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_get_refcount(c.k_ra8_mstp_sci0, &ref));
    try std.testing.expectEqual(@as(u8, 0), ref);
}

test "ra8_pwr_set_wake_source / clear_wake_source" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_set_wake_source(c.k_ra8_pwr_wake_irq3));
    try std.testing.expect((wupen0Ptr().* & (@as(u32, 1) << 3)) != 0);

    var enabled: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_wake_source_is_enabled(c.k_ra8_pwr_wake_irq3, &enabled));
    try std.testing.expect(enabled);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_clear_wake_source(c.k_ra8_pwr_wake_irq3));
    try std.testing.expectEqual(@as(u32, 0), wupen0Ptr().* & (@as(u32, 1) << 3));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_wake_source_is_enabled(c.k_ra8_pwr_wake_irq3, &enabled));
    try std.testing.expect(!enabled);
}

test "ra8_pwr_set_wake_source: WUPEN1 source (AGT0)" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_set_wake_source(c.k_ra8_pwr_wake_agt0));
    try std.testing.expectEqual(@as(u32, 0x1), wupen1Ptr().*);
}

test "ra8_pwr_set_wake_source: invalid id rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());

    const bogus: c.Ra8PwrWake = @as(c.Ra8PwrWake, (2 << 8) | 0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_pwr_set_wake_source(bogus));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_pwr_clear_wake_source(bogus));

    var enabled: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_pwr_wake_source_is_enabled(bogus, &enabled));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_pwr_wake_source_is_enabled(c.k_ra8_pwr_wake_irq0, null));
}

test "ra8_pwr_enter_sleep: returns immediately on host" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());
    hal.direct.ra8_pwr_enter_sleep();
}

test "ra8_pwr_enter_software_standby: refuses without wake source" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.direct.ra8_pwr_enter_software_standby());

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_set_wake_source(c.k_ra8_pwr_wake_rtc_alarm));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_enter_software_standby());
}

test "ra8_pwr_get_clock_hz: forwards to ra8_cgc_get_clock_hz" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());

    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_get_clock_hz(c.k_ra8_clock_id_cpuclk0, &hz));
    try std.testing.expect(hz != 0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_pwr_get_clock_hz(c.k_ra8_clock_id_cpuclk0, null));
}

test "ra8_pwr_enter_software_standby MC/DC: wupen0==0 && wupen1==0" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_init());

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.direct.ra8_pwr_enter_software_standby());

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_set_wake_source(c.k_ra8_pwr_wake_irq3));
    try std.testing.expect(wupen0Ptr().* != 0);
    try std.testing.expectEqual(@as(u32, 0), wupen1Ptr().*);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_enter_software_standby());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_clear_wake_source(c.k_ra8_pwr_wake_irq3));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_set_wake_source(c.k_ra8_pwr_wake_agt0));
    try std.testing.expectEqual(@as(u32, 0), wupen0Ptr().*);
    try std.testing.expect(wupen1Ptr().* != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_pwr_enter_software_standby());
}

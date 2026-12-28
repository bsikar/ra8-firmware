//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_reset driver (reset cause + software reset).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const test_aircr_zero: u32 = 0;
const test_attribution_v: u32 = 0x0000001F;
const test_clear_all_r0: u32 = 0x000000FF;
const test_clear_swrf: u32 = 0x00000004 << 8;
const test_clear_cwsf: u32 = 0x80000000;

fn prep() void {
    c.ra8_fake_mmap_reset();
    hal.direct.ra8_reset_test_only_reset_state();
}

test "reset get_cause unknown when all zero" {
    prep();
    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_software;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_unknown, cause);
}

test "reset get_cause power-on" {
    prep();
    c.ra8_reset_rstsr0().* = @as(u8, c.k_ra8_reset_rstsr0_porf_msk);
    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_power_on, cause);
}

test "reset get_cause software" {
    prep();
    c.ra8_reset_rstsr1().* = @as(u32, c.k_ra8_reset_rstsr1_swrf_msk);
    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_software, cause);
}

test "reset get_cause iwdt" {
    prep();
    c.ra8_reset_rstsr1().* = @as(u32, c.k_ra8_reset_rstsr1_iwdtrf_msk);
    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_iwdt, cause);
}

test "reset get_cause temperature" {
    prep();
    c.ra8_reset_rstsr3().* = @as(u8, c.k_ra8_reset_rstsr3_temprf_msk);
    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_temperature, cause);
}

test "reset get_cause warm start" {
    prep();
    c.ra8_reset_rstsr2().* = @as(u8, c.k_ra8_reset_rstsr2_cwsf_msk);
    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_warm_start, cause);
}

test "reset get_cause priority POR > IWDT" {
    prep();
    c.ra8_reset_rstsr0().* = @as(u8, c.k_ra8_reset_rstsr0_porf_msk);
    c.ra8_reset_rstsr1().* = @as(u32, c.k_ra8_reset_rstsr1_iwdtrf_msk);
    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_power_on, cause);
}

test "reset get_cause null out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_reset_get_cause(null));
}

test "reset init snapshot survives subsequent register clear" {
    prep();
    c.ra8_reset_rstsr1().* = @as(u32, c.k_ra8_reset_rstsr1_swrf_msk);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_init());

    c.ra8_reset_rstsr1().* = 0;
    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_software, cause);
}

test "reset get_raw returns register words" {
    prep();
    c.ra8_reset_rstsr0().* = @as(u8, c.k_ra8_reset_rstsr0_lvd1rf_msk);
    c.ra8_reset_rstsr1().* = @as(u32, c.k_ra8_reset_rstsr1_wdt1rf_msk);
    c.ra8_reset_rstsr2().* = @as(u8, c.k_ra8_reset_rstsr2_cwsf_msk);
    c.ra8_reset_rstsr3().* = @as(u8, c.k_ra8_reset_rstsr3_cvmrf_msk);

    var raw: c.Ra8ResetRaw = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_raw(&raw));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_rstsr0_lvd1rf_msk), raw.rstsr0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_reset_rstsr1_wdt1rf_msk), raw.rstsr1);
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_rstsr2_cwsf_msk), raw.rstsr2);
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_rstsr3_cvmrf_msk), raw.rstsr3);
}

test "reset get_raw null out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_reset_get_raw(null));
}

test "reset clear_cause clears RSTSR0 bits" {
    prep();
    c.ra8_reset_rstsr0().* = @as(u8, c.k_ra8_reset_rstsr0_porf_msk) | @as(u8, c.k_ra8_reset_rstsr0_lvd1rf_msk);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_clear_cause(test_clear_all_r0));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_reset_rstsr0().*);
}

test "reset clear_cause clears RSTSR1.SWRF only" {
    prep();
    c.ra8_reset_rstsr1().* = @as(u32, c.k_ra8_reset_rstsr1_swrf_msk) | @as(u32, c.k_ra8_reset_rstsr1_iwdtrf_msk);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_clear_cause(test_clear_swrf));
    try std.testing.expectEqual(@as(u32, c.k_ra8_reset_rstsr1_iwdtrf_msk), c.ra8_reset_rstsr1().*);
}

test "reset clear_cause zero mask is a no-op" {
    prep();
    c.ra8_reset_rstsr0().* = @as(u8, c.k_ra8_reset_rstsr0_porf_msk);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_clear_cause(0));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_rstsr0_porf_msk), c.ra8_reset_rstsr0().*);
}

test "reset get_attribution returns RSTSAR" {
    prep();
    c.ra8_reset_rstsar().* = test_attribution_v;
    var value: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_attribution(&value));
    try std.testing.expectEqual(test_attribution_v, value);
}

test "reset get_attribution null out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_reset_get_attribution(null));
}

test "reset software_reset writes AIRCR with VECTKEY+SYSRESETREQ" {
    prep();
    c.ra8_reset_aircr().* = test_aircr_zero;
    hal.direct.ra8_reset_software_reset();

    const expected: u32 = (@as(u32, c.k_ra8_reset_aircr_vectkey_value) << @intCast(c.k_ra8_reset_aircr_vectkey_pos)) |
        @as(u32, c.k_ra8_reset_aircr_sysresetreq_msk);
    try std.testing.expectEqual(expected, c.ra8_reset_aircr().*);
}

test "reset set_source_mask disable sets SYRSTMSK0 bit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_sw, true));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_syrstmsk0_sw_msk), c.ra8_reset_syrstmsk0().*);
    try std.testing.expectEqual(@as(u16, 0), c.ra8_reset_prcr().* & @as(u16, c.k_ra8_reset_prcr_prc5_msk));
}

test "reset set_source_mask enable clears SYRSTMSK0 bit" {
    prep();
    c.ra8_reset_syrstmsk0().* = @as(u8, c.k_ra8_reset_syrstmsk0_sw_msk) | @as(u8, c.k_ra8_reset_syrstmsk0_bus_msk);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_sw, false));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_syrstmsk0_bus_msk), c.ra8_reset_syrstmsk0().*);
}

test "reset set_source_mask routes WDT1->MSK1, PVD1->MSK2" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_wdt1, true));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_syrstmsk1_wdt1_msk), c.ra8_reset_syrstmsk1().*);
    try std.testing.expectEqual(@as(u8, 0), c.ra8_reset_syrstmsk0().*);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_pvd1, true));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_syrstmsk2_pvd1_msk), c.ra8_reset_syrstmsk2().*);
}

test "reset set_source_mask rejects out-of-range source" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_count, true));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_reset_syrstmsk0().*);
}

test "reset get_source_mask reads SYRSTMSKn bit" {
    prep();
    var disabled: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_source_mask(c.k_ra8_reset_source_iwdt, &disabled));
    try std.testing.expect(!disabled);

    c.ra8_reset_syrstmsk0().* = @as(u8, c.k_ra8_reset_syrstmsk0_iwdt_msk);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_source_mask(c.k_ra8_reset_source_iwdt, &disabled));
    try std.testing.expect(disabled);
}

test "reset get_source_mask rejects null out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_reset_get_source_mask(c.k_ra8_reset_source_iwdt, null));
}

test "reset get_source_mask rejects out-of-range source" {
    prep();
    var disabled: bool = true;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_reset_get_source_mask(c.k_ra8_reset_source_count, &disabled));
}

test "reset get_cause RSTSR0 remaining flags" {
    const cases = [_]struct { mask: u8, expected: c.Ra8ResetCause }{
        .{ .mask = @as(u8, c.k_ra8_reset_rstsr0_lvd0rf_msk), .expected = c.k_ra8_reset_cause_lvd0 },
        .{ .mask = @as(u8, c.k_ra8_reset_rstsr0_lvd1rf_msk), .expected = c.k_ra8_reset_cause_lvd1 },
        .{ .mask = @as(u8, c.k_ra8_reset_rstsr0_lvd2rf_msk), .expected = c.k_ra8_reset_cause_lvd2 },
        .{ .mask = @as(u8, c.k_ra8_reset_rstsr0_lvd4rf_msk), .expected = c.k_ra8_reset_cause_lvd4 },
        .{ .mask = @as(u8, c.k_ra8_reset_rstsr0_lvd5rf_msk), .expected = c.k_ra8_reset_cause_lvd5 },
        .{ .mask = @as(u8, c.k_ra8_reset_rstsr0_dpsrstf_msk), .expected = c.k_ra8_reset_cause_deep_sw_standby },
    };
    for (cases) |tc| {
        prep();
        c.ra8_reset_rstsr0().* = tc.mask;
        var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
        try std.testing.expectEqual(tc.expected, cause);
    }
}

test "reset get_cause RSTSR1 remaining flags" {
    const cases = [_]struct { mask: u32, expected: c.Ra8ResetCause }{
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_wdtrf_msk), .expected = c.k_ra8_reset_cause_wdt0 },
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_clurf_msk), .expected = c.k_ra8_reset_cause_lockup0 },
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_lm0rf_msk), .expected = c.k_ra8_reset_cause_local_memory0 },
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_bussrf_msk), .expected = c.k_ra8_reset_cause_bus_peripheral_mpu },
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_cmrf_msk), .expected = c.k_ra8_reset_cause_common_memory },
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_wdt1rf_msk), .expected = c.k_ra8_reset_cause_wdt1 },
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_clu1rf_msk), .expected = c.k_ra8_reset_cause_lockup1 },
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_lm1rf_msk), .expected = c.k_ra8_reset_cause_local_memory1 },
        .{ .mask = @as(u32, c.k_ra8_reset_rstsr1_nwrf_msk), .expected = c.k_ra8_reset_cause_network },
    };
    for (cases) |tc| {
        prep();
        c.ra8_reset_rstsr1().* = tc.mask;
        var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
        try std.testing.expectEqual(tc.expected, cause);
    }
}

test "reset get_cause RSTSR3 remaining flags" {
    const cases = [_]struct { mask: u8, expected: c.Ra8ResetCause }{
        .{ .mask = @as(u8, c.k_ra8_reset_rstsr3_cvmrf_msk), .expected = c.k_ra8_reset_cause_core_voltage },
        .{ .mask = @as(u8, c.k_ra8_reset_rstsr3_ocprf_msk), .expected = c.k_ra8_reset_cause_overcurrent },
    };
    for (cases) |tc| {
        prep();
        c.ra8_reset_rstsr3().* = tc.mask;
        var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
        try std.testing.expectEqual(tc.expected, cause);
    }
}

test "reset get_raw returns cached snapshot" {
    prep();
    c.ra8_reset_rstsr0().* = @as(u8, c.k_ra8_reset_rstsr0_lvd2rf_msk);
    c.ra8_reset_rstsr1().* = @as(u32, c.k_ra8_reset_rstsr1_swrf_msk);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_init());

    c.ra8_reset_rstsr0().* = 0;
    c.ra8_reset_rstsr1().* = 0;

    var raw: c.Ra8ResetRaw = .{};
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_raw(&raw));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_rstsr0_lvd2rf_msk), raw.rstsr0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_reset_rstsr1_swrf_msk), raw.rstsr1);
}

test "reset clear_cause RSTSR2 CWSF write path" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_clear_cause(test_clear_cwsf));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_rstsr2_cwsf_msk), c.ra8_reset_rstsr2().*);
}

test "reset clear_cause refreshes cached snapshot when initialized" {
    prep();
    c.ra8_reset_rstsr1().* = @as(u32, c.k_ra8_reset_rstsr1_swrf_msk);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_init());

    var cause: c.Ra8ResetCause = c.k_ra8_reset_cause_unknown;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_software, cause);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_clear_cause(test_clear_swrf));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_get_cause(&cause));
    try std.testing.expectEqual(c.k_ra8_reset_cause_unknown, cause);
}

test "reset set_source_mask WDT0 routes to SYRSTMSK0" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_wdt0, true));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_syrstmsk0_wdt0_msk), c.ra8_reset_syrstmsk0().*);
}

test "reset set_source_mask SYRSTMSK0 remaining sources" {
    const cases = [_]struct { src: c.Ra8ResetSource, mask: u8 }{
        .{ .src = c.k_ra8_reset_source_clu0, .mask = @as(u8, c.k_ra8_reset_syrstmsk0_clu0_msk) },
        .{ .src = c.k_ra8_reset_source_lm0, .mask = @as(u8, c.k_ra8_reset_syrstmsk0_lm0_msk) },
        .{ .src = c.k_ra8_reset_source_cm, .mask = @as(u8, c.k_ra8_reset_syrstmsk0_cm_msk) },
        .{ .src = c.k_ra8_reset_source_bus, .mask = @as(u8, c.k_ra8_reset_syrstmsk0_bus_msk) },
    };
    for (cases) |tc| {
        prep();
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(tc.src, true));
        try std.testing.expectEqual(tc.mask, c.ra8_reset_syrstmsk0().*);
    }
}

test "reset set_source_mask SYRSTMSK1 clu1/lm1 and SYRSTMSK2 pvd2" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_clu1, true));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_syrstmsk1_clu1_msk), c.ra8_reset_syrstmsk1().*);

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_lm1, true));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_syrstmsk1_lm1_msk), c.ra8_reset_syrstmsk1().*);

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_reset_set_source_mask(c.k_ra8_reset_source_pvd2, true));
    try std.testing.expectEqual(@as(u8, c.k_ra8_reset_syrstmsk2_pvd2_msk), c.ra8_reset_syrstmsk2().*);
}

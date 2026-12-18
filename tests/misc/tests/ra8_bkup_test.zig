// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_bkup.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_ra8_bkup_test_bad_level: u32 = 6;
const k_ra8_bkup_test_timeout: u32 = 32;

fn makeCfg() hal.bkup.Config {
    return .{
        .vdet_level = hal.bkup.vdet_2p10v,
        .enable_switch = true,
        .enable_backup = true,
    };
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = hal.bkup.ra8_bkup_attach_handler(null, null);
}

test "bkup init happy" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.bkup.ra8_bkup_init(&cfg));

    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtbpcr1().*);
    const bpcr2 = soc.bkup.ra8_bkup_vbtbpcr2().*;
    try std.testing.expectEqual(
        @as(u8, @intCast(hal.bkup.vdet_2p10v)),
        bpcr2 & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpcr2_mask_lvl)),
    );
    try std.testing.expect((bpcr2 & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpcr2_mask_vdete))) != 0);
    try std.testing.expectEqual(@as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtber_mask_vbae)), soc.bkup.ra8_bkup_vbtber().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadsr().*);
}

test "bkup init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.bkup.ra8_bkup_init(null));
}

test "bkup init bad vdet level" {
    prep();
    var cfg = makeCfg();
    cfg.vdet_level = @intCast(k_ra8_bkup_test_bad_level);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.bkup.ra8_bkup_init(&cfg));
}

test "bkup init switch disabled" {
    prep();
    var cfg = makeCfg();
    cfg.enable_switch = false;
    cfg.enable_backup = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.bkup.ra8_bkup_init(&cfg));

    try std.testing.expectEqual(
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpcr1_mask_bpwswstp)),
        soc.bkup.ra8_bkup_vbtbpcr1().*,
    );
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtber().*);
}

test "bkup deinit" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.bkup.ra8_bkup_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.bkup.ra8_bkup_deinit());

    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtber().*);
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpcr1_mask_bpwswstp)),
        soc.bkup.ra8_bkup_vbtbpcr1().*,
    );
}

test "bkup cold_start_init happy" {
    prep();
    soc.bkup.ra8_bkup_vbtbpsr().* =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporm)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.bkup.ra8_bkup_cold_start_init(hal.bkup.vdet_1p95v, k_ra8_bkup_test_timeout),
    );

    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtbpcr1().*);
    const bpcr2 = soc.bkup.ra8_bkup_vbtbpcr2().*;
    try std.testing.expectEqual(
        @as(u8, @intCast(hal.bkup.vdet_1p95v)),
        bpcr2 & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpcr2_mask_lvl)),
    );
    try std.testing.expect((bpcr2 & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpcr2_mask_vdete))) != 0);
    try std.testing.expect((soc.bkup.ra8_bkup_vbtbpsr().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf))) == 0);
    try std.testing.expect((soc.bkup.ra8_bkup_vbtbpsr().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporm))) != 0);
}

test "bkup cold_start_init bad args" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.bkup.ra8_bkup_cold_start_init(@intCast(k_ra8_bkup_test_bad_level), k_ra8_bkup_test_timeout),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.bkup.ra8_bkup_cold_start_init(hal.bkup.vdet_2p80v, 0),
    );
}

test "bkup cold_start_init timeout" {
    prep();
    soc.bkup.ra8_bkup_vbtbpsr().* = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        hal.bkup.ra8_bkup_cold_start_init(hal.bkup.vdet_2p80v, 4),
    );
}

test "bkup warm_start_check no reinit" {
    prep();
    soc.bkup.ra8_bkup_vbtbpsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporm);

    var needs: bool = true;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.bkup.ra8_bkup_warm_start_check(&needs, k_ra8_bkup_test_timeout),
    );
    try std.testing.expect(!needs);
}

test "bkup warm_start_check needs reinit" {
    prep();
    soc.bkup.ra8_bkup_vbtbpsr().* =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporm)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf));

    var needs: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.bkup.ra8_bkup_warm_start_check(&needs, k_ra8_bkup_test_timeout),
    );
    try std.testing.expect(needs);
    try std.testing.expect((soc.bkup.ra8_bkup_vbtbpsr().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf))) != 0);
}

test "bkup warm_start_check bad args" {
    prep();
    var needs: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.bkup.ra8_bkup_warm_start_check(null, k_ra8_bkup_test_timeout),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.bkup.ra8_bkup_warm_start_check(&needs, 0));
    soc.bkup.ra8_bkup_vbtbpsr().* = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.bkup.ra8_bkup_warm_start_check(&needs, 4));
}

test "bkup no_switch_init" {
    prep();
    soc.bkup.ra8_bkup_vbtbpsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf);

    try std.testing.expectEqual(c.k_ra8_ok, hal.bkup.ra8_bkup_no_switch_init(k_ra8_bkup_test_timeout));

    try std.testing.expectEqual(
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpcr1_mask_bpwswstp)),
        soc.bkup.ra8_bkup_vbtbpcr1().*,
    );
    try std.testing.expectEqual(@as(u8, 0x06), soc.bkup.ra8_bkup_vbtbpcr2().*);
    try std.testing.expect((soc.bkup.ra8_bkup_vbtbpsr().* & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf))) == 0);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtictlr().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtictlr2().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadsr().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadcr1().*);
    try std.testing.expectEqual(@as(u8, 0), soc.bkup.ra8_bkup_vbtadcr2().*);
}

test "bkup no_switch_init bad args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.bkup.ra8_bkup_no_switch_init(0));
    soc.bkup.ra8_bkup_vbtbpsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporm);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.bkup.ra8_bkup_no_switch_init(4));
}

test "bkup get_status on VCC" {
    prep();
    soc.bkup.ra8_bkup_vbtbpsr().* =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_swm)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporm));
    soc.bkup.ra8_bkup_vbtadsr().* = 0;

    var st = std.mem.zeroes(hal.bkup.Status);
    try std.testing.expectEqual(c.k_ra8_ok, hal.bkup.ra8_bkup_get_status(&st));
    try std.testing.expectEqual(hal.bkup.source_vcc, st.source);
    try std.testing.expect(st.vbatt_r_ok);
    try std.testing.expect(!st.por_detected);
    try std.testing.expectEqual(@as(u8, 0), st.tamper_flags);
}

test "bkup get_status on VBATT with POR" {
    prep();
    soc.bkup.ra8_bkup_vbtbpsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf);
    soc.bkup.ra8_bkup_vbtadsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf1);

    var st = std.mem.zeroes(hal.bkup.Status);
    try std.testing.expectEqual(c.k_ra8_ok, hal.bkup.ra8_bkup_get_status(&st));
    try std.testing.expectEqual(hal.bkup.source_vbatt, st.source);
    try std.testing.expect(!st.vbatt_r_ok);
    try std.testing.expect(st.por_detected);
    try std.testing.expectEqual(@as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf1)), st.tamper_flags);
}

test "bkup get_status null" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.bkup.ra8_bkup_get_status(null));
}

test "bkup clear_status" {
    prep();
    soc.bkup.ra8_bkup_vbtbpsr().* =
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf)) |
        @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_swm));
    soc.bkup.ra8_bkup_vbtadsr().* = @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_all);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.bkup.ra8_bkup_clear_status(
            @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf)) |
                @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf0)),
        ),
    );

    const bpsr_after = soc.bkup.ra8_bkup_vbtbpsr().*;
    try std.testing.expect((bpsr_after & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_vbporf))) == 0);
    try std.testing.expect((bpsr_after & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtbpsr_mask_swm))) != 0);

    const adsr_after = soc.bkup.ra8_bkup_vbtadsr().*;
    try std.testing.expect((adsr_after & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf0))) == 0);
    try std.testing.expect((adsr_after & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf1))) != 0);
    try std.testing.expect((adsr_after & @as(u8, @intCast(soc.bkup.k_ra8_bkup_vbtadsr_mask_vbtadf2))) != 0);
}

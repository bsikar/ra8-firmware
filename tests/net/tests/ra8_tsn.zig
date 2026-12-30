//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_tsn driver (on-chip temperature sensor driver).

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const tsn_regs = ra8_regs.tsn;

const TsnConfig = extern struct {
    high_ref_degc: i16 = 0,
    low_ref_degc: i16 = 0,
    stab_us: u16 = 0,
};

const t_high_ref_valid: i16 = 80;
const t_high_ref_over: i16 = 200;

const ra8_tsn_test_stab_us: u16 = 30;
const ra8_tsn_test_stab_below: u16 = 5;
const ra8_tsn_test_cal_hi_125: u32 = 2400;
const ra8_tsn_test_cal_lo_n40: u32 = 1500;
const ra8_tsn_test_raw_at_125: u16 = 2400;
const ra8_tsn_test_raw_at_n40: u16 = 1500;
const ra8_tsn_test_raw_above_12b: u16 = 0xF000;

fn injectCalWords(hi_code: u32, lo_code: u32) void {
    const cal: *volatile tsn_regs.RTsnCalRegs = @ptrFromInt(tsn_regs.ra8_tsn_cal_base_addr);
    cal.TSCDR = hi_code;
    cal.TSCDR2 = lo_code;
}

fn makeCfg() TsnConfig {
    return .{
        .high_ref_degc = @as(i16, 125),
        .low_ref_degc = @as(i16, -40),
        .stab_us = ra8_tsn_test_stab_us,
    };
}

test "tsn init happy" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));

    const reg: *volatile tsn_regs.RTsnCtrlRegs = @ptrCast(tsn_regs.ra8_tsn());
    // Both TSEN (bit 7) and TSOE (bit 4) must be set after init (HUM Ch 55.2.1 p 3498).
    try std.testing.expectEqual(@as(u8, 0x80), tsn_regs.ra8_tscr_mask_tsen);
    try std.testing.expectEqual(@as(u8, 0x10), tsn_regs.ra8_tscr_mask_tsoe);
    try std.testing.expect((reg.TSCR & tsn_regs.ra8_tscr_mask_tsen) != 0);
    try std.testing.expect((reg.TSCR & tsn_regs.ra8_tscr_mask_tsoe) != 0);

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_deinit());
    try std.testing.expectEqual(@as(u8, 0), reg.TSCR);
}

test "tsn init null cfg" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_tsn_init(null));
}

test "tsn init bad stab" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    var cfg = makeCfg();
    cfg.stab_us = ra8_tsn_test_stab_below;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_tsn_init(&cfg));
}

test "tsn init bad high ref" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    var cfg = makeCfg();
    cfg.high_ref_degc = @intCast(t_high_ref_valid);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_tsn_init(&cfg));
}

test "tsn read_raw masks to 12 bits" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));

    var code: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_read_raw(ra8_tsn_test_raw_above_12b, &code));
    // 0xF000 -> masked to 0x000 (top 4 bits dropped).
    try std.testing.expectEqual(@as(u16, 0x000), code);

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_read_raw(0x0FFF, &code));
    try std.testing.expectEqual(@as(u16, 0x0FFF), code);
}

test "tsn read_raw null out" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_tsn_read_raw(0x100, null));
}

test "tsn read_raw before init" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_tsn_deinit();

    var code: u16 = 0;
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_tsn_read_raw(0x100, &code));
}

test "tsn convert at high ref returns 125000 mC" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    injectCalWords(ra8_tsn_test_cal_hi_125, ra8_tsn_test_cal_lo_n40);
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));

    var milli: i32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_convert_to_milli_c(ra8_tsn_test_raw_at_125, &milli));
    try std.testing.expectEqual(@as(i32, 125000), milli);
}

test "tsn convert at low ref returns -40000 mC" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    injectCalWords(ra8_tsn_test_cal_hi_125, ra8_tsn_test_cal_lo_n40);
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));

    var milli: i32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_convert_to_milli_c(ra8_tsn_test_raw_at_n40, &milli));
    try std.testing.expectEqual(@as(i32, -40000), milli);
}

test "tsn convert refuses unprogrammed calibration" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    injectCalWords(0, 0);
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));

    var milli: i32 = 0;
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_tsn_convert_to_milli_c(0x100, &milli));
}

test "tsn convert null out" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    injectCalWords(ra8_tsn_test_cal_hi_125, ra8_tsn_test_cal_lo_n40);
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_tsn_convert_to_milli_c(0x100, null));
}

test "tsn get + clear status" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));

    var mask: u8 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_get_status(&mask));
    try std.testing.expectEqual(tsn_regs.ra8_tscr_mask_all, mask);

    // RA8FW-2464: clear_status must NOT zero TSCR (would turn off TSEN/TSOE).
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_clear_status());
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_get_status(&mask));
    try std.testing.expectEqual(tsn_regs.ra8_tscr_mask_all, mask);

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_tsn_get_status(null));
}

test "tsn power transition" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_enter_stop());
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_exit_stop());
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_deinit());
}

// MC/DC:
// Decision A: `internal_validate_cfg` line 120, libs/hal/ra8_hal/src/tsn_abi.zig:
// `if ((cfg->high_ref_degc == 125) || (cfg->high_ref_degc == 105))`
// (2 conditions, `||`). N+1 = 3: V1=125 -> dec T; V2=105 -> dec T; V3=200 -> dec F.
// Decision B: `internal_validate_cfg` line 128,
// `if (!high_ok || !low_ok)` (2 conditions, `||`). N+1 = 3:
// V1: high=T,low=T -> dec F; V2: high=F,low=T -> dec T; V3: high=T,low=F -> dec T.
test "tsn MC/DC: validate_cfg high/low ref decisions" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    var cfg = makeCfg();
    cfg.high_ref_degc = @as(i16, 125);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_deinit());

    cfg.high_ref_degc = @as(i16, 105);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_deinit());

    cfg.high_ref_degc = @intCast(t_high_ref_over);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_tsn_init(&cfg));

    cfg = makeCfg();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_init(&cfg));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_tsn_deinit());

    cfg.high_ref_degc = @intCast(t_high_ref_over);
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_tsn_init(&cfg));

    cfg = makeCfg();
    cfg.low_ref_degc = 0;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_tsn_init(&cfg));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_canfd_set_tdc (CANFD Transmitter Delay Compensation).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_tdc_ch0: u8 = 0;
const k_tdc_ch1: u8 = 1;
const k_tdc_ch_bad: u8 = 2;
const k_tdc_offset_a: u8 = 42;
const k_tdc_offset_b: u8 = 10;
const k_tdc_offset_max: u8 = 127;
const k_tdc_offset_bad: u8 = 128;

const k_tdc_sts_all_set: u32 = 0xFFFFFFFF;

fn prepTdc() void {
    c.ra8_fake_mmap_reset();
}

test "tdc enable: manual mode, offset=42 -> TDE|TDCOC|TDCO in FDCFG" {
    prepTdc();

    const reg = c.ra8_canfd(k_tdc_ch0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDC[0].STS = k_tdc_sts_all_set;

    const cfg: c.ra8_canfd_tdc_cfg_t = .{
        .enable = true,
        .manual = true,
        .offset = k_tdc_offset_a,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_set_tdc(k_tdc_ch0, &cfg));

    const fdcfg = reg.?.*.CFDC2[0].FDCFG;
    const tdco_got = (fdcfg >> @intCast(c.k_ra8_fdcfg_shift_tdco)) & c.k_ra8_fdcfg_mask_tdco;
    try std.testing.expect((fdcfg & c.k_ra8_fdcfg_mask_tde) != 0);
    try std.testing.expect((fdcfg & c.k_ra8_fdcfg_mask_tdcoc) != 0);
    try std.testing.expectEqual(@as(u32, k_tdc_offset_a), tdco_got);
}

test "tdc enable: measured mode (TDCOC=0), offset=10" {
    prepTdc();

    const reg = c.ra8_canfd(k_tdc_ch0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDC[0].STS = k_tdc_sts_all_set;

    const cfg: c.ra8_canfd_tdc_cfg_t = .{
        .enable = true,
        .manual = false,
        .offset = k_tdc_offset_b,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_set_tdc(k_tdc_ch0, &cfg));

    const fdcfg = reg.?.*.CFDC2[0].FDCFG;
    const tdco_got = (fdcfg >> @intCast(c.k_ra8_fdcfg_shift_tdco)) & c.k_ra8_fdcfg_mask_tdco;
    try std.testing.expect((fdcfg & c.k_ra8_fdcfg_mask_tde) != 0);
    try std.testing.expectEqual(@as(u32, 0), fdcfg & c.k_ra8_fdcfg_mask_tdcoc);
    try std.testing.expectEqual(@as(u32, k_tdc_offset_b), tdco_got);
}

test "tdc max offset 127 (7-bit cap) accepted" {
    prepTdc();

    const reg = c.ra8_canfd(k_tdc_ch0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDC[0].STS = k_tdc_sts_all_set;

    const cfg: c.ra8_canfd_tdc_cfg_t = .{
        .enable = true,
        .manual = true,
        .offset = k_tdc_offset_max,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_set_tdc(k_tdc_ch0, &cfg));

    const fdcfg = reg.?.*.CFDC2[0].FDCFG;
    const tdco_got = (fdcfg >> @intCast(c.k_ra8_fdcfg_shift_tdco)) & c.k_ra8_fdcfg_mask_tdco;
    try std.testing.expectEqual(@as(u32, k_tdc_offset_max), tdco_got);
}

test "tdc disable: TDE cleared in FDCFG" {
    prepTdc();

    const reg = c.ra8_canfd(k_tdc_ch0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDC[0].STS = k_tdc_sts_all_set;

    reg.?.*.CFDC2[0].FDCFG = c.k_ra8_fdcfg_mask_tde;

    const cfg: c.ra8_canfd_tdc_cfg_t = .{
        .enable = false,
        .manual = false,
        .offset = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_set_tdc(k_tdc_ch0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDC2[0].FDCFG & c.k_ra8_fdcfg_mask_tde);
}

test "tdc null cfg -> k_ra8_err_null_ptr" {
    prepTdc();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_canfd_set_tdc(k_tdc_ch0, null));
}

test "tdc bad channel -> k_ra8_err_null_ptr" {
    prepTdc();

    const cfg: c.ra8_canfd_tdc_cfg_t = .{
        .enable = true,
        .manual = false,
        .offset = k_tdc_offset_a,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_canfd_set_tdc(k_tdc_ch_bad, &cfg));
}

test "tdc offset=128 (overflow) -> k_ra8_err_invalid_arg" {
    prepTdc();

    const reg = c.ra8_canfd(k_tdc_ch0);
    try std.testing.expect(reg != null);

    const cfg: c.ra8_canfd_tdc_cfg_t = .{
        .enable = true,
        .manual = true,
        .offset = k_tdc_offset_bad,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_canfd_set_tdc(k_tdc_ch0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDC2[0].FDCFG);
}

test "tdc channel 1 enable: FDCFG.TDE set" {
    prepTdc();

    const reg1 = c.ra8_canfd(k_tdc_ch1);
    try std.testing.expect(reg1 != null);
    reg1.?.*.CFDC[0].STS = k_tdc_sts_all_set;

    const cfg: c.ra8_canfd_tdc_cfg_t = .{
        .enable = true,
        .manual = false,
        .offset = k_tdc_offset_a,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_set_tdc(k_tdc_ch1, &cfg));
    try std.testing.expect((reg1.?.*.CFDC2[0].FDCFG & c.k_ra8_fdcfg_mask_tde) != 0);
}

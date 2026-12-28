//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_canfd_set_tdc (CANFD Transmitter Delay Compensation).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const tdc_ch0: u8 = 0;
const tdc_ch1: u8 = 1;
const tdc_ch_bad: u8 = 2;
const tdc_offset_a: u8 = 42;
const tdc_offset_b: u8 = 10;
const tdc_offset_max: u8 = 127;
const tdc_offset_bad: u8 = 128;

const tdc_sts_all_set: u32 = 0xFFFFFFFF;

fn prepTdc() void {
    mocks.ra8_fake_mmap_reset();
}

test "tdc enable: manual mode, offset=42 -> TDE|TDCOC|TDCO in FDCFG" {
    prepTdc();

    const reg = soc.canfd.ra8_canfd(tdc_ch0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDC[0].STS = tdc_sts_all_set;

    const cfg: ht.Ra8CanfdTdcCfg = .{
        .enable = true,
        .manual = true,
        .offset = tdc_offset_a,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_set_tdc(tdc_ch0, &cfg));

    const fdcfg = reg.?.*.CFDC2[0].FDCFG;
    const tdco_got = (fdcfg >> @intCast(soc.canfd.ra8_fdcfg_shift_tdco)) & soc.canfd.ra8_fdcfg_mask_tdco;
    try std.testing.expect((fdcfg & soc.canfd.ra8_fdcfg_mask_tde) != 0);
    try std.testing.expect((fdcfg & soc.canfd.ra8_fdcfg_mask_tdcoc) != 0);
    try std.testing.expectEqual(@as(u32, tdc_offset_a), tdco_got);
}

test "tdc enable: measured mode (TDCOC=0), offset=10" {
    prepTdc();

    const reg = soc.canfd.ra8_canfd(tdc_ch0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDC[0].STS = tdc_sts_all_set;

    const cfg: ht.Ra8CanfdTdcCfg = .{
        .enable = true,
        .manual = false,
        .offset = tdc_offset_b,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_set_tdc(tdc_ch0, &cfg));

    const fdcfg = reg.?.*.CFDC2[0].FDCFG;
    const tdco_got = (fdcfg >> @intCast(soc.canfd.ra8_fdcfg_shift_tdco)) & soc.canfd.ra8_fdcfg_mask_tdco;
    try std.testing.expect((fdcfg & soc.canfd.ra8_fdcfg_mask_tde) != 0);
    try std.testing.expectEqual(@as(u32, 0), fdcfg & soc.canfd.ra8_fdcfg_mask_tdcoc);
    try std.testing.expectEqual(@as(u32, tdc_offset_b), tdco_got);
}

test "tdc max offset 127 (7-bit cap) accepted" {
    prepTdc();

    const reg = soc.canfd.ra8_canfd(tdc_ch0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDC[0].STS = tdc_sts_all_set;

    const cfg: ht.Ra8CanfdTdcCfg = .{
        .enable = true,
        .manual = true,
        .offset = tdc_offset_max,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_set_tdc(tdc_ch0, &cfg));

    const fdcfg = reg.?.*.CFDC2[0].FDCFG;
    const tdco_got = (fdcfg >> @intCast(soc.canfd.ra8_fdcfg_shift_tdco)) & soc.canfd.ra8_fdcfg_mask_tdco;
    try std.testing.expectEqual(@as(u32, tdc_offset_max), tdco_got);
}

test "tdc disable: TDE cleared in FDCFG" {
    prepTdc();

    const reg = soc.canfd.ra8_canfd(tdc_ch0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDC[0].STS = tdc_sts_all_set;

    reg.?.*.CFDC2[0].FDCFG = soc.canfd.ra8_fdcfg_mask_tde;

    const cfg: ht.Ra8CanfdTdcCfg = .{
        .enable = false,
        .manual = false,
        .offset = 0,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_set_tdc(tdc_ch0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDC2[0].FDCFG & soc.canfd.ra8_fdcfg_mask_tde);
}

test "tdc null cfg -> k_ra8_err_null_ptr" {
    prepTdc();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_canfd_set_tdc(tdc_ch0, null));
}

test "tdc bad channel -> k_ra8_err_null_ptr" {
    prepTdc();

    const cfg: ht.Ra8CanfdTdcCfg = .{
        .enable = true,
        .manual = false,
        .offset = tdc_offset_a,
    };
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_canfd_set_tdc(tdc_ch_bad, &cfg));
}

test "tdc offset=128 (overflow) -> k_ra8_err_invalid_arg" {
    prepTdc();

    const reg = soc.canfd.ra8_canfd(tdc_ch0);
    try std.testing.expect(reg != null);

    const cfg: ht.Ra8CanfdTdcCfg = .{
        .enable = true,
        .manual = true,
        .offset = tdc_offset_bad,
    };
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_canfd_set_tdc(tdc_ch0, &cfg));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDC2[0].FDCFG);
}

test "tdc channel 1 enable: FDCFG.TDE set" {
    prepTdc();

    const reg1 = soc.canfd.ra8_canfd(tdc_ch1);
    try std.testing.expect(reg1 != null);
    reg1.?.*.CFDC[0].STS = tdc_sts_all_set;

    const cfg: ht.Ra8CanfdTdcCfg = .{
        .enable = true,
        .manual = false,
        .offset = tdc_offset_a,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_set_tdc(tdc_ch1, &cfg));
    try std.testing.expect((reg1.?.*.CFDC2[0].FDCFG & soc.canfd.ra8_fdcfg_mask_tde) != 0);
}

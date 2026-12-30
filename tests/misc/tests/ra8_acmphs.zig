// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_acmphs`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");

const Ra8Level = u8;
const ra8_level_low: Ra8Level = 0;
const ra8_level_high: Ra8Level = 1;
const ra8_acmphs_edge_rise: u8 = 1;
const ra8_acmphs_edge_fall: u8 = 2;
const Ra8AcmphsCfg = extern struct {
    ivpsel: u8 = 0,
    ivrefsel: u8 = 0,
    edge: u8 = 0,
    filter_en: bool = false,
    invert_out: bool = false,
};
const soc = @import("ra8_regs");

const acmphs_probe_cmpctl: u8 = 0xFF;
const ra8_acmphs_test_ch_first: u8 = 0;
const ra8_acmphs_test_ch_mid: u8 = 2;
const ra8_acmphs_test_ch_last: u8 = 3;
const ra8_acmphs_test_ch_bad: u8 = 4;
const ra8_acmphs_test_ch_way: u8 = 200;

var acmphs_cb_count: u32 = 0;
var acmphs_cb_last_ch: u8 = 0;

fn stubAcmphsCb(ctx: ?*anyopaque, ch: u8) void {
    _ = ctx;
    acmphs_cb_count += 1;
    acmphs_cb_last_ch = ch;
}

fn prepW42() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    acmphs_cb_count = 0;
    acmphs_cb_last_ch = 0;
}

fn makeCfg() Ra8AcmphsCfg {
    return .{
        .ivpsel = 0x01,
        .ivrefsel = 0x02,
        .edge = ra8_acmphs_edge_rise,
        .filter_en = true,
        .invert_out = false,
    };
}

test "acmphs init happy" {
    mocks.ra8_fake_mmap_reset();
    const reg: *volatile soc.acmphs.RAcmphsRegs = @ptrCast(soc.acmphs.ra8_acmphs(ra8_acmphs_test_ch_first).?);
    reg.CMPCTL = acmphs_probe_cmpctl;

    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_init());
    try std.testing.expectEqual(@as(u8, 0), reg.CMPCTL);
}

test "acmphs enable first channel" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_enable(ra8_acmphs_test_ch_first));
    const reg: *volatile soc.acmphs.RAcmphsRegs = @ptrCast(soc.acmphs.ra8_acmphs(ra8_acmphs_test_ch_first).?);
    try std.testing.expectEqual(
        @as(u8, soc.acmphs.ra8_acmphs_mask_hcen),
        reg.CMPCTL & @as(u8, @intCast(soc.acmphs.ra8_acmphs_mask_hcen)),
    );
}

test "acmphs enable mid channel" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_enable(ra8_acmphs_test_ch_mid));
}

test "acmphs enable last channel" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_enable(ra8_acmphs_test_ch_last));
}

test "acmphs enable bad channel" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_channel_enable(ra8_acmphs_test_ch_bad));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_channel_enable(ra8_acmphs_test_ch_way));
}

test "acmphs read output high" {
    mocks.ra8_fake_mmap_reset();
    const reg: *volatile soc.acmphs.RAcmphsRegs = @ptrCast(soc.acmphs.ra8_acmphs(ra8_acmphs_test_ch_first).?);
    reg.CMPMON = @intCast(soc.acmphs.ra8_acmphs_mask_hcmon);

    var level: Ra8Level = ra8_level_low;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_read_output(ra8_acmphs_test_ch_first, &level));
    try std.testing.expectEqual(ra8_level_high, level);
}

test "acmphs read output low" {
    mocks.ra8_fake_mmap_reset();
    var level: Ra8Level = ra8_level_high;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_read_output(ra8_acmphs_test_ch_first, &level));
    try std.testing.expectEqual(ra8_level_low, level);
}

test "acmphs read output null" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_acmphs_read_output(ra8_acmphs_test_ch_first, null));
}

test "acmphs read output bad channel" {
    mocks.ra8_fake_mmap_reset();
    var level: Ra8Level = ra8_level_low;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_read_output(ra8_acmphs_test_ch_bad, &level));
}

test "acmphs channel_init configured" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_first, &cfg));

    const reg: *volatile soc.acmphs.RAcmphsRegs = @ptrCast(soc.acmphs.ra8_acmphs(ra8_acmphs_test_ch_first).?);
    try std.testing.expect((reg.CMPCTL & @as(u8, @intCast(soc.acmphs.ra8_acmphs_mask_hcen))) != 0);
    try std.testing.expectEqual(@as(u8, 0x01), reg.CMPSEL0);
    try std.testing.expectEqual(@as(u8, 0x02), reg.CMPSEL1);
    try std.testing.expect((reg.CMPCTL & @as(u8, @intCast(soc.acmphs.ra8_acmphs_mask_cdfs))) != 0);
}

test "acmphs channel_init null cfg" {
    prepW42();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_first, null));
}

test "acmphs channel_init bad channel" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_bad, &cfg));
}

test "acmphs channel_init no filter + invert" {
    prepW42();
    var cfg = makeCfg();
    cfg.filter_en = false;
    cfg.invert_out = true;
    cfg.edge = ra8_acmphs_edge_fall;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_first, &cfg));

    const reg: *volatile soc.acmphs.RAcmphsRegs = @ptrCast(soc.acmphs.ra8_acmphs(ra8_acmphs_test_ch_first).?);
    try std.testing.expect((reg.CMPCTL & @as(u8, @intCast(soc.acmphs.ra8_acmphs_mask_cdfs))) == 0);
    try std.testing.expect((reg.CMPCTL & @as(u8, @intCast(soc.acmphs.ra8_acmphs_mask_cinv))) != 0);
}

test "acmphs channel_init last channel" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_last, &cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_deinit(ra8_acmphs_test_ch_last));
}

test "acmphs channel_deinit" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_first, &cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_deinit(ra8_acmphs_test_ch_first));
    const reg: *volatile soc.acmphs.RAcmphsRegs = @ptrCast(soc.acmphs.ra8_acmphs(ra8_acmphs_test_ch_first).?);
    try std.testing.expectEqual(@as(u8, 0), reg.CMPCTL);
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_channel_deinit(ra8_acmphs_test_ch_bad));
}

test "acmphs clear_status bad channel" {
    prepW42();
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_clear_status(ra8_acmphs_test_ch_bad));
}

test "acmphs set_inputs" {
    prepW42();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_set_inputs(ra8_acmphs_test_ch_mid, 0xAA, 0x55));

    const reg: *volatile soc.acmphs.RAcmphsRegs = @ptrCast(soc.acmphs.ra8_acmphs(ra8_acmphs_test_ch_mid).?);
    try std.testing.expectEqual(@as(u8, 0xAA), reg.CMPSEL0);
    try std.testing.expectEqual(@as(u8, 0x55), reg.CMPSEL1);
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_set_inputs(ra8_acmphs_test_ch_bad, 0, 0));
}

test "acmphs status read + clear" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_first, &cfg));

    var mask: u8 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_get_status(ra8_acmphs_test_ch_first, &mask));
    try std.testing.expect((mask & @as(u8, @intCast(soc.acmphs.ra8_acmphs_mask_hcen))) != 0);

    // RA8FW-2463: clear_status must NOT zero CMPCTL (would kill HCEN/CEG/CDFS/COE).
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_clear_status(ra8_acmphs_test_ch_first));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_get_status(ra8_acmphs_test_ch_first, &mask));
    try std.testing.expect((mask & @as(u8, @intCast(soc.acmphs.ra8_acmphs_mask_hcen))) != 0);

    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_acmphs_get_status(ra8_acmphs_test_ch_first, null));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_get_status(ra8_acmphs_test_ch_bad, &mask));
}

test "acmphs attach + dispatch" {
    prepW42();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_acmphs_attach_handler(stubAcmphsCb, @ptrFromInt(0xAABB)),
    );

    hal.abi.ra8_acmphs_dispatch(ra8_acmphs_test_ch_mid);
    try std.testing.expectEqual(@as(u32, 1), acmphs_cb_count);
    try std.testing.expectEqual(ra8_acmphs_test_ch_mid, acmphs_cb_last_ch);

    hal.abi.ra8_acmphs_dispatch(ra8_acmphs_test_ch_bad);
    try std.testing.expectEqual(@as(u32, 1), acmphs_cb_count);
}

test "acmphs power transition" {
    prepW42();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_first, &cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_enter_stop(ra8_acmphs_test_ch_first));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_exit_stop(ra8_acmphs_test_ch_first));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(ra8_acmphs_test_ch_last, &cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_enter_stop(ra8_acmphs_test_ch_last));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_exit_stop(ra8_acmphs_test_ch_last));

    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_enter_stop(ra8_acmphs_test_ch_bad));
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_acmphs_exit_stop(ra8_acmphs_test_ch_bad));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_poeg (Port Output Enable for GPT).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const ra8_poeg_test_group_valid: u8 = 0;
const ra8_poeg_test_group_bad: u8 = 4;

var poeg_cb_count: u32 = 0;
var poeg_cb_last_mask: u32 = 0;
var poeg_cb_last_ctx: ?*anyopaque = null;

fn stubPoegCb(ctx: ?*anyopaque, mask: u32) void {
    poeg_cb_count += 1;
    poeg_cb_last_mask = mask;
    poeg_cb_last_ctx = ctx;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    poeg_cb_count = 0;
    poeg_cb_last_mask = 0;
    poeg_cb_last_ctx = null;
}

fn makeCfg() ht.Ra8PoegCfg {
    return .{
        .enable_pin = true,
        .enable_ioc = true,
        .enable_osc_stop = false,
        .invert_input = true,
    };
}

test "poeg init configured" {
    prep();

    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_init(ra8_poeg_test_group_valid, &cfg));

    const reg = soc.poeg.ra8_poeg(ra8_poeg_test_group_valid);
    try std.testing.expect(reg != null);
    const expected: u32 = @as(u32, @intCast(ht.ra8_poeg_en_pide)) |
        @as(u32, @intCast(ht.ra8_poeg_en_iocen)) |
        @as(u32, @intCast(ht.ra8_poeg_en_inv));
    try std.testing.expectEqual(expected, reg.?.*.POEGG);
}

test "poeg init null cfg" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_poeg_init(ra8_poeg_test_group_valid, null));
}

test "poeg init bad group" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_poeg_init(ra8_poeg_test_group_bad, &cfg));
}

test "poeg deinit" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_init(ra8_poeg_test_group_valid, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_deinit(ra8_poeg_test_group_valid));

    const reg = soc.poeg.ra8_poeg(ra8_poeg_test_group_valid);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.POEGG);
}

test "poeg deinit bad group" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_poeg_deinit(ra8_poeg_test_group_bad));
}

test "poeg trigger stop" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_init(ra8_poeg_test_group_valid, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_trigger_stop(ra8_poeg_test_group_valid));

    const reg = soc.poeg.ra8_poeg(ra8_poeg_test_group_valid);
    try std.testing.expect((reg.?.*.POEGG & @as(u32, @intCast(ht.ra8_poeg_status_ssf))) != 0);
}

test "poeg trigger stop bad group" {
    prep();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_poeg_trigger_stop(ra8_poeg_test_group_bad));
}

test "poeg status read + clear" {
    prep();

    const reg = soc.poeg.ra8_poeg(ra8_poeg_test_group_valid);
    reg.?.*.POEGG = @as(u32, @intCast(ht.ra8_poeg_status_pidf)) |
        @as(u32, @intCast(ht.ra8_poeg_status_iocf));

    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_get_status(ra8_poeg_test_group_valid, &mask));
    try std.testing.expectEqual(
        @as(u32, @intCast(ht.ra8_poeg_status_pidf)) | @as(u32, @intCast(ht.ra8_poeg_status_iocf)),
        mask,
    );

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_poeg_clear_status(ra8_poeg_test_group_valid, @intCast(ht.ra8_poeg_status_pidf)),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_get_status(ra8_poeg_test_group_valid, &mask));
    try std.testing.expectEqual(@as(u32, 0), mask & @as(u32, @intCast(ht.ra8_poeg_status_pidf)));
    try std.testing.expectEqual(@as(u32, @intCast(ht.ra8_poeg_status_iocf)) | 0x4, mask & 0x7);
}

test "poeg status null out" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_poeg_get_status(ra8_poeg_test_group_valid, null));
}

test "poeg attach + dispatch" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_poeg_attach_handler(ra8_poeg_test_group_valid, stubPoegCb, @ptrFromInt(0xA1A1)),
    );

    const reg = soc.poeg.ra8_poeg(ra8_poeg_test_group_valid);
    reg.?.*.POEGG = @as(u32, @intCast(ht.ra8_poeg_status_ssf));

    hal.direct.ra8_poeg_dispatch(ra8_poeg_test_group_valid);
    try std.testing.expectEqual(@as(u32, 1), poeg_cb_count);
    try std.testing.expectEqual(@as(u32, @intCast(ht.ra8_poeg_status_ssf)), poeg_cb_last_mask);
    try std.testing.expectEqual(@as(usize, 0xA1A1), @intFromPtr(poeg_cb_last_ctx));
}

test "poeg dispatch no handler" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_attach_handler(ra8_poeg_test_group_valid, null, null));

    hal.direct.ra8_poeg_dispatch(ra8_poeg_test_group_valid);
    hal.direct.ra8_poeg_dispatch(ra8_poeg_test_group_bad);
    try std.testing.expectEqual(@as(u32, 0), poeg_cb_count);
}

test "poeg attach bad group" {
    prep();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_poeg_attach_handler(ra8_poeg_test_group_bad, stubPoegCb, null),
    );
}

test "poeg power transition" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_init(ra8_poeg_test_group_valid, &cfg));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_enter_stop(ra8_poeg_test_group_valid));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_poeg_exit_stop(ra8_poeg_test_group_valid));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_poeg_enter_stop(ra8_poeg_test_group_bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_poeg_exit_stop(ra8_poeg_test_group_bad));
}

test "poeg init_ext programs CDRE0..3 ACMPHS trip and noise filter" {
    prep();
    const ext: hal.direct.poeg.ExtCfg = .{
        .enable_pin = true,
        .enable_ioc = false,
        .enable_osc_stop = false,
        .invert_input = true,
        .acmphs_mask = 0x05,
        .noise_filter_enable = true,
        .noise_filter_clk = 1,
    };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.poeg.ra8_poeg_init_ext(ra8_poeg_test_group_valid, &ext));
    const reg = soc.poeg.ra8_poeg(ra8_poeg_test_group_valid).?;
    try std.testing.expectEqual(@as(u32, 0x7000_0510), reg.*.POEGG);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.poeg.ra8_poeg_set_noise_filter(ra8_poeg_test_group_valid, true, 3));
    try std.testing.expectEqual(@as(u32, 0xF000_0517), reg.*.POEGG);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.poeg.ra8_poeg_init_ext(ra8_poeg_test_group_bad, &ext));
    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_poeg_get_status(ra8_poeg_test_group_bad, &mask));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_poeg_clear_status(ra8_poeg_test_group_bad, 1));
}

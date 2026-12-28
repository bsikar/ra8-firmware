//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_poeg.c (Port Output Enable for GPT).

const std = @import("std");
const c = @import("hal_part2_api");

const k_ra8_poeg_test_group_valid: u8 = 0;
const k_ra8_poeg_test_group_bad: u8 = 4;

var s_poeg_cb_count: u32 = 0;
var s_poeg_cb_last_mask: u32 = 0;
var s_poeg_cb_last_ctx: ?*anyopaque = null;

fn stubPoegCb(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    s_poeg_cb_count += 1;
    s_poeg_cb_last_mask = mask;
    s_poeg_cb_last_ctx = ctx;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    s_poeg_cb_count = 0;
    s_poeg_cb_last_mask = 0;
    s_poeg_cb_last_ctx = null;
}

fn makeCfg() c.Ra8PoegCfg {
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
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_init(k_ra8_poeg_test_group_valid, &cfg));

    const reg = c.ra8_poeg(k_ra8_poeg_test_group_valid);
    try std.testing.expect(reg != null);
    const expected: u32 = @as(u32, @intCast(c.k_ra8_poeg_en_pide)) |
        @as(u32, @intCast(c.k_ra8_poeg_en_iocen)) |
        @as(u32, @intCast(c.k_ra8_poeg_en_inv));
    try std.testing.expectEqual(expected, reg.?.*.POEGG);
}

test "poeg init null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_poeg_init(k_ra8_poeg_test_group_valid, null));
}

test "poeg init bad group" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_poeg_init(k_ra8_poeg_test_group_bad, &cfg));
}

test "poeg deinit" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_init(k_ra8_poeg_test_group_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_deinit(k_ra8_poeg_test_group_valid));

    const reg = c.ra8_poeg(k_ra8_poeg_test_group_valid);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.POEGG);
}

test "poeg deinit bad group" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_poeg_deinit(k_ra8_poeg_test_group_bad));
}

test "poeg trigger stop" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_init(k_ra8_poeg_test_group_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_trigger_stop(k_ra8_poeg_test_group_valid));

    const reg = c.ra8_poeg(k_ra8_poeg_test_group_valid);
    try std.testing.expect((reg.?.*.POEGG & @as(u32, @intCast(c.k_ra8_poeg_status_ssf))) != 0);
}

test "poeg trigger stop bad group" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_poeg_trigger_stop(k_ra8_poeg_test_group_bad));
}

test "poeg status read + clear" {
    prep();

    const reg = c.ra8_poeg(k_ra8_poeg_test_group_valid);
    reg.?.*.POEGG = @as(u32, @intCast(c.k_ra8_poeg_status_pidf)) |
        @as(u32, @intCast(c.k_ra8_poeg_status_iocf));

    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_get_status(k_ra8_poeg_test_group_valid, &mask));
    try std.testing.expectEqual(
        @as(u32, @intCast(c.k_ra8_poeg_status_pidf)) | @as(u32, @intCast(c.k_ra8_poeg_status_iocf)),
        mask,
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_poeg_clear_status(k_ra8_poeg_test_group_valid, @intCast(c.k_ra8_poeg_status_pidf)),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_get_status(k_ra8_poeg_test_group_valid, &mask));
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_poeg_status_iocf)), mask);
}

test "poeg status null out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_poeg_get_status(k_ra8_poeg_test_group_valid, null));
}

test "poeg attach + dispatch" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_poeg_attach_handler(k_ra8_poeg_test_group_valid, stubPoegCb, @ptrFromInt(0xA1A1)),
    );

    const reg = c.ra8_poeg(k_ra8_poeg_test_group_valid);
    reg.?.*.POEGG = @as(u32, @intCast(c.k_ra8_poeg_status_ssf));

    c.ra8_poeg_dispatch(k_ra8_poeg_test_group_valid);
    try std.testing.expectEqual(@as(u32, 1), s_poeg_cb_count);
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_poeg_status_ssf)), s_poeg_cb_last_mask);
    try std.testing.expectEqual(@as(usize, 0xA1A1), @intFromPtr(s_poeg_cb_last_ctx));
}

test "poeg dispatch no handler" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_attach_handler(k_ra8_poeg_test_group_valid, null, null));

    c.ra8_poeg_dispatch(k_ra8_poeg_test_group_valid);
    c.ra8_poeg_dispatch(k_ra8_poeg_test_group_bad);
    try std.testing.expectEqual(@as(u32, 0), s_poeg_cb_count);
}

test "poeg attach bad group" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_poeg_attach_handler(k_ra8_poeg_test_group_bad, stubPoegCb, null),
    );
}

test "poeg power transition" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_init(k_ra8_poeg_test_group_valid, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_enter_stop(k_ra8_poeg_test_group_valid));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_poeg_exit_stop(k_ra8_poeg_test_group_valid));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_poeg_enter_stop(k_ra8_poeg_test_group_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_poeg_exit_stop(k_ra8_poeg_test_group_bad));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_sdhi.c (SD/MMC Host Interface).

const std = @import("std");
const c = @import("hal_part2_api");

const k_t_block_len: usize = 512;
const k_t_fill_ones: u8 = 0xFF;
const k_t_info1_inst0: u32 = 0xCAFEBABE;
const k_t_info1_inst1: u32 = 0xDEADBEEF;
const k_t_rsp10: u32 = 0x11111111;
const k_t_rsp32: u32 = 0x22222222;
const k_t_rsp54: u32 = 0x33333333;
const k_t_rsp76: u32 = 0x44444444;

const k_sdhi_srv_rspend: u32 = 0x00000001;
const k_sdhi_srv_brebwe: u32 = 0x00000300;

const k_inst_0: u8 = 0;
const k_inst_1: u8 = 1;
const k_inst_bad: u8 = 9;

const k_test_pattern: u32 = 0xA5B6C7D8;
const k_test_lba: u32 = 0x00001234;
const k_test_multi_lba: u32 = 0x00005678;

var s_srv_inst: u8 = 0;
var s_initial_rsp_pending: u8 = 0;
var s_sdhi_cb_count: u32 = 0;
var s_sdhi_cb_last_mask: u32 = 0;
var s_sdhi_cb_last_inst: u8 = 0;

fn sdhiFlagsHook() callconv(.c) void {
    const reg = c.ra8_sdhi(s_srv_inst);
    if (reg != null) {
        reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | k_sdhi_srv_rspend;
        reg.?.*.SD_INFO2 = reg.?.*.SD_INFO2 | k_sdhi_srv_brebwe;
    }
}

fn sdhiStopTimeoutHook() callconv(.c) void {
    const reg = c.ra8_sdhi(s_srv_inst);
    if (reg != null) {
        reg.?.*.SD_INFO2 = reg.?.*.SD_INFO2 | k_sdhi_srv_brebwe;
        if (s_initial_rsp_pending != 0) {
            reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | k_sdhi_srv_rspend;
            s_initial_rsp_pending = 0;
        }
    }
}

fn sdhiFlagsHookArm(inst: u8) void {
    s_srv_inst = inst;
    c.ra8_fake_mmio_set_poll_hook(sdhiFlagsHook);
}

fn sdhiStopTimeoutHookArm(inst: u8) void {
    s_srv_inst = inst;
    s_initial_rsp_pending = 1;
    c.ra8_fake_mmio_set_poll_hook(sdhiStopTimeoutHook);
}

fn sdhiFlagsHookDisarm() void {
    c.ra8_fake_mmio_set_poll_hook(null);
}

fn stubSdhiCb(ctx: ?*anyopaque, inst: u8, mask: u32) callconv(.c) void {
    _ = ctx;
    s_sdhi_cb_count += 1;
    s_sdhi_cb_last_mask = mask;
    s_sdhi_cb_last_inst = inst;
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    s_sdhi_cb_count = 0;
    s_sdhi_cb_last_mask = 0;
    s_sdhi_cb_last_inst = 0;
    s_initial_rsp_pending = 0;
}

fn primeBlockXferFlags(inst: u8, buf_word: u32) void {
    const reg = c.ra8_sdhi(inst);
    reg.?.*.SD_INFO1 = 1;
    reg.?.*.SD_INFO2 = k_sdhi_srv_brebwe;
    reg.?.*.SD_BUF0 = buf_word;
}

test "sdhi init happy" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_1));
}

test "sdhi init bad" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_init(k_inst_bad));
}

test "sdhi deinit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_deinit(k_inst_0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_deinit(k_inst_bad));
}

test "sdhi status read + clear" {
    prep();
    c.ra8_sdhi(k_inst_0).?.*.SD_INFO1 = k_t_info1_inst0;
    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_get_status(k_inst_0, &mask));
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), mask);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_clear_status(k_inst_0, 0x000000F0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_get_status(k_inst_0, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_clear_status(k_inst_bad, 0));
}

test "sdhi attach + dispatch" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_attach_handler(stubSdhiCb, @ptrFromInt(0x5D)));
    c.ra8_sdhi(k_inst_1).?.*.SD_INFO1 = k_t_info1_inst1;
    c.ra8_sdhi_dispatch(k_inst_1);
    try std.testing.expectEqual(@as(u32, 1), s_sdhi_cb_count);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), s_sdhi_cb_last_mask);
    try std.testing.expectEqual(k_inst_1, s_sdhi_cb_last_inst);

    c.ra8_sdhi_dispatch(k_inst_bad);
    try std.testing.expectEqual(@as(u32, 1), s_sdhi_cb_count);
}

test "sdhi power transition" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_enter_stop(k_inst_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_exit_stop(k_inst_0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdhi_enter_stop(k_inst_bad));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdhi_exit_stop(k_inst_bad));
}

test "sdhi send_command: RSPEND via poll-hook" {
    prep();
    const reg = c.ra8_sdhi(k_inst_0);
    reg.?.*.SD_RSP10 = k_t_rsp10;
    reg.?.*.SD_RSP32 = k_t_rsp32;
    reg.?.*.SD_RSP54 = k_t_rsp54;
    reg.?.*.SD_RSP76 = k_t_rsp76;

    sdhiFlagsHookArm(k_inst_0);
    var rsp = [_]u32{ 0, 0, 0, 0 };
    const err = c.ra8_sdhi_send_command(k_inst_0, 0x0000ABCD, 0xDEADBEEF, &rsp);
    sdhiFlagsHookDisarm();

    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 0x11111111), rsp[0]);
    try std.testing.expectEqual(@as(u32, 0x22222222), rsp[1]);
    try std.testing.expectEqual(@as(u32, 0x33333333), rsp[2]);
    try std.testing.expectEqual(@as(u32, 0x44444444), rsp[3]);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), reg.?.*.SD_ARG);
    try std.testing.expectEqual(@as(u32, 0x0000ABCD), reg.?.*.SD_CMD);
}

test "sdhi send_command: null response buffer" {
    prep();
    sdhiFlagsHookArm(k_inst_1);
    const err = c.ra8_sdhi_send_command(k_inst_1, 0x01, 0, null);
    sdhiFlagsHookDisarm();
    try std.testing.expectEqual(c.k_ra8_ok, err);
}

test "sdhi send_command: bad instance" {
    prep();
    var rsp = [_]u32{ 0, 0, 0, 0 };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_send_command(k_inst_bad, 0, 0, &rsp));
}

test "sdhi set_clock" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_set_clock(k_inst_0, 0x0080));
    try std.testing.expectEqual(@as(u32, 0x0080), c.ra8_sdhi(k_inst_0).?.*.SD_CLK_CTRL);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_set_clock(k_inst_bad, 0));
}

test "sdhi read_block: single block fills 512B with pattern" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    primeBlockXferFlags(k_inst_0, k_test_pattern);

    var buf: [k_t_block_len]u8 = @splat(k_t_fill_ones);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_read_block(k_inst_0, k_test_lba, &buf, 1));

    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(k_test_lba, reg.?.*.SD_ARG);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_cmd_read_single_block), reg.?.*.SD_CMD);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_block_bytes), reg.?.*.SD_SIZE);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SD_STOP);

    var i: usize = 0;
    while (i < buf.len) : (i += 4) {
        try std.testing.expectEqual(@as(u8, @truncate(k_test_pattern)), buf[i + 0]);
        try std.testing.expectEqual(@as(u8, @truncate(k_test_pattern >> 8)), buf[i + 1]);
        try std.testing.expectEqual(@as(u8, @truncate(k_test_pattern >> 16)), buf[i + 2]);
        try std.testing.expectEqual(@as(u8, @truncate(k_test_pattern >> 24)), buf[i + 3]);
    }
}

test "sdhi read_block: multi-block sets SD_SECCNT and CMD18" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    primeBlockXferFlags(k_inst_0, k_test_pattern);
    sdhiFlagsHookArm(k_inst_0);

    var buf: [k_t_block_len * 4]u8 = @splat(0);
    const err = c.ra8_sdhi_read_block(k_inst_0, k_test_multi_lba, &buf, 4);
    sdhiFlagsHookDisarm();
    try std.testing.expectEqual(c.k_ra8_ok, err);

    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(@as(u32, 4), reg.?.*.SD_SECCNT);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_stop_seccnt_en), reg.?.*.SD_STOP);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_cmd_stop_transmission), reg.?.*.SD_CMD);
}

test "sdhi write_block: single block pushes 512B of payload" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_1));
    primeBlockXferFlags(k_inst_1, 0);

    var buf: [k_t_block_len]u8 = undefined;
    for (&buf, 0..) |*b, i| {
        b.* = @truncate(i & k_t_fill_ones);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_write_block(k_inst_1, k_test_lba, &buf, 1));

    const reg = c.ra8_sdhi(k_inst_1);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_cmd_write_single_block), reg.?.*.SD_CMD);
    try std.testing.expectEqual(k_test_lba, reg.?.*.SD_ARG);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_block_bytes), reg.?.*.SD_SIZE);

    const last_word: u32 = @as(u32, buf[508]) | (@as(u32, buf[509]) << 8) |
        (@as(u32, buf[510]) << 16) | (@as(u32, buf[511]) << 24);
    try std.testing.expectEqual(last_word, reg.?.*.SD_BUF0);
}

test "sdhi write_block: multi-block ends in CMD12" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    primeBlockXferFlags(k_inst_0, 0);
    sdhiFlagsHookArm(k_inst_0);

    var buf: [k_t_block_len * 2]u8 = @splat(0);
    const err = c.ra8_sdhi_write_block(k_inst_0, k_test_multi_lba, &buf, 2);
    sdhiFlagsHookDisarm();
    try std.testing.expectEqual(c.k_ra8_ok, err);

    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(@as(u32, 2), reg.?.*.SD_SECCNT);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_stop_seccnt_en), reg.?.*.SD_STOP);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_cmd_stop_transmission), reg.?.*.SD_CMD);
}

test "sdhi block xfer: null args + bad instance" {
    prep();
    var buf = [_]u8{0};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_read_block(0, 0, null, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_write_block(0, 0, null, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_read_block(k_inst_bad, 0, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_write_block(k_inst_bad, 0, &buf, 1));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_sdhi_attach_dma(k_inst_bad, 1));
}

test "sdhi block xfer: block_count=0 rejected" {
    prep();
    var buf = [_]u8{0};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdhi_read_block(0, 0, &buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_sdhi_write_block(0, 0, &buf, 0));
}

test "sdhi attach_dma: toggles SD_DMAEN + INFO2_MASK" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_attach_dma(k_inst_0, 1));
    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_dmaen_set), reg.?.*.SD_DMAEN);
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_sdhi_info2_brem_bwem),
        reg.?.*.SD_INFO2_MASK & @as(u32, c.k_ra8_sdhi_info2_brem_bwem),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_attach_dma(k_inst_0, 0));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SD_DMAEN);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SD_INFO2_MASK & @as(u32, c.k_ra8_sdhi_info2_brem_bwem));
}

test "sdhi set_bus_width_4bit propagates ACMD6 timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.?.*.SD_INFO1, 1));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdhi_set_bus_width_4bit(k_inst_0, 0));
}

test "sdhi read_block propagates a staged command timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.?.*.SD_INFO1));
    var buf: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdhi_read_block(k_inst_0, 0, &buf, 1));
}

test "sdhi write_block propagates a staged command timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.?.*.SD_INFO1));
    const buf: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdhi_write_block(k_inst_0, 0, &buf, 1));
}

test "sdhi write_block propagates the final CMD12 timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    const buf: [k_t_block_len * 2]u8 = @splat(0);
    sdhiStopTimeoutHookArm(k_inst_0);
    const err = c.ra8_sdhi_write_block(k_inst_0, 0, &buf, 2);
    sdhiFlagsHookDisarm();

    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, err);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_cmd_stop_transmission), c.ra8_sdhi(k_inst_0).?.*.SD_CMD);
}

test "sdhi read_block propagates a staged BRE timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.?.*.SD_INFO1, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.?.*.SD_INFO2));
    var buf: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdhi_read_block(k_inst_0, 0, &buf, 1));
}

test "sdhi write_block propagates a staged BWE timeout" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdhi_init(k_inst_0));
    const reg = c.ra8_sdhi(k_inst_0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.?.*.SD_INFO1, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.?.*.SD_INFO2));
    const buf: [k_t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdhi_write_block(k_inst_0, 0, &buf, 1));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_sdhi (SD/MMC Host Interface).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const t_block_len: usize = 512;
const t_fill_ones: u8 = 0xFF;
const t_info1_inst0: u32 = 0xCAFEBABE;
const t_info1_inst1: u32 = 0xDEADBEEF;
const t_rsp10: u32 = 0x11111111;
const t_rsp32: u32 = 0x22222222;
const t_rsp54: u32 = 0x33333333;
const t_rsp76: u32 = 0x44444444;

const sdhi_srv_rspend: u32 = 0x00000001;
const sdhi_srv_brebwe: u32 = 0x00000300;

const inst_0: u8 = 0;
const inst_1: u8 = 1;
const inst_bad: u8 = 9;

const test_pattern: u32 = 0xA5B6C7D8;
const test_lba: u32 = 0x00001234;
const test_multi_lba: u32 = 0x00005678;

var srv_inst: u8 = 0;
var initial_rsp_pending: bool = false;
var sdhi_cb_count: u32 = 0;
var sdhi_cb_last_mask: u32 = 0;
var sdhi_cb_last_inst: u8 = 0;

fn sdhiFlagsHook() void {
    const reg = soc.sdhi.ra8_sdhi(srv_inst);
    if (reg != null) {
        reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | sdhi_srv_rspend;
        reg.?.*.SD_INFO2 = reg.?.*.SD_INFO2 | sdhi_srv_brebwe;
    }
}

fn sdhiStopTimeoutHook() void {
    const reg = soc.sdhi.ra8_sdhi(srv_inst);
    if (reg != null) {
        reg.?.*.SD_INFO2 = reg.?.*.SD_INFO2 | sdhi_srv_brebwe;
        if (initial_rsp_pending) {
            reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | sdhi_srv_rspend;
            initial_rsp_pending = false;
        }
    }
}

fn sdhiFlagsHookArm(inst: u8) void {
    srv_inst = inst;
    mocks.ra8_fake_mmio_set_poll_hook(sdhiFlagsHook);
}

fn sdhiStopTimeoutHookArm(inst: u8) void {
    srv_inst = inst;
    initial_rsp_pending = true;
    mocks.ra8_fake_mmio_set_poll_hook(sdhiStopTimeoutHook);
}

fn sdhiFlagsHookDisarm() void {
    mocks.ra8_fake_mmio_set_poll_hook(null);
}

fn stubSdhiCb(ctx: ?*anyopaque, inst: u8, mask: u32) void {
    _ = ctx;
    sdhi_cb_count += 1;
    sdhi_cb_last_mask = mask;
    sdhi_cb_last_inst = inst;
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
    sdhi_cb_count = 0;
    sdhi_cb_last_mask = 0;
    sdhi_cb_last_inst = 0;
    initial_rsp_pending = false;
}

fn primeBlockXferFlags(inst: u8, buf_word: u32) void {
    const reg = soc.sdhi.ra8_sdhi(inst);
    reg.?.*.SD_INFO1 = 1;
    reg.?.*.SD_INFO2 = sdhi_srv_brebwe;
    reg.?.*.SD_BUF0 = buf_word;
}

test "sdhi init happy" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_1));
}

test "sdhi init bad" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_init(inst_bad));
}

test "sdhi deinit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_deinit(inst_0));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_deinit(inst_bad));
}

test "sdhi status read + clear" {
    prep();
    soc.sdhi.ra8_sdhi(inst_0).?.*.SD_INFO1 = t_info1_inst0;
    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_get_status(inst_0, &mask));
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), mask);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_clear_status(inst_0, 0x000000F0));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_get_status(inst_0, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_clear_status(inst_bad, 0));
}

test "sdhi attach + dispatch" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_attach_handler(stubSdhiCb, @ptrFromInt(0x5D)));
    soc.sdhi.ra8_sdhi(inst_1).?.*.SD_INFO1 = t_info1_inst1;
    hal.direct.ra8_sdhi_dispatch(inst_1);
    try std.testing.expectEqual(@as(u32, 1), sdhi_cb_count);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), sdhi_cb_last_mask);
    try std.testing.expectEqual(inst_1, sdhi_cb_last_inst);

    hal.direct.ra8_sdhi_dispatch(inst_bad);
    try std.testing.expectEqual(@as(u32, 1), sdhi_cb_count);
}

test "sdhi power transition" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_enter_stop(inst_0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_exit_stop(inst_0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sdhi_enter_stop(inst_bad));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sdhi_exit_stop(inst_bad));
}

test "sdhi send_command: RSPEND via poll-hook" {
    prep();
    const reg = soc.sdhi.ra8_sdhi(inst_0);
    reg.?.*.SD_RSP10 = t_rsp10;
    reg.?.*.SD_RSP32 = t_rsp32;
    reg.?.*.SD_RSP54 = t_rsp54;
    reg.?.*.SD_RSP76 = t_rsp76;

    sdhiFlagsHookArm(inst_0);
    var rsp = [_]u32{ 0, 0, 0, 0 };
    const err = hal.direct.ra8_sdhi_send_command(inst_0, 0x0000ABCD, 0xDEADBEEF, &rsp);
    sdhiFlagsHookDisarm();

    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expectEqual(@as(u32, 0x11111111), rsp[0]);
    try std.testing.expectEqual(@as(u32, 0x22222222), rsp[1]);
    try std.testing.expectEqual(@as(u32, 0x33333333), rsp[2]);
    try std.testing.expectEqual(@as(u32, 0x44444444), rsp[3]);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), reg.?.*.SD_ARG);
    try std.testing.expectEqual(@as(u32, 0x0000ABCD), reg.?.*.SD_CMD);
}

test "sdhi send_command: null response buffer" {
    prep();
    sdhiFlagsHookArm(inst_1);
    const err = hal.direct.ra8_sdhi_send_command(inst_1, 0x01, 0, null);
    sdhiFlagsHookDisarm();
    try std.testing.expectEqual(fw_core.err.ok, err);
}

test "sdhi send_command: bad instance" {
    prep();
    var rsp = [_]u32{ 0, 0, 0, 0 };
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_send_command(inst_bad, 0, 0, &rsp));
}

test "sdhi set_clock" {
    prep();
    // SD_INFO2.SD_CLK_CTRLEN (bit 13) must be set before writing SD_CLK_CTRL (RA8FW-2460).
    soc.sdhi.ra8_sdhi(inst_0).?.*.SD_INFO2 = 1 << 13;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_set_clock(inst_0, 0x0080));
    try std.testing.expectEqual(@as(u32, 0x0080), soc.sdhi.ra8_sdhi(inst_0).?.*.SD_CLK_CTRL);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_set_clock(inst_bad, 0));

    // Verify init masks all SDHI interrupts (1 = masked in SD_INFO1_MASK/SD_INFO2_MASK).
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    try std.testing.expectEqual(@as(u32, 0x0000_031D), soc.sdhi.ra8_sdhi(inst_0).?.*.SD_INFO1_MASK);
    try std.testing.expectEqual(@as(u32, 0x0000_8B7F), soc.sdhi.ra8_sdhi(inst_0).?.*.SD_INFO2_MASK);
}

test "sdhi read_block: single block fills 512B with pattern" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    primeBlockXferFlags(inst_0, test_pattern);

    var buf: [t_block_len]u8 = @splat(t_fill_ones);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_read_block(inst_0, test_lba, &buf, 1));

    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(test_lba, reg.?.*.SD_ARG);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_cmd_read_single_block), reg.?.*.SD_CMD);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_block_bytes), reg.?.*.SD_SIZE);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SD_STOP);

    var i: usize = 0;
    while (i < buf.len) : (i += 4) {
        try std.testing.expectEqual(@as(u8, @truncate(test_pattern)), buf[i + 0]);
        try std.testing.expectEqual(@as(u8, @truncate(test_pattern >> 8)), buf[i + 1]);
        try std.testing.expectEqual(@as(u8, @truncate(test_pattern >> 16)), buf[i + 2]);
        try std.testing.expectEqual(@as(u8, @truncate(test_pattern >> 24)), buf[i + 3]);
    }
}

test "sdhi read_block: multi-block sets SD_SECCNT and CMD18" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    primeBlockXferFlags(inst_0, test_pattern);
    sdhiFlagsHookArm(inst_0);

    var buf: [t_block_len * 4]u8 = @splat(0);
    const err = hal.direct.ra8_sdhi_read_block(inst_0, test_multi_lba, &buf, 4);
    sdhiFlagsHookDisarm();
    try std.testing.expectEqual(fw_core.err.ok, err);

    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(@as(u32, 4), reg.?.*.SD_SECCNT);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_stop_seccnt_en), reg.?.*.SD_STOP);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_cmd_stop_transmission), reg.?.*.SD_CMD);
}

test "sdhi write_block: single block pushes 512B of payload" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_1));
    primeBlockXferFlags(inst_1, 0);

    var buf: [t_block_len]u8 = undefined;
    for (&buf, 0..) |*b, i| {
        b.* = @truncate(i & t_fill_ones);
    }
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_write_block(inst_1, test_lba, &buf, 1));

    const reg = soc.sdhi.ra8_sdhi(inst_1);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_cmd_write_single_block), reg.?.*.SD_CMD);
    try std.testing.expectEqual(test_lba, reg.?.*.SD_ARG);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_block_bytes), reg.?.*.SD_SIZE);

    const last_word: u32 = @as(u32, buf[508]) | (@as(u32, buf[509]) << 8) |
        (@as(u32, buf[510]) << 16) | (@as(u32, buf[511]) << 24);
    try std.testing.expectEqual(last_word, reg.?.*.SD_BUF0);
}

test "sdhi write_block: multi-block ends in CMD12" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    primeBlockXferFlags(inst_0, 0);
    sdhiFlagsHookArm(inst_0);

    var buf: [t_block_len * 2]u8 = @splat(0);
    const err = hal.direct.ra8_sdhi_write_block(inst_0, test_multi_lba, &buf, 2);
    sdhiFlagsHookDisarm();
    try std.testing.expectEqual(fw_core.err.ok, err);

    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(@as(u32, 2), reg.?.*.SD_SECCNT);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_stop_seccnt_en), reg.?.*.SD_STOP);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_cmd_stop_transmission), reg.?.*.SD_CMD);
}

test "sdhi block xfer: null args + bad instance" {
    prep();
    var buf = [_]u8{0};
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_read_block(0, 0, null, 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_write_block(0, 0, null, 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_read_block(inst_bad, 0, &buf, 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_write_block(inst_bad, 0, &buf, 1));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_attach_dma(inst_bad, 1));
}

test "sdhi block xfer: block_count=0 rejected" {
    prep();
    var buf = [_]u8{0};
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sdhi_read_block(0, 0, &buf, 0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_sdhi_write_block(0, 0, &buf, 0));
}

test "sdhi attach_dma: toggles SD_DMAEN + INFO2_MASK" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_attach_dma(inst_0, 1));
    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_dmaen_set), reg.?.*.SD_DMAEN);
    try std.testing.expectEqual(
        @as(u32, soc.sdhi.ra8_sdhi_info2_brem_bwem),
        reg.?.*.SD_INFO2_MASK & @as(u32, soc.sdhi.ra8_sdhi_info2_brem_bwem),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_attach_dma(inst_0, 0));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SD_DMAEN);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SD_INFO2_MASK & @as(u32, soc.sdhi.ra8_sdhi_info2_brem_bwem));
}

test "sdhi set_bus_width_4bit propagates ACMD6 timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.SD_INFO1, 1));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sdhi_set_bus_width_4bit(inst_0, 0));
}

test "sdhi read_block propagates a staged command timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.SD_INFO1));
    var buf: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sdhi_read_block(inst_0, 0, &buf, 1));
}

test "sdhi write_block propagates a staged command timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.SD_INFO1));
    const buf: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sdhi_write_block(inst_0, 0, &buf, 1));
}

test "sdhi write_block propagates the final CMD12 timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    const buf: [t_block_len * 2]u8 = @splat(0);
    sdhiStopTimeoutHookArm(inst_0);
    const err = hal.direct.ra8_sdhi_write_block(inst_0, 0, &buf, 2);
    sdhiFlagsHookDisarm();

    try std.testing.expectEqual(fw_core.err.hw_timeout, err);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_cmd_stop_transmission), soc.sdhi.ra8_sdhi(inst_0).?.*.SD_CMD);
}

test "sdhi read_block propagates a staged BRE timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.SD_INFO1, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.SD_INFO2));
    var buf: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sdhi_read_block(inst_0, 0, &buf, 1));
}

test "sdhi write_block propagates a staged BWE timeout" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(inst_0));
    const reg = soc.sdhi.ra8_sdhi(inst_0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.SD_INFO1, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.SD_INFO2));
    const buf: [t_block_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sdhi_write_block(inst_0, 0, &buf, 1));
}

test "sdhi W0C SD_INFO1 clears preserve other flags without RMW or zero-wipe" {
    const info1_w0c_mask: u32 = 0x0000_031D;
    prep();
    const reg = soc.sdhi.ra8_sdhi(inst_0).?;

    // clear_status writes 1 to un-cleared W0C bits even when SD_INFO1 reads 0.
    reg.*.SD_INFO1 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_clear_status(inst_0, sdhi_srv_rspend));
    try std.testing.expectEqual(info1_w0c_mask & ~sdhi_srv_rspend, reg.*.SD_INFO1);

    // send_command clears only RSPEND via W0C mask.
    reg.*.SD_INFO1 = sdhi_srv_rspend;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_send_command(inst_0, 0x01, 0, null));
    try std.testing.expectEqual(info1_w0c_mask & ~sdhi_srv_rspend, reg.*.SD_INFO1);

    // dispatch writes W0C ~snapshot instead of 0 so concurrent flags survive.
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_attach_handler(stubSdhiCb, null));
    reg.*.SD_INFO1 = sdhi_srv_rspend;
    hal.direct.ra8_sdhi_dispatch(inst_0);
    try std.testing.expectEqual(@as(u32, 1), sdhi_cb_count);
    try std.testing.expectEqual(sdhi_srv_rspend, sdhi_cb_last_mask);
    try std.testing.expectEqual(info1_w0c_mask & ~sdhi_srv_rspend, reg.*.SD_INFO1);
}

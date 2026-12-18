//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-boost tests for ra8_io_blockdev_sdhi.c.

const std = @import("std");
const c = @import("storage_test_compat");

const k_sdhi_cov_fill_write: u8 = 0xA5;
const k_sdhi_cov_fill_readback: u8 = 0x5A;
const k_cov_sdhi_inst: u8 = 0;
const k_cov_sdhi_rsp10: u32 = 0xC00001AA;
const k_cov_sdhi_rsp32: u32 = 0xF0000000;
const k_cov_sdhi_rsp54: u32 = 0x00000000;
const k_cov_sdhi_rsp76: u32 = 0x40000000;
const k_cov_sdhi_rspend_bit: u32 = 0x00000001;
const k_cov_sdhi_expect_blocks: u32 = 62915584;

var s_cov_inst: u8 = 0;

fn covRspendHook() callconv(.c) void {
    const reg = c.ra8_sdhi(s_cov_inst);
    if (reg == null) return;
    reg.*.SD_INFO1 = reg.*.SD_INFO1 | k_cov_sdhi_rspend_bit;
}

fn covHookArm(inst: u8) !void {
    s_cov_inst = inst;
    const reg = c.ra8_sdhi(inst);
    try std.testing.expect(reg != null);
    reg.*.SD_RSP10 = k_cov_sdhi_rsp10;
    reg.*.SD_RSP32 = k_cov_sdhi_rsp32;
    reg.*.SD_RSP54 = k_cov_sdhi_rsp54;
    reg.*.SD_RSP76 = k_cov_sdhi_rsp76;
    reg.*.SD_INFO1 = reg.*.SD_INFO1 | k_cov_sdhi_rspend_bit;
    c.ra8_fake_mmio_set_poll_hook(covRspendHook);
}

fn covHookDisarm() void {
    c.ra8_fake_mmio_set_poll_hook(null);
}

fn covPrep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_sdcard_deinit();
}

fn covCardUp() !void {
    try covHookArm(k_cov_sdhi_inst);
    const cfg: c.ra8_sdcard_cfg_t = .{ .instance = k_cov_sdhi_inst };
    const err = c.ra8_sdcard_init(&cfg);
    covHookDisarm();
    try std.testing.expectEqual(c.k_ra8_ok, err);
}

test "sdhi_init NULL guard + bind" {
    covPrep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_io_blockdev_sdhi_init(null));

    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdhi_init(&bd));
    try std.testing.expect(bd.iface != null);
}

test "sdhi_read forwards to card driver" {
    covPrep();
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdhi_init(&bd));

    var buf: [c.k_ra8_io_block_size_bytes]u8 = @splat(k_sdhi_cov_fill_write);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_blockdev_read(&bd, 0, 1, &buf));
}

test "sdhi_write forwards to card driver" {
    covPrep();
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdhi_init(&bd));

    var buf: [c.k_ra8_io_block_size_bytes]u8 = @splat(k_sdhi_cov_fill_readback);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_blockdev_write(&bd, 0, 1, &buf));
}

test "sdhi_get_caps error leg" {
    covPrep();
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdhi_init(&bd));

    var caps: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_io_blockdev_get_caps(&bd, &caps));
}

test "sdhi_get_caps success snapshot" {
    covPrep();
    try covCardUp();

    var blocks: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_get_capacity(&blocks));
    try std.testing.expectEqual(k_cov_sdhi_expect_blocks, blocks);

    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_sdhi_init(&bd));

    var caps: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(k_cov_sdhi_expect_blocks, caps.block_count);
    try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u32, c.k_ra8_io_block_size_bytes), caps.program_size_bytes);
    try std.testing.expectEqual(@as(u16, c.k_ra8_io_block_size_bytes), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u8, c.k_ra8_io_erase_value_zero), caps.erase_value);
    try std.testing.expect(!caps.must_erase_before_write);
    try std.testing.expect(!caps.read_only);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdcard_deinit());
}

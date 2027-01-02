//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-boost tests for ra8_io_blockdev_sdhi.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const Ra8SdhiBusWidth = u8;
const ra8_sdhi_bus_width_4bit: Ra8SdhiBusWidth = 4;
const Ra8SdcardCardType = u8;
const ra8_sdcard_type_unknown: Ra8SdcardCardType = 0;
const ra8_sdcard_type_sdsc: Ra8SdcardCardType = 1;
const ra8_sdcard_type_sdhc: Ra8SdcardCardType = 2;
const ra8_sdcard_type_sdxc: Ra8SdcardCardType = 3;

const Ra8SdcardCfg = extern struct {
    instance: u8 = 0,
    bus_width: Ra8SdhiBusWidth = 0,
};

const sdhi_cov_fill_write: u8 = 0xA5;
const sdhi_cov_fill_readback: u8 = 0x5A;
const cov_sdhi_inst: u8 = 0;
const cov_sdhi_rsp10: u32 = 0xC00001AA;
const cov_sdhi_rsp32: u32 = 0xF0000000;
const cov_sdhi_rsp54: u32 = 0x00000000;
const cov_sdhi_rsp76: u32 = 0x40000000;
const cov_sdhi_rspend_bit: u32 = 0x00000001;
const cov_sdhi_expect_blocks: u32 = 62915584;

var cov_inst: u8 = 0;

fn covRspendHook() void {
    const reg = soc.sdhi.ra8_sdhi(cov_inst);
    if (reg == null) return;
    reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | cov_sdhi_rspend_bit;
    reg.?.*.SD_INFO2 = reg.?.*.SD_INFO2 | (1 << 13);
}

fn covHookArm(inst: u8) !void {
    cov_inst = inst;
    const reg = soc.sdhi.ra8_sdhi(inst);
    try std.testing.expect(reg != null);
    reg.?.*.SD_RSP10 = cov_sdhi_rsp10;
    reg.?.*.SD_RSP32 = cov_sdhi_rsp32;
    reg.?.*.SD_RSP54 = cov_sdhi_rsp54;
    reg.?.*.SD_RSP76 = cov_sdhi_rsp76;
    reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | cov_sdhi_rspend_bit;
    mocks.ra8_fake_mmio_set_poll_hook(covRspendHook);
}

fn covHookDisarm() void {
    mocks.ra8_fake_mmio_set_poll_hook(null);
}

fn covPrep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = ext_ic.abi.ra8_sdcard_deinit();
}

fn covCardUp() !void {
    try covHookArm(cov_sdhi_inst);
    const cfg: Ra8SdcardCfg = .{ .instance = cov_sdhi_inst };
    const err = ext_ic.abi.ra8_sdcard_init(&cfg);
    covHookDisarm();
    try std.testing.expectEqual(fw_core.err.ok, err);
}

test "sdhi_init NULL guard + bind" {
    covPrep();
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_io.blockdev_sdhi.ra8_io_blockdev_sdhi_init(null));

    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdhi.ra8_io_blockdev_sdhi_init(&bd));
    try std.testing.expect(bd.iface != null);
}

test "sdhi_read forwards to card driver" {
    covPrep();
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdhi.ra8_io_blockdev_sdhi_init(&bd));

    var buf: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(sdhi_cov_fill_write);
    try std.testing.expectEqual(fw_core.err.invalid_state, ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &buf));
}

test "sdhi_write forwards to card driver" {
    covPrep();
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdhi.ra8_io_blockdev_sdhi_init(&bd));

    var buf: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(sdhi_cov_fill_readback);
    try std.testing.expectEqual(fw_core.err.invalid_state, ra8_io.blockdev.ra8_io_blockdev_write(&bd, 0, 1, &buf));
}

test "sdhi_get_caps error leg" {
    covPrep();
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdhi.ra8_io_blockdev_sdhi_init(&bd));

    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.invalid_state, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
}

test "sdhi_get_caps success snapshot" {
    covPrep();
    try covCardUp();

    var blocks: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_get_capacity(&blocks));
    try std.testing.expectEqual(cov_sdhi_expect_blocks, blocks);

    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev_sdhi.ra8_io_blockdev_sdhi_init(&bd));

    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(cov_sdhi_expect_blocks, caps.block_count);
    try std.testing.expectEqual(@as(u32, 1), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u32, ra8_io.blockdev_sdhi.block_bytes), caps.program_size_bytes);
    try std.testing.expectEqual(@as(u16, ra8_io.blockdev_sdhi.block_bytes), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u8, ra8_io.blockdev_sdhi.erase_value_zero), caps.erase_value);
    try std.testing.expect(!caps.must_erase_before_write);
    try std.testing.expect(!caps.read_only);

    try std.testing.expectEqual(fw_core.err.ok, ext_ic.abi.ra8_sdcard_deinit());
}

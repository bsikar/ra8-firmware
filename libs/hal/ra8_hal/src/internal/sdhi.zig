//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure logic, register layout, and constants for the RA8D2 SDHI driver
//! (RA8FW-1529, HUM Ch 47).

pub const base_secure: usize = 0x4025_2000;
pub const stride: usize = 0x400;
pub const instance_count: u8 = 2;

const mstp_sdhi0: u16 = (2 << 8) | 12;
const mstp_sdhi1: u16 = (2 << 8) | 11;

pub const soft_rst_assert: u32 = 0x0000_0000;
pub const soft_rst_release: u32 = 0x0000_0001;
pub const clk_ctrl_default: u32 = 0x0000_0020;
const clk_ctrl_clken_mask: u32 = 0x0000_0100;
const clk_ctrl_clkctrlen_mask: u32 = 0x0000_0200;
pub const clk_ctrl_setting_mask: u32 = 0x0000_00FF;
pub const info1_rspend_mask: u32 = 0x0000_0001;

/// SD_INFO1_MASK / SD_INFO2_MASK all-masked values (1 = masked, 0 = unmasked,
/// HUM Ch 47.2.12-13 pp 3136-3137, RA8FW-2460).
pub const info1_mask_all: u32 = 0x0000_031D;
pub const info2_mask_all: u32 = 0x0000_8B7F;
/// SD_INFO2.SD_CLK_CTRLEN (bit 13): must be 1 before writing SD_CLK_CTRL (HUM p 3132).
pub const info2_clk_ctrlen_mask: u32 = 1 << 13;
pub const info2_bre_mask: u32 = 0x0000_0100;
pub const info2_bwe_mask: u32 = 0x0000_0200;
pub const info2_brem_bwem: u32 = 0x0000_0300;
pub const stop_seccnt_en: u32 = 0x0000_0100;
pub const dmaen_set: u32 = 0x0000_0002;

pub const cmd_set_bus_width: u32 = 6;
pub const cmd_emmc_switch: u32 = 6;
pub const cmd_stop_transmission: u32 = 12;
pub const cmd_read_single_block: u32 = 17;
pub const cmd_read_multi_block: u32 = 18;
pub const cmd_write_single_block: u32 = 24;
pub const cmd_write_multi_block: u32 = 25;
pub const cmd_app_cmd: u32 = 55;

pub const block_bytes: u32 = 512;
pub const fifo_word_bytes: usize = 4;
pub const words_per_block: u32 = 128;
/// Largest single-transfer block count whose byte span fits in 32-bit address space.
pub const max_blocks: u32 = 0x007F_FFFF;

pub const option_top_default: u32 = 0x0000_00E0;
pub const option_rsvd_bit14: u32 = 0x0000_4000;
pub const option_width8_bit: u32 = 0x0000_2000;
pub const option_width_bit: u32 = 0x0000_8000;
pub const option_width_mask: u32 = option_width_bit | option_width8_bit;
pub const option_bus_1bit: u32 = option_width_bit | option_rsvd_bit14 | option_top_default;

pub const acmd6_arg_4bit: u32 = 0x0000_0002;
const r1_app_cmd_mask: u32 = 0x0000_0020;
pub const r1_error_mask: u32 = 0xFDF9_0008;
pub const cmd6_arg_8bit: u32 = 0x0300_0000 | 0x00B7_0000 | 0x0000_0200;
pub const rca_arg_shift: u5 = 16;

const bus_width_1bit: u8 = 1;
pub const bus_width_4bit: u8 = 4;
pub const bus_width_8bit: u8 = 8;

pub const cmd_spin: u32 = 2_000_000;
pub const fifo_spin: u32 = 1_000_000;

/// Mirrors `RSdhiRegs` word-for-word so MMIO field pointers match C offsets.
pub const Regs = extern struct {
    SD_CMD: u32,
    _r0: u32 = 0,
    SD_ARG: u32,
    SD_ARG1: u32,
    SD_STOP: u32,
    SD_SECCNT: u32,
    SD_RSP10: u32,
    SD_RSP1: u32,
    SD_RSP32: u32,
    SD_RSP3: u32,
    SD_RSP54: u32,
    SD_RSP5: u32,
    SD_RSP76: u32,
    SD_RSP7: u32,
    SD_INFO1: u32,
    SD_INFO2: u32,
    SD_INFO1_MASK: u32,
    SD_INFO2_MASK: u32,
    SD_CLK_CTRL: u32,
    SD_SIZE: u32,
    SD_OPTION: u32,
    _r1: u32 = 0,
    SD_ERR_STS1: u32,
    SD_ERR_STS2: u32,
    SD_BUF0: u32,
    _r2: u32 = 0,
    SDIO_MODE: u32,
    SDIO_INFO1: u32,
    SDIO_INFO1_MASK: u32,
    _r3: [79]u32 = @splat(0),
    SD_DMAEN: u32,
    _r4: [3]u32 = @splat(0),
    SOFT_RST: u32,
    _r5: [2]u32 = @splat(0),
    SDIF_MODE: u32,
    _r6: [4]u32 = @splat(0),
    EXT_SWAP: u32,
};

comptime {
    if (@offsetOf(Regs, "SD_INFO1") != 0x38) @compileError("SD_INFO1 offset");
    if (@offsetOf(Regs, "SD_INFO2") != 0x3C) @compileError("SD_INFO2 offset");
    if (@offsetOf(Regs, "SD_DMAEN") != 0x1B0) @compileError("SD_DMAEN offset");
    if (@offsetOf(Regs, "SOFT_RST") != 0x1C0) @compileError("SOFT_RST offset");
    if (@offsetOf(Regs, "SDIF_MODE") != 0x1CC) @compileError("SDIF_MODE offset");
    if (@offsetOf(Regs, "EXT_SWAP") != 0x1E0) @compileError("EXT_SWAP offset");
}

pub fn mstpId(instance: u8) ?u16 {
    return switch (instance) {
        0 => mstp_sdhi0,
        1 => mstp_sdhi1,
        else => null,
    };
}

pub fn clockControlWord(current_ctrl: u32, divider: u32) u32 {
    const preserved = current_ctrl & (clk_ctrl_clkctrlen_mask | clk_ctrl_clken_mask);
    return (divider & clk_ctrl_setting_mask) | preserved;
}

pub fn busWidthOption(current_option: u32, width: u8) ?u32 {
    const sel: u32 = switch (width) {
        bus_width_1bit => option_width_bit,
        bus_width_4bit => 0,
        bus_width_8bit => option_width8_bit,
        else => return null,
    };
    return (current_option & ~option_width_mask) | sel;
}

pub fn acmd6Accepted(cmd55_rsp: u32, acmd6_rsp: u32) bool {
    const app_cmd_ready = (cmd55_rsp & r1_app_cmd_mask) != 0;
    const acmd6_clean = (acmd6_rsp & r1_error_mask) == 0;
    return app_cmd_ready and acmd6_clean;
}

pub fn packFifoWord(src: *const [4]u8) u32 {
    return @as(u32, src[0]) |
        (@as(u32, src[1]) << 8) |
        (@as(u32, src[2]) << 16) |
        (@as(u32, src[3]) << 24);
}

pub fn unpackFifoWord(word: u32, dst: *[4]u8) void {
    dst[0] = @truncate(word & 0xFF);
    dst[1] = @truncate((word >> 8) & 0xFF);
    dst[2] = @truncate((word >> 16) & 0xFF);
    dst[3] = @truncate((word >> 24) & 0xFF);
}

/// Total 32-bit FIFO words for `block_count` 512-byte sectors, or null when
/// `block_count` is zero or would overflow a 32-bit byte/word span.
pub fn transferWords(block_count: u32) ?u32 {
    if (block_count == 0 or block_count > max_blocks) return null;
    return block_count * words_per_block;
}

const std = @import("std");
const sdhi = @This();

test "mstp ids and clock divider word" {
    try std.testing.expectEqual(@as(?u16, sdhi.mstp_sdhi0), sdhi.mstpId(0));
    try std.testing.expectEqual(@as(?u16, sdhi.mstp_sdhi1), sdhi.mstpId(1));
    try std.testing.expectEqual(@as(?u16, null), sdhi.mstpId(2));

    const cur: u32 = sdhi.clk_ctrl_clken_mask | sdhi.clk_ctrl_clkctrlen_mask | 0x40;
    try std.testing.expectEqual(@as(u32, sdhi.clk_ctrl_clken_mask | sdhi.clk_ctrl_clkctrlen_mask | 0x04), sdhi.clockControlWord(cur, 0x304));
}

test "bus width option and acmd6 acceptance" {
    try std.testing.expectEqual(@as(?u32, 0x0000_C0E0), sdhi.busWidthOption(0x0000_40E0, sdhi.bus_width_1bit));
    try std.testing.expectEqual(@as(?u32, 0x0000_40E0), sdhi.busWidthOption(0x0000_C0E0, sdhi.bus_width_4bit));
    try std.testing.expectEqual(@as(?u32, 0x0000_60E0), sdhi.busWidthOption(0x0000_C0E0, sdhi.bus_width_8bit));
    try std.testing.expectEqual(@as(?u32, null), sdhi.busWidthOption(0x0000_C0E0, 2));

    try std.testing.expect(sdhi.acmd6Accepted(sdhi.r1_app_cmd_mask, 0));
    try std.testing.expect(!sdhi.acmd6Accepted(0, 0));
    try std.testing.expect(!sdhi.acmd6Accepted(sdhi.r1_app_cmd_mask, 0x0040_0000));
}

test "fifo little-endian word pack and unpack" {
    const src = [4]u8{ 0x78, 0x56, 0x34, 0x12 };
    const w = sdhi.packFifoWord(&src);
    try std.testing.expectEqual(@as(u32, 0x1234_5678), w);
    var dst: [4]u8 = undefined;
    sdhi.unpackFifoWord(w, &dst);
    try std.testing.expectEqualSlices(u8, &src, &dst);
}

test "transferWords rejects zero and u32-overflowing block counts" {
    try std.testing.expectEqual(@as(?u32, null), sdhi.transferWords(0));
    try std.testing.expectEqual(@as(?u32, 128), sdhi.transferWords(1));
    try std.testing.expectEqual(@as(?u32, sdhi.max_blocks * 128), sdhi.transferWords(sdhi.max_blocks));
    try std.testing.expectEqual(@as(?u32, null), sdhi.transferWords(sdhi.max_blocks + 1));
    try std.testing.expectEqual(@as(?u32, null), sdhi.transferWords(0x0200_0000));
    try std.testing.expectEqual(@as(?u32, null), sdhi.transferWords(0xFFFF_FFFF));
}

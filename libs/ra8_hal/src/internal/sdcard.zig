//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SD card protocol over SDHI (RA8FW-791), from ra8_sdcard.c: CSD decode,
//! card classification, addressing, and the identify, ACMD41 and
//! publish/select command sequences. Generic over a host with
//! send(cmd, arg, rsp) u16 and failed(err, msg) bool (logs on error).

pub const ok: u16 = 0;
pub const err_hw_init_failed: u16 = 0x201;

pub const type_unknown: u8 = 0;
const type_sdsc: u8 = 1;
const type_sdhc: u8 = 2;
const type_sdxc: u8 = 3;

pub const cmd0_go_idle: u32 = 0;
pub const cmd2_all_send_cid: u32 = 2;
const cmd3_send_rca: u32 = 3;
pub const cmd7_select: u32 = 7;
const cmd8_send_if_cond: u32 = 8;
const cmd9_send_csd: u32 = 9;
pub const cmd55_app: u32 = 55;
const acmd41_op_cond: u32 = 41;

pub const cmd8_pattern: u32 = 0x1AA;
pub const cmd8_mask: u32 = 0xFFF;
/// HCS plus the 2.7 to 3.6 V window.
const acmd41_arg: u32 = 0x4000_0000 | 0x00FF_8000;
pub const ocr_busy_done: u32 = 0x8000_0000;
pub const ocr_ccs: u32 = 0x4000_0000;
pub const retry_max: u32 = 1000;
pub const default_clk_div: u32 = 4;
pub const block_size: u32 = 512;
pub const sdhc_threshold_blocks: u32 = 4_194_304;

/// CSD v2 counts 512 KiB units; v1 is converted to 512-byte sectors.
/// Computes in u64 and saturates at u32 max so max-size SDXC or large
/// READ_BL_LEN fields never wrap capacity to 0.
fn decodeCsd(rsp: *const [4]u32, out_blocks: *u32) u16 {
    const structure = (rsp[3] >> 30) & 0x3;
    if (structure == 1) {
        const c_size: u64 = (((rsp[2] & 0x3F) << 16) | ((rsp[1] >> 16) & 0xFFFF)) & 0x3F_FFFF;
        const blocks: u64 = (c_size + 1) * 1024;
        out_blocks.* = if (blocks > 0xFFFF_FFFF) 0xFFFF_FFFF else @intCast(blocks);
        return ok;
    }
    if (structure == 0) {
        const read_bl_len: u6 = @intCast((rsp[2] >> 16) & 0xF);
        const c_size: u64 = (((rsp[2] & 0x3) << 10) | ((rsp[1] >> 22) & 0x3FF)) & 0xFFF;
        const mult_shift: u6 = @intCast(((rsp[1] >> 7) & 0x7) + 2);
        const blocknr: u64 = (c_size + 1) * (@as(u64, 1) << mult_shift);
        const blocks: u64 = (blocknr * (@as(u64, 1) << read_bl_len)) / block_size;
        out_blocks.* = if (blocks > 0xFFFF_FFFF) 0xFFFF_FFFF else @intCast(blocks);
        return ok;
    }
    return err_hw_init_failed;
}

/// Overflow-safe block-range check: rejects LBA+count wraparound past u32 max.
pub fn rangeValid(lba: u32, count: u32, capacity_blocks: u32) bool {
    if (count == 0) return false;
    return @as(u64, lba) + @as(u64, count) <= @as(u64, capacity_blocks);
}

pub fn classify(high_capacity: bool, blocks: u32) u8 {
    if (!high_capacity) return type_sdsc;
    if (blocks > sdhc_threshold_blocks * 16) return type_sdxc;
    return type_sdhc;
}

/// SDSC cards are byte-addressed.
pub fn cardAddress(kind: u8, lba: u32) u32 {
    return if (kind == type_sdsc) lba *% block_size else lba;
}

/// CMD0, then CMD8 with the low 12 bits echoed back.
pub fn identify(host: anytype) u16 {
    var rsp: [4]u32 = @splat(0);
    const e0 = host.send(cmd0_go_idle, 0, &rsp);
    if (host.failed(e0, "cmd0")) return e0;
    const e8 = host.send(cmd8_send_if_cond, cmd8_pattern, &rsp);
    if (host.failed(e8, "cmd8")) return e8;
    if (rsp[0] & cmd8_mask != cmd8_pattern & cmd8_mask) return err_hw_init_failed;
    return ok;
}

/// CMD55 + ACMD41 until OCR.busy sets, at most retry_max rounds.
pub fn acmd41(host: anytype, out_ocr: *u32) u16 {
    var rsp: [4]u32 = @splat(0);
    var i: u32 = 0;
    while (i < retry_max) : (i += 1) {
        const e55 = host.send(cmd55_app, 0, &rsp);
        if (e55 != ok) return e55;
        const e41 = host.send(acmd41_op_cond, acmd41_arg, &rsp);
        if (e41 != ok) return e41;
        if (rsp[0] & ocr_busy_done != 0) {
            out_ocr.* = rsp[0];
            return ok;
        }
    }
    return err_hw_init_failed;
}

/// CMD2, CMD3 (RCA in rsp0[31:16]).
fn publishRca(host: anytype, out_rca: *u16) u16 {
    var rsp: [4]u32 = @splat(0);
    const e2 = host.send(cmd2_all_send_cid, 0, &rsp);
    if (host.failed(e2, "cmd2")) return e2;
    const e3 = host.send(cmd3_send_rca, 0, &rsp);
    if (host.failed(e3, "cmd3")) return e3;
    out_rca.* = @truncate(rsp[0] >> 16);
    return ok;
}

/// RCA, CMD9 (CSD) and decode, then CMD7 to put the card in TRAN.
pub fn publishAndSelect(host: anytype, out_rca: *u16, out_blocks: *u32) u16 {
    var rca: u16 = 0;
    const rca_err = publishRca(host, &rca);
    if (rca_err != ok) return rca_err;
    const rca_arg = @as(u32, rca) << 16;
    var rsp: [4]u32 = @splat(0);
    const e9 = host.send(cmd9_send_csd, rca_arg, &rsp);
    if (host.failed(e9, "cmd9")) return e9;
    const dec = decodeCsd(&rsp, out_blocks);
    if (dec != ok) return dec;
    const e7 = host.send(cmd7_select, rca_arg, &rsp);
    if (host.failed(e7, "cmd7")) return e7;
    out_rca.* = rca;
    return ok;
}

const std = @import("std");
const sd = @This();

const Fake = struct {
    cmds: [8]u32 = @splat(0),
    args: [8]u32 = @splat(0),
    sends: usize = 0,
    fail_cmd: u32 = 0xFF,
    echo: u32 = 0x1AA,
    ready_after: usize = 1,
    rounds: usize = 0,
    csd: [4]u32 = .{ 0, 0x1D_0000, 0, 0x4000_0000 },
    logged: ?[*:0]const u8 = null,

    pub fn send(self: *Fake, cmd: u32, arg: u32, rsp: *[4]u32) u16 {
        if (self.sends < 8) {
            self.cmds[self.sends] = cmd;
            self.args[self.sends] = arg;
        }
        self.sends += 1;
        if (cmd == self.fail_cmd) return 0x203;
        switch (cmd) {
            sd.cmd8_send_if_cond => rsp[0] = self.echo,
            sd.acmd41_op_cond => {
                self.rounds += 1;
                rsp[0] = if (self.rounds >= self.ready_after) 0xC0FF_8000 else 0x00FF_8000;
            },
            sd.cmd3_send_rca => rsp[0] = 0xB368_0500,
            sd.cmd9_send_csd => rsp.* = self.csd,
            else => {},
        }
        return sd.ok;
    }
    pub fn failed(self: *Fake, err: u16, msg: [*:0]const u8) bool {
        if (err == sd.ok) return false;
        self.logged = msg;
        return true;
    }
};

test "CSD v2 counts 512 KiB units" {
    var blocks: u32 = 0;
    const rsp = [4]u32{ 0, 0x1D_0000 << 0, 0, 0x4000_0000 };
    try std.testing.expectEqual(sd.ok, sd.decodeCsd(&rsp, &blocks));
    try std.testing.expectEqual(@as(u32, (0x1D + 1) * 1024), blocks);
    const big = [4]u32{ 0, 0xEDC8_0000, 0x0000_0001, 0x4000_0000 };
    try std.testing.expectEqual(sd.ok, sd.decodeCsd(&big, &blocks));
    try std.testing.expectEqual(@as(u32, (0x1_EDC8 + 1) * 1024), blocks);
}

test "CSD v1 converts to 512-byte sectors; other structures fail" {
    // READ_BL_LEN 10, C_SIZE 0xFFF, C_SIZE_MULT 7: 4096 * 512 * 1024 / 512.
    const rsp = [4]u32{ 0, (0x3FF << 22) | (7 << 7), (10 << 16) | 0x3, 0 };
    var blocks: u32 = 0;
    try std.testing.expectEqual(sd.ok, sd.decodeCsd(&rsp, &blocks));
    try std.testing.expectEqual(@as(u32, 4096 * 512 * 2), blocks);
    const bad = [4]u32{ 0, 0, 0, 0x8000_0000 };
    blocks = 7;
    try std.testing.expectEqual(sd.err_hw_init_failed, sd.decodeCsd(&bad, &blocks));
    try std.testing.expectEqual(@as(u32, 7), blocks);
}

test "classification and card addressing" {
    try std.testing.expectEqual(sd.type_sdsc, sd.classify(false, 1 << 30));
    try std.testing.expectEqual(sd.type_sdhc, sd.classify(true, 67_108_864));
    try std.testing.expectEqual(sd.type_sdxc, sd.classify(true, 67_108_865));
    try std.testing.expectEqual(@as(u32, 5 * 512), sd.cardAddress(sd.type_sdsc, 5));
    try std.testing.expectEqual(@as(u32, 5), sd.cardAddress(sd.type_sdhc, 5));
}

test "identify sends CMD0 then CMD8 and checks the echo" {
    var host = Fake{};
    try std.testing.expectEqual(sd.ok, sd.identify(&host));
    try std.testing.expectEqualSlices(u32, &.{ 0, 8 }, host.cmds[0..2]);
    try std.testing.expectEqual(@as(u32, 0x1AA), host.args[1]);
    host = Fake{ .echo = 0x1AB };
    try std.testing.expectEqual(sd.err_hw_init_failed, sd.identify(&host));
    host = Fake{ .fail_cmd = 0 };
    try std.testing.expectEqual(@as(u16, 0x203), sd.identify(&host));
    try std.testing.expectEqualStrings("cmd0", std.mem.span(host.logged.?));
}

test "ACMD41 repeats CMD55 + ACMD41 until busy clears" {
    var host = Fake{ .ready_after = 3 };
    var ocr: u32 = 0;
    try std.testing.expectEqual(sd.ok, sd.acmd41(&host, &ocr));
    try std.testing.expectEqual(@as(u32, 0xC0FF_8000), ocr);
    try std.testing.expectEqual(@as(usize, 6), host.sends);
    try std.testing.expectEqualSlices(u32, &.{ 55, 41, 55, 41 }, host.cmds[0..4]);
    try std.testing.expectEqual(sd.acmd41_arg, host.args[1]);
}

test "ACMD41 gives up after 1000 rounds" {
    var host = Fake{ .ready_after = 5000 };
    var ocr: u32 = 0x55;
    try std.testing.expectEqual(sd.err_hw_init_failed, sd.acmd41(&host, &ocr));
    try std.testing.expectEqual(@as(usize, 2000), host.sends);
    try std.testing.expectEqual(@as(u32, 0x55), ocr);
}

test "publish and select: CMD2, CMD3, CMD9 and CMD7 with RCA<<16" {
    var host = Fake{};
    var rca: u16 = 0;
    var blocks: u32 = 0;
    try std.testing.expectEqual(sd.ok, sd.publishAndSelect(&host, &rca, &blocks));
    try std.testing.expectEqual(@as(u16, 0xB368), rca);
    try std.testing.expectEqual(@as(u32, 30 * 1024), blocks);
    try std.testing.expectEqualSlices(u32, &.{ 2, 3, 9, 7 }, host.cmds[0..4]);
    try std.testing.expectEqual(@as(u32, 0xB368_0000), host.args[2]);
    try std.testing.expectEqual(@as(u32, 0xB368_0000), host.args[3]);
    host = Fake{ .fail_cmd = 7 };
    rca = 0;
    try std.testing.expectEqual(@as(u16, 0x203), sd.publishAndSelect(&host, &rca, &blocks));
    try std.testing.expectEqual(@as(u16, 0), rca);
    try std.testing.expectEqualStrings("cmd7", std.mem.span(host.logged.?));
}

test "rangeValid rejects LBA+count u32 wraparound and CSD v2/v1 saturate instead of wrapping" {
    try std.testing.expect(sd.rangeValid(0, 100, 100));
    try std.testing.expect(!sd.rangeValid(100, 1, 100));
    try std.testing.expect(!sd.rangeValid(0xFFFF_FFFF, 2, 1000));
    try std.testing.expect(!sd.rangeValid(0xFFFF_FFF0, 32, 0xFFFF_FFFF));
    try std.testing.expect(!sd.rangeValid(0, 0, 100));

    // Max 22-bit CSD v2 c_size = 0x3F_FFFF (2 TiB): saturates to max u32 instead of 0
    var blocks: u32 = 0;
    const max_v2 = [4]u32{ 0, 0xFFFF_0000, 0x0000_003F, 0x4000_0000 };
    try std.testing.expectEqual(sd.ok, sd.decodeCsd(&max_v2, &blocks));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), blocks);

    // CSD v1 with READ_BL_LEN=15 does not wrap to 0
    const big_v1 = [4]u32{ 0, (0x3FF << 22) | (7 << 7), (15 << 16) | 0x3, 0 };
    try std.testing.expectEqual(sd.ok, sd.decodeCsd(&big_v1, &blocks));
    try std.testing.expectEqual(@as(u32, 4096 * 512 * 64), blocks);
}

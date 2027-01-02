//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RMAC IRQ status read/clear and statistics snapshot (RA8FW-748), ported
//! from ra8_rmac_mgmt. Registers come in through an `mmio` value with
//! read32/write32 so host tests can use a plain buffer. HUM Ch 33.4.

pub const codes = struct {
    pub const ok: u16 = 0x000;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
};
const err = codes;

pub const port_count: u8 = 2;
pub const pfc_group_count = 2;
pub const pfc_rx_count = 8;

pub const off = struct {
    pub const mpim: usize = 0x008;
    pub const mrmac0: usize = 0x084;
    pub const mrmac1: usize = 0x088;
    pub const meis: usize = 0x200;
    pub const meid: usize = 0x208;
    /// MMISn at 0x210 + 0x10*n, MMIDn at 0x218 + 0x10*n.
    pub const mmis0: usize = 0x210;
    pub const mmid0: usize = 0x218;
    pub const mon_step: usize = 0x10;
    pub const mmpftct: usize = 0x300;
    pub const mapftct: usize = 0x304;
    pub const mpfrct: usize = 0x308;
    pub const mfcict: usize = 0x30C;
    pub const meeect: usize = 0x310;
    pub const mmpcftct: usize = 0x320;
    pub const mapcftct: usize = 0x330;
    pub const mpcfrct: usize = 0x340;
    pub const mrovfc: usize = 0x360;
    pub const mrhcrcec: usize = 0x364;
    /// MRGFCE .. MRXBCPL: 21 consecutive words.
    pub const rx_block: usize = 0x408;
    /// MTGFCE .. MTXBCPL: 10 consecutive words.
    pub const tx_block: usize = 0x508;
};

/// Mirrors ra8_rmac_status_t.
pub const Status = extern struct {
    err_status: u32 = 0,
    mon_status: [3]u32 = @splat(0),
    phy_monitor: u32 = 0,
    mrmac0: u32 = 0,
    mrmac1: u32 = 0,
};

/// Mirrors ra8_rmac_stats_t: pause/PFC/EEE, then 23 RX words, then 10 TX.
pub const Stats = extern struct {
    pause_tx_manual: u32 = 0,
    pause_tx_auto: u32 = 0,
    pause_rx: u32 = 0,
    false_carrier: u32 = 0,
    eee_count: u32 = 0,
    pfc_tx_manual: [pfc_group_count]u32 = @splat(0),
    pfc_tx_auto: [pfc_group_count]u32 = @splat(0),
    pfc_rx: [pfc_rx_count]u32 = @splat(0),
    rx_overflow: u32 = 0,
    rx_hdr_crc_err: u32 = 0,
    rx: [21]u32 = @splat(0),
    tx: [10]u32 = @splat(0),
};

comptime {
    if (@sizeOf(Status) != 28) @compileError("ra8_rmac_status_t is 28 bytes");
    if (@sizeOf(Stats) != 200) @compileError("ra8_rmac_stats_t is 200 bytes");
    if (@offsetOf(Stats, "rx_overflow") != 68) @compileError("rx_overflow sits at +68");
    if (@offsetOf(Stats, "tx") != 160) @compileError("tx_good_e sits at +160");
}

pub fn getStatus(mmio: anytype, ops: anytype, port: u8, out: ?*Status) u16 {
    const o = out orelse {
        ops.logError("rmac_get_status: out must not be nullptr");
        return err.null_ptr;
    };
    if (port >= port_count) {
        ops.logError("rmac_get_status: port out of range");
        return err.invalid_arg;
    }
    o.err_status = mmio.read32(off.meis);
    for (&o.mon_status, 0..) |*m, i| m.* = mmio.read32(off.mmis0 + i * off.mon_step);
    o.phy_monitor = mmio.read32(off.mpim);
    o.mrmac0 = mmio.read32(off.mrmac0);
    o.mrmac1 = mmio.read32(off.mrmac1);
    return err.ok;
}

/// Writes the disable registers, then the status registers with the masked
/// bits cleared, so a fake without RW1C ends in the hardware's state.
pub fn clearStatus(mmio: anytype, ops: anytype, port: u8, err_mask: u32, mon: [3]u32) u16 {
    if (port >= port_count) {
        ops.logError("rmac_clear_status: port out of range");
        return err.invalid_arg;
    }
    mmio.write32(off.meid, err_mask);
    for (mon, 0..) |m, i| mmio.write32(off.mmid0 + i * off.mon_step, m);
    mmio.write32(off.meis, mmio.read32(off.meis) & ~err_mask);
    for (mon, 0..) |m, i| {
        const at = off.mmis0 + i * off.mon_step;
        mmio.write32(at, mmio.read32(at) & ~m);
    }
    return err.ok;
}

fn readWords(mmio: anytype, base: usize, dst: []u32) void {
    for (dst, 0..) |*d, i| d.* = mmio.read32(base + i * 4);
}

pub fn readStats(mmio: anytype, ops: anytype, port: u8, out: ?*Stats) u16 {
    const o = out orelse {
        ops.logError("read_stats: out must not be nullptr");
        return err.null_ptr;
    };
    if (port >= port_count) {
        ops.logError("read_stats: port out of range");
        return err.invalid_arg;
    }
    o.pause_tx_manual = mmio.read32(off.mmpftct);
    o.pause_tx_auto = mmio.read32(off.mapftct);
    o.pause_rx = mmio.read32(off.mpfrct);
    o.false_carrier = mmio.read32(off.mfcict);
    o.eee_count = mmio.read32(off.meeect);
    readWords(mmio, off.mmpcftct, &o.pfc_tx_manual);
    readWords(mmio, off.mapcftct, &o.pfc_tx_auto);
    readWords(mmio, off.mpcfrct, &o.pfc_rx);
    o.rx_overflow = mmio.read32(off.mrovfc);
    o.rx_hdr_crc_err = mmio.read32(off.mrhcrcec);
    readWords(mmio, off.rx_block, &o.rx);
    readWords(mmio, off.tx_block, &o.tx);
    return err.ok;
}

const std = @import("std");
const mg = @This();

/// A plain register file: each word starts at offset/4 + 1 so every read is
/// distinguishable; writes are recorded in order.
const Regs = struct {
    words: [0x600 / 4]u32 = undefined,
    writes: [16]usize = undefined,
    nwrites: usize = 0,

    fn init() Regs {
        var r: Regs = .{};
        for (&r.words, 0..) |*w, i| w.* = @intCast(i + 1);
        return r;
    }
    pub fn read32(self: *Regs, o: usize) u32 {
        return self.words[o / 4];
    }
    pub fn write32(self: *Regs, o: usize, v: u32) void {
        self.writes[self.nwrites] = o;
        self.nwrites += 1;
        self.words[o / 4] = v;
    }
    fn at(self: *const Regs, o: usize) u32 {
        return self.words[o / 4];
    }
};

const Log = struct {
    n: u32 = 0,
    pub fn logError(self: *Log, _: [:0]const u8) void {
        self.n += 1;
    }
};

test "bad port and null out are refused and logged without touching registers" {
    var r = Regs.init();
    var log: Log = .{};
    var st: mg.Status = undefined;
    var stats: mg.Stats = undefined;
    try std.testing.expectEqual(codes.invalid_arg, mg.getStatus(&r, &log, 2, &st));
    try std.testing.expectEqual(codes.null_ptr, mg.getStatus(&r, &log, 0, null));
    try std.testing.expectEqual(codes.invalid_arg, mg.clearStatus(&r, &log, 7, 1, .{ 1, 1, 1 }));
    try std.testing.expectEqual(codes.invalid_arg, mg.readStats(&r, &log, 2, &stats));
    try std.testing.expectEqual(codes.null_ptr, mg.readStats(&r, &log, 1, null));
    try std.testing.expectEqual(@as(u32, 5), log.n);
    try std.testing.expectEqual(@as(usize, 0), r.nwrites);
}

test "get_status reads MEIS, MMIS0..2, MPIM and MRMAC0/1" {
    var r = Regs.init();
    var log: Log = .{};
    var st: mg.Status = undefined;
    try std.testing.expectEqual(codes.ok, mg.getStatus(&r, &log, 1, &st));
    try std.testing.expectEqual(r.at(off.meis), st.err_status);
    try std.testing.expectEqual([3]u32{ r.at(0x210), r.at(0x220), r.at(0x230) }, st.mon_status);
    try std.testing.expectEqual(r.at(off.mpim), st.phy_monitor);
    try std.testing.expectEqual(r.at(off.mrmac0), st.mrmac0);
    try std.testing.expectEqual(r.at(off.mrmac1), st.mrmac1);
}

test "clear_status writes the disables, then clears only the masked status bits" {
    var r = Regs.init();
    var log: Log = .{};
    r.words[off.meis / 4] = 0xFF;
    r.words[0x210 / 4] = 0x0F;
    r.words[0x220 / 4] = 0xF0;
    r.words[0x230 / 4] = 0x33;
    try std.testing.expectEqual(codes.ok, mg.clearStatus(&r, &log, 0, 0x0F, .{ 0x01, 0x10, 0x00 }));
    try std.testing.expectEqual([8]usize{ 0x208, 0x218, 0x228, 0x238, 0x200, 0x210, 0x220, 0x230 }, r.writes[0..8].*);
    try std.testing.expectEqual(@as(u32, 0x0F), r.at(off.meid));
    try std.testing.expectEqual(@as(u32, 0x10), r.at(0x228));
    try std.testing.expectEqual(@as(u32, 0xF0), r.at(off.meis));
    try std.testing.expectEqual(@as(u32, 0x0E), r.at(0x210));
    try std.testing.expectEqual(@as(u32, 0xE0), r.at(0x220));
    try std.testing.expectEqual(@as(u32, 0x33), r.at(0x230));
}

test "read_stats copies every counter from its register" {
    var r = Regs.init();
    var log: Log = .{};
    var s: mg.Stats = undefined;
    try std.testing.expectEqual(codes.ok, mg.readStats(&r, &log, 0, &s));
    try std.testing.expectEqual(r.at(0x300), s.pause_tx_manual);
    try std.testing.expectEqual(r.at(0x304), s.pause_tx_auto);
    try std.testing.expectEqual(r.at(0x308), s.pause_rx);
    try std.testing.expectEqual(r.at(0x30C), s.false_carrier);
    try std.testing.expectEqual(r.at(0x310), s.eee_count);
    try std.testing.expectEqual([2]u32{ r.at(0x320), r.at(0x324) }, s.pfc_tx_manual);
    try std.testing.expectEqual([2]u32{ r.at(0x330), r.at(0x334) }, s.pfc_tx_auto);
    try std.testing.expectEqual(r.at(0x340), s.pfc_rx[0]);
    try std.testing.expectEqual(r.at(0x35C), s.pfc_rx[7]);
    try std.testing.expectEqual(r.at(0x360), s.rx_overflow);
    try std.testing.expectEqual(r.at(0x364), s.rx_hdr_crc_err);
    try std.testing.expectEqual(r.at(0x408), s.rx[0]); // MRGFCE
    try std.testing.expectEqual(r.at(0x438), s.rx[12]); // MRFC
    try std.testing.expectEqual(r.at(0x458), s.rx[20]); // MRXBCPL
    try std.testing.expectEqual(r.at(0x508), s.tx[0]); // MTGFCE
    try std.testing.expectEqual(r.at(0x51C), s.tx[5]); // MTEFC
    try std.testing.expectEqual(r.at(0x52C), s.tx[9]); // MTXBCPL
    try std.testing.expectEqual(@as(usize, 0), r.nwrites);
}

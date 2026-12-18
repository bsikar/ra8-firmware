//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RIIC controller transfers (RA8FW-887, the rest of ra8_i2c.c): polled
//! write with an optional held bus, polled read with the WAIT / NACK /
//! STOP end-of-frame sequence, and the address probe. Built on
//! i2c_bus.zig; exports live in src/i2c_xfer_abi.zig. HUM Ch 39.3.

const bus = @import("i2c_bus.zig");

const off_icdrr: usize = 0x13;
pub const icmr3_wait: u8 = 1 << 6;
pub const icsr2_rdrf: u8 = 1 << 5;
pub const icsr2_tend: u8 = 1 << 6;

/// 7-bit address on the wire: shifted left, R/W in bit 0.
pub fn addressByte(addr7: u8, is_read: bool) u8 {
    return (addr7 << 1) | @intFromBool(is_read);
}

fn setBits(regs: anytype, off: usize, bits: u8) void {
    regs.write8(off, regs.read8(off) | bits);
}

/// Busy gate, clear status, START or repeated START, address byte. On an
/// address failure the bus is stopped and released.
fn begin(regs: anytype, held: *bool, byte: u8) u16 {
    const gate = bus.busyGate(regs, held.*);
    if (gate != 0) return gate;
    bus.clearStatus(regs);
    bus.open(regs, held.*);
    const rc = bus.sendAddress(regs, byte);
    if (rc != 0) {
        bus.stop(regs);
        held.* = false;
    }
    return rc;
}

/// One byte per TDRE; NACKF aborts before the next write (HUM 39.2.10).
fn drainTx(regs: anytype, data: []const u8) u16 {
    for (data) |b| {
        const rc = bus.waitIcsr2(regs, bus.icsr2_tdre);
        if (rc != 0) return rc;
        if (regs.read8(bus.off_icsr2) & bus.icsr2_nackf != 0) return bus.nack;
        regs.write8(bus.off_icdrt, b);
    }
    return 0;
}

/// Wait for TEND, then STOP on error or `send_stop`, else hold the bus
/// for a repeated START (Controller Transmit step 5, HUM 39.3.3).
pub fn finishTx(regs: anytype, err: u16, send_stop: bool, held: *bool) u16 {
    var rc = err;
    if (rc == 0) rc = bus.waitIcsr2(regs, icsr2_tend);
    if (rc != 0 or send_stop) {
        bus.stop(regs);
        bus.clearStatus(regs);
        held.* = false;
    } else {
        held.* = true;
    }
    return rc;
}

pub fn write(regs: anytype, held: *bool, addr7: u8, data: []const u8, send_stop: bool) u16 {
    const rc = begin(regs, held, addressByte(addr7, false));
    if (rc != 0) return rc;
    return finishTx(regs, drainTx(regs, data), send_stop, held);
}

/// End-of-frame control for `remain` bytes still to read (HUM 39.3.4).
fn armTail(regs: anytype, remain: usize) void {
    switch (remain) {
        3 => setBits(regs, bus.off_icmr3, icmr3_wait),
        2 => bus.setNack(regs),
        1 => bus.stopRequest(regs),
        else => {},
    }
}

/// First RDRF ends the address phase; short reads arm WAIT / NACK before
/// the dummy ICDRR read starts the data clock (HUM 39.3.4, p 2400).
pub fn drainRx(regs: anytype, out: []u8) u16 {
    var rc = bus.waitIcsr2(regs, icsr2_rdrf);
    if (rc != 0) return rc;
    if (out.len <= 2) setBits(regs, bus.off_icmr3, icmr3_wait);
    if (out.len == 1) bus.setNack(regs);
    _ = regs.read8(off_icdrr);
    for (out, 0..) |*slot, loaded| {
        rc = bus.waitIcsr2(regs, icsr2_rdrf);
        if (rc != 0) break;
        armTail(regs, out.len - loaded);
        slot.* = regs.read8(off_icdrr);
    }
    // Clearing WAIT lets the requested STOP fire; ACKBT resets for the
    // next transfer (HUM 39.2.5, p 2376).
    const keep = ~(icmr3_wait | bus.icmr3_ackbt);
    regs.write8(bus.off_icmr3, regs.read8(bus.off_icmr3) & keep);
    bus.waitFree(regs);
    return rc;
}

pub fn read(regs: anytype, held: *bool, addr7: u8, out: []u8) u16 {
    var rc = begin(regs, held, addressByte(addr7, true));
    if (rc != 0) return rc;
    rc = drainRx(regs, out);
    const st = bus.status(regs.read8(bus.off_icsr2));
    if (st != 0) rc = st;
    bus.clearStatus(regs);
    held.* = false;
    return rc;
}

/// Address-only probe. An address NACK is a valid outcome: `acked` is
/// false and the call succeeds once TEND or NACKF lands.
pub fn scan(regs: anytype, held: *bool, addr7: u8, acked: *bool) u16 {
    acked.* = false;
    const gate = bus.busyGate(regs, held.*);
    if (gate != 0) return gate;
    bus.clearStatus(regs);
    bus.open(regs, false);
    var rc = bus.sendAddress(regs, addressByte(addr7, false));
    if (rc != 0 and rc != bus.nack) {
        bus.stop(regs);
        held.* = false;
        return rc;
    }
    rc = bus.waitIcsr2(regs, icsr2_tend | bus.icsr2_nackf);
    if (rc == 0) acked.* = regs.read8(bus.off_icsr2) & bus.icsr2_nackf == 0;
    bus.stop(regs);
    bus.clearStatus(regs);
    held.* = false;
    return rc;
}

// --- tests ---

const std = @import("std");
const xfer = @This();

const off_iccr2: usize = 0x01;
const off_icmr3: usize = 0x04;
const off_icsr2: usize = 0x09;
const off_icdrt: usize = 0x12;
const tdre: u8 = 1 << 7;
const nackf: u8 = 1 << 4;
const sp: u8 = 1 << 3;

/// Byte register file. ICSR2 reads `icsr2`; ICDRT writes are logged;
/// ICDRR reads walk `rx`; `stuck` makes every poll fail; `nack_on_tx`
/// latches NACKF when a byte is written, as a target that does not answer.
const Regs = struct {
    mem: [0x16]u8 = @splat(0),
    icsr2: u8 = tdre | xfer.icsr2_tend | xfer.icsr2_rdrf,
    tx: [8]u8 = @splat(0),
    tx_len: usize = 0,
    rx: []const u8 = &.{},
    rx_pos: usize = 0,
    stuck: bool = false,
    nack_on_tx: bool = false,

    pub fn read8(self: *Regs, off: usize) u8 {
        if (off == off_icsr2) return self.icsr2;
        if (off == xfer.off_icdrr) {
            // The dummy read returns 0 and does not consume rx.
            if (self.rx_pos == 0 and self.mem[0x15] == 0) {
                self.mem[0x15] = 1;
                return 0;
            }
            const v = self.rx[self.rx_pos];
            self.rx_pos += 1;
            return v;
        }
        return self.mem[off];
    }
    pub fn write8(self: *Regs, off: usize, v: u8) void {
        if (off == off_icsr2) {
            self.icsr2 = v;
            return;
        }
        if (off == off_icdrt) {
            self.tx[self.tx_len] = v;
            self.tx_len += 1;
            if (self.nack_on_tx) self.icsr2 |= nackf;
        }
        self.mem[off] = v;
    }
    pub fn poll(self: *Regs, _: usize, _: u32, cond: bool) bool {
        return !self.stuck and cond;
    }
};

test "address byte shifts and sets R/W" {
    try std.testing.expectEqual(@as(u8, 0xA0), xfer.addressByte(0x50, false));
    try std.testing.expectEqual(@as(u8, 0xA1), xfer.addressByte(0x50, true));
}

test "write sends address then data and stops" {
    var r = Regs{};
    var held = false;
    const rc = xfer.write(&r, &held, 0x50, &.{ 0x11, 0x22 }, true);
    try std.testing.expectEqual(@as(u16, 0), rc);
    try std.testing.expectEqualSlices(u8, &.{ 0xA0, 0x11, 0x22 }, r.tx[0..r.tx_len]);
    try std.testing.expect(!held);
    try std.testing.expect(r.mem[off_iccr2] & sp != 0);
}

test "write without stop holds the bus" {
    var r = Regs{};
    var held = false;
    try std.testing.expectEqual(@as(u16, 0), xfer.write(&r, &held, 0x50, &.{0x01}, false));
    try std.testing.expect(held);
    try std.testing.expect(r.mem[off_iccr2] & sp == 0);
}

test "data NACK aborts the write and releases the bus" {
    var r = Regs{};
    var held = true;
    try std.testing.expectEqual(@as(u16, 0), xfer.drainTx(&r, &.{}));
    r.icsr2 = tdre | nackf;
    try std.testing.expectEqual(@as(u16, 0x407), xfer.drainTx(&r, &.{0x01}));
    try std.testing.expectEqual(@as(u16, 0x407), xfer.finishTx(&r, 0x407, false, &held));
    try std.testing.expect(!held);
}

test "read returns bytes and arms WAIT and NACK for a short read" {
    var r = Regs{ .rx = &.{ 0xDE, 0xAD } };
    var held = false;
    var out: [2]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), xfer.read(&r, &held, 0x50, &out));
    try std.testing.expectEqualSlices(u8, &.{ 0xDE, 0xAD }, &out);
    try std.testing.expectEqual(@as(u8, 0xA1), r.tx[0]);
    // WAIT and ACKBT are cleared again at the end.
    try std.testing.expectEqual(@as(u8, 0), r.mem[off_icmr3] & (xfer.icmr3_wait | (1 << 3)));
    try std.testing.expect(r.mem[off_iccr2] & sp != 0);
}

test "read times out when RDRF never sets" {
    var r = Regs{ .icsr2 = tdre };
    var out: [1]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0x203), xfer.drainRx(&r, &out));
}

test "scan reports ACK and NACK without failing" {
    var r = Regs{};
    var held = false;
    var acked = false;
    try std.testing.expectEqual(@as(u16, 0), xfer.scan(&r, &held, 0x3C, &acked));
    try std.testing.expect(acked);
    r = Regs{ .icsr2 = tdre, .nack_on_tx = true };
    try std.testing.expectEqual(@as(u16, 0), xfer.scan(&r, &held, 0x3C, &acked));
    try std.testing.expect(!acked);
}

test "address NACK on write stops and releases the bus" {
    var r = Regs{ .icsr2 = tdre, .nack_on_tx = true };
    var held = true;
    try std.testing.expectEqual(@as(u16, 0x407), xfer.write(&r, &held, 0x50, &.{0x01}, false));
    try std.testing.expect(!held);
    try std.testing.expectEqual(@as(usize, 1), r.tx_len);
}

test "busy bus is refused unless held" {
    var r = Regs{};
    r.mem[off_iccr2] = 1 << 7;
    var held = false;
    var acked = true;
    try std.testing.expectEqual(@as(u16, 0x109), xfer.scan(&r, &held, 0x3C, &acked));
    try std.testing.expect(!acked);
}

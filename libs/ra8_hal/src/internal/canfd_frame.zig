//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CAN-FD frame data path (RA8FW-587, was ra8_canfd_frame.c): transmit on
//! TX message buffer 0, poll-receive from RX FIFO 0, and the TEC/REC error
//! counters. Pure: one channel's registers come in through a `regs` value
//! with read8/write8/read32/write32 at an offset from the channel base.
//! HUM Ch 41 p 2754..2810; FSP r_canfd.c ~668..724.

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const no_data: u16 = 0x10A;

/// Offsets from the channel base (offsetof against ra8_canfd_regs.h).
pub const off_sts: usize = 0x008;
const off_rfsts0: usize = 0x044;
const off_rfpctr0: usize = 0x04C;
const off_tmc0: usize = 0x070;
const off_tmsts0: usize = 0x074;
const off_rf0: usize = 0x520;
const off_tm0: usize = 0x604;
/// ID, PTR and FDCTR/FDSTS words, then the 64-byte data field.
pub const off_id: usize = 0x00;
pub const off_ptr: usize = 0x04;
pub const off_fd: usize = 0x08;
const off_df: usize = 0x0C;

pub const data_bytes: usize = 64;
pub const dlc_max: u8 = 15;
pub const id_std_mask: u32 = 0x0000_07FF;
pub const id_ext_mask: u32 = 0x1FFF_FFFF;
pub const id_ide: u32 = 1 << 31;
const fd_brs: u32 = 1 << 1;
const fd_fdf: u32 = 1 << 2;
pub const ptr_shift_dlc: u5 = 28;
pub const ptr_mask_dlc: u32 = 0xF;
const tmc_txreq: u8 = 1;
/// TMTRF[1]: set only once the frame is on the wire and the MB is free.
const tmtrf_done: u8 = 0x04;
const rfsts_empty: u32 = 1;
const rfpctr_ack: u32 = 0xFF;
/// TX-completion poll budget: about 500 us at 1 GHz, 5 cycles a poll.
const tx_spin: u32 = 100_000;

/// `ra8_canfd_frame_t` (inc/ra8_canfd.h), 72 bytes.
pub const Frame = extern struct {
    id: u32,
    dlc: u8,
    is_extended: u8,
    is_fd: u8,
    is_brs: u8,
    data: [data_bytes]u8,
};

pub fn validate(f: *const Frame) u16 {
    if (f.dlc > dlc_max) return invalid_arg;
    const mask = if (f.is_extended == 0) id_std_mask else id_ext_mask;
    if (f.id & ~mask != 0) return invalid_arg;
    if (f.is_brs != 0 and f.is_fd == 0) return invalid_arg;
    return ok;
}

fn txId(f: *const Frame) u32 {
    if (f.is_extended != 0) return (f.id & id_ext_mask) | id_ide;
    return f.id & id_std_mask;
}

fn txFdctr(f: *const Frame) u32 {
    var w: u32 = 0;
    if (f.is_fd != 0) w |= fd_fdf;
    if (f.is_brs != 0) w |= fd_brs;
    return w;
}

/// Best-effort bounded spin on TMTRF; no error when the budget runs out.
/// Returns the number of polls issued.
fn waitTxComplete(regs: anytype) u32 {
    var i: u32 = 0;
    while (i < tx_spin) : (i += 1) {
        if (regs.read8(off_tmsts0) & tmtrf_done != 0) return i + 1;
    }
    return tx_spin;
}

/// Validated frame to TX MB 0. TMTRF is cleared first: TXREQ is ignored
/// while it still reads "transmission successful" (HUM p ~2756).
pub fn transmit(regs: anytype, f: *const Frame) u16 {
    const v = validate(f);
    if (v != ok) return v;
    regs.write8(off_tmsts0, 0);
    regs.write32(off_tm0 + off_id, txId(f));
    regs.write32(off_tm0 + off_ptr, (@as(u32, f.dlc) & ptr_mask_dlc) << ptr_shift_dlc);
    regs.write32(off_tm0 + off_fd, txFdctr(f));
    for (f.data, 0..) |b, i| regs.write8(off_tm0 + off_df + i, b);
    regs.write8(off_tmc0, tmc_txreq);
    _ = waitTxComplete(regs);
    return ok;
}

pub fn decodeHeader(id_word: u32, ptr_word: u32, fdsts: u32, out: *Frame) void {
    const ext = id_word & id_ide != 0;
    out.is_extended = @intFromBool(ext);
    out.id = id_word & (if (ext) id_ext_mask else id_std_mask);
    out.dlc = @intCast((ptr_word >> ptr_shift_dlc) & ptr_mask_dlc);
    out.is_fd = @intFromBool(fdsts & fd_fdf != 0);
    out.is_brs = @intFromBool(fdsts & fd_brs != 0);
}

/// One frame from RX FIFO 0, then the 0xFF dummy write that pops it.
pub fn receive(regs: anytype, out: *Frame) u16 {
    if (regs.read32(off_rfsts0) & rfsts_empty != 0) return no_data;
    const id_word = regs.read32(off_rf0 + off_id);
    const ptr_word = regs.read32(off_rf0 + off_ptr);
    const fdsts = regs.read32(off_rf0 + off_fd);
    decodeHeader(id_word, ptr_word, fdsts, out);
    for (&out.data, 0..) |*b, i| b.* = regs.read8(off_rf0 + off_df + i);
    regs.write32(off_rfpctr0, rfpctr_ack);
    return ok;
}

pub const Counters = struct { tec: u8, rec: u8 };

/// TEC[31:24] and REC[23:16] live in CFDC0.STS (HUM p 2766).
pub fn errorCounters(regs: anytype) Counters {
    const sts = regs.read32(off_sts);
    return .{ .tec = @truncate(sts >> 24), .rec = @truncate(sts >> 16) };
}

// --- tests ---

const std = @import("std");
const cf = @This();

/// One channel's register file as a byte array; `done_after` sets TMTRF
/// once TMSTS0 has been read that many times (0 = never).
const Regs = struct {
    mem: [0x700]u8 = @splat(0),
    order: [8]usize = undefined,
    n: usize = 0,
    tm_reads: u32 = 0,
    done_after: u32 = 0,

    fn note(self: *Regs, off: usize) void {
        if (self.n < self.order.len) self.order[self.n] = off;
        self.n += 1;
    }
    pub fn read8(self: *Regs, off: usize) u8 {
        if (off == cf.off_tmsts0) {
            self.tm_reads += 1;
            if (self.done_after != 0 and self.tm_reads >= self.done_after) return cf.tmtrf_done;
        }
        return self.mem[off];
    }
    pub fn write8(self: *Regs, off: usize, value: u8) void {
        if (off < cf.off_tm0 + cf.off_df) self.note(off);
        self.mem[off] = value;
    }
    pub fn read32(self: *Regs, off: usize) u32 {
        return std.mem.readInt(u32, self.mem[off..][0..4], .little);
    }
    pub fn write32(self: *Regs, off: usize, value: u32) void {
        self.note(off);
        std.mem.writeInt(u32, self.mem[off..][0..4], value, .little);
    }
};

fn frameOf(id: u32, dlc: u8, ext: u8, fd: u8, brs: u8) cf.Frame {
    var f = cf.Frame{ .id = id, .dlc = dlc, .is_extended = ext, .is_fd = fd, .is_brs = brs, .data = undefined };
    for (&f.data, 0..) |*b, i| b.* = @intCast(i + 1);
    return f;
}

test "the frame struct matches ra8_canfd_frame_t" {
    try std.testing.expectEqual(@as(usize, 72), @sizeOf(cf.Frame));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(cf.Frame, "dlc"));
    try std.testing.expectEqual(@as(usize, 7), @offsetOf(cf.Frame, "is_brs"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(cf.Frame, "data"));
}

test "validate rejects a long DLC, an oversized ID and BRS without FD" {
    try std.testing.expectEqual(cf.invalid_arg, cf.validate(&frameOf(1, 16, 0, 1, 0)));
    try std.testing.expectEqual(cf.invalid_arg, cf.validate(&frameOf(0x800, 8, 0, 0, 0)));
    try std.testing.expectEqual(cf.ok, cf.validate(&frameOf(0x800, 8, 1, 0, 0)));
    try std.testing.expectEqual(cf.invalid_arg, cf.validate(&frameOf(0x2000_0000, 8, 1, 0, 0)));
    try std.testing.expectEqual(cf.invalid_arg, cf.validate(&frameOf(1, 8, 0, 0, 1)));
    try std.testing.expectEqual(cf.ok, cf.validate(&frameOf(0x7FF, 15, 0, 1, 1)));
}

test "TX ID and FDCTR words follow IDE, FDF and BRS" {
    try std.testing.expectEqual(@as(u32, 0x123), cf.txId(&frameOf(0x123, 0, 0, 0, 0)));
    try std.testing.expectEqual(@as(u32, 0x8000_1234), cf.txId(&frameOf(0x1234, 0, 1, 0, 0)));
    try std.testing.expectEqual(@as(u32, 0), cf.txFdctr(&frameOf(0, 0, 0, 0, 0)));
    try std.testing.expectEqual(@as(u32, 0x6), cf.txFdctr(&frameOf(0, 0, 0, 1, 1)));
}

test "transmit clears TMTRF, loads MB 0, sets TXREQ and waits" {
    var r = Regs{ .done_after = 3 };
    r.mem[cf.off_tmsts0] = 0x06;
    const f = frameOf(0x1ABCDEF, 15, 1, 1, 1);
    try std.testing.expectEqual(cf.ok, cf.transmit(&r, &f));
    const want = [_]usize{ cf.off_tmsts0, cf.off_tm0, cf.off_tm0 + 4, cf.off_tm0 + 8, cf.off_tmc0 };
    try std.testing.expectEqualSlices(usize, &want, r.order[0..5]);
    try std.testing.expectEqual(@as(u32, 0x81AB_CDEF), r.read32(cf.off_tm0));
    try std.testing.expectEqual(@as(u32, 0xF000_0000), r.read32(cf.off_tm0 + 4));
    try std.testing.expectEqual(@as(u32, 0x6), r.read32(cf.off_tm0 + 8));
    try std.testing.expectEqualSlices(u8, &f.data, r.mem[cf.off_tm0 + 12 ..][0..64]);
    try std.testing.expectEqual(cf.tmc_txreq, r.mem[cf.off_tmc0]);
    try std.testing.expectEqual(@as(u32, 3), r.tm_reads);
}

test "an invalid frame touches no register" {
    var r = Regs{};
    try std.testing.expectEqual(cf.invalid_arg, cf.transmit(&r, &frameOf(1, 9, 0, 0, 1)));
    try std.testing.expectEqual(@as(usize, 0), r.n);
}

test "the TX wait gives up after the poll budget without an error" {
    var r = Regs{};
    try std.testing.expectEqual(cf.tx_spin, cf.waitTxComplete(&r));
    try std.testing.expectEqual(cf.tx_spin, r.tm_reads);
    var r2 = Regs{ .done_after = 1 };
    try std.testing.expectEqual(@as(u32, 1), cf.waitTxComplete(&r2));
}

test "receive reports an empty FIFO without popping it" {
    var r = Regs{};
    r.write32(cf.off_rfsts0, cf.rfsts_empty);
    r.n = 0;
    var out = frameOf(0, 0, 0, 0, 0);
    try std.testing.expectEqual(cf.no_data, cf.receive(&r, &out));
    try std.testing.expectEqual(@as(usize, 0), r.n);
}

test "receive decodes FIFO 0 and pops it with 0xFF" {
    var r = Regs{};
    r.write32(cf.off_rf0, 0x8000_0042);
    r.write32(cf.off_rf0 + 4, 0x9000_0000);
    r.write32(cf.off_rf0 + 8, cf.fd_fdf | cf.fd_brs);
    for (0..64) |i| r.mem[cf.off_rf0 + 12 + i] = @intCast(200 - i);
    var out = frameOf(0, 0, 0, 0, 0);
    try std.testing.expectEqual(cf.ok, cf.receive(&r, &out));
    try std.testing.expectEqual(@as(u32, 0x42), out.id);
    try std.testing.expectEqual(@as(u8, 1), out.is_extended);
    try std.testing.expectEqual(@as(u8, 9), out.dlc);
    try std.testing.expectEqual(@as(u8, 1), out.is_fd);
    try std.testing.expectEqual(@as(u8, 1), out.is_brs);
    try std.testing.expectEqual(@as(u8, 200), out.data[0]);
    try std.testing.expectEqual(@as(u8, 137), out.data[63]);
    try std.testing.expectEqual(cf.rfpctr_ack, r.read32(cf.off_rfpctr0));
}

test "a standard RX ID drops the bits above 11" {
    var out = frameOf(0, 0, 0, 0, 0);
    cf.decodeHeader(0x0000_FFFF, 0, 0, &out);
    try std.testing.expectEqual(@as(u32, 0x7FF), out.id);
    try std.testing.expectEqual(@as(u8, 0), out.is_extended);
    try std.testing.expectEqual(@as(u8, 0), out.is_fd);
}

test "error counters come from CFDC0.STS" {
    var r = Regs{};
    r.write32(cf.off_sts, 0xA55A_0000);
    const c = cf.errorCounters(&r);
    try std.testing.expectEqual(@as(u8, 0xA5), c.tec);
    try std.testing.expectEqual(@as(u8, 0x5A), c.rec);
}

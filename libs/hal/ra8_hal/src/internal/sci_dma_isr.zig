//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SCI DMA request building and TXI/RXI dispatch (RA8FW-592). Pure logic:
//! register access goes through an ops value with readCcr0/writeCcr0,
//! readRdr and writeTdr. HUM Ch 38.2.2 RDR p 2180, 38.2.3 TDR p 2181,
//! 38.2.5 CCR0 p 2182. Mirrors FSP r_sci_b_uart txi_isr/rxi_isr.

/// Byte transfers (`k_ra8_dmac_width_byte`, DMTMD.SZ = 00b).
const dma_width_byte: u8 = 0;
/// CCR0.RIE, receive interrupt enable.
pub const ccr0_rie: u32 = 1 << 16;
/// CCR0.TIE, transmit interrupt enable.
pub const ccr0_tie: u32 = 1 << 20;
/// RDR.RDAT[7:0] for 8-bit reception.
pub const rdr_mask_data8: u32 = 0xFF;
/// Highest SCI channel index (SCI0..SCI9).
pub const channel_max: u8 = 9;

pub const RxFn = *const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) void;
pub const TxFn = *const fn (ctx: ?*anyopaque, byte: *u8) callconv(.c) bool;
pub const DoneFn = *const fn (ctx: ?*anyopaque) callconv(.c) void;

/// `ra8_sci_state_t`; storage lives in sci.zig.
pub const State = extern struct {
    rx_fn: ?RxFn = null,
    rx_ctx: ?*anyopaque = null,
    tx_fn: ?TxFn = null,
    tx_ctx: ?*anyopaque = null,
    initialized: bool = false,
    tx_buf: ?[*]const u8 = null,
    tx_len: u32 = 0,
    tx_idx: u32 = 0,
    rx_buf: ?[*]u8 = null,
    rx_len: u32 = 0,
    rx_idx: u32 = 0,
};

/// `ra8_dma_request_t`.
pub const DmaRequest = extern struct {
    src_addr: usize,
    dst_addr: usize,
    count: u16,
    width: u8,
    src_inc: bool,
    dst_inc: bool,
    trigger: u16,
    on_complete: ?DoneFn,
    ctx: ?*anyopaque,
};

/// Software-start byte-stream request; ELC trigger routing is a later task.
pub fn makeRequest(src: usize, dst: usize, len: u16, src_inc: bool, dst_inc: bool, done: ?DoneFn, ctx: ?*anyopaque) DmaRequest {
    return .{
        .src_addr = src,
        .dst_addr = dst,
        .count = len,
        .width = dma_width_byte,
        .src_inc = src_inc,
        .dst_inc = dst_inc,
        .trigger = 0,
        .on_complete = done,
        .ctx = ctx,
    };
}

/// True when the channel exists and the length is non-zero.
pub fn argsOk(channel: u8, len: u16) bool {
    return channel <= channel_max and len != 0;
}

fn clearTie(regs: anytype) void {
    regs.writeCcr0(regs.readCcr0() & ~ccr0_tie);
}

/// TXI: push the next async byte (clearing TIE when drained), else ask the
/// attached handler for one.
pub fn dispatchTxi(regs: anytype, st: *State) void {
    if (st.tx_len > 0) {
        if (st.tx_buf) |buf| {
            if (st.tx_idx < st.tx_len) {
                const byte = buf[st.tx_idx];
                st.tx_idx += 1;
                regs.writeTdr(byte);
                if (st.tx_fn) |cb| {
                    var echo = byte;
                    _ = cb(st.tx_ctx, &echo);
                }
            }
        } else {
            st.tx_idx = st.tx_len;
        }
        if (st.tx_idx >= st.tx_len) {
            clearTie(regs);
            st.tx_buf = null;
            st.tx_len = 0;
            st.tx_idx = 0;
        }
        return;
    }
    const cb = st.tx_fn orelse return clearTie(regs);
    var byte: u8 = 0;
    if (cb(st.tx_ctx, &byte)) regs.writeTdr(byte) else clearTie(regs);
}

/// RXI: append to the async buffer (clearing RIE when full), then hand the
/// byte to the attached handler either way.
pub fn dispatchRxi(regs: anytype, st: *State) void {
    const b: u8 = @truncate(regs.readRdr() & rdr_mask_data8);
    if (st.rx_len > 0) {
        if (st.rx_buf) |buf| {
            if (st.rx_idx < st.rx_len) {
                buf[st.rx_idx] = b;
                st.rx_idx += 1;
            }
        } else {
            st.rx_idx = st.rx_len;
        }
        if (st.rx_idx >= st.rx_len) {
            regs.writeCcr0(regs.readCcr0() & ~ccr0_rie);
            st.rx_buf = null;
            st.rx_len = 0;
            st.rx_idx = 0;
        }
    }
    if (st.rx_fn) |cb| cb(st.rx_ctx, b);
}

const std = @import("std");
const sd = @This();

/// One SCI channel's RDR/TDR/CCR0.
const Regs = struct {
    ccr0: u32 = sd.ccr0_tie | sd.ccr0_rie | 0x1,
    rdr: u32 = 0,
    tdr: [8]u8 = @splat(0),
    tdr_writes: usize = 0,

    pub fn readCcr0(self: *Regs) u32 {
        return self.ccr0;
    }
    pub fn writeCcr0(self: *Regs, v: u32) void {
        self.ccr0 = v;
    }
    pub fn readRdr(self: *Regs) u32 {
        return self.rdr;
    }
    pub fn writeTdr(self: *Regs, b: u8) void {
        self.tdr[self.tdr_writes] = b;
        self.tdr_writes += 1;
    }
};

const Seen = struct { bytes: [8]u8 = @splat(0), n: usize = 0, give: u8 = 0, more: bool = true };

fn onRx(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    const s: *Seen = @ptrCast(@alignCast(ctx.?));
    s.bytes[s.n] = byte;
    s.n += 1;
}

fn onTx(ctx: ?*anyopaque, byte: *u8) callconv(.c) bool {
    const s: *Seen = @ptrCast(@alignCast(ctx.?));
    s.bytes[s.n] = byte.*;
    s.n += 1;
    byte.* = s.give;
    return s.more;
}

test "makeRequest builds a byte-wide software-start request" {
    const r = sd.makeRequest(0x1000, 0x4035_8104, 7, true, false, null, null);
    try std.testing.expectEqual(@as(usize, 0x1000), r.src_addr);
    try std.testing.expectEqual(@as(usize, 0x4035_8104), r.dst_addr);
    try std.testing.expectEqual(@as(u16, 7), r.count);
    try std.testing.expectEqual(sd.dma_width_byte, r.width);
    try std.testing.expect(r.src_inc and !r.dst_inc);
    try std.testing.expectEqual(@as(u16, 0), r.trigger);
}

test "argsOk rejects a zero length and a channel past SCI9" {
    try std.testing.expect(sd.argsOk(0, 1));
    try std.testing.expect(sd.argsOk(9, 1));
    try std.testing.expect(!sd.argsOk(10, 1));
    try std.testing.expect(!sd.argsOk(3, 0));
}

test "TXI streams the async buffer and clears TIE when drained" {
    var regs = Regs{};
    const buf = [_]u8{ 0xA1, 0xB2 };
    var seen = Seen{};
    var st = sd.State{ .tx_buf = &buf, .tx_len = 2, .tx_fn = onTx, .tx_ctx = &seen };
    sd.dispatchTxi(&regs, &st);
    try std.testing.expectEqual(@as(u32, 1), st.tx_idx);
    try std.testing.expect(regs.ccr0 & sd.ccr0_tie != 0);
    sd.dispatchTxi(&regs, &st);
    try std.testing.expectEqualSlices(u8, &buf, regs.tdr[0..2]);
    try std.testing.expectEqualSlices(u8, &buf, seen.bytes[0..2]);
    try std.testing.expectEqual(@as(u32, 0), regs.ccr0 & sd.ccr0_tie);
    try std.testing.expect(st.tx_buf == null and st.tx_len == 0 and st.tx_idx == 0);
}

test "TXI with no handler and nothing queued clears TIE" {
    var regs = Regs{};
    var st = sd.State{};
    sd.dispatchTxi(&regs, &st);
    try std.testing.expectEqual(@as(u32, 0), regs.ccr0 & sd.ccr0_tie);
    try std.testing.expectEqual(@as(u32, 0x1 | sd.ccr0_rie), regs.ccr0);
    try std.testing.expectEqual(@as(usize, 0), regs.tdr_writes);
}

test "TXI handler path writes its byte or stops TIE" {
    var regs = Regs{};
    var seen = Seen{ .give = 0x5A };
    var st = sd.State{ .tx_fn = onTx, .tx_ctx = &seen };
    sd.dispatchTxi(&regs, &st);
    try std.testing.expectEqual(@as(u8, 0x5A), regs.tdr[0]);
    try std.testing.expect(regs.ccr0 & sd.ccr0_tie != 0);
    seen.more = false;
    sd.dispatchTxi(&regs, &st);
    try std.testing.expectEqual(@as(usize, 1), regs.tdr_writes);
    try std.testing.expectEqual(@as(u32, 0), regs.ccr0 & sd.ccr0_tie);
}

test "RXI fills the async buffer, clears RIE when full and still calls the handler" {
    var regs = Regs{ .rdr = 0x1_37 };
    var buf: [2]u8 = @splat(0);
    var seen = Seen{};
    var st = sd.State{ .rx_buf = &buf, .rx_len = 2, .rx_fn = onRx, .rx_ctx = &seen };
    sd.dispatchRxi(&regs, &st);
    try std.testing.expect(regs.ccr0 & sd.ccr0_rie != 0);
    regs.rdr = 0x42;
    sd.dispatchRxi(&regs, &st);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x37, 0x42 }, &buf);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x37, 0x42 }, seen.bytes[0..2]);
    try std.testing.expectEqual(@as(u32, 0), regs.ccr0 & sd.ccr0_rie);
    try std.testing.expect(regs.ccr0 & sd.ccr0_tie != 0);
    try std.testing.expect(st.rx_buf == null and st.rx_len == 0 and st.rx_idx == 0);
}

test "RXI with nothing queued only feeds the handler" {
    var regs = Regs{ .rdr = 0x99 };
    var seen = Seen{};
    var st = sd.State{ .rx_fn = onRx, .rx_ctx = &seen };
    sd.dispatchRxi(&regs, &st);
    try std.testing.expectEqual(@as(usize, 1), seen.n);
    try std.testing.expectEqual(@as(u8, 0x99), seen.bytes[0]);
    try std.testing.expect(regs.ccr0 & sd.ccr0_rie != 0);
}

test "State and DmaRequest match the C layouts on host" {
    try std.testing.expectEqual(@as(usize, 72), @sizeOf(sd.State));
    try std.testing.expectEqual(@as(usize, 32), @offsetOf(sd.State, "initialized"));
    try std.testing.expectEqual(@as(usize, 40), @sizeOf(sd.DmaRequest));
    try std.testing.expectEqual(@as(usize, 24), @offsetOf(sd.DmaRequest, "on_complete"));
}

test "TXI and RXI recover cleanly when buffer pointer is null with non-zero length" {
    var regs = Regs{ .rdr = 0x5A };
    var st = sd.State{ .tx_buf = null, .tx_len = 4, .rx_buf = null, .rx_len = 4 };
    sd.dispatchTxi(&regs, &st);
    try std.testing.expectEqual(@as(u32, 0), regs.ccr0 & sd.ccr0_tie);
    try std.testing.expectEqual(@as(u32, 0), st.tx_len);
    try std.testing.expectEqual(@as(usize, 0), regs.tdr_writes);
    sd.dispatchRxi(&regs, &st);
    try std.testing.expectEqual(@as(u32, 0), regs.ccr0 & sd.ccr0_rie);
    try std.testing.expectEqual(@as(u32, 0), st.rx_len);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SPI_B byte-wide DMA request building (HUM Ch 43). Pure helpers; the
//! HAL export and the cache/DMA calls live in spi_b_dma.zig (RA8FW-576).

/// HUM Ch 43: SPI0 at 0x4035C000, SPI1 one 0x100 stride above.
pub const spi0_base: usize = 0x4035C000;
pub const channel_stride: usize = 0x100;
pub const channel_count: u8 = 2;
/// HUM Ch 43.2.1 "SPDR : SPI Data Register" p 2881, offset +0x00.
pub const off_spdr: usize = 0x00;

/// k_ra8_dmac_width_byte (DMTMD.SZ = 00b).
const width_byte: u8 = 0;

pub const CompleteFn = *const fn (?*anyopaque) callconv(.c) void;

/// Mirror of ra8_dma_request_t (ra8_dma.h).
pub const Request = extern struct {
    src_addr: usize,
    dst_addr: usize,
    count: u16,
    width: u8,
    src_inc: bool,
    dst_inc: bool,
    trigger: u8,
    on_complete: ?CompleteFn,
    ctx: ?*anyopaque,
};

pub fn argsOk(channel: u8, len: u16) bool {
    return channel < channel_count and len != 0;
}

fn spdrAddr(channel: u8) usize {
    return spi0_base + @as(usize, channel) * channel_stride + off_spdr;
}

/// Round up to a whole number of cache lines; line must be a power of two.
pub fn roundUp(bytes: u32, line: u32) u32 {
    if (bytes == 0 or line == 0) return bytes;
    return (bytes + (line - 1)) & ~(line - 1);
}

/// Memory -> SPDR, source increments.
pub fn txRequest(channel: u8, src: usize, len: u16, cb: ?CompleteFn, ctx: ?*anyopaque) Request {
    return .{ .src_addr = src, .dst_addr = spdrAddr(channel), .count = len, .width = width_byte, .src_inc = true, .dst_inc = false, .trigger = 0, .on_complete = cb, .ctx = ctx };
}

/// SPDR -> memory, destination increments.
pub fn rxRequest(channel: u8, dst: usize, len: u16, cb: ?CompleteFn, ctx: ?*anyopaque) Request {
    return .{ .src_addr = spdrAddr(channel), .dst_addr = dst, .count = len, .width = width_byte, .src_inc = false, .dst_inc = true, .trigger = 0, .on_complete = cb, .ctx = ctx };
}

// --- tests ---

const std = @import("std");
const dma = @This();

test "Request mirrors ra8_dma_request_t field order" {
    const p = @sizeOf(usize);
    try std.testing.expectEqual(@as(usize, 2 * p), @offsetOf(dma.Request, "count"));
    try std.testing.expectEqual(@as(usize, 2 * p + 2), @offsetOf(dma.Request, "width"));
    try std.testing.expectEqual(@as(usize, 2 * p + 5), @offsetOf(dma.Request, "trigger"));
    try std.testing.expectEqual(std.mem.alignForward(usize, 2 * p + 6, p), @offsetOf(dma.Request, "on_complete"));
}

test "argsOk rejects a bad channel and a zero length" {
    try std.testing.expect(dma.argsOk(0, 1) and dma.argsOk(1, 0xFFFF));
    try std.testing.expect(!dma.argsOk(2, 1));
    try std.testing.expect(!dma.argsOk(0, 0));
}

test "spdrAddr steps by the channel stride" {
    try std.testing.expectEqual(@as(usize, 0x4035C000), dma.spdrAddr(0));
    try std.testing.expectEqual(@as(usize, 0x4035C100), dma.spdrAddr(1));
}

test "roundUp to whole cache lines" {
    try std.testing.expectEqual(@as(u32, 0), dma.roundUp(0, 32));
    try std.testing.expectEqual(@as(u32, 32), dma.roundUp(1, 32));
    try std.testing.expectEqual(@as(u32, 64), dma.roundUp(33, 32));
    try std.testing.expectEqual(@as(u32, 7), dma.roundUp(7, 0));
}

fn noop(_: ?*anyopaque) callconv(.c) void {}

test "tx and rx requests point the right way" {
    var byte: u8 = 0;
    const tx = dma.txRequest(1, 0x2000, 16, noop, &byte);
    try std.testing.expectEqual(@as(usize, 0x2000), tx.src_addr);
    try std.testing.expectEqual(@as(usize, 0x4035C100), tx.dst_addr);
    try std.testing.expect(tx.src_inc and !tx.dst_inc);
    try std.testing.expectEqual(@as(u16, 16), tx.count);
    const rx = dma.rxRequest(0, 0x3000, 8, null, null);
    try std.testing.expectEqual(@as(usize, 0x4035C000), rx.src_addr);
    try std.testing.expectEqual(@as(usize, 0x3000), rx.dst_addr);
    try std.testing.expect(!rx.src_inc and rx.dst_inc);
    try std.testing.expectEqual(dma.width_byte, rx.width);
    try std.testing.expectEqual(@as(u8, 0), rx.trigger);
}

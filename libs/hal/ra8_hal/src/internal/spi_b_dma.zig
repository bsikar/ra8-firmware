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

pub const err_ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_null_ptr: u16 = 0x504;

pub const CompleteFn = *const fn (?*anyopaque) callconv(.c) void;

/// Wraps the caller's RX completion so the D-cache is invalidated first and any
/// cache-maintenance fault is observed before handing the buffer to user code.
pub const RxCtx = struct {
    buf: ?*anyopaque = null,
    len: u16 = 0,
    user_fn: ?CompleteFn = null,
    user_ctx: ?*anyopaque = null,
    last_cache_err: u16 = err_ok,
};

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

/// Complete an RX DMA transfer: invalidate the destination cache lines and
/// suppress the user callback if cache invalidation fails (preventing delivery
/// of stale/incoherent DMA data).
pub fn finishRx(hw: anytype, rxc: *RxCtx) void {
    const bytes = roundUp(rxc.len, hw.dcacheLineBytes());
    const cache_err = hw.dcacheInvalidate(rxc.buf, bytes);
    rxc.last_cache_err = cache_err;
    if (cache_err != err_ok) {
        hw.logErrorVal("spi_read_dma: dcache_invalidate", cache_err);
        return;
    }
    if (rxc.user_fn) |f| f(rxc.user_ctx);
}

/// Clean source cache lines (failing closed on cache error) and arm TX DMA.
pub fn writeDma(
    hw: anytype,
    channel: u8,
    data: ?[*]const u8,
    len: u16,
    on_complete: ?CompleteFn,
    ctx: ?*anyopaque,
    out_dma_channel: ?*u8,
) u16 {
    const src = data orelse {
        hw.logError("spi_write_dma: data");
        return err_null_ptr;
    };
    const out = out_dma_channel orelse {
        hw.logError("spi_write_dma: out_dma_channel");
        return err_null_ptr;
    };
    if (!argsOk(channel, len)) return err_invalid_arg;
    const cache_err = hw.dcacheClean(src, roundUp(len, hw.dcacheLineBytes()));
    if (cache_err != err_ok) {
        hw.logErrorVal("spi_write_dma: dcache_clean", cache_err);
        return cache_err;
    }
    const req = txRequest(channel, @intFromPtr(src), len, on_complete, ctx);
    return hw.dmaRequest(&req, out);
}

/// Clean any dirty lines in the RX buffer before DMA writes to SRAM, then arm
/// RX DMA with `rx_cb` wrapping user completion.
pub fn readDma(
    hw: anytype,
    rxc: *RxCtx,
    channel: u8,
    out_buf: ?[*]u8,
    len: u16,
    on_complete: ?CompleteFn,
    ctx: ?*anyopaque,
    rx_cb: CompleteFn,
    out_dma_channel: ?*u8,
) u16 {
    const dst = out_buf orelse {
        hw.logError("spi_read_dma: out_buf");
        return err_null_ptr;
    };
    const out = out_dma_channel orelse {
        hw.logError("spi_read_dma: out_dma_channel");
        return err_null_ptr;
    };
    if (!argsOk(channel, len)) return err_invalid_arg;
    const cache_err = hw.dcacheClean(dst, roundUp(len, hw.dcacheLineBytes()));
    if (cache_err != err_ok) {
        hw.logErrorVal("spi_read_dma: dcache_clean", cache_err);
        return cache_err;
    }
    rxc.* = .{ .buf = dst, .len = len, .user_fn = on_complete, .user_ctx = ctx };
    const req = rxRequest(channel, @intFromPtr(dst), len, rx_cb, rxc);
    return hw.dmaRequest(&req, out);
}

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

test "spi_b_dma checks D-cache clean/invalidate errors and fails closed" {
    const FakeHw = struct {
        clean_err: u16 = dma.err_ok,
        inv_err: u16 = dma.err_ok,
        dma_calls: usize = 0,
        err_vals: usize = 0,
        last_err_val: u32 = 0,
        last_clean_bytes: u32 = 0,
        last_inv_bytes: u32 = 0,

        pub fn dcacheLineBytes(_: *@This()) u32 {
            return 32;
        }
        pub fn dcacheClean(self: *@This(), _: ?*const anyopaque, size: u32) u16 {
            self.last_clean_bytes = size;
            return self.clean_err;
        }
        pub fn dcacheInvalidate(self: *@This(), _: ?*const anyopaque, size: u32) u16 {
            self.last_inv_bytes = size;
            return self.inv_err;
        }
        pub fn dmaRequest(self: *@This(), _: *const dma.Request, out_ch: *u8) u16 {
            self.dma_calls += 1;
            out_ch.* = 3;
            return dma.err_ok;
        }
        pub fn logError(_: *@This(), _: [*:0]const u8) void {}
        pub fn logErrorVal(self: *@This(), _: [*:0]const u8, val: u32) void {
            self.err_vals += 1;
            self.last_err_val = val;
        }
    };
    const UserCb = struct {
        var hits: usize = 0;
        fn call(_: ?*anyopaque) callconv(.c) void {
            hits += 1;
        }
    };

    var hw: FakeHw = .{ .clean_err = 0x204 };
    var src = [_]u8{ 1, 2, 3, 4 };
    var dst = [_]u8{ 0, 0, 0, 0 };
    var ch: u8 = 0xFF;
    var rxc: dma.RxCtx = .{};

    try std.testing.expectEqual(@as(u16, 0x204), dma.writeDma(&hw, 0, &src, src.len, null, null, &ch));
    try std.testing.expectEqual(@as(usize, 0), hw.dma_calls);
    try std.testing.expectEqual(@as(u32, 32), hw.last_clean_bytes);
    try std.testing.expectEqual(@as(u32, 0x204), hw.last_err_val);

    try std.testing.expectEqual(@as(u16, 0x204), dma.readDma(&hw, &rxc, 0, &dst, dst.len, UserCb.call, null, noop, &ch));
    try std.testing.expectEqual(@as(usize, 0), hw.dma_calls);

    hw.clean_err = dma.err_ok;
    try std.testing.expectEqual(dma.err_ok, dma.readDma(&hw, &rxc, 0, &dst, dst.len, UserCb.call, null, noop, &ch));
    try std.testing.expectEqual(@as(usize, 1), hw.dma_calls);

    UserCb.hits = 0;
    hw.inv_err = dma.err_null_ptr;
    dma.finishRx(&hw, &rxc);
    try std.testing.expectEqual(dma.err_null_ptr, rxc.last_cache_err);
    try std.testing.expectEqual(@as(usize, 0), UserCb.hits);

    hw.inv_err = dma.err_ok;
    dma.finishRx(&hw, &rxc);
    try std.testing.expectEqual(dma.err_ok, rxc.last_cache_err);
    try std.testing.expectEqual(@as(usize, 1), UserCb.hits);
}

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

/// Byte transfer width (DMTMD.SZ = 00b).
const width_byte: u8 = 0;

pub const err_ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_null_ptr: u16 = 0x504;

const dma_core = @import("dma.zig");

pub const CompleteFn = dma_core.CompleteFn;

/// Wraps the caller's RX completion so the D-cache is invalidated first and any
/// cache-maintenance fault is observed before handing the buffer to user code.
pub const RxCtx = struct {
    buf: ?*anyopaque = null,
    len: u16 = 0,
    user_fn: ?CompleteFn = null,
    user_ctx: ?*anyopaque = null,
    last_cache_err: u16 = err_ok,
};

/// Canonical ra8_dma_request_t shared with internal/dma.zig so layout drift is impossible.
pub const Request = dma_core.Request;

pub fn argsOk(channel: u8, len: u16) bool {
    return channel < channel_count and len != 0;
}

fn spdrAddr(channel: u8) usize {
    return spi0_base + @as(usize, channel) * channel_stride + off_spdr;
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
    // Pass raw byte length: cache.maintainRange aligns [buf, buf + len) to exact
    // covering lines without over-invalidating an extra adjacent cache line.
    const cache_err = hw.dcacheInvalidate(rxc.buf, rxc.len);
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
    const cache_err = hw.dcacheClean(src, len);
    if (cache_err != err_ok) {
        hw.logErrorVal("spi_write_dma: dcache_clean", cache_err);
        return cache_err;
    }
    const req = txRequest(channel, @intFromPtr(src), len, on_complete, ctx);
    return hw.dmaRequest(&req, out);
}

/// Clean and invalidate cache lines covering the RX buffer before DMA writes to
/// SRAM (flushing any unowned neighbor data sharing partial leading/trailing
/// lines and evicting stale entries), then arm RX DMA with `rx_cb`.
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
    const cache_err = hw.dcacheCleanInvalidate(dst, len);
    if (cache_err != err_ok) {
        hw.logErrorVal("spi_read_dma: dcache_clean_invalidate", cache_err);
        return cache_err;
    }
    rxc.* = .{ .buf = dst, .len = len, .user_fn = on_complete, .user_ctx = ctx };
    const req = rxRequest(channel, @intFromPtr(dst), len, rx_cb, rxc);
    return hw.dmaRequest(&req, out);
}

const std = @import("std");
const cache_core = @import("cache.zig");
const dma = @This();

test "Request is canonical dma.Request with matching ra8_dma_request_t layout" {
    try std.testing.expectEqual(dma_core.Request, dma.Request);
    const p = @sizeOf(usize);
    try std.testing.expectEqual(@as(usize, 2 * p), @offsetOf(dma.Request, "count"));
    try std.testing.expectEqual(@as(usize, 2 * p + 2), @offsetOf(dma.Request, "width"));
    try std.testing.expectEqual(@as(usize, 2 * p + 6), @offsetOf(dma.Request, "trigger"));
    try std.testing.expectEqual(std.mem.alignForward(usize, 2 * p + 8, p), @offsetOf(dma.Request, "on_complete"));
    try std.testing.expectEqual(@as(usize, 4 * p + 8), @sizeOf(dma.Request));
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

fn noop(_: ?*anyopaque) void {}

test "tx and rx requests point the right way and initialize u16 trigger" {
    var byte: u8 = 0;
    const tx = dma.txRequest(1, 0x2000, 16, noop, &byte);
    try std.testing.expectEqual(@as(usize, 0x2000), tx.src_addr);
    try std.testing.expectEqual(@as(usize, 0x4035C100), tx.dst_addr);
    try std.testing.expect(tx.src_inc and !tx.dst_inc);
    try std.testing.expectEqual(@as(u16, 16), tx.count);
    try std.testing.expectEqual(@as(u16, 0), tx.trigger);
    const rx = dma.rxRequest(0, 0x3000, 8, null, null);
    try std.testing.expectEqual(@as(usize, 0x4035C000), rx.src_addr);
    try std.testing.expectEqual(@as(usize, 0x3000), rx.dst_addr);
    try std.testing.expect(!rx.src_inc and rx.dst_inc);
    try std.testing.expectEqual(dma.width_byte, rx.width);
    try std.testing.expectEqual(@as(u16, 0), rx.trigger);
}

test "spi_b_dma checks D-cache clean/invalidate errors and fails closed" {
    const FakeHw = struct {
        clean_err: u16 = dma.err_ok,
        clean_inv_err: u16 = dma.err_ok,
        inv_err: u16 = dma.err_ok,
        dma_calls: usize = 0,
        err_vals: usize = 0,
        last_err_val: u32 = 0,
        last_clean_addr: usize = 0,
        last_clean_bytes: u32 = 0,
        last_clean_inv_addr: usize = 0,
        last_clean_inv_bytes: u32 = 0,
        last_inv_addr: usize = 0,
        last_inv_bytes: u32 = 0,

        pub fn dcacheClean(self: *@This(), addr: ?*const anyopaque, size: u32) u16 {
            self.last_clean_addr = @intFromPtr(addr);
            self.last_clean_bytes = size;
            return self.clean_err;
        }
        pub fn dcacheCleanInvalidate(self: *@This(), addr: ?*const anyopaque, size: u32) u16 {
            self.last_clean_inv_addr = @intFromPtr(addr);
            self.last_clean_inv_bytes = size;
            return self.clean_inv_err;
        }
        pub fn dcacheInvalidate(self: *@This(), addr: ?*const anyopaque, size: u32) u16 {
            self.last_inv_addr = @intFromPtr(addr);
            self.last_inv_bytes = size;
            return self.inv_err;
        }
        pub fn dmaRequest(self: *@This(), _: *const dma.Request, out_ch: *u8) u16 {
            self.dma_calls += 1;
            out_ch.* = 3;
            return dma.err_ok;
        }
        pub fn logError(_: *@This(), _: [:0]const u8) void {}
        pub fn logErrorVal(self: *@This(), _: [:0]const u8, val: u32) void {
            self.err_vals += 1;
            self.last_err_val = val;
        }
    };
    const UserCb = struct {
        var hits: usize = 0;
        fn call(_: ?*anyopaque) void {
            hits += 1;
        }
    };

    var hw: FakeHw = .{ .clean_err = 0x204, .clean_inv_err = 0x204 };
    var src = [_]u8{ 1, 2, 3, 4 };
    var dst = [_]u8{ 0, 0, 0, 0 };
    var ch: u8 = 0xFF;
    var rxc: dma.RxCtx = .{};

    try std.testing.expectEqual(@as(u16, 0x204), dma.writeDma(&hw, 0, &src, src.len, null, null, &ch));
    try std.testing.expectEqual(@as(usize, 0), hw.dma_calls);
    try std.testing.expectEqual(@as(u32, src.len), hw.last_clean_bytes);
    try std.testing.expectEqual(@as(u32, 0x204), hw.last_err_val);

    try std.testing.expectEqual(@as(u16, 0x204), dma.readDma(&hw, &rxc, 0, &dst, dst.len, UserCb.call, null, noop, &ch));
    try std.testing.expectEqual(@as(usize, 0), hw.dma_calls);
    try std.testing.expectEqual(@as(u32, dst.len), hw.last_clean_inv_bytes);

    hw.clean_inv_err = dma.err_ok;
    try std.testing.expectEqual(dma.err_ok, dma.readDma(&hw, &rxc, 0, &dst, dst.len, UserCb.call, null, noop, &ch));
    try std.testing.expectEqual(@as(usize, 1), hw.dma_calls);

    UserCb.hits = 0;
    hw.inv_err = dma.err_null_ptr;
    dma.finishRx(&hw, &rxc);
    try std.testing.expectEqual(dma.err_null_ptr, rxc.last_cache_err);
    try std.testing.expectEqual(@as(u32, dst.len), hw.last_inv_bytes);
    try std.testing.expectEqual(@as(usize, 0), UserCb.hits);

    hw.inv_err = dma.err_ok;
    dma.finishRx(&hw, &rxc);
    try std.testing.expectEqual(dma.err_ok, rxc.last_cache_err);
    try std.testing.expectEqual(@as(usize, 1), UserCb.hits);
}

test "unaligned RX and TX buffers do not over-invalidate adjacent cache lines" {
    const FakeHw = struct {
        clean_addr: usize = 0,
        clean_size: u32 = 0,
        clean_inv_addr: usize = 0,
        clean_inv_size: u32 = 0,
        inv_addr: usize = 0,
        inv_size: u32 = 0,

        pub fn dcacheClean(self: *@This(), addr: ?*const anyopaque, size: u32) u16 {
            self.clean_addr = @intFromPtr(addr);
            self.clean_size = size;
            return dma.err_ok;
        }
        pub fn dcacheCleanInvalidate(self: *@This(), addr: ?*const anyopaque, size: u32) u16 {
            self.clean_inv_addr = @intFromPtr(addr);
            self.clean_inv_size = size;
            return dma.err_ok;
        }
        pub fn dcacheInvalidate(self: *@This(), addr: ?*const anyopaque, size: u32) u16 {
            self.inv_addr = @intFromPtr(addr);
            self.inv_size = size;
            return dma.err_ok;
        }
        pub fn dmaRequest(_: *@This(), _: *const dma.Request, out_ch: *u8) u16 {
            out_ch.* = 0;
            return dma.err_ok;
        }
        pub fn logError(_: *@This(), _: [:0]const u8) void {}
        pub fn logErrorVal(_: *@This(), _: [:0]const u8, _: u32) void {}
    };

    var arena: [96]u8 align(32) = @splat(0);
    const base = @intFromPtr(&arena);
    var hw: FakeHw = .{};
    var ch: u8 = 0xFF;
    var rxc: dma.RxCtx = .{};

    // Unaligned 16-byte buffer at +16 sits entirely within line 0 ([base, base+32)).
    // Previously roundUp(16, 32) = 32 caused cache.span to also invalidate line 1.
    const unaligned_one_line: [*]u8 = arena[16..32].ptr;
    try std.testing.expectEqual(dma.err_ok, dma.readDma(&hw, &rxc, 0, unaligned_one_line, 16, null, null, noop, &ch));
    const pre_span = cache_core.span(hw.clean_inv_addr, hw.clean_inv_size, 32);
    try std.testing.expectEqual(base, pre_span.start);
    try std.testing.expectEqual(@as(u32, 1), pre_span.lines);

    dma.finishRx(&hw, &rxc);
    const post_span = cache_core.span(hw.inv_addr, hw.inv_size, 32);
    try std.testing.expectEqual(base, post_span.start);
    try std.testing.expectEqual(@as(u32, 1), post_span.lines);

    try std.testing.expectEqual(dma.err_ok, dma.writeDma(&hw, 0, unaligned_one_line, 16, null, null, &ch));
    const tx_span = cache_core.span(hw.clean_addr, hw.clean_size, 32);
    try std.testing.expectEqual(base, tx_span.start);
    try std.testing.expectEqual(@as(u32, 1), tx_span.lines);

    // Unaligned 16-byte buffer crossing line 0 -> line 1 ([base+24, base+40)) spans
    // exactly 2 lines and must never touch line 2 ([base+64, base+96)).
    const unaligned_two_lines: [*]u8 = arena[24..40].ptr;
    try std.testing.expectEqual(dma.err_ok, dma.readDma(&hw, &rxc, 0, unaligned_two_lines, 16, null, null, noop, &ch));
    const pre_span2 = cache_core.span(hw.clean_inv_addr, hw.clean_inv_size, 32);
    try std.testing.expectEqual(base, pre_span2.start);
    try std.testing.expectEqual(@as(u32, 2), pre_span2.lines);

    dma.finishRx(&hw, &rxc);
    const post_span2 = cache_core.span(hw.inv_addr, hw.inv_size, 32);
    try std.testing.expectEqual(base, post_span2.start);
    try std.testing.expectEqual(@as(u32, 2), post_span2.lines);
}

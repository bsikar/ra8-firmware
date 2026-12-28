//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the generic DMA transfer substrate (libs/hal/ra8_hal/src/ra8_dma).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");
const fake_dma = @import("fake_dma.zig").forC(c);

const dma_ch_unset: u8 = 0xFF;
const dma_ch_out_of_range: u8 = 200;
const dma_ctx_token: i32 = 0xABCD;

var complete_count: i32 = 0;
var complete_last_ctx: i32 = 0;

fn resetState() !void {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_init());
    complete_count = 0;
    complete_last_ctx = 0;
}

fn stubComplete(ctx: ?*anyopaque) callconv(.c) void {
    complete_count += 1;
    if (ctx) |p| {
        const val_ptr: *const i32 = @ptrCast(@alignCast(p));
        complete_last_ctx = val_ptr.*;
    }
}

test "ra8_dma_init: all channels free" {
    try resetState();

    var ch: u8 = 0;
    while (ch < @as(u8, @intCast(c.k_ra8_dma_channel_count))) : (ch += 1) {
        var busy: bool = true;
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_channel_is_busy(ch, &busy));
        try std.testing.expect(!busy);
    }
}

test "ra8_dma_request: first allocation gets channel 0" {
    try resetState();

    const src = [_]u8{ 0x11, 0x22, 0x33, 0x44 };
    var dst: [4]u8 = @splat(0);

    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&src),
        .dst_addr = @intFromPtr(&dst),
        .count = 4,
        .width = c.k_ra8_dmac_width_byte,
        .src_inc = true,
        .dst_inc = true,
        .trigger = c.k_ra8_elc_event_none,
        .on_complete = null,
        .ctx = null,
    };

    var ch: u8 = dma_ch_unset;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_request(&req, &ch));
    try std.testing.expectEqual(@as(u8, 0), ch);

    var busy: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_channel_is_busy(ch, &busy));
    try std.testing.expect(busy);
}

test "ra8_dma_request: zero count rejected" {
    try resetState();

    var buf: [4]u8 = @splat(0);
    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&buf),
        .dst_addr = @intFromPtr(&buf),
        .count = 0,
        .width = c.k_ra8_dmac_width_byte,
    };
    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_dma_request(&req, &ch));
}

test "ra8_dma_request: null pointers rejected" {
    try resetState();

    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_dma_request(null, &ch));

    var buf: [4]u8 = @splat(0);
    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&buf),
        .dst_addr = @intFromPtr(&buf),
        .count = 1,
        .width = c.k_ra8_dmac_width_byte,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_dma_request(&req, null));
}

test "ra8_dma_release: channel returns to free pool" {
    try resetState();

    var buf: [8]u8 = @splat(0);
    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&buf),
        .dst_addr = @intFromPtr(&buf),
        .count = 4,
        .width = c.k_ra8_dmac_width_byte,
    };
    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_request(&req, &ch));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_release(ch));

    var busy: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_channel_is_busy(ch, &busy));
    try std.testing.expect(!busy);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.direct.ra8_dma_release(ch));
}

test "ra8_dma_release: out-of-range rejected" {
    try resetState();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_dma_release(99));
}

test "ra8_dma_request: no-mem when all channels busy" {
    try resetState();

    var buf: [4]u8 = @splat(0);
    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&buf),
        .dst_addr = @intFromPtr(&buf),
        .count = 1,
        .width = c.k_ra8_dmac_width_byte,
    };

    var i: u8 = 0;
    while (i < @as(u8, @intCast(c.k_ra8_dma_channel_count))) : (i += 1) {
        var ch: u8 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_request(&req, &ch));
    }
    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, hal.direct.ra8_dma_request(&req, &ch));
}

test "ra8_fake_dma_memcpy: byte transfer" {
    try resetState();

    const src = [_]u8{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60 };
    var dst: [6]u8 = @splat(0);
    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&src),
        .dst_addr = @intFromPtr(&dst),
        .count = 6,
        .width = c.k_ra8_dmac_width_byte,
        .src_inc = true,
        .dst_inc = true,
    };
    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_request(&req, &ch));
    try std.testing.expectEqual(c.k_ra8_ok, fake_dma.ra8_fake_dma_memcpy(ch));

    try std.testing.expectEqual(@as(u8, 0x10), dst[0]);
    try std.testing.expectEqual(@as(u8, 0x60), dst[5]);
}

test "ra8_fake_dma_memcpy: word transfer" {
    try resetState();

    const src = [_]u32{ 0xDEADBEEF, 0xCAFEBABE, 0x12345678 };
    var dst: [3]u32 = @splat(0);
    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&src),
        .dst_addr = @intFromPtr(&dst),
        .count = 3,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_request(&req, &ch));
    try std.testing.expectEqual(c.k_ra8_ok, fake_dma.ra8_fake_dma_memcpy(ch));

    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), dst[0]);
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), dst[1]);
    try std.testing.expectEqual(@as(u32, 0x12345678), dst[2]);
}

test "ra8_fake_dma_complete: callback invoked with ctx" {
    try resetState();

    var ctx_val: i32 = dma_ctx_token;
    var buf: [4]u8 = @splat(0);
    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&buf),
        .dst_addr = @intFromPtr(&buf),
        .count = 1,
        .width = c.k_ra8_dmac_width_byte,
        .on_complete = stubComplete,
        .ctx = &ctx_val,
    };
    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_request(&req, &ch));
    try std.testing.expectEqual(c.k_ra8_ok, fake_dma.ra8_fake_dma_complete(ch));
    try std.testing.expectEqual(@as(i32, 1), complete_count);
    try std.testing.expectEqual(@as(i32, 0xABCD), complete_last_ctx);
}

test "ra8_dma_request: not-initialized rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_deinit());

    var buf: [4]u8 = @splat(0);
    const req: c.Ra8DmaRequest = .{
        .src_addr = @intFromPtr(&buf),
        .dst_addr = @intFromPtr(&buf),
        .count = 1,
        .width = c.k_ra8_dmac_width_byte,
    };
    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.direct.ra8_dma_request(&req, &ch));
}

test "ra8_dma_channel_is_busy: bad inputs" {
    try resetState();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_dma_channel_is_busy(0, null));
    var busy: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_dma_channel_is_busy(99, &busy));
}

test "ra8_dma_dispatch_complete: out-of-range is no-op" {
    try resetState();
    hal.direct.ra8_dma_dispatch_complete(dma_ch_out_of_range);
}

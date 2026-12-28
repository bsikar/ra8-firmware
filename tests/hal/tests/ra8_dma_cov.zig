//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-gap tests for libs/hal/ra8_hal/src/dma_abi.zig (internal/dma.zig).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");

const dma_ch_unset: u8 = 0xFF;
const dma_alloc_attempts_after_one: u16 = 254;
const dma_alloc_attempts: u16 = 255;

fn covReset() !void {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_init());
}

fn covMakeReq(src_addr: usize, dst_addr: usize) c.Ra8DmaRequest {
    return .{
        .src_addr = src_addr,
        .dst_addr = dst_addr,
        .count = 1,
        .width = c.k_ra8_dmac_width_byte,
        .src_inc = false,
        .dst_inc = false,
        .on_complete = null,
        .ctx = null,
    };
}

test "ra8_dma_request: width out of range -> k_ra8_err_invalid_arg" {
    try covReset();

    var buf: [4]u8 = @splat(0);
    var req = covMakeReq(@intFromPtr(&buf), @intFromPtr(&buf));
    req.width = 3;
    req.count = 1;
    var ch: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_dma_request(&req, &ch));
}

test "ra8_dma_init: ra8_mstp_enable saturated -> k_ra8_err_hw_init_failed" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());

    var i: u16 = 0;
    while (i < dma_alloc_attempts) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_dmac0_dtc0));
    }

    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, hal.direct.ra8_dma_init());
}

test "ra8_dma_deinit: in-use channel is stopped and cleared" {
    try covReset();

    var buf: [4]u8 = @splat(0);
    const req = covMakeReq(@intFromPtr(&buf), @intFromPtr(&buf));
    var ch: u8 = dma_ch_unset;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_request(&req, &ch));
    try std.testing.expectEqual(@as(u8, 0), ch);

    var busy: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_channel_is_busy(ch, &busy));
    try std.testing.expect(busy);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_deinit());

    busy = true;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_channel_is_busy(ch, &busy));
    try std.testing.expect(!busy);
}

test "ra8_dma_deinit: ra8_mstp_disable underflow -> k_ra8_err_hw_error" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_init());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_disable(c.k_ra8_mstp_dmac0_dtc0));

    try std.testing.expectEqual(c.k_ra8_err_hw_error, hal.direct.ra8_dma_deinit());
}

test "ra8_dma_request: ra8_dmac_start failure -> k_ra8_err_hw_error" {
    try covReset();

    var i: u16 = 0;
    while (i < dma_alloc_attempts_after_one) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(c.k_ra8_mstp_dmac0_dtc0));
    }

    var buf: [4]u8 = @splat(0);
    const req = covMakeReq(@intFromPtr(&buf), @intFromPtr(&buf));
    var ch: u8 = dma_ch_unset;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, hal.direct.ra8_dma_request(&req, &ch));
}

test "ra8_dma_release: ra8_dmac_stop failure -> k_ra8_err_hw_error" {
    try covReset();

    var buf: [4]u8 = @splat(0);
    const req = covMakeReq(@intFromPtr(&buf), @intFromPtr(&buf));
    var ch: u8 = dma_ch_unset;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_dma_request(&req, &ch));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_disable(c.k_ra8_mstp_dmac0_dtc0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_disable(c.k_ra8_mstp_dmac0_dtc0));

    try std.testing.expectEqual(c.k_ra8_err_hw_error, hal.direct.ra8_dma_release(ch));
}

test "ra8_dma_fake_peek_request: out-of-range and not-in-use -> null" {
    try covReset();

    try std.testing.expect(c.ra8_dma_fake_peek_request(255) == null);
    try std.testing.expect(c.ra8_dma_fake_peek_request(0) == null);
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_dma_memcopy_hal.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/dma_memcopy_hal/src/main.c` bring-up.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_t_hal_words: usize = 256;
const k_t_hal_channel: u8 = 0;
const k_t_hal_byte_sh: u5 = 8;
const k_t_hal_poll_limit: u32 = 64;

var s_src: [k_t_hal_words]u32 = @splat(0);
var s_dst: [k_t_hal_words]u32 = @splat(0);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    @memset(&s_src, 0);
    @memset(&s_dst, 0);
}

fn fillBuffers() void {
    var i: u32 = 0;
    while (i < k_t_hal_words) : (i += 1) {
        s_src[i] = i ^ (i >> k_t_hal_byte_sh);
        s_dst[i] = 0;
    }
}

fn verify() u8 {
    for (s_src, s_dst) |src_word, dst_word| {
        if (dst_word != src_word) return 0;
    }
    return 1;
}

test "dma_memcopy_hal: fill produces non-trivial src + zero dst" {
    resetWorld();
    fillBuffers();
    var accum_src: u32 = 0;
    var accum_dst: u32 = 0;
    for (s_src, s_dst) |src_word, dst_word| {
        accum_src |= src_word;
        accum_dst |= dst_word;
    }
    try std.testing.expect(accum_src != 0);
    try std.testing.expectEqual(@as(u32, 0), accum_dst);
}

// MC/DC: `s_dst[i] != s_src[i]` (match + mismatch vectors).
test "dma_memcopy_hal: verify covers match + mismatch" {
    resetWorld();
    fillBuffers();
    @memcpy(&s_dst, &s_src);
    try std.testing.expectEqual(@as(u8, 1), verify());
    s_dst[0] ^= 0x1;
    try std.testing.expectEqual(@as(u8, 0), verify());
}

test "dma_memcopy_hal: start_block + software_trigger + wait_idle" {
    resetWorld();
    fillBuffers();
    const exp_src: u32 = @truncate(@intFromPtr(&s_src));
    const exp_dst: u32 = @truncate(@intFromPtr(&s_dst));
    const cfg: c.ra8_dmac_config_t = .{
        .src = exp_src,
        .dst = exp_dst,
        .count = @intCast(k_t_hal_words),
        .block_count = 1,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start_block(k_t_hal_channel, &cfg));

    const reg = c.ra8_dmac(k_t_hal_channel);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(exp_src, reg.?.DMSAR);
    try std.testing.expectEqual(exp_dst, reg.?.DMDAR);
    try std.testing.expectEqual(@as(u32, k_t_hal_words), reg.?.DMCRA & 0xFFFF);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_software_trigger(k_t_hal_channel));
    try std.testing.expect((reg.?.DMREQ & @as(u8, @intCast(c.k_ra8_dmreq_swreq_mask))) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_wait_idle(k_t_hal_channel, k_t_hal_poll_limit));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_stop(k_t_hal_channel));
}

test "dma_memcopy_hal: wait_idle times out on stuck ACT" {
    resetWorld();
    const reg = c.ra8_dmac(k_t_hal_channel);
    try std.testing.expect(reg != null);
    reg.?.DMSTS = @intCast(c.k_ra8_dmsts_act_mask);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_dmac_wait_idle(k_t_hal_channel, k_t_hal_poll_limit),
    );
}

test "dma_memcopy_hal: bad channel rejected" {
    resetWorld();
    const cfg: c.ra8_dmac_config_t = .{
        .src = 0,
        .dst = 0,
        .count = 1,
        .block_count = 1,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expect(c.ra8_dmac_start_block(9, &cfg) != c.k_ra8_ok);
}

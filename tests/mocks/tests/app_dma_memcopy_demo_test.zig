// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_dma_memcopy_demo.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/dma_memcopy_demo/src/main.c` bring-up.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_t_dma_words: usize = 256;
const k_t_dma_channel: u8 = 0;
const k_t_dma_byte_sh: u5 = 8;

var s_src: [k_t_dma_words]u32 = @splat(0);
var s_dst: [k_t_dma_words]u32 = @splat(0);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    @memset(&s_src, 0);
    @memset(&s_dst, 0);
}

fn fillBuffers() void {
    var i: u32 = 0;
    while (i < k_t_dma_words) : (i += 1) {
        s_src[i] = i ^ (i >> k_t_dma_byte_sh);
        s_dst[i] = 0;
    }
}

fn verify() u8 {
    for (s_src, s_dst) |src_word, dst_word| {
        if (dst_word != src_word) return 0;
    }
    return 1;
}

// Pattern fill produces a non-trivial source buffer.
test "dma_memcopy_demo: fill produces non-trivial src + zero dst" {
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

// verify returns 1 when the buffers match and 0 when they do not.
// MC/DC: `s_dst[i] != s_src[i]`.
test "dma_memcopy_demo: verify covers match + mismatch" {
    resetWorld();
    fillBuffers();
    @memcpy(&s_dst, &s_src);
    try std.testing.expectEqual(@as(u8, 1), verify());
    s_dst[0] ^= 0x1;
    try std.testing.expectEqual(@as(u8, 0), verify());
}

// ra8_dmac_start programmes DMSAR / DMDAR / DMCRA on the channel.
// MC/DC: `ra8_dmac_start != ok` (valid vector; bad-channel below).
test "dma_memcopy_demo: start programmes DMSAR/DMDAR/DMCRA" {
    resetWorld();
    fillBuffers();
    const exp_src: u32 = @truncate(@intFromPtr(&s_src));
    const exp_dst: u32 = @truncate(@intFromPtr(&s_dst));
    const cfg: c.ra8_dmac_config_t = .{
        .src = exp_src,
        .dst = exp_dst,
        .count = @intCast(k_t_dma_words),
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dmac_start(k_t_dma_channel, &cfg));
    const reg = c.ra8_dmac(k_t_dma_channel);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(exp_src, reg.?.DMSAR);
    try std.testing.expectEqual(exp_dst, reg.?.DMDAR);
    try std.testing.expectEqual(@as(u32, k_t_dma_words), reg.?.DMCRA);
    _ = c.ra8_dmac_stop(k_t_dma_channel);
}

// ra8_dmac_start rejects an out-of-range channel.
test "dma_memcopy_demo: bad channel rejected" {
    resetWorld();
    const cfg: c.ra8_dmac_config_t = .{
        .src = 0,
        .dst = 0,
        .count = 1,
        .width = c.k_ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expect(c.ra8_dmac_start(9, &cfg) != c.k_ra8_ok);
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_dma_memcopy_demo`.
//! Mirrors `examples/ek_ra8d2/dma_memcopy_demo/src/main` bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const t_dma_words: usize = 256;
const t_dma_channel: u8 = 0;
const t_dma_byte_sh: u5 = 8;

var state_src: [t_dma_words]u32 = @splat(0);
var state_dst: [t_dma_words]u32 = @splat(0);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    @memset(&state_src, 0);
    @memset(&state_dst, 0);
}

fn fillBuffers() void {
    var i: u32 = 0;
    while (i < t_dma_words) : (i += 1) {
        state_src[i] = i ^ (i >> t_dma_byte_sh);
        state_dst[i] = 0;
    }
}

fn verify() u8 {
    for (state_src, state_dst) |src_word, dst_word| {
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
    for (state_src, state_dst) |src_word, dst_word| {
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
    @memcpy(&state_dst, &state_src);
    try std.testing.expectEqual(@as(u8, 1), verify());
    state_dst[0] ^= 0x1;
    try std.testing.expectEqual(@as(u8, 0), verify());
}

// ra8_dmac_start programmes DMSAR / DMDAR / DMCRA on the channel.
// MC/DC: `ra8_dmac_start != ok` (valid vector; bad-channel below).
test "dma_memcopy_demo: start programmes DMSAR/DMDAR/DMCRA" {
    resetWorld();
    fillBuffers();
    const exp_src: u32 = @truncate(@intFromPtr(&state_src));
    const exp_dst: u32 = @truncate(@intFromPtr(&state_dst));
    const cfg: defs.Ra8DmacConfig = .{
        .src = exp_src,
        .dst = exp_dst,
        .count = @intCast(t_dma_words),
        .width = defs.ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expectEqual(err.ok, hal.direct.ra8_dmac_start(t_dma_channel, &cfg));
    const reg = soc.dmac.ra8_dmac(t_dma_channel);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(exp_src, reg.?.DMSAR);
    try std.testing.expectEqual(exp_dst, reg.?.DMDAR);
    try std.testing.expectEqual(@as(u32, t_dma_words), reg.?.DMCRA);
    _ = hal.abi.ra8_dmac_stop(t_dma_channel);
}

// ra8_dmac_start rejects an out-of-range channel.
test "dma_memcopy_demo: bad channel rejected" {
    resetWorld();
    const cfg: defs.Ra8DmacConfig = .{
        .src = 0,
        .dst = 0,
        .count = 1,
        .width = defs.ra8_dmac_width_word,
        .src_inc = true,
        .dst_inc = true,
    };
    try std.testing.expect(hal.direct.ra8_dmac_start(9, &cfg) != err.ok);
}

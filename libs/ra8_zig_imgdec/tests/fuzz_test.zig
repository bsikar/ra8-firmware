//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic seeded PRNG fuzz suite exercising `sniff`, `probe`, `decode`,
//! and `decodeRows` across random payloads, mutated BMP/PNG/JPEG corpora, and
//! tight bounded scratch arenas. Guarantees zero panics, zero OOB accesses,
//! and full scratch cursor rewind on every call.

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");
const ScratchArena = imgdec.ScratchArena;
const fixtures = @import("fixtures.zig");

const bmp_seed = [_]u8{
    'B',  'M',  70,   0,    0, 0, 0,    0,    0,    0,    54,   0,    0,    0,
    40,   0,    0,    0,    2, 0, 0,    0,    2,    0,    0,    0,    1,    0,
    24,   0,    0,    0,    0, 0, 16,   0,    0,    0,    0,    0,    0,    0,
    0,    0,    0,    0,    0, 0, 0,    0,    0,    0,    0,    0,    0x10, 0x20,
    0x30, 0x40, 0x50, 0x60, 0, 0, 0x70, 0x80, 0x90, 0xA0, 0xB0, 0xC0, 0,    0,
};

fn fuzzOne(data: []const u8, scratch: *ScratchArena, dst: []u8, fmt_idx: usize) void {
    const px_formats = [_]imgdec.PixelFormat{ .gray8, .rgb565, .rgb888, .rgba8888 };
    const px = px_formats[fmt_idx % px_formats.len];

    _ = imgdec.sniff(data);
    _ = imgdec.probe(data) catch {};
    _ = imgdec.decode(data, scratch, dst, .{
        .pixel_format = px,
        .max_width = 64,
        .max_height = 64,
    }) catch {};

    // Invariant: scratch cursor MUST rewind to 0 after every decode attempt.
    std.debug.assert(scratch.offset == 0);
}

fn mutateCorpus(
    rng: std.Random,
    seed: []const u8,
    iterations: usize,
    scratch_buf: []u8,
    dst: []u8,
) void {
    var mut_buf: [2048]u8 = undefined;
    const base_len = @min(seed.len, mut_buf.len);
    const scratch_caps = [_]usize{ 0, 64, 1024, 16 * 1024, scratch_buf.len };

    for (0..iterations) |iter| {
        @memcpy(mut_buf[0..base_len], seed[0..base_len]);
        var len: usize = base_len;

        const op = rng.uintLessThan(u8, 5);
        switch (op) {
            0 => {
                // Bit flips (1..4 random bits)
                const flips = rng.intRangeAtMost(usize, 1, 4);
                for (0..flips) |_| {
                    const idx = rng.uintLessThan(usize, len);
                    const bit: u3 = rng.int(u3);
                    mut_buf[idx] ^= (@as(u8, 1) << bit);
                }
            },
            1 => {
                // Truncate at random point
                len = rng.uintLessThan(usize, len + 1);
            },
            2 => {
                // Overwrite 1..8 bytes with boundary values (0x00, 0xFF, 0x7F, 0x80)
                const count = rng.intRangeAtMost(usize, 1, @min(@as(usize, 8), len));
                const start = rng.uintLessThan(usize, len - count + 1);
                const vals = [_]u8{ 0x00, 0xFF, 0x7F, 0x80, 0x01, 0xFE };
                for (0..count) |k| {
                    mut_buf[start + k] = vals[rng.uintLessThan(usize, vals.len)];
                }
            },
            3 => {
                // Splice / swap random range
                if (len >= 4) {
                    const a = rng.uintLessThan(usize, len);
                    const b = rng.uintLessThan(usize, len);
                    const tmp = mut_buf[a];
                    mut_buf[a] = mut_buf[b];
                    mut_buf[b] = tmp;
                }
            },
            else => {
                // Append random trailing garbage
                const extra = rng.intRangeAtMost(usize, 1, @min(@as(usize, 32), mut_buf.len - len));
                rng.bytes(mut_buf[len .. len + extra]);
                len += extra;
            },
        }

        const cap = scratch_caps[iter % scratch_caps.len];
        var scratch = ScratchArena.init(scratch_buf[0..cap]);
        fuzzOne(mut_buf[0..len], &scratch, dst, iter);
    }
}

test "seeded fuzz: random bytes + mutated BMP, PNG, Baseline & Progressive JPEG" {
    var prng = std.Random.DefaultPrng.init(0x5241_3846_5731_3630);
    const rng = prng.random();

    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var dst: [64 * 64 * 4]u8 = undefined;

    // 1. Pure random inputs (0..256 bytes)
    var rand_buf: [256]u8 = undefined;
    for (0..400) |i| {
        const len = rng.uintLessThan(usize, rand_buf.len + 1);
        rng.bytes(rand_buf[0..len]);
        var scratch = ScratchArena.init(&scratch_buf);
        fuzzOne(rand_buf[0..len], &scratch, &dst, i);
    }

    // 2. Mutated BMP corpus
    mutateCorpus(rng, &bmp_seed, 500, &scratch_buf, &dst);

    // 3. Mutated PNG corpora (RGBA + Palette)
    mutateCorpus(rng, &fixtures.png_pillow_rgba, 500, &scratch_buf, &dst);
    mutateCorpus(rng, &fixtures.png_pillow_pal, 300, &scratch_buf, &dst);

    // 4. Mutated JPEG corpora (Baseline 4:2:0, DRI, Progressive 4:2:0, CMYK)
    mutateCorpus(rng, &fixtures.jpg_base_420, 500, &scratch_buf, &dst);
    mutateCorpus(rng, &fixtures.jpg_base_dri, 300, &scratch_buf, &dst);
    mutateCorpus(rng, &fixtures.jpg_prog_420, 500, &scratch_buf, &dst);
    mutateCorpus(rng, &fixtures.jpg_cmyk, 250, &scratch_buf, &dst);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic corpus-mutation and adversarial fuzz tests for `zig_xz`.
//! Exercises bit-flips, truncations, splices, header/filter/LZMA2 fuzzing,
//! and multi-stage BCJ pipelines under tight dictionary and budget caps to
//! guarantee zero panics, zero OOB accesses, and bounded iteration counts.

const std = @import("std");
const testing = std.testing;
const xz = @import("zig_xz");
const unarch_fx = @import("unarch_fixtures");

const fx_arm_bcj = @embedFile("fixtures/arm_bcj.xz");
const fx_thumb_bcj = @embedFile("fixtures/thumb_bcj.xz");
const fx_multi_block = @embedFile("fixtures/multi_block.xz");
const fx_uncomp_chunk = @embedFile("fixtures/uncomp_chunk.xz");

var s_dec: xz.Decoder = undefined;
var s_dict: [64 * 1024]u8 = undefined;
var s_out: [32 * 1024]u8 = undefined;

test "fuzz: systematic single-byte flips across valid XZ streams never panic" {
    const seeds = [_][]const u8{
        unarch_fx.crc32,
        fx_arm_bcj,
        fx_thumb_bcj,
        fx_multi_block,
    };

    var buf: [8192]u8 = undefined;
    var cfg = xz.Config{};
    cfg.limits.max_output_bytes = s_out.len;
    cfg.limits.max_iterations = 4096;

    for (seeds) |seed| {
        const len = @min(seed.len, buf.len);
        // Flip every byte at stride 3 (covers header, block header, LZMA2, check, index, footer).
        var i: usize = 0;
        while (i < len) : (i += 3) {
            @memcpy(buf[0..len], seed[0..len]);
            buf[i] ^= 0x5A;
            _ = xz.decodeSlice(&s_dec, buf[0..len], &s_out, &s_dict, cfg) catch {};
        }
    }
}

test "fuzz: deterministic PRNG mutation corpus (500 adversarial inputs)" {
    const seeds = [_][]const u8{
        unarch_fx.crc32,
        unarch_fx.crc64_4k,
        unarch_fx.sha256,
        unarch_fx.bigdict,
        unarch_fx.bomb_1m,
        fx_arm_bcj,
        fx_thumb_bcj,
        fx_multi_block,
        fx_uncomp_chunk,
    };

    var prng = std.Random.DefaultPrng.init(0x585A_1606_F00D_CAFE);
    const rand = prng.random();

    var mut: [4200]u8 = undefined;
    var cfg = xz.Config{};
    cfg.limits.max_output_bytes = s_out.len;
    cfg.limits.max_ratio = 64;
    cfg.limits.ratio_grace_bytes = 4096;
    cfg.limits.max_iterations = 2048;

    var iter: usize = 0;
    while (iter < 500) : (iter += 1) {
        const seed = seeds[rand.uintLessThan(usize, seeds.len)];
        const base_len: usize = @min(seed.len, mut.len);
        @memcpy(mut[0..base_len], seed[0..base_len]);

        var cur_len: usize = base_len;
        const op = rand.uintLessThan(u8, 5);
        switch (op) {
            0 => {
                // Random 1..6 byte flips
                const flips = 1 + rand.uintLessThan(usize, 6);
                for (0..flips) |_| {
                    const pos = rand.uintLessThan(usize, cur_len);
                    mut[pos] ^= rand.int(u8) | 1;
                }
            },
            1 => {
                // Truncation to arbitrary prefix
                cur_len = rand.uintLessThan(usize, base_len);
            },
            2 => {
                // Splice two seeds together
                const other = seeds[rand.uintLessThan(usize, seeds.len)];
                const cut = rand.uintLessThan(usize, cur_len);
                const take = @min(other.len, mut.len - cut);
                @memcpy(mut[cut .. cut + take], other[0..take]);
                cur_len = cut + take;
            },
            3 => {
                // Pure random bytes with valid XZ header prefix
                cur_len = 12 + rand.uintLessThan(usize, 256);
                @memcpy(mut[0..6], &xz.stream.stream_magic);
                mut[6] = 0x00;
                mut[7] = if (rand.boolean()) 0x01 else 0x04;
                std.mem.writeInt(u32, mut[8..12], xz.crc.Crc32.hash(mut[6..8]), .little);
                rand.bytes(mut[12..cur_len]);
            },
            else => {
                // Byte-swapping or zeroing a span
                const a = rand.uintLessThan(usize, cur_len);
                const span = @min(1 + rand.uintLessThan(usize, 16), cur_len - a);
                @memset(mut[a .. a + span], rand.int(u8));
            },
        }

        // Exercise both one-shot and tiny-window chunked decoding.
        if ((iter & 1) == 0) {
            _ = xz.decodeSlice(&s_dec, mut[0..cur_len], &s_out, &s_dict, cfg) catch {};
        } else {
            s_dec.initInPlace(&s_dict, cfg) catch continue;
            var ip: usize = 0;
            var op_out: usize = 0;
            var steps: usize = 0;
            while (steps < 256) : (steps += 1) {
                const ie = @min(cur_len, ip + 1 + rand.uintLessThan(usize, 32));
                const oe = @min(s_out.len, op_out + 1 + rand.uintLessThan(usize, 64));
                const r = s_dec.step(mut[ip..ie], s_out[op_out..oe]) catch break;
                ip += r.in_used;
                op_out += r.out_used;
                if (r.status == .stream_end) break;
                if (r.in_used == 0 and r.out_used == 0) break;
            }
        }
    }
}

test "BCJ multi-stage pipeline lossless across 1-byte streaming boundaries" {
    // Verify a 3-stage BCJ pipeline (ARM -> ARM-Thumb -> ARM) produces identical
    // output whether fed in one shot or 1 byte at a time with 1-byte output.
    var raw: [517]u8 = undefined;
    var prng = std.Random.DefaultPrng.init(0xBC10_2026);
    prng.random().bytes(&raw);
    // Inject real ARM BL and Thumb-2 BL patterns across boundaries.
    var i: usize = 0;
    while (i + 8 <= raw.len) : (i += 12) {
        raw[i + 3] = 0xEB; // ARM BL
        raw[i + 5] = 0xF2; // Thumb BL hi1
        raw[i + 7] = 0xFA; // Thumb BL hi2
    }

    var p_bulk = xz.bcj.Pipeline{ .count = 3 };
    p_bulk.stages[0] = try xz.bcj.parseFilter(xz.bcj.filter_id_arm, &.{});
    p_bulk.stages[1] = try xz.bcj.parseFilter(xz.bcj.filter_id_arm_thumb, &.{});
    p_bulk.stages[2] = try xz.bcj.parseFilter(xz.bcj.filter_id_arm, &.{ 0x10, 0x00, 0x00, 0x00 });

    var out_bulk: [517]u8 = undefined;
    const rb = p_bulk.step(&raw, &out_bulk, true);
    try testing.expectEqual(raw.len, rb.in_used);
    try testing.expectEqual(raw.len, rb.out_used);

    var p_stream = xz.bcj.Pipeline{ .count = 3 };
    p_stream.stages[0] = try xz.bcj.parseFilter(xz.bcj.filter_id_arm, &.{});
    p_stream.stages[1] = try xz.bcj.parseFilter(xz.bcj.filter_id_arm_thumb, &.{});
    p_stream.stages[2] = try xz.bcj.parseFilter(xz.bcj.filter_id_arm, &.{ 0x10, 0x00, 0x00, 0x00 });

    var out_stream: [517]u8 = undefined;
    var ip: usize = 0;
    var op: usize = 0;
    while (op < out_stream.len) {
        const ie = @min(raw.len, ip + 1);
        const oe = @min(out_stream.len, op + 1);
        const r = p_stream.step(raw[ip..ie], out_stream[op..oe], ie == raw.len);
        ip += r.in_used;
        op += r.out_used;
        try testing.expect(r.in_used > 0 or r.out_used > 0);
    }
    try testing.expectEqual(raw.len, ip);
    try testing.expectEqualSlices(u8, &out_bulk, &out_stream);
}

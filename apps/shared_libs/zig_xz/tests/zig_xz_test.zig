//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Comprehensive unit, parity, BCJ, edge-case, budget, and C ABI tests for
//! `zig_xz`. Includes exact parity checks against all committed `unarch_xz`
//! fixtures and xz(1)-generated ARM/Thumb BCJ, multi-block, wrap, and
//! uncompressed-chunk corpus fixtures.

const std = @import("std");
const testing = std.testing;
const xz = @import("zig_xz");
const c_abi = @import("zig_xz_c_abi");
const unarch_fx = @import("unarch_fixtures");

// Embedded corpus fixtures generated with xz(1) 5.4.5 / Python lzma.
const fx_arm_bcj = @embedFile("fixtures/arm_bcj.xz");
const fx_arm_bcj_raw = @embedFile("fixtures/arm_bcj.bin");
const fx_arm_bcj_off = @embedFile("fixtures/arm_bcj_off.xz");
const fx_thumb_bcj = @embedFile("fixtures/thumb_bcj.xz");
const fx_thumb_bcj_raw = @embedFile("fixtures/thumb_bcj.bin");
const fx_thumb_bcj_off = @embedFile("fixtures/thumb_bcj_off.xz");
const fx_multi_block = @embedFile("fixtures/multi_block.xz");
const fx_multi_block_raw = @embedFile("fixtures/multi_block.bin");
const fx_uncomp_chunk = @embedFile("fixtures/uncomp_chunk.xz");
const fx_uncomp_chunk_raw = @embedFile("fixtures/uncomp_chunk.bin");
const fx_check_none = @embedFile("fixtures/check_none.xz");
const fx_empty = @embedFile("fixtures/empty.xz");
const fx_concat = @embedFile("fixtures/concat.xz");
const fx_small_dict_wrap = @embedFile("fixtures/small_dict_wrap.xz");
const fx_small_dict_wrap_raw = @embedFile("fixtures/small_dict_wrap.bin");

var s_dec: xz.Decoder = undefined;
var s_dict: [128 * 1024]u8 = undefined;
var s_out: [512 * 1024]u8 = undefined;
var s_scratch: [192 * 1024]u8 align(16) = undefined;

fn lcgFill(dst: []u8) void {
    var s: u32 = 0x12345678;
    for (dst) |*b| {
        s = s *% 1103515245 +% 12345;
        b.* = @truncate((s >> 16) & 0xFF);
    }
}

/// Stream-decode `data` using explicit chunk sizes `in_chunk` and `out_chunk`
/// to stress every streaming boundary (down to 1 byte at a time).
fn decodeChunked(
    data: []const u8,
    out: []u8,
    dict: []u8,
    cfg: xz.Config,
    in_chunk: usize,
    out_chunk: usize,
) xz.Error!usize {
    try s_dec.initInPlace(dict, cfg);
    var in_pos: usize = 0;
    var out_pos: usize = 0;

    while (true) {
        const in_end = @min(data.len, in_pos + in_chunk);
        const out_end = @min(out.len, out_pos + out_chunk);
        const res = try s_dec.step(data[in_pos..in_end], out[out_pos..out_end]);
        in_pos += res.in_used;
        out_pos += res.out_used;

        if (res.status == .stream_end) {
            if (!cfg.allow_concatenated and in_pos < data.len) return error.TrailingData;
            return out_pos;
        }
        if (res.in_used == 0 and res.out_used == 0) {
            if (in_pos == data.len and cfg.allow_concatenated) {
                try s_dec.finishConcatenated();
                return out_pos;
            }
            if (out_pos == out.len) return error.OutputBufferTooSmall;
            return error.TruncatedInput;
        }
    }
}

test "CRC32 IEEE 802.3 and CRC64 ECMA-182 standard check vectors" {
    const check_str = "123456789";
    try testing.expectEqual(@as(u32, 0xCBF43926), xz.crc.Crc32.hash(check_str));
    try testing.expectEqual(@as(u64, 0x995DC9BBDF1939FA), xz.crc.Crc64.hash(check_str));
    try testing.expectEqual(@as(u32, 0), xz.crc.Crc32.hash(""));
    try testing.expectEqual(@as(u64, 0), xz.crc.Crc64.hash(""));

    // Incremental update equals one-shot hash.
    var c32 = xz.crc.Crc32.init();
    var c64 = xz.crc.Crc64.init();
    for (check_str) |b| {
        c32.updateByte(b);
        c64.update(&.{b});
    }
    try testing.expectEqual(@as(u32, 0xCBF43926), c32.final());
    try testing.expectEqual(@as(u64, 0x995DC9BBDF1939FA), c64.final());
}

test "VLI slice and incremental decoder boundaries" {
    const cases = [_]struct { enc: []const u8, val: u64 }{
        .{ .enc = &.{0x00}, .val = 0 },
        .{ .enc = &.{0x7F}, .val = 127 },
        .{ .enc = &.{ 0x80, 0x01 }, .val = 128 },
        .{ .enc = &.{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F }, .val = xz.vli.max_value },
    };
    for (cases) |c| {
        const r = try xz.vli.decodeSlice(c.enc);
        try testing.expectEqual(c.val, r.value);
        try testing.expectEqual(c.enc.len, r.bytes_read);
        try testing.expectEqual(c.enc.len, xz.vli.encodedSize(c.val));

        var dec = xz.vli.Decoder{};
        for (c.enc, 0..) |b, idx| {
            const st = try dec.feed(b);
            if (idx + 1 == c.enc.len) {
                try testing.expectEqual(xz.vli.Decoder.Step.done, st);
            } else {
                try testing.expectEqual(xz.vli.Decoder.Step.more, st);
            }
        }
        try testing.expectEqual(c.val, dec.value);
    }

    // 9th byte with MSB set must fail.
    const bad9 = [_]u8{ 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80 };
    try testing.expectError(error.InvalidVli, xz.vli.decodeSlice(&bad9));
    try testing.expectError(error.InvalidVli, xz.vli.decodeSlice(&.{}));
}

test "LZMA2 dictionary size property decoding" {
    try testing.expectEqual(@as(u32, 4096), try xz.lzma2.decodeDictSize(0));
    try testing.expectEqual(@as(u32, 6144), try xz.lzma2.decodeDictSize(1));
    try testing.expectEqual(@as(u32, 8192), try xz.lzma2.decodeDictSize(2));
    try testing.expectEqual(@as(u32, 65536), try xz.lzma2.decodeDictSize(8));
    try testing.expectEqual(@as(u32, 8 * 1024 * 1024), try xz.lzma2.decodeDictSize(22));
    try testing.expectEqual(@as(u32, 0xFFFFFFFF), try xz.lzma2.decodeDictSize(40));
    try testing.expectError(error.InvalidDictProp, xz.lzma2.decodeDictSize(41));
    try testing.expectError(error.InvalidDictProp, xz.lzma2.decodeDictSize(255));
}

test "magic probe matches XZ signature only" {
    try testing.expect(xz.magic(unarch_fx.crc32));
    try testing.expect(xz.magic(unarch_fx.crc64_4k));
    try testing.expect(!xz.magic(unarch_fx.crc32[0..5]));
    try testing.expect(!xz.magic("PK\x03\x04\x00\x00"));
    try testing.expect(!xz.magic(""));
}

test "parity: unarch_xz crc64_4k fixture matches LCG payload" {
    const n = try xz.decodeSlice(&s_dec, unarch_fx.crc64_4k, &s_out, &s_dict, .{});
    try testing.expectEqual(@as(usize, 4096), n);
    var expect: [4096]u8 = undefined;
    lcgFill(&expect);
    try testing.expectEqualSlices(u8, &expect, s_out[0..n]);

    // Also verify 1-byte streaming input and 7-byte output chunks.
    const n_stream = try decodeChunked(unarch_fx.crc64_4k, &s_out, &s_dict, .{}, 1, 7);
    try testing.expectEqual(@as(usize, 4096), n_stream);
    try testing.expectEqualSlices(u8, &expect, s_out[0..n_stream]);
}

test "parity: unarch_xz crc32 fixture matches repeated-text payload" {
    const line = "hello xz stream, bounded and fail-closed\n";
    const n = try xz.decodeSlice(&s_dec, unarch_fx.crc32, &s_out, &s_dict, .{});
    try testing.expectEqual(line.len * 8, n);
    for (0..8) |i| {
        try testing.expectEqualSlices(u8, line, s_out[i * line.len .. (i + 1) * line.len]);
    }
}

test "parity: unarch_xz cbt.tar.xz fixture decodes valid USTAR archive" {
    const n = try xz.decodeSlice(&s_dec, unarch_fx.cbt, &s_out, &s_dict, .{});
    try testing.expect(n >= 1024);
    try testing.expectEqualStrings("page2.png", std.mem.sliceTo(s_out[0..100], 0));
    try testing.expectEqualStrings("ustar", std.mem.sliceTo(s_out[257..263], 0));
    try testing.expectEqualStrings("PAGE-TWO", s_out[512..520]);
}

test "parity: unarch_xz sha256 fixture rejected as UnsupportedCheck" {
    try testing.expectError(
        error.UnsupportedCheck,
        xz.decodeSlice(&s_dec, unarch_fx.sha256, &s_out, &s_dict, .{}),
    );
}

test "parity: unarch_xz bigdict (8 MiB) fixture rejected as DictLimitExceeded" {
    try testing.expectError(
        error.DictLimitExceeded,
        xz.decodeSlice(&s_dec, unarch_fx.bigdict, &s_out, &s_dict, .{}),
    );
}

test "parity: unarch_xz bomb_1m fixture killed by default ratio policy" {
    try testing.expectError(
        error.RatioExceeded,
        xz.decodeSlice(&s_dec, unarch_fx.bomb_1m, &s_out, &s_dict, .{}),
    );
}

test "policy: tightened output cap, iteration budget, and external ChargeHook" {
    var cfg = xz.Config{};
    cfg.limits.max_output_bytes = 1024;
    try testing.expectError(
        error.OutputCapExceeded,
        xz.decodeSlice(&s_dec, unarch_fx.crc64_4k, &s_out, &s_dict, cfg),
    );

    cfg = .{};
    cfg.limits.max_iterations = 2;
    try testing.expectError(
        error.IterationBudgetExceeded,
        decodeChunked(unarch_fx.crc64_4k, &s_out, &s_dict, cfg, 512, 512),
    );

    const HookState = struct {
        iters: u32 = 0,
        out_bytes: u64 = 0,
        fn onIter(raw: ?*anyopaque) xz.budget.Breach!void {
            const st: *@This() = @ptrCast(@alignCast(raw.?));
            st.iters += 1;
        }
        fn onOutput(raw: ?*anyopaque, _: u64, delta: u64) xz.budget.Breach!void {
            const st: *@This() = @ptrCast(@alignCast(raw.?));
            st.out_bytes += delta;
        }
    };
    var hst = HookState{};
    cfg = .{
        .hook = .{
            .ctx = &hst,
            .on_iter = HookState.onIter,
            .on_output = HookState.onOutput,
        },
    };
    const n = try decodeChunked(unarch_fx.crc32, &s_out, &s_dict, cfg, 32, 64);
    try testing.expectEqual(@as(u64, n), hst.out_bytes);
    try testing.expect(hst.iters >= 4);

    // Zero limits must be rejected fail-closed.
    var bad_cfg = xz.Config{};
    bad_cfg.limits.max_ratio = 0;
    try testing.expectError(
        error.InvalidLimits,
        xz.decodeSlice(&s_dec, unarch_fx.crc32, &s_out, &s_dict, bad_cfg),
    );
}

test "corpus: ARM BCJ filter (zero and non-zero start offset, 1-byte streaming)" {
    const n1 = try xz.decodeSlice(&s_dec, fx_arm_bcj, &s_out, s_dict[0..4096], .{});
    try testing.expectEqual(fx_arm_bcj_raw.len, n1);
    try testing.expectEqualSlices(u8, fx_arm_bcj_raw, s_out[0..n1]);

    // 1-byte input and 1-byte output stress test on BCJ carryover boundaries.
    const n1s = try decodeChunked(fx_arm_bcj, &s_out, s_dict[0..4096], .{}, 1, 1);
    try testing.expectEqual(fx_arm_bcj_raw.len, n1s);
    try testing.expectEqualSlices(u8, fx_arm_bcj_raw, s_out[0..n1s]);

    // Non-zero start_offset (256).
    const n2 = try decodeChunked(fx_arm_bcj_off, &s_out, s_dict[0..4096], .{}, 13, 5);
    try testing.expectEqual(fx_arm_bcj_raw.len, n2);
    try testing.expectEqualSlices(u8, fx_arm_bcj_raw, s_out[0..n2]);

    // Disabling BCJ via config rejects BCJ blocks cleanly.
    try testing.expectError(
        error.UnsupportedOptions,
        xz.decodeSlice(&s_dec, fx_arm_bcj, &s_out, s_dict[0..4096], .{ .allow_bcj = false }),
    );
}

test "corpus: ARM-Thumb BCJ filter (zero and non-zero start offset, 1-byte streaming)" {
    const n1 = try xz.decodeSlice(&s_dec, fx_thumb_bcj, &s_out, s_dict[0..4096], .{});
    try testing.expectEqual(fx_thumb_bcj_raw.len, n1);
    try testing.expectEqualSlices(u8, fx_thumb_bcj_raw, s_out[0..n1]);

    // 1-byte input and 1-byte output stress test on Thumb-2 2-byte/4-byte carryover.
    const n1s = try decodeChunked(fx_thumb_bcj, &s_out, s_dict[0..4096], .{}, 1, 1);
    try testing.expectEqual(fx_thumb_bcj_raw.len, n1s);
    try testing.expectEqualSlices(u8, fx_thumb_bcj_raw, s_out[0..n1s]);

    // Non-zero start_offset (258).
    const n2 = try decodeChunked(fx_thumb_bcj_off, &s_out, s_dict[0..4096], .{}, 11, 3);
    try testing.expectEqual(fx_thumb_bcj_raw.len, n2);
    try testing.expectEqualSlices(u8, fx_thumb_bcj_raw, s_out[0..n2]);
}

test "corpus: multi-block stream, uncompressed LZMA2 chunks, and 4 KiB ring dict wrap" {
    const nm = try decodeChunked(fx_multi_block, &s_out, &s_dict, .{}, 17, 29);
    try testing.expectEqual(fx_multi_block_raw.len, nm);
    try testing.expectEqualSlices(u8, fx_multi_block_raw, s_out[0..nm]);

    const nu = try decodeChunked(fx_uncomp_chunk, &s_out, s_dict[0..4096], .{}, 37, 41);
    try testing.expectEqual(fx_uncomp_chunk_raw.len, nu);
    try testing.expectEqualSlices(u8, fx_uncomp_chunk_raw, s_out[0..nu]);

    const nw = try decodeChunked(fx_small_dict_wrap, &s_out, s_dict[0..4096], .{}, 23, 53);
    try testing.expectEqual(fx_small_dict_wrap_raw.len, nw);
    try testing.expectEqualSlices(u8, fx_small_dict_wrap_raw, s_out[0..nw]);
}

test "corpus: empty stream, CHECK_NONE policy, and concatenated streams" {
    const ne = try xz.decodeSlice(&s_dec, fx_empty, &s_out, s_dict[0..4096], .{});
    try testing.expectEqual(@as(usize, 0), ne);

    const nn = try xz.decodeSlice(&s_dec, fx_check_none, &s_out, s_dict[0..4096], .{ .allow_check_none = true });
    try testing.expect(nn > 0);
    try testing.expectError(
        error.UnsupportedCheck,
        xz.decodeSlice(&s_dec, fx_check_none, &s_out, s_dict[0..4096], .{ .allow_check_none = false }),
    );

    // Concatenated stream rejected in single-stream mode, accepted when enabled.
    try testing.expectError(
        error.TrailingData,
        xz.decodeSlice(&s_dec, fx_concat, &s_out, &s_dict, .{ .allow_concatenated = false }),
    );
    const nc = try decodeChunked(fx_concat, &s_out, &s_dict, .{ .allow_concatenated = true }, 19, 31);
    const line = "hello xz stream, bounded and fail-closed\n";
    try testing.expectEqual(line.len * 16, nc);
}

test "LZMA2 all chunk reset modes: dict reset, uncompressed no-reset, state reset, props reset" {
    // Construct a minimal valid XZ stream with Check=CRC32 containing a single block
    // whose LZMA2 payload exercises:
    //   1) 0x01 uncompressed chunk with dict reset ("ABCD")
    //   2) 0x02 uncompressed chunk without dict reset ("EFGH")
    //   3) 0x00 end-of-payload marker
    var stream_buf: [128]u8 = undefined;
    var p: usize = 0;

    // Stream Header (12 bytes): magic + flags(0x00, 0x01 CRC32) + CRC32
    @memcpy(stream_buf[p .. p + 6], &xz.stream.stream_magic);
    p += 6;
    stream_buf[p] = 0x00;
    stream_buf[p + 1] = 0x01;
    std.mem.writeInt(u32, stream_buf[p + 2 .. p + 6][0..4], xz.crc.Crc32.hash(stream_buf[p .. p + 2]), .little);
    p += 6;

    // Block Header (12 bytes): size_enc=2 -> 12 bytes, flags=0xC0 (comp+uncomp, 1 filter)
    // Wait: let's compute exact block header with 1 filter (LZMA2 dict_prop=0 -> 4 KiB).
    const payload = [_]u8{
        0x01, 0x00, 0x03, 'A', 'B', 'C', 'D', // uncompressed + dict reset, len=4
        0x02, 0x00, 0x03, 'E', 'F', 'G', 'H', // uncompressed no dict reset, len=4
        0x00, // end of LZMA2
    };
    stream_buf[p] = 0x02; // (2 + 1) * 4 = 12 bytes
    stream_buf[p + 1] = 0xC0; // has comp + has uncomp, 1 filter
    stream_buf[p + 2] = payload.len; // comp_size VLI = 15
    stream_buf[p + 3] = 8; // uncomp_size VLI = 8
    stream_buf[p + 4] = 0x21; // filter ID = LZMA2
    stream_buf[p + 5] = 0x01; // props size = 1
    stream_buf[p + 6] = 0x00; // dict prop = 0 (4 KiB)
    stream_buf[p + 7] = 0x00; // header padding
    std.mem.writeInt(u32, stream_buf[p + 8 .. p + 12][0..4], xz.crc.Crc32.hash(stream_buf[p .. p + 8]), .little);
    p += 12;

    // Compressed payload (15 bytes) + 1 byte block padding (15 -> 16)
    @memcpy(stream_buf[p .. p + payload.len], &payload);
    p += payload.len;
    stream_buf[p] = 0x00;
    p += 1;

    // Block Check: CRC32("ABCDEFGH")
    std.mem.writeInt(u32, stream_buf[p .. p + 4][0..4], xz.crc.Crc32.hash("ABCDEFGH"), .little);
    p += 4;

    // Index: indicator(0x00), records(1), unpadded(12+15+4=31), uncomp(8), pad(0,0,0) -> 8 bytes + CRC32 = 12 bytes
    const idx_start = p;
    stream_buf[p] = 0x00;
    stream_buf[p + 1] = 0x01;
    stream_buf[p + 2] = 12 + payload.len + 4;
    stream_buf[p + 3] = 8;
    stream_buf[p + 4] = 0x00;
    stream_buf[p + 5] = 0x00;
    stream_buf[p + 6] = 0x00;
    stream_buf[p + 7] = 0x00; // wait: 4 bytes so far (0..3), 4 is already 4-byte aligned!
    p += 4;
    std.mem.writeInt(u32, stream_buf[p .. p + 4][0..4], xz.crc.Crc32.hash(stream_buf[idx_start..p]), .little);
    p += 4;
    const idx_len = p - idx_start; // 8 bytes -> backward_size_raw = (8/4) - 1 = 1

    // Stream Footer (12 bytes)
    var footer_body: [6]u8 = undefined;
    std.mem.writeInt(u32, footer_body[0..4], @intCast((idx_len / 4) - 1), .little);
    footer_body[4] = 0x00;
    footer_body[5] = 0x01;
    std.mem.writeInt(u32, stream_buf[p .. p + 4][0..4], xz.crc.Crc32.hash(&footer_body), .little);
    @memcpy(stream_buf[p + 4 .. p + 10], &footer_body);
    stream_buf[p + 10] = 'Y';
    stream_buf[p + 11] = 'Z';
    p += 12;

    const n = try decodeChunked(stream_buf[0..p], &s_out, s_dict[0..4096], .{}, 1, 1);
    try testing.expectEqual(@as(usize, 8), n);
    try testing.expectEqualStrings("ABCDEFGH", s_out[0..n]);

    // Corrupting the first control byte from 0x01 to 0x02 (missing dict reset) must fail.
    var bad = stream_buf;
    bad[12 + 12] = 0x02;
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, bad[0..p], &s_out, s_dict[0..4096], .{}));
}

test "hostile mutations: magic, header CRC, payload flip, truncation, trailing bytes, undersized out" {
    var mut: [4200]u8 = undefined;
    const src = unarch_fx.crc64_4k;

    // 1. Non-XZ magic
    const junk = "NOT_XZ_STREAM_AT_ALL_0123456789";
    try testing.expectError(error.InvalidMagic, xz.decodeSlice(&s_dec, junk, &s_out, &s_dict, .{}));

    // 2. Corrupted mid-stream byte caught by LZMA2 or CRC64
    @memcpy(mut[0..src.len], src);
    mut[src.len / 2] ^= 0xFF;
    const res_corrupt = xz.decodeSlice(&s_dec, mut[0..src.len], &s_out, &s_dict, .{});
    try testing.expect(res_corrupt == error.DataError or res_corrupt == error.CheckFailed);

    // 3. Corrupted block CRC64 check byte caught specifically as CheckFailed
    @memcpy(mut[0..src.len], src);
    // Stream footer (12) + index (12) = 24 bytes from end; CRC64 sits right before index.
    mut[src.len - 25] ^= 0x01;
    try testing.expectError(error.CheckFailed, xz.decodeSlice(&s_dec, mut[0..src.len], &s_out, &s_dict, .{}));

    // 4. Truncated stream
    try testing.expectError(error.TruncatedInput, xz.decodeSlice(&s_dec, src[0 .. src.len - 8], &s_out, &s_dict, .{}));

    // 5. Trailing garbage after footer
    @memcpy(mut[0..src.len], src);
    @memset(mut[src.len .. src.len + 4], 0xA5);
    try testing.expectError(error.TrailingData, xz.decodeSlice(&s_dec, mut[0 .. src.len + 4], &s_out, &s_dict, .{}));

    // 6. Undersized output buffer
    try testing.expectError(error.OutputBufferTooSmall, xz.decodeSlice(&s_dec, src, s_out[0..1024], &s_dict, .{}));

    // 7. Undersized dictionary buffer (< 4096)
    try testing.expectError(error.InvalidDictBuffer, xz.decodeSlice(&s_dec, src, &s_out, s_dict[0..2048], .{}));
}

test "C ABI: magic, stream begin/run/end, unwrap, and over-reporting reader clamp" {
    try testing.expect(c_abi.zig_xz_magic(unarch_fx.crc32.ptr, unarch_fx.crc32.len));
    try testing.expect(!c_abi.zig_xz_magic(null, 6));
    try testing.expect(c_abi.zig_xz_decoder_size() <= xz.k_state_reserve);
    try testing.expect(c_abi.zig_xz_decoder_align() <= 16);

    const Mem = struct {
        data: []const u8,
        lie: usize = 0,
        fn read(raw: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
            const m: *@This() = @ptrCast(@alignCast(raw.?));
            if (offset >= m.data.len) return 0;
            const off: usize = @intCast(offset);
            const n = @min(m.data.len - off, len);
            const dst: [*]u8 = @ptrCast(buf.?);
            @memcpy(dst[0..n], m.data[off .. off + n]);
            return n + m.lie;
        }
    };

    var mem = Mem{ .data = unarch_fx.crc64_4k, .lie = 7 };
    var out_len: usize = 0;
    const rc = c_abi.zig_xz_unwrap(
        Mem.read,
        &mem,
        unarch_fx.crc64_4k.len,
        &s_out,
        s_out.len,
        &s_scratch,
        s_scratch.len,
        null,
        &out_len,
    );
    try testing.expectEqual(@intFromEnum(c_abi.ZigXzErr.ok), rc);
    try testing.expectEqual(@as(usize, 4096), out_len);

    var expect: [4096]u8 = undefined;
    lcgFill(&expect);
    try testing.expectEqualSlices(u8, &expect, s_out[0..out_len]);

    // Streaming C ABI begin/run/end guards.
    var xs = c_abi.ZigXzStream{};
    try testing.expectEqual(
        @intFromEnum(c_abi.ZigXzErr.null_ptr),
        c_abi.zig_xz_stream_begin(null, &s_scratch, s_scratch.len, null),
    );
    try testing.expectEqual(
        @intFromEnum(c_abi.ZigXzErr.invalid_size),
        c_abi.zig_xz_stream_begin(&xs, &s_scratch, 1024, null),
    );
    try testing.expectEqual(
        @intFromEnum(c_abi.ZigXzErr.ok),
        c_abi.zig_xz_stream_begin(&xs, &s_scratch, s_scratch.len, null),
    );
    var iu: usize = 0;
    var ou: usize = 0;
    var ended = false;
    try testing.expectEqual(
        @intFromEnum(c_abi.ZigXzErr.ok),
        c_abi.zig_xz_stream_run(&xs, unarch_fx.crc32.ptr, unarch_fx.crc32.len, &iu, &s_out, s_out.len, &ou, &ended),
    );
    try testing.expect(ended);
    try testing.expectEqual(unarch_fx.crc32.len, iu);
    c_abi.zig_xz_stream_end(&xs);
}

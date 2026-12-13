//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Comprehensive unit, parity, BCJ, corpus, budget, and C ABI tests for
//! `zig_xz`. Includes exact parity checks against all committed `unarch_xz`
//! fixtures and xz(1)/liblzma-generated ARM/Thumb BCJ, multi-block, wrap,
//! LZMA property-boundary, and uncompressed-chunk corpus fixtures.

const std = @import("std");
const testing = std.testing;
const xz = @import("zig_xz");
const c_abi = @import("zig_xz_c_abi");
const unarch_fx = @import("unarch_fixtures");

// Embedded corpus fixtures generated with xz(1) 5.4.5 / Python lzma.
const fx_arm_bcj = @embedFile("fixtures/arm_bcj.xz");
const fx_arm_bcj_off = @embedFile("fixtures/arm_bcj_off.xz");
const fx_thumb_bcj = @embedFile("fixtures/thumb_bcj.xz");
const fx_thumb_bcj_off = @embedFile("fixtures/thumb_bcj_off.xz");
const fx_bcj_chain = @embedFile("fixtures/bcj_chain.xz");
const fx_multi_block = @embedFile("fixtures/multi_block.xz");
const fx_uncomp_chunk = @embedFile("fixtures/uncomp_chunk.xz");
const fx_check_none = @embedFile("fixtures/check_none.xz");
const fx_empty = @embedFile("fixtures/empty.xz");
const fx_concat = @embedFile("fixtures/concat.xz");
const fx_small_dict_wrap = @embedFile("fixtures/small_dict_wrap.xz");
const fx_lc0_lp4_pb4 = @embedFile("fixtures/lc0_lp4_pb4.xz");
const fx_lc4_lp0_pb0 = @embedFile("fixtures/lc4_lp0_pb0.xz");

var s_dec: xz.Decoder = undefined;
var s_dict: [128 * 1024]u8 = undefined;
var s_out: [512 * 1024]u8 = undefined;
var s_expect: [32 * 1024]u8 = undefined;
var s_scratch: [192 * 1024]u8 align(16) = undefined;

fn lcgFill(dst: []u8, seed: u32) void {
    var s: u32 = seed;
    for (dst) |*b| {
        s = s *% 1103515245 +% 12345;
        b.* = @truncate((s >> 16) & 0xFF);
    }
}

fn buildArmRaw(dst: []u8) void {
    lcgFill(dst, 0xA001);
    var i: usize = 0;
    while (i + 4 < dst.len) : (i += 8) {
        dst[i + 3] = 0xEB;
        dst[i + 2] = @truncate((i >> 8) & 0x0F);
        dst[i + 1] = @truncate((i * 3) & 0xFF);
        dst[i + 0] = @truncate((i * 7) & 0xFF);
    }
}

fn buildThumbRaw(dst: []u8) void {
    lcgFill(dst, 0xB002);
    var i: usize = 0;
    while (i + 6 < dst.len) : (i += 10) {
        dst[i + 0] = @truncate((i * 5) & 0xFF);
        dst[i + 1] = 0xF0 | @as(u8, @truncate((i >> 4) & 0x07));
        dst[i + 2] = @truncate((i * 11) & 0xFF);
        dst[i + 3] = 0xF8 | @as(u8, @truncate((i >> 2) & 0x07));
        if (i + 8 <= dst.len) {
            dst[i + 5] = 0xF1;
            dst[i + 7] = 0x20;
        }
    }
}

fn buildChainRaw(dst: []u8) void {
    lcgFill(dst, 0xA0B0);
    var i: usize = 0;
    while (i + 8 < dst.len) : (i += 12) {
        dst[i + 3] = 0xEB;
        dst[i + 5] = 0xF1;
        dst[i + 7] = 0xF9;
    }
}

fn buildMultiBlockRaw(dst: []u8) usize {
    const p1 = "Block one payload repeated! ";
    const p3 = "Final block three payload.\n";
    var pos: usize = 0;
    for (0..64) |_| {
        @memcpy(dst[pos .. pos + p1.len], p1);
        pos += p1.len;
    }
    lcgFill(dst[pos .. pos + 1337], 0xC003);
    pos += 1337;
    for (0..40) |_| {
        @memcpy(dst[pos .. pos + p3.len], p3);
        pos += p3.len;
    }
    return pos;
}

fn buildWrapRaw(dst: []u8) usize {
    const hex = "0123456789abcdef";
    var lcg_part: [1024]u8 = undefined;
    lcgFill(&lcg_part, 0xE005);
    var pos: usize = 0;
    for (0..16) |_| {
        for (0..16) |_| {
            @memcpy(dst[pos .. pos + hex.len], hex);
            pos += hex.len;
        }
        @memcpy(dst[pos .. pos + lcg_part.len], &lcg_part);
        pos += lcg_part.len;
    }
    return pos;
}

fn buildPropsRaw(dst: []u8) usize {
    const line = "LZMA2-props-edge-test-0123456789\n";
    var pos: usize = 0;
    for (0..32) |_| {
        @memcpy(dst[pos .. pos + line.len], line);
        pos += line.len;
    }
    lcgFill(dst[pos .. pos + 1024], 0xF006);
    pos += 1024;
    return pos;
}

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
    lcgFill(s_expect[0..4096], 0x12345678);
    try testing.expectEqualSlices(u8, s_expect[0..4096], s_out[0..n]);

    const n_stream = try decodeChunked(unarch_fx.crc64_4k, &s_out, &s_dict, .{}, 1, 7);
    try testing.expectEqual(@as(usize, 4096), n_stream);
    try testing.expectEqualSlices(u8, s_expect[0..4096], s_out[0..n_stream]);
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

    var bad_cfg = xz.Config{};
    bad_cfg.limits.max_ratio = 0;
    try testing.expectError(
        error.InvalidLimits,
        xz.decodeSlice(&s_dec, unarch_fx.crc32, &s_out, &s_dict, bad_cfg),
    );
}

test "corpus: ARM BCJ filter (zero and non-zero start offset, 1-byte streaming)" {
    buildArmRaw(s_expect[0..4099]);
    const n1 = try xz.decodeSlice(&s_dec, fx_arm_bcj, &s_out, s_dict[0..4096], .{});
    try testing.expectEqual(@as(usize, 4099), n1);
    try testing.expectEqualSlices(u8, s_expect[0..4099], s_out[0..n1]);

    const n1s = try decodeChunked(fx_arm_bcj, &s_out, s_dict[0..4096], .{}, 1, 1);
    try testing.expectEqual(@as(usize, 4099), n1s);
    try testing.expectEqualSlices(u8, s_expect[0..4099], s_out[0..n1s]);

    const n2 = try decodeChunked(fx_arm_bcj_off, &s_out, s_dict[0..4096], .{}, 13, 5);
    try testing.expectEqual(@as(usize, 4099), n2);
    try testing.expectEqualSlices(u8, s_expect[0..4099], s_out[0..n2]);

    try testing.expectError(
        error.UnsupportedOptions,
        xz.decodeSlice(&s_dec, fx_arm_bcj, &s_out, s_dict[0..4096], .{ .allow_bcj = false }),
    );
}

test "corpus: ARM-Thumb BCJ filter (zero and non-zero start offset, 1-byte streaming)" {
    buildThumbRaw(s_expect[0..4101]);
    const n1 = try xz.decodeSlice(&s_dec, fx_thumb_bcj, &s_out, s_dict[0..4096], .{});
    try testing.expectEqual(@as(usize, 4101), n1);
    try testing.expectEqualSlices(u8, s_expect[0..4101], s_out[0..n1]);

    const n1s = try decodeChunked(fx_thumb_bcj, &s_out, s_dict[0..4096], .{}, 1, 1);
    try testing.expectEqual(@as(usize, 4101), n1s);
    try testing.expectEqualSlices(u8, s_expect[0..4101], s_out[0..n1s]);

    const n2 = try decodeChunked(fx_thumb_bcj_off, &s_out, s_dict[0..4096], .{}, 11, 3);
    try testing.expectEqual(@as(usize, 4101), n2);
    try testing.expectEqualSlices(u8, s_expect[0..4101], s_out[0..n2]);
}

test "corpus: chained ARM + ARM-Thumb + LZMA2 filters (1-byte streaming)" {
    buildChainRaw(s_expect[0..2051]);
    const n = try decodeChunked(fx_bcj_chain, &s_out, s_dict[0..4096], .{}, 1, 1);
    try testing.expectEqual(@as(usize, 2051), n);
    try testing.expectEqualSlices(u8, s_expect[0..2051], s_out[0..n]);
}

test "corpus: extreme LZMA properties (lc=0,lp=4,pb=4 and lc=4,lp=0,pb=0)" {
    const exp_len = buildPropsRaw(&s_expect);
    const n1 = try decodeChunked(fx_lc0_lp4_pb4, &s_out, s_dict[0..4096], .{}, 17, 19);
    try testing.expectEqual(exp_len, n1);
    try testing.expectEqualSlices(u8, s_expect[0..exp_len], s_out[0..n1]);

    const n2 = try decodeChunked(fx_lc4_lp0_pb0, &s_out, s_dict[0..4096], .{}, 13, 23);
    try testing.expectEqual(exp_len, n2);
    try testing.expectEqualSlices(u8, s_expect[0..exp_len], s_out[0..n2]);
}

test "corpus: multi-block stream, uncompressed LZMA2 chunks, and 4 KiB ring dict wrap" {
    const mb_len = buildMultiBlockRaw(&s_expect);
    const nm = try decodeChunked(fx_multi_block, &s_out, &s_dict, .{}, 17, 29);
    try testing.expectEqual(mb_len, nm);
    try testing.expectEqualSlices(u8, s_expect[0..mb_len], s_out[0..nm]);

    lcgFill(s_expect[0..6000], 0xD004);
    const nu = try decodeChunked(fx_uncomp_chunk, &s_out, s_dict[0..4096], .{}, 37, 41);
    try testing.expectEqual(@as(usize, 6000), nu);
    try testing.expectEqualSlices(u8, s_expect[0..6000], s_out[0..nu]);

    const wrap_len = buildWrapRaw(&s_expect);
    const nw = try decodeChunked(fx_small_dict_wrap, &s_out, s_dict[0..4096], .{}, 23, 53);
    try testing.expectEqual(wrap_len, nw);
    try testing.expectEqualSlices(u8, s_expect[0..wrap_len], s_out[0..nw]);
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

    try testing.expectError(
        error.TrailingData,
        xz.decodeSlice(&s_dec, fx_concat, &s_out, &s_dict, .{ .allow_concatenated = false }),
    );
    const nc = try decodeChunked(fx_concat, &s_out, &s_dict, .{ .allow_concatenated = true }, 19, 31);
    const line = "hello xz stream, bounded and fail-closed\n";
    try testing.expectEqual(line.len * 16, nc);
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
    try testing.expectEqual(@backingInt(c_abi.ZigXzErr.ok), rc);
    try testing.expectEqual(@as(usize, 4096), out_len);

    lcgFill(s_expect[0..4096], 0x12345678);
    try testing.expectEqualSlices(u8, s_expect[0..4096], s_out[0..out_len]);

    var xs = c_abi.ZigXzStream{};
    try testing.expectEqual(
        @backingInt(c_abi.ZigXzErr.null_ptr),
        c_abi.zig_xz_stream_begin(null, &s_scratch, s_scratch.len, null),
    );
    try testing.expectEqual(
        @backingInt(c_abi.ZigXzErr.invalid_size),
        c_abi.zig_xz_stream_begin(&xs, &s_scratch, 1024, null),
    );
    try testing.expectEqual(
        @backingInt(c_abi.ZigXzErr.ok),
        c_abi.zig_xz_stream_begin(&xs, &s_scratch, s_scratch.len, null),
    );
    var iu: usize = 0;
    var ou: usize = 0;
    var ended = false;
    try testing.expectEqual(
        @backingInt(c_abi.ZigXzErr.ok),
        c_abi.zig_xz_stream_run(&xs, unarch_fx.crc32.ptr, unarch_fx.crc32.len, &iu, &s_out, s_out.len, &ou, &ended),
    );
    try testing.expect(ended);
    try testing.expectEqual(unarch_fx.crc32.len, iu);
    c_abi.zig_xz_stream_end(&xs);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig API for the freestanding bounded-memory XZ/LZMA2 decoder.
//! Zero dynamic allocation; caller provides both the decoder state (or scratch
//! buffer) and the dictionary sliding-window buffer.

const std = @import("std");

pub const crc = @import("crc.zig");
pub const vli = @import("vli.zig");
pub const bcj = @import("bcj.zig");
pub const lzma = @import("lzma.zig");
pub const lzma2 = @import("lzma2.zig");
pub const budget = @import("budget.zig");
pub const stream = @import("stream.zig");

pub const Decoder = stream.Decoder;
pub const Config = stream.Config;
pub const CheckType = stream.CheckType;
pub const Error = stream.Error;
pub const StepResult = stream.StepResult;
pub const StepStatus = stream.StepStatus;
pub const Limits = budget.Limits;
pub const ChargeHook = budget.ChargeHook;
pub const magic = stream.magic;

pub const state_reserve: usize = 64 * 1024;
pub const read_chunk: usize = 512;
pub const out_window: usize = 4096;

comptime {
    if (@sizeOf(Decoder) > 48 * 1024) {
        @compileError("fw_xz.Decoder exceeds 48 KiB state reserve budget");
    }
}

/// Positioned byte-reader callback (matches `unarch_read_fn` semantics).
pub const ReadFn = *const fn (ctx: ?*anyopaque, offset: u64, dst: []u8) usize;

/// Decode a complete XZ stream from a contiguous slice `in` into `out` using
/// caller-supplied `dict_buf` and `dec` state. Rejects trailing bytes when
/// `config.allow_concatenated == false`.
pub fn decodeSlice(
    dec: *Decoder,
    in: []const u8,
    out: []u8,
    dict_buf: []u8,
    config: Config,
) Error!usize {
    try dec.initInPlace(dict_buf, config);

    var in_pos: usize = 0;
    var out_pos: usize = 0;

    while (true) {
        const res = try dec.step(in[in_pos..], out[out_pos..]);
        in_pos += res.in_used;
        out_pos += res.out_used;

        if (res.status == .stream_end) {
            if (!config.allow_concatenated and in_pos < in.len) {
                return error.TrailingData;
            }
            return out_pos;
        }

        if (res.in_used == 0 and res.out_used == 0) {
            if (in_pos == in.len and config.allow_concatenated) {
                try dec.finishConcatenated();
                return out_pos;
            }
            if (out_pos == out.len) {
                return error.OutputBufferTooSmall;
            }
            return error.TruncatedInput;
        }
    }
}

/// Stream-unwrap an XZ stream from a positioned `ReadFn` backing of `size`
/// bytes into `out` using fixed 512-byte input refills and 4096-byte output
/// windows (matching `unarch_xz_unwrap` semantics and budget charging).
pub fn unwrap(
    dec: *Decoder,
    read_fn: ReadFn,
    ctx: ?*anyopaque,
    size: u64,
    out: []u8,
    dict_buf: []u8,
    config: Config,
) Error!usize {
    if (size == 0 or out.len == 0) return error.TruncatedInput;
    try dec.initInPlace(dict_buf, config);

    var in_off: u64 = 0;
    var out_pos: usize = 0;
    var chunk: [read_chunk]u8 = undefined;

    while (true) {
        const remain = size - in_off;
        var want: usize = @intCast(@min(remain, @as(u64, read_chunk)));
        if (want > 0) {
            var got = read_fn(ctx, in_off, chunk[0..want]);
            if (got > want) got = want; // clamp hostile over-reporting reader
            if (got == 0) return error.TruncatedInput;
            want = got;
        }

        const space = out.len - out_pos;
        const owin = @min(space, out_window);
        const res = try dec.step(chunk[0..want], out[out_pos .. out_pos + owin]);
        in_off += res.in_used;
        out_pos += res.out_used;

        if (res.status == .stream_end) {
            if (!config.allow_concatenated and in_off < size) {
                return error.TrailingData;
            }
            return out_pos;
        }

        if (res.in_used == 0 and res.out_used == 0) {
            if (in_off == size and config.allow_concatenated) {
                try dec.finishConcatenated();
                return out_pos;
            }
            if (out_pos == out.len) {
                return error.OutputBufferTooSmall;
            }
            return error.TruncatedInput;
        }
    }
}

test {
    _ = crc;
    _ = vli;
    _ = bcj;
    _ = lzma;
    _ = lzma2;
    _ = budget;
    _ = stream;
}

const testing = std.testing;
const xz = @This();
const unarch_fx = @import("unarch_fixtures");
const fx_arm_bcj = @embedFile("fx_arm_bcj");
const fx_arm_bcj_off = @embedFile("fx_arm_bcj_off");
const fx_thumb_bcj = @embedFile("fx_thumb_bcj");
const fx_thumb_bcj_off = @embedFile("fx_thumb_bcj_off");
const fx_bcj_chain = @embedFile("fx_bcj_chain");
const fx_multi_block = @embedFile("fx_multi_block");
const fx_uncomp_chunk = @embedFile("fx_uncomp_chunk");
const fx_check_none = @embedFile("fx_check_none");
const fx_empty = @embedFile("fx_empty");
const fx_concat = @embedFile("fx_concat");
const fx_small_dict_wrap = @embedFile("fx_small_dict_wrap");
const fx_lc0_lp4_pb4 = @embedFile("fx_lc0_lp4_pb4");
const fx_lc4_lp0_pb0 = @embedFile("fx_lc4_lp0_pb0");

// ---- Inlined from tests/fw_xz.zig ----

// Embedded corpus fixtures generated with xz(1) 5.4.5 / Python lzma.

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

// ---- Inlined from tests/fw_xz_edge.zig ----

var edge_s_dec: xz.Decoder = undefined;
var edge_s_dict: [128 * 1024]u8 = undefined;
var edge_s_out: [16 * 1024]u8 = undefined;

/// Helper to build a single-block XZ stream with Check=CRC32 from raw header
/// body (excluding size byte and trailing CRC32) and raw LZMA2 payload.
fn buildSingleBlockXz(
    dst: []u8,
    block_flags: u8,
    block_mid: []const u8,
    payload: []const u8,
    plain_for_crc: []const u8,
    uncomp_in_index: u64,
) usize {
    var p: usize = 0;
    // Stream Header
    @memcpy(dst[p .. p + 6], &xz.stream.stream_magic);
    p += 6;
    dst[p] = 0x00;
    dst[p + 1] = 0x01; // CRC32
    std.mem.writeInt(u32, dst[p + 2 .. p + 6][0..4], xz.crc.Crc32.hash(dst[p .. p + 2]), .little);
    p += 6;

    // Block Header
    const bh_start = p;
    const raw_bh = 2 + block_mid.len + 4;
    const bh_len = (raw_bh + 3) & ~@as(usize, 3);
    dst[p] = @intCast((bh_len / 4) - 1);
    dst[p + 1] = block_flags;
    @memcpy(dst[p + 2 .. p + 2 + block_mid.len], block_mid);
    @memset(dst[p + 2 + block_mid.len .. p + bh_len - 4], 0x00);
    std.mem.writeInt(u32, dst[p + bh_len - 4 .. p + bh_len][0..4], xz.crc.Crc32.hash(dst[bh_start .. bh_start + bh_len - 4]), .little);
    p += bh_len;

    // Payload + block padding
    @memcpy(dst[p .. p + payload.len], payload);
    p += payload.len;
    const bpad = (4 - (payload.len & 3)) & 3;
    @memset(dst[p .. p + bpad], 0x00);
    p += bpad;

    // Block Check (CRC32)
    std.mem.writeInt(u32, dst[p .. p + 4][0..4], xz.crc.Crc32.hash(plain_for_crc), .little);
    p += 4;

    // Index
    const idx_start = p;
    dst[p] = 0x00;
    p += 1;
    dst[p] = 0x01; // 1 record
    p += 1;
    const unpadded = bh_len + payload.len + 4;
    p += encodeVli(dst[p..], unpadded);
    p += encodeVli(dst[p..], uncomp_in_index);
    const ipad = (4 - ((p - idx_start) & 3)) & 3;
    @memset(dst[p .. p + ipad], 0x00);
    p += ipad;
    std.mem.writeInt(u32, dst[p .. p + 4][0..4], xz.crc.Crc32.hash(dst[idx_start..p]), .little);
    p += 4;
    const idx_len = p - idx_start;

    // Stream Footer
    var fb: [6]u8 = undefined;
    std.mem.writeInt(u32, fb[0..4], @intCast((idx_len / 4) - 1), .little);
    fb[4] = 0x00;
    fb[5] = 0x01;
    std.mem.writeInt(u32, dst[p .. p + 4][0..4], xz.crc.Crc32.hash(&fb), .little);
    @memcpy(dst[p + 4 .. p + 10], &fb);
    dst[p + 10] = 'Y';
    dst[p + 11] = 'Z';
    p += 12;
    return p;
}

fn encodeVli(dst: []u8, val_in: u64) usize {
    var v = val_in;
    var i: usize = 0;
    while (v >= 0x80) : (i += 1) {
        dst[i] = @as(u8, @truncate(v)) | 0x80;
        v >>= 7;
    }
    dst[i] = @truncate(v);
    return i + 1;
}

test "LZMA2 uncompressed dict-reset (0x01), continuation (0x02), and invalid transitions" {
    var buf: [256]u8 = undefined;
    const mid = [_]u8{ 0x21, 0x01, 0x00 }; // LZMA2, dict=4 KiB

    // Valid: 0x01 ("ABCD") -> 0x02 ("EFGH") -> 0x00
    const good_payload = [_]u8{
        0x01, 0x00, 0x03, 'A', 'B', 'C', 'D',
        0x02, 0x00, 0x03, 'E', 'F', 'G', 'H',
        0x00,
    };
    const len = buildSingleBlockXz(&buf, 0x00, &mid, &good_payload, "ABCDEFGH", 8);
    const n = try xz.decodeSlice(&edge_s_dec, buf[0..len], &edge_s_out, edge_s_dict[0..4096], .{});
    try testing.expectEqualStrings("ABCDEFGH", edge_s_out[0..n]);

    // Invalid: 0x02 without prior dict reset
    const no_dict = [_]u8{ 0x02, 0x00, 0x01, 'A', 'B', 0x00 };
    const l2 = buildSingleBlockXz(&buf, 0x00, &mid, &no_dict, "AB", 2);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, buf[0..l2], &edge_s_out, edge_s_dict[0..4096], .{}));

    // Invalid: reserved LZMA2 control byte 0x03
    const bad_ctrl = [_]u8{ 0x03, 0x00 };
    const l3 = buildSingleBlockXz(&buf, 0x00, &mid, &bad_ctrl, "", 0);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, buf[0..l3], &edge_s_out, edge_s_dict[0..4096], .{}));

    // Invalid: compressed chunk with comp_size < 5 (header says comp_size = 4)
    const short_rc = [_]u8{ 0xE0, 0x00, 0x00, 0x00, 0x03, 0x5D, 0x00, 0x00, 0x00, 0x00, 0x00 };
    const l4 = buildSingleBlockXz(&buf, 0x00, &mid, &short_rc, "A", 1);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, buf[0..l4], &edge_s_out, edge_s_dict[0..4096], .{}));

    // Invalid: non-zero range-coder init byte 0
    const bad_rc0 = [_]u8{ 0xE0, 0x00, 0x00, 0x00, 0x04, 0x5D, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00 };
    const l5 = buildSingleBlockXz(&buf, 0x00, &mid, &bad_rc0, "A", 1);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, buf[0..l5], &edge_s_out, edge_s_dict[0..4096], .{}));

    // Invalid: LZMA props with lc + lp > 4 (e.g. lc=5, lp=0 -> byte = 5)
    const bad_props = [_]u8{ 0xE0, 0x00, 0x00, 0x00, 0x04, 0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
    const l6 = buildSingleBlockXz(&buf, 0x00, &mid, &bad_props, "A", 1);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, buf[0..l6], &edge_s_out, edge_s_dict[0..4096], .{}));
}

test "LZMA2 0x01 dict reset invalidates props (rejects mode 0 and mode 1, allows mode 2)" {
    // Grab the first valid LZMA2 mode-3 chunk from unarch_fx.crc32 (starts after 12B stream hdr + block hdr).
    const src = unarch_fx.crc32;
    const bh_len: usize = (@as(usize, src[12]) + 1) * 4;
    const off = 12 + bh_len;
    try testing.expect((src[off] & 0xE0) == 0xE0); // mode 3
    const comp_len = ((@as(usize, src[off + 3]) << 8) | src[off + 4]) + 1;
    const c1 = src[off .. off + 6 + comp_len]; // ctrl(1) + uncomp(2) + comp(2) + props(1) + comp_data

    var payload: [256]u8 = undefined;
    var xz_buf: [512]u8 = undefined;
    const mid = [_]u8{ 0x21, 0x01, 0x00 };

    // Build: c1 (mode 3) + 0x01 dict reset ('B') + mode 0 (must fail!)
    var p: usize = 0;
    @memcpy(payload[p .. p + c1.len], c1);
    p += c1.len;
    @memcpy(payload[p .. p + 4], &[_]u8{ 0x01, 0x00, 0x00, 'B' });
    p += 4;
    payload[p] = 0x80 | (c1[0] & 0x1F); // mode 0
    @memcpy(payload[p + 1 .. p + 5], c1[1..5]);
    @memcpy(payload[p + 5 .. p + 5 + comp_len], c1[6 .. 6 + comp_len]);
    p += 5 + comp_len;
    payload[p] = 0x00;
    p += 1;

    const l_m0 = buildSingleBlockXz(&xz_buf, 0x00, &mid, payload[0..p], "", 0);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, xz_buf[0..l_m0], &edge_s_out, &edge_s_dict, .{}));

    // Same with mode 1 (0xA0): must also fail after 0x01!
    payload[c1.len + 4] = 0xA0 | (c1[0] & 0x1F);
    const l_m1 = buildSingleBlockXz(&xz_buf, 0x00, &mid, payload[0..p], "", 0);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, xz_buf[0..l_m1], &edge_s_out, &edge_s_dict, .{}));

    // Now build with mode 2 (0xC0 + props byte): must SUCCEED!
    const line = "hello xz stream, bounded and fail-closed\n";
    var expected: [line.len * 16 + 1]u8 = undefined;
    for (0..8) |i| @memcpy(expected[i * line.len .. (i + 1) * line.len], line);
    expected[line.len * 8] = 'B';
    for (0..8) |i| @memcpy(expected[line.len * 8 + 1 + i * line.len .. line.len * 8 + 1 + (i + 1) * line.len], line);

    p = 0;
    @memcpy(payload[p .. p + c1.len], c1);
    p += c1.len;
    @memcpy(payload[p .. p + 4], &[_]u8{ 0x01, 0x00, 0x00, 'B' });
    p += 4;
    payload[p] = 0xC0 | (c1[0] & 0x1F); // mode 2 (props + state reset, keeps dict from 0x01)
    @memcpy(payload[p + 1 .. p + c1.len], c1[1..]);
    p += c1.len;
    payload[p] = 0x00;
    p += 1;

    const l_m2 = buildSingleBlockXz(&xz_buf, 0x00, &mid, payload[0..p], &expected, expected.len);
    const got = try xz.decodeSlice(&edge_s_dec, xz_buf[0..l_m2], &edge_s_out, &edge_s_dict, .{});
    try testing.expectEqual(expected.len, got);
    try testing.expectEqualSlices(u8, &expected, edge_s_out[0..got]);
}

test "block header validation: reserved flags, padding, comp/uncomp mismatch, and bad filters" {
    var buf: [256]u8 = undefined;
    const payload = [_]u8{ 0x01, 0x00, 0x01, 'O', 'K', 0x00 };
    const mid = [_]u8{ 0x21, 0x01, 0x00 };

    // 1. Reserved block flag bit 0x04 -> UnsupportedOptions
    const l1 = buildSingleBlockXz(&buf, 0x04, &mid, &payload, "OK", 2);
    try testing.expectError(error.UnsupportedOptions, xz.decodeSlice(&edge_s_dec, buf[0..l1], &edge_s_out, edge_s_dict[0..4096], .{}));

    // 2. Declared compressed_size == 0 -> DataError
    const mid_c0 = [_]u8{ 0x00, 0x21, 0x01, 0x00 };
    const l2 = buildSingleBlockXz(&buf, 0x40, &mid_c0, &payload, "OK", 2);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, buf[0..l2], &edge_s_out, edge_s_dict[0..4096], .{}));

    // 3. Declared compressed_size mismatch (says 5, actual 6) -> DataError
    const mid_cmis = [_]u8{ 0x05, 0x21, 0x01, 0x00 };
    const l3 = buildSingleBlockXz(&buf, 0x40, &mid_cmis, &payload, "OK", 2);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, buf[0..l3], &edge_s_out, edge_s_dict[0..4096], .{}));

    // 4. Declared uncompressed_size mismatch (says 3, actual 2) -> DataError
    const mid_umis = [_]u8{ 0x03, 0x21, 0x01, 0x00 };
    const l4 = buildSingleBlockXz(&buf, 0x80, &mid_umis, &payload, "OK", 2);
    try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, buf[0..l4], &edge_s_out, edge_s_dict[0..4096], .{}));

    // 5. Declared uncompressed_size exceeds max_output_bytes -> fail-fast OutputCapExceeded
    const mid_ubig = [_]u8{ 0x80, 0x10, 0x21, 0x01, 0x00 }; // 2048 bytes
    const l5 = buildSingleBlockXz(&buf, 0x80, &mid_ubig, &payload, "OK", 2);
    var cfg = xz.Config{};
    cfg.limits.max_output_bytes = 512;
    try testing.expectError(error.OutputCapExceeded, xz.decodeSlice(&edge_s_dec, buf[0..l5], &edge_s_out, edge_s_dict[0..4096], cfg));

    // 6. Unsupported filter x86 BCJ (0x04) -> UnsupportedOptions
    const mid_x86 = [_]u8{ 0x04, 0x00, 0x21, 0x01, 0x00 };
    const l6 = buildSingleBlockXz(&buf, 0x01, &mid_x86, &payload, "OK", 2);
    try testing.expectError(error.UnsupportedOptions, xz.decodeSlice(&edge_s_dec, buf[0..l6], &edge_s_out, edge_s_dict[0..4096], .{}));

    // 7. Unaligned ARM BCJ start_offset (1, not multiple of 4) -> UnsupportedOptions
    const mid_arm_bad = [_]u8{ 0x07, 0x04, 0x01, 0x00, 0x00, 0x00, 0x21, 0x01, 0x00 };
    const l7 = buildSingleBlockXz(&buf, 0x01, &mid_arm_bad, &payload, "OK", 2);
    try testing.expectError(error.UnsupportedOptions, xz.decodeSlice(&edge_s_dec, buf[0..l7], &edge_s_out, edge_s_dict[0..4096], .{}));

    // 8. Non-LZMA2 last filter (ARM BCJ alone) -> UnsupportedOptions
    const mid_no_lzma2 = [_]u8{ 0x07, 0x00 };
    const l8 = buildSingleBlockXz(&buf, 0x00, &mid_no_lzma2, &payload, "OK", 2);
    try testing.expectError(error.UnsupportedOptions, xz.decodeSlice(&edge_s_dec, buf[0..l8], &edge_s_out, edge_s_dict[0..4096], .{}));
}

test "padding, index record hash, and stream footer strict verification" {
    var buf: [256]u8 = undefined;
    const payload = [_]u8{ 0x01, 0x00, 0x01, 'O', 'K', 0x00 }; // 6 bytes -> 2 bytes block padding
    const mid = [_]u8{ 0x21, 0x01, 0x00 };
    const total = buildSingleBlockXz(&buf, 0x00, &mid, &payload, "OK", 2);

    // Sanity: baseline decodes cleanly.
    const ok_n = try xz.decodeSlice(&edge_s_dec, buf[0..total], &edge_s_out, edge_s_dict[0..4096], .{});
    try testing.expectEqualStrings("OK", edge_s_out[0..ok_n]);

    // 1. Non-zero block header padding byte (re-signing header CRC32!) -> DataError
    {
        var mut = buf;
        mut[12 + 5] = 0x01; // header padding byte before CRC32
        std.mem.writeInt(u32, mut[12 + 8 .. 12 + 12][0..4], xz.crc.Crc32.hash(mut[12 .. 12 + 8]), .little);
        try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, mut[0..total], &edge_s_out, edge_s_dict[0..4096], .{}));
    }

    // 2. Non-zero block padding byte -> DataError
    {
        var mut = buf;
        mut[12 + 12 + 6] = 0xFF;
        try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, mut[0..total], &edge_s_out, edge_s_dict[0..4096], .{}));
    }

    // 3. Index uncompressed_size mismatch (with valid recomputed Index CRC32!) -> DataError
    {
        var mut = buf;
        const idx_len = buildSingleBlockXz(&mut, 0x00, &mid, &payload, "OK", 99);
        try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, mut[0..idx_len], &edge_s_out, edge_s_dict[0..4096], .{}));
    }

    // 4. Footer magic mismatch (with valid footer CRC32) -> DataError
    {
        var mut = buf;
        mut[total - 1] = 'X';
        try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, mut[0..total], &edge_s_out, edge_s_dict[0..4096], .{}));
    }

    // 5. Footer CRC32 mismatch -> CheckFailed
    {
        var mut = buf;
        mut[total - 12] ^= 0x01;
        try testing.expectError(error.CheckFailed, xz.decodeSlice(&edge_s_dec, mut[0..total], &edge_s_out, edge_s_dict[0..4096], .{}));
    }

    // 6. Footer stream flags mismatch (re-signing footer CRC32!) -> DataError
    {
        var mut = buf;
        const f_start = total - 12;
        mut[f_start + 9] = 0x04; // header had 0x01
        std.mem.writeInt(u32, mut[f_start .. f_start + 4][0..4], xz.crc.Crc32.hash(mut[f_start + 4 .. f_start + 10]), .little);
        try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, mut[0..total], &edge_s_out, edge_s_dict[0..4096], .{}));
    }

    // 7. Footer backward_size mismatch (re-signing footer CRC32!) -> DataError
    {
        var mut = buf;
        const f_start = total - 12;
        mut[f_start + 4] ^= 0x01;
        std.mem.writeInt(u32, mut[f_start .. f_start + 4][0..4], xz.crc.Crc32.hash(mut[f_start + 4 .. f_start + 10]), .little);
        try testing.expectError(error.DataError, xz.decodeSlice(&edge_s_dec, mut[0..total], &edge_s_out, edge_s_dict[0..4096], .{}));
    }

    // 8. Unaligned 2-byte zero stream padding in concatenated mode -> TruncatedInput
    {
        var mut: [300]u8 = undefined;
        @memcpy(mut[0..total], buf[0..total]);
        mut[total] = 0x00;
        mut[total + 1] = 0x00;
        try testing.expectError(
            error.TruncatedInput,
            xz.decodeSlice(&edge_s_dec, mut[0 .. total + 2], &edge_s_out, edge_s_dict[0..4096], .{ .allow_concatenated = true }),
        );
    }
}

test "hostile mutations: magic, mid-stream corruption, block check, truncation, trailing, small out" {
    var mut: [4200]u8 = undefined;
    const src = unarch_fx.crc64_4k;

    try testing.expectError(error.InvalidMagic, xz.decodeSlice(&edge_s_dec, "NOT_XZ_STREAM_012345", &edge_s_out, &edge_s_dict, .{}));

    @memcpy(mut[0..src.len], src);
    mut[src.len / 2] ^= 0xFF;
    const r = xz.decodeSlice(&edge_s_dec, mut[0..src.len], &edge_s_out, &edge_s_dict, .{});
    try testing.expect(r == error.DataError or r == error.CheckFailed);

    @memcpy(mut[0..src.len], src);
    mut[src.len - 25] ^= 0x01;
    try testing.expectError(error.CheckFailed, xz.decodeSlice(&edge_s_dec, mut[0..src.len], &edge_s_out, &edge_s_dict, .{}));

    try testing.expectError(error.TruncatedInput, xz.decodeSlice(&edge_s_dec, src[0 .. src.len - 8], &edge_s_out, &edge_s_dict, .{}));

    @memcpy(mut[0..src.len], src);
    @memset(mut[src.len .. src.len + 4], 0xA5);
    try testing.expectError(error.TrailingData, xz.decodeSlice(&edge_s_dec, mut[0 .. src.len + 4], &edge_s_out, &edge_s_dict, .{}));

    try testing.expectError(error.OutputBufferTooSmall, xz.decodeSlice(&edge_s_dec, src, edge_s_out[0..1024], &edge_s_dict, .{}));
    try testing.expectError(error.InvalidDictBuffer, xz.decodeSlice(&edge_s_dec, src, &edge_s_out, edge_s_dict[0..2048], .{}));
}

// ---- Inlined from tests/fw_xz_fuzz.zig ----

var fuzz_s_dec: xz.Decoder = undefined;
var fuzz_s_dict: [64 * 1024]u8 = undefined;
var fuzz_s_out: [32 * 1024]u8 = undefined;

test "fuzz: systematic single-byte flips across valid XZ streams never panic" {
    const seeds = [_][]const u8{
        unarch_fx.crc32,
        fx_arm_bcj,
        fx_thumb_bcj,
        fx_multi_block,
    };

    var buf: [8192]u8 = undefined;
    var cfg = xz.Config{};
    cfg.limits.max_output_bytes = fuzz_s_out.len;
    cfg.limits.max_iterations = 4096;

    for (seeds) |seed| {
        const len = @min(seed.len, buf.len);
        // Flip every byte at stride 3 (covers header, block header, LZMA2, check, index, footer).
        var i: usize = 0;
        while (i < len) : (i += 3) {
            @memcpy(buf[0..len], seed[0..len]);
            buf[i] ^= 0x5A;
            _ = xz.decodeSlice(&fuzz_s_dec, buf[0..len], &fuzz_s_out, &fuzz_s_dict, cfg) catch {};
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
    cfg.limits.max_output_bytes = fuzz_s_out.len;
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
            _ = xz.decodeSlice(&fuzz_s_dec, mut[0..cur_len], &fuzz_s_out, &fuzz_s_dict, cfg) catch {};
        } else {
            fuzz_s_dec.initInPlace(&fuzz_s_dict, cfg) catch continue;
            var ip: usize = 0;
            var op_out: usize = 0;
            var steps: usize = 0;
            while (steps < 256) : (steps += 1) {
                const ie = @min(cur_len, ip + 1 + rand.uintLessThan(usize, 32));
                const oe = @min(fuzz_s_out.len, op_out + 1 + rand.uintLessThan(usize, 64));
                const r = fuzz_s_dec.step(mut[ip..ie], fuzz_s_out[op_out..oe]) catch break;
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

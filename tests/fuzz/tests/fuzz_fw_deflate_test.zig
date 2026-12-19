// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_deflate` (RA8FW-1715):
//! exercises raw RFC 1951 inflate, RFC 1950 zlib, RFC 1952 gzip, and
//! streaming ZIP central-directory / entry extraction with bounded buffers.

const std = @import("std");
const zd = @import("fw_deflate");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 16384;
var s_in_buf: [max_input]u8 = undefined;
var s_inflater: zd.Inflater = undefined;
var s_out_buf: [8192]u8 = undefined;
var s_tail_buf: [1024]u8 = undefined;
var s_io_buf: [512]u8 = undefined;
var s_name_buf: [256]u8 = undefined;

fn fuzzZip(data: []const u8) void {
    const slice_media = zd.zip_reader.SliceMedia.init(data);
    const reader = zd.ZipReader.open(slice_media.media(), &s_tail_buf) catch return;
    var iter = reader.iterate();
    var seen: usize = 0;
    while (seen < 8) : (seen += 1) {
        const entry = (iter.next(&s_name_buf) catch break) orelse break;
        _ = reader.extractToSlice(&entry, &s_out_buf, &s_io_buf, &s_inflater) catch {};
    }
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    _ = zd.inflateSliceWith(&s_inflater, data, &s_out_buf) catch {};
    _ = zd.zlibDecompressWith(&s_inflater, data, &s_out_buf) catch {};
    _ = zd.gzipDecompressWith(&s_inflater, data, &s_out_buf) catch {};
    fuzzZip(data);
}

// --- tests ---

test "fw_deflate corpus seeds replay safely across deflate, zlib, gzip, and zip" {
    for (fuzz_corpus.fw_deflate) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x4445_464C_0000_1715);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_deflate) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: fw_deflate inflate, zlib, gzip, and zip reader" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_deflate);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}

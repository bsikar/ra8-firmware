// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_epub` (RA8FW-1715):
//! exercises `epub_open` over untrusted in-memory ZIP/EPUB containers as well
//! as direct XML container, OPF, NCX, and NAV consumers.

const std = @import("std");
const epub = @import("fw_epub");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 32768;
var s_in_buf: [max_input]u8 = undefined;
var s_book: epub.EpubBook = undefined;
var s_container: epub.EpubContainerResult = undefined;
var s_xml_ws: epub.EpubXmlWorkspace = undefined;

extern fn epub_open(media: ?*const epub.EpubMemMedia, path: ?[*:0]const u8, out_book: ?*epub.EpubBook) callconv(.c) epub.ra8_err_t;

fn fuzzXmlConsumers(data: []const u8) void {
    s_container = std.mem.zeroes(epub.EpubContainerResult);
    s_xml_ws = std.mem.zeroes(epub.EpubXmlWorkspace);
    _ = epub.priv_epub_xml_parse_container(data.ptr, data.len, &s_container, &s_xml_ws);

    s_book = std.mem.zeroes(epub.EpubBook);
    _ = epub.priv_epub_xml_parse_opf(data.ptr, data.len, &s_book);

    s_book = std.mem.zeroes(epub.EpubBook);
    _ = epub.priv_epub_xml_parse_ncx(data.ptr, data.len, &s_book);

    s_book = std.mem.zeroes(epub.EpubBook);
    _ = epub.priv_epub_xml_parse_nav(data.ptr, data.len, &s_book);
}

fn fuzzContainerOpen(data: []const u8) void {
    var media = epub.EpubMemMedia{
        .data = data.ptr,
        .size = data.len,
    };
    s_book = std.mem.zeroes(epub.EpubBook);
    if (epub_open(&media, "fuzz.epub", &s_book) == 0) {
        _ = epub.epub_close(&s_book);
    }
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;
    fuzzXmlConsumers(data);
    fuzzContainerOpen(data);
}

// --- tests ---

test "fw_epub corpus seeds replay safely across xml consumers and zip container open" {
    for (fuzz_corpus.fw_epub) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x4550_5542_0000_1715);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_epub) |seed| {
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

test "fuzz: fw_epub xml container/opf/ncx/nav and epub_open" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_epub);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}

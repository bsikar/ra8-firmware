//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

test "typography.GlyphMetricsCache caches lookups, supports custom provider, and applies kerning" {
    const MockFont = struct {
        lookups: u32 = 0,
        fn lookup(raw: *anyopaque, cp: u21, size_px: u16) os.GlyphMetrics {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.lookups += 1;
            return .{ .advance_px = if (cp == ' ') size_px / 2 else size_px, .width_px = size_px, .height_px = size_px };
        }
        fn kern(_: *anyopaque, left: u21, right: u21, _: u16) i16 {
            return if (left == 'A' and right == 'V') -4 else 0;
        }
    };

    var mock = MockFont{};
    var cache = os.GlyphMetricsCache.init(.{
        .ptr = @ptrCast(&mock),
        .lookupGlyph = MockFont.lookup,
        .lookupKern = MockFont.kern,
    });

    // First "AV" misses twice, second "AV" hits twice!
    const w1 = cache.measureWidth("AV", 20);
    try testing.expectEqual(@as(u32, 36), w1); // 20 + 20 - 4 kerning
    try testing.expectEqual(@as(u32, 2), cache.misses);
    try testing.expectEqual(@as(u32, 0), cache.hits);

    const w2 = cache.measureWidth("AV", 20);
    try testing.expectEqual(@as(u32, 36), w2);
    try testing.expectEqual(@as(u32, 2), cache.hits);
    try testing.expectEqual(@as(u32, 2), mock.lookups);

    cache.invalidate();
    _ = cache.metrics('A', 20);
    try testing.expectEqual(@as(u32, 3), mock.lookups);

    // Built-in fallback kerning tightens "AV" relative to "AA".
    var fb = os.GlyphMetricsCache.init(null);
    try testing.expect(fb.measureWidth("AV", 24) < fb.measureWidth("AA", 24));
}

test "typography.wrapText handles U+00AD soft hyphens, hard newlines, and long unbreakable tokens" {
    const FixedFont = struct {
        fn lookup(_: *anyopaque, _: u21, _: u16) os.GlyphMetrics {
            return .{ .advance_px = 10, .width_px = 10, .height_px = 16 };
        }
    };
    var dummy: u8 = 0;
    var cache = os.GlyphMetricsCache.init(.{ .ptr = @ptrCast(&dummy), .lookupGlyph = FixedFont.lookup });

    // "extra\u{00AD}ordi\u{00AD}nary" (13 visible chars = 130px).
    // At max_width_px = 70 (7 chars), wraps cleanly across BOTH soft hyphens: "extra-", "ordi-", "nary".
    const word = "extra\u{00AD}ordi\u{00AD}nary";
    var lines: [8]os.WrappedLine = undefined;
    const wrapped3 = os.typography.wrapText(&cache, word, 16, 70, &lines);
    try testing.expectEqual(@as(usize, 3), wrapped3.len);
    try testing.expect(wrapped3[0].emit_hyphen);
    try testing.expect(wrapped3[1].emit_hyphen);
    try testing.expect(!wrapped3[2].emit_hyphen);

    var buf0: [32]u8 = undefined;
    var buf1: [32]u8 = undefined;
    var buf2: [32]u8 = undefined;
    try testing.expectEqualStrings("extra-", os.typography.materializeLine(word, wrapped3[0], &buf0));
    try testing.expectEqualStrings("ordi-", os.typography.materializeLine(word, wrapped3[1], &buf1));
    try testing.expectEqualStrings("nary", os.typography.materializeLine(word, wrapped3[2], &buf2));

    // At max_width_px = 90 (9 chars), wraps into 2 lines: "extra-" and "ordinary" (2nd soft hyphen vanishes).
    const wrapped2 = os.typography.wrapText(&cache, word, 16, 90, &lines);
    try testing.expectEqual(@as(usize, 2), wrapped2.len);
    try testing.expect(wrapped2[0].emit_hyphen);
    try testing.expect(!wrapped2[1].emit_hyphen);
    try testing.expectEqualStrings("extra-", os.typography.materializeLine(word, wrapped2[0], &buf0));
    try testing.expectEqualStrings("ordinary", os.typography.materializeLine(word, wrapped2[1], &buf1));

    // When the full word fits (max_width_px = 200), soft hyphens vanish completely!
    const fit = os.typography.wrapText(&cache, word, 16, 200, &lines);
    try testing.expectEqual(@as(usize, 1), fit.len);
    try testing.expect(!fit[0].emit_hyphen);
    try testing.expectEqualStrings("extraordinary", os.typography.materializeLine(word, fit[0], &buf0));

    // Hard newlines and unbreakable long tokens break cleanly without infinite loops.
    const mixed = "hi\nABCDEFGHIJ";
    const wrapped_mixed = os.typography.wrapText(&cache, mixed, 16, 40, &lines);
    try testing.expectEqual(@as(usize, 4), wrapped_mixed.len);
    try testing.expectEqualStrings("hi", wrapped_mixed[0].slice(mixed));
    try testing.expectEqualStrings("ABCD", wrapped_mixed[1].slice(mixed));
    try testing.expectEqualStrings("EFGH", wrapped_mixed[2].slice(mixed));
    try testing.expectEqualStrings("IJ", wrapped_mixed[3].slice(mixed));
}

test "typography RTL bidi detection, run segmentation, visual order, and bracket mirroring" {
    // Hebrew "shalom" (\xD7\xA9\xD7\x9C\xD7\x95\xD7\x9D) + " 123 " + "olam" (\xD7\xA2\xD7\x95\xD7\x9C\xD7\x9D)
    const heb_hello = "\xD7\xA9\xD7\x9C\xD7\x95\xD7\x9D";
    const heb_world = "\xD7\xA2\xD7\x95\xD7\x9C\xD7\x9D";
    const mixed = heb_hello ++ " 123 " ++ heb_world;

    try testing.expectEqual(os.TextDir.rtl, os.typography.detectBaseDirection(mixed));
    try testing.expectEqual(os.TextDir.ltr, os.typography.detectBaseDirection("Hello 123"));

    var logical: [8]os.TextRun = undefined;
    const runs = os.typography.segmentBidiRuns(mixed, .rtl, &logical);
    try testing.expectEqual(@as(usize, 3), runs.len);
    try testing.expectEqual(os.TextDir.rtl, runs[0].dir);
    try testing.expectEqual(os.TextDir.ltr, runs[1].dir);
    try testing.expectEqual(os.TextDir.rtl, runs[2].dir);
    try testing.expectEqualStrings("123 ", runs[1].slice(mixed));

    // Visual left-to-right order reverses top-level runs for RTL base direction.
    var visual: [8]os.TextRun = undefined;
    const vis = os.typography.visualOrderRuns(runs, .rtl, &visual);
    try testing.expectEqual(@as(usize, 3), vis.len);
    try testing.expectEqualStrings(heb_world, vis[0].slice(mixed));
    try testing.expectEqualStrings("123 ", vis[1].slice(mixed));

    // Codepoint reversal preserves multi-byte UTF-8 integrity and mirrors paired brackets.
    var rev_buf: [32]u8 = undefined;
    const rev_heb = os.typography.reverseRtlRun(heb_hello, &rev_buf);
    try testing.expectEqualStrings("\xD7\x9D\xD7\x95\xD7\x9C\xD7\xA9", rev_heb);

    const rev_br = os.typography.reverseRtlRun("(ab)", &rev_buf);
    try testing.expectEqualStrings("(ba)", rev_br);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap typography helpers for E-Ink reading and UI:
//! - Direct-mapped `GlyphMetricsCache` with pluggable `GlyphMetricsProvider`
//! - Kerning pair table + provider hook
//! - UTF-8 kerning-aware word wrapper with U+00AD soft-hyphen break support
//! - Bidirectional RTL/LTR run segmentation, visual reordering, and UTF-8
//!   codepoint reversal with bracket mirroring.

const std = @import("std");

pub const SOFT_HYPHEN: u21 = 0x00AD;
pub const CACHE_SLOTS: usize = 128;

pub const GlyphMetrics = struct {
    advance_px: u16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    bearing_x: i16 = 0,
    bearing_y: i16 = 0,
};

pub const GlyphMetricsProvider = struct {
    ptr: *anyopaque,
    lookupGlyph: *const fn (ptr: *anyopaque, cp: u21, size_px: u16) GlyphMetrics,
    lookupKern: ?*const fn (ptr: *anyopaque, left: u21, right: u21, size_px: u16) i16 = null,
};

const CacheEntry = struct {
    valid: bool = false,
    cp: u21 = 0,
    size_px: u16 = 0,
    metrics: GlyphMetrics = .{},
};

/// Direct-mapped zero-heap glyph metrics cache + kerning lookup.
pub const GlyphMetricsCache = struct {
    entries: [CACHE_SLOTS]CacheEntry = @splat(.{}),
    provider: ?GlyphMetricsProvider = null,
    hits: u32 = 0,
    misses: u32 = 0,

    pub fn init(provider: ?GlyphMetricsProvider) GlyphMetricsCache {
        return .{ .provider = provider };
    }

    pub fn invalidate(self: *GlyphMetricsCache) void {
        self.entries = @splat(.{});
    }

    pub fn metrics(self: *GlyphMetricsCache, cp: u21, size_px: u16) GlyphMetrics {
        if (cp == SOFT_HYPHEN) return .{};
        const slot_idx = cacheSlot(cp, size_px);
        const slot = &self.entries[slot_idx];
        if (slot.valid and slot.cp == cp and slot.size_px == size_px) {
            self.hits += 1;
            return slot.metrics;
        }
        self.misses += 1;
        const m = if (self.provider) |p|
            p.lookupGlyph(p.ptr, cp, size_px)
        else
            fallbackGlyphMetrics(cp, size_px);
        slot.* = .{
            .valid = true,
            .cp = cp,
            .size_px = size_px,
            .metrics = m,
        };
        return m;
    }

    pub fn kerning(self: *const GlyphMetricsCache, left: u21, right: u21, size_px: u16) i16 {
        if (left == 0 or right == 0) return 0;
        if (self.provider) |p| {
            if (p.lookupKern) |kern_fn| {
                return kern_fn(p.ptr, left, right, size_px);
            }
        }
        return fallbackKerning(left, right, size_px);
    }

    /// Measure UTF-8 string width in pixels, applying kerning and skipping soft hyphens.
    pub fn measureWidth(self: *GlyphMetricsCache, text: []const u8, size_px: u16) u32 {
        var total: i64 = 0;
        var prev: u21 = 0;
        var pos: usize = 0;
        while (pos < text.len) {
            const dec = decodeUtf8(text[pos..]);
            pos += dec.len;
            if (dec.cp == SOFT_HYPHEN) continue;
            if (prev != 0) {
                total += self.kerning(prev, dec.cp, size_px);
            }
            total += @as(i64, self.metrics(dec.cp, size_px).advance_px);
            prev = dec.cp;
        }
        return if (total > 0) @intCast(@min(total, std.math.maxInt(u32))) else 0;
    }

    fn cacheSlot(cp: u21, size_px: u16) usize {
        const h: u32 = (@as(u32, cp) *% 2654435761) ^ (@as(u32, size_px) *% 40503);
        return @as(usize, h & (CACHE_SLOTS - 1));
    }
};

/// Built-in proportional-ish fallback metrics when no external TTF provider is mounted.
pub fn fallbackGlyphMetrics(cp: u21, size_px: u16) GlyphMetrics {
    const h: u16 = @max(@as(u16, 8), size_px);
    const h32: u32 = h;
    const adv: u16 = switch (cp) {
        ' ' => @max(@as(u16, 4), h / 3),
        'i', 'l', 'I', '!', '.', ',', ':', ';', '\'' => @max(@as(u16, 4), @as(u16, @intCast((h32 * 3) / 8))),
        'f', 'j', 'r', 't', '-', '(', ')' => @max(@as(u16, 5), h / 2),
        'm', 'w', 'M', 'W' => @max(@as(u16, 8), @as(u16, @intCast((h32 * 7) / 8))),
        else => if (cp >= 0x3000) h else @max(@as(u16, 6), @as(u16, @intCast((h32 * 5) / 8))),
    };
    return .{
        .advance_px = adv,
        .width_px = adv,
        .height_px = h,
        .bearing_x = 0,
        .bearing_y = @intCast(@min((h32 * 4) / 5, std.math.maxInt(i16))),
    };
}

/// Built-in negative kerning adjustments for common Latin display/body pairs.
pub fn fallbackKerning(left: u21, right: u21, size_px: u16) i16 {
    const unit: i16 = @max(@as(i16, 1), @as(i16, @intCast(@min(size_px / 12, 8))));
    const tight: i16 = -unit;
    const extra_tight: i16 = -(unit * 2);
    return switch (left) {
        'A' => switch (right) {
            'V', 'W', 'Y', 'T' => extra_tight,
            'v', 'w', 'y' => tight,
            else => 0,
        },
        'V', 'W', 'Y', 'T' => switch (right) {
            'A' => extra_tight,
            'a', 'e', 'o', 'u', 'r' => tight,
            else => 0,
        },
        'L' => switch (right) {
            'T', 'V', 'W', 'Y' => extra_tight,
            else => 0,
        },
        'P', 'F' => switch (right) {
            'A', 'a', 'o', '.' => tight,
            else => 0,
        },
        else => 0,
    };
}

// ---------------------------------------------------------------------------
// Kerning & Soft-Hyphen Aware Word Wrapper
// ---------------------------------------------------------------------------

pub const WrappedLine = struct {
    start_byte: usize = 0,
    end_byte: usize = 0,
    width_px: u16 = 0,
    emit_hyphen: bool = false,
    hard_break: bool = false,

    pub fn slice(self: WrappedLine, source: []const u8) []const u8 {
        return source[self.start_byte..self.end_byte];
    }
};

/// Strip U+00AD soft hyphens when copying a `WrappedLine` into a render buffer,
/// appending a visible `'-'` when `line.emit_hyphen` is true.
pub fn materializeLine(source: []const u8, line: WrappedLine, out: []u8) []const u8 {
    var pos: usize = line.start_byte;
    var dst: usize = 0;
    while (pos < line.end_byte and dst < out.len) {
        const dec = decodeUtf8(source[pos..line.end_byte]);
        if (dec.cp != SOFT_HYPHEN) {
            if (dst + dec.len > out.len) break;
            @memcpy(out[dst .. dst + dec.len], source[pos .. pos + dec.len]);
            dst += dec.len;
        }
        pos += dec.len;
    }
    if (line.emit_hyphen and dst < out.len) {
        out[dst] = '-';
        dst += 1;
    }
    return out[0..dst];
}

/// Wrap UTF-8 text into `out_lines` with kerning and U+00AD soft-hyphen breaks.
pub fn wrapText(
    cache: *GlyphMetricsCache,
    text: []const u8,
    size_px: u16,
    max_width_px: u16,
    out_lines: []WrappedLine,
) []WrappedLine {
    if (text.len == 0 or max_width_px == 0 or out_lines.len == 0) return out_lines[0..0];

    const hyphen_w: u16 = cache.metrics('-', size_px).advance_px;
    var line_count: usize = 0;
    var cursor: usize = 0;

    while (cursor < text.len and line_count < out_lines.len) {
        // Skip leading spaces on wrapped continuation lines (preserve explicit newlines).
        if (line_count > 0 and !out_lines[line_count - 1].hard_break) {
            while (cursor < text.len and text[cursor] == ' ') : (cursor += 1) {}
            if (cursor >= text.len) break;
        }

        const line_start = cursor;
        var pos = cursor;
        var cur_w: i32 = 0;
        var prev_cp: u21 = 0;

        var break_end: ?usize = null;
        var break_next: usize = 0;
        var break_w: u16 = 0;
        var break_hyphen: bool = false;
        var hard_break: bool = false;

        while (pos < text.len) {
            const dec = decodeUtf8(text[pos..]);
            const cp = dec.cp;
            const next_pos = pos + dec.len;

            if (cp == '\n') {
                hard_break = true;
                break_end = pos;
                break_next = next_pos;
                break_w = @intCast(@max(@as(i32, 0), cur_w));
                break_hyphen = false;
                break;
            }

            if (cp == SOFT_HYPHEN) {
                const with_h = cur_w + @as(i32, hyphen_w);
                if (with_h <= max_width_px and pos > line_start) {
                    break_end = pos;
                    break_next = next_pos;
                    break_w = @intCast(@max(@as(i32, 0), with_h));
                    break_hyphen = true;
                }
                pos = next_pos;
                continue;
            }

            const kern: i32 = if (prev_cp != 0) cache.kerning(prev_cp, cp, size_px) else 0;
            const adv: i32 = cache.metrics(cp, size_px).advance_px;
            const next_w = cur_w + kern + adv;

            if (cp == ' ') {
                if (pos > line_start) {
                    break_end = pos;
                    break_next = next_pos;
                    break_w = @intCast(@max(@as(i32, 0), cur_w));
                    break_hyphen = false;
                }
            }

            if (next_w > max_width_px) {
                if (break_end != null) {
                    break;
                }
                // Unbreakable long token: force character break (guarantee >= 1 codepoint).
                if (pos == line_start) {
                    break_end = next_pos;
                    break_next = next_pos;
                    break_w = @intCast(@max(@as(i32, 0), next_w));
                } else {
                    break_end = pos;
                    break_next = pos;
                    break_w = @intCast(@max(@as(i32, 0), cur_w));
                }
                break_hyphen = false;
                break;
            }

            cur_w = next_w;
            prev_cp = cp;
            pos = next_pos;

            if (cp == '-' and pos < text.len) {
                break_end = pos;
                break_next = pos;
                break_w = @intCast(@max(@as(i32, 0), cur_w));
                break_hyphen = false;
            }
        }

        if (hard_break or break_end != null) {
            if (!hard_break and pos >= text.len) {
                // Entire remainder fits on this line!
                out_lines[line_count] = .{
                    .start_byte = line_start,
                    .end_byte = text.len,
                    .width_px = @intCast(std.math.clamp(cur_w, 0, std.math.maxInt(u16))),
                    .emit_hyphen = false,
                    .hard_break = false,
                };
                line_count += 1;
                cursor = text.len;
            } else if (break_end) |be| {
                out_lines[line_count] = .{
                    .start_byte = line_start,
                    .end_byte = be,
                    .width_px = break_w,
                    .emit_hyphen = break_hyphen,
                    .hard_break = hard_break,
                };
                line_count += 1;
                cursor = break_next;
            }
        } else {
            out_lines[line_count] = .{
                .start_byte = line_start,
                .end_byte = text.len,
                .width_px = @intCast(std.math.clamp(cur_w, 0, std.math.maxInt(u16))),
                .emit_hyphen = false,
                .hard_break = false,
            };
            line_count += 1;
            cursor = text.len;
        }
    }

    return out_lines[0..line_count];
}

// ---------------------------------------------------------------------------
// Bidirectional RTL / LTR Run Helper
// ---------------------------------------------------------------------------

pub const TextDir = enum(u8) {
    ltr = 0,
    rtl = 1,
};

pub const CharClass = enum(u8) {
    ltr = 0,
    rtl = 1,
    digit = 2,
    neutral = 3,
};

pub const TextRun = struct {
    start_byte: usize = 0,
    end_byte: usize = 0,
    dir: TextDir = .ltr,

    pub fn slice(self: TextRun, source: []const u8) []const u8 {
        return source[self.start_byte..self.end_byte];
    }
};

pub fn classifyCodepoint(cp: u21) CharClass {
    if (cp >= '0' and cp <= '9') return .digit;
    if ((cp >= 0x0590 and cp <= 0x08FF) or
        (cp >= 0xFB1D and cp <= 0xFDFF) or
        (cp >= 0xFE70 and cp <= 0xFEFF))
    {
        return .rtl;
    }
    if ((cp >= 'A' and cp <= 'Z') or (cp >= 'a' and cp <= 'z') or
        (cp >= 0x00C0 and cp <= 0x02AF) or (cp >= 0x0370 and cp <= 0x052F))
    {
        return .ltr;
    }
    return .neutral;
}

/// Detect dominant paragraph direction from the first strong LTR/RTL codepoint.
pub fn detectBaseDirection(text: []const u8) TextDir {
    var pos: usize = 0;
    while (pos < text.len) {
        const dec = decodeUtf8(text[pos..]);
        pos += dec.len;
        switch (classifyCodepoint(dec.cp)) {
            .rtl => return .rtl,
            .ltr => return .ltr,
            .digit, .neutral => {},
        }
    }
    return .ltr;
}

/// Segment a UTF-8 line into contiguous directional runs (digits remain LTR even
/// inside RTL paragraphs; neutrals inherit neighboring or base direction).
pub fn segmentBidiRuns(text: []const u8, base_dir: TextDir, out_runs: []TextRun) []TextRun {
    if (text.len == 0 or out_runs.len == 0) return out_runs[0..0];
    var count: usize = 0;
    var pos: usize = 0;
    var cur_dir: ?TextDir = null;
    var run_start: usize = 0;

    while (pos < text.len) {
        const dec = decodeUtf8(text[pos..]);
        const cls = classifyCodepoint(dec.cp);
        const dir: TextDir = switch (cls) {
            .ltr, .digit => .ltr,
            .rtl => .rtl,
            .neutral => cur_dir orelse base_dir,
        };

        if (cur_dir) |cd| {
            if (cd != dir) {
                if (count >= out_runs.len) break;
                out_runs[count] = .{ .start_byte = run_start, .end_byte = pos, .dir = cd };
                count += 1;
                cur_dir = dir;
                run_start = pos;
            }
        } else {
            cur_dir = dir;
            run_start = pos;
        }
        pos += dec.len;
    }

    if (cur_dir) |cd| {
        if (run_start < text.len and count < out_runs.len) {
            out_runs[count] = .{ .start_byte = run_start, .end_byte = text.len, .dir = cd };
            count += 1;
        }
    }
    return out_runs[0..count];
}

/// Reorder logical runs into visual left-to-right painting order for `base_dir`.
pub fn visualOrderRuns(logical: []const TextRun, base_dir: TextDir, out_visual: []TextRun) []TextRun {
    const n = @min(logical.len, out_visual.len);
    if (base_dir == .ltr) {
        @memcpy(out_visual[0..n], logical[0..n]);
    } else {
        var i: usize = 0;
        while (i < n) : (i += 1) {
            out_visual[i] = logical[n - 1 - i];
        }
    }
    return out_visual[0..n];
}

/// Reverse UTF-8 codepoints in an RTL run into `out`, mirroring paired brackets.
pub fn reverseRtlRun(src: []const u8, out: []u8) []const u8 {
    if (src.len == 0 or out.len < src.len) return out[0..0];
    var dst_end: usize = src.len;
    var pos: usize = 0;
    while (pos < src.len) {
        const dec = decodeUtf8(src[pos..]);
        const mirrored = mirrorBracket(dec.cp);
        if (mirrored != dec.cp) {
            // Paired brackets are 1-byte ASCII.
            dst_end -= 1;
            out[dst_end] = @intCast(mirrored);
        } else {
            dst_end -= dec.len;
            @memcpy(out[dst_end .. dst_end + dec.len], src[pos .. pos + dec.len]);
        }
        pos += dec.len;
    }
    return out[0..src.len];
}

fn mirrorBracket(cp: u21) u21 {
    return switch (cp) {
        '(' => ')',
        ')' => '(',
        '[' => ']',
        ']' => '[',
        '{' => '}',
        '}' => '{',
        '<' => '>',
        '>' => '<',
        else => cp,
    };
}

const DecodedUtf8 = struct {
    cp: u21,
    len: usize,
};

fn decodeUtf8(bytes: []const u8) DecodedUtf8 {
    if (bytes.len == 0) return .{ .cp = 0, .len = 0 };
    const seq_len = std.unicode.utf8ByteSequenceLength(bytes[0]) catch return .{ .cp = 0xFFFD, .len = 1 };
    if (seq_len > bytes.len) return .{ .cp = 0xFFFD, .len = 1 };
    const cp = std.unicode.utf8Decode(bytes[0..seq_len]) catch return .{ .cp = 0xFFFD, .len = 1 };
    return .{ .cp = cp, .len = seq_len };
}

test "typography fallbackGlyphMetrics and measureWidth handle large size_px without u16 overflow" {
    const m = fallbackGlyphMetrics('W', 50_000);
    try std.testing.expect(m.advance_px > 0);
    try std.testing.expect(m.bearing_y <= std.math.maxInt(i16));
    var cache = GlyphMetricsCache.init(null);
    const w = cache.measureWidth("WWWWWWWWWW", 20_000);
    try std.testing.expect(w > std.math.maxInt(u16));
}

const testing = std.testing;
const os = @import("fw_os.zig");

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

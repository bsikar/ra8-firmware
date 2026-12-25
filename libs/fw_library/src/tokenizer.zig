//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-heap UTF-8 tokenizer producing collision-free 64-bit keys
//! for Latin/general trigrams, 2-char word-start prefixes, and CJK bigrams,
//! plus UTF-8-safe case-insensitive matching and snippet extraction.

const std = @import("std");

pub const TokenKind = enum(u2) {
    trigram = 0,
    prefix2 = 1,
    cjk_bigram = 2,
    short_word = 3,
};

pub const Token = struct {
    key: u64,
    byte_offset: u32,
    kind: TokenKind,
};

pub const DecodedChar = struct {
    cp: u21,
    byte_len: u3,
};

/// Collision-free 64-bit key encoders.
/// Bit 63 == 0: trigram (3 x 21-bit codepoints in bits 0..62).
/// Bit 63 == 1: subtag in bits 42..62, c0 in bits 21..41, c1 in bits 0..20.
pub fn packTrigram(c0: u21, c1: u21, c2: u21) u64 {
    return (@as(u64, c0) << 42) | (@as(u64, c1) << 21) | @as(u64, c2);
}

fn packPrefix2(c0: u21, c1: u21) u64 {
    return (@as(u64, 1) << 63) | (@as(u64, 0) << 42) | (@as(u64, c0) << 21) | @as(u64, c1);
}

pub fn packCjkBigram(c0: u21, c1: u21) u64 {
    return (@as(u64, 1) << 63) | (@as(u64, 1) << 42) | (@as(u64, c0) << 21) | @as(u64, c1);
}

fn packCjkUnigram(c0: u21) u64 {
    return (@as(u64, 1) << 63) | (@as(u64, 2) << 42) | @as(u64, c0);
}

fn packShortWord1(c0: u21) u64 {
    return (@as(u64, 1) << 63) | (@as(u64, 3) << 42) | @as(u64, c0);
}

/// Decodes one UTF-8 codepoint starting at `bytes[pos]`.
/// Invalid or truncated sequences consume 1 byte and return U+FFFD without panicking.
pub fn decodeUtf8At(bytes: []const u8, pos: usize) DecodedChar {
    if (pos >= bytes.len) return .{ .cp = 0xFFFD, .byte_len = 0 };
    const b0 = bytes[pos];
    if (b0 < 0x80) {
        return .{ .cp = b0, .byte_len = 1 };
    }
    if ((b0 & 0xE0) == 0xC0) {
        if (pos + 1 < bytes.len) {
            const b1 = bytes[pos + 1];
            if ((b1 & 0xC0) == 0x80) {
                const cp: u21 = (@as(u21, b0 & 0x1F) << 6) | @as(u21, b1 & 0x3F);
                if (cp >= 0x80) return .{ .cp = cp, .byte_len = 2 };
            }
        }
        return .{ .cp = 0xFFFD, .byte_len = 1 };
    }
    if ((b0 & 0xF0) == 0xE0) {
        if (pos + 2 < bytes.len) {
            const b1 = bytes[pos + 1];
            const b2 = bytes[pos + 2];
            if ((b1 & 0xC0) == 0x80 and (b2 & 0xC0) == 0x80) {
                const cp: u21 = (@as(u21, b0 & 0x0F) << 12) |
                    (@as(u21, b1 & 0x3F) << 6) |
                    @as(u21, b2 & 0x3F);
                if (cp >= 0x800 and !(cp >= 0xD800 and cp <= 0xDFFF)) {
                    return .{ .cp = cp, .byte_len = 3 };
                }
            }
        }
        return .{ .cp = 0xFFFD, .byte_len = 1 };
    }
    if ((b0 & 0xF8) == 0xF0) {
        if (pos + 3 < bytes.len) {
            const b1 = bytes[pos + 1];
            const b2 = bytes[pos + 2];
            const b3 = bytes[pos + 3];
            if ((b1 & 0xC0) == 0x80 and (b2 & 0xC0) == 0x80 and (b3 & 0xC0) == 0x80) {
                const cp: u21 = (@as(u21, b0 & 0x07) << 18) |
                    (@as(u21, b1 & 0x3F) << 12) |
                    (@as(u21, b2 & 0x3F) << 6) |
                    @as(u21, b3 & 0x3F);
                if (cp >= 0x10000 and cp <= 0x10FFFF) {
                    return .{ .cp = cp, .byte_len = 4 };
                }
            }
        }
        return .{ .cp = 0xFFFD, .byte_len = 1 };
    }
    return .{ .cp = 0xFFFD, .byte_len = 1 };
}

/// Normalizes a Unicode codepoint for indexing and case-insensitive search:
/// folds ASCII A-Z, Latin-1 uppercase, Greek/Cyrillic basic uppercase, and
/// fullwidth ASCII variants to lowercase.
pub fn foldCodepoint(cp: u21) u21 {
    if (cp >= 'A' and cp <= 'Z') return cp + 32;
    if (cp >= 0xFF01 and cp <= 0xFF5E) {
        const ascii = cp - 0xFF01 + 0x21;
        return if (ascii >= 'A' and ascii <= 'Z') ascii + 32 else ascii;
    }
    if ((cp >= 0x00C0 and cp <= 0x00D6) or (cp >= 0x00D8 and cp <= 0x00DE)) {
        return cp + 32;
    }
    if (cp >= 0x0410 and cp <= 0x042F) return cp + 32;
    if (cp >= 0x0391 and cp <= 0x03AB and cp != 0x03A2) return cp + 32;
    return cp;
}

/// Returns true if `cp` belongs to CJK Ideographs, Hiragana, Katakana, or Hangul.
pub fn isCjk(cp: u21) bool {
    if (cp >= 0x4E00 and cp <= 0x9FFF) return true; // CJK Unified Ideographs
    if (cp >= 0x3400 and cp <= 0x4DBF) return true; // CJK Extension A
    if (cp >= 0xF900 and cp <= 0xFAFF) return true; // CJK Compatibility Ideographs
    if (cp >= 0x3040 and cp <= 0x309F) return true; // Hiragana
    if (cp >= 0x30A0 and cp <= 0x30FF) return true; // Katakana
    if (cp >= 0xAC00 and cp <= 0xD7AF) return true; // Hangul Syllables
    if (cp >= 0x1100 and cp <= 0x11FF) return true; // Hangul Jamo
    if (cp >= 0x20000 and cp <= 0x2A6DF) return true; // CJK Extension B
    return false;
}

/// Returns true if `cp` is an indexable non-CJK word character (alphanumeric / letter).
pub fn isWordChar(cp: u21) bool {
    if (cp >= 'a' and cp <= 'z') return true;
    if (cp >= '0' and cp <= '9') return true;
    if (cp >= 'A' and cp <= 'Z') return true;
    if (cp >= 0x00C0 and cp <= 0x024F and cp != 0x00D7 and cp != 0x00F7) return true;
    if (cp >= 0x0370 and cp <= 0x04FF) return true;
    return false;
}

pub const CharClass = enum(u2) {
    separator,
    word,
    cjk,
};

pub fn classify(cp: u21) CharClass {
    if (isCjk(cp)) return .cjk;
    if (isWordChar(cp)) return .word;
    return .separator;
}

/// Zero-heap streaming tokenizer over UTF-8 text.
/// Emits:
/// - For each non-CJK word of length >= 2: one `prefix2` key for its opening
///   two codepoints, plus overlapping `trigram` keys for length >= 3.
/// - For isolated 1-char non-CJK words: one `short_word` key.
/// - For each CJK run of length >= 2: overlapping `cjk_bigram` keys.
/// - For isolated 1-char CJK runs: one `cjk_unigram` key.
pub const Tokenizer = struct {
    text: []const u8,
    pos: usize = 0,
    /// Small lookahead queue because a 3-char word emits both prefix2 and trigram
    /// at the same step.
    pending: [4]Token = undefined,
    pending_head: u8 = 0,
    pending_tail: u8 = 0,

    // Active run state
    run_kind: CharClass = .separator,
    run_len: u32 = 0,
    prev2: u21 = 0,
    prev1: u21 = 0,
    run_start_byte: u32 = 0,
    prev1_byte: u32 = 0,
    prev2_byte: u32 = 0,

    pub fn init(text: []const u8) Tokenizer {
        return .{ .text = text };
    }

    fn pushPending(self: *Tokenizer, tok: Token) void {
        self.pending[self.pending_tail] = tok;
        self.pending_tail += 1;
    }

    fn flushRun(self: *Tokenizer) void {
        if (self.run_len == 1) {
            if (self.run_kind == .word) {
                self.pushPending(.{
                    .key = packShortWord1(self.prev1),
                    .byte_offset = self.run_start_byte,
                    .kind = .short_word,
                });
            } else if (self.run_kind == .cjk) {
                self.pushPending(.{
                    .key = packCjkUnigram(self.prev1),
                    .byte_offset = self.run_start_byte,
                    .kind = .cjk_bigram,
                });
            }
        }
        self.run_kind = .separator;
        self.run_len = 0;
    }

    pub fn next(self: *Tokenizer) ?Token {
        while (true) {
            if (self.pending_head < self.pending_tail) {
                const tok = self.pending[self.pending_head];
                self.pending_head += 1;
                if (self.pending_head == self.pending_tail) {
                    self.pending_head = 0;
                    self.pending_tail = 0;
                }
                return tok;
            }

            if (self.pos >= self.text.len) {
                if (self.run_len > 0) {
                    self.flushRun();
                    continue;
                }
                return null;
            }

            const char_offset: u32 = @intCast(self.pos);
            const dec = decodeUtf8At(self.text, self.pos);
            self.pos += dec.byte_len;
            const folded = foldCodepoint(dec.cp);
            const cls = classify(folded);

            if (cls != self.run_kind) {
                if (self.run_len > 0) {
                    self.flushRun();
                }
                if (cls == .separator) continue;
                self.run_kind = cls;
                self.run_len = 1;
                self.prev1 = folded;
                self.prev1_byte = char_offset;
                self.run_start_byte = char_offset;
                continue;
            }

            if (cls == .separator) continue;

            if (cls == .word) {
                self.run_len += 1;
                if (self.run_len == 2) {
                    self.prev2 = self.prev1;
                    self.prev2_byte = self.prev1_byte;
                    self.prev1 = folded;
                    self.prev1_byte = char_offset;
                    self.pushPending(.{
                        .key = packPrefix2(self.prev2, self.prev1),
                        .byte_offset = self.run_start_byte,
                        .kind = .prefix2,
                    });
                } else {
                    const c0 = self.prev2;
                    const c1 = self.prev1;
                    const c2 = folded;
                    const trigram_off = self.prev2_byte;
                    self.prev2 = c1;
                    self.prev2_byte = self.prev1_byte;
                    self.prev1 = c2;
                    self.prev1_byte = char_offset;
                    self.pushPending(.{
                        .key = packTrigram(c0, c1, c2),
                        .byte_offset = trigram_off,
                        .kind = .trigram,
                    });
                }
            } else if (cls == .cjk) {
                self.run_len += 1;
                const c0 = self.prev1;
                const c1 = folded;
                const bigram_off = self.prev1_byte;
                self.prev1 = c1;
                self.prev1_byte = char_offset;
                self.pushPending(.{
                    .key = packCjkBigram(c0, c1),
                    .byte_offset = bigram_off,
                    .kind = .cjk_bigram,
                });
            }
        }
    }
};

pub const QueryTokenExtraction = struct {
    count: usize = 0,
    /// True when the query contains a 1-char CJK or 1-char prefix term that
    /// cannot be filtered solely by bigrams/trigrams and needs a doc scan.
    requires_scan: bool = false,
};

/// Extracts deduplicated index lookup keys for a query string.
/// For prefix mode on a single >=2 char word, `prefix2` + trigrams are all
/// guaranteed to exist in any word beginning with that prefix!
pub fn extractQueryTokens(
    query: []const u8,
    is_prefix_mode: bool,
    out_keys: []u64,
) QueryTokenExtraction {
    var result = QueryTokenExtraction{};
    var tok = Tokenizer.init(query);
    var saw_any_char = false;

    while (tok.next()) |t| {
        saw_any_char = true;
        // In prefix mode, a 1-char Latin word or 1-char CJK char could be a
        // prefix of a longer word/CJK run that didn't emit a short_word/unigram.
        if (is_prefix_mode and t.kind == .short_word) {
            result.requires_scan = true;
            continue;
        }
        if (t.kind == .cjk_bigram and ((t.key >> 42) & 0x1F_FFFF) == 2) {
            // Isolated 1-char CJK in query might match inside a multi-char CJK run.
            result.requires_scan = true;
            continue;
        }
        // Deduplicate into `out_keys`.
        var dup = false;
        for (out_keys[0..result.count]) |existing| {
            if (existing == t.key) {
                dup = true;
                break;
            }
        }
        if (!dup and result.count < out_keys.len) {
            out_keys[result.count] = t.key;
            result.count += 1;
        }
    }

    if (result.count == 0 and saw_any_char) {
        result.requires_scan = true;
    }
    return result;
}

pub const MatchSpan = struct {
    byte_offset: u32,
    byte_len: u32,
};

/// Case-insensitive UTF-8 phrase match collapsing runs of non-word separators
/// to a single logical separator so multi-word phrases match cleanly across
/// line breaks and multiple spaces in EPUB/PDF text.
/// If `require_word_start` is true (prefix mode), the match must start at a
/// word/CJK boundary.
pub fn findNormalizedMatch(
    haystack: []const u8,
    needle: []const u8,
    require_word_start: bool,
    start_from: usize,
) ?MatchSpan {
    // Decode and normalize needle into a small stack buffer (up to 128 codepoints).
    var needle_cps: [128]u21 = undefined;
    var needle_len: usize = 0;
    var npos: usize = 0;
    var last_was_sep = true;
    while (npos < needle.len and needle_len < needle_cps.len) {
        const d = decodeUtf8At(needle, npos);
        if (d.byte_len == 0) break;
        npos += d.byte_len;
        const f = foldCodepoint(d.cp);
        const cls = classify(f);
        if (cls == .separator) {
            if (!last_was_sep) {
                needle_cps[needle_len] = ' ';
                needle_len += 1;
                last_was_sep = true;
            }
        } else {
            needle_cps[needle_len] = f;
            needle_len += 1;
            last_was_sep = false;
        }
    }
    while (needle_len > 0 and needle_cps[needle_len - 1] == ' ') {
        needle_len -= 1;
    }
    if (needle_len == 0) return null;

    var pos: usize = start_from;
    var prev_cls: CharClass = .separator;
    if (start_from > 0) {
        // Determine class of character immediately preceding start_from.
        var back = start_from - 1;
        while (back > 0 and (haystack[back] & 0xC0) == 0x80) : (back -= 1) {}
        const prev_d = decodeUtf8At(haystack, back);
        prev_cls = classify(foldCodepoint(prev_d.cp));
    }

    const first_needle_cls = classify(needle_cps[0]);

    while (pos < haystack.len) {
        const d0 = decodeUtf8At(haystack, pos);
        if (d0.byte_len == 0) break;
        const f0 = foldCodepoint(d0.cp);
        const cls0 = classify(f0);

        const at_boundary = !require_word_start or
            (prev_cls == .separator) or
            (first_needle_cls == .cjk) or
            (prev_cls != cls0);

        if (at_boundary and f0 == needle_cps[0]) {
            if (matchAt(haystack, pos, needle_cps[0..needle_len])) |end_pos| {
                return .{
                    .byte_offset = @intCast(pos),
                    .byte_len = @intCast(end_pos - pos),
                };
            }
        }

        prev_cls = cls0;
        pos += d0.byte_len;
    }
    return null;
}

fn matchAt(haystack: []const u8, start_pos: usize, needle_cps: []const u21) ?usize {
    var hpos = start_pos;
    var ni: usize = 0;
    while (ni < needle_cps.len) {
        if (hpos >= haystack.len) return null;
        const want = needle_cps[ni];
        if (want == ' ') {
            var saw_sep = false;
            while (hpos < haystack.len) {
                const d = decodeUtf8At(haystack, hpos);
                if (d.byte_len == 0) break;
                const cls = classify(foldCodepoint(d.cp));
                if (cls != .separator) break;
                saw_sep = true;
                hpos += d.byte_len;
            }
            if (!saw_sep) return null;
            ni += 1;
        } else {
            const d = decodeUtf8At(haystack, hpos);
            if (d.byte_len == 0) return null;
            if (foldCodepoint(d.cp) != want) return null;
            hpos += d.byte_len;
            ni += 1;
        }
    }
    return hpos;
}

pub const Snippet = struct {
    len: u16,
    match_start: u16,
    match_len: u16,
};

/// Extracts a UTF-8-aligned surrounding context snippet around
/// `text[match_offset .. match_offset + match_len]` into `out`, clamping cleanly
/// to valid UTF-8 codepoint boundaries and collapsing newlines/tabs to spaces.
pub fn extractSnippet(
    text: []const u8,
    match_offset: usize,
    match_len: usize,
    context_before: usize,
    out: []u8,
) Snippet {
    if (text.len == 0 or out.len == 0 or match_offset >= text.len) {
        return .{ .len = 0, .match_start = 0, .match_len = 0 };
    }
    const clamped_match_end = @min(text.len, match_offset + match_len);
    var start = if (match_offset > context_before) match_offset - context_before else 0;
    // Advance `start` to a valid UTF-8 lead byte.
    while (start < match_offset and (text[start] & 0xC0) == 0x80) : (start += 1) {}
    // Snap forward past a partial word at snippet start if we aren't at byte 0.
    if (start > 0 and start < match_offset) {
        var probe = start;
        const limit = @min(match_offset, start + 16);
        while (probe < limit) : (probe += 1) {
            if (text[probe] == ' ' or text[probe] == '\n' or text[probe] == '\t') {
                start = probe + 1;
                break;
            }
        }
    }

    var end = @min(text.len, start + out.len);
    if (end < clamped_match_end) {
        // Ensure the match itself fits as much as possible.
        start = if (clamped_match_end > out.len) clamped_match_end - out.len else 0;
        while (start < match_offset and (text[start] & 0xC0) == 0x80) : (start += 1) {}
        end = @min(text.len, start + out.len);
    }
    // Trim `end` back so we don't slice mid-UTF-8 sequence.
    if (end < text.len) {
        while (end > start and (text[end] & 0xC0) == 0x80) : (end -= 1) {}
    }

    var written: usize = 0;
    var pos = start;
    var match_start_in_out: usize = 0;
    var match_end_in_out: usize = 0;
    var recorded_start = false;

    while (pos < end and written < out.len) {
        if (!recorded_start and pos >= match_offset) {
            match_start_in_out = written;
            recorded_start = true;
        }
        const b = text[pos];
        if (b == '\n' or b == '\r' or b == '\t') {
            out[written] = ' ';
        } else {
            out[written] = b;
        }
        written += 1;
        pos += 1;
        if (pos <= clamped_match_end) {
            match_end_in_out = written;
        }
    }
    if (!recorded_start) {
        match_start_in_out = written;
        match_end_in_out = written;
    }
    if (match_end_in_out < match_start_in_out) {
        match_end_in_out = match_start_in_out;
    }

    return .{
        .len = @intCast(written),
        .match_start = @intCast(match_start_in_out),
        .match_len = @intCast(match_end_in_out - match_start_in_out),
    };
}

test "tokenizer emits Latin prefix2, trigrams, and CJK bigrams without collisions" {
    var tok = Tokenizer.init("Quantum 東京駅前");
    var keys: [16]u64 = undefined;
    var n: usize = 0;
    while (tok.next()) |t| {
        keys[n] = t.key;
        n += 1;
    }
    // "quantum": prefix2("qu") + 5 trigrams (qua, uan, ant, ntu, tum) = 6
    // "東京駅前": 3 CJK bigrams (東京, 京駅, 駅前) = 3
    try std.testing.expectEqual(@as(usize, 9), n);
    try std.testing.expectEqual(packPrefix2('q', 'u'), keys[0]);
    try std.testing.expectEqual(packTrigram('q', 'u', 'a'), keys[1]);
    try std.testing.expectEqual(packTrigram('t', 'u', 'm'), keys[5]);
    try std.testing.expectEqual(packCjkBigram(0x6771, 0x4EAC), keys[6]);
    try std.testing.expectEqual(packCjkBigram(0x4EAC, 0x99C5), keys[7]);
    try std.testing.expectEqual(packCjkBigram(0x99C5, 0x524D), keys[8]);
}

test "findNormalizedMatch handles multi-line phrase, case folding, and prefix boundaries" {
    const text = "Chapter 1:\nQuantum   Entanglement\nin optical lattices. 東 京駅前図書館.";
    const m1 = findNormalizedMatch(text, "quantum entanglement", false, 0).?;
    try std.testing.expectEqualStrings("Quantum   Entanglement", text[m1.byte_offset .. m1.byte_offset + m1.byte_len]);

    // Prefix mode requires word boundary: "tang" must NOT match inside "Entanglement".
    try std.testing.expect(findNormalizedMatch(text, "tang", true, 0) == null);
    // Prefix mode matches "entang" at start of "Entanglement".
    const m2 = findNormalizedMatch(text, "entang", true, 0).?;
    try std.testing.expectEqualStrings("Entang", text[m2.byte_offset .. m2.byte_offset + m2.byte_len]);

    // CJK match.
    const m3 = findNormalizedMatch(text, "京駅前", false, 0).?;
    try std.testing.expectEqualStrings("京駅前", text[m3.byte_offset .. m3.byte_offset + m3.byte_len]);
}

test "extractSnippet preserves valid UTF-8 boundaries around CJK match" {
    const text = "序章：これは電子書籍リーダーの高速全文検索テストです。";
    const m = findNormalizedMatch(text, "電子書籍", false, 0).?;
    var buf: [40]u8 = undefined;
    const sn = extractSnippet(text, m.byte_offset, m.byte_len, 12, &buf);
    try std.testing.expect(std.unicode.utf8ValidateSlice(buf[0..sn.len]));
    try std.testing.expectEqualStrings(
        "電子書籍",
        buf[sn.match_start .. sn.match_start + sn.match_len],
    );
}

test "inline tokenizer packed key namespaces are disjoint and matchAt folds separators" {
    const p2 = packPrefix2('a', 'b');
    const s1 = packShortWord1('a');
    const cjk = packCjkUnigram(0x4E2D);
    try std.testing.expect(p2 != s1);
    try std.testing.expect(s1 != cjk);
    try std.testing.expect(p2 != cjk);

    const needle = [_]u21{ 'h', 'e', 'l', 'l', 'o', ' ', 'w', 'o', 'r', 'l', 'd' };
    try std.testing.expect(matchAt("Hello,\t  WORLD!", 0, &needle) != null);
    try std.testing.expect(matchAt("HelloWorld", 0, &needle) == null);
}

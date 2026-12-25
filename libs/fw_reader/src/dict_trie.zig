//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1797: Offline tap-to-define dictionary lookup engine backed by a
//! compact StarDict/JMdict-style compressed prefix (radix) trie (`RAD1` binary
//! format) supporting zero-copy flash-XIP reads for English and Japanese.
//! Tag: [Ring 2 / App Lib] {World: NS}

const std = @import("std");
const fmt = @import("format.zig");

/// Magic bytes identifying an RA8 Dictionary v1 (`RAD1`) binary image.
pub const k_magic: [4]u8 = .{ 'R', 'A', 'D', '1' };
pub const k_version: u16 = 1;
pub const k_header_bytes: usize = 32;
pub const k_node_bytes: usize = 16;
pub const k_no_def: u32 = 0xFFFF_FFFF;

/// Dictionary language mode controlling normalization and tap-to-define fallback.
pub const DictLanguage = enum(u8) {
    en = 0,
    ja = 1,
    multi = 2,
};

/// Compact part-of-speech tag compatible with StarDict and JMdict categories.
pub const PartOfSpeech = enum(u8) {
    unknown = 0,
    noun = 1,
    verb = 2,
    adjective = 3,
    adverb = 4,
    particle = 5,
    expression = 6,
    pronoun = 7,
    conjunction = 8,
    kanji = 9,

    pub fn label(self: PartOfSpeech) []const u8 {
        return switch (self) {
            .unknown => "other",
            .noun => "n.",
            .verb => "v.",
            .adjective => "adj.",
            .adverb => "adv.",
            .particle => "part.",
            .expression => "expr.",
            .pronoun => "pron.",
            .conjunction => "conj.",
            .kanji => "kanji",
        };
    }
};

/// Error set for dictionary building and opening.
pub const DictError = error{
    InvalidMagic,
    UnsupportedVersion,
    TruncatedImage,
    CorruptCrc,
    CorruptLayout,
    EmptyKey,
    KeyTooLong,
    NodePoolFull,
    LabelPoolFull,
    OutputBufferTooSmall,
};

/// Input record consumed by `TrieBuilder` when compiling a `RAD1` image.
pub const DictEntry = struct {
    headword: []const u8,
    reading: []const u8 = "",
    pos: PartOfSpeech = .noun,
    freq_rank: u16 = 0,
    gloss: []const u8,
};

/// Zero-copy definition view returned from a `Dictionary` lookup.
pub const Definition = struct {
    matched_len: usize = 0,
    pos: PartOfSpeech = .unknown,
    freq_rank: u16 = 0,
    reading: []const u8 = "",
    gloss: []const u8 = "",
};

/// Prefix-search match storing the reconstructed headword inline plus its definition.
pub const PrefixMatch = struct {
    headword_buf: [96]u8 = @splat(0),
    headword_len: u8 = 0,
    def: Definition = .{},

    pub fn headword(self: *const PrefixMatch) []const u8 {
        return self.headword_buf[0..self.headword_len];
    }
};

/// Parsed `RAD1` header metadata.
pub const DictHeader = struct {
    version: u16,
    language: DictLanguage,
    case_fold_ascii: bool,
    entry_count: u32,
    node_count: u32,
    edge_pool_offset: u32,
    def_pool_offset: u32,
    total_bytes: u32,
    crc32: u32,
};

const DiskNode = struct {
    edge_off: u32,
    edge_len: u16,
    child_count: u16,
    first_child: u32,
    def_off: u32,
};

pub fn readU16Le(buf: []const u8, off: usize) u16 {
    return std.mem.readInt(u16, buf[off..][0..2], .little);
}

pub fn readU32Le(buf: []const u8, off: usize) u32 {
    return std.mem.readInt(u32, buf[off..][0..4], .little);
}

pub fn writeU16Le(buf: []u8, off: usize, val: u16) void {
    std.mem.writeInt(u16, buf[off..][0..2], val, .little);
}

pub fn writeU32Le(buf: []u8, off: usize, val: u32) void {
    std.mem.writeInt(u32, buf[off..][0..4], val, .little);
}

/// Compute `RAD1` image CRC-32 covering header `[0..28]` and body `[32..len]`.
pub fn computeImageCrc(blob: []const u8) u32 {
    const c1 = fmt.crc32Update(0, blob[0..28]);
    return fmt.crc32Update(c1, blob[32..]);
}

/// Read-only zero-copy compressed prefix trie dictionary (flash-XIP / OSPI safe).
pub const Dictionary = struct {
    blob: []const u8,
    header: DictHeader,

    /// Validate header magic, version, bounds, and CRC-32; returns zero-copy handle.
    pub fn open(blob: []const u8) DictError!Dictionary {
        if (blob.len < k_header_bytes) return error.TruncatedImage;
        if (!std.mem.eql(u8, blob[0..4], &k_magic)) return error.InvalidMagic;

        const version = readU16Le(blob, 4);
        if (version != k_version) return error.UnsupportedVersion;

        const lang_raw = blob[6];
        if (lang_raw > @backingInt(DictLanguage.multi)) return error.CorruptLayout;

        const hdr: DictHeader = .{
            .version = version,
            .language = @fromBackingInt(@intCast(lang_raw)),
            .case_fold_ascii = (blob[7] & 1) != 0,
            .entry_count = readU32Le(blob, 8),
            .node_count = readU32Le(blob, 12),
            .edge_pool_offset = readU32Le(blob, 16),
            .def_pool_offset = readU32Le(blob, 20),
            .total_bytes = readU32Le(blob, 24),
            .crc32 = readU32Le(blob, 28),
        };

        if (hdr.total_bytes > blob.len or hdr.total_bytes < k_header_bytes) return error.TruncatedImage;
        const active = blob[0..hdr.total_bytes];
        const nodes_bytes = std.math.mul(usize, @as(usize, hdr.node_count), k_node_bytes) catch return error.CorruptLayout;
        const nodes_end = std.math.add(usize, k_header_bytes, nodes_bytes) catch return error.CorruptLayout;
        if (hdr.node_count == 0 or nodes_end > hdr.edge_pool_offset) return error.CorruptLayout;
        if (hdr.edge_pool_offset > hdr.def_pool_offset or hdr.def_pool_offset > hdr.total_bytes) {
            return error.CorruptLayout;
        }
        if (computeImageCrc(active) != hdr.crc32) return error.CorruptCrc;

        return .{ .blob = active, .header = hdr };
    }

    /// Exact headword lookup (ASCII case-folded when configured in header).
    pub fn lookupExact(self: Dictionary, word: []const u8, out: *Definition) bool {
        if (word.len == 0 or word.len > 96) return false;
        var norm_buf: [96]u8 = undefined;
        const key = self.normalizeKey(word, &norm_buf);

        var node_idx: u32 = 0;
        var pos: usize = 0;
        while (pos < key.len) {
            const child_idx = self.findChildByFirstByte(node_idx, key[pos]) orelse return false;
            const child = self.readNode(child_idx);
            const label = self.edgeLabel(child);
            if (key.len - pos < label.len) return false;
            if (!std.mem.eql(u8, key[pos .. pos + label.len], label)) return false;
            pos += label.len;
            node_idx = child_idx;
        }
        const final_node = self.readNode(node_idx);
        return self.decodeDef(final_node.def_off, key.len, out);
    }

    /// Longest-prefix match starting at byte 0 of `text` (essential for Japanese text).
    pub fn lookupLongestPrefix(self: Dictionary, text: []const u8, out: *Definition) bool {
        if (text.len == 0) return false;
        const cap_len = @min(text.len, 96);
        var norm_buf: [96]u8 = undefined;
        const key = self.normalizeKey(text[0..cap_len], &norm_buf);

        var best_def: Definition = .{};
        var found = false;
        var node_idx: u32 = 0;
        var pos: usize = 0;

        while (pos < key.len) {
            const child_idx = self.findChildByFirstByte(node_idx, key[pos]) orelse break;
            const child = self.readNode(child_idx);
            const label = self.edgeLabel(child);
            if (key.len - pos < label.len) break;
            if (!std.mem.eql(u8, key[pos .. pos + label.len], label)) break;
            pos += label.len;
            node_idx = child_idx;
            if (child.def_off != k_no_def) {
                if (self.decodeDef(child.def_off, pos, &best_def)) {
                    found = true;
                }
            }
        }
        if (found) out.* = best_def;
        return found;
    }

    /// High-level tap-to-define resolution: strips punctuation, tries exact match,
    /// then applies EN de-inflection or JA longest-prefix / polite-form stemming.
    pub fn lookupTap(self: Dictionary, raw_text: []const u8, out: *Definition) bool {
        const cleaned = trimTapPunctuation(raw_text);
        if (cleaned.len == 0) return false;
        if (self.lookupExact(cleaned, out)) return true;

        if (self.header.language == .en or self.header.language == .multi) {
            if (self.lookupEnglishStem(cleaned, out)) return true;
        }
        if (self.header.language == .ja or self.header.language == .multi) {
            if (self.lookupJapaneseStem(cleaned, out)) return true;
            if (self.lookupLongestPrefix(cleaned, out)) return true;
        }
        return false;
    }

    /// Collect up to `out_matches.len` entries beginning with `prefix`.
    pub fn prefixSearch(self: Dictionary, prefix: []const u8, out_matches: []PrefixMatch) usize {
        if (out_matches.len == 0 or prefix.len > 96) return 0;
        var norm_buf: [96]u8 = undefined;
        const key = self.normalizeKey(prefix, &norm_buf);

        var path_buf: [96]u8 = @splat(0);
        var path_len: usize = 0;
        var node_idx: u32 = 0;
        var pos: usize = 0;

        while (pos < key.len) {
            const child_idx = self.findChildByFirstByte(node_idx, key[pos]) orelse return 0;
            const child = self.readNode(child_idx);
            const label = self.edgeLabel(child);
            const rem = key.len - pos;
            const cmp_len = @min(rem, label.len);
            if (!std.mem.eql(u8, key[pos .. pos + cmp_len], label[0..cmp_len])) return 0;
            if (path_len + label.len > path_buf.len) return 0;
            @memcpy(path_buf[path_len .. path_len + label.len], label);
            path_len += label.len;
            pos += cmp_len;
            node_idx = child_idx;
        }

        var count: usize = 0;
        self.collectSubtree(node_idx, &path_buf, path_len, out_matches, &count);
        return count;
    }

    fn collectSubtree(
        self: Dictionary,
        root_idx: u32,
        path_buf: *[96]u8,
        root_path_len: usize,
        out_matches: []PrefixMatch,
        count: *usize,
    ) void {
        const Frame = struct { node_idx: u32, parent_len: usize, apply_label: bool };
        var stack: [64]Frame = undefined;
        var sp: usize = 0;
        stack[sp] = .{ .node_idx = root_idx, .parent_len = root_path_len, .apply_label = false };
        sp += 1;
        var visits: usize = 0;
        while (sp > 0 and count.* < out_matches.len and visits < 4096) {
            visits += 1;
            sp -= 1;
            const frame = stack[sp];
            const node = self.readNode(frame.node_idx);
            var plen = frame.parent_len;
            if (frame.apply_label) {
                const label = self.edgeLabel(node);
                if (label.len > path_buf.len - plen) continue;
                @memcpy(path_buf[plen .. plen + label.len], label);
                plen += label.len;
            }
            if (node.def_off != k_no_def) {
                var def: Definition = .{};
                if (self.decodeDef(node.def_off, plen, &def)) {
                    var m: PrefixMatch = .{ .headword_len = @intCast(plen), .def = def };
                    @memcpy(m.headword_buf[0..plen], path_buf[0..plen]);
                    out_matches[count.*] = m;
                    count.* += 1;
                    if (count.* >= out_matches.len) return;
                }
            }
            var c: u32 = node.child_count;
            while (c > 0) {
                c -= 1;
                const child_idx = std.math.add(u32, node.first_child, c) catch continue;
                if (child_idx >= self.header.node_count) continue;
                if (sp >= stack.len) break;
                stack[sp] = .{ .node_idx = child_idx, .parent_len = plen, .apply_label = true };
                sp += 1;
            }
        }
    }

    fn lookupEnglishStem(self: Dictionary, word: []const u8, out: *Definition) bool {
        if (word.len == 0 or word.len > 96) return false;
        var stem_buf: [96]u8 = undefined;
        const norm = self.normalizeKey(word, &stem_buf);

        if (norm.len > 2 and std.mem.endsWith(u8, norm, "'s")) {
            if (self.lookupExact(norm[0 .. norm.len - 2], out)) return true;
        }
        if (norm.len > 4 and (std.mem.endsWith(u8, norm, "ies") or std.mem.endsWith(u8, norm, "ied"))) {
            var alt: [96]u8 = undefined;
            const base = norm.len - 3;
            @memcpy(alt[0..base], norm[0..base]);
            alt[base] = 'y';
            if (self.lookupExact(alt[0 .. base + 1], out)) return true;
        }
        const suffixes = [_][]const u8{ "s", "es", "ed", "d", "ing", "er", "est", "ly" };
        for (suffixes) |sfx| {
            if (norm.len > sfx.len + 2 and std.mem.endsWith(u8, norm, sfx)) {
                const stem = norm[0 .. norm.len - sfx.len];
                if (self.lookupExact(stem, out)) return true;
                if (std.mem.eql(u8, sfx, "ing") or std.mem.eql(u8, sfx, "ed")) {
                    var with_e: [96]u8 = undefined;
                    if (stem.len + 1 <= with_e.len) {
                        @memcpy(with_e[0..stem.len], stem);
                        with_e[stem.len] = 'e';
                        if (self.lookupExact(with_e[0 .. stem.len + 1], out)) return true;
                    }
                }
            }
        }
        return false;
    }

    fn lookupJapaneseStem(self: Dictionary, word: []const u8, out: *Definition) bool {
        const Rule = struct { sfx: []const u8, repl: []const u8 };
        const rules = [_]Rule{
            .{ .sfx = "ました", .repl = "る" },
            .{ .sfx = "ました", .repl = "む" },
            .{ .sfx = "ました", .repl = "く" },
            .{ .sfx = "ます", .repl = "る" },
            .{ .sfx = "ます", .repl = "む" },
            .{ .sfx = "ます", .repl = "く" },
            .{ .sfx = "ません", .repl = "る" },
            .{ .sfx = "かった", .repl = "い" },
            .{ .sfx = "く", .repl = "い" },
            .{ .sfx = "て", .repl = "る" },
        };
        const godan_i_to_u = [_]Rule{
            .{ .sfx = "み", .repl = "む" },
            .{ .sfx = "き", .repl = "く" },
            .{ .sfx = "し", .repl = "す" },
            .{ .sfx = "ち", .repl = "つ" },
            .{ .sfx = "り", .repl = "る" },
        };

        for (rules) |rule| {
            if (word.len > rule.sfx.len and std.mem.endsWith(u8, word, rule.sfx)) {
                const stem = word[0 .. word.len - rule.sfx.len];
                if (self.tryReplaceSuffix(stem, "", rule.repl, out)) return true;
                for (godan_i_to_u) |g| {
                    if (self.tryReplaceSuffix(stem, g.sfx, g.repl, out)) return true;
                }
            }
        }
        return false;
    }

    fn tryReplaceSuffix(self: Dictionary, word: []const u8, strip: []const u8, append: []const u8, out: *Definition) bool {
        if (word.len <= strip.len or !std.mem.endsWith(u8, word, strip)) return false;
        const root = word[0 .. word.len - strip.len];
        var cand: [96]u8 = undefined;
        if (root.len + append.len > cand.len) return false;
        @memcpy(cand[0..root.len], root);
        @memcpy(cand[root.len .. root.len + append.len], append);
        return self.lookupExact(cand[0 .. root.len + append.len], out);
    }

    fn normalizeKey(self: Dictionary, word: []const u8, buf: *[96]u8) []const u8 {
        const capped = word[0..@min(word.len, buf.len)];
        if (!self.header.case_fold_ascii) return capped;
        for (capped, 0..) |b, i| {
            buf[i] = fmt.asciiLower(b);
        }
        return buf[0..capped.len];
    }

    fn readNode(self: Dictionary, idx: u32) DiskNode {
        const off: usize = k_header_bytes + @as(usize, idx) * k_node_bytes;
        return .{
            .edge_off = readU32Le(self.blob, off),
            .edge_len = readU16Le(self.blob, off + 4),
            .child_count = readU16Le(self.blob, off + 6),
            .first_child = readU32Le(self.blob, off + 8),
            .def_off = readU32Le(self.blob, off + 12),
        };
    }

    fn edgeLabel(self: Dictionary, node: DiskNode) []const u8 {
        if (node.edge_len == 0) return "";
        const start = std.math.add(usize, @as(usize, self.header.edge_pool_offset), node.edge_off) catch return "";
        const end = std.math.add(usize, start, node.edge_len) catch return "";
        if (end > self.header.def_pool_offset) return "";
        return self.blob[start..end];
    }

    fn findChildByFirstByte(self: Dictionary, parent_idx: u32, target: u8) ?u32 {
        const parent = self.readNode(parent_idx);
        if (parent.child_count == 0) return null;
        var lo: u32 = 0;
        var hi: u32 = parent.child_count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const child_idx = std.math.add(u32, parent.first_child, mid) catch return null;
            if (child_idx >= self.header.node_count) return null;
            const child = self.readNode(child_idx);
            const label = self.edgeLabel(child);
            if (label.len == 0) return null;
            const b = label[0];
            if (b == target) return child_idx;
            if (b < target) {
                lo = mid + 1;
            } else {
                hi = mid;
            }
        }
        return null;
    }

    fn decodeDef(self: Dictionary, def_off: u32, matched_len: usize, out: *Definition) bool {
        if (def_off == k_no_def) return false;
        const base = std.math.add(usize, @as(usize, self.header.def_pool_offset), def_off) catch return false;
        if (base > self.blob.len or self.blob.len - base < 6) return false;
        const pos_raw = self.blob[base];
        const freq = readU16Le(self.blob, base + 1);
        const reading_len: usize = self.blob[base + 3];
        const gloss_len: usize = readU16Le(self.blob, base + 4);
        const reading_start = base + 6;
        if (reading_len > self.blob.len - reading_start) return false;
        const gloss_start = reading_start + reading_len;
        if (gloss_len > self.blob.len - gloss_start) return false;
        const gloss_end = gloss_start + gloss_len;

        out.* = .{
            .matched_len = matched_len,
            .pos = if (pos_raw <= @backingInt(PartOfSpeech.kanji)) @fromBackingInt(@intCast(pos_raw)) else .unknown,
            .freq_rank = freq,
            .reading = self.blob[reading_start..gloss_start],
            .gloss = self.blob[gloss_start..gloss_end],
        };
        return true;
    }
};

fn trimTapPunctuation(raw: []const u8) []const u8 {
    var s = raw;
    while (s.len > 0 and isAsciiPunctOrSpace(s[0])) s = s[1..];
    while (s.len > 0 and isAsciiPunctOrSpace(s[s.len - 1])) s = s[0 .. s.len - 1];
    const cjk_open = [_][]const u8{ "「", "『", "（", "【", "《" };
    const cjk_close = [_][]const u8{ "」", "』", "）", "】", "》", "。", "、", "！", "？" };
    for (cjk_open) |p| {
        if (std.mem.startsWith(u8, s, p)) s = s[p.len..];
    }
    for (cjk_close) |p| {
        if (std.mem.endsWith(u8, s, p)) s = s[0 .. s.len - p.len];
    }
    return s;
}

fn isAsciiPunctOrSpace(b: u8) bool {
    return switch (b) {
        ' ', '\t', '\r', '\n', '.', ',', '!', '?', ';', ':', '"', '\'', '(', ')', '[', ']', '{', '}', '<', '>' => true,
        else => false,
    };
}

pub const TrieBuilder = @import("dict_builder.zig").TrieBuilder;

test "Dictionary rejects invalid magic and truncated image" {
    try std.testing.expectError(error.TruncatedImage, Dictionary.open("RAD1"));
    var bad: [64]u8 = @splat(0);
    @memcpy(bad[0..4], "NOPE");
    try std.testing.expectError(error.InvalidMagic, Dictionary.open(&bad));
}

test "inline dict_trie trimTapPunctuation strips ASCII and CJK delimiters" {
    try std.testing.expect(isAsciiPunctOrSpace('('));
    try std.testing.expect(!isAsciiPunctOrSpace('A'));
    try std.testing.expectEqualStrings("book", trimTapPunctuation("  (\"book!\")  "));
    try std.testing.expectEqualStrings("word", trimTapPunctuation("\xe3\x80\x8cword\xe3\x80\x8d"));
    try std.testing.expectEqualStrings("", trimTapPunctuation("...  "));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Liang hyphenation engine with compact binary Trie dictionaries (RA8FW-1774).
//!
//! Pure freestanding Zig, zero heap allocation. Implements Franklin Mark Liang's
//! TeX hyphenation algorithm over flat ROM/flash-friendly binary Trie blobs
//! (`"HYP1"` format), with comptime-compiled built-in dictionaries for English
//! (`en_US`), German (`de_DE`), French (`fr_FR`), and Spanish (`es_ES`), plus
//! runtime compilation (`compilePatterns`) and arbitrary binary dictionary loading.

const std = @import("std");

pub const magic = [4]u8{ 'H', 'Y', 'P', '1' };
pub const format_version: u8 = 1;
pub const header_size: usize = 20;
pub const node_size: usize = 8;
pub const max_word_bytes: usize = 120;
pub const max_pattern_bytes: usize = 64;

pub const Error = error{
    InvalidHeader,
    UnsupportedVersion,
    TruncatedData,
    BufferTooSmall,
    TooManyNodes,
    InvalidPattern,
};

/// Exception word with explicit hyphen byte offsets (e.g. "man-u-script").
pub const Exception = struct {
    word: []const u8,
    breaks: []const u8,
};

/// Parsed zero-heap handle to a compact binary Trie hyphenation dictionary.
pub const HyphenDict = struct {
    lang: [4]u8,
    left_hyphen_min: u8,
    right_hyphen_min: u8,
    node_count: u32,
    nodes: []const u8,
    values: []const u8,
    exceptions: []const Exception = &.{},

    /// Validate and parse a `"HYP1"` binary Trie dictionary slice (zero copy).
    pub fn parse(data: []const u8) Error!HyphenDict {
        if (data.len < header_size) return error.TruncatedData;
        if (!std.mem.eql(u8, data[0..4], &magic)) return error.InvalidHeader;
        if (data[4] != format_version) return error.UnsupportedVersion;
        const left_min = data[5];
        const right_min = data[6];
        var lang: [4]u8 = undefined;
        @memcpy(&lang, data[8..12]);
        const node_count = readU32Le(data[12..16]);
        const val_len = readU32Le(data[16..20]);
        if (node_count == 0) return error.InvalidHeader;

        const nodes_bytes = std.math.mul(usize, @as(usize, node_count), node_size) catch return error.TruncatedData;
        const val_start = std.math.add(usize, header_size, nodes_bytes) catch return error.TruncatedData;
        const total = std.math.add(usize, val_start, @as(usize, val_len)) catch return error.TruncatedData;
        if (total > data.len) return error.TruncatedData;

        return .{
            .lang = lang,
            .left_hyphen_min = if (left_min == 0) 2 else left_min,
            .right_hyphen_min = if (right_min == 0) 2 else right_min,
            .node_count = node_count,
            .nodes = data[header_size..val_start],
            .values = data[val_start..total],
        };
    }

    /// Find valid hyphenation byte offsets within UTF-8 `word`.
    /// Writes strictly increasing byte offsets `off` (`0 < off < word.len`) into
    /// `out_breaks` and returns the number of hyphenation points found.
    pub fn hyphenate(self: HyphenDict, word: []const u8, out_breaks: []u16) usize {
        if (word.len == 0 or word.len > max_word_bytes or out_breaks.len == 0) return 0;

        // Lowercase into stack buffer wrapped in Liang sentinels: `.word.`
        var lower_buf: [max_word_bytes + 2]u8 = undefined;
        var orig_map: [max_word_bytes + 2]u16 = undefined;
        lower_buf[0] = '.';
        orig_map[0] = 0;

        var dst: usize = 1;
        var src: usize = 0;
        var char_count: usize = 0;
        while (src < word.len) {
            const cp_len = utf8SeqLen(word[src]);
            if (cp_len > word.len - src) return 0;
            const folded = foldUtf8Char(word[src .. src + cp_len]);
            if (folded.len + 1 > lower_buf.len - dst) return 0;
            for (0..folded.len) |k| {
                lower_buf[dst + k] = folded.bytes[k];
                orig_map[dst + k] = @intCast(src);
            }
            dst += folded.len;
            src += cp_len;
            char_count += 1;
        }
        if (char_count < @as(usize, self.left_hyphen_min) + @as(usize, self.right_hyphen_min)) {
            return 0;
        }
        lower_buf[dst] = '.';
        orig_map[dst] = @intCast(word.len);
        const padded = lower_buf[0 .. dst + 1];

        // Check explicit exception dictionary first.
        const lowered_word = padded[1..dst];
        for (self.exceptions) |ex| {
            if (std.mem.eql(u8, ex.word, lowered_word)) {
                var written: usize = 0;
                for (ex.breaks) |b| {
                    if (written >= out_breaks.len) break;
                    if (b > 0 and b < word.len) {
                        out_breaks[written] = b;
                        written += 1;
                    }
                }
                return written;
            }
        }

        // Liang priority vector indexed by byte offset in `padded`.
        var levels: [max_word_bytes + 3]u8 = @splat(0);

        for (0..padded.len) |start| {
            var node_idx: u32 = 0;
            var pos = start;
            while (pos < padded.len) : (pos += 1) {
                const next_idx = self.findChild(node_idx, padded[pos]) orelse break;
                node_idx = next_idx;
                self.applyNodeValues(node_idx, start, &levels);
            }
        }

        // Collect odd priorities at valid UTF-8 codepoint boundaries honoring
        // `left_hyphen_min` and `right_hyphen_min` in Unicode characters.
        var count: usize = 0;
        var cp_idx: usize = 0;
        var byte_pos: usize = 1;
        while (byte_pos < dst) {
            const c_len = utf8SeqLen(padded[byte_pos]);
            if (c_len > dst - byte_pos) break;
            if (cp_idx >= self.left_hyphen_min and cp_idx + self.right_hyphen_min <= char_count) {
                if ((levels[byte_pos] & 1) == 1) {
                    const orig_off = orig_map[byte_pos];
                    if (orig_off > 0 and orig_off < word.len) {
                        if (count < out_breaks.len) {
                            out_breaks[count] = orig_off;
                            count += 1;
                        }
                    }
                }
            }
            byte_pos += c_len;
            cp_idx += 1;
        }
        return count;
    }

    fn findChild(self: HyphenDict, parent_idx: u32, key_byte: u8) ?u32 {
        if (parent_idx >= self.node_count) return null;
        const p_off = @as(usize, parent_idx) * node_size;
        const child_count: u32 = self.nodes[p_off + 2];
        if (child_count == 0) return null;
        const first_child: u32 = readU16Le(self.nodes[p_off + 4 .. p_off + 6]);
        if (first_child > self.node_count or child_count > self.node_count - first_child) return null;

        var lo: u32 = 0;
        var hi: u32 = child_count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const c_idx = first_child + mid;
            const b = self.nodes[@as(usize, c_idx) * node_size];
            if (b < key_byte) {
                lo = mid + 1;
            } else if (b > key_byte) {
                hi = mid;
            } else {
                return c_idx;
            }
        }
        return null;
    }

    fn applyNodeValues(self: HyphenDict, node_idx: u32, start: usize, levels: *[max_word_bytes + 3]u8) void {
        if (node_idx >= self.node_count) return;
        const off = @as(usize, node_idx) * node_size;
        const val_len: usize = self.nodes[off + 1];
        if (val_len == 0) return;
        const val_off: usize = readU16Le(self.nodes[off + 6 .. off + 8]);
        if (val_off > self.values.len or val_len > self.values.len - val_off) return;
        const slice = self.values[val_off .. val_off + val_len];
        for (slice) |packed_val| {
            const rel_pos: usize = packed_val >> 4;
            const prio: u8 = packed_val & 0x0F;
            const target = start + rel_pos;
            if (target < levels.len and prio > levels[target]) {
                levels[target] = prio;
            }
        }
    }
};

// Zero-heap / comptime-compatible binary Trie compiler

const ParsedPattern = struct {
    key: [max_pattern_bytes]u8 = @splat(0),
    key_len: u8 = 0,
    vals: [16]u8 = @splat(0),
    val_len: u8 = 0,

    fn keySlice(self: *const ParsedPattern) []const u8 {
        return self.key[0..self.key_len];
    }
};

fn parsePattern(raw: []const u8) Error!ParsedPattern {
    var out = ParsedPattern{};
    var pos: usize = 0;
    for (raw) |c| {
        if (c >= '0' and c <= '9') {
            const prio: u8 = c - '0';
            if (prio > 0 and pos <= 15) {
                if (out.val_len >= out.vals.len) return error.InvalidPattern;
                out.vals[out.val_len] = @as(u8, @intCast(pos << 4)) | prio;
                out.val_len += 1;
            }
        } else {
            if (pos >= max_pattern_bytes) return error.InvalidPattern;
            out.key[pos] = c;
            pos += 1;
        }
    }
    if (pos == 0) return error.InvalidPattern;
    out.key_len = @intCast(pos);
    return out;
}

/// Compile TeX/Liang pattern strings (e.g. `".ach4"`, `"hy3ph"`) into a compact
/// `"HYP1"` binary Trie inside `out_buf`. Zero heap allocation; works at both
/// comptime and runtime. Returns exact byte length written.
pub fn compilePatterns(
    lang: [4]u8,
    left_min: u8,
    right_min: u8,
    patterns: []const []const u8,
    out_buf: []u8,
) Error!usize {
    const max_pats = 1024;
    const max_nodes = 4096;
    if (patterns.len > max_pats) return error.TooManyNodes;

    var parsed: [max_pats]ParsedPattern = undefined;
    var count: usize = 0;
    for (patterns) |raw| {
        if (raw.len == 0) continue;
        parsed[count] = try parsePattern(raw);
        count += 1;
    }

    // Insertion sort by key bytes so BFS groups children in sorted byte order.
    var i: usize = 1;
    while (i < count) : (i += 1) {
        const cur = parsed[i];
        var j = i;
        while (j > 0 and std.mem.order(u8, cur.keySlice(), parsed[j - 1].keySlice()) == .lt) : (j -= 1) {
            parsed[j] = parsed[j - 1];
        }
        parsed[j] = cur;
    }

    // Merge duplicate keys (keep maximum priority per position if repeated).
    var unique_count: usize = 0;
    for (0..count) |idx| {
        if (unique_count > 0 and std.mem.eql(u8, parsed[unique_count - 1].keySlice(), parsed[idx].keySlice())) {
            for (0..parsed[idx].val_len) |v| {
                if (parsed[unique_count - 1].val_len < parsed[unique_count - 1].vals.len) {
                    parsed[unique_count - 1].vals[parsed[unique_count - 1].val_len] = parsed[idx].vals[v];
                    parsed[unique_count - 1].val_len += 1;
                }
            }
        } else {
            parsed[unique_count] = parsed[idx];
            unique_count += 1;
        }
    }

    const QueueItem = struct {
        lo: u16,
        hi: u16,
        depth: u8,
        node_idx: u16,
    };
    const RawNode = struct {
        byte: u8 = 0,
        val_len: u8 = 0,
        child_count: u8 = 0,
        first_child: u16 = 0,
        val_off: u16 = 0,
    };

    var nodes: [max_nodes]RawNode = @splat(.{});
    var node_count: usize = 1; // index 0 = root
    var val_pool: [8192]u8 = undefined;
    var val_used: usize = 0;

    var queue: [max_nodes]QueueItem = undefined;
    var q_head: usize = 0;
    var q_tail: usize = 1;
    queue[0] = .{ .lo = 0, .hi = @intCast(unique_count), .depth = 0, .node_idx = 0 };

    while (q_head < q_tail) : (q_head += 1) {
        const item = queue[q_head];
        var p_idx: usize = item.lo;

        // Pattern terminating exactly at this node?
        if (p_idx < item.hi and parsed[p_idx].key_len == item.depth) {
            const vl = parsed[p_idx].val_len;
            if (vl > val_pool.len - val_used) return error.BufferTooSmall;
            nodes[item.node_idx].val_off = @intCast(val_used);
            nodes[item.node_idx].val_len = vl;
            @memcpy(val_pool[val_used .. val_used + vl], parsed[p_idx].vals[0..vl]);
            val_used += vl;
            p_idx += 1;
        }

        // Partition remaining patterns by byte at `item.depth`.
        const first_child = node_count;
        var child_cnt: usize = 0;
        while (p_idx < item.hi) {
            if (item.depth >= max_pattern_bytes) return error.InvalidPattern;
            const b = parsed[p_idx].key[item.depth];
            var group_end = p_idx + 1;
            while (group_end < item.hi and parsed[group_end].key[item.depth] == b) : (group_end += 1) {}

            if (node_count >= max_nodes or q_tail >= max_nodes) return error.TooManyNodes;
            const c_idx: u16 = @intCast(node_count);
            nodes[c_idx] = .{ .byte = b };
            node_count += 1;
            child_cnt += 1;

            queue[q_tail] = .{
                .lo = @intCast(p_idx),
                .hi = @intCast(group_end),
                .depth = item.depth + 1,
                .node_idx = c_idx,
            };
            q_tail += 1;
            p_idx = group_end;
        }
        if (child_cnt > 255) return error.TooManyNodes;
        nodes[item.node_idx].first_child = if (child_cnt > 0) @intCast(first_child) else 0;
        nodes[item.node_idx].child_count = @intCast(child_cnt);
    }

    const total_len = header_size + node_count * node_size + val_used;
    if (total_len > out_buf.len) return error.BufferTooSmall;

    @memcpy(out_buf[0..4], &magic);
    out_buf[4] = format_version;
    out_buf[5] = left_min;
    out_buf[6] = right_min;
    out_buf[7] = 0;
    @memcpy(out_buf[8..12], &lang);
    writeU32Le(out_buf[12..16], @intCast(node_count));
    writeU32Le(out_buf[16..20], @intCast(val_used));

    for (0..node_count) |ni| {
        const off = header_size + ni * node_size;
        out_buf[off + 0] = nodes[ni].byte;
        out_buf[off + 1] = nodes[ni].val_len;
        out_buf[off + 2] = nodes[ni].child_count;
        out_buf[off + 3] = 0;
        writeU16Le(out_buf[off + 4 .. off + 6], nodes[ni].first_child);
        writeU16Le(out_buf[off + 6 .. off + 8], nodes[ni].val_off);
    }
    const val_start = header_size + node_count * node_size;
    @memcpy(out_buf[val_start .. val_start + val_used], val_pool[0..val_used]);
    return total_len;
}

// Built-in compact binary Trie dictionaries (en_US, de_DE, fr_FR, es_ES)

fn buildComptimeBlob(
    comptime lang: [4]u8,
    comptime left_min: u8,
    comptime right_min: u8,
    comptime patterns: []const []const u8,
) []const u8 {
    comptime {
        @setEvalBranchQuota(2_000_000);
        var tmp: [32768]u8 = undefined;
        const len = compilePatterns(lang, left_min, right_min, patterns, &tmp) catch |err|
            @compileError("builtin hyphenation table failed: " ++ @errorName(err));
        const final = tmp[0..len].*;
        return &final;
    }
}

const en_us_patterns = [_][]const u8{
    // Prefixes & roots
    ".ab1",     ".ad1",    ".al1",   ".an1",    ".ap1",    ".as1",
    ".bi1",     ".co2",    ".com1",  ".con1",   ".de1",    ".dis1",
    ".em1",     ".en1",    ".ex1",   ".hy3ph",  ".im1",    ".in1",
    ".inter1",  ".mis1",   ".non1",  ".out1",   ".over1",  ".para1",
    ".per1",    ".pre1",   ".pro1",  ".pub1",   ".re1",    ".sub1",
    ".super1",  ".trans1", ".ty1po", ".un1",    ".under1",
    // Suffixes & common endings
    "1a2ble.",
    "1i2ble.",  "1al.",    "1ance.", "1an2cy.", "1ant.",   "1ar2y.",
    "1a2tion.", "1cal.",   "1ed.",   "1en.",    "1ence.",  "1ent.",
    "1er.",     "1est.",   "1ful.",  "1ic.",    "1i2cal.", "1ing.",
    "1ion.",    "1ish.",   "1ism.",  "1ist.",   "1i2ty.",  "1ive.",
    "1ize.",    "1less.",  "1ly.",   "1ment.",  "1ness.",  "1o2gy.",
    "1or.",     "1ous.",   "1phy.",  "1ship.",  "1sion.",  "1some.",
    "1tion.",   "1ture.",  "1ward.",
    // Double consonants & liquid clusters
    "b1b",     "c1c",     "d1d",
    "f1f",      "g1g",     "l1l",    "m1m",     "n1n",     "p1p",
    "r1r",      "s1s",     "t1t",    "z1z",     "c1k",     "2ck",
    "2ch",      "2sh",     "2th",    "2ph",     "2wh",     "2gh",
    "2qu",      "2ng",     "n1g",    "2tr",     "2dr",     "2pr",
    "2br",      "2cr",     "2gr",    "2fr",     "2pl",     "2bl",
    "2cl",      "2gl",     "2fl",
    // Syllable / VCV and VCCV transitions
       "a1ba",    "a1be",    "a1bi",
    "a1bo",     "a1bu",    "a1ca",   "a1ce",    "a1ci",    "a1co",
    "a1cu",     "a1da",    "a1de",   "a1di",    "a1do",    "a1fa",
    "a1ga",     "a1ge",    "a1la",   "a1le",    "a1li",    "a1lo",
    "a1ma",     "a1me",    "a1mi",   "a1mo",    "a1na",    "a1ne",
    "a1ni",     "a1no",    "a1pa",   "a1pe",    "a1pi",    "a1po",
    "a1ra",     "a1re",    "a1ri",   "a1ro",    "a1sa",    "a1se",
    "a1si",     "a1so",    "a1ta",   "a1te",    "a1ti",    "a1to",
    "a1va",     "a1ve",    "a1vi",   "e1ba",    "e1ca",    "e1ce",
    "e1ci",     "e1co",    "e1da",   "e1de",    "e1di",    "e1fa",
    "e1fe",     "e1ga",    "e1ge",   "e1la",    "e1le",    "e1li",
    "e1lo",     "e1ma",    "e1me",   "e1mi",    "e1mo",    "e1na",
    "e1ne",     "e1ni",    "e1no",   "e1pa",    "e1pe",    "e1pi",
    "e1po",     "e1ra",    "e1re",   "e1ri",    "e1ro",    "e1sa",
    "e1se",     "e1si",    "e1so",   "e1ta",    "e1te",    "e1ti",
    "e1to",     "e1va",    "e1ve",   "e1vi",    "i1ba",    "i1ca",
    "i1ce",     "i1ci",    "i1co",   "i1da",    "i1de",    "i1di",
    "i1fa",     "i1fi",    "i1ga",   "i1la",    "i1le",    "i1li",
    "i1lo",     "i1ma",    "i1me",   "i1mi",    "i1mo",    "i1na",
    "i1ne",     "i1ni",    "i1no",   "i1pa",    "i1pe",    "i1pi",
    "i1po",     "i1ra",    "i1re",   "i1ri",    "i1ro",    "i1sa",
    "i1se",     "i1si",    "i1so",   "i1ta",    "i1te",    "i1ti",
    "i1to",     "i1va",    "i1ve",   "i1vi",    "o1ba",    "o1ca",
    "o1ce",     "o1ci",    "o1co",   "o1da",    "o1de",    "o1di",
    "o1fa",     "o1ga",    "o1ge",   "o1la",    "o1le",    "o1li",
    "o1lo",     "o1ma",    "o1me",   "o1mi",    "o1mo",    "o1na",
    "o1ne",     "o1ni",    "o1no",   "o1pa",    "o1pe",    "o1pi",
    "o1po",     "o1ra",    "o1re",   "o1ri",    "o1ro",    "o1sa",
    "o1se",     "o1si",    "o1so",   "o1ta",    "o1te",    "o1ti",
    "o1to",     "o1va",    "o1ve",   "o1vi",    "u1ba",    "u1ca",
    "u1ce",     "u1ci",    "u1co",   "u1da",    "u1de",    "u1di",
    "u1la",     "u1le",    "u1li",   "u1lo",    "u1ma",    "u1me",
    "u1mi",     "u1mo",    "u1na",   "u1ne",    "u1ni",    "u1no",
    "u1pa",     "u1pe",    "u1pi",   "u1ra",    "u1re",    "u1ri",
    "u1ro",     "u1sa",    "u1se",   "u1si",    "u1ta",    "u1te",
    "u1ti",     "u1to",
    // Consonant-consonant breaks
       "b1l",    "b1r",     "c1t",     "d1j",
    "d1m",      "d1n",     "d1v",    "f1t",     "g1m",     "g1n",
    "l1b",      "l1c",     "l1d",    "l1f",     "l1g",     "l1k",
    "l1m",      "l1n",     "l1p",    "l1s",     "l1t",     "l1v",
    "m1b",      "m1p",     "m1n",    "n1c",     "n1d",     "n1f",
    "n1j",      "n1k",     "n1l",    "n1m",     "n1p",     "n1s",
    "n1t",      "n1v",     "p1h",    "p1n",     "p1s",     "p1t",
    "r1b",      "r1c",     "r1d",    "r1f",     "r1g",     "r1k",
    "r1l",      "r1m",     "r1n",    "r1p",     "r1s",     "r1t",
    "r1v",      "s1c",     "s1k",    "s1m",     "s1p",     "s1t",
    "t1c",      "t1m",     "t1n",    "t1s",     "x1p",     "x1t",
    // Refinements / Liang inhibitors
    "2t1ion",   "2s1ion",  "3na2t",  "hy3phen", "en3a2t",  "al1go",
    "go1rith",  "ri2th",   "li1ca",  "graph1",  "2g1raph", "3gra2ph",
    "2st.",     "2nd.",    "2rd.",   "2th.",    "2nt.",    "2lt.",
    "2rt.",     "2ft.",    "2pt.",   "2ct.",    "2mp.",    "2ng.",
    "2nk.",     "2sp.",    "2sk.",   "2sm.",    "2lm.",    "2rm.",
    "2rn.",     "2ln.",    "4e.",    "2es.",    "2ed.",
};

const en_us_exceptions = [_]Exception{
    .{ .word = "manuscript", .breaks = &.{ 3, 4 } }, // man-u-script
    .{ .word = "associate", .breaks = &.{ 2, 4 } }, // as-so-ciate
    .{ .word = "typography", .breaks = &.{ 2, 4, 7 } }, // ty-po-gra-phy
    .{ .word = "algorithm", .breaks = &.{ 2, 4 } }, // al-go-rithm
};

const de_de_patterns = [_][]const u8{
    ".ab1",   ".an1",     ".auf1",  ".aus1",  ".be1",     ".ein1",
    ".ent1",  ".er1",     ".ge1",   ".mit1",  ".nach1",   ".un1",
    ".ver1",  ".vor1",    ".zer1",  ".zu1",   "1bar.",    "1chen.",
    "1heit.", "1ig.",     "1isch.", "1keit.", "1lein.",   "1lich.",
    "1ling.", "1los.",    "1nis.",  "1sam.",  "1schaft.", "1tum.",
    "1ung.",  "1un2gen.", "2ch",    "2ck",    "2sch",     "2st",
    "2sp",    "2ph",      "2th",    "2pf",    "b1b",      "d1d",
    "f1f",    "g1g",      "k1k",    "l1l",    "m1m",      "n1n",
    "p1p",    "r1r",      "s1s",    "t1t",    "z1z",      "n1d",
    "n1t",    "n1g",      "n1k",    "n1s",    "r1d",      "r1t",
    "r1g",    "r1k",      "r1m",    "r1n",    "r1s",      "l1d",
    "l1t",    "l1m",      "l1n",    "l1s",    "a1b",      "a1d",
    "a1f",    "a1g",      "a1k",    "a1l",    "a1m",      "a1n",
    "a1p",    "a1r",      "a1s",    "a1t",    "a1w",      "e1b",
    "e1d",    "e1f",      "e1g",    "e1k",    "e1l",      "e1m",
    "e1n",    "e1p",      "e1r",    "e1s",    "e1t",      "e1w",
    "i1b",    "i1d",      "i1g",    "i1k",    "i1l",      "i1m",
    "i1n",    "i1r",      "i1s",    "i1t",    "o1b",      "o1d",
    "o1g",    "o1k",      "o1l",    "o1m",    "o1n",      "o1r",
    "o1s",    "o1t",      "u1b",    "u1d",    "u1g",      "u1l",
    "u1m",    "u1n",      "u1r",    "u1s",    "u1t",
    "ä1",
    "ö1",
    "ü1",
    "1ß",
    "2en.",   "2er.",     "2es.",
};

const fr_fr_patterns = [_][]const u8{
    ".com1",  ".con1",   ".de1",
    ".dé1",
    ".dis1",  ".en1",    ".ex1",
    ".in1",   ".inter1", ".par1",
    ".per1",  ".pre1",
    ".pré1",
    ".pro1",  ".re1",
    ".ré1",
    ".sous1", ".sur1",   ".trans1",
    "1able.", "1age.",   "1ance.",
    "1ant.",  "1ation.", "1ence.",
    "1ent.",  "1eur.",   "1eux.",
    "1ible.", "1ique.",  "1isme.",
    "1iste.",
    "1ité.",
    "1ment.", "1sion.",  "1tion.",
    "2ch",    "2ph",     "2th",
    "2gn",    "2qu",     "2bl",
    "2br",    "2cl",     "2cr",
    "2dr",    "2fl",     "2fr",
    "2gl",    "2gr",     "2pl",
    "2pr",    "2tr",     "2vr",
    "b1b",    "c1c",     "d1d",
    "f1f",    "l1l",     "m1m",
    "n1n",    "p1p",     "r1r",
    "s1s",    "t1t",     "a1b",
    "a1c",    "a1d",     "a1f",
    "a1g",    "a1l",     "a1m",
    "a1n",    "a1p",     "a1r",
    "a1s",    "a1t",     "a1v",
    "e1b",    "e1c",     "e1d",
    "e1f",    "e1g",     "e1l",
    "e1m",    "e1n",     "e1p",
    "e1r",    "e1s",     "e1t",
    "e1v",
    "é1b",
    "é1c",
    "é1d",
    "é1g",
    "é1l",
    "é1m",
    "é1n",
    "é1p",
    "é1r",
    "é1s",
    "é1t",
    "é1v",
    "i1b",    "i1c",     "i1d",
    "i1g",    "i1l",     "i1m",
    "i1n",    "i1p",     "i1r",
    "i1s",    "i1t",     "i1v",
    "o1b",    "o1c",     "o1d",
    "o1g",    "o1l",     "o1m",
    "o1n",    "o1p",     "o1r",
    "o1s",    "o1t",     "o1v",
    "u1b",    "u1c",     "u1d",
    "u1l",    "u1m",     "u1n",
    "u1p",    "u1r",     "u1s",
    "u1t",    "u1v",     "n1t",
    "n1s",    "n1c",     "n1d",
    "r1t",    "r1s",     "r1c",
    "r1d",    "l1t",     "l1s",
    "s1t",    "s1p",     "2e.",
    "2es.",   "2ent.",
};

const es_es_patterns = [_][]const u8{
    "1b",  "1c",  "1d",  "1f",  "1g",  "1h",
    "1j",  "1k",  "1l",  "1m",  "1n",
    "1ñ",
    "1p",  "1q",  "1r",  "1s",  "1t",  "1v",
    "1w",  "1x",  "1y",  "1z",
    // Inseparable Spanish onset clusters & digraphs
     "2bl", "2br",
    "2cl", "2cr", "2dr", "2fl", "2fr", "2gl",
    "2gr", "2pl", "2pr", "2tr", "2ch", "2ll",
    "2rr", "2qu", "2gu",
    // Keep coda consonants before non-onset consonants
    "b2c", "b2d", "b2s",
    "b2t", "c2c", "c2t", "l2b", "l2c", "l2d",
    "l2f", "l2g", "l2m", "l2p", "l2s", "l2t",
    "m2b", "m2p", "n2c", "n2d", "n2f", "n2g",
    "n2j", "n2s", "n2t", "n2v", "r2b", "r2c",
    "r2d", "r2f", "r2g", "r2l", "r2m", "r2n",
    "r2p", "r2s", "r2t", "r2v", "s2c", "s2p",
    "s2t", "2s.", "2n.", "2r.", "2l.", "2d.",
    "2z.",
};

pub const builtin_en_us_blob: []const u8 = buildComptimeBlob(.{ 'e', 'n', 'U', 'S' }, 2, 3, &en_us_patterns);
pub const builtin_de_de_blob: []const u8 = buildComptimeBlob(.{ 'd', 'e', 'D', 'E' }, 2, 2, &de_de_patterns);
pub const builtin_fr_fr_blob: []const u8 = buildComptimeBlob(.{ 'f', 'r', 'F', 'R' }, 2, 2, &fr_fr_patterns);
pub const builtin_es_es_blob: []const u8 = buildComptimeBlob(.{ 'e', 's', 'E', 'S' }, 2, 2, &es_es_patterns);

/// Return a built-in binary Trie dictionary matching BCP-47 `lang_tag`
/// (`"en"`, `"en-US"`, `"de"`, `"de-DE"`, `"fr"`, `"fr-FR"`, `"es"`, `"es-ES"`).
pub fn builtinDict(lang_tag: []const u8) ?HyphenDict {
    if (lang_tag.len < 2) return null;
    const c0 = toAsciiLower(lang_tag[0]);
    const c1 = toAsciiLower(lang_tag[1]);
    if (c0 == 'e' and c1 == 'n') {
        var d = HyphenDict.parse(builtin_en_us_blob) catch return null;
        d.exceptions = &en_us_exceptions;
        return d;
    }
    if (c0 == 'd' and c1 == 'e') return HyphenDict.parse(builtin_de_de_blob) catch null;
    if (c0 == 'f' and c1 == 'r') return HyphenDict.parse(builtin_fr_fr_blob) catch null;
    if (c0 == 'e' and c1 == 's') return HyphenDict.parse(builtin_es_es_blob) catch null;
    return null;
}

// Internal helpers

inline fn toAsciiLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

inline fn utf8SeqLen(first: u8) usize {
    if (first < 0x80) return 1;
    if ((first & 0xE0) == 0xC0) return 2;
    if ((first & 0xF0) == 0xE0) return 3;
    if ((first & 0xF8) == 0xF0) return 4;
    return 1;
}

const FoldedChar = struct {
    bytes: [4]u8,
    len: usize,
};

fn foldUtf8Char(seq: []const u8) FoldedChar {
    var out = FoldedChar{ .bytes = @splat(0), .len = seq.len };
    if (seq.len == 1) {
        out.bytes[0] = toAsciiLower(seq[0]);
        return out;
    }
    // Fold Latin-1 Supplement uppercase U+00C0..U+00DE (except U+00D7 ×):
    // UTF-8 bytes 0xC3 0x80..0x9E -> 0xC3 (byte1 + 0x20).
    if (seq.len == 2 and seq[0] == 0xC3 and seq[1] >= 0x80 and seq[1] <= 0x9E and seq[1] != 0x97) {
        out.bytes[0] = 0xC3;
        out.bytes[1] = seq[1] + 0x20;
        return out;
    }
    for (0..@min(seq.len, 4)) |i| out.bytes[i] = seq[i];
    return out;
}

inline fn readU16Le(b: []const u8) u16 {
    return @as(u16, b[0]) | (@as(u16, b[1]) << 8);
}

inline fn readU32Le(b: []const u8) u32 {
    return @as(u32, b[0]) |
        (@as(u32, b[1]) << 8) |
        (@as(u32, b[2]) << 16) |
        (@as(u32, b[3]) << 24);
}

inline fn writeU16Le(b: []u8, v: u16) void {
    b[0] = @intCast(v & 0xFF);
    b[1] = @intCast((v >> 8) & 0xFF);
}

inline fn writeU32Le(b: []u8, v: u32) void {
    b[0] = @intCast(v & 0xFF);
    b[1] = @intCast((v >> 8) & 0xFF);
    b[2] = @intCast((v >> 16) & 0xFF);
    b[3] = @intCast((v >> 24) & 0xFF);
}

test "reflow_hyphen guards truncated utf8 and corrupted trie node bounds" {
    const testing = std.testing;
    const dict = builtinDict("en-US") orelse return error.TestUnexpectedResult;
    var breaks: [16]u16 = undefined;
    // Truncated multi-byte UTF-8 sequence must safely return 0 breaks.
    const trunc_utf8 = [_]u8{ 'h', 'y', 'p', 'h', 0xE2, 0x80 };
    try testing.expectEqual(@as(usize, 0), dict.hyphenate(&trunc_utf8, &breaks));

    // Corrupted HYP1 node with out-of-range first_child and val_off must not panic.
    var corrupt = [_]u8{
        'H',  'Y',  'P',  '1',  1,    2,    2, 0,
        'e',  'n',  'U',  'S',  1,    0,    0, 0,
        2,    0,    0,    0,
        // Single root node: byte='.', val_len=4, child_count=5, pad=0, first_child=0xFFFF, val_off=0xFFFF
           '.',  4,    5, 0,
        0xFF, 0xFF, 0xFF, 0xFF, 0x11, 0x22,
    };
    const parsed = try HyphenDict.parse(&corrupt);
    try testing.expectEqual(@as(usize, 0), parsed.hyphenate("hyphenation", &breaks));
}

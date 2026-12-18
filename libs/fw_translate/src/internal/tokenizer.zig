//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding SentencePiece encoder and decoder (Unigram Viterbi and BPE merge
//! codecs) operating over a validated `TVOC` vocabulary container. Zero dynamic
//! memory allocation; all DP/merge state resides inside caller scratch buffers.

const std = @import("std");
const vocab = @import("vocab");
const err_mod = @import("err");

pub const Error = err_mod.TranslateError;

pub const magic = vocab.magic;
pub const version = vocab.version;
pub const header_bytes = vocab.header_bytes;
const none_id = vocab.none_id;

const flag_add_dummy_prefix = vocab.flag_add_dummy_prefix;
const flag_remove_extra_ws = vocab.flag_remove_extra_ws;
const flag_escape_ws = vocab.flag_escape_ws;
const flag_byte_fallback = vocab.flag_byte_fallback;
pub const flag_norm_fullwidth = vocab.flag_norm_fullwidth;
const flag_valid_mask = vocab.flag_valid_mask;
pub const default_flags = vocab.default_flags;

pub const enc_add_bos: u8 = 0x01;
pub const enc_add_eos: u8 = 0x02;
pub const enc_valid_mask: u8 = 0x03;

pub const ModelType = vocab.ModelType;
pub const PieceKind = vocab.PieceKind;
const VocabHeader = vocab.VocabHeader;
pub const PieceMeta = vocab.PieceMeta;
pub const PieceInput = vocab.PieceInput;
pub const VocabConfig = vocab.VocabConfig;
pub const requiredVocabBytes = vocab.requiredVocabBytes;
pub const writeVocab = vocab.writeVocab;

const k_metaspace = "\xe2\x96\x81"; // U+2581 LOWER ONE EIGHTH BLOCK.
const k_unk_surface = " \xe2\x81\x87 "; // Canonical SentencePiece unk_surface.
const k_utf8_replacement = "\xef\xbf\xbd"; // U+FFFD replacement character.
const k_unk_penalty: f32 = 10.0;
const k_no_prev: u32 = 0x7FFF_FFFF;
const k_unk_tag_bit: u32 = 0x8000_0000;

/// Zero-copy SentencePiece tokenizer handle backed by a validated `TVOC` buffer.
pub const TvocView = struct {
    container: vocab.VocabContainer,
    header: VocabHeader,

    /// Validate a serialized `TVOC` vocabulary container.
    pub fn open(bytes: []const u8) Error!TvocView {
        const container = try vocab.VocabContainer.open(bytes);
        return .{ .container = container, .header = container.header };
    }

    /// Borrow piece metadata and UTF-8 bytes for `token_id`.
    pub fn pieceAt(self: TvocView, token_id: u32) Error!PieceMeta {
        return self.container.pieceAt(token_id);
    }

    /// Encode UTF-8 `text` into token IDs using only `work_buf`, leaving `out_ids`
    /// completely untouched if any check or buffer capacity fails.
    pub fn encode(
        self: TvocView,
        text: []const u8,
        enc_flags: u8,
        work_buf: []u8,
        out_ids: []u32,
    ) Error!usize {
        if ((enc_flags & ~enc_valid_mask) != 0) return error.InvalidArg;
        if ((enc_flags & enc_add_bos) != 0 and self.header.bos_id == none_id) {
            return error.NotSupported;
        }
        if ((enc_flags & enc_add_eos) != 0 and self.header.eos_id == none_id) {
            return error.NotSupported;
        }

        const norm_len = try runNormalizer(text, self.header.flags, null);
        const max_out_ids = try vocab.addChecked(norm_len, 2);

        var cursor: usize = 0;
        const staged_ids = try allocAlignedSlice(u32, work_buf, &cursor, max_out_ids);
        if (norm_len > work_buf.len - cursor) return error.InvalidSize;
        const norm = work_buf[cursor .. cursor + norm_len];
        cursor += norm_len;
        const written = runNormalizer(text, self.header.flags, norm) catch unreachable;
        std.debug.assert(written == norm.len);

        const dp_buf = work_buf[cursor..];
        var out_count: usize = 0;
        if ((enc_flags & enc_add_bos) != 0) {
            staged_ids[out_count] = self.header.bos_id;
            out_count += 1;
        }

        if (norm.len > 0) {
            var last_was_unk = false;
            try self.encodeNormalized(norm, dp_buf, staged_ids, &out_count, &last_was_unk);
        }

        if ((enc_flags & enc_add_eos) != 0) {
            staged_ids[out_count] = self.header.eos_id;
            out_count += 1;
        }

        if (out_ids.len < out_count) return error.InvalidSize;
        if (out_count > 0) @memcpy(out_ids[0..out_count], staged_ids[0..out_count]);
        return out_count;
    }

    /// Decode token IDs into UTF-8 text transactionally without dynamic allocation.
    pub fn decode(self: TvocView, ids: []const u32, out_utf8: []u8) Error!usize {
        for (ids) |id| {
            if (id >= self.header.vocab_size) return error.OutOfRange;
        }
        const total = self.renderDecoded(ids, null);
        if (out_utf8.len < total) return error.InvalidSize;
        return self.renderDecoded(ids, out_utf8[0..total]);
    }

    fn encodeNormalized(
        self: TvocView,
        norm: []const u8,
        dp_buf: []u8,
        staged_ids: []u32,
        out_count: *usize,
        last_was_unk: *bool,
    ) Error!void {
        if (!self.container.has_user_defined) {
            return self.encodeSegment(norm, dp_buf, staged_ids, out_count, last_was_unk);
        }

        var pos: usize = 0;
        var seg_start: usize = 0;
        while (pos < norm.len) {
            if (self.container.findLongestPiece(norm[pos..], .user_defined)) |ud| {
                if (pos > seg_start) {
                    try self.encodeSegment(norm[seg_start..pos], dp_buf, staged_ids, out_count, last_was_unk);
                }
                staged_ids[out_count.*] = ud.id;
                out_count.* += 1;
                last_was_unk.* = false;
                pos += ud.len;
                seg_start = pos;
            } else {
                const cp_len = std.unicode.utf8ByteSequenceLength(norm[pos]) catch return error.InvalidArg;
                pos += cp_len;
            }
        }
        if (pos > seg_start) {
            try self.encodeSegment(norm[seg_start..pos], dp_buf, staged_ids, out_count, last_was_unk);
        }
    }

    fn encodeSegment(
        self: TvocView,
        seg: []const u8,
        dp_buf: []u8,
        staged_ids: []u32,
        out_count: *usize,
        last_was_unk: *bool,
    ) Error!void {
        return switch (self.header.model_type) {
            .unigram => self.unigramSegment(seg, dp_buf, staged_ids, out_count, last_was_unk),
            .bpe => self.bpeSegment(seg, dp_buf, staged_ids, out_count, last_was_unk),
        };
    }

    fn unigramSegment(
        self: TvocView,
        seg: []const u8,
        dp_buf: []u8,
        staged_ids: []u32,
        out_count: *usize,
        last_was_unk: *bool,
    ) Error!void {
        var dp_cursor: usize = 0;
        const nodes = try allocAlignedSlice(UnigramNode, dp_buf, &dp_cursor, seg.len + 1);
        const trace_ends = try allocAlignedSlice(u32, dp_buf, &dp_cursor, seg.len);

        for (nodes) |*n| {
            n.* = .{ .score = 0.0, .tok_id = 0, .prev_packed = k_no_prev };
        }
        nodes[0].prev_packed = 0;

        const unk_score = self.header.min_normal_score - k_unk_penalty;
        var pos: usize = 0;
        while (pos < seg.len) {
            const first_len = std.unicode.utf8ByteSequenceLength(seg[pos]) catch return error.InvalidArg;
            if ((nodes[pos].prev_packed & k_no_prev) == k_no_prev) {
                pos += first_len;
                continue;
            }

            var has_single_node = false;
            var lo: usize = 0;
            var hi: usize = self.header.vocab_size;
            var depth: usize = 0;
            var scan_end: usize = pos;

            while (scan_end < seg.len and lo < hi) {
                const cp_len = std.unicode.utf8ByteSequenceLength(seg[scan_end]) catch return error.InvalidArg;
                if (depth + cp_len > vocab.max_piece_bytes) break;

                var b: usize = 0;
                while (b < cp_len and lo < hi) : (b += 1) {
                    lo = self.container.skipExactLength(lo, hi, depth);
                    if (lo >= hi) break;
                    const narrowed = self.container.narrowPrefixByte(lo, hi, depth, seg[pos + depth]);
                    lo = narrowed.lo;
                    hi = narrowed.hi;
                    depth += 1;
                }
                if (b < cp_len or lo >= hi) break;
                scan_end += cp_len;

                const exact_end = self.container.skipExactLength(lo, hi, depth);
                if (self.container.pickKindScore(lo, exact_end, .normal)) |hit| {
                    if (depth == first_len) has_single_node = true;
                    const cand = nodes[pos].score + hit.score;
                    if ((nodes[scan_end].prev_packed & k_no_prev) == k_no_prev or cand > nodes[scan_end].score) {
                        nodes[scan_end].score = cand;
                        nodes[scan_end].tok_id = hit.id;
                        nodes[scan_end].prev_packed = @intCast(pos);
                    }
                }
            }

            if (!has_single_node) {
                const next_pos = pos + first_len;
                const cand = nodes[pos].score + unk_score;
                if ((nodes[next_pos].prev_packed & k_no_prev) == k_no_prev or cand > nodes[next_pos].score) {
                    nodes[next_pos].score = cand;
                    nodes[next_pos].tok_id = self.header.unk_id;
                    nodes[next_pos].prev_packed = @as(u32, @intCast(pos)) | k_unk_tag_bit;
                }
            }
            pos += first_len;
        }

        var trace_len: usize = 0;
        var cur: usize = seg.len;
        while (cur > 0) {
            const prev_pos: usize = @intCast(nodes[cur].prev_packed & k_no_prev);
            if (prev_pos >= cur) return error.ValidationFailed;
            trace_ends[trace_len] = @intCast(cur);
            trace_len += 1;
            cur = prev_pos;
        }

        var idx = trace_len;
        while (idx > 0) {
            idx -= 1;
            const end_pos: usize = @intCast(trace_ends[idx]);
            const packed_prev = nodes[end_pos].prev_packed;
            const start_pos: usize = @intCast(packed_prev & k_no_prev);
            if ((packed_prev & k_unk_tag_bit) != 0) {
                self.emitUnknownSpan(seg[start_pos..end_pos], staged_ids, out_count, last_was_unk);
            } else {
                staged_ids[out_count.*] = nodes[end_pos].tok_id;
                out_count.* += 1;
                last_was_unk.* = false;
            }
        }
    }

    fn bpeSegment(
        self: TvocView,
        seg: []const u8,
        dp_buf: []u8,
        staged_ids: []u32,
        out_count: *usize,
        last_was_unk: *bool,
    ) Error!void {
        var cp_count: usize = 0;
        var scan: usize = 0;
        while (scan < seg.len) {
            scan += std.unicode.utf8ByteSequenceLength(seg[scan]) catch return error.InvalidArg;
            cp_count += 1;
        }
        if (cp_count == 0) return;

        var dp_cursor: usize = 0;
        const nodes = try allocAlignedSlice(BpeNode, dp_buf, &dp_cursor, cp_count);

        scan = 0;
        var idx: usize = 0;
        while (scan < seg.len) : (idx += 1) {
            const cp_len = std.unicode.utf8ByteSequenceLength(seg[scan]) catch return error.InvalidArg;
            nodes[idx] = .{
                .prev = if (idx == 0) -1 else @as(i32, @intCast(idx - 1)),
                .next = if (idx + 1 == cp_count) -1 else @as(i32, @intCast(idx + 1)),
                .start = @intCast(scan),
                .len = @intCast(cp_len),
                .pair_score = 0.0,
                .merge_id = none_id,
            };
            scan += cp_len;
        }

        for (0..cp_count) |i| self.refreshBpePair(seg, nodes, i);

        while (true) {
            var best_idx: ?usize = null;
            var best_score: f32 = 0.0;
            var walk: i32 = 0;
            while (walk >= 0) {
                const u: usize = @intCast(walk);
                if (nodes[u].merge_id != none_id and (best_idx == null or nodes[u].pair_score > best_score)) {
                    best_idx = u;
                    best_score = nodes[u].pair_score;
                }
                walk = nodes[u].next;
            }

            const u = best_idx orelse break;
            const v: usize = @intCast(nodes[u].next);
            const w = nodes[v].next;
            nodes[u].len += nodes[v].len;
            nodes[u].next = w;
            if (w >= 0) nodes[@intCast(w)].prev = @intCast(u);

            self.refreshBpePair(seg, nodes, u);
            if (nodes[u].prev >= 0) self.refreshBpePair(seg, nodes, @intCast(nodes[u].prev));
        }

        var walk: i32 = 0;
        while (walk >= 0) {
            const u: usize = @intCast(walk);
            const sym = seg[nodes[u].start..][0..nodes[u].len];
            if (self.container.findExactPiece(sym, .normal)) |hit| {
                staged_ids[out_count.*] = hit.id;
                out_count.* += 1;
                last_was_unk.* = false;
            } else {
                self.emitUnknownSpan(sym, staged_ids, out_count, last_was_unk);
            }
            walk = nodes[u].next;
        }
    }

    fn refreshBpePair(self: TvocView, seg: []const u8, nodes: []BpeNode, idx: usize) void {
        const next_i = nodes[idx].next;
        if (next_i < 0) {
            nodes[idx].merge_id = none_id;
            return;
        }
        const nxt: usize = @intCast(next_i);
        const total_len: usize = @as(usize, nodes[idx].len) + @as(usize, nodes[nxt].len);
        if (total_len > vocab.max_piece_bytes) {
            nodes[idx].merge_id = none_id;
            return;
        }
        const merged = seg[nodes[idx].start..][0..total_len];
        if (self.container.findExactPiece(merged, .normal)) |hit| {
            nodes[idx].merge_id = hit.id;
            nodes[idx].pair_score = hit.score;
        } else {
            nodes[idx].merge_id = none_id;
        }
    }

    fn emitUnknownSpan(
        self: TvocView,
        span: []const u8,
        staged_ids: []u32,
        out_count: *usize,
        last_was_unk: *bool,
    ) void {
        if ((self.header.flags & flag_byte_fallback) != 0) {
            for (span) |byte| {
                staged_ids[out_count.*] = self.container.findByteToken(byte) orelse self.header.unk_id;
                out_count.* += 1;
            }
            last_was_unk.* = false;
            return;
        }
        if (!last_was_unk.*) {
            staged_ids[out_count.*] = self.header.unk_id;
            out_count.* += 1;
            last_was_unk.* = true;
        }
    }

    fn renderDecoded(self: TvocView, ids: []const u32, out_opt: ?[]u8) usize {
        const strip_dummy = (self.header.flags & flag_add_dummy_prefix) != 0 and
            (self.header.flags & flag_escape_ws) != 0;
        const escape_ws = (self.header.flags & flag_escape_ws) != 0;

        var out_len: usize = 0;
        var saw_content = false;
        var i: usize = 0;
        while (i < ids.len) {
            const meta = self.container.pieceAt(ids[i]) catch unreachable;
            switch (meta.kind) {
                .control, .unused => i += 1,
                .unknown => {
                    appendSlice(out_opt, &out_len, k_unk_surface);
                    saw_content = true;
                    i += 1;
                },
                .normal, .user_defined => {
                    var slice = meta.text;
                    if (!saw_content and strip_dummy and std.mem.startsWith(u8, slice, k_metaspace)) {
                        slice = slice[k_metaspace.len..];
                    }
                    saw_content = true;
                    appendUnescaped(out_opt, &out_len, slice, escape_ws);
                    i += 1;
                },
                .byte => {
                    var j = i;
                    while (j < ids.len) : (j += 1) {
                        const nxt = self.container.pieceAt(ids[j]) catch unreachable;
                        if (nxt.kind != .byte) break;
                    }
                    self.renderByteRun(ids[i..j], out_opt, &out_len);
                    saw_content = true;
                    i = j;
                },
            }
        }
        return out_len;
    }

    fn renderByteRun(self: TvocView, byte_ids: []const u32, out_opt: ?[]u8, out_len: *usize) void {
        var idx: usize = 0;
        while (idx < byte_ids.len) {
            var win: [4]u8 = undefined;
            const avail = @min(@as(usize, 4), byte_ids.len - idx);
            for (0..avail) |k| {
                const m = self.container.pieceAt(byte_ids[idx + k]) catch unreachable;
                win[k] = vocab.parseByteToken(m.text).?;
            }
            if (std.unicode.utf8ByteSequenceLength(win[0])) |seq_len| {
                if (seq_len <= avail) {
                    if (std.unicode.utf8Decode(win[0..seq_len])) |_| {
                        appendSlice(out_opt, out_len, win[0..seq_len]);
                        idx += seq_len;
                        continue;
                    } else |_| {}
                }
            } else |_| {}
            appendSlice(out_opt, out_len, k_utf8_replacement);
            idx += 1;
        }
    }
};

/// Conservative upper bound on caller workspace bytes required by `TvocView.encode()`.
pub fn minWorkBufBytes(text_len: usize, model_type: ModelType) Error!usize {
    const t3 = try vocab.mulChecked(text_len, 3);
    const max_norm = try vocab.addChecked(t3, 3);
    const max_ids = try vocab.addChecked(max_norm, 2);
    const staged_bytes = try vocab.addChecked(try vocab.mulChecked(max_ids, 4), 4);
    const dp_bytes: usize = switch (model_type) {
        .unigram => blk: {
            const n_nodes = try vocab.addChecked(max_norm, 1);
            const node_bytes = try vocab.mulChecked(n_nodes, @sizeOf(UnigramNode));
            const trace_bytes = try vocab.mulChecked(max_norm, @sizeOf(u32));
            break :blk try vocab.addChecked(try vocab.addChecked(node_bytes, trace_bytes), 16);
        },
        .bpe => blk: {
            const node_bytes = try vocab.mulChecked(max_norm, @sizeOf(BpeNode));
            break :blk try vocab.addChecked(node_bytes, 16);
        },
    };
    return try vocab.addChecked(try vocab.addChecked(staged_bytes, max_norm), dp_bytes);
}

const UnigramNode = struct {
    score: f32,
    tok_id: u32,
    prev_packed: u32,
};

const BpeNode = struct {
    prev: i32,
    next: i32,
    start: u32,
    len: u32,
    pair_score: f32,
    merge_id: u32,
};

fn runNormalizer(text: []const u8, flags: u8, out_opt: ?[]u8) Error!usize {
    const remove_extra = (flags & flag_remove_extra_ws) != 0;
    const escape_ws = (flags & flag_escape_ws) != 0;
    const add_dummy = (flags & flag_add_dummy_prefix) != 0;
    const norm_fw = (flags & flag_norm_fullwidth) != 0;
    const ws_rep: []const u8 = if (escape_ws) k_metaspace else " ";

    var out_len: usize = 0;
    var has_content = false;
    var pending_ws = false;
    var pos: usize = 0;

    while (pos < text.len) {
        const cp_len = std.unicode.utf8ByteSequenceLength(text[pos]) catch return error.InvalidArg;
        if (pos + cp_len > text.len) return error.InvalidArg;
        const cp = std.unicode.utf8Decode(text[pos .. pos + cp_len]) catch return error.InvalidArg;
        const mapped = mapCodepoint(cp, norm_fw);

        if (isWhitespaceCp(mapped)) {
            if (remove_extra) {
                if (has_content) pending_ws = true;
            } else {
                if (!has_content and add_dummy) appendSlice(out_opt, &out_len, ws_rep);
                appendSlice(out_opt, &out_len, ws_rep);
                has_content = true;
            }
        } else {
            if (!has_content) {
                if (add_dummy) appendSlice(out_opt, &out_len, ws_rep);
                has_content = true;
            } else if (pending_ws) {
                appendSlice(out_opt, &out_len, ws_rep);
                pending_ws = false;
            }

            if (mapped == cp) {
                appendSlice(out_opt, &out_len, text[pos .. pos + cp_len]);
            } else {
                var enc_buf: [4]u8 = undefined;
                const enc_len = std.unicode.utf8Encode(mapped, &enc_buf) catch unreachable;
                appendSlice(out_opt, &out_len, enc_buf[0..enc_len]);
            }
        }
        pos += cp_len;
    }

    return out_len;
}

fn mapCodepoint(cp: u21, norm_fw: bool) u21 {
    if (!norm_fw) return cp;
    if (cp >= 0xFF01 and cp <= 0xFF5E) return cp - 0xFF01 + 0x21;
    if (cp == 0x3000 or cp == 0x00A0) return ' ';
    return cp;
}

fn isWhitespaceCp(cp: u21) bool {
    return switch (cp) {
        ' ', '\t', '\n', '\r', 0x0B, 0x0C, 0x00A0, 0x3000 => true,
        else => false,
    };
}

fn appendUnescaped(out_opt: ?[]u8, out_len: *usize, slice: []const u8, escape_ws: bool) void {
    if (!escape_ws) {
        appendSlice(out_opt, out_len, slice);
        return;
    }
    var i: usize = 0;
    while (i < slice.len) {
        if (i + k_metaspace.len <= slice.len and
            std.mem.eql(u8, slice[i..][0..k_metaspace.len], k_metaspace))
        {
            if (out_opt) |out| out[out_len.*] = ' ';
            out_len.* += 1;
            i += k_metaspace.len;
        } else {
            if (out_opt) |out| out[out_len.*] = slice[i];
            out_len.* += 1;
            i += 1;
        }
    }
}

fn appendSlice(out_opt: ?[]u8, out_len: *usize, src: []const u8) void {
    if (out_opt) |out| @memcpy(out[out_len.*..][0..src.len], src);
    out_len.* += src.len;
}

fn allocAlignedSlice(comptime T: type, buf: []u8, cursor: *usize, count: usize) Error![]T {
    const base_addr = @intFromPtr(buf.ptr) + cursor.*;
    const aligned_addr = std.mem.alignForward(usize, base_addr, @alignOf(T));
    const pad = aligned_addr - base_addr;
    const byte_len = try vocab.mulChecked(count, @sizeOf(T));
    const end = try vocab.addChecked(try vocab.addChecked(cursor.*, pad), byte_len);
    if (end > buf.len) return error.InvalidSize;
    const start = cursor.* + pad;
    cursor.* = end;
    if (count == 0) return &.{};
    const typed: [*]T = @ptrCast(@alignCast(buf.ptr + start));
    return typed[0..count];
}

// --- tests ---

const test_sut = @This();

const k_ms = "\xe2\x96\x81";

test "unigram Viterbi beats greedy longest-match, normalizes fullwidth ASCII, and handles BOS/EOS" {
    const pieces = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .unknown }, // 0
        .{ .text = "<s>", .score = 0.0, .kind = .control }, // 1
        .{ .text = "</s>", .score = 0.0, .kind = .control }, // 2
        .{ .text = "<pad>", .score = 0.0, .kind = .control }, // 3
        .{ .text = k_ms, .score = -4.0 }, // 4
        .{ .text = k_ms ++ "ab", .score = -5.0 }, // 5
        .{ .text = "c", .score = -5.0 }, // 6 (5+6 => -10.0)
        .{ .text = k_ms ++ "a", .score = -1.0 }, // 7
        .{ .text = "bc", .score = -1.0 }, // 8 (7+8 => -2.0 wins!)
        .{ .text = k_ms ++ "hello", .score = -0.5 }, // 9
        .{ .text = k_ms ++ "world", .score = -0.8 }, // 10
        .{ .text = "!", .score = -0.4 }, // 11
    };

    var wire: [2048]u8 = undefined;
    const tvoc_len = try test_sut.writeVocab(.{
        .model_type = .unigram,
        .flags = test_sut.default_flags | test_sut.flag_norm_fullwidth,
        .unk_id = 0,
        .bos_id = 1,
        .eos_id = 2,
        .pad_id = 3,
    }, &pieces, &wire);
    try std.testing.expectEqualStrings("TVOC", wire[0..4]);

    const view = try test_sut.TvocView.open(wire[0..tvoc_len]);
    try std.testing.expectEqual(@as(u32, 12), view.header.vocab_size);
    try std.testing.expectEqual(test_sut.ModelType.unigram, view.header.model_type);

    var work: [4096]u8 = undefined;
    var ids: [32]u32 = undefined;

    // Viterbi picks [_a, bc] (-2.0) rather than greedy longest-match [_ab, c] (-10.0).
    const v_n = try view.encode("  abc  ", 0, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 7, 8 }, ids[0..v_n]);

    // U+3000 ideographic space + tab + newline + fullwidth '!' (U+FF01).
    const fw_in = "  \xe3\x80\x80 hello\t\nworld\xef\xbc\x81 ";
    const needed = try test_sut.minWorkBufBytes(fw_in.len, .unigram);
    const n = try view.encode(fw_in, test_sut.enc_add_bos | test_sut.enc_add_eos, work[0..needed], &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 1, 9, 10, 11, 2 }, ids[0..n]);

    var decoded: [64]u8 = undefined;
    const dec_ids = [_]u32{ 3, 1, 9, 10, 11, 2, 3 };
    const dec_len = try view.decode(&dec_ids, &decoded);
    try std.testing.expectEqualStrings("hello world!", decoded[0..dec_len]);

    // Empty and whitespace-only strings produce zero tokens without BOS/EOS.
    try std.testing.expectEqual(@as(usize, 0), try view.encode("", 0, &work, &ids));
    try std.testing.expectEqual(@as(usize, 0), try view.encode("   \t\n  ", 0, &work, &ids));
    try std.testing.expectEqual(@as(usize, 2), try view.encode("", test_sut.enc_add_bos | test_sut.enc_add_eos, &work, &ids));
    try std.testing.expectEqual(@as(usize, 0), try view.decode(&[_]u32{}, &decoded));
}

test "unigram encodes Korean, Japanese, Chinese with glossary user_defined spans and decodes English" {
    const pieces = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .unknown }, // 0
        .{ .text = "<s>", .score = 0.0, .kind = .control }, // 1
        .{ .text = "</s>", .score = 0.0, .kind = .control }, // 2
        .{ .text = "__G00__", .score = 0.0, .kind = .user_defined }, // 3
        .{ .text = "__", .score = -0.1 }, // 4 (must NOT split user_defined __G00__)
        .{ .text = "G00", .score = -0.1 }, // 5
        .{ .text = k_ms, .score = -2.5 }, // 6
        // Korean pieces:
        .{ .text = k_ms ++ "\xeb\x82\x98\xeb\x8a\x94", .score = -1.2 }, // 7: _naneun
        .{ .text = k_ms ++ "\xed\x95\x99\xea\xb5\x90", .score = -1.4 }, // 8: _hakgyo
        .{ .text = "\xec\x97\x90", .score = -0.9 }, // 9: -e
        .{ .text = k_ms ++ "\xea\xb0\x84\xeb\x8b\xa4", .score = -1.1 }, // 10: _ganda
        .{ .text = "\xeb\x8b\x98", .score = -1.0 }, // 11: -nim
        .{ .text = "\xec\x9d\x80", .score = -0.8 }, // 12: -eun
        // Japanese pieces:
        .{ .text = k_ms ++ "\xe7\xa7\x81", .score = -1.1 }, // 13: _watashi
        .{ .text = "\xe3\x81\xaf", .score = -0.6 }, // 14: -wa
        .{ .text = "\xe5\xad\xa6\xe6\xa0\xa1", .score = -1.3 }, // 15: gakkou
        .{ .text = "\xe3\x81\xab", .score = -0.7 }, // 16: -ni
        .{ .text = "\xe8\xa1\x8c\xe3\x81\x8f", .score = -1.0 }, // 17: iku
        .{ .text = "\xe3\x81\x95\xe3\x82\x93", .score = -0.9 }, // 18: -san
        .{ .text = "\xe3\x80\x82", .score = -0.5 }, // 19: U+3002 period
        // Chinese pieces:
        .{ .text = k_ms ++ "\xe4\xbb\x96", .score = -1.0 }, // 20: _ta
        .{ .text = "\xe5\x9c\xa8", .score = -0.8 }, // 21: zai
        .{ .text = "\xe7\x9c\x8b", .score = -1.1 }, // 22: kan
        .{ .text = "\xe6\xbc\xab\xe7\x94\xbb", .score = -1.2 }, // 23: manhua
        .{ .text = ".", .score = -0.4 }, // 24
        .{ .text = "!", .score = -0.4 }, // 25
        // English output targets:
        .{ .text = k_ms ++ "I", .score = -1.0 }, // 26
        .{ .text = k_ms ++ "go", .score = -1.1 }, // 27
        .{ .text = k_ms ++ "to", .score = -0.9 }, // 28
        .{ .text = k_ms ++ "school", .score = -1.5 }, // 29
        .{ .text = k_ms ++ "He", .score = -1.0 }, // 30
        .{ .text = k_ms ++ "reads", .score = -1.2 }, // 31
        .{ .text = k_ms ++ "manga", .score = -1.3 }, // 32
        .{ .text = k_ms ++ "See", .score = -1.0 }, // 33
    };

    var wire: [4096]u8 = undefined;
    const tvoc_len = try test_sut.writeVocab(.{
        .model_type = .unigram,
        .flags = test_sut.default_flags | test_sut.flag_norm_fullwidth,
        .unk_id = 0,
        .bos_id = 1,
        .eos_id = 2,
    }, &pieces, &wire);
    const view = try test_sut.TvocView.open(wire[0..tvoc_len]);

    var work: [4096]u8 = undefined;
    var ids: [32]u32 = undefined;

    // Korean: "naneun hakgyoe ganda." and "__G00__nim-eun hakgyoe ganda".
    const ko_src = "\xeb\x82\x98\xeb\x8a\x94 \xed\x95\x99\xea\xb5\x90\xec\x97\x90 \xea\xb0\x84\xeb\x8b\xa4.";
    const ko_n = try view.encode(ko_src, test_sut.enc_add_eos, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 7, 8, 9, 10, 24, 2 }, ids[0..ko_n]);

    const ko_mask_src = "__G00__\xeb\x8b\x98\xec\x9d\x80 \xed\x95\x99\xea\xb5\x90\xec\x97\x90 \xea\xb0\x84\xeb\x8b\xa4";
    const ko_mask_n = try view.encode(ko_mask_src, 0, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 6, 3, 11, 12, 8, 9, 10 }, ids[0..ko_mask_n]);

    // Japanese: "watashi wa gakkou ni iku." and "__G00__san wa gakkou ni iku!".
    const ja_src = "\xe7\xa7\x81\xe3\x81\xaf\xe5\xad\xa6\xe6\xa0\xa1\xe3\x81\xab\xe8\xa1\x8c\xe3\x81\x8f\xe3\x80\x82";
    const ja_n = try view.encode(ja_src, test_sut.enc_add_eos, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 13, 14, 15, 16, 17, 19, 2 }, ids[0..ja_n]);

    const ja_mask_src = "__G00__\xe3\x81\x95\xe3\x82\x93\xe3\x81\xaf\xe5\xad\xa6\xe6\xa0\xa1\xe3\x81\xab\xe8\xa1\x8c\xe3\x81\x8f\xef\xbc\x81";
    const ja_mask_n = try view.encode(ja_mask_src, 0, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 6, 3, 18, 14, 15, 16, 17, 25 }, ids[0..ja_mask_n]);

    // Chinese: "ta zai kan manhua.".
    const zh_src = "\xe4\xbb\x96\xe5\x9c\xa8\xe7\x9c\x8b\xe6\xbc\xab\xe7\x94\xbb\xe3\x80\x82";
    const zh_n = try view.encode(zh_src, test_sut.enc_add_eos, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 20, 21, 22, 23, 19, 2 }, ids[0..zh_n]);

    // English decode back to canonical strings (including preserved "__G00__").
    var out: [128]u8 = undefined;
    const len1 = try view.decode(&[_]u32{ 1, 26, 27, 28, 29, 24, 2 }, &out);
    try std.testing.expectEqualStrings("I go to school.", out[0..len1]);

    const len2 = try view.decode(&[_]u32{ 1, 30, 31, 32, 25, 2 }, &out);
    try std.testing.expectEqualStrings("He reads manga!", out[0..len2]);

    const len3 = try view.decode(&[_]u32{ 1, 33, 6, 3, 25, 2 }, &out);
    try std.testing.expectEqualStrings("See __G00__!", out[0..len3]);
}

test "BPE honors merge ranks, leftmost tie-breaking, user_defined spans, and English decode" {
    const pieces = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .unknown }, // 0
        .{ .text = "<s>", .score = 0.0, .kind = .control }, // 1
        .{ .text = "</s>", .score = 0.0, .kind = .control }, // 2
        .{ .text = "__G01__", .score = 0.0, .kind = .user_defined }, // 3
        .{ .text = k_ms, .score = -10.0 }, // 4
        .{ .text = "p", .score = -20.0 }, // 5
        .{ .text = "l", .score = -21.0 }, // 6
        .{ .text = "a", .score = -22.0 }, // 7
        .{ .text = "y", .score = -23.0 }, // 8
        .{ .text = "i", .score = -24.0 }, // 9
        .{ .text = "n", .score = -25.0 }, // 10
        .{ .text = "g", .score = -26.0 }, // 11
        .{ .text = "b", .score = -27.0 }, // 12
        .{ .text = "ab", .score = -1.0 }, // 13: equal priority to "ba" (-1.0)
        .{ .text = "ba", .score = -1.0 }, // 14: tie -> leftmost "ab" wins in "abab"
        .{ .text = "in", .score = -1.0 }, // 15
        .{ .text = "ing", .score = -2.0 }, // 16
        .{ .text = "pl", .score = -3.0 }, // 17
        .{ .text = "pla", .score = -4.0 }, // 18
        .{ .text = "play", .score = -5.0 }, // 19
        .{ .text = k_ms ++ "play", .score = -6.0 }, // 20
        // Korean Hangul two-syllable merge: "hangeul" (han + geul).
        .{ .text = "\xed\x95\x9c", .score = -30.0 }, // 21: han
        .{ .text = "\xea\xb8\x80", .score = -31.0 }, // 22: geul
        .{ .text = k_ms ++ "\xed\x95\x9c", .score = -7.0 }, // 23: _han
        .{ .text = k_ms ++ "\xed\x95\x9c\xea\xb8\x80", .score = -8.0 }, // 24: _hangeul
    };

    var wire: [4096]u8 = undefined;
    const tvoc_len = try test_sut.writeVocab(.{
        .model_type = .bpe,
        .flags = test_sut.default_flags,
        .unk_id = 0,
        .bos_id = 1,
        .eos_id = 2,
    }, &pieces, &wire);
    const view = try test_sut.TvocView.open(wire[0..tvoc_len]);

    var work: [4096]u8 = undefined;
    var ids: [32]u32 = undefined;
    var out: [64]u8 = undefined;

    // "playing" -> [_play, ing] -> "playing".
    const needed = try test_sut.minWorkBufBytes(16, .bpe);
    const n1 = try view.encode("playing", 0, work[0..needed], &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 20, 16 }, ids[0..n1]);
    try std.testing.expectEqualStrings("playing", out[0..try view.decode(ids[0..n1], &out)]);

    // "abab" -> left-to-right tie-break on score -1.0 picks (0..2)="ab", then (2..4)="ab".
    const n2 = try view.encode("abab", 0, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 4, 13, 13 }, ids[0..n2]);
    try std.testing.expectEqualStrings("abab", out[0..try view.decode(ids[0..n2], &out)]);

    // Korean Hangul BPE merge + user-defined placeholder: "hangeul __G01__".
    const n3 = try view.encode("\xed\x95\x9c\xea\xb8\x80 __G01__", test_sut.enc_add_bos | test_sut.enc_add_eos, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 1, 24, 4, 3, 2 }, ids[0..n3]);
    try std.testing.expectEqualStrings("\xed\x95\x9c\xea\xb8\x80 __G01__", out[0..try view.decode(ids[0..n3], &out)]);
}

test "unknown collapsing vs byte fallback UTF-8 reassembly and replacement" {
    // Byte-fallback disabled: adjacent unknown codepoints merge into single unk_id.
    const no_bf_pieces = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .unknown }, // 0
        .{ .text = k_ms, .score = -1.0 }, // 1
        .{ .text = "A", .score = -2.0 }, // 2
    };
    var wire_no_bf: [1024]u8 = undefined;
    const len_no_bf = try test_sut.writeVocab(.{
        .model_type = .unigram,
        .flags = test_sut.default_flags,
        .unk_id = 0,
    }, &no_bf_pieces, &wire_no_bf);
    const v_no_bf = try test_sut.TvocView.open(wire_no_bf[0..len_no_bf]);

    var work: [2048]u8 = undefined;
    var ids: [32]u32 = undefined;
    var out: [64]u8 = undefined;

    const u_n = try v_no_bf.encode("A\xf0\x9f\x98\x80?!", 0, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 1, 2, 0 }, ids[0..u_n]);
    const u_dec = try v_no_bf.decode(ids[0..u_n], &out);
    try std.testing.expectEqualStrings("A \xe2\x81\x87 ", out[0..u_dec]);

    // Byte-fallback enabled: multi-byte kanji U+6F22 (E6 BC A2) decomposes and reassembles cleanly.
    const bf_pieces = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .unknown }, // 0
        .{ .text = k_ms, .score = -1.0 }, // 1
        .{ .text = "<0xE6>", .score = 0.0, .kind = .byte }, // 2
        .{ .text = "<0xBC>", .score = 0.0, .kind = .byte }, // 3
        .{ .text = "<0xA2>", .score = 0.0, .kind = .byte }, // 4
        .{ .text = "<0xFF>", .score = 0.0, .kind = .byte }, // 5 (invalid lone byte)
        .{ .text = "<0x41>", .score = 0.0, .kind = .byte }, // 6 ('A')
    };
    var wire_bf: [2048]u8 = undefined;
    const len_bf = try test_sut.writeVocab(.{
        .model_type = .unigram,
        .flags = test_sut.default_flags | test_sut.flag_byte_fallback,
        .unk_id = 0,
    }, &bf_pieces, &wire_bf);
    const v_bf = try test_sut.TvocView.open(wire_bf[0..len_bf]);

    const bf_n = try v_bf.encode("\xe6\xbc\xa2", 0, &work, &ids);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 1, 2, 3, 4 }, ids[0..bf_n]);
    try std.testing.expectEqualStrings("\xe6\xbc\xa2", out[0..try v_bf.decode(ids[0..bf_n], &out)]);

    // Lone invalid byte token <0xFF> yields U+FFFD followed cleanly by 'A'.
    const bad_dec = try v_bf.decode(&[_]u32{ 1, 5, 6 }, &out);
    try std.testing.expectEqualStrings("\xef\xbf\xbdA", out[0..bad_dec]);
}

test "encode and decode preserve transactional no-write guarantees on errors" {
    const pieces = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .unknown }, // 0
        .{ .text = k_ms ++ "ok", .score = -1.0 }, // 1
    };
    var wire: [1024]u8 = undefined;
    const tvoc_len = try test_sut.writeVocab(.{
        .model_type = .unigram,
        .flags = test_sut.default_flags,
        .unk_id = 0,
    }, &pieces, &wire);
    const view = try test_sut.TvocView.open(wire[0..tvoc_len]);

    var work: [512]u8 = undefined;
    var out_ids = [_]u32{ 0xAAAA_AAAA, 0xBBBB_BBBB };
    try std.testing.expectError(error.InvalidSize, view.encode("ok", 0, work[0..4], &out_ids));
    try std.testing.expectEqual(@as(u32, 0xAAAA_AAAA), out_ids[0]);

    var zero_ids = [_]u32{};
    try std.testing.expectError(error.InvalidSize, view.encode("ok", 0, &work, &zero_ids));

    try std.testing.expectError(error.InvalidArg, view.encode("\xff", 0, &work, &out_ids));
    try std.testing.expectEqual(@as(u32, 0xAAAA_AAAA), out_ids[0]);

    try std.testing.expectError(error.NotSupported, view.encode("ok", test_sut.enc_add_bos, &work, &out_ids));
    try std.testing.expectError(error.NotSupported, view.encode("ok", test_sut.enc_add_eos, &work, &out_ids));

    var out_utf8 = [_]u8{ 0x5A, 0x5A };
    try std.testing.expectError(error.OutOfRange, view.decode(&[_]u32{99}, &out_utf8));
    try std.testing.expectEqual(@as(u8, 0x5A), out_utf8[0]);

    try std.testing.expectError(error.InvalidSize, view.decode(&[_]u32{1}, out_utf8[0..1]));
    try std.testing.expectEqual(@as(u8, 0x5A), out_utf8[0]);
}

test "TVOC reader rejects corrupt magic, CRC mismatches, bad byte tokens, and bad indices" {
    const pieces = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .unknown },
        .{ .text = "a", .score = -1.0 },
        .{ .text = "<0x0A>", .score = 0.0, .kind = .byte },
    };
    var wire: [512]u8 = undefined;
    const tvoc_len = try test_sut.writeVocab(.{
        .model_type = .unigram,
        .flags = test_sut.default_flags,
        .unk_id = 0,
    }, &pieces, &wire);

    // Truncated and corrupted magic / CRC.
    try std.testing.expectError(error.InvalidSize, test_sut.TvocView.open(wire[0..32]));
    try std.testing.expectError(error.InvalidSize, test_sut.TvocView.open(wire[0 .. tvoc_len - 1]));

    var bad = wire;
    bad[0] ^= 0xFF;
    try std.testing.expectError(error.ValidationFailed, test_sut.TvocView.open(bad[0..tvoc_len]));

    bad = wire;
    bad[4] = 9; // bad version
    try std.testing.expectError(error.NotSupported, test_sut.TvocView.open(bad[0..tvoc_len]));

    bad = wire;
    bad[tvoc_len - 1] ^= 0x01; // flip last pool byte -> CRC mismatch
    try std.testing.expectError(error.CrcMismatch, test_sut.TvocView.open(bad[0..tvoc_len]));

    // Reject malformed byte token text and wrong unk_id kind at write time.
    const bad_byte = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .unknown },
        .{ .text = "<0xzz>", .score = 0.0, .kind = .byte },
    };
    try std.testing.expectError(error.InvalidArg, test_sut.writeVocab(.{ .model_type = .unigram, .unk_id = 0 }, &bad_byte, &wire));

    const bad_unk = [_]test_sut.PieceInput{
        .{ .text = "<unk>", .score = 0.0, .kind = .normal },
    };
    try std.testing.expectError(error.InvalidArg, test_sut.writeVocab(.{ .model_type = .unigram, .unk_id = 0 }, &bad_unk, &wire));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure evaluation metrics for manga/webtoon translation benchmarking:
//! IoU box detection precision/recall/F1, UTF-8 codepoint Levenshtein CER,
//! and character n-gram F-score (chrF).

const std = @import("std");

/// Axis-aligned bounding box in page coordinates.
pub const Box = struct {
    x: u16,
    y: u16,
    w: u16,
    h: u16,
};

/// Detection precision, recall, F1, and match counts on a page or aggregate.
pub const DetMetrics = struct {
    tp: u32 = 0,
    fp: u32 = 0,
    fn_count: u32 = 0,

    pub fn precision(self: DetMetrics) f64 {
        const denom: u64 = @as(u64, self.tp) + @as(u64, self.fp);
        if (denom == 0) return if (self.fn_count == 0) 1.0 else 0.0;
        return @as(f64, @floatFromInt(self.tp)) / @as(f64, @floatFromInt(denom));
    }

    pub fn recall(self: DetMetrics) f64 {
        const denom: u64 = @as(u64, self.tp) + @as(u64, self.fn_count);
        if (denom == 0) return if (self.fp == 0) 1.0 else 0.0;
        return @as(f64, @floatFromInt(self.tp)) / @as(f64, @floatFromInt(denom));
    }

    pub fn f1(self: DetMetrics) f64 {
        const p = self.precision();
        const r = self.recall();
        if (p + r == 0.0) return 0.0;
        return (2.0 * p * r) / (p + r);
    }

    pub fn add(self: *DetMetrics, other: DetMetrics) void {
        self.tp +|= other.tp;
        self.fp +|= other.fp;
        self.fn_count +|= other.fn_count;
    }
};

/// Compute Intersection-over-Union of two axis-aligned boxes.
pub fn boxIoU(a: Box, b: Box) f64 {
    const ax0: u32 = a.x;
    const ay0: u32 = a.y;
    const ax1: u32 = @as(u32, a.x) + a.w;
    const ay1: u32 = @as(u32, a.y) + a.h;

    const bx0: u32 = b.x;
    const by0: u32 = b.y;
    const bx1: u32 = @as(u32, b.x) + b.w;
    const by1: u32 = @as(u32, b.y) + b.h;

    const ix0 = @max(ax0, bx0);
    const iy0 = @max(ay0, by0);
    const ix1 = @min(ax1, bx1);
    const iy1 = @min(ay1, by1);

    const iw: u64 = if (ix1 > ix0) ix1 - ix0 else 0;
    const ih: u64 = if (iy1 > iy0) iy1 - iy0 else 0;
    const inter: u64 = iw * ih;
    if (inter == 0) return 0.0;

    const area_a: u64 = @as(u64, a.w) * a.h;
    const area_b: u64 = @as(u64, b.w) * b.h;
    const union_area = area_a + area_b - inter;
    if (union_area == 0) return 0.0;
    return @as(f64, @floatFromInt(inter)) / @as(f64, @floatFromInt(union_area));
}

/// Score greedy 1-to-1 box matches against ground truth at `iou_threshold`.
pub fn scoreDetection(
    allocator: std.mem.Allocator,
    preds: []const Box,
    refs: []const Box,
    iou_threshold: f64,
) !DetMetrics {
    const matched = try allocator.alloc(bool, refs.len);
    defer allocator.free(matched);
    @memset(matched, false);

    var out = DetMetrics{};
    for (preds) |pred| {
        var best_iou: f64 = -1.0;
        var best_idx: ?usize = null;
        for (refs, 0..) |ref, ri| {
            if (matched[ri]) continue;
            const iou = boxIoU(pred, ref);
            if (iou >= iou_threshold and iou > best_iou) {
                best_iou = iou;
                best_idx = ri;
            }
        }
        if (best_idx) |idx| {
            matched[idx] = true;
            out.tp += 1;
        } else {
            out.fp += 1;
        }
    }
    for (matched) |m| {
        if (!m) out.fn_count += 1;
    }
    return out;
}

/// Decode a UTF-8 slice into Unicode scalar codepoints, replacing invalid bytes
/// with U+FFFD so metric calculation never fails on corrupted model bytes.
pub fn toCodepoints(allocator: std.mem.Allocator, utf8: []const u8) ![]u21 {
    var list: std.ArrayList(u21) = .empty;
    errdefer list.deinit(allocator);

    var i: usize = 0;
    while (i < utf8.len) {
        const seq_len = std.unicode.utf8ByteSequenceLength(utf8[i]) catch {
            try list.append(allocator, 0xFFFD);
            i += 1;
            continue;
        };
        if (utf8.len - i < seq_len) {
            try list.append(allocator, 0xFFFD);
            break;
        }
        const cp = std.unicode.utf8Decode(utf8[i .. i + seq_len]) catch {
            try list.append(allocator, 0xFFFD);
            i += 1;
            continue;
        };
        try list.append(allocator, cp);
        i += seq_len;
    }
    return list.toOwnedSlice(allocator);
}

/// Compute Levenshtein edit distance over UTF-8 codepoint sequences and
/// return (edits, reference_length).
pub fn codepointEdits(
    allocator: std.mem.Allocator,
    hypothesis_utf8: []const u8,
    reference_utf8: []const u8,
) !struct { edits: u32, ref_len: u32 } {
    const hyp = try toCodepoints(allocator, hypothesis_utf8);
    defer allocator.free(hyp);
    const ref = try toCodepoints(allocator, reference_utf8);
    defer allocator.free(ref);

    if (ref.len == 0) {
        return .{ .edits = @intCast(hyp.len), .ref_len = 0 };
    }
    if (hyp.len == 0) {
        return .{ .edits = @intCast(ref.len), .ref_len = @intCast(ref.len) };
    }

    var prev = try allocator.alloc(u32, ref.len + 1);
    defer allocator.free(prev);
    var curr = try allocator.alloc(u32, ref.len + 1);
    defer allocator.free(curr);

    for (0..ref.len + 1) |j| {
        prev[j] = @intCast(j);
    }

    for (hyp) |hcp| {
        curr[0] = prev[0] + 1;
        for (ref, 0..) |rcp, j| {
            const cost: u32 = if (hcp == rcp) 0 else 1;
            const del_cost = prev[j + 1] + 1;
            const ins_cost = curr[j] + 1;
            const sub_cost = prev[j] + cost;
            curr[j + 1] = @min(@min(del_cost, ins_cost), sub_cost);
        }
        @memcpy(prev, curr);
    }

    return .{ .edits = prev[ref.len], .ref_len = @intCast(ref.len) };
}

/// Compute Character Error Rate (edits / max(1, ref_len)).
pub fn computeCer(
    allocator: std.mem.Allocator,
    hypothesis_utf8: []const u8,
    reference_utf8: []const u8,
) !f64 {
    const res = try codepointEdits(allocator, hypothesis_utf8, reference_utf8);
    if (res.ref_len == 0) return if (res.edits == 0) 0.0 else 1.0;
    return @as(f64, @floatFromInt(res.edits)) / @as(f64, @floatFromInt(res.ref_len));
}

fn stripWhitespaceCodepoints(allocator: std.mem.Allocator, utf8: []const u8) ![]u21 {
    const all = try toCodepoints(allocator, utf8);
    defer allocator.free(all);

    var out: std.ArrayList(u21) = .empty;
    errdefer out.deinit(allocator);
    for (all) |cp| {
        if (cp <= 0x7F and std.ascii.isWhitespace(@intCast(cp))) continue;
        try out.append(allocator, cp);
    }
    return out.toOwnedSlice(allocator);
}

fn countNgramOverlap(
    allocator: std.mem.Allocator,
    hyp: []const u21,
    ref: []const u21,
    n: usize,
) !struct { matches: u32, hyp_total: u32, ref_total: u32 } {
    if (hyp.len < n or ref.len < n) {
        return .{
            .matches = 0,
            .hyp_total = if (hyp.len >= n) @intCast(hyp.len - n + 1) else 0,
            .ref_total = if (ref.len >= n) @intCast(ref.len - n + 1) else 0,
        };
    }

    const hyp_count = hyp.len - n + 1;
    const ref_count = ref.len - n + 1;
    const used = try allocator.alloc(bool, ref_count);
    defer allocator.free(used);
    @memset(used, false);

    var matches: u32 = 0;
    for (0..hyp_count) |i| {
        const h_slice = hyp[i .. i + n];
        for (0..ref_count) |j| {
            if (used[j]) continue;
            if (std.mem.eql(u21, h_slice, ref[j .. j + n])) {
                used[j] = true;
                matches += 1;
                break;
            }
        }
    }

    return .{
        .matches = matches,
        .hyp_total = @intCast(hyp_count),
        .ref_total = @intCast(ref_count),
    };
}

/// Corpus-level chrF accumulator (Popovic 2015, n=1..6, beta=2.0 -> 0..100%).
pub const ChrFAccum = struct {
    pub const max_n: usize = 6;
    pub const beta: f64 = 2.0;

    matches: [max_n]u64 = @splat(0),
    hyp_totals: [max_n]u64 = @splat(0),
    ref_totals: [max_n]u64 = @splat(0),

    pub fn addSentence(
        self: *ChrFAccum,
        allocator: std.mem.Allocator,
        hypothesis_utf8: []const u8,
        reference_utf8: []const u8,
    ) !void {
        const hyp = try stripWhitespaceCodepoints(allocator, hypothesis_utf8);
        defer allocator.free(hyp);
        const ref = try stripWhitespaceCodepoints(allocator, reference_utf8);
        defer allocator.free(ref);

        for (1..max_n + 1) |n| {
            const ov = try countNgramOverlap(allocator, hyp, ref, n);
            self.matches[n - 1] += ov.matches;
            self.hyp_totals[n - 1] += ov.hyp_total;
            self.ref_totals[n - 1] += ov.ref_total;
        }
    }

    pub fn score(self: ChrFAccum) f64 {
        var sum_p: f64 = 0.0;
        var sum_r: f64 = 0.0;
        var active_orders: usize = 0;

        for (0..max_n) |idx| {
            if (self.hyp_totals[idx] == 0 and self.ref_totals[idx] == 0) continue;
            active_orders += 1;
            if (self.hyp_totals[idx] > 0) {
                sum_p += @as(f64, @floatFromInt(self.matches[idx])) /
                    @as(f64, @floatFromInt(self.hyp_totals[idx]));
            }
            if (self.ref_totals[idx] > 0) {
                sum_r += @as(f64, @floatFromInt(self.matches[idx])) /
                    @as(f64, @floatFromInt(self.ref_totals[idx]));
            }
        }
        if (active_orders == 0) return 0.0;
        const orders_f: f64 = @floatFromInt(active_orders);
        const avg_p = sum_p / orders_f;
        const avg_r = sum_r / orders_f;
        const beta_sq = beta * beta;
        const denom = beta_sq * avg_p + avg_r;
        if (denom == 0.0) return 0.0;
        return 100.0 * ((1.0 + beta_sq) * avg_p * avg_r) / denom;
    }
};

/// Compute single-sentence chrF6 score in [0.0, 100.0].
pub fn computeChrF(
    allocator: std.mem.Allocator,
    hypothesis_utf8: []const u8,
    reference_utf8: []const u8,
) !f64 {
    var acc = ChrFAccum{};
    try acc.addSentence(allocator, hypothesis_utf8, reference_utf8);
    return acc.score();
}

/// Corpus-level BLEU-4 accumulator (Papineni et al. 2002, add-1 smoothing
/// for higher-order n-grams on short sentences, scaled to 0..100).
pub const BleuAccum = struct {
    pub const max_n: usize = 4;
    matches: [max_n]u64 = @splat(0),
    hyp_totals: [max_n]u64 = @splat(0),
    hyp_len: u64 = 0,
    ref_len: u64 = 0,
    fn splitWords(allocator: std.mem.Allocator, text: []const u8) ![][]const u8 {
        var out: std.ArrayList([]const u8) = .empty;
        errdefer out.deinit(allocator);
        var it = std.mem.tokenizeAny(u8, text, " \t\r\n.,!?;:\"'()");
        while (it.next()) |tok| try out.append(allocator, tok);
        return out.toOwnedSlice(allocator);
    }
    pub fn addSentence(self: *BleuAccum, allocator: std.mem.Allocator, hyp_utf8: []const u8, ref_utf8: []const u8) !void {
        const hyp = try splitWords(allocator, hyp_utf8);
        defer allocator.free(hyp);
        const ref = try splitWords(allocator, ref_utf8);
        defer allocator.free(ref);
        self.hyp_len += hyp.len;
        self.ref_len += ref.len;
        for (1..max_n + 1) |n| {
            if (hyp.len < n or ref.len < n) continue;
            const h_cnt = hyp.len - n + 1;
            const r_cnt = ref.len - n + 1;
            const used = try allocator.alloc(bool, r_cnt);
            defer allocator.free(used);
            @memset(used, false);
            var hit: u64 = 0;
            for (0..h_cnt) |i| {
                for (0..r_cnt) |j| {
                    if (used[j]) continue;
                    var eq = true;
                    for (0..n) |k| {
                        if (!std.ascii.eqlIgnoreCase(hyp[i + k], ref[j + k])) {
                            eq = false;
                            break;
                        }
                    }
                    if (eq) {
                        used[j] = true;
                        hit += 1;
                        break;
                    }
                }
            }
            self.matches[n - 1] += hit;
            self.hyp_totals[n - 1] += @intCast(h_cnt);
        }
    }
    pub fn score(self: BleuAccum) f64 {
        if (self.hyp_len == 0 or self.ref_len == 0) return 0.0;
        var log_sum: f64 = 0.0;
        var active: usize = 0;
        for (0..max_n) |idx| {
            if (self.hyp_totals[idx] == 0) continue;
            active += 1;
            const smooth: u64 = if (idx > 0 and self.matches[idx] == 0) 1 else 0;
            const num: f64 = @floatFromInt(self.matches[idx] +| smooth);
            const den: f64 = @floatFromInt(self.hyp_totals[idx] +| smooth);
            if (num <= 0.0) return 0.0;
            log_sum += @log(num / den);
        }
        if (active == 0) return 0.0;
        const bp: f64 = if (self.hyp_len > self.ref_len) 1.0 else @exp(1.0 - (@as(f64, @floatFromInt(self.ref_len)) / @as(f64, @floatFromInt(self.hyp_len))));
        return 100.0 * bp * @exp(log_sum / @as(f64, @floatFromInt(active)));
    }
};
pub fn computeBleu4(allocator: std.mem.Allocator, hyp_utf8: []const u8, ref_utf8: []const u8) !f64 {
    var acc = BleuAccum{};
    try acc.addSentence(allocator, hyp_utf8, ref_utf8);
    return acc.score();
}

test "toCodepoints handles truncated UTF-8 sequences and DetMetrics avoids u32 overflow" {
    const alloc = std.testing.allocator;
    // Valid ASCII + truncated 3-byte lead (0xE3 0x81)
    const cps = try toCodepoints(alloc, &.{ 'A', 0xE3, 0x81 });
    defer alloc.free(cps);
    try std.testing.expectEqualSlices(u21, &.{ 'A', 0xFFFD }, cps);

    var m = DetMetrics{ .tp = std.math.maxInt(u32), .fp = 1, .fn_count = 1 };
    try std.testing.expect(m.precision() > 0.99);
    try std.testing.expect(m.recall() > 0.99);
    m.add(.{ .tp = 10, .fp = 10, .fn_count = 10 });
    try std.testing.expectEqual(std.math.maxInt(u32), m.tp);
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Knuth-Plass optimal paragraph line-breaking with hanging punctuation (RA8FW-1773).
//!
//! Pure freestanding Zig, zero heap allocation. Implements the TeX box-glue-penalty
//! dynamic programming line-breaking algorithm over a bounded sliding window of
//! active candidate nodes (`k_max_active = 64`, `k_max_nodes = 1024`), with:
//! - Fitness classes (tight / normal / loose / very loose) & adjacent fitness penalties
//! - Consecutive flagged-hyphen demerits
//! - Optical margin alignment (left & right hanging punctuation + hanging hyphens)
//! - Emergency-stretch fallback and guaranteed termination on overfull boxes
//! - Exact Bresenham glue distribution for flush left-and-right justification.

const std = @import("std");
const hyphen_mod = @import("reflow_hyphen.zig");

pub const k_inf_penalty: i32 = 10_000;
pub const k_forced_break_penalty: i32 = -10_000;
pub const k_default_hyphen_penalty: i32 = 50;

pub const k_max_active: usize = 64;
pub const k_max_nodes: usize = 1024;
pub const k_max_paragraph_items: usize = 2048;

pub const ItemKind = enum(u2) {
    box = 0,
    glue = 1,
    penalty = 2,
};

/// Single Knuth-Plass paragraph element (box, glue, or penalty).
pub const Item = struct {
    kind: ItemKind,
    width: i32,
    stretch: i32 = 0,
    shrink: i32 = 0,
    penalty: i32 = 0,
    flagged: bool = false,
    hanging_left: i32 = 0,
    hanging_right: i32 = 0,
    source_start: u32 = 0,
    source_len: u32 = 0,
};

/// Configuration parameters for Knuth-Plass paragraph breaking.
pub const Config = struct {
    line_width: i32,
    first_line_indent: i32 = 0,
    tolerance: f32 = 2.0,
    emergency_stretch: i32 = 0,
    line_penalty: i32 = 10,
    flagged_demerit: i64 = 3000,
    fitness_demerit: i64 = 3000,
    hyphen_penalty: i32 = k_default_hyphen_penalty,
    enable_hanging_punctuation: bool = true,
    justify_last_line: bool = false,
};

/// Resolved line span emitted by `breakParagraph` or `breakGreedy`.
pub const BreakLine = struct {
    start_item: u32,
    end_item: u32,
    adjustment_ratio: f32,
    natural_width: i32,
    target_width: i32,
    left_protrusion: i32,
    right_protrusion: i32,
    hyphenated: bool,
    fitness_class: u2,
    demerits: i64,
};

/// Positioned box emitted by `distributeLine` / `layoutParagraph`.
pub const BoxPlacement = struct {
    x: i32,
    width: i32,
    source_start: u32,
    source_len: u32,
    line_index: u32,
    trailing_hyphen: bool,
};

/// Result summary for a formatted paragraph.
pub const ParagraphMetrics = struct {
    line_count: usize = 0,
    placement_count: usize = 0,
    total_demerits: i64 = 0,
    used_emergency_pass: bool = false,
};

/// Callback measuring UTF-8 text width in caller units (pixels or fixed-point).
pub const MeasureFn = *const fn (ctx: ?*anyopaque, text: []const u8) i32;

/// Return optical right-margin hanging percentage (0..100) for trailing codepoint.
pub fn hangingRightPct(cp: u21) u8 {
    return switch (cp) {
        '-', 0x2010, 0x2011, 0x00AD => 70, // hyphens
        '.', ',', '\'', 0x2019 => 70, // period, comma, apostrophe, right single quote
        '"', 0x201D, ';', ':' => 50, // quotes, semicolon, colon
        '!', '?', ')', ']' => 30,
        0x3001, 0x3002, 0xFF0C, 0xFF0E => 50, // CJK 、 。 ， ．
        else => 0,
    };
}

/// Return optical left-margin hanging percentage (0..100) for leading codepoint.
pub fn hangingLeftPct(cp: u21) u8 {
    return switch (cp) {
        '"', '\'', 0x201C, 0x2018 => 50, // opening quotes
        '(', '[', 0x300C, 0x300E, 0xFF08 => 40, // opening brackets
        else => 0,
    };
}

fn classifyFitness(r: f32) u2 {
    if (!std.math.isFinite(r)) return 3;
    if (r < -0.5) return 0;
    if (r <= 0.5) return 1;
    if (r <= 1.0) return 2;
    return 3;
}

fn computeBadness(r: f32) i64 {
    if (!std.math.isFinite(r)) return 10_000;
    const abs_r = @abs(r);
    if (abs_r > 10.0) return 10_000;
    const b_f = 100.0 * abs_r * abs_r * abs_r;
    if (!std.math.isFinite(b_f) or b_f >= 10_000.0) return 10_000;
    return @intFromFloat(@round(b_f));
}

inline fn isFeasibleBreak(items: []const Item, idx: usize) bool {
    const it = items[idx];
    return switch (it.kind) {
        .box => false,
        .glue => idx > 0 and items[idx - 1].kind == .box,
        .penalty => it.penalty < k_inf_penalty,
    };
}

fn lineTargetWidth(cfg: Config, line_number: u32) i32 {
    if (line_number == 1 and cfg.first_line_indent > 0 and cfg.first_line_indent < cfg.line_width) {
        return cfg.line_width - cfg.first_line_indent;
    }
    return cfg.line_width;
}

/// Advance past discardable glue/non-forced-penalty items after a break.
fn firstContentAfterBreak(items: []const Item, break_idx: usize) usize {
    var pos = break_idx;
    if (pos < items.len and (items[pos].kind == .glue or items[pos].kind == .penalty)) {
        pos += 1;
    }
    while (pos < items.len) : (pos += 1) {
        const it = items[pos];
        if (it.kind == .box) break;
        if (it.kind == .penalty and it.penalty <= k_forced_break_penalty) break;
    }
    return pos;
}

fn leadingHanging(items: []const Item, start_idx: usize, end_idx: usize, enable: bool) i32 {
    if (!enable) return 0;
    var i = start_idx;
    while (i < end_idx and i < items.len) : (i += 1) {
        if (items[i].kind == .box) return items[i].hanging_left;
    }
    return 0;
}

fn trailingHanging(items: []const Item, start_idx: usize, break_idx: usize, enable: bool) i32 {
    if (!enable or break_idx >= items.len) return 0;
    if (items[break_idx].kind == .penalty and items[break_idx].width > 0) {
        return items[break_idx].hanging_right;
    }
    var i = break_idx;
    while (i > start_idx) {
        i -= 1;
        if (items[i].kind == .box) return items[i].hanging_right;
    }
    return 0;
}

const Node = struct {
    position: u32 = 0, // break item index (0xFFFF_FFFF = paragraph start sentinel)
    content_start: u32 = 0, // first content item index of line starting after this break
    line: u32 = 0,
    fitness: u2 = 1,
    flagged: bool = false,
    sum_w: i32 = 0,
    sum_y: i32 = 0,
    sum_z: i32 = 0,
    demerits: i64 = 0,
    ratio: f32 = 0.0,
    natural_w: i32 = 0,
    target_w: i32 = 0,
    hang_l: i32 = 0,
    hang_r: i32 = 0,
    parent: u16 = 0xFFFF,
};

const BreakPassResult = struct {
    ok: bool,
    line_count: usize,
    total_demerits: i64,
};

fn runKnuthPlassPass(
    items: []const Item,
    cfg: Config,
    tolerance: f32,
    extra_stretch: i32,
    out_lines: []BreakLine,
) BreakPassResult {
    if (items.len == 0 or out_lines.len == 0 or cfg.line_width <= 0) {
        return .{ .ok = true, .line_count = 0, .total_demerits = 0 };
    }

    var nodes: [k_max_nodes]Node = undefined;
    var node_count: usize = 1;
    nodes[0] = .{
        .position = std.math.maxInt(u32),
        .content_start = 0,
        .line = 0,
        .fitness = 1,
        .flagged = false,
        .sum_w = 0,
        .sum_y = 0,
        .sum_z = 0,
        .demerits = 0,
        .parent = 0xFFFF,
    };

    var active: [k_max_active]u16 = undefined;
    var active_count: usize = 1;
    active[0] = 0;

    // Running prefix sums over items[0..idx].
    var run_w: i32 = 0;
    var run_y: i32 = 0;
    var run_z: i32 = 0;

    for (items, 0..) |it, idx| {
        if (isFeasibleBreak(items, idx)) {
            const penalty_val: i32 = if (it.kind == .penalty) it.penalty else 0;
            const break_w: i32 = if (it.kind == .penalty) it.width else 0;
            const is_flagged = (it.kind == .penalty) and it.flagged;
            const is_forced = (it.kind == .penalty) and (it.penalty <= k_forced_break_penalty);

            // Best candidate per fitness class 0..3.
            var best_dem: [4]i64 = .{ std.math.maxInt(i64), std.math.maxInt(i64), std.math.maxInt(i64), std.math.maxInt(i64) };
            var best_node: [4]Node = undefined;
            var has_best: [4]bool = .{ false, false, false, false };

            // Compute sums after skipping discardable items following this break.
            const next_start = firstContentAfterBreak(items, idx);
            var after_w = run_w;
            var after_y = run_y;
            var after_z = run_z;
            var k = idx;
            while (k < next_start and k < items.len) : (k += 1) {
                if (items[k].kind == .glue) {
                    after_w += items[k].width;
                    after_y += items[k].stretch;
                    after_z += items[k].shrink;
                } else if (items[k].kind == .box) {
                    after_w += items[k].width;
                }
            }

            var write_a: usize = 0;
            for (0..active_count) |ai| {
                const a_idx = active[ai];
                const a = nodes[a_idx];

                const line_num = a.line + 1;
                const base_target = lineTargetWidth(cfg, line_num);
                const hang_l = leadingHanging(items, a.content_start, idx + 1, cfg.enable_hanging_punctuation);
                const hang_r = trailingHanging(items, a.content_start, idx, cfg.enable_hanging_punctuation);
                const eff_target = base_target + hang_l + hang_r;

                const actual_w = (run_w - a.sum_w) + break_w;
                const avail_y = (run_y - a.sum_y) + extra_stretch;
                const avail_z = run_z - a.sum_z;

                var ratio: f32 = 0.0;
                if (actual_w < eff_target) {
                    if (avail_y > 0) {
                        ratio = @as(f32, @floatFromInt(eff_target - actual_w)) / @as(f32, @floatFromInt(avail_y));
                    } else {
                        ratio = 10_000.0;
                    }
                } else if (actual_w > eff_target) {
                    if (avail_z > 0) {
                        ratio = @as(f32, @floatFromInt(eff_target - actual_w)) / @as(f32, @floatFromInt(avail_z));
                    } else {
                        ratio = -10_000.0;
                    }
                }

                // Deactivate active node if line is too tight or forced break reached.
                const deactivate = (ratio < -1.0) or is_forced;

                if (ratio >= -1.0 and ratio <= tolerance) {
                    const bad = computeBadness(ratio);
                    const lp_bad = @as(i64, cfg.line_penalty) + bad;
                    var dem: i64 = lp_bad * lp_bad;
                    if (penalty_val >= 0) {
                        dem += @as(i64, penalty_val) * @as(i64, penalty_val);
                    } else if (!is_forced) {
                        dem -= @as(i64, penalty_val) * @as(i64, penalty_val);
                    }
                    if (is_flagged and a.flagged) {
                        dem += cfg.flagged_demerit;
                    }
                    const fit = classifyFitness(ratio);
                    const fit_diff: i32 = @as(i32, fit) - @as(i32, a.fitness);
                    if (fit_diff > 1 or fit_diff < -1) {
                        dem += cfg.fitness_demerit;
                    }
                    const total_dem = a.demerits +| dem;
                    if (total_dem < best_dem[fit]) {
                        best_dem[fit] = total_dem;
                        has_best[fit] = true;
                        best_node[fit] = .{
                            .position = @intCast(idx),
                            .content_start = @intCast(next_start),
                            .line = line_num,
                            .fitness = fit,
                            .flagged = is_flagged,
                            .sum_w = after_w,
                            .sum_y = after_y,
                            .sum_z = after_z,
                            .demerits = total_dem,
                            .ratio = if (is_forced and !cfg.justify_last_line and ratio > 0.0) 0.0 else ratio,
                            .natural_w = actual_w,
                            .target_w = base_target,
                            .hang_l = hang_l,
                            .hang_r = hang_r,
                            .parent = a_idx,
                        };
                    }
                }

                if (!deactivate) {
                    active[write_a] = a_idx;
                    write_a += 1;
                }
            }
            active_count = write_a;

            // Insert winning candidate for each fitness class into bounded pools.
            for (0..4) |fc| {
                if (!has_best[fc]) continue;
                if (node_count >= k_max_nodes) {
                    return .{ .ok = false, .line_count = 0, .total_demerits = std.math.maxInt(i64) };
                }
                const new_idx: u16 = @intCast(node_count);
                nodes[new_idx] = best_node[fc];
                node_count += 1;

                if (active_count < k_max_active) {
                    active[active_count] = new_idx;
                    active_count += 1;
                } else {
                    // Evict highest-demerit active node to keep sliding window strictly bounded.
                    var worst_slot: usize = 0;
                    var worst_dem: i64 = nodes[active[0]].demerits;
                    for (1..active_count) |slot| {
                        if (nodes[active[slot]].demerits > worst_dem) {
                            worst_dem = nodes[active[slot]].demerits;
                            worst_slot = slot;
                        }
                    }
                    if (best_node[fc].demerits < worst_dem) {
                        active[worst_slot] = new_idx;
                    }
                }
            }

            // If all active nodes died before paragraph end, this tolerance pass failed.
            if (active_count == 0) {
                return .{ .ok = false, .line_count = 0, .total_demerits = std.math.maxInt(i64) };
            }
        }

        if (it.kind == .box) {
            run_w += it.width;
        } else if (it.kind == .glue) {
            run_w += it.width;
            run_y += it.stretch;
            run_z += it.shrink;
        }
    }

    // Pick lowest-demerit surviving active node.
    var best_end = active[0];
    for (1..active_count) |ai| {
        if (nodes[active[ai]].demerits < nodes[best_end].demerits) {
            best_end = active[ai];
        }
    }

    // Reconstruct path backwards into temporary stack buffer, then reverse into `out_lines`.
    var chain: [k_max_nodes]u16 = undefined;
    var depth: usize = 0;
    var cur = best_end;
    while (cur != 0 and cur != 0xFFFF and depth < chain.len) {
        chain[depth] = cur;
        depth += 1;
        cur = nodes[cur].parent;
    }

    const emit_count = @min(depth, out_lines.len);
    for (0..emit_count) |i| {
        const n = nodes[chain[depth - 1 - i]];
        const prev_node = nodes[n.parent];
        const prev_dem = prev_node.demerits;
        const end_it = n.position;
        const is_hyph = end_it < items.len and items[end_it].kind == .penalty and items[end_it].width > 0;
        out_lines[i] = .{
            .start_item = prev_node.content_start,
            .end_item = end_it,
            .adjustment_ratio = n.ratio,
            .natural_width = n.natural_w,
            .target_width = n.target_w,
            .left_protrusion = n.hang_l,
            .right_protrusion = n.hang_r,
            .hyphenated = is_hyph,
            .fitness_class = n.fitness,
            .demerits = n.demerits - prev_dem,
        };
    }

    return .{
        .ok = true,
        .line_count = emit_count,
        .total_demerits = nodes[best_end].demerits,
    };
}

/// Optimal Knuth-Plass paragraph line breaker with bounded sliding window and
/// automatic emergency-stretch + greedy fallback. Never allocates heap memory.
pub fn breakParagraph(
    items: []const Item,
    cfg: Config,
    out_lines: []BreakLine,
) ParagraphMetrics {
    const pass1 = runKnuthPlassPass(items, cfg, cfg.tolerance, 0, out_lines);
    if (pass1.ok and pass1.line_count > 0) {
        return .{
            .line_count = pass1.line_count,
            .total_demerits = pass1.total_demerits,
            .used_emergency_pass = false,
        };
    }

    // Emergency pass with expanded tolerance and emergency stretch.
    const emerg_stretch: i32 = if (cfg.emergency_stretch > 0)
        cfg.emergency_stretch
    else
        @max(@divTrunc(cfg.line_width, 4), 24);
    const pass2 = runKnuthPlassPass(items, cfg, @max(cfg.tolerance * 4.0, 10.0), emerg_stretch, out_lines);
    if (pass2.ok and pass2.line_count > 0) {
        return .{
            .line_count = pass2.line_count,
            .total_demerits = pass2.total_demerits,
            .used_emergency_pass = true,
        };
    }

    // Guaranteed greedy fallback (handles single overfull boxes wider than line_width).
    const g = breakGreedy(items, cfg, out_lines);
    return .{
        .line_count = g.line_count,
        .total_demerits = g.total_demerits,
        .used_emergency_pass = true,
    };
}

/// Standard greedy first-fit line-breaking over the same Knuth-Plass item stream,
/// computing exact Knuth-Plass demerits so callers/tests can compare quality.
pub fn breakGreedy(
    items: []const Item,
    cfg: Config,
    out_lines: []BreakLine,
) ParagraphMetrics {
    var line_count: usize = 0;
    var total_dem: i64 = 0;
    var start: usize = 0;
    var prev_fit: u2 = 1;
    var prev_flagged = false;

    while (start < items.len and line_count < out_lines.len) {
        const line_num: u32 = @intCast(line_count + 1);
        const target = lineTargetWidth(cfg, line_num);
        const hang_l = leadingHanging(items, start, items.len, cfg.enable_hanging_punctuation);

        var run_w: i32 = 0;
        var run_y: i32 = 0;
        var run_z: i32 = 0;
        var last_fit_break: ?usize = null;
        var last_fit_w: i32 = 0;
        var last_fit_y: i32 = 0;
        var last_fit_z: i32 = 0;
        var chosen_break: ?usize = null;
        var chosen_w: i32 = 0;
        var chosen_y: i32 = 0;
        var chosen_z: i32 = 0;

        var i = start;
        while (i < items.len) : (i += 1) {
            const it = items[i];
            if (isFeasibleBreak(items, i)) {
                const bw: i32 = if (it.kind == .penalty) it.width else 0;
                const hang_r = trailingHanging(items, start, i, cfg.enable_hanging_punctuation);
                const eff_target = target + hang_l + hang_r;
                const is_forced = (it.kind == .penalty) and (it.penalty <= k_forced_break_penalty);

                if (run_w + bw <= eff_target + run_z) {
                    last_fit_break = i;
                    last_fit_w = run_w + bw;
                    last_fit_y = run_y;
                    last_fit_z = run_z;
                    if (is_forced) {
                        chosen_break = i;
                        chosen_w = last_fit_w;
                        chosen_y = last_fit_y;
                        chosen_z = last_fit_z;
                        break;
                    }
                } else {
                    if (last_fit_break) |lb| {
                        chosen_break = lb;
                        chosen_w = last_fit_w;
                        chosen_y = last_fit_y;
                        chosen_z = last_fit_z;
                    } else {
                        chosen_break = i;
                        chosen_w = run_w + bw;
                        chosen_y = run_y;
                        chosen_z = run_z;
                    }
                    break;
                }
            }
            if (it.kind == .box) {
                run_w += it.width;
            } else if (it.kind == .glue) {
                run_w += it.width;
                run_y += it.stretch;
                run_z += it.shrink;
            }
        }

        const brk = chosen_break orelse last_fit_break orelse (items.len - 1);
        const hang_r = trailingHanging(items, start, brk, cfg.enable_hanging_punctuation);
        const eff_target = target + hang_l + hang_r;
        const is_forced = items[brk].kind == .penalty and items[brk].penalty <= k_forced_break_penalty;
        const is_flagged = items[brk].kind == .penalty and items[brk].flagged;
        const pen_val: i32 = if (items[brk].kind == .penalty) items[brk].penalty else 0;

        var ratio: f32 = 0.0;
        if (chosen_w < eff_target) {
            ratio = if (chosen_y > 0) @as(f32, @floatFromInt(eff_target - chosen_w)) / @as(f32, @floatFromInt(chosen_y)) else 10_000.0;
        } else if (chosen_w > eff_target) {
            ratio = if (chosen_z > 0) @as(f32, @floatFromInt(eff_target - chosen_w)) / @as(f32, @floatFromInt(chosen_z)) else -10_000.0;
        }
        const bad = computeBadness(ratio);
        const lp_bad = @as(i64, cfg.line_penalty) + bad;
        var dem: i64 = lp_bad * lp_bad;
        if (pen_val >= 0) dem += @as(i64, pen_val) * @as(i64, pen_val) else if (!is_forced) dem -= @as(i64, pen_val) * @as(i64, pen_val);
        if (is_flagged and prev_flagged) dem += cfg.flagged_demerit;
        const fit = classifyFitness(ratio);
        const fdiff: i32 = @as(i32, fit) - @as(i32, prev_fit);
        if (fdiff > 1 or fdiff < -1) dem += cfg.fitness_demerit;

        out_lines[line_count] = .{
            .start_item = @intCast(start),
            .end_item = @intCast(brk),
            .adjustment_ratio = if (is_forced and !cfg.justify_last_line and ratio > 0.0) 0.0 else ratio,
            .natural_width = chosen_w,
            .target_width = target,
            .left_protrusion = hang_l,
            .right_protrusion = hang_r,
            .hyphenated = items[brk].kind == .penalty and items[brk].width > 0,
            .fitness_class = fit,
            .demerits = dem,
        };
        total_dem +|= dem;
        line_count += 1;
        prev_fit = fit;
        prev_flagged = is_flagged;

        const next = firstContentAfterBreak(items, brk);
        if (next <= start) break;
        start = next;
    }

    return .{
        .line_count = line_count,
        .total_demerits = total_dem,
        .used_emergency_pass = false,
    };
}

/// Tokenize UTF-8 paragraph text into Knuth-Plass box/glue/penalty items with
/// optional Liang hyphenation and hanging punctuation protrusion values.
pub fn buildParagraphItems(
    text: []const u8,
    measure: MeasureFn,
    measure_ctx: ?*anyopaque,
    hyphen_dict: ?hyphen_mod.HyphenDict,
    cfg: Config,
    out_items: []Item,
) usize {
    var count: usize = 0;
    const space_w = @max(measure(measure_ctx, " "), 1);
    const space_stretch = @max(@divTrunc(space_w * 2 + 1, 3), 2);
    const space_shrink = @max(@divTrunc(space_w, 3), 1);
    const hyphen_w = @max(measure(measure_ctx, "-"), 1);
    const hyphen_hang = @divTrunc(hyphen_w * @as(i32, hangingRightPct('-')), 100);

    var i: usize = 0;
    while (i < text.len) {
        while (i < text.len and isAsciiSpace(text[i])) : (i += 1) {}
        if (i >= text.len) break;

        if (count > 0) {
            if (count >= out_items.len) break;
            out_items[count] = .{
                .kind = .glue,
                .width = space_w,
                .stretch = space_stretch,
                .shrink = space_shrink,
            };
            count += 1;
        }

        const word_start = i;
        while (i < text.len and !isAsciiSpace(text[i])) : (i += 1) {}
        const word = text[word_start..i];

        // Extract alphabetic core for hyphenation (strip leading/trailing punctuation).
        var core_start: usize = 0;
        while (core_start < word.len and isAsciiPunct(word[core_start])) : (core_start += 1) {}
        var core_end: usize = word.len;
        while (core_end > core_start and isAsciiPunct(word[core_end - 1])) : (core_end -= 1) {}

        var breaks: [32]u16 = undefined;
        var n_breaks: usize = 0;
        if (hyphen_dict) |dict| {
            if (core_end > core_start) {
                n_breaks = dict.hyphenate(word[core_start..core_end], &breaks);
                for (0..n_breaks) |bi| breaks[bi] += @intCast(core_start);
            }
        }

        var seg_start: usize = 0;
        for (0..n_breaks + 1) |si| {
            const seg_end = if (si < n_breaks) @as(usize, breaks[si]) else word.len;
            const seg = word[seg_start..seg_end];
            if (count >= out_items.len) break;

            const w = measure(measure_ctx, seg);
            const hl = if (si == 0) computeLeftHang(seg, measure, measure_ctx) else 0;
            const hr = if (si == n_breaks) computeRightHang(seg, measure, measure_ctx) else 0;

            out_items[count] = .{
                .kind = .box,
                .width = w,
                .hanging_left = hl,
                .hanging_right = hr,
                .source_start = @intCast(word_start + seg_start),
                .source_len = @intCast(seg.len),
            };
            count += 1;

            if (si < n_breaks and count < out_items.len) {
                out_items[count] = .{
                    .kind = .penalty,
                    .width = hyphen_w,
                    .penalty = cfg.hyphen_penalty,
                    .flagged = true,
                    .hanging_right = hyphen_hang,
                };
                count += 1;
            }
            seg_start = seg_end;
        }
    }

    // Append TeX finishing glue + forced break penalty.
    if (out_items.len >= 2 and count <= out_items.len - 2) {
        out_items[count] = .{
            .kind = .glue,
            .width = 0,
            .stretch = if (cfg.justify_last_line) 0 else 100_000,
            .shrink = 0,
        };
        count += 1;
        out_items[count] = .{
            .kind = .penalty,
            .width = 0,
            .penalty = k_forced_break_penalty,
        };
        count += 1;
    }
    return count;
}

/// Lay out a full UTF-8 paragraph into positioned `BoxPlacement`s with exact
/// justified glue distribution and hanging punctuation offsets (zero heap).
pub fn layoutParagraph(
    text: []const u8,
    measure: MeasureFn,
    measure_ctx: ?*anyopaque,
    hyphen_dict: ?hyphen_mod.HyphenDict,
    cfg: Config,
    out_lines: []BreakLine,
    out_placements: []BoxPlacement,
) ParagraphMetrics {
    var items: [k_max_paragraph_items]Item = undefined;
    const n_items = buildParagraphItems(text, measure, measure_ctx, hyphen_dict, cfg, &items);
    if (n_items == 0) return .{};

    var metrics = breakParagraph(items[0..n_items], cfg, out_lines);
    var p_count: usize = 0;

    for (out_lines[0..metrics.line_count], 0..) |line, li| {
        const indent: i32 = if (li == 0) cfg.first_line_indent else 0;
        const start_x: i32 = indent - line.left_protrusion;
        const is_last = (li + 1 == metrics.line_count);
        const justify = (!is_last) or cfg.justify_last_line;

        // Count glue slots and natural width on this line for exact integer distribution.
        var glue_count: i32 = 0;
        var box_and_glue_w: i32 = 0;
        var idx: usize = line.start_item;
        while (idx < line.end_item and idx < n_items) : (idx += 1) {
            const it = items[idx];
            if (it.kind == .box) {
                box_and_glue_w += it.width;
            } else if (it.kind == .glue) {
                box_and_glue_w += it.width;
                glue_count += 1;
            }
        }
        if (line.hyphenated and line.end_item < n_items) {
            box_and_glue_w += items[line.end_item].width;
        }

        const eff_target = line.target_width + line.left_protrusion + line.right_protrusion;
        const extra_total: i32 = if (justify and glue_count > 0) (eff_target - box_and_glue_w) else 0;
        const per_glue: i32 = if (glue_count > 0) @divTrunc(extra_total, glue_count) else 0;
        var rem: i32 = if (glue_count > 0) @rem(extra_total, glue_count) else 0;

        var x = start_x;
        var last_box_placement: ?usize = null;
        idx = line.start_item;
        while (idx < line.end_item and idx < n_items) : (idx += 1) {
            const it = items[idx];
            if (it.kind == .box) {
                if (p_count < out_placements.len) {
                    out_placements[p_count] = .{
                        .x = x,
                        .width = it.width,
                        .source_start = it.source_start,
                        .source_len = it.source_len,
                        .line_index = @intCast(li),
                        .trailing_hyphen = false,
                    };
                    last_box_placement = p_count;
                    p_count += 1;
                }
                x += it.width;
            } else if (it.kind == .glue) {
                var gw = it.width + per_glue;
                if (rem > 0) {
                    gw += 1;
                    rem -= 1;
                } else if (rem < 0) {
                    gw -= 1;
                    rem += 1;
                }
                x += @max(gw, 1);
            }
        }
        if (line.hyphenated) {
            if (last_box_placement) |lp| {
                out_placements[lp].trailing_hyphen = true;
            }
        }
    }

    metrics.placement_count = p_count;
    return metrics;
}

inline fn isAsciiSpace(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

inline fn isAsciiPunct(c: u8) bool {
    return switch (c) {
        '.', ',', ';', ':', '!', '?', '"', '\'', '(', ')', '[', ']', '-', '/' => true,
        else => false,
    };
}

fn decodeFirstCodepoint(s: []const u8) struct { cp: u21, len: usize } {
    if (s.len == 0) return .{ .cp = 0, .len = 0 };
    const len = std.unicode.utf8ByteSequenceLength(s[0]) catch return .{ .cp = s[0], .len = 1 };
    if (len > s.len) return .{ .cp = s[0], .len = 1 };
    const cp = std.unicode.utf8Decode(s[0..len]) catch return .{ .cp = s[0], .len = 1 };
    return .{ .cp = cp, .len = len };
}

fn decodeLastCodepoint(s: []const u8) struct { cp: u21, slice: []const u8 } {
    if (s.len == 0) return .{ .cp = 0, .slice = &.{} };
    var pos = s.len - 1;
    while (pos > 0 and (s[pos] & 0xC0) == 0x80) : (pos -= 1) {}
    const tail = s[pos..];
    const d = decodeFirstCodepoint(tail);
    return .{ .cp = d.cp, .slice = tail };
}

fn computeLeftHang(seg: []const u8, measure: MeasureFn, ctx: ?*anyopaque) i32 {
    const first = decodeFirstCodepoint(seg);
    const pct = hangingLeftPct(first.cp);
    if (pct == 0 or first.len == 0) return 0;
    const gw = measure(ctx, seg[0..first.len]);
    return @divTrunc(gw * @as(i32, pct), 100);
}

fn computeRightHang(seg: []const u8, measure: MeasureFn, ctx: ?*anyopaque) i32 {
    const last = decodeLastCodepoint(seg);
    const pct = hangingRightPct(last.cp);
    if (pct == 0 or last.slice.len == 0) return 0;
    const gw = measure(ctx, last.slice);
    return @divTrunc(gw * @as(i32, pct), 100);
}

test "reflow_knuth_plass guards NaN/Inf badness and tiny item buffers" {
    const testing = std.testing;
    try testing.expectEqual(@as(i64, 10_000), computeBadness(std.math.nan(f32)));
    try testing.expectEqual(@as(i64, 10_000), computeBadness(std.math.inf(f32)));
    try testing.expectEqual(@as(i64, 10_000), computeBadness(-std.math.inf(f32)));
    try testing.expectEqual(@as(u2, 3), classifyFitness(std.math.nan(f32)));

    const DummyMeasure = struct {
        fn measure(_: ?*anyopaque, s: []const u8) i32 {
            return @intCast(s.len * 8);
        }
    };
    var one_item: [1]Item = undefined;
    const n = buildParagraphItems("hello world", DummyMeasure.measure, null, null, .{ .line_width = 100 }, &one_item);
    try testing.expectEqual(@as(usize, 1), n);
}

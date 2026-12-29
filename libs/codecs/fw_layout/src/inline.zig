//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Inline Formatting Context (IFC) layout engine: whitespace collapsing,
//! greedy line breaking with soft-hyphen (`U+00AD`) insertion, CJK/hyphen/ZWSP
//! break opportunities, hard-break fallback, `text-indent`, UAX #9 bidi visual
//! reordering, horizontal alignment (`left`, `right`, `center`, `justify`),
//! inline images, and hyperlink hitbox recording.

const std = @import("std");
const arena_mod = @import("arena.zig");
const xhtml = @import("xhtml.zig");
const css = @import("css.zig");
const style_mod = @import("style.zig");
const bidi = @import("bidi.zig");
const dl_mod = @import("display_list.zig");

const FixedArena = arena_mod.FixedArena;
const ComputedStyle = style_mod.ComputedStyle;
const DisplayList = dl_mod.DisplayList;

pub const InlineKind = enum(u8) {
    word,
    space,
    soft_hyphen,
    hard_break,
    image,
};

pub const InlineAtom = struct {
    kind: InlineKind,
    text: []const u8 = "",
    width: i32 = 0,
    height: i32 = 0,
    ascent: i32 = 0,
    font_px: u16 = 18,
    flags: dl_mod.FontFlags = .{},
    color: css.Color = css.Color.black,
    bg_color: css.Color = css.Color.transparent,
    link_index: ?u32 = null,
    bidi_level: u8 = 0,
    /// Trailing hyphen width if this atom breaks at a soft hyphen.
    hyphen_width: i32 = 0,
    /// True if a line break is allowed immediately after this atom without inserting a hyphen.
    breakable_after: bool = false,
};

pub const InlineMetrics = struct {
    min_width: i32 = 0,
    max_width: i32 = 0,
};

pub const InlineContext = struct {
    arena: *FixedArena,
    doc: *const xhtml.Document,
    styles: []const ComputedStyle,
    dl: *DisplayList,
    measurer: dl_mod.FontMeasurer,
    prober: dl_mod.ImageProber,
    root_font_px: i32,
};

pub const BlockInlineParams = struct {
    x: i32,
    y: i32,
    max_width: i32,
    block_style: *const ComputedStyle,
    /// Emit paint ops (`true`) or only measure intrinsic widths (`false`).
    emit: bool = true,
};

pub const InlineResult = struct {
    height: i32 = 0,
    max_line_width: i32 = 0,
    line_count: u32 = 0,
};

/// Collect inline atoms from a contiguous slice of child nodes `[first_node..stop_node)`
/// (or all children of `parent_node` when `single_parent == true`) and lay them out.
pub fn layoutInlineRange(
    ctx: *InlineContext,
    start_node: xhtml.NodeIndex,
    stop_node: xhtml.NodeIndex,
    params: BlockInlineParams,
) arena_mod.Error!InlineResult {
    const cp = ctx.arena.checkpoint();
    // Keep emitted strings/ops in DisplayList (note: DisplayList grows in arena so we only
    // allocate temporary atom list in a separate scratch or keep strings in arena cleanly).
    _ = cp;

    var atoms: FixedArena.List(InlineAtom) = .{};
    var prev_was_space: bool = true;
    var cur = start_node;
    while (cur != stop_node and cur != xhtml.none) {
        try collectNodeAtoms(ctx, cur, null, params.max_width, &atoms, &prev_was_space);
        cur = ctx.doc.node(cur).next_sibling;
    }

    // Trim trailing collapsible space
    while (atoms.items.len > 0 and atoms.items[atoms.items.len - 1].kind == .space and
        params.block_style.white_space != .pre and params.block_style.white_space != .pre_wrap)
    {
        atoms.items = atoms.items[0 .. atoms.items.len - 1];
    }

    if (atoms.items.len == 0) return .{};

    // Determine paragraph base direction
    var base_dir = params.block_style.direction;
    if (!params.block_style.direction_explicit) {
        for (atoms.items) |at| {
            if (at.kind == .word and at.text.len > 0) {
                const inferred = bidi.inferBaseDirection(at.text);
                if (inferred == .rtl) {
                    base_dir = .rtl;
                    break;
                }
                // Check if first strong was LTR
                var found_strong = false;
                var p: usize = 0;
                while (p < at.text.len) {
                    const d = bidi.decodeUtf8(at.text, p);
                    if (d.len == 0) break;
                    p += d.len;
                    const cls = bidi.classifyBidi(d.cp);
                    if (cls == .l) {
                        found_strong = true;
                        break;
                    }
                }
                if (found_strong) {
                    base_dir = .ltr;
                    break;
                }
            }
        }
    }

    // Assign bidi embedding levels to each atom
    for (atoms.items) |*at| {
        if (at.kind == .word) {
            at.bidi_level = bidi.resolveRunLevel(at.text, base_dir);
            at.flags.rtl = (at.bidi_level & 1) == 1;
        } else {
            at.bidi_level = if (base_dir == .rtl) 1 else 0;
        }
    }

    return breakAndEmitLines(ctx, atoms.items, base_dir, params);
}

/// Measure intrinsic min-content and max-content widths of an inline node range
/// (used by CSS table column sizing).
pub fn measureIntrinsic(
    ctx: *InlineContext,
    start_node: xhtml.NodeIndex,
    stop_node: xhtml.NodeIndex,
    max_ref_width: i32,
) arena_mod.Error!InlineMetrics {
    var atoms: FixedArena.List(InlineAtom) = .{};
    var prev_was_space: bool = true;
    var cur = start_node;
    while (cur != stop_node and cur != xhtml.none) {
        try collectNodeAtoms(ctx, cur, null, max_ref_width, &atoms, &prev_was_space);
        cur = ctx.doc.node(cur).next_sibling;
    }

    var min_w: i32 = 0;
    var max_w: i32 = 0;
    var cur_line_w: i32 = 0;
    var cur_word_w: i32 = 0;

    for (atoms.items) |at| {
        switch (at.kind) {
            .hard_break => {
                max_w = @max(max_w, cur_line_w);
                min_w = @max(min_w, cur_word_w);
                cur_line_w = 0;
                cur_word_w = 0;
            },
            .space => {
                min_w = @max(min_w, cur_word_w);
                cur_word_w = 0;
                cur_line_w += at.width;
            },
            .soft_hyphen => {
                min_w = @max(min_w, cur_word_w + at.hyphen_width);
                cur_word_w = 0;
            },
            .word => {
                cur_line_w += at.width;
                cur_word_w += at.width;
                if (at.breakable_after) {
                    min_w = @max(min_w, cur_word_w);
                    cur_word_w = 0;
                }
            },
            .image => {
                min_w = @max(min_w, cur_word_w);
                min_w = @max(min_w, at.width);
                cur_word_w = 0;
                cur_line_w += at.width;
            },
        }
    }
    max_w = @max(max_w, cur_line_w);
    min_w = @max(min_w, cur_word_w);
    return .{ .min_width = min_w, .max_width = max_w };
}

fn collectNodeAtoms(
    ctx: *InlineContext,
    node_idx: xhtml.NodeIndex,
    active_link: ?u32,
    max_width: i32,
    out: *FixedArena.List(InlineAtom),
    prev_was_space: *bool,
) arena_mod.Error!void {
    const node = ctx.doc.node(node_idx);
    const st = &ctx.styles[node_idx];

    if (node.kind == .element) {
        if (st.display == .none) return;
        if (node.tag == .br) {
            try out.append(ctx.arena, .{
                .kind = .hard_break,
                .height = st.resolvedLineHeight(),
                .ascent = dl_mod.FontMeasurer.ascent(st.font_size_px),
                .font_px = st.font_size_px,
            });
            prev_was_space.* = true;
            return;
        }
        if (node.tag == .wbr) {
            try out.append(ctx.arena, .{
                .kind = .soft_hyphen,
                .hyphen_width = 0,
                .breakable_after = true,
            });
            return;
        }
        if (node.tag == .img) {
            const src = node.getAttr("src") orelse "";
            const sz = resolveImageSize(ctx, st, src, max_width);
            try out.append(ctx.arena, .{
                .kind = .image,
                .text = src,
                .width = sz.w,
                .height = sz.h,
                .ascent = sz.h,
                .link_index = active_link,
                .breakable_after = true,
            });
            prev_was_space.* = false;
            return;
        }

        var next_link = active_link;
        if (node.tag == .a) {
            if (node.getAttr("href")) |href| {
                if (href.len > 0) {
                    next_link = try ctx.dl.internLink(ctx.arena, href);
                }
            }
        }

        var child = node.first_child;
        while (child != xhtml.none) {
            try collectNodeAtoms(ctx, child, next_link, max_width, out, prev_was_space);
            child = ctx.doc.node(child).next_sibling;
        }
        return;
    }

    if (node.kind == .text) {
        try tokenizeTextIntoAtoms(ctx, node.text, st, active_link, out, prev_was_space);
    }
}

pub fn resolveImageSize(ctx: *const InlineContext, st: *const ComputedStyle, src: []const u8, max_width: i32) dl_mod.ImageSize {
    const intrinsic = ctx.prober.probe(src);
    const fs: i32 = @intCast(st.font_size_px);
    var w = if (st.width.unit != .auto and st.width.unit != .none)
        st.width.resolve(fs, ctx.root_font_px, max_width)
    else
        0;
    var h = if (st.height.unit != .auto and st.height.unit != .none)
        st.height.resolve(fs, ctx.root_font_px, max_width)
    else
        0;

    if (w > 0 and h == 0 and intrinsic.w > 0) {
        const sh = @divTrunc(@as(i64, intrinsic.h) * @as(i64, w), @as(i64, intrinsic.w));
        h = @intCast(std.math.clamp(sh, @as(i64, 1), @as(i64, std.math.maxInt(i32))));
    } else if (h > 0 and w == 0 and intrinsic.h > 0) {
        const sw = @divTrunc(@as(i64, intrinsic.w) * @as(i64, h), @as(i64, intrinsic.h));
        w = @intCast(std.math.clamp(sw, @as(i64, 1), @as(i64, std.math.maxInt(i32))));
    } else if (w == 0 and h == 0) {
        w = intrinsic.w;
        h = intrinsic.h;
    }

    if (max_width > 0 and w > max_width and w > 0) {
        const sh = @divTrunc(@as(i64, h) * @as(i64, max_width), @as(i64, w));
        h = @intCast(std.math.clamp(sh, @as(i64, 1), @as(i64, std.math.maxInt(i32))));
        w = max_width;
    }
    return .{ .w = @max(1, w), .h = @max(1, h) };
}

fn styleFontFlags(st: *const ComputedStyle) dl_mod.FontFlags {
    return .{
        .bold = st.font_bold,
        .italic = st.font_italic,
        .underline = st.text_decoration == .underline,
        .line_through = st.text_decoration == .line_through,
        .monospace = st.font_monospace,
    };
}

noinline fn appendStyledAtom(
    arena: *FixedArena,
    out: *FixedArena.List(InlineAtom),
    st: *const ComputedStyle,
    link_idx: ?u32,
    kind: InlineKind,
    text: []const u8,
    width: i32,
    hyphen_w: i32,
    breakable: bool,
) arena_mod.Error!void {
    try out.append(arena, .{
        .kind = kind,
        .text = text,
        .width = width,
        .height = st.resolvedLineHeight(),
        .ascent = dl_mod.FontMeasurer.ascent(st.font_size_px),
        .font_px = st.font_size_px,
        .flags = styleFontFlags(st),
        .color = st.color,
        .bg_color = st.background_color,
        .link_index = link_idx,
        .hyphen_width = hyphen_w,
        .breakable_after = breakable,
    });
}

fn tokenizeTextIntoAtoms(
    ctx: *InlineContext,
    text: []const u8,
    st: *const ComputedStyle,
    link_idx: ?u32,
    out: *FixedArena.List(InlineAtom),
    prev_was_space: *bool,
) arena_mod.Error!void {
    const flags = styleFontFlags(st);
    const preserve_ws = (st.white_space == .pre or st.white_space == .pre_wrap);
    const space_w = ctx.measurer.measureCodepoint(' ', st.font_size_px, flags);
    const hyphen_w = ctx.measurer.measureCodepoint('-', st.font_size_px, flags);

    var pos: usize = 0;
    while (pos < text.len) {
        const d = bidi.decodeUtf8(text, pos);
        if (d.len == 0) break;

        if (preserve_ws and d.cp == '\n') {
            pos += d.len;
            try appendStyledAtom(ctx.arena, out, st, link_idx, .hard_break, "", 0, 0, false);
            prev_was_space.* = true;
            continue;
        }

        if (!preserve_ws and bidi.isSpaceCp(d.cp)) {
            pos += d.len;
            if (!prev_was_space.*) {
                try appendStyledAtom(ctx.arena, out, st, link_idx, .space, " ", space_w, 0, true);
                prev_was_space.* = true;
            }
            continue;
        }

        if (preserve_ws and d.cp == ' ') {
            pos += d.len;
            try appendStyledAtom(ctx.arena, out, st, link_idx, .space, " ", space_w, 0, st.white_space == .pre_wrap);
            prev_was_space.* = false;
            continue;
        }

        if (bidi.isSoftHyphen(d.cp)) {
            pos += d.len;
            try appendStyledAtom(ctx.arena, out, st, link_idx, .soft_hyphen, "", 0, hyphen_w, true);
            continue;
        }

        if (bidi.isZeroWidthSpace(d.cp)) {
            pos += d.len;
            try appendStyledAtom(ctx.arena, out, st, link_idx, .soft_hyphen, "", 0, 0, true);
            continue;
        }

        if (bidi.isCjkBreakable(d.cp)) {
            const start = pos;
            pos += d.len;
            const slice = text[start..pos];
            const w = ctx.measurer.measureCodepoint(d.cp, st.font_size_px, flags);
            try appendStyledAtom(ctx.arena, out, st, link_idx, .word, slice, w, 0, true);
            prev_was_space.* = false;
            continue;
        }

        // Accumulate contiguous non-space, non-shy, non-CJK word (splitting after '-')
        const start = pos;
        var w: i32 = 0;
        var ended_with_hyphen = false;
        while (pos < text.len) {
            const nd = bidi.decodeUtf8(text, pos);
            if (nd.len == 0) break;
            if (preserve_ws and (nd.cp == '\n' or nd.cp == ' ')) break;
            if (!preserve_ws and bidi.isSpaceCp(nd.cp)) break;
            if (bidi.isSoftHyphen(nd.cp) or bidi.isZeroWidthSpace(nd.cp) or bidi.isCjkBreakable(nd.cp)) break;
            w += ctx.measurer.measureCodepoint(nd.cp, st.font_size_px, flags);
            pos += nd.len;
            if (nd.cp == '-' and pos < text.len) {
                ended_with_hyphen = true;
                break;
            }
        }
        try appendStyledAtom(ctx.arena, out, st, link_idx, .word, text[start..pos], w, 0, ended_with_hyphen);
        prev_was_space.* = false;
    }
}

const PlacedRun = struct {
    atom: InlineAtom,
    bidi_level: u8 = 0,
    append_hyphen: bool = false,
};

fn breakAndEmitLines(
    ctx: *InlineContext,
    atoms: []const InlineAtom,
    base_dir: bidi.Direction,
    params: BlockInlineParams,
) arena_mod.Error!InlineResult {
    const fs: i32 = @intCast(params.block_style.font_size_px);
    const first_indent = params.block_style.text_indent.resolve(fs, ctx.root_font_px, params.max_width);
    const allow_wrap = (params.block_style.white_space != .nowrap and params.block_style.white_space != .pre);
    const align_mode = params.block_style.text_align.resolve(base_dir);

    var y = params.y;
    var max_line_w: i32 = 0;
    var line_idx: u32 = 0;
    var i: usize = 0;
    var stack_runs: [16]PlacedRun = undefined;
    var heap_runs: FixedArena.List(PlacedRun) = .{};

    while (i < atoms.len) {
        // Skip leading collapsible spaces on wrapped lines
        if (line_idx > 0 and params.block_style.white_space == .normal) {
            while (i < atoms.len and atoms[i].kind == .space) : (i += 1) {}
            if (i >= atoms.len) break;
        }

        const indent: i32 = if (line_idx == 0) first_indent else 0;
        const avail_w: i32 = @max(1, params.max_width - indent);

        var line_end = i;
        var cur_w: i32 = 0;
        var last_break_end: ?usize = null;
        var last_break_hyphen = false;
        var ended_by_hard_break = false;

        while (line_end < atoms.len) {
            const at = atoms[line_end];
            if (at.kind == .hard_break) {
                ended_by_hard_break = true;
                break;
            }
            if (at.kind == .soft_hyphen) {
                if (allow_wrap and cur_w + at.hyphen_width <= avail_w) {
                    last_break_end = line_end + 1;
                    last_break_hyphen = at.hyphen_width > 0;
                }
                line_end += 1;
                continue;
            }

            if (allow_wrap and cur_w + at.width > avail_w and (line_end > i or last_break_end != null)) {
                if (at.kind == .space) {
                    // Space overflows: break here and drop trailing space
                    last_break_end = line_end;
                    last_break_hyphen = false;
                    break;
                }
                if (last_break_end) |be| {
                    line_end = be;
                    break;
                }
                // Oversized single unbreakable token at start of line -> force progress
                if (line_end == i) {
                    line_end = i + 1;
                }
                break;
            }

            cur_w += at.width;
            line_end += 1;

            if (allow_wrap and (at.kind == .space or at.breakable_after)) {
                last_break_end = line_end;
                last_break_hyphen = false;
            }
        }

        var emit_end = line_end;
        var next_i = line_end;
        var insert_hyphen = false;

        if (ended_by_hard_break) {
            next_i = line_end + 1;
        } else if (line_end < atoms.len) {
            if (last_break_end != null and last_break_end.? == line_end and last_break_hyphen) {
                insert_hyphen = true;
            }
        }

        // Trim trailing space atoms from the visual line (when wrapping normally)
        if (params.block_style.white_space == .normal or params.block_style.white_space == .nowrap) {
            while (emit_end > i and atoms[emit_end - 1].kind == .space) {
                emit_end -= 1;
            }
        }
        // If line is oversized single word with no break, try character splitting
        var split_forced: ?InlineAtom = null;
        var split_consumed_bytes: usize = 0;
        if (allow_wrap and emit_end == i + 1 and atoms[i].kind == .word and atoms[i].width > avail_w) {
            const split = splitWordToFit(ctx.measurer, atoms[i], avail_w);
            if (split.bytes > 0 and split.bytes < atoms[i].text.len) {
                split_forced = atoms[i];
                split_forced.?.text = atoms[i].text[0..split.bytes];
                split_forced.?.width = split.width;
                split_consumed_bytes = split.bytes;
            }
        }

        // Build placed runs for this line (excluding invisible soft_hyphen markers)
        var stack_len: usize = 0;
        heap_runs.clearRetainingCapacity();
        var line_h: i32 = params.block_style.resolvedLineHeight();
        var line_ascent: i32 = dl_mod.FontMeasurer.ascent(params.block_style.font_size_px);
        var line_content_w: i32 = 0;

        if (split_forced) |sf| {
            const orig = atoms[i];
            line_h = @max(line_h, sf.height);
            line_ascent = @max(line_ascent, sf.ascent);
            var tail_off: usize = 0;
            var first_chunk = true;
            while (tail_off < orig.text.len) {
                var rem_atom = orig;
                var cur_w_fit: i32 = 0;
                if (first_chunk) {
                    rem_atom = sf;
                    tail_off = split_consumed_bytes;
                    cur_w_fit = sf.width;
                } else {
                    rem_atom.text = orig.text[tail_off..];
                    rem_atom.width = ctx.measurer.measureText(rem_atom.text, rem_atom.font_px, rem_atom.flags);
                    const chunk = splitWordToFit(ctx.measurer, rem_atom, params.max_width);
                    const take = if (chunk.bytes == 0) rem_atom.text.len else chunk.bytes;
                    rem_atom.text = rem_atom.text[0..take];
                    cur_w_fit = if (chunk.bytes == 0) rem_atom.width else chunk.width;
                    rem_atom.width = cur_w_fit;
                    tail_off += take;
                }
                const cur_indent: i32 = if (first_chunk) indent else 0;
                const cur_avail: i32 = if (first_chunk) avail_w else params.max_width;
                first_chunk = false;
                stack_runs[0] = .{ .atom = rem_atom, .bidi_level = rem_atom.bidi_level };
                const sub_last = (tail_off >= orig.text.len and i + 1 >= atoms.len);
                try emitLineRuns(ctx, stack_runs[0..1], params.x + cur_indent, y, cur_avail, line_h, line_ascent, align_mode, sub_last, base_dir, params.emit);
                max_line_w = @max(max_line_w, cur_w_fit + cur_indent);
                y += line_h;
                line_idx += 1;
            }
            i = next_i;
            continue;
        }

        var k = i;
        while (k < emit_end) : (k += 1) {
            const at = atoms[k];
            if (at.kind == .soft_hyphen) continue;
            const run: PlacedRun = .{ .atom = at, .bidi_level = at.bidi_level };
            if (heap_runs.items.len > 0) {
                try heap_runs.append(ctx.arena, run);
            } else if (stack_len < stack_runs.len) {
                stack_runs[stack_len] = run;
                stack_len += 1;
            } else {
                try heap_runs.appendSlice(ctx.arena, stack_runs[0..stack_len]);
                try heap_runs.append(ctx.arena, run);
            }
            line_h = @max(line_h, at.height);
            line_ascent = @max(line_ascent, at.ascent);
            line_content_w += at.width;
        }

        const active_runs: []PlacedRun = if (heap_runs.items.len > 0) heap_runs.items else stack_runs[0..stack_len];
        if (insert_hyphen and active_runs.len > 0) {
            var last_run = &active_runs[active_runs.len - 1];
            const hw = ctx.measurer.measureCodepoint('-', last_run.atom.font_px, last_run.atom.flags);
            last_run.append_hyphen = true;
            last_run.atom.width += hw;
            line_content_w += hw;
        }

        const is_last_line = ended_by_hard_break or (next_i >= atoms.len);
        try emitLineRuns(ctx, active_runs, params.x + indent, y, avail_w, line_h, line_ascent, align_mode, is_last_line, base_dir, params.emit);
        max_line_w = @max(max_line_w, line_content_w + indent);
        y += line_h;
        line_idx += 1;

        if (next_i <= i) {
            i += 1;
        } else {
            i = next_i;
        }
    }

    return .{
        .height = y - params.y,
        .max_line_width = max_line_w,
        .line_count = line_idx,
    };
}

const SplitFit = struct {
    bytes: usize,
    width: i32,
};

fn splitWordToFit(measurer: dl_mod.FontMeasurer, atom: InlineAtom, max_w: i32) SplitFit {
    var pos: usize = 0;
    var w: i32 = 0;
    while (pos < atom.text.len) {
        const d = bidi.decodeUtf8(atom.text, pos);
        if (d.len == 0) break;
        const cw = measurer.measureCodepoint(d.cp, atom.font_px, atom.flags);
        if (pos > 0 and w + cw > max_w) break;
        w += cw;
        pos += d.len;
    }
    return .{ .bytes = pos, .width = w };
}

fn emitLineRuns(
    ctx: *InlineContext,
    runs: []PlacedRun,
    line_x: i32,
    line_y: i32,
    avail_w: i32,
    line_h: i32,
    line_ascent: i32,
    align_mode: style_mod.TextAlign,
    is_last_line: bool,
    base_dir: bidi.Direction,
    emit: bool,
) arena_mod.Error!void {
    if (!emit) return;

    // Record atomic line break region for pagination
    try ctx.dl.atoms.append(ctx.arena, .{
        .y_top = line_y,
        .y_bottom = line_y + line_h,
    });

    if (runs.len == 0) return;

    // UAX #9 L2 visual reordering
    bidi.reorderVisual(PlacedRun, runs);

    var total_w: i32 = 0;
    var space_count: i32 = 0;
    for (runs) |r| {
        total_w += r.atom.width;
        if (r.atom.kind == .space) space_count += 1;
    }

    const slack = @max(0, avail_w - total_w);
    const effective_align: style_mod.TextAlign = if (align_mode == .justify and (is_last_line or space_count == 0))
        (if (base_dir == .rtl) .right else .left)
    else
        align_mode;

    var cur_x: i32 = switch (effective_align) {
        .right => line_x + slack,
        .center => line_x + @divTrunc(slack, 2),
        else => line_x,
    };

    const extra_per_space: i32 = if (effective_align == .justify and space_count > 0) @divTrunc(slack, space_count) else 0;
    var extra_rem: i32 = if (effective_align == .justify and space_count > 0) @rem(slack, space_count) else 0;

    const baseline_y = line_y + line_ascent;

    for (runs) |r| {
        const at = r.atom;
        var run_w = at.width;
        if (at.kind == .space and effective_align == .justify) {
            run_w += extra_per_space;
            if (extra_rem > 0) {
                run_w += 1;
                extra_rem -= 1;
            }
        }

        if (at.kind == .image) {
            const img_y = baseline_y - at.height;
            const rect: dl_mod.Rect = .{ .x = cur_x, .y = img_y, .w = at.width, .h = at.height };
            try ctx.dl.ops.append(ctx.arena, .{
                .kind = .image,
                .rect = rect,
                .text = at.text,
                .link_index = at.link_index,
            });
            if (at.link_index) |target_index| {
                try ctx.dl.link_rects.append(ctx.arena, .{
                    .rect = rect,
                    .target_index = target_index,
                    .page_index = 0,
                });
            }
            cur_x += run_w;
            continue;
        }

        if (at.kind == .word or (at.kind == .space and (at.flags.underline or at.bg_color.a > 0))) {
            var out_text = at.text;
            if (at.flags.rtl and at.kind == .word and at.text.len > 0) {
                const rev_buf = try ctx.arena.alloc(u8, at.text.len + (if (r.append_hyphen) @as(usize, 1) else 0));
                const rev = bidi.reverseUtf8Codepoints(at.text, rev_buf[0..at.text.len]);
                if (r.append_hyphen) {
                    rev_buf[at.text.len] = '-';
                    out_text = rev_buf[0 .. at.text.len + 1];
                } else {
                    out_text = rev;
                }
            } else if (r.append_hyphen) {
                const hyph_buf = try ctx.arena.alloc(u8, at.text.len + 1);
                @memcpy(hyph_buf[0..at.text.len], at.text);
                hyph_buf[at.text.len] = '-';
                out_text = hyph_buf;
            }

            const rect: dl_mod.Rect = .{ .x = cur_x, .y = line_y, .w = run_w, .h = line_h };
            if (at.bg_color.a > 0) {
                try ctx.dl.ops.append(ctx.arena, .{
                    .kind = .fill_rect,
                    .rect = rect,
                    .color = at.bg_color,
                });
            }
            try ctx.dl.ops.append(ctx.arena, .{
                .kind = .text_run,
                .rect = rect,
                .color = at.color,
                .font_px = at.font_px,
                .flags = at.flags,
                .baseline_y = baseline_y,
                .text = out_text,
                .link_index = at.link_index,
            });
            if (at.link_index) |target_index| {
                try ctx.dl.link_rects.append(ctx.arena, .{
                    .rect = rect,
                    .target_index = target_index,
                    .page_index = 0,
                });
            }
        }
        cur_x += run_w;
    }
}

test "inline: measureIntrinsic computes min and max widths for wrapped text" {
    const testing = std.testing;
    var buf: [64 * 1024]u8 = undefined;
    var a = FixedArena.init(&buf);
    const doc = try xhtml.parse(&a, "<p>alpha beta gamma</p>");
    var sheet: css.Stylesheet = .{};
    const styles = try style_mod.resolveTree(&a, &doc, &sheet, .{ .font_px = 16 });
    var dl: DisplayList = .{};
    var ictx = InlineContext{
        .arena = &a,
        .doc = &doc,
        .styles = styles,
        .dl = &dl,
        .measurer = .{},
        .prober = .{},
        .root_font_px = 16,
    };
    var p_idx: xhtml.NodeIndex = xhtml.none;
    for (doc.nodes, 0..) |n, i| {
        if (n.kind == .element and n.tag == .p) {
            p_idx = @intCast(i);
            break;
        }
    }
    const m = try measureIntrinsic(&ictx, doc.node(p_idx).first_child, xhtml.none, 200);
    try testing.expect(m.min_width > 0);
    try testing.expect(m.max_width > m.min_width);
}

test "inline: layoutInlineRange wraps lines, honors br, and records hyperlink hitboxes" {
    const testing = std.testing;
    var buf: [64 * 1024]u8 = undefined;
    var a = FixedArena.init(&buf);
    const doc = try xhtml.parse(&a, "<p>hello <a href=\"ch02.xhtml\">world</a><br/>next</p>");
    var sheet: css.Stylesheet = .{};
    const styles = try style_mod.resolveTree(&a, &doc, &sheet, .{ .font_px = 16 });
    var dl: DisplayList = .{};
    var ictx = InlineContext{
        .arena = &a,
        .doc = &doc,
        .styles = styles,
        .dl = &dl,
        .measurer = .{},
        .prober = .{},
        .root_font_px = 16,
    };
    var p_idx: xhtml.NodeIndex = xhtml.none;
    for (doc.nodes, 0..) |n, i| {
        if (n.kind == .element and n.tag == .p) {
            p_idx = @intCast(i);
            break;
        }
    }
    const res = try layoutInlineRange(&ictx, doc.node(p_idx).first_child, xhtml.none, .{
        .x = 0,
        .y = 0,
        .max_width = 200,
        .block_style = &styles[p_idx],
        .emit = true,
    });
    try testing.expect(res.line_count >= 2);
    try testing.expect(res.height > 0);
    try testing.expect(dl.link_targets.items.len >= 1);
    try testing.expectEqualStrings("ch02.xhtml", dl.link_targets.items[0].href);
}

test "inline: lines with more than 16 runs spill cleanly to arena and reuse buffer" {
    const testing = std.testing;
    var buf: [64 * 1024]u8 = undefined;
    var a = FixedArena.init(&buf);
    const html = "<p>a b c d e f g h i j k l m n o p q r s t<br/>u v w x y z 1 2 3 4 5 6 7 8 9 0 aa bb</p>";
    const doc = try xhtml.parse(&a, html);
    var sheet: css.Stylesheet = .{};
    const styles = try style_mod.resolveTree(&a, &doc, &sheet, .{ .font_px = 10 });
    var dl: DisplayList = .{};
    var ictx = InlineContext{
        .arena = &a,
        .doc = &doc,
        .styles = styles,
        .dl = &dl,
        .measurer = .{},
        .prober = .{},
        .root_font_px = 10,
    };
    var p_idx: xhtml.NodeIndex = xhtml.none;
    for (doc.nodes, 0..) |n, idx| {
        if (n.kind == .element and n.tag == .p) {
            p_idx = @intCast(idx);
            break;
        }
    }
    const res = try layoutInlineRange(&ictx, doc.node(p_idx).first_child, xhtml.none, .{
        .x = 0,
        .y = 0,
        .max_width = 2000,
        .block_style = &styles[p_idx],
        .emit = true,
    });
    try testing.expectEqual(@as(u32, 2), res.line_count);
    var text_ops: usize = 0;
    for (dl.ops.items) |op| {
        if (op.kind == .text_run) text_ops += 1;
    }
    try testing.expectEqual(@as(usize, 38), text_ops);
}

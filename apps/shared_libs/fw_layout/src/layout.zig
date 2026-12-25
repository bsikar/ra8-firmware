//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Block Formatting Context (BFC) layout engine, CSS 2.1 vertical margin
//! collapsing, box-sizing/auto-margin centering, list markers, `<hr>` rules,
//! `<a id>` anchors, table delegation, and deterministic EPUB pagination.

const std = @import("std");
const arena_mod = @import("arena.zig");
const xhtml = @import("xhtml.zig");
const css = @import("css.zig");
const style_mod = @import("style.zig");
const dl_mod = @import("display_list.zig");
const inline_mod = @import("inline.zig");
const table_mod = @import("table.zig");

const FixedArena = arena_mod.FixedArena;
const ComputedStyle = style_mod.ComputedStyle;
const DisplayList = dl_mod.DisplayList;

pub const LayoutConfig = struct {
    viewport_w: i32 = 480,
    viewport_h: i32 = 800,
    page_margin_top: i32 = 16,
    page_margin_right: i32 = 16,
    page_margin_bottom: i32 = 16,
    page_margin_left: i32 = 16,
    defaults: style_mod.RootDefaults = .{},
    measurer: dl_mod.FontMeasurer = .{},
    prober: dl_mod.ImageProber = .{},
};

pub const LayoutContext = struct {
    ictx: inline_mod.InlineContext,
    config: LayoutConfig,
};

/// CSS 2.1 vertical margin collapsing rule:
/// - both positive => max(a, b)
/// - both negative => min(a, b)
/// - one positive, one negative => a + b
pub fn collapseMargins(a: i32, b: i32) i32 {
    if (a >= 0 and b >= 0) return @max(a, b);
    if (a <= 0 and b <= 0) return @min(a, b);
    return a + b;
}

const BlockResult = struct {
    height: i32 = 0,
    margin_top: i32 = 0,
    margin_bottom: i32 = 0,
    /// True when the block had no content, padding, border, or height (empty collapsing box).
    is_empty: bool = false,
};

pub fn layoutDocument(
    arena: *FixedArena,
    doc: *const xhtml.Document,
    sheet: *const css.Stylesheet,
    config: LayoutConfig,
) arena_mod.Error!DisplayList {
    const styles = try style_mod.resolveTree(arena, doc, sheet, config.defaults);

    // Apply `@page` margin overrides when declared in author CSS
    var cfg = config;
    const root_fs: i32 = @intCast(cfg.defaults.font_px);
    if (sheet.page_rule.margin_top.unit != .none) {
        cfg.page_margin_top = @max(0, sheet.page_rule.margin_top.resolve(root_fs, root_fs, cfg.viewport_h));
    }
    if (sheet.page_rule.margin_right.unit != .none) {
        cfg.page_margin_right = @max(0, sheet.page_rule.margin_right.resolve(root_fs, root_fs, cfg.viewport_w));
    }
    if (sheet.page_rule.margin_bottom.unit != .none) {
        cfg.page_margin_bottom = @max(0, sheet.page_rule.margin_bottom.resolve(root_fs, root_fs, cfg.viewport_h));
    }
    if (sheet.page_rule.margin_left.unit != .none) {
        cfg.page_margin_left = @max(0, sheet.page_rule.margin_left.resolve(root_fs, root_fs, cfg.viewport_w));
    }

    var dl: DisplayList = .{
        .document_width = cfg.viewport_w,
        .document_height = 0,
    };

    var lctx = LayoutContext{
        .ictx = .{
            .arena = arena,
            .doc = doc,
            .styles = styles,
            .dl = &dl,
            .measurer = cfg.measurer,
            .prober = cfg.prober,
            .root_font_px = root_fs,
        },
        .config = cfg,
    };

    const max_margin_w = @max(@as(i32, 0), cfg.viewport_w);
    const max_margin_h = @max(@as(i32, 0), cfg.viewport_h);
    cfg.page_margin_left = std.math.clamp(cfg.page_margin_left, 0, max_margin_w);
    cfg.page_margin_right = std.math.clamp(cfg.page_margin_right, 0, max_margin_w);
    cfg.page_margin_top = std.math.clamp(cfg.page_margin_top, 0, max_margin_h);
    cfg.page_margin_bottom = std.math.clamp(cfg.page_margin_bottom, 0, max_margin_h);
    lctx.config = cfg;

    const content_x = cfg.page_margin_left;
    const content_w = @max(@as(i32, 16), cfg.viewport_w -| cfg.page_margin_left -| cfg.page_margin_right);
    const start_node = if (doc.body != xhtml.none) doc.body else doc.root;

    const root_res = try layoutBlock(&lctx, start_node, content_x, 0, content_w, true, true, 0);
    dl.document_height = @max(@as(i32, 0), root_res.height +| @max(@as(i32, 0), root_res.margin_top) +| @max(@as(i32, 0), root_res.margin_bottom));

    try paginateDisplayList(arena, &dl, cfg);
    return dl;
}

fn cellLayoutCallback(
    user_ctx: *anyopaque,
    cell_node: xhtml.NodeIndex,
    x: i32,
    y: i32,
    content_w: i32,
    emit: bool,
) arena_mod.Error!i32 {
    const lctx: *LayoutContext = @ptrCast(@alignCast(user_ctx));
    const res = try layoutChildren(lctx, cell_node, x, y, content_w, emit, true);
    return res.height;
}

fn resolveBoxExtent(
    len: css.Length,
    fs: i32,
    root_fs: i32,
    ref_px: i32,
    chrome: i32,
    border_box: bool,
    min_clamp: i32,
) i32 {
    const spec = len.resolve(fs, root_fs, ref_px);
    return @max(min_clamp, if (border_box) spec -| chrome else spec);
}

pub noinline fn emitBoxChrome(
    arena: *FixedArena,
    dl: *DisplayList,
    rect: dl_mod.Rect,
    bg: css.Color,
    border: style_mod.EdgePx,
    border_color: css.Color,
) arena_mod.Error!void {
    if (bg.a > 0) {
        try dl.ops.append(arena, .{ .kind = .fill_rect, .rect = rect, .color = bg });
    }
    if (border.top > 0 or border.right > 0 or border.bottom > 0 or border.left > 0) {
        try dl.ops.append(arena, .{
            .kind = .border_rect,
            .rect = rect,
            .color = border_color,
            .border_top = @intCast(std.math.clamp(border.top, 0, std.math.maxInt(u16))),
            .border_right = @intCast(std.math.clamp(border.right, 0, std.math.maxInt(u16))),
            .border_bottom = @intCast(std.math.clamp(border.bottom, 0, std.math.maxInt(u16))),
            .border_left = @intCast(std.math.clamp(border.left, 0, std.math.maxInt(u16))),
        });
    }
}

fn layoutBlock(
    lctx: *LayoutContext,
    node_idx: xhtml.NodeIndex,
    contain_x: i32,
    cur_y: i32,
    contain_w: i32,
    emit: bool,
    is_bfc_root: bool,
    list_ordinal: u32,
) arena_mod.Error!BlockResult {
    const node = lctx.ictx.doc.node(node_idx);
    const st = &lctx.ictx.styles[node_idx];
    if (st.display == .none) return .{ .is_empty = true };

    const fs: i32 = @intCast(st.font_size_px);
    const root_fs = lctx.ictx.root_font_px;

    const pad = st.resolvePadding(root_fs, contain_w);
    const border = st.resolveBorder(root_fs, contain_w);
    const mt = st.margin.top.resolve(fs, root_fs, contain_w);
    const mb = st.margin.bottom.resolve(fs, root_fs, contain_w);

    // Resolve horizontal box dimensions (content-box vs border-box + margin: auto centering)
    var ml = if (st.margin.left.unit == .auto) @as(i32, 0) else st.margin.left.resolve(fs, root_fs, contain_w);
    var mr = if (st.margin.right.unit == .auto) @as(i32, 0) else st.margin.right.resolve(fs, root_fs, contain_w);

    const chrome_h = pad.horizontal() + border.horizontal();
    const is_bb = (st.box_sizing == .border_box);
    var content_w: i32 = @max(1, contain_w - ml - mr - chrome_h);
    if (st.width.unit != .auto and st.width.unit != .none) {
        content_w = resolveBoxExtent(st.width, fs, root_fs, contain_w, chrome_h, is_bb, 1);
    }
    if (st.min_width.unit != .none and st.min_width.unit != .auto) {
        content_w = @max(content_w, resolveBoxExtent(st.min_width, fs, root_fs, contain_w, chrome_h, is_bb, 1));
    }
    if (st.max_width.unit != .none and st.max_width.unit != .auto) {
        content_w = @min(content_w, resolveBoxExtent(st.max_width, fs, root_fs, contain_w, chrome_h, is_bb, 1));
    }

    const border_box_w = content_w + chrome_h;
    if (st.width.unit != .auto and st.width.unit != .none) {
        const rem_w = @max(0, contain_w - border_box_w);
        if (st.margin.left.unit == .auto and st.margin.right.unit == .auto) {
            ml = @divTrunc(rem_w, 2);
            mr = rem_w - ml;
        } else if (st.margin.left.unit == .auto) {
            ml = @max(0, rem_w - mr);
        } else if (st.margin.right.unit == .auto) {
            mr = @max(0, rem_w - ml);
        }
    }

    const box_x = contain_x + ml;
    const inner_x = box_x + border.left + pad.left;

    // Record forced page break before if requested
    if (emit and st.break_before == .always) {
        try lctx.ictx.dl.atoms.append(lctx.ictx.arena, .{
            .y_top = cur_y,
            .y_bottom = cur_y,
            .force_before = true,
        });
    }

    // Record id= anchor
    if (emit) {
        if (node.id()) |anc_id| {
            if (anc_id.len > 0) {
                try lctx.ictx.dl.anchors.append(lctx.ictx.arena, .{
                    .id = anc_id,
                    .y = cur_y,
                    .page_index = 0,
                });
            }
        }
    }

    // Special block elements: <hr>
    if (node.tag == .hr) {
        const h = @max(1, border.top);
        if (emit) {
            try lctx.ictx.dl.ops.append(lctx.ictx.arena, .{
                .kind = .rule,
                .rect = .{ .x = box_x, .y = cur_y, .w = border_box_w, .h = h },
                .color = st.resolvedBorderColor(),
            });
            try lctx.ictx.dl.atoms.append(lctx.ictx.arena, .{ .y_top = cur_y, .y_bottom = cur_y + h });
        }
        return .{ .height = h, .margin_top = mt, .margin_bottom = mb };
    }

    // Special block element: display: table
    if (st.display == .table) {
        const tres = try table_mod.layoutTable(
            &lctx.ictx,
            node_idx,
            box_x,
            cur_y,
            border_box_w,
            cellLayoutCallback,
            lctx,
            emit,
        );
        if (emit and st.break_after == .always) {
            try lctx.ictx.dl.atoms.append(lctx.ictx.arena, .{
                .y_top = cur_y + tres.height,
                .y_bottom = cur_y + tres.height,
                .force_after = true,
            });
        }
        return .{ .height = tres.height, .margin_top = mt, .margin_bottom = mb };
    }

    // Reserve slot for background fill so it paints behind children
    const bg_op_idx: ?usize = if (emit and st.background_color.a > 0) blk: {
        const idx = lctx.ictx.dl.ops.items.len;
        try lctx.ictx.dl.ops.append(lctx.ictx.arena, .{
            .kind = .fill_rect,
            .rect = .{ .x = box_x, .y = cur_y, .w = border_box_w, .h = 0 },
            .color = st.background_color,
        });
        break :blk idx;
    } else null;

    // Emit list item marker if `display: list_item`
    if (emit and st.display == .list_item and st.list_style_type != .none) {
        try emitListMarker(lctx, st, box_x, cur_y + border.top + pad.top, list_ordinal);
    }

    const can_collapse_top = !is_bfc_root and pad.top == 0 and border.top == 0;
    const can_collapse_bot = !is_bfc_root and pad.bottom == 0 and border.bottom == 0 and st.height.unit == .auto;

    const child_start_y = cur_y + border.top + pad.top;
    const child_res = try layoutChildren(lctx, node_idx, inner_x, child_start_y, content_w, emit, !can_collapse_top);

    const chrome_v = pad.vertical() + border.vertical();
    var content_h = child_res.height;
    if (st.height.unit != .auto and st.height.unit != .none) {
        content_h = resolveBoxExtent(st.height, fs, root_fs, lctx.config.viewport_h, chrome_v, is_bb, 0);
    }
    if (st.min_height.unit != .none and st.min_height.unit != .auto) {
        content_h = @max(content_h, resolveBoxExtent(st.min_height, fs, root_fs, lctx.config.viewport_h, chrome_v, is_bb, 0));
    }
    if (st.max_height.unit != .none and st.max_height.unit != .auto) {
        content_h = @min(content_h, resolveBoxExtent(st.max_height, fs, root_fs, lctx.config.viewport_h, chrome_v, is_bb, 0));
    }

    const box_h = border.top + pad.top + content_h + pad.bottom + border.bottom;

    if (bg_op_idx) |idx| {
        lctx.ictx.dl.ops.items[idx].rect.h = box_h;
    }

    if (emit and (border.top > 0 or border.right > 0 or border.bottom > 0 or border.left > 0)) {
        try lctx.ictx.dl.ops.append(lctx.ictx.arena, .{
            .kind = .border_rect,
            .rect = .{ .x = box_x, .y = cur_y, .w = border_box_w, .h = box_h },
            .color = st.resolvedBorderColor(),
            .border_top = @intCast(std.math.clamp(border.top, 0, std.math.maxInt(u16))),
            .border_right = @intCast(std.math.clamp(border.right, 0, std.math.maxInt(u16))),
            .border_bottom = @intCast(std.math.clamp(border.bottom, 0, std.math.maxInt(u16))),
            .border_left = @intCast(std.math.clamp(border.left, 0, std.math.maxInt(u16))),
        });
    }

    if (emit and ((st.break_inside == .avoid and box_h > 0) or st.break_after == .avoid or st.break_after == .always)) {
        try lctx.ictx.dl.atoms.append(lctx.ictx.arena, .{
            .y_top = cur_y,
            .y_bottom = cur_y + box_h,
            .avoid_after = (st.break_after == .avoid),
            .force_after = (st.break_after == .always),
        });
    }

    const out_mt = if (can_collapse_top) collapseMargins(mt, child_res.margin_top) else mt;
    const out_mb = if (can_collapse_bot) collapseMargins(mb, child_res.margin_bottom) else mb;
    const is_empty = (box_h == 0 and child_res.is_empty);

    return .{
        .height = box_h,
        .margin_top = out_mt,
        .margin_bottom = out_mb,
        .is_empty = is_empty,
    };
}

fn layoutChildren(
    lctx: *LayoutContext,
    parent_idx: xhtml.NodeIndex,
    x: i32,
    start_y: i32,
    content_w: i32,
    emit: bool,
    absorb_top_margin: bool,
) arena_mod.Error!BlockResult {
    const parent = lctx.ictx.doc.node(parent_idx);
    const parent_style = &lctx.ictx.styles[parent_idx];

    var cur_y = start_y;
    var pending_margin: i32 = 0;
    var have_placed_content = false;
    var first_child_top_margin: i32 = 0;
    var list_ordinal: u32 = 0;

    var child = parent.first_child;
    while (child != xhtml.none) {
        const cn = lctx.ictx.doc.node(child);
        const cst = &lctx.ictx.styles[child];

        if (cn.kind == .element and cst.display == .none) {
            child = cn.next_sibling;
            continue;
        }

        const is_block = (cn.kind == .element and cst.display.isBlockLike());
        if (is_block) {
            if (cst.display == .list_item) list_ordinal += 1;

            // Compute child top margin before placing
            const fs: i32 = @intCast(cst.font_size_px);
            const child_mt = cst.margin.top.resolve(fs, lctx.ictx.root_font_px, content_w);

            var advance_y: i32 = 0;
            if (!have_placed_content) {
                if (absorb_top_margin) {
                    advance_y = child_mt;
                } else {
                    first_child_top_margin = child_mt;
                }
            } else {
                advance_y = collapseMargins(pending_margin, child_mt);
            }

            const child_y = cur_y + advance_y;
            const bres = try layoutBlock(lctx, child, x, child_y, content_w, emit, false, list_ordinal);

            if (bres.is_empty) {
                const self_col = collapseMargins(bres.margin_top, bres.margin_bottom);
                if (!have_placed_content) {
                    if (absorb_top_margin) {
                        pending_margin = collapseMargins(pending_margin, self_col);
                    } else {
                        first_child_top_margin = collapseMargins(first_child_top_margin, self_col);
                    }
                } else {
                    pending_margin = collapseMargins(pending_margin, self_col);
                }
            } else {
                // If child collapsed a deeper descendant top margin larger than its own, adjust gap
                if (bres.margin_top != child_mt) {
                    const extra_mt = if (!have_placed_content)
                        (if (absorb_top_margin) bres.margin_top - child_mt else 0)
                    else
                        collapseMargins(pending_margin, bres.margin_top) - advance_y;
                    if (!have_placed_content and !absorb_top_margin) {
                        first_child_top_margin = collapseMargins(first_child_top_margin, bres.margin_top);
                    } else if (extra_mt != 0) {
                        // Already laid out; record net height cleanly
                        cur_y += extra_mt;
                    }
                }
                cur_y = child_y + bres.height;
                pending_margin = bres.margin_bottom;
                have_placed_content = true;
            }
            child = cn.next_sibling;
        } else {
            // Contiguous inline run until next block-level sibling
            var run_end = child;
            var has_non_ws = false;
            while (run_end != xhtml.none) {
                const rn = lctx.ictx.doc.node(run_end);
                if (rn.kind == .element) {
                    const rst = &lctx.ictx.styles[run_end];
                    if (rst.display.isBlockLike()) break;
                    if (rst.display != .none) has_non_ws = true;
                } else if (rn.kind == .text) {
                    if (parent_style.white_space == .pre or parent_style.white_space == .pre_wrap) {
                        if (rn.text.len > 0) has_non_ws = true;
                    } else {
                        for (rn.text) |ch_b| {
                            if (!std.ascii.isWhitespace(ch_b)) {
                                has_non_ws = true;
                                break;
                            }
                        }
                    }
                }
                run_end = rn.next_sibling;
            }

            if (has_non_ws) {
                if (have_placed_content) {
                    cur_y += pending_margin;
                    pending_margin = 0;
                }
                const ires = try inline_mod.layoutInlineRange(&lctx.ictx, child, run_end, .{
                    .x = x,
                    .y = cur_y,
                    .max_width = content_w,
                    .block_style = parent_style,
                    .emit = emit,
                });
                if (ires.height > 0) {
                    cur_y += ires.height;
                    have_placed_content = true;
                    pending_margin = 0;
                }
            }
            child = run_end;
        }
    }

    if (absorb_top_margin and have_placed_content) {
        cur_y += @max(0, pending_margin);
        pending_margin = 0;
    }

    return .{
        .height = cur_y - start_y,
        .margin_top = first_child_top_margin,
        .margin_bottom = pending_margin,
        .is_empty = !have_placed_content,
    };
}

fn formatDecimalDot(buf: *[16]u8, ordinal: u32) []const u8 {
    var v = ordinal;
    var i: usize = 15;
    buf[i] = '.';
    if (v == 0) {
        i -= 1;
        buf[i] = '0';
    } else {
        while (v > 0 and i > 0) : (v /= 10) {
            i -= 1;
            buf[i] = @intCast('0' + (v % 10));
        }
    }
    return buf[i..16];
}

fn emitListMarker(lctx: *LayoutContext, st: *const ComputedStyle, box_x: i32, y: i32, ordinal: u32) arena_mod.Error!void {
    const marker_text: []const u8 = switch (st.list_style_type) {
        .disc => "\u{2022}",
        .circle => "\u{25E6}",
        .square => "\u{25AA}",
        .decimal => blk: {
            var tmp: [16]u8 = undefined;
            break :blk try lctx.ictx.arena.dupe(u8, formatDecimalDot(&tmp, ordinal));
        },
        .none => return,
    };
    const flags: dl_mod.FontFlags = .{ .bold = st.font_bold, .italic = st.font_italic };
    const mw = lctx.ictx.measurer.measureText(marker_text, st.font_size_px, flags);
    const lh = st.resolvedLineHeight();
    const asc = dl_mod.FontMeasurer.ascent(st.font_size_px);
    try lctx.ictx.dl.ops.append(lctx.ictx.arena, .{
        .kind = .list_marker,
        .rect = .{ .x = box_x - mw - 6, .y = y, .w = mw, .h = lh },
        .color = st.color,
        .font_px = st.font_size_px,
        .flags = flags,
        .baseline_y = y + asc,
        .text = marker_text,
    });
}

/// Paginate the continuous display list into deterministic viewport-sized pages,
/// respecting forced page breaks (`break-before/after: always`), atomic regions
/// (line boxes, table rows, `break-inside: avoid`), and `break-after: avoid`
/// (headings kept with their following content when feasible).
fn paginateDisplayList(arena: *FixedArena, dl: *DisplayList, cfg: LayoutConfig) arena_mod.Error!void {
    const page_avail_h = @max(@as(i32, 32), cfg.viewport_h -| cfg.page_margin_top -| cfg.page_margin_bottom);

    // Build page break Y-boundaries in document coordinates
    var page_starts: FixedArena.List(i32) = .{};
    try page_starts.append(arena, 0);

    var cur_page_start: i32 = 0;
    const atoms = dl.atoms.items;

    var idx: usize = 0;
    while (idx < atoms.len) : (idx += 1) {
        const at = atoms[idx];
        if (at.force_before and at.y_top > cur_page_start) {
            cur_page_start = at.y_top;
            try page_starts.append(arena, cur_page_start);
        }

        // Check `avoid_after` (e.g. heading): if this atom + next atom overflow current page,
        // push the heading itself onto the next page so it stays attached to following content.
        if (at.avoid_after and atoms.len - idx > 1) {
            const next_at = atoms[idx + 1];
            if (at.y_top > cur_page_start and (next_at.y_bottom -| cur_page_start) > page_avail_h and
                (next_at.y_bottom -| at.y_top) <= page_avail_h)
            {
                cur_page_start = at.y_top;
                try page_starts.append(arena, cur_page_start);
            }
        }

        if ((at.y_bottom -| cur_page_start) > page_avail_h and at.y_top > cur_page_start) {
            cur_page_start = at.y_top;
            try page_starts.append(arena, cur_page_start);
        }

        if (at.force_after and at.y_bottom > cur_page_start and atoms.len - idx > 1) {
            cur_page_start = at.y_bottom;
            try page_starts.append(arena, cur_page_start);
        }
    }

    // Fallback page splits if document_height still exceeds last page without atoms
    while ((dl.document_height -| cur_page_start) > page_avail_h) {
        const next_start = cur_page_start +| page_avail_h;
        if (next_start == cur_page_start) break;
        cur_page_start = next_start;
        try page_starts.append(arena, cur_page_start);
    }

    const num_pages = page_starts.items.len;

    // Assign each op to the page containing its top edge and shift into page-local Y
    const orig_ops = dl.ops.items;
    var sorted_ops = try arena.alloc(dl_mod.PaintOp, orig_ops.len);
    const counts = try arena.alloc(u32, num_pages);
    @memset(counts, 0);

    const op_page = try arena.alloc(u32, orig_ops.len);
    for (orig_ops, 0..) |op, oi| {
        const p = findPageForY(page_starts.items, op.rect.y);
        op_page[oi] = p;
        counts[p] += 1;
    }

    const cursors = try arena.alloc(u32, num_pages);
    var running: u32 = 0;
    for (0..num_pages) |p| {
        cursors[p] = running;
        const p_start = page_starts.items[p];
        const p_end = if (p + 1 < num_pages) page_starts.items[p + 1] else dl.document_height;
        try dl.pages.append(arena, .{
            .op_first = running,
            .op_count = counts[p],
            .content_height = @max(0, p_end - p_start),
        });
        running += counts[p];
    }
    for (orig_ops, 0..) |op, oi| {
        const p = op_page[oi];
        const p_start = page_starts.items[p];
        var shifted = op;
        shifted.page_index = p;
        shifted.rect.y = (op.rect.y - p_start) + cfg.page_margin_top;
        if (op.kind == .text_run or op.kind == .list_marker) {
            shifted.baseline_y = (op.baseline_y - p_start) + cfg.page_margin_top;
        }
        sorted_ops[cursors[p]] = shifted;
        cursors[p] += 1;
    }
    dl.ops.items = sorted_ops;

    // Shift link rects and anchors into page-local coordinates
    for (dl.link_rects.items) |*lr| {
        shiftPageY(page_starts.items, cfg.page_margin_top, &lr.rect.y, &lr.page_index);
    }
    for (dl.anchors.items) |*anc| {
        shiftPageY(page_starts.items, cfg.page_margin_top, &anc.y, &anc.page_index);
    }
}

fn shiftPageY(page_starts: []const i32, margin_top: i32, y: *i32, page_out: *u32) void {
    const p = findPageForY(page_starts, y.*);
    page_out.* = p;
    y.* = (y.* - page_starts[p]) + margin_top;
}

fn findPageForY(page_starts: []const i32, y: i32) u32 {
    var p: usize = 0;
    while (page_starts.len - p > 1 and y >= page_starts[p + 1]) : (p += 1) {}
    return @intCast(p);
}

test "CSS 2.1 vertical margin collapsing rules" {
    try std.testing.expectEqual(@as(i32, 20), collapseMargins(12, 20));
    try std.testing.expectEqual(@as(i32, -15), collapseMargins(-8, -15));
    try std.testing.expectEqual(@as(i32, 5), collapseMargins(15, -10));
    try std.testing.expectEqual(@as(i32, -5), collapseMargins(-15, 10));
}

test "layoutDocument saturates extreme page margins without signed overflow" {
    var buf: [32768]u8 align(8) = undefined;
    var a = FixedArena.init(&buf);
    const doc = try xhtml.parse(&a, "<html><body><p>Hello</p></body></html>");
    var sheet: css.Stylesheet = .{};
    const dl = try layoutDocument(&a, &doc, &sheet, .{
        .viewport_w = 480,
        .viewport_h = 800,
        .page_margin_top = std.math.maxInt(i32),
        .page_margin_bottom = std.math.maxInt(i32),
        .page_margin_left = std.math.maxInt(i32),
        .page_margin_right = std.math.maxInt(i32),
    });
    try std.testing.expect(dl.pages.items.len >= 1);
}

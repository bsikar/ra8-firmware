//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CSS Table layout engine: `caption`, `thead`/`tbody`/`tfoot` ordering,
//! `colspan`/`rowspan` 2D grid placement, intrinsic min/max column sizing,
//! proportional width distribution, `border-collapse`/`border-spacing`,
//! `vertical-align`, cell backgrounds/borders, and atomic row pagination.

const std = @import("std");
const arena_mod = @import("arena.zig");
const xhtml = @import("xhtml.zig");
const css = @import("css.zig");
const style_mod = @import("style.zig");
const dl_mod = @import("display_list.zig");
const inline_mod = @import("inline.zig");
const layout_mod = @import("layout.zig");

const FixedArena = arena_mod.FixedArena;
const ComputedStyle = style_mod.ComputedStyle;

pub const CellLayoutFn = *const fn (
    user_ctx: *anyopaque,
    cell_node: xhtml.NodeIndex,
    x: i32,
    y: i32,
    content_w: i32,
    emit: bool,
) arena_mod.Error!i32;

const GridCell = struct {
    node_idx: xhtml.NodeIndex,
    row: usize,
    col: usize,
    rowspan: usize,
    colspan: usize,
    min_w: i32 = 0,
    max_w: i32 = 0,
    explicit_w: i32 = 0,
    content_h: i32 = 0,
    pad: style_mod.EdgePx = .{},
    border: style_mod.EdgePx = .{},
    op_start: usize = 0,
    op_end: usize = 0,
    link_start: usize = 0,
    link_end: usize = 0,
};

pub const TableResult = struct {
    width: i32 = 0,
    height: i32 = 0,
};

pub fn layoutTable(
    ictx: *inline_mod.InlineContext,
    table_node: xhtml.NodeIndex,
    x: i32,
    y: i32,
    avail_w: i32,
    cell_layout_fn: CellLayoutFn,
    user_ctx: *anyopaque,
    emit: bool,
) arena_mod.Error!TableResult {
    const tstyle = &ictx.styles[table_node];
    const tpad = tstyle.resolvePadding(ictx.root_font_px, avail_w);
    const tborder = tstyle.resolveBorder(ictx.root_font_px, avail_w);
    const collapse = (tstyle.border_collapse == .collapse);
    const spacing: i32 = if (collapse) 0 else @intCast(tstyle.border_spacing_px);

    // 1. Collect caption and ordered rows (thead -> tbody/direct tr -> tfoot)
    var caption_node: xhtml.NodeIndex = xhtml.none;
    var rows: FixedArena.List(xhtml.NodeIndex) = .{};
    const passes = [_]style_mod.Display{ .table_header_group, .table_row_group, .table_footer_group };
    for (passes, 0..) |target_disp, pass_idx| {
        var ch = ictx.doc.node(table_node).first_child;
        while (ch != xhtml.none) {
            const cn = ictx.doc.node(ch);
            const cst = &ictx.styles[ch];
            if (cn.kind == .element and cst.display != .none) {
                if (pass_idx == 0 and cst.display == .table_caption and caption_node == xhtml.none) {
                    caption_node = ch;
                } else if (cst.display == target_disp) {
                    try collectRows(ictx, ch, &rows);
                } else if (pass_idx == 1 and cst.display == .table_row) {
                    try rows.append(ictx.arena, ch);
                }
            }
            ch = cn.next_sibling;
        }
    }

    var cur_y = y;
    var caption_h: i32 = 0;
    if (caption_node != xhtml.none) {
        const cap_st = &ictx.styles[caption_node];
        const cap_res = try inline_mod.layoutInlineRange(
            ictx,
            ictx.doc.node(caption_node).first_child,
            xhtml.none,
            .{ .x = x, .y = cur_y, .max_width = avail_w, .block_style = cap_st, .emit = emit },
        );
        const cap_mb = cap_st.margin.bottom.resolve(@intCast(cap_st.font_size_px), ictx.root_font_px, avail_w);
        caption_h = cap_res.height + @max(0, cap_mb);
        cur_y += caption_h;
    }

    if (rows.items.len == 0) {
        return .{ .width = avail_w, .height = caption_h };
    }

    // 2. Place cells onto a 2D occupancy grid handling colspan and rowspan
    const num_rows = rows.items.len;
    var cells: FixedArena.List(GridCell) = .{};
    var num_cols: usize = 0;

    // Sparse occupancy check via already-placed cells (O(cells) is tiny for EPUB tables)
    for (rows.items, 0..) |row_idx, r| {
        var col: usize = 0;
        var cell_node = ictx.doc.node(row_idx).first_child;
        while (cell_node != xhtml.none) {
            const cn = ictx.doc.node(cell_node);
            if (cn.kind == .element and ictx.styles[cell_node].display == .table_cell) {
                while (isOccupied(cells.items, r, col)) : (col += 1) {}
                const colspan: usize = @intCast(std.math.clamp(cn.getAttrInt("colspan") orelse 1, 1, 32));
                var rowspan: usize = @intCast(std.math.clamp(cn.getAttrInt("rowspan") orelse 1, 1, 64));
                if (r + rowspan > num_rows) rowspan = num_rows - r;

                const cst = &ictx.styles[cell_node];
                const cpad = cst.resolvePadding(ictx.root_font_px, avail_w);
                const cborder = cst.resolveBorder(ictx.root_font_px, avail_w);
                const intr = try measureCellIntrinsic(ictx, cell_node, avail_w);
                const extra_h = cpad.horizontal() + cborder.horizontal();
                const exp_w = if (cst.width.unit != .auto and cst.width.unit != .none)
                    cst.width.resolve(@intCast(cst.font_size_px), ictx.root_font_px, avail_w)
                else
                    0;

                try cells.append(ictx.arena, .{
                    .node_idx = cell_node,
                    .row = r,
                    .col = col,
                    .rowspan = rowspan,
                    .colspan = colspan,
                    .min_w = @max(1, intr.min_width + extra_h),
                    .max_w = @max(1, intr.max_width + extra_h),
                    .explicit_w = if (exp_w > 0) exp_w + (if (cst.box_sizing == .content_box) extra_h else 0) else 0,
                    .pad = cpad,
                    .border = cborder,
                });

                col += colspan;
                if (col > num_cols) num_cols = col;
            }
            cell_node = cn.next_sibling;
        }
    }

    if (num_cols == 0) {
        return .{ .width = avail_w, .height = caption_h };
    }

    // 3. Compute intrinsic min/max column widths
    const col_min = try ictx.arena.alloc(i32, num_cols);
    const col_max = try ictx.arena.alloc(i32, num_cols);
    const col_w = try ictx.arena.alloc(i32, num_cols);
    @memset(col_min, 8);
    @memset(col_max, 8);

    // Single-column cells first
    for (cells.items) |c| {
        if (c.colspan == 1) {
            const want_min = @max(c.min_w, c.explicit_w);
            const want_max = if (c.explicit_w > 0) c.explicit_w else c.max_w;
            col_min[c.col] = @max(col_min[c.col], want_min);
            col_max[c.col] = @max(col_max[c.col], @max(want_max, want_min));
        }
    }
    // Multi-column cells: distribute excess across spanned columns
    for (cells.items) |c| {
        if (c.colspan > 1) {
            var span_min: i32 = 0;
            var span_max: i32 = 0;
            const span_spacing = spacing * @as(i32, @intCast(c.colspan - 1));
            for (c.col..c.col + c.colspan) |k| {
                span_min += col_min[k];
                span_max += col_max[k];
            }
            const span_n: i32 = @intCast(c.colspan);
            const target_min = @max(c.min_w, c.explicit_w) - span_spacing;
            const target_max = (if (c.explicit_w > 0) c.explicit_w else c.max_w) - span_spacing;
            const add_min = if (target_min > span_min) @divTrunc(target_min - span_min + span_n - 1, span_n) else 0;
            const add_max = if (target_max > span_max) @divTrunc(target_max - span_max + span_n - 1, span_n) else 0;
            for (c.col..c.col + c.colspan) |k| {
                col_min[k] += add_min;
                col_max[k] = @max(col_max[k] + add_max, col_min[k]);
            }
        }
    }

    // 4. Resolve target table width and distribute across columns
    const chrome_w = tpad.horizontal() + tborder.horizontal() + spacing * @as(i32, @intCast(num_cols + 1));
    const max_inner_avail = @max(@as(i32, @intCast(num_cols)) * 8, avail_w - chrome_w);

    var sum_min: i32 = 0;
    var sum_max: i32 = 0;
    for (0..num_cols) |k| {
        col_max[k] = @max(col_max[k], col_min[k]);
        sum_min += col_min[k];
        sum_max += col_max[k];
    }

    const explicit_table_w = if (tstyle.width.unit != .auto and tstyle.width.unit != .none)
        @min(avail_w, @max(chrome_w + @as(i32, @intCast(num_cols)) * 8, tstyle.width.resolve(@intCast(tstyle.font_size_px), ictx.root_font_px, avail_w)))
    else
        0;

    const target_inner: i32 = if (explicit_table_w > 0)
        @max(1, explicit_table_w - chrome_w)
    else
        @min(max_inner_avail, @max(sum_max, @min(max_inner_avail, sum_min)));

    distributeColumnWidths(col_min, col_max, col_w, sum_min, sum_max, target_inner);

    var actual_inner_w: i32 = 0;
    for (col_w) |w| actual_inner_w += w;
    const table_box_w = actual_inner_w + chrome_w;

    // 5. Measure cell heights (pass 1) & resolve row heights
    const row_h = try ictx.arena.alloc(i32, num_rows);
    @memset(row_h, 0);

    for (cells.items) |*c| {
        const span_w = spannedWidth(col_w, c.col, c.colspan, spacing);
        const content_w = @max(1, span_w - c.pad.horizontal() - c.border.horizontal());
        const ch_h = try cell_layout_fn(user_ctx, c.node_idx, 0, 0, content_w, false);
        const cst = &ictx.styles[c.node_idx];
        const min_h = if (cst.height.unit != .auto and cst.height.unit != .none)
            cst.height.resolve(@intCast(cst.font_size_px), ictx.root_font_px, 0)
        else
            0;
        c.content_h = @max(ch_h, min_h);
        const cell_total_h = c.content_h + c.pad.vertical() + c.border.vertical();
        if (c.rowspan == 1) {
            row_h[c.row] = @max(row_h[c.row], cell_total_h);
        }
    }
    // Distribute rowspan cell heights across spanned rows
    for (cells.items) |c| {
        if (c.rowspan > 1) {
            const cell_total_h = c.content_h + c.pad.vertical() + c.border.vertical();
            var span_h: i32 = spacing * @as(i32, @intCast(c.rowspan - 1));
            for (c.row..c.row + c.rowspan) |r| span_h += row_h[r];
            if (cell_total_h > span_h) {
                const extra = cell_total_h - span_h;
                row_h[c.row + c.rowspan - 1] += extra;
            }
        }
    }

    var total_rows_h: i32 = spacing * @as(i32, @intCast(num_rows + 1));
    for (row_h) |h| total_rows_h += h;
    const table_box_h = total_rows_h + tpad.vertical() + tborder.vertical();

    // 6. Emit table background & border
    const table_y = cur_y;
    if (emit) {
        const table_rect: dl_mod.Rect = .{ .x = x, .y = table_y, .w = table_box_w, .h = table_box_h };
        try layout_mod.emitBoxChrome(ictx.arena, ictx.dl, table_rect, tstyle.background_color, tborder, tstyle.resolvedBorderColor());
    }

    // Precompute column X and row Y positions
    const col_x = try ictx.arena.alloc(i32, num_cols);
    var cx = x + tborder.left + tpad.left + spacing;
    for (0..num_cols) |k| {
        col_x[k] = cx;
        cx += col_w[k] + spacing;
    }

    const row_y = try ictx.arena.alloc(i32, num_rows);
    var ry = table_y + tborder.top + tpad.top + spacing;
    for (0..num_rows) |r| {
        row_y[r] = ry;
        if (emit and row_h[r] > 0) {
            try ictx.dl.atoms.append(ictx.arena, .{
                .y_top = ry,
                .y_bottom = ry + row_h[r],
            });
            // Row background if specified
            const rst = &ictx.styles[rows.items[r]];
            if (rst.background_color.a > 0) {
                try ictx.dl.ops.append(ictx.arena, .{
                    .kind = .fill_rect,
                    .rect = .{ .x = x + tborder.left + tpad.left, .y = ry, .w = actual_inner_w + spacing * @as(i32, @intCast(num_cols + 1)), .h = row_h[r] },
                    .color = rst.background_color,
                });
            }
        }
        ry += row_h[r] + spacing;
    }

    // 7. Emit each cell (background, border, contents with vertical-align)
    if (emit) {
        for (cells.items) |*c| {
            const cell_x = col_x[c.col];
            const cell_y = row_y[c.row];
            const cell_w = spannedWidth(col_w, c.col, c.colspan, spacing);
            var cell_h: i32 = spacing * @as(i32, @intCast(c.rowspan - 1));
            for (c.row..c.row + c.rowspan) |r| cell_h += row_h[r];

            const cst = &ictx.styles[c.node_idx];
            const cell_rect: dl_mod.Rect = .{ .x = cell_x, .y = cell_y, .w = cell_w, .h = cell_h };

            try layout_mod.emitBoxChrome(ictx.arena, ictx.dl, cell_rect, cst.background_color, c.border, cst.resolvedBorderColor());

            const inner_h = @max(0, cell_h - c.pad.vertical() - c.border.vertical());
            const v_slack = @max(0, inner_h - c.content_h);
            const v_off: i32 = switch (cst.vertical_align) {
                .middle => @divTrunc(v_slack, 2),
                .bottom => v_slack,
                else => 0,
            };

            const content_x = cell_x + c.border.left + c.pad.left;
            const content_y = cell_y + c.border.top + c.pad.top + v_off;
            const content_w = @max(1, cell_w - c.pad.horizontal() - c.border.horizontal());
            _ = try cell_layout_fn(user_ctx, c.node_idx, content_x, content_y, content_w, true);
        }
    }

    return .{
        .width = table_box_w,
        .height = caption_h + table_box_h,
    };
}

fn collectRows(ictx: *const inline_mod.InlineContext, group_node: xhtml.NodeIndex, out: *FixedArena.List(xhtml.NodeIndex)) arena_mod.Error!void {
    var ch = ictx.doc.node(group_node).first_child;
    while (ch != xhtml.none) {
        const cn = ictx.doc.node(ch);
        if (cn.kind == .element and ictx.styles[ch].display == .table_row) {
            try out.append(ictx.arena, ch);
        }
        ch = cn.next_sibling;
    }
}

fn isOccupied(cells: []const GridCell, row: usize, col: usize) bool {
    for (cells) |c| {
        if (row >= c.row and row < c.row + c.rowspan and col >= c.col and col < c.col + c.colspan) {
            return true;
        }
    }
    return false;
}

fn measureCellIntrinsic(ictx: *inline_mod.InlineContext, cell_node: xhtml.NodeIndex, ref_w: i32) arena_mod.Error!inline_mod.InlineMetrics {
    const first = ictx.doc.node(cell_node).first_child;
    if (first == xhtml.none) return .{ .min_width = 8, .max_width = 8 };
    // Measure across nested block or inline children
    var max_min: i32 = 8;
    var max_max: i32 = 8;
    var cur = first;
    while (cur != xhtml.none) {
        const cn = ictx.doc.node(cur);
        if (cn.kind == .element and ictx.styles[cur].display.isBlockLike()) {
            const sub = try measureCellIntrinsic(ictx, cur, ref_w);
            max_min = @max(max_min, sub.min_width);
            max_max = @max(max_max, sub.max_width);
            cur = cn.next_sibling;
        } else {
            var run_end = cur;
            while (run_end != xhtml.none) {
                const rn = ictx.doc.node(run_end);
                if (rn.kind == .element and ictx.styles[run_end].display.isBlockLike()) break;
                run_end = rn.next_sibling;
            }
            const m = try inline_mod.measureIntrinsic(ictx, cur, run_end, ref_w);
            max_min = @max(max_min, m.min_width);
            max_max = @max(max_max, m.max_width);
            cur = run_end;
        }
    }
    return .{ .min_width = max_min, .max_width = max_max };
}

fn spannedWidth(col_w: []const i32, start: usize, span: usize, spacing: i32) i32 {
    var total: i32 = spacing * @as(i32, @intCast(span - 1));
    for (start..start + span) |k| total += col_w[k];
    return total;
}

fn distributeColumnWidths(
    col_min: []const i32,
    col_max: []const i32,
    col_w: []i32,
    sum_min: i32,
    sum_max: i32,
    target: i32,
) void {
    const n = col_w.len;
    if (target <= sum_min) {
        // Scale down proportionally to fit target width (minimum 4px per col)
        var used: i32 = 0;
        for (0..n) |k| {
            const scaled: i32 = if (sum_min > 0) @intCast(std.math.clamp(@divTrunc(@as(i64, col_min[k]) * @as(i64, target), @as(i64, sum_min)), @as(i64, std.math.minInt(i32)), @as(i64, std.math.maxInt(i32)))) else @divTrunc(target, @as(i32, @intCast(n)));
            col_w[k] = @max(4, scaled);
            used += col_w[k];
        }
        if (used < target) col_w[n - 1] += (target - used);
        return;
    }

    if (target >= sum_max) {
        // Start from max-content and distribute any leftover evenly (proportional to max)
        var used: i32 = 0;
        const extra = target - sum_max;
        for (0..n) |k| {
            const share = if (sum_max > 0) @as(i32, @intCast(std.math.clamp(@divTrunc(@as(i64, col_max[k]) * @as(i64, extra), @as(i64, sum_max)), @as(i64, std.math.minInt(i32)), @as(i64, std.math.maxInt(i32))))) else @divTrunc(extra, @as(i32, @intCast(n)));
            col_w[k] = col_max[k] + share;
            used += col_w[k];
        }
        if (used < target) col_w[n - 1] += (target - used);
        return;
    }

    // Between sum_min and sum_max: interpolate linearly
    const avail_extra = target - sum_min;
    const span_range = @max(1, sum_max - sum_min);
    var used: i32 = 0;
    for (0..n) |k| {
        const diff = col_max[k] - col_min[k];
        col_w[k] = col_min[k] + @divTrunc(diff * avail_extra, span_range);
        used += col_w[k];
    }
    if (used < target) col_w[n - 1] += (target - used);
}

test "table: layoutTable orders thead, tbody, tfoot and computes spanned grid geometry" {
    const testing = std.testing;
    var buf: [96 * 1024]u8 = undefined;
    var a = FixedArena.init(&buf);
    const doc = try xhtml.parse(
        &a,
        "<table><tfoot><tr><td colspan=\"2\">Foot</td></tr></tfoot><thead><tr><th>H1</th><th>H2</th></tr></thead><tbody><tr><td>A</td><td>B</td></tr></tbody></table>",
    );
    var sheet: css.Stylesheet = .{};
    const styles = try style_mod.resolveTree(&a, &doc, &sheet, .{ .font_px = 16 });
    var dl: dl_mod.DisplayList = .{};
    var ictx = inline_mod.InlineContext{
        .arena = &a,
        .doc = &doc,
        .styles = styles,
        .dl = &dl,
        .measurer = .{},
        .prober = .{},
        .root_font_px = 16,
    };
    const Stub = struct {
        ictx: *inline_mod.InlineContext,
        calls: u32 = 0,
        fn cellLayout(user_ctx: *anyopaque, node: xhtml.NodeIndex, cx: i32, cy: i32, cw: i32, emit: bool) arena_mod.Error!i32 {
            const self: *@This() = @ptrCast(@alignCast(user_ctx));
            self.calls += 1;
            const ir = try inline_mod.layoutInlineRange(self.ictx, self.ictx.doc.node(node).first_child, xhtml.none, .{
                .x = cx,
                .y = cy,
                .max_width = cw,
                .block_style = &self.ictx.styles[node],
                .emit = emit,
            });
            return ir.height;
        }
    };
    var stub = Stub{ .ictx = &ictx };
    var tbl_idx: xhtml.NodeIndex = xhtml.none;
    for (doc.nodes, 0..) |n, i| {
        if (n.kind == .element and n.tag == .table) {
            tbl_idx = @intCast(i);
            break;
        }
    }
    const tr = try layoutTable(&ictx, tbl_idx, 0, 0, 300, Stub.cellLayout, &stub, true);
    try testing.expect(tr.width > 0 and tr.width <= 300);
    try testing.expect(tr.height > 0);
    try testing.expect(stub.calls >= 5);
}

test "table: layoutTable handles empty table without failing" {
    const testing = std.testing;
    var buf: [32 * 1024]u8 = undefined;
    var a = FixedArena.init(&buf);
    const doc = try xhtml.parse(&a, "<table></table>");
    var sheet: css.Stylesheet = .{};
    const styles = try style_mod.resolveTree(&a, &doc, &sheet, .{ .font_px = 16 });
    var dl: dl_mod.DisplayList = .{};
    var ictx = inline_mod.InlineContext{
        .arena = &a,
        .doc = &doc,
        .styles = styles,
        .dl = &dl,
        .measurer = .{},
        .prober = .{},
        .root_font_px = 16,
    };
    const Stub = struct {
        fn cellLayout(_: *anyopaque, _: xhtml.NodeIndex, _: i32, _: i32, _: i32, _: bool) arena_mod.Error!i32 {
            return 0;
        }
    };
    var dummy: u8 = 0;
    var tbl_idx: xhtml.NodeIndex = xhtml.none;
    for (doc.nodes, 0..) |n, i| {
        if (n.kind == .element and n.tag == .table) {
            tbl_idx = @intCast(i);
            break;
        }
    }
    const tr = try layoutTable(&ictx, tbl_idx, 0, 0, 200, Stub.cellLayout, &dummy, false);
    try testing.expectEqual(@as(i32, 0), tr.height);
}

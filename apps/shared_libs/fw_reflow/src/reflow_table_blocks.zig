// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! HTML/CSS table column-width solver & callout / blockquote / code-block
//! layout styling (RA8FW-1777).
//!
//! Pure freestanding Zig, zero heap allocation.
//! 1. CSS Tables Auto-Layout Column-Width Solver:
//!    - Parses HTML `<table>`, `<thead>`, `<tbody>`, `<tfoot>`, `<tr>`, `<th>`, `<td>`
//!    - Honors `colspan`, `rowspan`, inline `style="width: ...px / ...%; text-align: ..."`
//!    - Computes per-column min-content (longest word) & max-content (unwrapped) widths
//!    - Solves column widths cleanly for any viewport width
//!    - Emits positioned cell boxes, wrapped line counts, and border/shading rules.
//! 2. Callout / Blockquote / Code-Block Styling:
//!    - Blockquote (`<blockquote>`): left accent bar, italic/muted styling, nesting depth
//!    - Callouts (`note`, `tip`, `warning`, `important`, `caution`): semantic left stripe,
//!      tinted background, header line, padded body text
//!    - Code blocks (`<pre><code>`): exact whitespace/newline preservation, tab expansion,
//!      monospace layout, background box + border.

const std = @import("std");

pub const k_max_cols: usize = 16;
pub const k_max_rows: usize = 64;
pub const k_max_cells: usize = 256;

pub const TextAlign = enum(u2) {
    left = 0,
    center = 1,
    right = 2,
};

pub const WidthHintKind = enum(u2) {
    auto = 0,
    px = 1,
    pct = 2,
};

pub const ParsedCell = struct {
    row: u16 = 0,
    col: u16 = 0,
    colspan: u8 = 1,
    rowspan: u8 = 1,
    is_header: bool = false,
    text_align: TextAlign = .left,
    width_kind: WidthHintKind = .auto,
    width_value: i32 = 0,
    text: []const u8 = &.{},
};

pub const TableConfig = struct {
    x: i32 = 16,
    y: i32 = 16,
    available_width: i32 = 448,
    font_px: i32 = 16,
    char_width_px: i32 = 9,
    line_height_px: i32 = 22,
    cell_pad_x: i32 = 8,
    cell_pad_y: i32 = 6,
    border_px: i32 = 1,
    full_width: bool = true,
    zebra_striping: bool = true,
    header_bg_rgb: u32 = 0xE8ECEF,
    zebra_bg_rgb: u32 = 0xF7F9FA,
    border_rgb: u32 = 0xCCCCCC,
    header_rule_rgb: u32 = 0x666666,
};

pub const RuleKind = enum(u3) {
    fill_rect = 0,
    border_h = 1,
    border_v = 2,
    accent_bar = 3,
    header_rule = 4,
};

pub const DecorRect = struct {
    kind: RuleKind,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    rgb: u32,
};

pub const CellLayout = struct {
    row: u16,
    col: u16,
    colspan: u8,
    rowspan: u8,
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    is_header: bool,
    text_align: TextAlign,
    line_count: u16,
    text: []const u8,
};

pub const TableLayoutResult = struct {
    col_count: usize = 0,
    row_count: usize = 0,
    cell_count: usize = 0,
    decor_count: usize = 0,
    total_width: i32 = 0,
    total_height: i32 = 0,
    col_widths: [k_max_cols]i32 = @splat(0),
    col_x: [k_max_cols]i32 = @splat(0),
    row_heights: [k_max_rows]i32 = @splat(0),
};

pub const ColumnDemand = struct {
    min_w: i32 = 0,
    max_w: i32 = 0,
    hint_kind: WidthHintKind = .auto,
    hint_val: i32 = 0,
};

/// Parse an HTML `<table>...</table>` into a flat array of `ParsedCell`s,
/// tracking `rowspan` occupancy so cells land in exact logical `(row, col)` slots.
pub fn parseHtmlTable(html: []const u8, out_cells: []ParsedCell) struct { cells: usize, rows: usize, cols: usize } {
    var count: usize = 0;
    var row_idx: usize = 0;
    var max_cols: usize = 0;
    var active_rowspan: [k_max_cols]u8 = @splat(0);

    var i: usize = 0;
    while (i < html.len and row_idx < k_max_rows) {
        const tr_open = findTagOpen(html, i, "tr") orelse break;
        const tr_close = findTagClose(html, tr_open.end, "tr") orelse TagSpan{ .start = html.len, .end = html.len };
        const row_body = html[tr_open.end..tr_close.start];

        var col_idx: usize = 0;
        var pos: usize = 0;
        var row_had_cell = false;
        while (pos < row_body.len and count < out_cells.len) {
            const cell_open = findNextCellOpen(row_body, pos) orelse break;
            while (col_idx < k_max_cols and active_rowspan[col_idx] > 0) : (col_idx += 1) {}
            if (col_idx >= k_max_cols) break;

            const tag_name: []const u8 = if (cell_open.is_th) "th" else "td";
            const cell_close = findTagClose(row_body, cell_open.end, tag_name) orelse
                TagSpan{ .start = row_body.len, .end = row_body.len };

            const raw_tag = row_body[cell_open.start..cell_open.end];
            const colspan: u8 = @intCast(std.math.clamp(parseAttrUint(raw_tag, "colspan") orelse 1, 1, k_max_cols - col_idx));
            const rowspan: u8 = @intCast(std.math.clamp(parseAttrUint(raw_tag, "rowspan") orelse 1, 1, 16));

            var align_val: TextAlign = if (cell_open.is_th) .center else .left;
            var wk: WidthHintKind = .auto;
            var wv: i32 = 0;
            if (findAttrValue(raw_tag, "style")) |style_val| {
                parseCellStyle(style_val, &align_val, &wk, &wv);
            } else if (findAttrValue(raw_tag, "width")) |w_attr| {
                parseWidthSpec(w_attr, &wk, &wv);
            }

            const inner_text = trimWs(stripInlineTagsSlice(row_body[cell_open.end..cell_close.start]));
            out_cells[count] = .{
                .row = @intCast(row_idx),
                .col = @intCast(col_idx),
                .colspan = colspan,
                .rowspan = rowspan,
                .is_header = cell_open.is_th,
                .text_align = align_val,
                .width_kind = wk,
                .width_value = wv,
                .text = inner_text,
            };
            count += 1;
            row_had_cell = true;

            for (0..colspan) |dc| {
                if (col_idx + dc < k_max_cols and rowspan > 1) {
                    active_rowspan[col_idx + dc] = rowspan;
                }
            }
            col_idx += colspan;
            if (col_idx > max_cols) max_cols = col_idx;
            pos = cell_close.end;
        }

        if (row_had_cell) {
            for (0..k_max_cols) |c| {
                if (active_rowspan[c] > 0) active_rowspan[c] -= 1;
            }
            row_idx += 1;
        }
        i = tr_close.end;
    }

    return .{ .cells = count, .rows = row_idx, .cols = max_cols };
}

/// CSS 2.1 / CSS Tables Level 3 auto-layout column width solver (zero heap).
pub fn solveColumnWidths(
    demands: []const ColumnDemand,
    available_width: i32,
    full_width: bool,
    out_widths: []i32,
) i32 {
    const n = @min(demands.len, out_widths.len);
    if (n == 0) return 0;

    var min_w: [k_max_cols]i32 = @splat(0);
    var max_w: [k_max_cols]i32 = @splat(0);
    var sum_min: i32 = 0;
    var sum_max: i32 = 0;

    for (0..n) |c| {
        const mn = @max(demands[c].min_w, 16);
        var mx = @max(demands[c].max_w, mn);
        switch (demands[c].hint_kind) {
            .px => mx = @max(demands[c].hint_val, mn),
            .pct => {
                const pct_px = @divTrunc(available_width * std.math.clamp(demands[c].hint_val, 5, 100), 100);
                mx = @max(pct_px, mn);
            },
            .auto => {},
        }
        min_w[c] = mn;
        max_w[c] = mx;
        sum_min += mn;
        sum_max += mx;
    }

    if (sum_max <= available_width) {
        if (full_width and sum_max > 0 and sum_max < available_width) {
            const extra = available_width - sum_max;
            var used: i32 = 0;
            for (0..n) |c| {
                const add = if (c + 1 == n) (extra - used) else @divTrunc(extra * max_w[c], sum_max);
                out_widths[c] = max_w[c] + add;
                used += add;
            }
            return available_width;
        }
        for (0..n) |c| out_widths[c] = max_w[c];
        return sum_max;
    }

    if (sum_min <= available_width) {
        const slack = available_width - sum_min;
        const diff_sum = @max(sum_max - sum_min, 1);
        var used: i32 = 0;
        for (0..n) |c| {
            const d = max_w[c] - min_w[c];
            const add = if (c + 1 == n) (slack - used) else @divTrunc(slack * d, diff_sum);
            out_widths[c] = min_w[c] + add;
            used += add;
        }
        return available_width;
    }

    var total: i32 = 0;
    for (0..n) |c| {
        const w = if (c + 1 == n)
            @max(available_width - total, 12)
        else
            @max(@divTrunc(available_width * min_w[c], @max(sum_min, 1)), 12);
        out_widths[c] = w;
        total += w;
    }
    return total;
}

/// Parse, solve column widths, wrap cell text, and emit layout boxes + border/shading
/// rules for an HTML `<table>` (zero heap).
pub fn layoutHtmlTable(
    html: []const u8,
    cfg: TableConfig,
    out_cells: []CellLayout,
    out_decors: []DecorRect,
) TableLayoutResult {
    var res = TableLayoutResult{};
    var parsed: [k_max_cells]ParsedCell = undefined;
    const info = parseHtmlTable(html, &parsed);
    if (info.cells == 0 or info.cols == 0) return res;

    res.col_count = info.cols;
    res.row_count = info.rows;

    var demands: [k_max_cols]ColumnDemand = @splat(.{});
    const pad2 = cfg.cell_pad_x * 2 + cfg.border_px;

    for (parsed[0..info.cells]) |cell| {
        if (cell.colspan != 1 or cell.col >= info.cols) continue;
        const m = measureTextMinMax(cell.text, cfg.char_width_px);
        const mn = m.min_w + pad2;
        const mx = m.max_w + pad2;
        if (mn > demands[cell.col].min_w) demands[cell.col].min_w = mn;
        if (mx > demands[cell.col].max_w) demands[cell.col].max_w = mx;
        if (cell.width_kind != .auto and demands[cell.col].hint_kind == .auto) {
            demands[cell.col].hint_kind = cell.width_kind;
            demands[cell.col].hint_val = cell.width_value;
        }
    }

    for (parsed[0..info.cells]) |cell| {
        if (cell.colspan <= 1 or cell.col >= info.cols) continue;
        const end_col = @min(@as(usize, cell.col) + @as(usize, cell.colspan), info.cols);
        const span_cols = end_col - cell.col;
        const m = measureTextMinMax(cell.text, cfg.char_width_px);
        var cur_min: i32 = 0;
        var cur_max: i32 = 0;
        for (cell.col..end_col) |c| {
            cur_min += demands[c].min_w;
            cur_max += demands[c].max_w;
        }
        if (m.min_w + pad2 > cur_min) {
            const extra = @divTrunc((m.min_w + pad2) - cur_min + @as(i32, @intCast(span_cols)) - 1, @as(i32, @intCast(span_cols)));
            for (cell.col..end_col) |c| demands[c].min_w += extra;
        }
        if (m.max_w + pad2 > cur_max) {
            const extra = @divTrunc((m.max_w + pad2) - cur_max + @as(i32, @intCast(span_cols)) - 1, @as(i32, @intCast(span_cols)));
            for (cell.col..end_col) |c| demands[c].max_w += extra;
        }
    }

    res.total_width = solveColumnWidths(demands[0..info.cols], cfg.available_width, cfg.full_width, res.col_widths[0..info.cols]);
    var cur_x = cfg.x;
    for (0..info.cols) |c| {
        res.col_x[c] = cur_x;
        cur_x += res.col_widths[c];
    }

    var cell_lines: [k_max_cells]u16 = @splat(1);
    for (parsed[0..info.cells], 0..) |cell, ci| {
        const end_col = @min(@as(usize, cell.col) + @as(usize, cell.colspan), info.cols);
        var span_w: i32 = 0;
        for (cell.col..end_col) |c| span_w += res.col_widths[c];
        const inner_w = @max(span_w - cfg.cell_pad_x * 2, cfg.char_width_px);
        const lines = countWrappedLines(cell.text, inner_w, cfg.char_width_px);
        cell_lines[ci] = @intCast(lines);
        const needed_h = @as(i32, @intCast(lines)) * cfg.line_height_px + cfg.cell_pad_y * 2;
        if (cell.rowspan == 1 and cell.row < k_max_rows) {
            if (needed_h > res.row_heights[cell.row]) res.row_heights[cell.row] = needed_h;
        }
    }
    for (0..info.rows) |r| {
        if (res.row_heights[r] == 0) res.row_heights[r] = cfg.line_height_px + cfg.cell_pad_y * 2;
    }
    for (parsed[0..info.cells], 0..) |cell, ci| {
        if (cell.rowspan <= 1) continue;
        const end_r = @min(@as(usize, cell.row) + @as(usize, cell.rowspan), info.rows);
        var sum_h: i32 = 0;
        for (cell.row..end_r) |r| sum_h += res.row_heights[r];
        const needed_h = @as(i32, @intCast(cell_lines[ci])) * cfg.line_height_px + cfg.cell_pad_y * 2;
        if (needed_h > sum_h and end_r > cell.row) {
            res.row_heights[end_r - 1] += (needed_h - sum_h);
        }
    }

    var row_y: [k_max_rows]i32 = @splat(0);
    var cy = cfg.y;
    for (0..info.rows) |r| {
        row_y[r] = cy;
        cy += res.row_heights[r];
    }
    res.total_height = cy - cfg.y;

    for (0..info.rows) |r| {
        var row_is_header = false;
        for (parsed[0..info.cells]) |cell| {
            if (cell.row == r and cell.is_header) {
                row_is_header = true;
                break;
            }
        }
        if (row_is_header) {
            pushDecor(out_decors, &res.decor_count, .{ .kind = .fill_rect, .x = cfg.x, .y = row_y[r], .w = res.total_width, .h = res.row_heights[r], .rgb = cfg.header_bg_rgb });
            pushDecor(out_decors, &res.decor_count, .{ .kind = .header_rule, .x = cfg.x, .y = row_y[r] + res.row_heights[r] - 2, .w = res.total_width, .h = 2, .rgb = cfg.header_rule_rgb });
        } else if (cfg.zebra_striping and (r & 1) == 0) {
            pushDecor(out_decors, &res.decor_count, .{ .kind = .fill_rect, .x = cfg.x, .y = row_y[r], .w = res.total_width, .h = res.row_heights[r], .rgb = cfg.zebra_bg_rgb });
        }
        pushDecor(out_decors, &res.decor_count, .{ .kind = .border_h, .x = cfg.x, .y = row_y[r], .w = res.total_width, .h = cfg.border_px, .rgb = cfg.border_rgb });
    }
    pushDecor(out_decors, &res.decor_count, .{ .kind = .border_h, .x = cfg.x, .y = cy, .w = res.total_width, .h = cfg.border_px, .rgb = cfg.border_rgb });
    for (0..info.cols) |c| {
        pushDecor(out_decors, &res.decor_count, .{ .kind = .border_v, .x = res.col_x[c], .y = cfg.y, .w = cfg.border_px, .h = res.total_height, .rgb = cfg.border_rgb });
    }
    pushDecor(out_decors, &res.decor_count, .{ .kind = .border_v, .x = cfg.x + res.total_width, .y = cfg.y, .w = cfg.border_px, .h = res.total_height, .rgb = cfg.border_rgb });

    for (parsed[0..info.cells], 0..) |cell, ci| {
        if (res.cell_count >= out_cells.len) break;
        const end_c = @min(@as(usize, cell.col) + @as(usize, cell.colspan), info.cols);
        const end_r = @min(@as(usize, cell.row) + @as(usize, cell.rowspan), info.rows);
        var span_w: i32 = 0;
        for (cell.col..end_c) |c| span_w += res.col_widths[c];
        var span_h: i32 = 0;
        for (cell.row..end_r) |r| span_h += res.row_heights[r];

        out_cells[res.cell_count] = .{
            .row = cell.row,
            .col = cell.col,
            .colspan = cell.colspan,
            .rowspan = cell.rowspan,
            .x = res.col_x[cell.col],
            .y = row_y[cell.row],
            .w = span_w,
            .h = span_h,
            .is_header = cell.is_header,
            .text_align = cell.text_align,
            .line_count = cell_lines[ci],
            .text = cell.text,
        };
        res.cell_count += 1;
    }
    return res;
}

// ---------------------------------------------------------------------------
// Callout / Blockquote / Code-Block Styling
// ---------------------------------------------------------------------------

pub const BlockKind = enum(u3) {
    blockquote = 0,
    callout_note = 1,
    callout_tip = 2,
    callout_warning = 3,
    callout_important = 4,
    callout_caution = 5,
    code_block = 6,
};

pub const BlockStyle = struct {
    kind: BlockKind,
    bg_rgb: u32,
    accent_rgb: u32,
    border_rgb: u32,
    text_rgb: u32,
    accent_bar_w: i32,
    pad_left: i32,
    pad_right: i32,
    pad_top: i32,
    pad_bottom: i32,
    italic: bool,
    monospace: bool,
    preserve_whitespace: bool,
    tab_width: u8,
};

pub const StyledLine = struct {
    x: i32,
    y: i32,
    text_start: u32,
    text_len: u32,
    expanded_cols: u16,
    line_number: u16,
    is_title: bool,
};

pub const StyledBlockResult = struct {
    box_x: i32 = 0,
    box_y: i32 = 0,
    box_w: i32 = 0,
    box_h: i32 = 0,
    decor_count: usize = 0,
    line_count: usize = 0,
    style: BlockStyle = presetBlockStyle(.blockquote),
};

/// Return publication typography defaults for blockquote, callout, or code block.
pub fn presetBlockStyle(kind: BlockKind) BlockStyle {
    return switch (kind) {
        .blockquote => .{
            .kind = .blockquote,
            .bg_rgb = 0xF9F9F9,
            .accent_rgb = 0x777777,
            .border_rgb = 0xE0E0E0,
            .text_rgb = 0x333333,
            .accent_bar_w = 4,
            .pad_left = 16,
            .pad_right = 12,
            .pad_top = 8,
            .pad_bottom = 8,
            .italic = true,
            .monospace = false,
            .preserve_whitespace = false,
            .tab_width = 4,
        },
        .callout_note => .{
            .kind = .callout_note,
            .bg_rgb = 0xEEF5FC,
            .accent_rgb = 0x1F6FEB,
            .border_rgb = 0xC8DDF5,
            .text_rgb = 0x1A1A1A,
            .accent_bar_w = 4,
            .pad_left = 14,
            .pad_right = 12,
            .pad_top = 10,
            .pad_bottom = 10,
            .italic = false,
            .monospace = false,
            .preserve_whitespace = false,
            .tab_width = 4,
        },
        .callout_tip => .{
            .kind = .callout_tip,
            .bg_rgb = 0xEDF7EE,
            .accent_rgb = 0x1A7F37,
            .border_rgb = 0xC3E6CB,
            .text_rgb = 0x1A1A1A,
            .accent_bar_w = 4,
            .pad_left = 14,
            .pad_right = 12,
            .pad_top = 10,
            .pad_bottom = 10,
            .italic = false,
            .monospace = false,
            .preserve_whitespace = false,
            .tab_width = 4,
        },
        .callout_warning => .{
            .kind = .callout_warning,
            .bg_rgb = 0xFFF8E6,
            .accent_rgb = 0x9A6700,
            .border_rgb = 0xF5DFA6,
            .text_rgb = 0x1A1A1A,
            .accent_bar_w = 4,
            .pad_left = 14,
            .pad_right = 12,
            .pad_top = 10,
            .pad_bottom = 10,
            .italic = false,
            .monospace = false,
            .preserve_whitespace = false,
            .tab_width = 4,
        },
        .callout_important => .{
            .kind = .callout_important,
            .bg_rgb = 0xF5F0FF,
            .accent_rgb = 0x8250DF,
            .border_rgb = 0xD8C6F7,
            .text_rgb = 0x1A1A1A,
            .accent_bar_w = 4,
            .pad_left = 14,
            .pad_right = 12,
            .pad_top = 10,
            .pad_bottom = 10,
            .italic = false,
            .monospace = false,
            .preserve_whitespace = false,
            .tab_width = 4,
        },
        .callout_caution => .{
            .kind = .callout_caution,
            .bg_rgb = 0xFFECEB,
            .accent_rgb = 0xCF222E,
            .border_rgb = 0xF5C2C7,
            .text_rgb = 0x1A1A1A,
            .accent_bar_w = 4,
            .pad_left = 14,
            .pad_right = 12,
            .pad_top = 10,
            .pad_bottom = 10,
            .italic = false,
            .monospace = false,
            .preserve_whitespace = false,
            .tab_width = 4,
        },
        .code_block => .{
            .kind = .code_block,
            .bg_rgb = 0xF3F4F6,
            .accent_rgb = 0xD0D7DE,
            .border_rgb = 0xD0D7DE,
            .text_rgb = 0x111111,
            .accent_bar_w = 0,
            .pad_left = 12,
            .pad_right = 12,
            .pad_top = 10,
            .pad_bottom = 10,
            .italic = false,
            .monospace = true,
            .preserve_whitespace = true,
            .tab_width = 4,
        },
    };
}

/// Classify a callout CSS class string (e.g. `"callout warning"`, `"admonition-tip"`).
pub fn classifyCalloutClass(class_attr: []const u8) BlockKind {
    if (containsIgnoreCase(class_attr, "caution") or containsIgnoreCase(class_attr, "danger")) return .callout_caution;
    if (containsIgnoreCase(class_attr, "warning") or containsIgnoreCase(class_attr, "warn")) return .callout_warning;
    if (containsIgnoreCase(class_attr, "tip") or containsIgnoreCase(class_attr, "hint")) return .callout_tip;
    if (containsIgnoreCase(class_attr, "important")) return .callout_important;
    return .callout_note;
}

/// Lay out a blockquote, callout box, or preformatted code block into caller
/// decoration & line buffers (zero heap).
pub fn layoutStyledBlock(
    kind: BlockKind,
    title: []const u8,
    body: []const u8,
    x: i32,
    y: i32,
    available_width: i32,
    char_width_px: i32,
    line_height_px: i32,
    nesting_depth: u8,
    out_decors: []DecorRect,
    out_lines: []StyledLine,
) StyledBlockResult {
    const st = presetBlockStyle(kind);
    const nest_indent: i32 = @as(i32, nesting_depth) * 16;
    const box_x = x + nest_indent;
    const box_w = @max(available_width - nest_indent, 48);
    const content_x = box_x + st.accent_bar_w + st.pad_left;
    const content_w = @max(box_w - st.accent_bar_w - st.pad_left - st.pad_right, char_width_px);

    var res = StyledBlockResult{
        .box_x = box_x,
        .box_y = y,
        .box_w = box_w,
        .style = st,
    };

    var cur_y = y + st.pad_top;
    if (title.len > 0 and res.line_count < out_lines.len) {
        out_lines[res.line_count] = .{
            .x = content_x,
            .y = cur_y,
            .text_start = 0,
            .text_len = @intCast(title.len),
            .expanded_cols = @intCast(title.len),
            .line_number = 0,
            .is_title = true,
        };
        res.line_count += 1;
        cur_y += line_height_px + 4;
    }

    if (st.preserve_whitespace) {
        var pos: usize = 0;
        var line_no: u16 = 1;
        while (pos <= body.len and res.line_count < out_lines.len) {
            const nl = std.mem.indexOfScalarPos(u8, body, pos, '\n') orelse body.len;
            const raw_line = body[pos..nl];
            const clean_len = if (raw_line.len > 0 and raw_line[raw_line.len - 1] == '\r') raw_line.len - 1 else raw_line.len;
            const cols = expandedTabColumns(raw_line[0..clean_len], st.tab_width);
            out_lines[res.line_count] = .{
                .x = content_x,
                .y = cur_y,
                .text_start = @intCast(pos),
                .text_len = @intCast(clean_len),
                .expanded_cols = cols,
                .line_number = line_no,
                .is_title = false,
            };
            res.line_count += 1;
            cur_y += line_height_px;
            line_no += 1;
            if (nl >= body.len) break;
            pos = nl + 1;
        }
    } else {
        const max_cols: usize = @intCast(@max(@divTrunc(content_w, @max(char_width_px, 1)), 1));
        var pos: usize = 0;
        var line_no: u16 = 1;
        while (pos < body.len and res.line_count < out_lines.len) {
            while (pos < body.len and isWs(body[pos])) : (pos += 1) {}
            if (pos >= body.len) break;
            const line_start = pos;
            var line_end = pos;
            var cols: usize = 0;
            while (pos < body.len) {
                const w_start = pos;
                while (pos < body.len and !isWs(body[pos])) : (pos += 1) {}
                const w_len = pos - w_start;
                const sep: usize = if (cols > 0) 1 else 0;
                if (cols > 0 and cols + sep + w_len > max_cols) {
                    pos = w_start;
                    break;
                }
                cols += sep + w_len;
                line_end = pos;
                while (pos < body.len and isWs(body[pos])) : (pos += 1) {}
                if (cols >= max_cols) break;
            }
            out_lines[res.line_count] = .{
                .x = content_x,
                .y = cur_y,
                .text_start = @intCast(line_start),
                .text_len = @intCast(line_end - line_start),
                .expanded_cols = @intCast(cols),
                .line_number = line_no,
                .is_title = false,
            };
            res.line_count += 1;
            cur_y += line_height_px;
            line_no += 1;
        }
    }

    res.box_h = (cur_y - y) + st.pad_bottom;

    pushDecor(out_decors, &res.decor_count, .{ .kind = .fill_rect, .x = box_x, .y = y, .w = box_w, .h = res.box_h, .rgb = st.bg_rgb });
    if (st.accent_bar_w > 0) {
        pushDecor(out_decors, &res.decor_count, .{ .kind = .accent_bar, .x = box_x, .y = y, .w = st.accent_bar_w, .h = res.box_h, .rgb = st.accent_rgb });
    }
    if (kind == .code_block or kind != .blockquote) {
        pushDecor(out_decors, &res.decor_count, .{ .kind = .border_h, .x = box_x, .y = y, .w = box_w, .h = 1, .rgb = st.border_rgb });
        pushDecor(out_decors, &res.decor_count, .{ .kind = .border_h, .x = box_x, .y = y + res.box_h - 1, .w = box_w, .h = 1, .rgb = st.border_rgb });
        pushDecor(out_decors, &res.decor_count, .{ .kind = .border_v, .x = box_x + box_w - 1, .y = y, .w = 1, .h = res.box_h, .rgb = st.border_rgb });
        if (st.accent_bar_w == 0) {
            pushDecor(out_decors, &res.decor_count, .{ .kind = .border_v, .x = box_x, .y = y, .w = 1, .h = res.box_h, .rgb = st.border_rgb });
        }
    }
    return res;
}

/// Expand tabs in a code-block line into caller buffer `out_buf` (zero heap).
pub fn expandCodeTabs(line: []const u8, tab_width: u8, out_buf: []u8) usize {
    const tw: usize = @max(@as(usize, tab_width), 1);
    var dst: usize = 0;
    for (line) |c| {
        if (c == '\t') {
            const spaces = tw - (dst % tw);
            for (0..spaces) |_| {
                if (dst >= out_buf.len) return dst;
                out_buf[dst] = ' ';
                dst += 1;
            }
        } else {
            if (dst >= out_buf.len) return dst;
            out_buf[dst] = c;
            dst += 1;
        }
    }
    return dst;
}

// ---------------------------------------------------------------------------
// Internal helpers
// ---------------------------------------------------------------------------

fn expandedTabColumns(line: []const u8, tab_width: u8) u16 {
    const tw: usize = @max(@as(usize, tab_width), 1);
    var cols: usize = 0;
    for (line) |c| {
        if (c == '\t') cols += tw - (cols % tw) else cols += 1;
    }
    return @intCast(@min(cols, std.math.maxInt(u16)));
}

fn pushDecor(out: []DecorRect, count: *usize, d: DecorRect) void {
    if (count.* >= out.len) return;
    out[count.*] = d;
    count.* += 1;
}

fn measureTextMinMax(text: []const u8, char_w: i32) struct { min_w: i32, max_w: i32 } {
    var max_word: usize = 0;
    var cur_word: usize = 0;
    var total_chars: usize = 0;
    var prev_ws = true;
    for (text) |c| {
        if (isWs(c)) {
            if (!prev_ws) {
                total_chars += 1;
                prev_ws = true;
            }
            if (cur_word > max_word) max_word = cur_word;
            cur_word = 0;
        } else {
            prev_ws = false;
            cur_word += 1;
            total_chars += 1;
        }
    }
    if (cur_word > max_word) max_word = cur_word;
    if (prev_ws and total_chars > 0) total_chars -= 1;
    return .{
        .min_w = @as(i32, @intCast(@max(max_word, 1))) * char_w,
        .max_w = @as(i32, @intCast(@max(total_chars, 1))) * char_w,
    };
}

fn countWrappedLines(text: []const u8, inner_w: i32, char_w: i32) usize {
    const max_cols: usize = @intCast(@max(@divTrunc(inner_w, @max(char_w, 1)), 1));
    var lines: usize = 1;
    var col: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        while (i < text.len and isWs(text[i])) : (i += 1) {}
        if (i >= text.len) break;
        const start = i;
        while (i < text.len and !isWs(text[i])) : (i += 1) {}
        const wlen = i - start;
        if (col > 0 and col + 1 + wlen > max_cols) {
            lines += 1;
            col = wlen;
        } else {
            col += (if (col > 0) @as(usize, 1) else 0) + wlen;
        }
        while (col > max_cols) {
            lines += 1;
            col -= max_cols;
        }
    }
    return lines;
}

const TagSpan = struct { start: usize, end: usize };
const CellOpen = struct { start: usize, end: usize, is_th: bool };

fn findTagOpen(html: []const u8, from: usize, name: []const u8) ?TagSpan {
    var i = from;
    while (i < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, i, '<') orelse return null;
        const gt = std.mem.indexOfScalarPos(u8, html, lt + 1, '>') orelse return null;
        if (isTagNamed(html[lt + 1 .. gt], name)) return .{ .start = lt, .end = gt + 1 };
        i = gt + 1;
    }
    return null;
}

fn findTagClose(html: []const u8, from: usize, name: []const u8) ?TagSpan {
    var i = from;
    while (i < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, i, '<') orelse return null;
        const gt = std.mem.indexOfScalarPos(u8, html, lt + 1, '>') orelse return null;
        const body = trimWs(html[lt + 1 .. gt]);
        if (body.len > 0 and body[0] == '/' and isTagNamed(body[1..], name)) {
            return .{ .start = lt, .end = gt + 1 };
        }
        i = gt + 1;
    }
    return null;
}

fn findNextCellOpen(html: []const u8, from: usize) ?CellOpen {
    var i = from;
    while (i < html.len) {
        const lt = std.mem.indexOfScalarPos(u8, html, i, '<') orelse return null;
        const gt = std.mem.indexOfScalarPos(u8, html, lt + 1, '>') orelse return null;
        const body = html[lt + 1 .. gt];
        if (isTagNamed(body, "td")) return .{ .start = lt, .end = gt + 1, .is_th = false };
        if (isTagNamed(body, "th")) return .{ .start = lt, .end = gt + 1, .is_th = true };
        i = gt + 1;
    }
    return null;
}

fn isTagNamed(body: []const u8, name: []const u8) bool {
    const trimmed = trimWs(body);
    if (trimmed.len < name.len) return false;
    for (0..name.len) |k| {
        if (toLower(trimmed[k]) != name[k]) return false;
    }
    if (trimmed.len == name.len) return true;
    const nxt = trimmed[name.len];
    return isWs(nxt) or nxt == '/';
}

fn findAttrValue(tag: []const u8, attr_name: []const u8) ?[]const u8 {
    if (tag.len < attr_name.len + 2) return null;
    var i: usize = 0;
    while (i + attr_name.len < tag.len) : (i += 1) {
        var matched = true;
        for (0..attr_name.len) |k| {
            if (toLower(tag[i + k]) != attr_name[k]) {
                matched = false;
                break;
            }
        }
        if (!matched) continue;
        if (i > 0 and isAlphaNum(tag[i - 1])) continue;
        var j = i + attr_name.len;
        while (j < tag.len and isWs(tag[j])) : (j += 1) {}
        if (j >= tag.len or tag[j] != '=') continue;
        j += 1;
        while (j < tag.len and isWs(tag[j])) : (j += 1) {}
        if (j >= tag.len) return null;
        if (tag[j] == '"' or tag[j] == '\'') {
            const q = tag[j];
            j += 1;
            const end = std.mem.indexOfScalarPos(u8, tag, j, q) orelse tag.len;
            return tag[j..end];
        }
        const start = j;
        while (j < tag.len and !isWs(tag[j]) and tag[j] != '>') : (j += 1) {}
        return tag[start..j];
    }
    return null;
}

fn parseAttrUint(tag: []const u8, attr_name: []const u8) ?usize {
    const v = trimWs(findAttrValue(tag, attr_name) orelse return null);
    if (v.len == 0) return null;
    var acc: usize = 0;
    for (v) |c| {
        if (c < '0' or c > '9') break;
        acc = acc * 10 + (c - '0');
    }
    return if (acc > 0) acc else null;
}

fn parseCellStyle(style: []const u8, align_out: *TextAlign, wk: *WidthHintKind, wv: *i32) void {
    var pos: usize = 0;
    while (pos < style.len) {
        const semi = std.mem.indexOfScalarPos(u8, style, pos, ';') orelse style.len;
        const decl = trimWs(style[pos..semi]);
        if (std.mem.indexOfScalar(u8, decl, ':')) |colon| {
            const prop = trimWs(decl[0..colon]);
            const val = trimWs(decl[colon + 1 ..]);
            if (eqlIgnoreCase(prop, "text-align")) {
                if (eqlIgnoreCase(val, "center")) align_out.* = .center else if (eqlIgnoreCase(val, "right")) align_out.* = .right else align_out.* = .left;
            } else if (eqlIgnoreCase(prop, "width")) {
                parseWidthSpec(val, wk, wv);
            }
        }
        pos = if (semi < style.len) semi + 1 else style.len;
    }
}

fn parseWidthSpec(val_raw: []const u8, wk: *WidthHintKind, wv: *i32) void {
    const val = trimWs(val_raw);
    if (val.len == 0) return;
    var num: i32 = 0;
    var digits: usize = 0;
    while (digits < val.len and val[digits] >= '0' and val[digits] <= '9') : (digits += 1) {
        num = num * 10 + @as(i32, val[digits] - '0');
    }
    if (digits == 0 or num <= 0) return;
    const unit = trimWs(val[digits..]);
    if (std.mem.eql(u8, unit, "%")) {
        wk.* = .pct;
        wv.* = num;
    } else if (unit.len == 0 or eqlIgnoreCase(unit, "px")) {
        wk.* = .px;
        wv.* = num;
    }
}

fn stripInlineTagsSlice(s: []const u8) []const u8 {
    var out = s;
    while (out.len > 0 and out[0] == '<') {
        const gt = std.mem.indexOfScalar(u8, out, '>') orelse break;
        out = out[gt + 1 ..];
    }
    while (out.len > 0 and out[out.len - 1] == '>') {
        const lt = std.mem.lastIndexOfScalar(u8, out, '<') orelse break;
        out = out[0..lt];
    }
    return out;
}

inline fn isWs(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\n' or c == '\r';
}

inline fn toLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

inline fn isAlphaNum(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '-' or c == '_';
}

fn trimWs(s: []const u8) []const u8 {
    var a: usize = 0;
    var b: usize = s.len;
    while (a < b and isWs(s[a])) : (a += 1) {}
    while (b > a and isWs(s[b - 1])) : (b -= 1) {}
    return s[a..b];
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (toLower(ca) != toLower(cb)) return false;
    }
    return true;
}

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (haystack.len < needle.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

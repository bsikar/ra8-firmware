//! Library + Reading rendering and in-content navigation for ereader_ui.

const std = @import("std");
const abi = @import("ui_abi.zig");
const state = @import("ui_state.zig");
const pageturn = @import("er_pageturn.zig");
const fig = @import("figure_fixture.zig");

var s_nodes: [abi.k_er_max_nodes]abi.Ra8Box = @splat(.{});
var s_label: [abi.k_er_max_nodes]?[*:0]const u8 = @splat(null);
var s_label_col: [abi.k_er_max_nodes]u32 = @splat(abi.k_er_ink);
var s_progress: [abi.k_er_max_nodes]i16 = @splat(-1);
var s_lib_node_count: u16 = 0;
var s_lib_body_first: u16 = 2;

var s_glyph_cells: [abi.k_er_glyph_cells * abi.k_er_glyph_cell_bytes]u8 linksection(".sdram_data") = undefined;
var s_glyph_meta: [abi.k_er_glyph_cells]abi.KeycacheCell = @splat(.{});
var s_glyph_keys: [abi.k_er_glyph_cells]abi.Ra8GlyphKey = @splat(.{});
var s_glyph_dims: [abi.k_er_glyph_cells]abi.Ra8GlyphDims = @splat(.{});
var s_glyph_buckets: [abi.k_er_glyph_buckets]i32 = @splat(0);
var s_glyph_atlas: abi.Ra8GlyphAtlas = .{};
var s_reflow_img_arena: abi.Ra8ImgArena = .{};
var s_read_reflowed: bool = false;

const k_er_logo_svg =
    "<svg viewBox=\"0 0 120 80\">" ++
    "<rect x=\"0\" y=\"0\" width=\"120\" height=\"80\" fill=\"#283C82\"/>" ++
    "<circle cx=\"34\" cy=\"40\" r=\"24\" fill=\"#E6C84B\"/>" ++
    "<path d=\"M66 62 L112 62 L89 16 Z\" fill=\"#C03A37\"/>" ++
    "</svg>";

pub fn imageLoader(
    ctx: ?*anyopaque,
    href: [*]const u8,
    href_len: u32,
    out_bytes: *?[*]const u8,
    out_len: *usize,
) callconv(.c) u32 {
    _ = ctx;
    if (href_len >= 4 and std.mem.eql(u8, href[href_len - 4 .. href_len], ".svg")) {
        out_bytes.* = k_er_logo_svg.ptr;
        out_len.* = k_er_logo_svg.len;
        return abi.k_ra8_ok;
    }
    out_bytes.* = &fig.k_er_figure_png;
    out_len.* = fig.k_er_figure_png_len;
    return abi.k_ra8_ok;
}

pub fn textLeft(x: i32, y: i32, str: [*:0]const u8, color: u32) void {
    _ = abi.ra8_gfx_text_out(x, y, str, &abi.ra8_gfx_font_8x16, color, abi.k_er_paper);
}

pub fn textRight(right: i32, y: i32, str: [*:0]const u8, color: u32) void {
    var w: u32 = 0;
    var h: u32 = 0;
    if (abi.ra8_gfx_text_size(str, &abi.ra8_gfx_font_8x16, &w, &h) != abi.k_ra8_ok) return;
    textLeft(right - @as(i32, @intCast(w)), y, str, color);
}

fn resetSideTables() void {
    for (0..abi.k_er_max_nodes) |i| {
        s_label[i] = null;
        s_label_col[i] = abi.k_er_ink;
        s_progress[i] = -1;
    }
}

fn makeLeaf(fixed: i16, flex: u16, fill: u32, border: u32) abi.Ra8Box {
    return .{
        .kind = abi.k_ra8_box_leaf,
        .fixed = fixed,
        .flex = flex,
        .fill = fill,
        .border = border,
        .border_w = if (border != abi.k_ra8_box_no_colour) abi.k_er_border_w else 0,
        .grid_cols = 1,
        .tag = abi.k_ra8_box_none,
    };
}

fn makeContainer(kind: u8, fixed: i16, pad: i16, gap: i16, cols: u8) abi.Ra8Box {
    return .{
        .kind = kind,
        .fixed = fixed,
        .flex = 1,
        .pad = pad,
        .gap = gap,
        .grid_cols = if (cols >= 1) cols else 1,
        .tag = abi.k_ra8_box_none,
    };
}

fn buildToolbar(tree: *abi.Ra8BoxTree, parent: i16) void {
    const tb_t = makeContainer(abi.k_ra8_box_stack_h, @intCast(abi.k_er_toolbar_h), @intCast(abi.k_er_pad_ui), @intCast(abi.k_er_pad_ui), 1);
    const tb = abi.ra8_box_add(tree, parent, &tb_t);

    var srch_t = makeLeaf(0, 1, abi.k_ra8_box_no_colour, abi.k_er_ink);
    srch_t.tag = @intCast(abi.k_er_act_search);
    const srch: usize = @intCast(abi.ra8_box_add(tree, tb, &srch_t));
    s_label[srch] = state.k_er_search_hint;
    s_label_col[srch] = abi.k_er_ink_muted;

    const cnt_t = makeLeaf(abi.k_er_count_w, 0, abi.k_ra8_box_no_colour, abi.k_er_ink);
    const cnt: usize = @intCast(abi.ra8_box_add(tree, tb, &cnt_t));
    s_label[cnt] = state.k_er_count_text;
    s_label_col[cnt] = abi.k_er_ink_muted;
}

fn addBookTile(tree: *abi.Ra8BoxTree, grid: i16, book: *const state.ErBook) void {
    var tile_t = makeContainer(abi.k_ra8_box_stack_v, 0, 0, abi.k_er_tile_gap, 1);
    tile_t.tag = @intCast(abi.k_er_act_open_book);
    const tile = abi.ra8_box_add(tree, grid, &tile_t);

    const cover_t = makeLeaf(0, 1, abi.k_er_fill, abi.k_er_ink);
    _ = abi.ra8_box_add(tree, tile, &cover_t);

    const lbl_t = makeLeaf(abi.k_er_card_label_h, 0, abi.k_ra8_box_no_colour, abi.k_ra8_box_no_colour);
    const title: usize = @intCast(abi.ra8_box_add(tree, tile, &lbl_t));
    s_label[title] = book.title;
    const auth: usize = @intCast(abi.ra8_box_add(tree, tile, &lbl_t));
    s_label[auth] = book.author;
    s_label_col[auth] = abi.k_er_ink_muted;

    const bar_t = makeLeaf(abi.k_er_card_bar_h, 0, abi.k_er_rule_soft, abi.k_ra8_box_no_colour);
    const bar: usize = @intCast(abi.ra8_box_add(tree, tile, &bar_t));
    s_progress[bar] = @intCast(book.pct);
}

fn buildNav(tree: *abi.Ra8BoxTree, parent: i16) void {
    const nav_t = makeContainer(abi.k_ra8_box_stack_h, @intCast(abi.k_er_nav_h), 0, 0, 1);
    const nav = abi.ra8_box_add(tree, parent, &nav_t);
    for (state.k_er_nav_items, 0..) |item_lbl, i| {
        const item_t = makeLeaf(0, 1, abi.k_ra8_box_no_colour, abi.k_ra8_box_no_colour);
        const item: usize = @intCast(abi.ra8_box_add(tree, nav, &item_t));
        s_label[item] = item_lbl;
        s_label_col[item] = if (i == 0) abi.k_er_ink else abi.k_er_ink_muted;
    }
}

fn lowerAscii(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') (c - 'A') + 'a' else c;
}

fn ciContains(hay: [*:0]const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle[0] == 0) return true;
    var i: usize = 0;
    while (i < 256 and hay[i] != 0) : (i += 1) {
        var j: usize = 0;
        while (j < abi.k_ra8_kbd_text_max and j < needle.len and needle[j] != 0 and
            hay[i + j] != 0 and lowerAscii(hay[i + j]) == lowerAscii(needle[j]))
        {
            j += 1;
        }
        if (j == needle.len or needle[j] == 0) return true;
    }
    return false;
}

fn bookMatches(book: *const state.ErBook) bool {
    if (!state.s_query.committed or state.s_query.len == 0) return true;
    return ciContains(book.title, state.s_query.buf[0..state.s_query.len]);
}

fn buildLibrary(tree: *abi.Ra8BoxTree, frame: *const abi.Ra8UiRect) void {
    resetSideTables();
    _ = abi.ra8_box_tree_init(tree, &s_nodes, @intCast(abi.k_er_max_nodes));

    const root_t = makeContainer(abi.k_ra8_box_stack_v, 0, 0, 0, 1);
    const root = abi.ra8_box_add(tree, abi.k_ra8_box_none, &root_t);

    const sb_t = makeLeaf(@intCast(abi.k_er_statusbar_h), 0, abi.k_ra8_box_no_colour, abi.k_ra8_box_no_colour);
    const sb = abi.ra8_box_add(tree, root, &sb_t);
    s_label[@intCast(sb)] = state.k_er_lib_heading;
    s_lib_body_first = @intCast(sb + 1);

    buildToolbar(tree, root);

    const grid_t = makeContainer(abi.k_ra8_box_grid, 0, @intCast(abi.k_er_pad_ui), abi.k_er_grid_gap, abi.k_er_grid_cols);
    const grid = abi.ra8_box_add(tree, root, &grid_t);
    for (&state.k_er_books) |*book| {
        if (!bookMatches(book)) continue;
        addBookTile(tree, grid, book);
    }

    buildNav(tree, root);
    _ = abi.ra8_box_layout(tree, root, frame);
}

fn renderBoxnodes(from: u16, to: u16) void {
    for (from..to) |i| {
        const n = &s_nodes[i];
        const r = n.rect;
        if (n.fill != abi.k_ra8_box_no_colour) {
            _ = abi.ra8_gfx_rect(r.x, r.y, r.w, r.h, n.fill, true);
        }
        if (n.border_w > 0 and n.border != abi.k_ra8_box_no_colour) {
            _ = abi.ra8_gfx_rect(r.x, r.y, r.w, r.h, n.border, false);
        }
        if (s_progress[i] >= 0) {
            const fillw = @divTrunc(r.w * @as(i32, s_progress[i]), abi.k_er_pct_full);
            _ = abi.ra8_gfx_rect(r.x, r.y, fillw, r.h, abi.k_er_fill_deep, true);
        }
        if (s_label[i]) |lbl| {
            textLeft(r.x + abi.k_er_text_pad, r.y + abi.k_er_text_pad, lbl, s_label_col[i]);
        }
    }
}

fn collectTargets(tree: *const abi.Ra8BoxTree) void {
    state.s_target_count = 0;
    const nodes = tree.nodes orelse return;
    for (0..tree.count) |i| {
        const n = &nodes[i];
        if (n.tag != abi.k_ra8_box_none and state.s_target_count < abi.k_er_max_targets) {
            state.s_targets[state.s_target_count] = .{
                .rect = n.rect,
                .action_id = @intCast(n.tag),
                .reserved = 0,
            };
            state.s_target_count += 1;
        }
    }
}

fn libSbRender(w: *abi.Ra8Widget) callconv(.c) void {
    _ = w;
    renderBoxnodes(0, s_lib_body_first);
    _ = abi.ra8_gfx_rect(0, abi.k_er_statusbar_h - abi.k_er_hair, state.s_fb.width_px, abi.k_er_hair, abi.k_er_rule, true);
    textRight(@as(i32, state.s_fb.width_px) - abi.k_er_pad_ui, abi.k_er_text_inset_y, state.k_er_status_right, abi.k_er_ink_muted);
}

fn libBodyRender(w: *abi.Ra8Widget) callconv(.c) void {
    _ = w;
    renderBoxnodes(s_lib_body_first, s_lib_node_count);
    _ = abi.ra8_gfx_rect(0, @as(i32, state.s_fb.height_px) - abi.k_er_nav_h, state.s_fb.width_px, abi.k_er_hair, abi.k_er_rule, true);
}

const k_er_lib_sb_vt: abi.Ra8WidgetVtable = .{ .render = libSbRender };
const k_er_lib_body_vt: abi.Ra8WidgetVtable = .{ .render = libBodyRender };

pub fn renderLibrary() void {
    _ = abi.ra8_gfx_clear(abi.k_er_paper);
    var tree: abi.Ra8BoxTree = .{};
    const frame: abi.Ra8UiRect = .{ .x = 0, .y = 0, .w = state.s_fb.width_px, .h = state.s_fb.height_px };
    buildLibrary(&tree, &frame);
    collectTargets(&tree);
    s_lib_node_count = tree.count;

    var bands: [2]abi.Ra8Widget = @splat(.{});
    bands[0].vt = &k_er_lib_sb_vt;
    bands[0].fixed = @intCast(abi.k_er_statusbar_h);
    bands[0].visible = true;
    bands[1].vt = &k_er_lib_body_vt;
    bands[1].flex = 1;
    bands[1].visible = true;
    var band_scratch: [3]abi.Ra8Box = @splat(.{});
    _ = abi.ra8_widget_layout_stack(&bands, 2, &frame, abi.k_ra8_widget_axis_col, 0, 0, &band_scratch, 3);
    _ = abi.ra8_widget_invalidate(&bands[0], abi.k_ra8_widget_refresh_quality);
    _ = abi.ra8_widget_invalidate(&bands[1], abi.k_ra8_widget_refresh_quality);
    _ = abi.ra8_widget_render_dirty(&bands, 2);
}

fn bindGlyphAtlas() void {
    const glyph_store: abi.ReflowGlyphAtlasStorage = .{
        .cell_mem = &s_glyph_cells,
        .cell_bytes = abi.k_er_glyph_cell_bytes,
        .cell_count = abi.k_er_glyph_cells,
        .meta = &s_glyph_meta,
        .keys = &s_glyph_keys,
        .dims = &s_glyph_dims,
        .buckets = &s_glyph_buckets,
        .bucket_count = abi.k_er_glyph_buckets,
    };
    _ = abi.reflow_set_glyph_atlas(&state.s_reflow_engine, &s_glyph_atlas, &glyph_store);
}

fn reflowRelayout(body_w: i32, body_h: i32, font_data: [*]const u8, font_len: u32) bool {
    if (state.s_reflow_open) {
        _ = abi.reflow_close(&state.s_reflow_engine);
        state.s_reflow_open = false;
    }
    if (abi.reflow_init(
        @intCast(body_w),
        @intCast(body_h),
        font_data,
        font_len,
        abi.k_er_reflow_px,
        abi.k_er_reflow_ink,
        abi.k_er_reflow_link,
        &state.s_reflow_engine,
    ) != abi.k_ra8_ok) {
        return false;
    }
    s_reflow_img_arena = .{
        .base = &state.s_img_arena_buf,
        .cap = abi.k_er_img_arena,
        .offset = 0,
        .live = 0,
    };
    _ = abi.reflow_set_image_loader(&state.s_reflow_engine, imageLoader, null, &s_reflow_img_arena);
    bindGlyphAtlas();

    var pages: u32 = 0;
    const chap = &state.k_er_spine[state.s_chapter_idx];
    if (abi.reflow_layout_chapter(&state.s_reflow_engine, chap.xhtml.ptr, chap.xhtml.len, &pages) != abi.k_ra8_ok) {
        _ = abi.reflow_close(&state.s_reflow_engine);
        return false;
    }
    state.s_reading_pages = pages;
    state.s_reflow_open = true;
    state.s_reflow_chapter = state.s_chapter_idx;
    state.s_reflow_w = body_w;
    state.s_reflow_h = body_h;
    return true;
}

fn drawReadingBodyReflow(body_top: i32, height: i32) bool {
    const font_data: [*]const u8 = if (state.s_have_font) &state.s_font_buf else &abi.g_ra8_font_literata_latin1;
    const font_len: u32 = if (state.s_have_font) state.s_font_len else @intCast(abi.g_ra8_font_literata_latin1_len);
    const body_w: i32 = @as(i32, state.s_fb.width_px) - (abi.k_er_margin_x * 2);
    const body_h: i32 = height - abi.k_er_statusbar_h - abi.k_er_footer_h - (abi.k_er_body_gap * 2);
    if (body_w <= 0 or body_h <= 0) return false;
    const need_layout = !state.s_reflow_open or
        state.s_reflow_chapter != state.s_chapter_idx or
        state.s_reflow_w != body_w or
        state.s_reflow_h != body_h;
    if (need_layout and !reflowRelayout(body_w, body_h, font_data, font_len)) return false;
    if (state.s_reading_page >= state.s_reading_pages) {
        state.s_reading_page = state.s_reading_pages - 1;
    }
    _ = abi.reflow_render_page_at(&state.s_reflow_engine, state.s_reading_page, abi.k_er_margin_x, body_top);
    return true;
}

fn drawReadingBody(height: i32) bool {
    const body_top = abi.k_er_statusbar_h + abi.k_er_body_gap;
    if (drawReadingBodyReflow(body_top, height)) return true;
    const body_bot = height - abi.k_er_footer_h - abi.k_er_body_gap;
    textLeft(abi.k_er_margin_x, body_top, state.k_er_chapter, abi.k_er_ink);
    var y = body_top + (abi.k_er_blank_lines * abi.k_er_line_h);
    for (state.k_er_body_lines) |line| {
        if (y + abi.k_er_glyph_h > body_bot) break;
        textLeft(abi.k_er_margin_x, y, line, abi.k_er_ink);
        y += abi.k_er_line_h;
    }
    return false;
}

fn readSbRender(w: *abi.Ra8Widget) callconv(.c) void {
    _ = w;
    const width: i32 = state.s_fb.width_px;
    textLeft(abi.k_er_pad_ui, abi.k_er_text_inset_y, state.k_er_wordmark, abi.k_er_ink);
    const title_x = abi.k_er_pad_ui + (state.k_er_wordmark_advance_chars * abi.k_er_glyph_w);
    textLeft(title_x, abi.k_er_text_inset_y, state.k_er_book_title, abi.k_er_ink_muted);
    textRight(width - abi.k_er_pad_ui, abi.k_er_text_inset_y, state.k_er_status_right, abi.k_er_ink_muted);
    _ = abi.ra8_gfx_rect(0, abi.k_er_statusbar_h - abi.k_er_hair, width, abi.k_er_hair, abi.k_er_rule, true);
}

fn readBodyRender(w: *abi.Ra8Widget) callconv(.c) void {
    _ = w;
    s_read_reflowed = drawReadingBody(state.s_fb.height_px);
}

fn readFooterRender(w: *abi.Ra8Widget) callconv(.c) void {
    _ = w;
    const width: i32 = state.s_fb.width_px;
    const height: i32 = state.s_fb.height_px;
    const band_top = height - abi.k_er_footer_h;
    _ = abi.ra8_gfx_rect(0, band_top, width, abi.k_er_hair, abi.k_er_rule, true);
    const text_y = band_top + abi.k_er_progress_gap;
    textLeft(abi.k_er_pad_ui, text_y, state.k_er_book_title, abi.k_er_ink_muted);
    textRight(width - abi.k_er_pad_ui, text_y, state.k_er_page_label, abi.k_er_ink_muted);
    const track_x = abi.k_er_pad_ui;
    const track_w = width - (2 * abi.k_er_pad_ui);
    const track_y = height - abi.k_er_progress_gap - abi.k_er_progress_h;
    _ = abi.ra8_gfx_rect(track_x, track_y, track_w, abi.k_er_progress_h, abi.k_er_rule_soft, true);
    const pg_cur: i32 = if (s_read_reflowed) @intCast(state.s_reading_page + 1) else abi.k_er_page_current;
    const pg_tot: i32 = if (s_read_reflowed) @intCast(state.s_reading_pages) else abi.k_er_page_total;
    const fill_w = @divTrunc(track_w * pg_cur, pg_tot);
    _ = abi.ra8_gfx_rect(track_x, track_y, fill_w, abi.k_er_progress_h, abi.k_er_fill_deep, true);
}

const k_er_read_sb_vt: abi.Ra8WidgetVtable = .{ .render = readSbRender };
const k_er_read_body_vt: abi.Ra8WidgetVtable = .{ .render = readBodyRender };
const k_er_read_footer_vt: abi.Ra8WidgetVtable = .{ .render = readFooterRender };

pub fn renderReading() void {
    _ = abi.ra8_gfx_clear(abi.k_er_paper);
    const frame: abi.Ra8UiRect = .{ .x = 0, .y = 0, .w = state.s_fb.width_px, .h = state.s_fb.height_px };
    var bands: [3]abi.Ra8Widget = @splat(.{});
    bands[0].vt = &k_er_read_sb_vt;
    bands[0].fixed = @intCast(abi.k_er_statusbar_h);
    bands[0].visible = true;
    bands[1].vt = &k_er_read_body_vt;
    bands[1].flex = 1;
    bands[1].visible = true;
    bands[2].vt = &k_er_read_footer_vt;
    bands[2].fixed = @intCast(abi.k_er_footer_h);
    bands[2].visible = true;
    var band_scratch: [4]abi.Ra8Box = @splat(.{});
    _ = abi.ra8_widget_layout_stack(&bands, 3, &frame, abi.k_ra8_widget_axis_col, 0, 0, &band_scratch, 4);
    for (0..3) |i| {
        _ = abi.ra8_widget_invalidate(&bands[i], abi.k_ra8_widget_refresh_quality);
    }
    _ = abi.ra8_widget_render_dirty(&bands, 3);
}

pub fn pushLoc() void {
    if (state.s_loc_back_count < abi.k_er_page_back_cap) {
        state.s_loc_back[state.s_loc_back_count] = .{
            .chapter = state.s_chapter_idx,
            .page = state.s_reading_page,
        };
        state.s_loc_back_count += 1;
    }
}

pub fn spineCount() u32 {
    return @intCast(state.k_er_spine.len);
}

pub fn applyPageturn(dir: pageturn.ErDir) bool {
    var n_chap = state.s_chapter_idx;
    var n_page = state.s_reading_page;
    var crossed = false;
    if (!pageturn.step(
        state.s_chapter_idx,
        state.s_reading_page,
        state.s_reading_pages,
        spineCount(),
        dir,
        &n_chap,
        &n_page,
        &crossed,
    )) {
        return false;
    }
    state.s_chapter_idx = n_chap;
    state.s_reading_page = n_page;
    state.s_pending_event = if (crossed) abi.k_display_event_chapter else abi.k_display_event_turn;
    state.g_er_turns += 1;
    return true;
}

fn navFragment(off: u32, frag_off: u32, frag_len: u32) bool {
    var page: u32 = 0;
    if (abi.reflow_find_anchor(
        &state.s_reflow_engine,
        @ptrCast(&state.s_reflow_engine.text_pool[off + frag_off]),
        frag_len,
        &page,
    ) != abi.k_ra8_ok) {
        return false;
    }
    if (page == state.s_reading_page) return false;
    pushLoc();
    state.s_reading_page = page;
    return true;
}

fn navChapter(off: u32, path_len: u32) bool {
    const path = state.s_reflow_engine.text_pool[off .. off + path_len];
    for (state.k_er_spine, 0..) |chap, i| {
        if (!std.mem.eql(u8, path, chap.href)) continue;
        if (i == state.s_chapter_idx) return false;
        pushLoc();
        state.s_chapter_idx = @intCast(i);
        state.s_reading_page = 0;
        return true;
    }
    return false;
}

pub fn readingLinkTap(x: i32, y: i32) bool {
    const body_top = abi.k_er_statusbar_h + abi.k_er_body_gap;
    var off: u32 = 0;
    var len: u32 = 0;
    if (abi.reflow_hit_test_link(
        &state.s_reflow_engine,
        state.s_reading_page,
        x - abi.k_er_margin_x,
        y - body_top,
        &off,
        &len,
    ) != abi.k_ra8_ok) {
        return false;
    }
    var kind: u8 = abi.k_reflow_href_empty;
    var path_len: u32 = 0;
    var frag_off: u32 = 0;
    var frag_len: u32 = 0;
    if (abi.reflow_href_split(
        @ptrCast(&state.s_reflow_engine.text_pool[off]),
        len,
        &kind,
        &path_len,
        &frag_off,
        &frag_len,
    ) != abi.k_ra8_ok) {
        return false;
    }
    if (kind == abi.k_reflow_href_fragment) return navFragment(off, frag_off, frag_len);
    if (kind == abi.k_reflow_href_chapter or kind == abi.k_reflow_href_chapter_fragment) {
        return navChapter(off, path_len);
    }
    return false;
}

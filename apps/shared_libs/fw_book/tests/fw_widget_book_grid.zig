//! Unit tests for the fw_widget book-grid leaf, ported from
//! `apps/shared_libs/fw_book/tests/src/test_ra8_widget_book_grid.c`.

const std = @import("std");
const fw_core = @import("fw_core");

const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
const k_ra8_widget_ev_touch: u8 = 0;
const k_ra8_widget_ev_button: u8 = 1;

const Rect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};

const Paint = extern struct {
    user: ?*anyopaque = null,
    fill_rect: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) callconv(.c) void = null,
    draw_text: ?*const fn (?*anyopaque, i32, i32, [*:0]const u8, u32, u32) callconv(.c) void = null,
    text_size: ?*const fn (?*anyopaque, [*:0]const u8, *i32, *i32) callconv(.c) void = null,
    draw_text_face: ?*const fn (?*anyopaque, i32, i32, [*:0]const u8, u8, u32, u32) callconv(.c) void = null,
    text_size_face: ?*const fn (?*anyopaque, [*:0]const u8, u8, *i32, *i32) callconv(.c) void = null,
    draw_text_style: ?*const fn (?*anyopaque, i32, i32, [*:0]const u8, u8, u8, u8, u32, u32) callconv(.c) void = null,
    text_size_style: ?*const fn (?*anyopaque, [*:0]const u8, u8, u8, u8, *i32, *i32) callconv(.c) void = null,
    draw_line: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) callconv(.c) void = null,
    blit: ?*const fn (?*anyopaque, i32, i32, i32, i32, [*]const u8, i32, u8) callconv(.c) void = null,
    push_clip: ?*const fn (?*anyopaque, i32, i32, i32, i32) callconv(.c) void = null,
    pop_clip: ?*const fn (?*anyopaque) callconv(.c) void = null,
    fill_rect_alpha: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32, u8) callconv(.c) void = null,
    caps: ?*const anyopaque = null,
};

const Event = extern struct {
    kind: u8 = 0,
    reserved: u8 = 0,
    button_id: u16 = 0,
    x: i32 = 0,
    y: i32 = 0,
};

const Vtable = extern struct {
    measure: ?*const fn (w: *Widget, avail_w: i32, avail_h: i32, out_w: *i32, out_h: *i32) callconv(.c) void = null,
    render: ?*const fn (w: *Widget) callconv(.c) void = null,
    on_input: ?*const fn (w: *Widget, event: *const Event) callconv(.c) bool = null,
};

const Widget = extern struct {
    vt: ?*const Vtable = null,
    ctx: ?*anyopaque = null,
    rect: Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 },
    fixed: i16 = 0,
    flex: u16 = 0,
    action_id: u16 = 0,
    refresh: u8 = 0,
    visible: bool = false,
    dirty: bool = false,
};

const Book = extern struct {
    title: ?[*:0]const u8 = null,
    author: ?[*:0]const u8 = null,
    cover: u32 = 0,
    percent: u16 = 0,
};

const BookGrid = extern struct {
    paint: ?*const Paint = null,
    books: ?[*]const Book = null,
    on_open: ?*const fn (w: *Widget, index: u16) callconv(.c) void = null,
    bg: u32 = 0,
    title_fg: u32 = 0,
    author_fg: u32 = 0,
    bar_track: u32 = 0,
    bar_fill: u32 = 0,
    count: u16 = 0,
    cols: u16 = 0,
    selected: u16 = 0,
    pad: i16 = 0,
    gap: i16 = 0,
    label_h: i16 = 0,
    bar_h: i16 = 0,
};

extern fn fw_widget_book_grid_vtable() callconv(.c) *const Vtable;
extern fn fw_widget_book_grid_init(w: ?*Widget, grid: ?*BookGrid) callconv(.c) ra8_err_t;

const t_bar_w: i16 = 100;
const t_row_w: i16 = 120;
const t_wide_w: i16 = 200;
const t_card_h: i16 = 52;

const t_idx_unset: u16 = 0xFFFF;

const t_argb_bg: u32 = 0x00FFFFFF;
const t_argb_fg: u32 = 0x00101010;
const t_argb_fg_right: u32 = 0x00808080;
const t_argb_bar_track: u32 = 0x00303030;
const t_argb_bar_fill: u32 = 0x00E0A020;

const MockPaint = extern struct {
    fill_calls: u32 = 0,
    text_calls: u32 = 0,
    last_fill_x: i32 = 0,
    last_fill_y: i32 = 0,
    last_fill_w: i32 = 0,
    last_fill_h: i32 = 0,
    last_fill_color: u32 = 0,
    last_text_x: i32 = 0,
    last_text_y: i32 = 0,
    last_text_fg: u32 = 0,
    last_text: [*c]const u8 = null,
    glyph_w: i32 = 0,
    glyph_h: i32 = 0,
};

fn mockPaintFill(user: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
    const m: *MockPaint = @ptrCast(@alignCast(user.?));
    m.fill_calls += 1;
    m.last_fill_x = x;
    m.last_fill_y = y;
    m.last_fill_w = w;
    m.last_fill_h = h;
    m.last_fill_color = color;
}

fn mockPaintText(user: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) callconv(.c) void {
    _ = bg;
    const m: *MockPaint = @ptrCast(@alignCast(user.?));
    m.text_calls += 1;
    m.last_text_x = x;
    m.last_text_y = y;
    m.last_text = str;
    m.last_text_fg = fg;
}

fn mockPaintSize(user: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) callconv(.c) void {
    const m: *MockPaint = @ptrCast(@alignCast(user.?));
    const slen = std.mem.len(str);
    out_w.* = @as(i32, @intCast(slen)) * m.glyph_w;
    out_h.* = m.glyph_h;
}

fn makePaint(m: *MockPaint, with_measure: bool) Paint {
    var p: Paint = .{ .user = null, .fill_rect = null, .draw_text = null, .text_size = null };
    p.user = m;
    p.fill_rect = mockPaintFill;
    p.draw_text = mockPaintText;
    p.text_size = if (with_measure) mockPaintSize else null;
    return p;
}

var s_bg_open_calls: u32 = 0;
var s_bg_open_idx: u16 = t_idx_unset;

fn testBgOnOpen(w: *Widget, index: u16) callconv(.c) void {
    _ = w;
    s_bg_open_calls += 1;
    s_bg_open_idx = index;
}

const k_books = [_]Book{
    .{ .title = "Dune", .author = "Herbert", .cover = 0x00806040, .percent = 42 },
    .{ .title = "1984", .author = "Orwell", .cover = 0x00404060, .percent = 100 },
};

fn makeGrid(paint: *const Paint) BookGrid {
    return .{
        .paint = paint,
        .books = &k_books,
        .count = 2,
        .cols = 2,
        .bg = t_argb_bg,
        .title_fg = t_argb_fg,
        .author_fg = t_argb_fg_right,
        .bar_track = t_argb_bar_track,
        .bar_fill = t_argb_bar_fill,
        .pad = 8,
        .gap = 8,
        .label_h = 16,
        .bar_h = 4,
    };
}

test "fw_widget_book_grid: background + cards" {
    var mp: MockPaint = .{ .glyph_w = 8, .glyph_h = 16 };
    const paint = makePaint(&mp, true);
    var g = makeGrid(&paint);
    var w: Widget = .{};
    try std.testing.expectEqual(k_ra8_ok, fw_widget_book_grid_init(&w, &g));
    w.rect = .{ .x = 0, .y = 0, .w = t_wide_w, .h = t_row_w };

    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 7), mp.fill_calls);
    try std.testing.expectEqual(@as(u32, 4), mp.text_calls);
}

test "fw_widget_book_grid: short cell + zero progress" {
    var mp: MockPaint = .{ .glyph_w = 8, .glyph_h = 16 };
    const paint = makePaint(&mp, true);

    const one: Book = .{
        .title = "T",
        .author = null,
        .cover = 0x00112233,
        .percent = 0,
    };
    var g = makeGrid(&paint);
    g.books = @ptrCast(&one);
    g.count = 1;
    g.cols = 0;
    var w: Widget = .{};
    _ = fw_widget_book_grid_init(&w, &g);
    w.rect = .{ .x = 0, .y = 0, .w = t_bar_w, .h = t_card_h };

    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 2), mp.fill_calls);
    try std.testing.expectEqual(@as(u32, 1), mp.text_calls);

    var mp2: MockPaint = .{ .glyph_w = 8, .glyph_h = 16 };
    var pnf = makePaint(&mp2, true);
    pnf.fill_rect = null;
    const full: Book = .{
        .title = "F",
        .author = null,
        .cover = 0x00112233,
        .percent = 100,
    };
    var gnf = makeGrid(&pnf);
    gnf.books = @ptrCast(&full);
    gnf.count = 1;
    gnf.cols = 1;
    var wnf: Widget = .{};
    _ = fw_widget_book_grid_init(&wnf, &gnf);
    wnf.rect = .{ .x = 0, .y = 0, .w = t_bar_w, .h = t_row_w };
    wnf.vt.?.render.?(&wnf);
    try std.testing.expectEqual(@as(u32, 0), mp2.fill_calls);
}

test "fw_widget_book_grid: card touch routing" {
    s_bg_open_calls = 0;
    s_bg_open_idx = t_idx_unset;
    var mp: MockPaint = .{ .glyph_w = 8, .glyph_h = 16 };
    const paint = makePaint(&mp, true);
    var g = makeGrid(&paint);
    g.on_open = testBgOnOpen;
    var w: Widget = .{};
    _ = fw_widget_book_grid_init(&w, &g);
    w.rect = .{ .x = 0, .y = 0, .w = t_wide_w, .h = t_row_w };

    const t1: Event = .{ .kind = k_ra8_widget_ev_touch, .x = 150, .y = 60 };
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &t1));
    try std.testing.expectEqual(@as(u16, 1), g.selected);
    try std.testing.expectEqual(@as(u32, 1), s_bg_open_calls);
    try std.testing.expectEqual(@as(u16, 1), s_bg_open_idx);
    try std.testing.expectEqual(true, w.dirty);

    const gap: Event = .{ .kind = k_ra8_widget_ev_touch, .x = 98, .y = 60 };
    try std.testing.expectEqual(false, w.vt.?.on_input.?(&w, &gap));

    const bev: Event = .{ .kind = k_ra8_widget_ev_button };
    try std.testing.expectEqual(false, w.vt.?.on_input.?(&w, &bev));
}

fn bookGridGuardArms() !void {
    s_bg_open_calls = 0;
    var mp: MockPaint = .{ .glyph_w = 8, .glyph_h = 16 };
    var paint = makePaint(&mp, true);
    var g = makeGrid(&paint);
    var w: Widget = .{};
    _ = fw_widget_book_grid_init(&w, &g);
    w.rect = .{ .x = 0, .y = 0, .w = t_wide_w, .h = t_row_w };

    g.count = 0;
    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 1), mp.fill_calls);

    mp = .{ .glyph_w = 8, .glyph_h = 16 };
    g.count = 2;
    g.books = null;
    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 1), mp.fill_calls);

    mp = .{ .glyph_w = 8, .glyph_h = 16 };
    g.books = &k_books;
    paint.draw_text = null;
    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 0), mp.text_calls);

    const t: Event = .{ .kind = k_ra8_widget_ev_touch, .x = 150, .y = 60 };
    g.count = 0;
    try std.testing.expectEqual(false, w.vt.?.on_input.?(&w, &t));
    g.count = 2;
    g.on_open = null;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &t));
    try std.testing.expectEqual(@as(u16, 1), g.selected);
    try std.testing.expectEqual(@as(u32, 0), s_bg_open_calls);

    mp = .{};
    g.paint = null;
    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 0), mp.fill_calls);
    w.ctx = null;
    w.vt.?.render.?(&w);
    try std.testing.expectEqual(false, w.vt.?.on_input.?(&w, &t));
}

test "fw_widget_book_grid: render + input + init guards" {
    try bookGridGuardArms();

    var any: BookGrid = .{};
    var ww: Widget = .{};
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_widget_book_grid_init(null, &any));
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_widget_book_grid_init(&ww, null));
    try std.testing.expectEqual(k_ra8_ok, fw_widget_book_grid_init(&ww, &any));
    try std.testing.expect(ww.vt == fw_widget_book_grid_vtable());
}

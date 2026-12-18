// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the `fw_widget` reflow-view leaf
//! (`test_ra8_widget_reflow_view.c` port).

const std = @import("std");
const fw_core = @import("fw_core");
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

const ReflowOps = extern struct {
    user: ?*anyopaque = null,
    render_page: ?*const fn (user: ?*anyopaque, page: u16, body: *const Rect) callconv(.c) void = null,
    follow_link: ?*const fn (user: ?*anyopaque, page: u16, x: i32, y: i32, out_page: *u16) callconv(.c) bool = null,
    open_figure: ?*const fn (user: ?*anyopaque, page: u16, x: i32, y: i32) callconv(.c) bool = null,
};

const ReflowView = extern struct {
    paint: ?*const Paint = null,
    ops: ?*const ReflowOps = null,
    bg: u32 = 0,
    page: u16 = 0,
    page_count: u16 = 0,
    margin_x: i16 = 0,
    margin_y: i16 = 0,
};

extern fn fw_widget_reflow_view_init(w: ?*Widget, view: ?*ReflowView) callconv(.c) u16;
extern fn fw_widget_reflow_view_vtable() callconv(.c) *const Vtable;

const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
const k_ra8_widget_refresh_none: u8 = 0;
const k_ra8_widget_refresh_quality: u8 = 2;
const k_ra8_widget_ev_touch: u8 = 0;
const k_ra8_widget_ev_button: u8 = 1;

const k_t_view_w: i16 = 200;
const k_t_view_h: i16 = 300;
const k_t_margin_x: i16 = 24;
const k_t_page_count: u16 = 12;
const k_t_link_dest: u16 = 5;
const k_t_link_dest_far: u16 = 99;
const k_t_argb_bg: u32 = 0x00FFFFFF;

const MockRv = struct {
    render_calls: u32 = 0,
    link_calls: u32 = 0,
    figure_calls: u32 = 0,
    last_page: u16 = 0,
    last_body: Rect = std.mem.zeroes(Rect),
    link_return: bool = false,
    link_dest: u16 = 0,
    figure_return: bool = false,
};

fn mockRvRender(user: ?*anyopaque, page: u16, body: *const Rect) callconv(.c) void {
    const m: *MockRv = @ptrCast(@alignCast(user.?));
    m.render_calls += 1;
    m.last_page = page;
    m.last_body = body.*;
}

fn mockRvFollow(user: ?*anyopaque, page: u16, x: i32, y: i32, out_page: *u16) callconv(.c) bool {
    _ = page;
    _ = x;
    _ = y;
    const m: *MockRv = @ptrCast(@alignCast(user.?));
    m.link_calls += 1;
    out_page.* = m.link_dest;
    return m.link_return;
}

fn mockRvFigure(user: ?*anyopaque, page: u16, x: i32, y: i32) callconv(.c) bool {
    _ = page;
    _ = x;
    _ = y;
    const m: *MockRv = @ptrCast(@alignCast(user.?));
    m.figure_calls += 1;
    return m.figure_return;
}

var s_rv_fill_calls: u32 = 0;

fn rvFill(u: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
    _ = u;
    _ = x;
    _ = y;
    _ = w;
    _ = h;
    _ = color;
    s_rv_fill_calls += 1;
}

fn rvInitGuardView(
    w: *Widget,
    rv: *ReflowView,
    ops: ?*const ReflowOps,
) void {
    rv.* = std.mem.zeroes(ReflowView);
    rv.paint = null;
    rv.ops = ops orelse null;
    rv.page = 0;
    rv.page_count = 3;
    w.* = std.mem.zeroes(Widget);
    _ = fw_widget_reflow_view_init(w, rv);
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };
}

test "fw_widget_reflow_view: clear + paint page" {
    s_rv_fill_calls = 0;
    var m: MockRv = .{};
    var paint = std.mem.zeroes(Paint);
    paint.user = null;
    paint.fill_rect = rvFill;
    var ops = std.mem.zeroes(ReflowOps);
    ops.user = &m;
    ops.render_page = mockRvRender;
    ops.follow_link = mockRvFollow;

    var rv = std.mem.zeroes(ReflowView);
    rv.paint = &paint;
    rv.ops = &ops;
    rv.bg = k_t_argb_bg;
    rv.page = 2;
    rv.page_count = k_t_page_count;
    rv.margin_x = k_t_margin_x;
    rv.margin_y = 8;

    var w = std.mem.zeroes(Widget);
    try std.testing.expectEqual(k_ra8_ok, fw_widget_reflow_view_init(&w, &rv));
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };

    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 1), s_rv_fill_calls);
    try std.testing.expectEqual(@as(u32, 1), m.render_calls);
    try std.testing.expectEqual(@as(u16, 2), m.last_page);
    try std.testing.expectEqual(@as(i32, 24), m.last_body.x);
    try std.testing.expectEqual(@as(i32, 8), m.last_body.y);
    try std.testing.expectEqual(@as(i32, 152), m.last_body.w);
    try std.testing.expectEqual(@as(i32, 284), m.last_body.h);
}

test "fw_widget_reflow_view: page-turn clamping" {
    var m: MockRv = .{ .link_return = false };
    var ops = std.mem.zeroes(ReflowOps);
    ops.user = &m;
    ops.render_page = mockRvRender;
    ops.follow_link = mockRvFollow;

    var rv = std.mem.zeroes(ReflowView);
    rv.ops = &ops;
    rv.page = 1;
    rv.page_count = 3;

    var w = std.mem.zeroes(Widget);
    _ = fw_widget_reflow_view_init(&w, &rv);
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };

    var fwd = std.mem.zeroes(Event);
    fwd.kind = k_ra8_widget_ev_touch;
    fwd.x = 150;
    fwd.y = 50;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &fwd));
    try std.testing.expectEqual(@as(u16, 2), rv.page);
    try std.testing.expectEqual(k_ra8_widget_refresh_quality, w.refresh);

    w.refresh = k_ra8_widget_refresh_none;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &fwd));
    try std.testing.expectEqual(@as(u16, 2), rv.page);
    try std.testing.expectEqual(k_ra8_widget_refresh_none, w.refresh);

    var back = std.mem.zeroes(Event);
    back.kind = k_ra8_widget_ev_touch;
    back.x = 50;
    back.y = 50;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &back));
    try std.testing.expectEqual(@as(u16, 1), rv.page);
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &back));
    try std.testing.expectEqual(@as(u16, 0), rv.page);

    w.refresh = k_ra8_widget_refresh_none;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &back));
    try std.testing.expectEqual(@as(u16, 0), rv.page);
    try std.testing.expectEqual(k_ra8_widget_refresh_none, w.refresh);
}

test "fw_widget_reflow_view: link follow + clamp" {
    var m: MockRv = .{ .link_return = true, .link_dest = k_t_link_dest };
    var ops = std.mem.zeroes(ReflowOps);
    ops.user = &m;
    ops.render_page = mockRvRender;
    ops.follow_link = mockRvFollow;

    var rv = std.mem.zeroes(ReflowView);
    rv.ops = &ops;
    rv.page = 0;
    rv.page_count = k_t_page_count;

    var w = std.mem.zeroes(Widget);
    _ = fw_widget_reflow_view_init(&w, &rv);
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };

    var tap = std.mem.zeroes(Event);
    tap.kind = k_ra8_widget_ev_touch;
    tap.x = 100;
    tap.y = 50;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &tap));
    try std.testing.expectEqual(@as(u16, 5), rv.page);
    try std.testing.expectEqual(@as(u32, 1), m.link_calls);

    m.link_dest = k_t_link_dest_far;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &tap));
    try std.testing.expectEqual(@as(u16, 11), rv.page);

    rv.page_count = 0;
    m.link_dest = 3;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &tap));
    try std.testing.expectEqual(@as(u16, 0), rv.page);

    rv.page_count = 3;
    rv.page = 0;
    m.link_return = false;
    var right = std.mem.zeroes(Event);
    right.kind = k_ra8_widget_ev_touch;
    right.x = 150;
    right.y = 50;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u16, 1), rv.page);
}

test "fw_widget_reflow_view: render guards" {
    s_rv_fill_calls = 0;
    var m: MockRv = .{};
    var no_render = std.mem.zeroes(ReflowOps);
    no_render.user = &m;
    no_render.render_page = null;
    no_render.follow_link = mockRvFollow;

    var rv = std.mem.zeroes(ReflowView);
    var w = std.mem.zeroes(Widget);
    rvInitGuardView(&w, &rv, &no_render);
    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 0), s_rv_fill_calls);
    try std.testing.expectEqual(@as(u32, 0), m.render_calls);

    rv.ops = null;
    w.vt.?.render.?(&w);
    try std.testing.expectEqual(@as(u32, 0), m.render_calls);

    w.ctx = null;
    w.vt.?.render.?(&w);
}

test "fw_widget_reflow_view: input guards" {
    var m: MockRv = .{};
    var rv = std.mem.zeroes(ReflowView);
    var w = std.mem.zeroes(Widget);
    rvInitGuardView(&w, &rv, null);

    var right = std.mem.zeroes(Event);
    right.kind = k_ra8_widget_ev_touch;
    right.x = 150;
    right.y = 50;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u16, 1), rv.page);

    var no_link = std.mem.zeroes(ReflowOps);
    no_link.user = &m;
    no_link.render_page = mockRvRender;
    no_link.follow_link = null;
    rv.ops = &no_link;
    rv.page = 0;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u16, 1), rv.page);
    rv.ops = null;

    var bev = std.mem.zeroes(Event);
    bev.kind = k_ra8_widget_ev_button;
    try std.testing.expectEqual(false, w.vt.?.on_input.?(&w, &bev));

    w.ctx = null;
    try std.testing.expectEqual(false, w.vt.?.on_input.?(&w, &right));
}

test "fw_widget_reflow_view: init guards" {
    var any = std.mem.zeroes(ReflowView);
    var ww = std.mem.zeroes(Widget);
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_widget_reflow_view_init(null, &any));
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_widget_reflow_view_init(&ww, null));
    try std.testing.expectEqual(k_ra8_ok, fw_widget_reflow_view_init(&ww, &any));
    try std.testing.expect(ww.vt == fw_widget_reflow_view_vtable());
    try std.testing.expect(ww.visible);
}

test "fw_widget_reflow_view: figure hit + link priority" {
    var m: MockRv = .{ .link_return = false, .figure_return = true };
    var ops = std.mem.zeroes(ReflowOps);
    ops.user = &m;
    ops.render_page = mockRvRender;
    ops.follow_link = mockRvFollow;
    ops.open_figure = mockRvFigure;

    var rv = std.mem.zeroes(ReflowView);
    rv.ops = &ops;
    rv.page = 2;
    rv.page_count = k_t_page_count;

    var w = std.mem.zeroes(Widget);
    _ = fw_widget_reflow_view_init(&w, &rv);
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };

    var right = std.mem.zeroes(Event);
    right.kind = k_ra8_widget_ev_touch;
    right.x = 150;
    right.y = 50;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u32, 1), m.link_calls);
    try std.testing.expectEqual(@as(u32, 1), m.figure_calls);
    try std.testing.expectEqual(@as(u16, 2), rv.page);

    m.link_return = true;
    m.link_dest = 5;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u32, 1), m.figure_calls);
    try std.testing.expectEqual(@as(u16, 5), rv.page);

    m.link_return = false;
    m.figure_return = false;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u32, 2), m.figure_calls);
    try std.testing.expectEqual(@as(u16, 6), rv.page);

    ops.open_figure = null;
    try std.testing.expectEqual(true, w.vt.?.on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u32, 2), m.figure_calls);
    try std.testing.expectEqual(@as(u16, 7), rv.page);
}

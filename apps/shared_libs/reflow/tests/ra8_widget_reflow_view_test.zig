// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the `ra8_widget` reflow-view leaf
//! (`test_ra8_widget_reflow_view.c` port).

const std = @import("std");
const c = @import("c");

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
    last_body: c.ra8_ui_rect_t = std.mem.zeroes(c.ra8_ui_rect_t),
    link_return: bool = false,
    link_dest: u16 = 0,
    figure_return: bool = false,
};

fn mockRvRender(user: ?*anyopaque, page: u16, body: [*c]const c.ra8_ui_rect_t) callconv(.c) void {
    const m: *MockRv = @ptrCast(@alignCast(user.?));
    m.render_calls += 1;
    m.last_page = page;
    m.last_body = body[0];
}

fn mockRvFollow(user: ?*anyopaque, page: u16, x: i32, y: i32, out_page: [*c]u16) callconv(.c) bool {
    _ = page;
    _ = x;
    _ = y;
    const m: *MockRv = @ptrCast(@alignCast(user.?));
    m.link_calls += 1;
    out_page[0] = m.link_dest;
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
    w: *c.ra8_widget_t,
    rv: *c.ra8_widget_reflow_view_t,
    ops: ?*const c.ra8_widget_reflow_ops_t,
) void {
    rv.* = std.mem.zeroes(c.ra8_widget_reflow_view_t);
    rv.paint = null;
    rv.ops = ops orelse null;
    rv.page = 0;
    rv.page_count = 3;
    w.* = std.mem.zeroes(c.ra8_widget_t);
    _ = c.ra8_widget_reflow_view_init(w, rv);
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };
}

test "ra8_widget_reflow_view: clear + paint page" {
    s_rv_fill_calls = 0;
    var m: MockRv = .{};
    var paint = std.mem.zeroes(c.ra8_widget_paint_t);
    paint.user = null;
    paint.fill_rect = rvFill;
    var ops = std.mem.zeroes(c.ra8_widget_reflow_ops_t);
    ops.user = &m;
    ops.render_page = mockRvRender;
    ops.follow_link = mockRvFollow;

    var rv = std.mem.zeroes(c.ra8_widget_reflow_view_t);
    rv.paint = &paint;
    rv.ops = &ops;
    rv.bg = k_t_argb_bg;
    rv.page = 2;
    rv.page_count = k_t_page_count;
    rv.margin_x = k_t_margin_x;
    rv.margin_y = 8;

    var w = std.mem.zeroes(c.ra8_widget_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_widget_reflow_view_init(&w, &rv));
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };

    w.vt[0].render.?(&w);
    try std.testing.expectEqual(@as(u32, 1), s_rv_fill_calls);
    try std.testing.expectEqual(@as(u32, 1), m.render_calls);
    try std.testing.expectEqual(@as(u16, 2), m.last_page);
    try std.testing.expectEqual(@as(i32, 24), m.last_body.x);
    try std.testing.expectEqual(@as(i32, 8), m.last_body.y);
    try std.testing.expectEqual(@as(i32, 152), m.last_body.w);
    try std.testing.expectEqual(@as(i32, 284), m.last_body.h);
}

test "ra8_widget_reflow_view: page-turn clamping" {
    var m: MockRv = .{ .link_return = false };
    var ops = std.mem.zeroes(c.ra8_widget_reflow_ops_t);
    ops.user = &m;
    ops.render_page = mockRvRender;
    ops.follow_link = mockRvFollow;

    var rv = std.mem.zeroes(c.ra8_widget_reflow_view_t);
    rv.ops = &ops;
    rv.page = 1;
    rv.page_count = 3;

    var w = std.mem.zeroes(c.ra8_widget_t);
    _ = c.ra8_widget_reflow_view_init(&w, &rv);
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };

    var fwd = std.mem.zeroes(c.ra8_widget_event_t);
    fwd.kind = c.k_ra8_widget_ev_touch;
    fwd.x = 150;
    fwd.y = 50;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &fwd));
    try std.testing.expectEqual(@as(u16, 2), rv.page);
    try std.testing.expectEqual(c.k_ra8_widget_refresh_quality, w.refresh);

    w.refresh = c.k_ra8_widget_refresh_none;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &fwd));
    try std.testing.expectEqual(@as(u16, 2), rv.page);
    try std.testing.expectEqual(c.k_ra8_widget_refresh_none, w.refresh);

    var back = std.mem.zeroes(c.ra8_widget_event_t);
    back.kind = c.k_ra8_widget_ev_touch;
    back.x = 50;
    back.y = 50;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &back));
    try std.testing.expectEqual(@as(u16, 1), rv.page);
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &back));
    try std.testing.expectEqual(@as(u16, 0), rv.page);

    w.refresh = c.k_ra8_widget_refresh_none;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &back));
    try std.testing.expectEqual(@as(u16, 0), rv.page);
    try std.testing.expectEqual(c.k_ra8_widget_refresh_none, w.refresh);
}

test "ra8_widget_reflow_view: link follow + clamp" {
    var m: MockRv = .{ .link_return = true, .link_dest = k_t_link_dest };
    var ops = std.mem.zeroes(c.ra8_widget_reflow_ops_t);
    ops.user = &m;
    ops.render_page = mockRvRender;
    ops.follow_link = mockRvFollow;

    var rv = std.mem.zeroes(c.ra8_widget_reflow_view_t);
    rv.ops = &ops;
    rv.page = 0;
    rv.page_count = k_t_page_count;

    var w = std.mem.zeroes(c.ra8_widget_t);
    _ = c.ra8_widget_reflow_view_init(&w, &rv);
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };

    var tap = std.mem.zeroes(c.ra8_widget_event_t);
    tap.kind = c.k_ra8_widget_ev_touch;
    tap.x = 100;
    tap.y = 50;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &tap));
    try std.testing.expectEqual(@as(u16, 5), rv.page);
    try std.testing.expectEqual(@as(u32, 1), m.link_calls);

    m.link_dest = k_t_link_dest_far;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &tap));
    try std.testing.expectEqual(@as(u16, 11), rv.page);

    rv.page_count = 0;
    m.link_dest = 3;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &tap));
    try std.testing.expectEqual(@as(u16, 0), rv.page);

    rv.page_count = 3;
    rv.page = 0;
    m.link_return = false;
    var right = std.mem.zeroes(c.ra8_widget_event_t);
    right.kind = c.k_ra8_widget_ev_touch;
    right.x = 150;
    right.y = 50;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u16, 1), rv.page);
}

test "ra8_widget_reflow_view: render guards" {
    s_rv_fill_calls = 0;
    var m: MockRv = .{};
    var no_render = std.mem.zeroes(c.ra8_widget_reflow_ops_t);
    no_render.user = &m;
    no_render.render_page = null;
    no_render.follow_link = mockRvFollow;

    var rv = std.mem.zeroes(c.ra8_widget_reflow_view_t);
    var w = std.mem.zeroes(c.ra8_widget_t);
    rvInitGuardView(&w, &rv, &no_render);
    w.vt[0].render.?(&w);
    try std.testing.expectEqual(@as(u32, 0), s_rv_fill_calls);
    try std.testing.expectEqual(@as(u32, 0), m.render_calls);

    rv.ops = null;
    w.vt[0].render.?(&w);
    try std.testing.expectEqual(@as(u32, 0), m.render_calls);

    w.ctx = null;
    w.vt[0].render.?(&w);
}

test "ra8_widget_reflow_view: input guards" {
    var m: MockRv = .{};
    var rv = std.mem.zeroes(c.ra8_widget_reflow_view_t);
    var w = std.mem.zeroes(c.ra8_widget_t);
    rvInitGuardView(&w, &rv, null);

    var right = std.mem.zeroes(c.ra8_widget_event_t);
    right.kind = c.k_ra8_widget_ev_touch;
    right.x = 150;
    right.y = 50;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u16, 1), rv.page);

    var no_link = std.mem.zeroes(c.ra8_widget_reflow_ops_t);
    no_link.user = &m;
    no_link.render_page = mockRvRender;
    no_link.follow_link = null;
    rv.ops = &no_link;
    rv.page = 0;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u16, 1), rv.page);
    rv.ops = null;

    var bev = std.mem.zeroes(c.ra8_widget_event_t);
    bev.kind = c.k_ra8_widget_ev_button;
    try std.testing.expectEqual(false, w.vt[0].on_input.?(&w, &bev));

    w.ctx = null;
    try std.testing.expectEqual(false, w.vt[0].on_input.?(&w, &right));
}

test "ra8_widget_reflow_view: init guards" {
    var any = std.mem.zeroes(c.ra8_widget_reflow_view_t);
    var ww = std.mem.zeroes(c.ra8_widget_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_widget_reflow_view_init(null, &any));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_widget_reflow_view_init(&ww, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_widget_reflow_view_init(&ww, &any));
    try std.testing.expect(ww.vt == c.ra8_widget_reflow_view_vtable());
    try std.testing.expect(ww.visible);
}

test "ra8_widget_reflow_view: figure hit + link priority" {
    var m: MockRv = .{ .link_return = false, .figure_return = true };
    var ops = std.mem.zeroes(c.ra8_widget_reflow_ops_t);
    ops.user = &m;
    ops.render_page = mockRvRender;
    ops.follow_link = mockRvFollow;
    ops.open_figure = mockRvFigure;

    var rv = std.mem.zeroes(c.ra8_widget_reflow_view_t);
    rv.ops = &ops;
    rv.page = 2;
    rv.page_count = k_t_page_count;

    var w = std.mem.zeroes(c.ra8_widget_t);
    _ = c.ra8_widget_reflow_view_init(&w, &rv);
    w.rect = .{ .x = 0, .y = 0, .w = k_t_view_w, .h = k_t_view_h };

    var right = std.mem.zeroes(c.ra8_widget_event_t);
    right.kind = c.k_ra8_widget_ev_touch;
    right.x = 150;
    right.y = 50;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u32, 1), m.link_calls);
    try std.testing.expectEqual(@as(u32, 1), m.figure_calls);
    try std.testing.expectEqual(@as(u16, 2), rv.page);

    m.link_return = true;
    m.link_dest = 5;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u32, 1), m.figure_calls);
    try std.testing.expectEqual(@as(u16, 5), rv.page);

    m.link_return = false;
    m.figure_return = false;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u32, 2), m.figure_calls);
    try std.testing.expectEqual(@as(u16, 6), rv.page);

    ops.open_figure = null;
    try std.testing.expectEqual(true, w.vt[0].on_input.?(&w, &right));
    try std.testing.expectEqual(@as(u32, 2), m.figure_calls);
    try std.testing.expectEqual(@as(u16, 7), rv.page);
}

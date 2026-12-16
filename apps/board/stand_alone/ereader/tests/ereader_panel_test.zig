// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_ereader_panel.c`.

const std = @import("std");
const c = @import("ereader_test_abi.zig");
const er = @import("er_types");
const panel_mod = @import("er_panel");

const k_t_panel_w: u16 = 320;
const k_t_panel_h: u16 = 180;
const k_t_clean_every: u16 = 3;

const MockBackendCtx = struct {
    fb: c.display_fb_t = std.mem.zeroes(c.display_fb_t),
    caps: c.display_caps_t = std.mem.zeroes(c.display_caps_t),
    flushes: [16]c.display_refresh_hint_t = @splat(0),
    last_rect: c.display_rect_t = std.mem.zeroes(c.display_rect_t),
    flush_count: u32 = 0,
    clear_count: u32 = 0,
    deinit_called: bool = false,
    fail_init: bool = false,
};

var s_test_fb: [@as(usize, k_t_panel_w) * @as(usize, k_t_panel_h)]u16 = @splat(0);
var s_mock_ctx: MockBackendCtx = .{};

fn mockInit(cfg_opt: ?*const c.display_cfg_t, out_ctx_opt: ?*?*anyopaque) callconv(.c) c.ra8_err_t {
    const cfg_ptr = cfg_opt orelse return c.k_ra8_err_null_ptr;
    const out_ctx = out_ctx_opt orelse return c.k_ra8_err_null_ptr;
    if (s_mock_ctx.fail_init) {
        return c.k_ra8_err_hw_init_failed;
    }
    s_mock_ctx.caps = .{
        .width_px = cfg_ptr.width_px,
        .height_px = cfg_ptr.height_px,
        .pixfmt = cfg_ptr.pixfmt,
        .stride_bytes = @as(u32, cfg_ptr.width_px) * 2,
        .refresh_latency_us_typ = 0,
        .supports_partial_update = true,
        .continuous_refresh = false,
    };
    s_mock_ctx.fb = .{
        .pixels = cfg_ptr.framebuffer,
        .width_px = cfg_ptr.width_px,
        .height_px = cfg_ptr.height_px,
        .stride_bytes = @as(u32, cfg_ptr.width_px) * 2,
        .pixfmt = cfg_ptr.pixfmt,
    };
    out_ctx.* = &s_mock_ctx;
    return c.k_ra8_ok;
}

fn mockDeinit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const m: *MockBackendCtx = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    m.deinit_called = true;
    return c.k_ra8_ok;
}

fn mockGetCaps(ctx: ?*const anyopaque, out_opt: ?*c.display_caps_t) callconv(.c) c.ra8_err_t {
    const m: *const MockBackendCtx = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    const out = out_opt orelse return c.k_ra8_err_null_ptr;
    out.* = m.caps;
    return c.k_ra8_ok;
}

fn mockGetFramebuffer(ctx: ?*anyopaque, out_opt: ?*c.display_fb_t) callconv(.c) c.ra8_err_t {
    const m: *MockBackendCtx = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    const out = out_opt orelse return c.k_ra8_err_null_ptr;
    out.* = m.fb;
    return c.k_ra8_ok;
}

fn mockFlush(ctx: ?*anyopaque, rect: c.display_rect_t, hint: c.display_refresh_hint_t) callconv(.c) c.ra8_err_t {
    const m: *MockBackendCtx = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    if (m.flush_count < m.flushes.len) {
        m.flushes[m.flush_count] = hint;
    }
    m.last_rect = rect;
    m.flush_count += 1;
    return c.k_ra8_ok;
}

fn mockClear(ctx: ?*anyopaque, _: u32) callconv(.c) c.ra8_err_t {
    const m: *MockBackendCtx = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    m.clear_count += 1;
    return c.k_ra8_ok;
}

const k_mock_iface: c.display_backend_iface_t = .{
    .init = mockInit,
    .deinit = mockDeinit,
    .get_caps = mockGetCaps,
    .get_framebuffer = mockGetFramebuffer,
    .flush = mockFlush,
    .clear = mockClear,
};

fn resetMock() void {
    s_test_fb = @splat(0);
    s_mock_ctx = .{};
}

fn makeValidCfg() c.display_cfg_t {
    return .{
        .iface = &k_mock_iface,
        .framebuffer = &s_test_fb,
        .framebuffer_bytes = @intCast(@sizeOf(@TypeOf(s_test_fb))),
        .width_px = k_t_panel_w,
        .height_px = k_t_panel_h,
        .pixfmt = c.k_display_pixfmt_rgb565,
        .panel_timing = null,
    };
}

fn fbChecksum() u32 {
    var h: u32 = 2166136261;
    for (s_test_fb) |px| {
        h = (h ^ @as(u32, px)) *% 16777619;
    }
    return h;
}

test "er_panel: init + display_bind_gfx + initial render" {
    resetMock();
    var panel: er.er_panel_state_t = .{};
    const cfg = makeValidCfg();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        panel_mod.er_panel_init(&panel, @ptrCast(&cfg), er.k_er_refresh_fast_clean, k_t_clean_every),
    );
    try std.testing.expect(panel.initialized);
    try std.testing.expectEqual(er.k_er_refresh_fast_clean, panel.mode);

    const before = fbChecksum();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        panel_mod.er_panel_render_frame(&panel, er.k_display_event_open, "RA8D2 E-Reader", "Display PAL test"),
    );
    const after = fbChecksum();
    try std.testing.expect(after != before);
    try std.testing.expectEqual(@as(u32, 1), s_mock_ctx.flush_count);
    try std.testing.expectEqual(c.k_display_refresh_init, s_mock_ctx.flushes[0]);
    try std.testing.expectEqual(k_t_panel_w, s_mock_ctx.last_rect.w);
    try std.testing.expectEqual(k_t_panel_h, s_mock_ctx.last_rect.h);
    try std.testing.expectEqual(@as(u32, 1), panel.frame_count);

    try std.testing.expectEqual(c.k_ra8_ok, panel_mod.er_panel_deinit(&panel));
    try std.testing.expect(s_mock_ctx.deinit_called);
    try std.testing.expect(!panel.initialized);
}

test "er_panel: selectable full vs fast refresh mode switching" {
    resetMock();
    var panel: er.er_panel_state_t = .{};
    const cfg = makeValidCfg();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        panel_mod.er_panel_init(&panel, @ptrCast(&cfg), er.k_er_refresh_fast, k_t_clean_every),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        panel_mod.er_panel_render_frame(&panel, er.k_display_event_turn, "Title", "Fast 1"),
    );
    try std.testing.expectEqual(@as(u8, c.k_display_refresh_fast), @backingInt(panel.last_hint));

    // Cycle fast -> full: every subsequent turn emits quality (full) refresh.
    try std.testing.expectEqual(c.k_ra8_ok, panel_mod.er_panel_cycle_refresh_mode(&panel));
    try std.testing.expectEqual(er.k_er_refresh_full, panel.mode);
    const fast_crc = fbChecksum();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        panel_mod.er_panel_render_frame(&panel, er.k_display_event_turn, "Title", "Full mode"),
    );
    try std.testing.expectEqual(@as(u8, c.k_display_refresh_quality), @backingInt(panel.last_hint));
    try std.testing.expect(fbChecksum() != fast_crc);

    // Cycle full -> fast+clean: emits clean_every cadence (fast, fast, periodic quality).
    try std.testing.expectEqual(c.k_ra8_ok, panel_mod.er_panel_cycle_refresh_mode(&panel));
    try std.testing.expectEqual(er.k_er_refresh_fast_clean, panel.mode);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        panel_mod.er_panel_render_frame(&panel, er.k_display_event_turn, "Title", "Turn 1"),
    );
    try std.testing.expectEqual(@as(u8, c.k_display_refresh_fast), @backingInt(panel.last_hint));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        panel_mod.er_panel_render_frame(&panel, er.k_display_event_turn, "Title", "Turn 2"),
    );
    try std.testing.expectEqual(@as(u8, c.k_display_refresh_fast), @backingInt(panel.last_hint));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        panel_mod.er_panel_render_frame(&panel, er.k_display_event_turn, "Title", "Turn 3"),
    );
    try std.testing.expectEqual(@as(u8, c.k_display_refresh_quality), @backingInt(panel.last_hint));

    // Cycle fast+clean -> fast wraps cleanly back to fast.
    try std.testing.expectEqual(c.k_ra8_ok, panel_mod.er_panel_cycle_refresh_mode(&panel));
    try std.testing.expectEqual(er.k_er_refresh_fast, panel.mode);

    try std.testing.expectEqual(c.k_ra8_ok, panel_mod.er_panel_deinit(&panel));
}

test "er_panel: negative error guards and state safety" {
    resetMock();
    var panel: er.er_panel_state_t = .{};
    const cfg = makeValidCfg();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        panel_mod.er_panel_init(null, @ptrCast(&cfg), er.k_er_refresh_fast, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        panel_mod.er_panel_init(&panel, null, er.k_er_refresh_fast, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        panel_mod.er_panel_init(&panel, @ptrCast(&cfg), @as(er.er_refresh_mode_t, @fromBackingInt(@intCast(er.k_er_refresh_mode_count))), 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        panel_mod.er_panel_set_refresh_mode(&panel, er.k_er_refresh_full, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        panel_mod.er_panel_render_frame(&panel, er.k_display_event_turn, "A", "B"),
    );

    s_mock_ctx.fail_init = true;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_init_failed,
        panel_mod.er_panel_init(&panel, @ptrCast(&cfg), er.k_er_refresh_fast, 0),
    );
    try std.testing.expect(!panel.initialized);
    s_mock_ctx.fail_init = false;

    try std.testing.expectEqual(c.k_ra8_ok, panel_mod.er_panel_init(&panel, @ptrCast(&cfg), er.k_er_refresh_fast, 0));
    try std.testing.expectEqual(c.k_ra8_err_busy, panel_mod.er_panel_init(&panel, @ptrCast(&cfg), er.k_er_refresh_full, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        panel_mod.er_panel_set_refresh_mode(&panel, @as(er.er_refresh_mode_t, @fromBackingInt(99)), 0),
    );
    try std.testing.expectEqual(er.k_er_refresh_fast, panel.mode);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        panel_mod.er_panel_render_frame(&panel, er.k_display_event_turn, null, "B"),
    );

    try std.testing.expectEqual(c.k_ra8_ok, panel_mod.er_panel_deinit(&panel));
}

//! App registry, screen dispatch, and display flush helpers for ereader_ui.

const abi = @import("ui_abi.zig");
const state = @import("ui_state.zig");
const screens = @import("ereader_ui_screens.zig");
const kbd = @import("ereader_ui_kbd.zig");
const fig_zoom = @import("ereader_ui_figure_zoom.zig");

pub var s_policy: abi.DisplayPolicy = .{};

var s_app_library: abi.Ra8App = .{};
var s_app_reader: abi.Ra8App = .{};
var s_app_keyboard: abi.Ra8App = .{};
var s_app_slots: [4]?*abi.Ra8App = .{ null, null, null, null };
var s_app_reg: abi.Ra8AppRegistry = .{};

const k_er_nag_vt: abi.Ra8WidgetVtable = .{ .render = kbd.nagRender };

fn appRender(a: *const abi.Ra8App) callconv(.c) void {
    if (a.id == abi.k_er_screen_reading) {
        screens.renderReading();
    } else if (a.id == abi.k_er_screen_keyboard) {
        kbd.renderKeyboard();
    } else {
        screens.renderLibrary();
    }
}

const k_er_app_vt: abi.Ra8AppVtable = .{ .render = appRender };

pub fn appsInit() void {
    s_app_library = .{
        .vt = &k_er_app_vt,
        .id = abi.k_er_screen_library,
        .name = "Library",
        .removable = false,
    };
    s_app_reader = .{
        .vt = &k_er_app_vt,
        .id = abi.k_er_screen_reading,
        .name = "Reader",
        .removable = false,
    };
    s_app_keyboard = .{
        .vt = &k_er_app_vt,
        .id = abi.k_er_screen_keyboard,
        .name = "Search",
        .removable = false,
    };
    _ = abi.ra8_app_registry_init(&s_app_reg, &s_app_slots, s_app_slots.len);
    _ = abi.ra8_app_register(&s_app_reg, &s_app_library);
    _ = abi.ra8_app_register(&s_app_reg, &s_app_reader);
    _ = abi.ra8_app_register(&s_app_reg, &s_app_keyboard);
}

pub fn renderCurrent() void {
    if (fig_zoom.active()) {
        fig_zoom.render();
    } else {
        var top: u16 = abi.k_er_screen_library;
        _ = abi.ra8_ui_nav_top(&state.s_nav, &top);
        _ = abi.ra8_app_launch(&s_app_reg, top);
        _ = abi.ra8_app_render(&s_app_reg);
    }
    if (state.s_batt_nag != abi.k_ra8_batt_nag_none) {
        var nag: abi.Ra8Widget = .{ .vt = &k_er_nag_vt, .visible = true, .dirty = true };
        _ = abi.ra8_widget_render_dirty(@ptrCast(&nag), 1);
    }
}

pub fn renderNagRegion() void {
    const nx = abi.k_er_nag_margin;
    const ny = abi.k_er_nag_top;
    const nw: i32 = @as(i32, state.s_fb.width_px) - (2 * abi.k_er_nag_margin);
    const nh = abi.k_er_nag_h;
    if (abi.ra8_gfx_set_clip(nx, ny, nw, nh) != abi.k_ra8_ok) {
        renderCurrent();
        return;
    }
    if (fig_zoom.active()) {
        fig_zoom.render();
    } else {
        var top: u16 = abi.k_er_screen_library;
        _ = abi.ra8_ui_nav_top(&state.s_nav, &top);
        _ = abi.ra8_app_launch(&s_app_reg, top);
        _ = abi.ra8_app_render(&s_app_reg);
    }
    if (state.s_batt_nag != abi.k_ra8_batt_nag_none) {
        var nag: abi.Ra8Widget = .{ .vt = &k_er_nag_vt, .visible = true, .dirty = true };
        _ = abi.ra8_widget_render_dirty(@ptrCast(&nag), 1);
    }
    _ = abi.ra8_gfx_reset_clip();
}

pub fn flushRect(x: i32, y: i32, w: i32, h: i32, hint: u8) void {
    const cx: i32 = if (x < 0) 0 else x;
    const cy: i32 = if (y < 0) 0 else y;
    if (w <= 0 or h <= 0 or cx >= state.s_fb.width_px or cy >= state.s_fb.height_px) return;
    const max_w = @as(i32, state.s_fb.width_px) - cx;
    const max_h = @as(i32, state.s_fb.height_px) - cy;
    const rect: abi.DisplayRect = .{
        .x = @intCast(cx),
        .y = @intCast(cy),
        .w = @intCast(if (w > max_w) max_w else w),
        .h = @intCast(if (h > max_h) max_h else h),
    };
    const d = state.s_display orelse return;
    _ = abi.display_flush(d, rect, hint);
    state.g_er_last_hint = hint;
    state.g_er_cur_page = state.s_reading_page;
}

pub fn flushEvent(event: u8) void {
    var dec: abi.DisplayPolicyDecision = .{};
    if (abi.display_policy_decide(&s_policy, event, &dec) != abi.k_ra8_ok) {
        dec.hint = abi.k_display_refresh_quality;
    }
    var rect: abi.DisplayRect = .{};
    const d = state.s_display orelse return;
    if (abi.display_policy_full_rect(state.s_fb.width_px, state.s_fb.height_px, &rect) != abi.k_ra8_ok) {
        rect = abi.display_full_rect(d);
    }
    _ = abi.display_flush(d, rect, dec.hint);
    state.g_er_last_hint = dec.hint;
    state.g_er_cur_page = state.s_reading_page;
}

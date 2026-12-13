//! Touch, switch, battery polling, and figure-zoom interaction for ereader_ui.

const abi = @import("ui_abi.zig");
const state = @import("ui_state.zig");
const pageturn = @import("er_pageturn.zig");
const screens = @import("ereader_ui_screens.zig");
const fig_zoom = @import("ereader_ui_figure_zoom.zig");
const chrome = @import("ui_chrome.zig");

var s_fg: abi.Ra8Fuelgauge = .{};
var s_fg_ready: bool = false;
var s_was_touching: bool = false;
var s_was_sw1: bool = false;
var s_was_sw2: bool = false;
var s_batt_skip: u32 = 0;

fn figRenderAndPresent() void {
    const p = fig_zoom.popupPtr();
    if (abi.zoom_popup_render(p) != abi.k_ra8_ok) return;
    var plan: abi.ZoomPresent = .{};
    if (abi.zoom_popup_present(p, &plan) != abi.k_ra8_ok or !plan.present) return;
    const hint = if (plan.refresh == abi.k_zoom_refresh_fast) abi.k_display_refresh_fast else abi.k_display_refresh_quality;
    chrome.flushRect(plan.rect.x, plan.rect.y, plan.rect.w, plan.rect.h, hint);
}

fn figureZoomTap(x: i32, y: i32) void {
    var act: u8 = abi.k_zoom_popup_act_none;
    if (abi.zoom_popup_tap(fig_zoom.popupPtr(), x, y, abi.ra8_time_ms(), &act) != abi.k_ra8_ok) return;
    fig_zoom.syncTelemetry();
    if (act == abi.k_zoom_popup_act_redrawn) {
        figRenderAndPresent();
    } else if (act == abi.k_zoom_popup_act_closed) {
        chrome.renderCurrent();
        chrome.flushEvent(abi.k_display_event_chapter);
    }
}

pub fn figureZoomTick() void {
    const p = fig_zoom.popupPtr();
    if (!abi.zoom_popup_active(p)) return;
    if (abi.zoom_popup_tick(p, abi.ra8_time_ms())) {
        figRenderAndPresent();
    }
}

fn nagHit(x: i32, y: i32) bool {
    const bx = abi.k_er_nag_margin;
    const bw: i32 = @as(i32, state.s_fb.width_px) - (2 * abi.k_er_nag_margin);
    return x >= bx and x < (bx + bw) and y >= abi.k_er_nag_top and y < (abi.k_er_nag_top + abi.k_er_nag_h);
}

fn handleReadingTap(x: i32, y: i32) bool {
    const back: abi.Ra8UiRect = .{ .x = 0, .y = 0, .w = abi.k_er_back_w, .h = abi.k_er_statusbar_h };
    if (abi.ra8_ui_rect_contains(&back, x, y)) {
        if (state.s_loc_back_count > 0) {
            state.s_loc_back_count -= 1;
            const loc = state.s_loc_back[state.s_loc_back_count];
            state.s_chapter_idx = loc.chapter;
            state.s_reading_page = loc.page;
            return true;
        }
        var prev: u16 = 0;
        return abi.ra8_ui_nav_pop(&state.s_nav, &prev) == abi.k_ra8_ok;
    }
    if (screens.readingLinkTap(x, y)) return true;
    if (fig_zoom.readingFigureTap(x, y)) return true;
    return screens.applyPageturn(pageturn.tapToDir(x, state.s_fb.width_px));
}

fn handleKeyboardTap(x: i32, y: i32) bool {
    var action: u16 = abi.k_er_act_none;
    var hit = false;
    _ = abi.ra8_ui_hit_test(&state.s_targets, state.s_target_count, x, y, &action, &hit);
    if (!hit or action < abi.k_er_act_key_base) return false;
    const idx: u8 = @intCast(action - abi.k_er_act_key_base);
    _ = abi.ra8_kbd_apply(&state.s_query, &state.s_kb, idx);
    if (state.s_query.committed) {
        var prev: u16 = abi.k_er_screen_library;
        return abi.ra8_ui_nav_pop(&state.s_nav, &prev) == abi.k_ra8_ok;
    }
    return true;
}

fn handleTap(x: i32, y: i32) bool {
    state.s_pending_event = abi.k_display_event_chapter;
    state.s_nag_region_only = false;
    if (state.s_batt_nag != abi.k_ra8_batt_nag_none and nagHit(x, y)) {
        state.s_batt_nag = abi.k_ra8_batt_nag_none;
        state.s_nag_region_only = true;
        return true;
    }
    var top: u16 = abi.k_er_screen_library;
    _ = abi.ra8_ui_nav_top(&state.s_nav, &top);
    if (top == abi.k_er_screen_reading) return handleReadingTap(x, y);
    if (top == abi.k_er_screen_keyboard) return handleKeyboardTap(x, y);

    var action: u16 = abi.k_er_act_none;
    var hit = false;
    _ = abi.ra8_ui_hit_test(&state.s_targets, state.s_target_count, x, y, &action, &hit);
    if (hit and action == abi.k_er_act_open_book) {
        state.s_reading_page = 0;
        state.s_chapter_idx = 0;
        state.s_loc_back_count = 0;
        state.s_pending_event = abi.k_display_event_open;
        return abi.ra8_ui_nav_push(&state.s_nav, abi.k_er_screen_reading) == abi.k_ra8_ok;
    }
    if (hit and action == abi.k_er_act_search) {
        _ = abi.ra8_kbd_text_init(&state.s_query);
        return abi.ra8_ui_nav_push(&state.s_nav, abi.k_er_screen_keyboard) == abi.k_ra8_ok;
    }
    return false;
}

pub fn pollTouch() void {
    var pt: abi.Ra8TouchPoint = .{};
    var got: u8 = 0;
    if (abi.ra8_touch_read(@ptrCast(&pt), abi.k_er_touch_max_points, &got) != abi.k_ra8_ok) return;
    const touching = got > 0;
    if (touching and !s_was_touching) {
        if (fig_zoom.active()) {
            figureZoomTap(pt.x, pt.y);
        } else if (handleTap(pt.x, pt.y)) {
            if (fig_zoom.active()) {
                figRenderAndPresent();
            } else if (state.s_nag_region_only) {
                chrome.renderNagRegion();
                chrome.flushEvent(state.s_pending_event);
            } else {
                chrome.renderCurrent();
                chrome.flushEvent(state.s_pending_event);
            }
        }
    }
    s_was_touching = touching;
}

fn swPressed(pin: u16) bool {
    var level: u8 = abi.k_ra8_level_high;
    const pins = abi.ra8_pin_interface_default();
    const read_fn = pins.read orelse return false;
    if (read_fn(pins.ctx, pin, &level) != abi.k_ra8_ok) return false;
    return level == abi.k_ra8_level_low;
}

pub fn pollButtons() void {
    var sw1_pin: u16 = abi.k_ra8_pin_none;
    var sw2_pin: u16 = abi.k_ra8_pin_none;
    _ = abi.ra8_board_sw_pin(abi.k_ra8_board_sw1, &sw1_pin);
    _ = abi.ra8_board_sw_pin(abi.k_ra8_board_sw2, &sw2_pin);
    const sw1 = swPressed(sw1_pin);
    const sw2 = swPressed(sw2_pin);
    const fresh1 = sw1 and !s_was_sw1;
    const fresh2 = sw2 and !s_was_sw2;
    s_was_sw1 = sw1;
    s_was_sw2 = sw2;
    var top: u16 = abi.k_er_screen_library;
    _ = abi.ra8_ui_nav_top(&state.s_nav, &top);
    if (top != abi.k_er_screen_reading or fig_zoom.active() or !(fresh1 or fresh2)) return;
    if (screens.applyPageturn(pageturn.buttonsToDir(fresh1, fresh2))) {
        chrome.renderCurrent();
        chrome.flushEvent(state.s_pending_event);
    }
}

fn readBattery(soc: *u8, charging: *bool) bool {
    if (!s_fg_ready) {
        var bus: abi.Ra8IoI2cBus = .{};
        var ops: abi.Ra8I2cBusOps = .{};
        if (abi.ra8_io_i2c_bus_bind_i3c_compat(&bus, abi.k_er_touch_channel) != abi.k_ra8_ok or
            abi.ra8_io_i2c_bus_as_ops(&bus, &ops) != abi.k_ra8_ok)
        {
            return false;
        }
        const cfg: abi.Ra8FuelgaugeCfg = .{ .bus = ops, .target_7b = abi.k_ra8_fuelgauge_default_addr_7b };
        if (abi.ra8_fuelgauge_open(&s_fg, &cfg) != abi.k_ra8_ok) return false;
        s_fg_ready = true;
    }
    var st: abi.Ra8FuelgaugeState = .{};
    if (abi.ra8_fuelgauge_read(&s_fg, &st) != abi.k_ra8_ok) return false;
    soc.* = st.soc_pct;
    charging.* = st.charging;
    return true;
}

pub fn pollBattery() void {
    if (s_batt_skip != 0) {
        s_batt_skip -= 1;
        return;
    }
    s_batt_skip = abi.k_er_batt_every - 1;
    var soc: u8 = 0;
    var chg = false;
    if (!readBattery(&soc, &chg)) return;
    state.s_batt_soc = soc;
    var nag: u8 = abi.k_ra8_batt_nag_none;
    if (abi.ra8_batt_update(&state.s_batt_mon, soc, chg, &nag) != abi.k_ra8_ok) return;
    const prev = state.s_batt_nag;
    const recover = abi.k_ra8_batt_low_pct + abi.k_ra8_batt_rearm_margin;
    if (nag != abi.k_ra8_batt_nag_none) {
        state.s_batt_nag = nag;
    } else if (state.s_batt_nag != abi.k_ra8_batt_nag_none and (chg or soc > recover)) {
        state.s_batt_nag = abi.k_ra8_batt_nag_none;
    }
    if (state.s_batt_nag != prev) {
        chrome.renderNagRegion();
        chrome.flushEvent(abi.k_display_event_chapter);
    }
}

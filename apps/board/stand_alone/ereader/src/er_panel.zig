//! E-reader Non-Secure panel bring-up, gfx binding, and refresh mode selection.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const t = @import("er_types");

const k_er_color_paper: u32 = 0x00F6_F3EA;
const k_er_color_ink: u32 = 0x001A_1D21;
const k_er_color_header: u32 = 0x002B_3038;
const k_er_color_badge: u32 = 0x00EA_E4D5;
const k_er_color_muted: u32 = 0x005A_626D;
const k_er_color_rule: u32 = 0x00C8_C2B4;

const k_er_header_h: i32 = 52;
const k_er_margin_x: i32 = 28;
const k_er_title_y: i32 = 18;
const k_er_badge_pad_x: i32 = 14;
const k_er_badge_w: i32 = 240;
const k_er_badge_h: i32 = 32;
const k_er_badge_y: i32 = 10;
const k_er_body_y: i32 = 84;
const k_er_line_step_y: i32 = 28;
const k_er_footer_inset: i32 = 36;
const k_er_min_dim_px: i32 = 120;
const k_er_footer_gap: i32 = 8;

extern const ra8_gfx_font_8x16: t.ra8_gfx_font_t;

extern fn display_init(cfg: *const t.display_cfg_t, out_handle: *?*t.display_handle_t) callconv(.c) t.ra8_err_t;
extern fn display_pal_bind_glcdc(out: *?*t.display_handle_t, fb: *const t.display_fb_cfg_t, timing: *const t.ra8_glcdc_timing_t) callconv(.c) t.ra8_err_t;
extern fn display_deinit(d: ?*const t.display_handle_t) callconv(.c) t.ra8_err_t;
extern fn display_get_framebuffer(d: ?*const t.display_handle_t, out: *t.display_fb_t) callconv(.c) t.ra8_err_t;
extern fn display_flush(d: ?*const t.display_handle_t, rect: t.display_rect_t, hint: t.display_refresh_hint_t) callconv(.c) t.ra8_err_t;
extern fn display_get_caps(d: ?*const t.display_handle_t, out: *t.display_caps_t) callconv(.c) t.ra8_err_t;

extern fn display_policy_init(p: *t.display_policy_t, kind: t.display_policy_kind_t, clean_every: u16) callconv(.c) t.ra8_err_t;
extern fn display_policy_decide(p: *t.display_policy_t, event: t.display_turn_event_t, out: *t.display_policy_decision_t) callconv(.c) t.ra8_err_t;

const GfxSurface = extern struct {
    pixels: ?*anyopaque,
    w: u16,
    h: u16,
    stride_bytes: u32,
    fmt: t.ra8_gfx_format_t,
};

extern fn ra8_gfx_init_surface(s: *const GfxSurface) callconv(.c) t.ra8_err_t;
extern fn ra8_gfx_deinit() callconv(.c) t.ra8_err_t;
extern fn ra8_gfx_clear(color: u32) callconv(.c) t.ra8_err_t;
extern fn ra8_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) t.ra8_err_t;
extern fn ra8_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) callconv(.c) t.ra8_err_t;
extern fn ra8_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const t.ra8_gfx_font_t, fg_color: u32, bg_color: u32) callconv(.c) t.ra8_err_t;

fn displayBindGfx(fb: *const t.display_fb_t) t.ra8_err_t {
    const gfx_fmt: t.ra8_gfx_format_t = switch (fb.pixfmt) {
        .rgb565 => .rgb565,
        .rgb888 => .rgb888,
        .grey4, .grey1 => return t.k_ra8_err_not_supported,
    };
    const surface: GfxSurface = .{
        .pixels = fb.pixels,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return ra8_gfx_init_surface(&surface);
}

fn displayFullRect(d: ?*const t.display_handle_t) t.display_rect_t {
    var caps: t.display_caps_t = .{};
    if (d == null) return .{};
    if (display_get_caps(d, &caps) != t.k_ra8_ok) return .{};
    return .{ .x = 0, .y = 0, .w = caps.width_px, .h = caps.height_px };
}

fn modeToPolicy(mode: t.er_refresh_mode_t) ?t.display_policy_kind_t {
    return switch (mode) {
        .fast => .fast_only,
        .full => .quality,
        .fast_clean => .fast_clean,
        _ => null,
    };
}

fn effectiveCleanEvery(clean_every: u16) u16 {
    if (clean_every == 0) return t.k_display_policy_clean_every_default;
    if (clean_every > t.k_display_policy_clean_every_max) return t.k_display_policy_clean_every_max;
    return clean_every;
}

fn finishPanelInit(state: *t.er_panel_state_t, initial_mode: t.er_refresh_mode_t, clean_every: u16) t.ra8_err_t {
    if (state.display == null) return t.k_ra8_err_null_ptr;
    const kind = modeToPolicy(initial_mode) orelse {
        _ = display_deinit(state.display);
        state.display = null;
        return t.k_ra8_err_invalid_arg;
    };

    var err = display_get_framebuffer(state.display, &state.fb);
    if (err != t.k_ra8_ok) {
        _ = display_deinit(state.display);
        state.display = null;
        return err;
    }
    err = displayBindGfx(&state.fb);
    if (err != t.k_ra8_ok) {
        _ = display_deinit(state.display);
        state.display = null;
        return err;
    }

    const effective_clean = effectiveCleanEvery(clean_every);
    err = display_policy_init(&state.policy, kind, effective_clean);
    if (err != t.k_ra8_ok) {
        _ = ra8_gfx_deinit();
        _ = display_deinit(state.display);
        state.display = null;
        return err;
    }

    state.mode = initial_mode;
    state.clean_every = effective_clean;
    state.last_hint = .init;
    state.last_rect = displayFullRect(state.display);
    state.frame_count = 0;
    state.initialized = true;
    return t.k_ra8_ok;
}

pub export fn er_panel_init(
    state_opt: ?*t.er_panel_state_t,
    cfg_opt: ?*const t.display_cfg_t,
    initial_mode: t.er_refresh_mode_t,
    clean_every: u16,
) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return t.k_ra8_err_null_ptr;
    if (modeToPolicy(initial_mode) == null) return t.k_ra8_err_invalid_arg;
    if (state.initialized) return t.k_ra8_err_busy;

    state.* = .{};
    const err = display_init(cfg, &state.display);
    if (err != t.k_ra8_ok) return err;
    return finishPanelInit(state, initial_mode, clean_every);
}

pub export fn er_panel_init_glcdc(
    state_opt: ?*t.er_panel_state_t,
    fb_cfg_opt: ?*const t.display_fb_cfg_t,
    timing_opt: ?*const t.ra8_glcdc_timing_t,
    initial_mode: t.er_refresh_mode_t,
    clean_every: u16,
) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    const fb_cfg = fb_cfg_opt orelse return t.k_ra8_err_null_ptr;
    const timing = timing_opt orelse return t.k_ra8_err_null_ptr;
    if (modeToPolicy(initial_mode) == null) return t.k_ra8_err_invalid_arg;
    if (state.initialized) return t.k_ra8_err_busy;

    state.* = .{};
    const err = display_pal_bind_glcdc(&state.display, fb_cfg, timing);
    if (err != t.k_ra8_ok) return err;
    return finishPanelInit(state, initial_mode, clean_every);
}

pub export fn er_panel_deinit(state_opt: ?*t.er_panel_state_t) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    if (!state.initialized) return t.k_ra8_err_not_initialized;
    _ = ra8_gfx_deinit();
    const err = display_deinit(state.display);
    state.* = .{};
    return err;
}

pub export fn er_panel_set_refresh_mode(
    state_opt: ?*t.er_panel_state_t,
    mode: t.er_refresh_mode_t,
    clean_every: u16,
) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    if (!state.initialized) return t.k_ra8_err_not_initialized;
    const kind = modeToPolicy(mode) orelse return t.k_ra8_err_invalid_arg;

    const next_clean = if (clean_every == 0) state.clean_every else effectiveCleanEvery(clean_every);
    const err = display_policy_init(&state.policy, kind, next_clean);
    if (err != t.k_ra8_ok) return err;
    state.mode = mode;
    state.clean_every = next_clean;
    return t.k_ra8_ok;
}

pub export fn er_panel_next_refresh_mode(current: t.er_refresh_mode_t) callconv(.c) t.er_refresh_mode_t {
    return switch (current) {
        .fast => .full,
        .full => .fast_clean,
        .fast_clean => .fast,
        _ => .full,
    };
}

pub export fn er_panel_cycle_refresh_mode(state_opt: ?*t.er_panel_state_t) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    if (!state.initialized) return t.k_ra8_err_not_initialized;
    return er_panel_set_refresh_mode(state, er_panel_next_refresh_mode(state.mode), 0);
}

pub export fn er_panel_refresh_mode_label(mode: t.er_refresh_mode_t) callconv(.c) [*:0]const u8 {
    return switch (mode) {
        .fast => "MODE: FAST",
        .full => "MODE: FULL",
        .fast_clean => "MODE: FAST+CLEAN",
        _ => "MODE: UNKNOWN",
    };
}

pub export fn er_panel_render_frame(
    state_opt: ?*t.er_panel_state_t,
    event: t.display_turn_event_t,
    title_opt: ?[*:0]const u8,
    body_opt: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    const title = title_opt orelse return t.k_ra8_err_null_ptr;
    const body = body_opt orelse return t.k_ra8_err_null_ptr;
    if (!state.initialized or state.display == null) return t.k_ra8_err_not_initialized;
    if (@as(i32, state.fb.width_px) < k_er_min_dim_px or @as(i32, state.fb.height_px) < k_er_min_dim_px) {
        return t.k_ra8_err_invalid_arg;
    }

    var dec: t.display_policy_decision_t = .{};
    var err = display_policy_decide(&state.policy, event, &dec);
    if (err != t.k_ra8_ok) return err;

    const w: i32 = state.fb.width_px;
    const h: i32 = state.fb.height_px;

    err = ra8_gfx_clear(k_er_color_paper);
    if (err != t.k_ra8_ok) return err;
    err = ra8_gfx_rect(0, 0, w, k_er_header_h, k_er_color_header, true);
    if (err != t.k_ra8_ok) return err;
    err = ra8_gfx_text_out(k_er_margin_x, k_er_title_y, title, &ra8_gfx_font_8x16, k_er_color_paper, k_er_color_header);
    if (err != t.k_ra8_ok) return err;

    const badge_x = w - k_er_margin_x - k_er_badge_w;
    err = ra8_gfx_rect(badge_x, k_er_badge_y, k_er_badge_w, k_er_badge_h, k_er_color_badge, true);
    if (err != t.k_ra8_ok) return err;
    err = ra8_gfx_text_out(badge_x + k_er_badge_pad_x, k_er_title_y, er_panel_refresh_mode_label(state.mode), &ra8_gfx_font_8x16, k_er_color_ink, k_er_color_badge);
    if (err != t.k_ra8_ok) return err;

    const hint_label: [*:0]const u8 = switch (dec.hint) {
        .init => "HINT: INIT (FULL WAVEFORM)",
        .quality => "HINT: FULL QUALITY",
        .fast => "HINT: FAST PARTIAL",
    };
    err = ra8_gfx_text_out(k_er_margin_x, k_er_body_y, body, &ra8_gfx_font_8x16, k_er_color_ink, k_er_color_paper);
    if (err != t.k_ra8_ok) return err;
    err = ra8_gfx_text_out(k_er_margin_x, k_er_body_y + k_er_line_step_y, hint_label, &ra8_gfx_font_8x16, k_er_color_muted, k_er_color_paper);
    if (err != t.k_ra8_ok) return err;

    const rule_y = h - k_er_footer_inset;
    err = ra8_gfx_line(k_er_margin_x, rule_y, w - k_er_margin_x, rule_y, k_er_color_rule);
    if (err != t.k_ra8_ok) return err;
    err = ra8_gfx_text_out(
        k_er_margin_x,
        rule_y + k_er_footer_gap,
        "SW1: page turn   SW2: switch FULL/FAST mode",
        &ra8_gfx_font_8x16,
        k_er_color_muted,
        k_er_color_paper,
    );
    if (err != t.k_ra8_ok) return err;

    const flush_rect = displayFullRect(state.display);
    err = display_flush(state.display, flush_rect, dec.hint);
    if (err != t.k_ra8_ok) return err;
    state.last_hint = dec.hint;
    state.last_rect = flush_rect;
    state.frame_count +%= 1;
    return t.k_ra8_ok;
}

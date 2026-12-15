//! Shared C-ABI types, error codes, and constants for `apps/board/stand_alone/ereader`.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

pub const ra8_err_t = u16;

pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_fail: ra8_err_t = 0x0101;
pub const k_ra8_err_no_mem: ra8_err_t = 0x0102;
pub const k_ra8_err_invalid_arg: ra8_err_t = 0x0103;
pub const k_ra8_err_invalid_state: ra8_err_t = 0x0104;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x0105;
pub const k_ra8_err_not_found: ra8_err_t = 0x0106;
pub const k_ra8_err_not_supported: ra8_err_t = 0x0107;
pub const k_ra8_err_timeout: ra8_err_t = 0x0108;
pub const k_ra8_err_busy: ra8_err_t = 0x0109;
pub const k_ra8_err_not_initialized: ra8_err_t = 0x010F;
pub const k_ra8_err_out_of_range: ra8_err_t = 0x0208;
pub const k_ra8_err_hw_init_failed: ra8_err_t = 0x0201;
pub const k_ra8_err_hw_timeout: ra8_err_t = 0x0203;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x0504;

pub const display_pixfmt_t = enum(u8) {
    rgb565 = 0,
    rgb888 = 1,
    grey4 = 2,
    grey1 = 3,
};

pub const display_refresh_hint_t = enum(u8) {
    fast = 0,
    quality = 1,
    init = 2,
};

pub const display_policy_kind_t = enum(u8) {
    fast_only = 0,
    quality = 1,
    fast_clean = 2,
};

pub const display_turn_event_t = enum(u8) {
    open = 0,
    turn = 1,
    chapter = 2,
};

pub const k_display_policy_clean_every_default: u16 = 8;
pub const k_display_policy_clean_every_max: u16 = 256;

pub const display_caps_t = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = .rgb565,
    stride_bytes: u32 = 0,
    refresh_latency_us_typ: u32 = 0,
    supports_partial_update: bool = false,
    continuous_refresh: bool = false,
};

pub const display_fb_t = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: display_pixfmt_t = .rgb565,
};

pub const display_rect_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

pub const display_cfg_t = opaque {};
pub const display_handle_t = opaque {};

pub const display_fb_cfg_t = extern struct {
    pixels: ?*anyopaque = null,
    bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = .rgb565,
};

pub const display_policy_t = extern struct {
    kind: u8 = 0,
    clean_every: u16 = 0,
    turns_since_clean: u16 = 0,
};

pub const display_policy_decision_t = extern struct {
    hint: display_refresh_hint_t = .fast,
    full_update: bool = false,
};

pub const er_refresh_mode_t = enum(u8) {
    fast = 0,
    full = 1,
    fast_clean = 2,
    _,
};

pub const k_er_refresh_mode_count: u8 = 3;

pub const er_panel_state_t = extern struct {
    display: ?*display_handle_t = null,
    fb: display_fb_t = .{},
    policy: display_policy_t = .{},
    mode: er_refresh_mode_t = .fast,
    last_hint: display_refresh_hint_t = .fast,
    last_rect: display_rect_t = .{},
    frame_count: u32 = 0,
    clean_every: u16 = 0,
    initialized: bool = false,
};

pub const ra8_gfx_format_t = enum(u8) {
    rgb565 = 2,
    rgb888 = 3,
    argb8888 = 4,
};

pub const ra8_gfx_font_t = opaque {};

pub const ra8_gfx_accel_t = extern struct {
    fill_rect: ?*const fn (?*anyopaque, i32, i32, u16, u16, u32) callconv(.c) ra8_err_t = null,
    blit_gray8: ?*const fn (?*anyopaque, ?[*]const u8, u16, u16, i32, i32, i32, i32, i32, i32) callconv(.c) ra8_err_t = null,
    blit: ?*const fn (?*anyopaque, ?*const anyopaque, u16, u16, ra8_gfx_format_t, i32, i32, i32, i32, i32, i32) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_glcdc_timing_t = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const k_er_lp_mailbox_paddr: usize = 0x2218_0000;
pub const k_er_lp_mailbox_ns_addr: usize = 0x3218_0000;
pub const k_er_lp_cpu1_mram_base: usize = 0x020C_0000;
pub const k_er_lp_cpu1_stack_top: usize = 0x221A_0000;
pub const k_er_lp_mailbox_magic: u32 = 0x3844_4C50;
pub const k_er_lp_m33_ready_sig: u32 = 0x4D33_3331;

pub const er_lp_mbox_status_t = enum(u32) {
    booting = 0,
    holding = 1,
    turning = 2,
    disabled = 3,
};

pub const er_lp_wake_reason_t = enum(u32) {
    none = 0,
    next_page = 1,
    toggle = 2,
    auto_test = 3,
    _,
};

pub const er_lp_state_t = enum(u8) {
    uninit = 0,
    active = 1,
    holding = 2,
    disabled = 3,
};

pub const er_lp_input_action_t = enum(u8) {
    none = 0,
    sw2_short = 1,
    toggled = 2,
    enter_hold = 3,
};

pub const er_lp_mailbox_t = extern struct {
    magic: u32 = 0,
    m33_sig: u32 = 0,
    status: u32 = 0,
    fb_base: u32 = 0,
    fb_crc: u32 = 0,
    held_page: u32 = 0,
    turn_req: u32 = 0,
    turn_ack: u32 = 0,
    wake_reason: u32 = 0,
    m33_heartbeat: u32 = 0,
    m33_loops: u32 = 0,
    auto_turn_polls: u32 = 0,
};

pub const er_lp_ops_t = extern struct {
    start_m33: ?*const fn (usize, usize) callconv(.c) ra8_err_t = null,
    park_m85: ?*const fn (u32, *u32) callconv(.c) ra8_err_t = null,
    notify_cpu1: ?*const fn () callconv(.c) ra8_err_t = null,
    before_park: ?*const fn () callconv(.c) void = null,
    after_wake: ?*const fn () callconv(.c) void = null,
};

pub const er_lp_config_t = extern struct {
    mailbox: ?*volatile er_lp_mailbox_t = null,
    ops: er_lp_ops_t = .{},
    idle_threshold_ms: u32 = 0,
    sw2_toggle_hold_ms: u32 = 0,
    max_park_iters: u32 = 0,
    auto_turn_polls: u32 = 0,
    initial_fb_base: u32 = 0,
    start_enabled: bool = false,
};

pub const er_lp_ctx_t = extern struct {
    mailbox: ?*volatile er_lp_mailbox_t = null,
    ops: er_lp_ops_t = .{},
    idle_threshold_ms: u32 = 0,
    sw2_toggle_hold_ms: u32 = 0,
    max_park_iters: u32 = 0,
    idle_ms: u32 = 0,
    sw2_hold_ms: u32 = 0,
    handoff_count: u32 = 0,
    last_wake: er_lp_wake_reason_t = .none,
    state: er_lp_state_t = .uninit,
    enabled: bool = false,
    prev_sw2_down: bool = false,
    sw2_toggle_latched: bool = false,
    handoff_requested: bool = false,
};

pub const ra8_drw_writeformat_t = enum(u8) {
    a8 = 0,
    rgb565 = 1,
    argb8888 = 2,
    argb4444 = 3,
};

pub const ra8_drw_px_bpp_t = enum(u8) {
    gray8 = 1,
    rgb565 = 2,
    rgb888 = 3,
    rgba8888 = 4,
};

pub const k_ra8_drw_max_width_px: u16 = 1024;
pub const k_ra8_drw_max_height_px: u16 = 1024;

pub const ra8_drw_config_t = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: ra8_drw_writeformat_t = .rgb565,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

pub const ra8_drw_rect_t = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const ra8_drw_mve_rect_conv_t = extern struct {
    src: ?[*]const u8 = null,
    dst: ?[*]u16 = null,
    src_stride_px: u16 = 0,
    dst_stride_px: u16 = 0,
    src_x: u16 = 0,
    src_y: u16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    src_bpp: u8 = 0,
};

pub const er_render_drw_ops_t = extern struct {
    init: ?*const fn (*const ra8_drw_config_t, u16) callconv(.c) ra8_err_t = null,
    fill_rect: ?*const fn (*const ra8_drw_rect_t) callconv(.c) ra8_err_t = null,
    deinit: ?*const fn () callconv(.c) ra8_err_t = null,
};

pub const er_render_accel_cfg_t = extern struct {
    fb_pixels: ?[*]u16 = null,
    fb_width_px: u16 = 0,
    fb_height_px: u16 = 0,
    fb_pitch_px: u16 = 0,
    ops: ?*const er_render_drw_ops_t = null,
};

pub const er_render_accel_stats_t = extern struct {
    drw_fills: u32 = 0,
    mve_blits: u32 = 0,
    mve_pixels: u32 = 0,
    sw_fallbacks: u32 = 0,
    drw_active: bool = false,
    mve_hw_enabled: bool = false,
};

pub const er_render_accel_t = extern struct {
    cfg: er_render_accel_cfg_t = .{},
    stats: er_render_accel_stats_t = .{},
    initialized: bool = false,
};

pub const k_display_pixfmt_rgb565: display_pixfmt_t = .rgb565;
pub const k_display_refresh_fast: display_refresh_hint_t = .fast;
pub const k_display_refresh_quality: display_refresh_hint_t = .quality;
pub const k_display_refresh_init: display_refresh_hint_t = .init;
pub const k_display_event_open: display_turn_event_t = .open;
pub const k_display_event_turn: display_turn_event_t = .turn;
pub const k_display_event_chapter: display_turn_event_t = .chapter;
pub const k_er_refresh_fast: er_refresh_mode_t = .fast;
pub const k_er_refresh_full: er_refresh_mode_t = .full;
pub const k_er_refresh_fast_clean: er_refresh_mode_t = .fast_clean;
pub const k_ra8_gfx_format_rgb565: ra8_gfx_format_t = .rgb565;
pub const k_ra8_gfx_format_rgb888: ra8_gfx_format_t = .rgb888;
pub const k_ra8_gfx_format_argb8888: ra8_gfx_format_t = .argb8888;
pub const k_er_lp_status_booting: er_lp_mbox_status_t = .booting;
pub const k_er_lp_status_holding: er_lp_mbox_status_t = .holding;
pub const k_er_lp_status_turning: er_lp_mbox_status_t = .turning;
pub const k_er_lp_status_disabled: er_lp_mbox_status_t = .disabled;
pub const k_er_lp_wake_none: er_lp_wake_reason_t = .none;
pub const k_er_lp_wake_next_page: er_lp_wake_reason_t = .next_page;
pub const k_er_lp_wake_toggle: er_lp_wake_reason_t = .toggle;
pub const k_er_lp_wake_auto_test: er_lp_wake_reason_t = .auto_test;
pub const k_er_lp_state_uninit: er_lp_state_t = .uninit;
pub const k_er_lp_state_active: er_lp_state_t = .active;
pub const k_er_lp_state_holding: er_lp_state_t = .holding;
pub const k_er_lp_state_disabled: er_lp_state_t = .disabled;
pub const k_er_lp_action_none: er_lp_input_action_t = .none;
pub const k_er_lp_action_sw2_short: er_lp_input_action_t = .sw2_short;
pub const k_er_lp_action_toggled: er_lp_input_action_t = .toggled;
pub const k_er_lp_action_enter_hold: er_lp_input_action_t = .enter_hold;

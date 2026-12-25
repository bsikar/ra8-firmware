//! Non-Secure panel, backlight, touch, storage, reflow, zoom, and low-power reader subsystem.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const std = @import("std");
const lp_opts = @import("lp_options");
const t = @import("er_types");
const guard = @import("er_nsc_guard");
const fig = @import("er_figure_fixture");

pub const k_panel_width_px: u16 = 1024;
pub const k_panel_height_px: u16 = 600;
const k_er_statusbar_h: u32 = 64;
const k_er_footer_h: u32 = 56;
const k_er_margin_x: u32 = 64;
const k_er_body_gap: u32 = 24;
const k_er_reflow_px: u16 = 22;
const k_er_zoom_strip_rows: usize = 16;
const k_er_zoom_scale_max: u8 = 4;
const k_er_fig_gray8_cap: usize = 512 * 1024;
const k_er_img_arena: usize = 2 * 1024 * 1024;
const k_er_reflow_ink: u32 = 0xFF10_1010;
const k_er_reflow_link: u32 = 0xFF2A_52BE;
const k_er_color_statusbar: u32 = 0x001A_2530;
const k_er_color_paper: u32 = 0x00FF_FFFF;
const k_er_color_rule: u32 = 0x00AA_AAAA;
const k_er_page_last: u32 = 0xFFFF_FFFF;
const k_display_backlight_default_dim_ms: u32 = 20000;
const k_display_backlight_default_off_ms: u32 = 30000;
const k_display_backlight_default_active_pct: u8 = 100;
const k_display_backlight_default_dimmed_pct: u8 = 30;
const k_ns_ui_frame_ticks: u32 = 16;

pub const k_er_dir_prev: i8 = -1;
pub const k_er_dir_none: i8 = 0;
pub const k_er_dir_next: i8 = 1;

pub const k_display_backlight_state_off: u32 = 2;

const s_ek_ra8d2_timing = t.ra8_glcdc_timing_t{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

pub export var g_ns_backlight_state: u32 = k_display_backlight_state_off;
pub export var g_ns_backlight_pct: u32 = 0;
pub export var g_ns_backlight_transitions: u32 = 0;
pub export var g_ns_backlight_init_err: t.ra8_err_t = t.k_ra8_ok;
pub export var g_ns_panel_ready: u32 = 0;
pub export var g_ns_panel_init_err: t.ra8_err_t = t.k_ra8_ok;
pub export var g_ns_refresh_mode: u32 = @backingInt(t.er_refresh_mode_t.fast_clean);
pub export var g_ns_refresh_hint: u32 = @backingInt(t.display_refresh_hint_t.init);
pub export var g_ns_frames_flushed: u32 = 0;
pub export var g_ns_fb_crc: u32 = 0;
pub export var g_ns_touch_ready: u32 = 0;
pub export var g_ns_touch_events: u32 = 0;
pub export var g_ns_sd_ready: u32 = 0;
pub export var g_ns_book_ready: u32 = 0;
pub export var g_ns_current_chapter: u32 = 0;
pub export var g_ns_current_page: u32 = 0;
pub export var g_ns_total_pages: u32 = 1;
pub export var g_ns_total_chapters: u32 = 2;
pub export var g_ns_page_turns: u32 = 0;
pub export var g_ns_fig_active: u32 = 0;
pub export var g_ns_fig_scale: u32 = 0;
pub export var g_ns_manga_active: u32 = 0;
pub export var g_ns_translate_active: u32 = 0;
pub export var g_ns_idle_handoff_requests: u32 = 0;
pub export var g_ns_lpm_standby_wakes: u32 = 0;

var s_framebuffer: [@as(usize, k_panel_height_px) * k_panel_width_px]u16 align(64) linksection(".sdram_data") = undefined;
var s_reflow_engine: [836512]u8 align(8) linksection(".sdram_data") = undefined;
var s_fig_gray8: [k_er_fig_gray8_cap]u8 linksection(".sdram_data") = undefined;
var s_zoom_row: [k_panel_width_px]u8 linksection(".sdram_data") = undefined;
var s_zoom_strip: [@as(usize, k_panel_width_px) * k_er_zoom_strip_rows]u8 linksection(".sdram_data") = undefined;
var s_zoom_packed: [(@as(usize, k_panel_width_px) * k_er_zoom_strip_rows) / 2]u8 linksection(".sdram_data") = undefined;
var s_img_arena_buf: [k_er_img_arena]u8 linksection(".sdram_data") = undefined;
var s_img_res_buf: [128 * 1024]u8 linksection(".sdram_data") = undefined;
var s_chapter_xhtml: [64 * 1024]u8 linksection(".sdram_data") = undefined;
var s_epub_io: [4]u8 align(4) linksection(".sdram_data") = undefined;
var s_epub_book: [233424]u8 align(4) linksection(".sdram_data") = undefined;

var s_ns_panel: t.er_panel_state_t = .{};
var s_ns_backlight: [24]u8 align(4) = @splat(0);
var s_ns_backlight_policy: [20]u8 align(4) = @splat(0);
var s_ns_backlight_caps: extern struct { min_pct: u8 = 0, max_pct: u8 = 0, supports_pwm: bool = false } = .{};
var s_ns_backlight_ready: bool = false;
var s_backlight_activity_pending: bool = false;

var s_sd_bd: [8]u8 align(4) = @splat(0);
var s_sd_be: [20]u8 align(4) = @splat(0);
var s_sd_mount: ?*anyopaque = null;
var s_book_loaded: bool = false;
var s_fig_mem: [16]u8 align(4) = @splat(0);
var s_fig_popup: [96]u8 align(4) = @splat(0);
var s_reflow_img_arena: extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
} = .{};
var s_reader_ready: bool = false;

const k_reflow_text_pool_off: usize = 82088;
const k_reflow_image_boxes_off: usize = 805064;

const reflow_image_box_t = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    src_off: u32,
    src_len: u32,
    reserved0: u32,
    reserved1: u32,
};

fn readReflowImageBox(engine_buf: []const u8, img_idx: u32) ?reflow_image_box_t {
    const box_size = @sizeOf(reflow_image_box_t);
    const rel = std.math.mul(usize, @as(usize, img_idx), box_size) catch return null;
    const off = std.math.add(usize, k_reflow_image_boxes_off, rel) catch return null;
    if (off > engine_buf.len or box_size > engine_buf.len - off) return null;
    var box: reflow_image_box_t = undefined;
    @memcpy(std.mem.asBytes(&box), engine_buf[off..][0..box_size]);
    return box;
}

fn readReflowImageHref(engine_buf: []const u8, box: reflow_image_box_t) ?[*:0]const u8 {
    const off = std.math.add(usize, k_reflow_text_pool_off, @as(usize, box.src_off)) catch return null;
    if (off >= engine_buf.len) return null;
    const avail = engine_buf.len - off;
    if (box.src_len >= avail) return null;
    if (engine_buf[off + box.src_len] != 0) return null;
    return @ptrCast(&engine_buf[off]);
}

const zoom_source_t = extern struct {
    read: ?*anyopaque = null,
    ctx: ?*anyopaque = null,
    width: u32 = 0,
    height: u32 = 0,
};

const zoom_scratch_t = extern struct {
    row: [*]u8,
    row_cap: u32,
    strip: [*]u8,
    strip_cap: u32,
    packed_buf: [*]u8,
    packed_cap: u32,
};

const zoom_popup_cfg_t = extern struct {
    src: zoom_source_t,
    scratch: zoom_scratch_t,
    fb_w: u16,
    fb_h: u16,
    bar_h: u16 = 0,
    close_w: u16 = 0,
    edge_band: u16 = 0,
    scale: u8,
    scale_max: u8,
    policy: u8,
    settle_ms: u16 = 0,
    focus_x: i32,
    focus_y: i32,
    tone: ?*const anyopaque = null,
};

const zoom_present_t = extern struct {
    rect: extern struct { x: i16 = 0, y: i16 = 0, w: i16 = 0, h: i16 = 0 } = .{},
    refresh: u8 = 0,
    present: bool = false,
};

const k_er_chapter1_xhtml =
    "<html><body><h1>Chapter I: Down the Rabbit-Hole</h1>" ++
    "<p>Alice was beginning to get very tired of sitting by her sister on the bank, " ++
    "and of having nothing to do: once or twice she had peeped into the book her sister was " ++
    "reading, but it had no pictures or conversations in it.</p>" ++
    "<img src=\"figure.png\"/>" ++
    "<p>So she was considering in her own mind whether the pleasure of making a daisy-chain " ++
    "would be worth the trouble of getting up and picking the daisies, when suddenly a White " ++
    "Rabbit with pink eyes ran close by her.</p></body></html>";

const k_er_chapter2_xhtml =
    "<html><body><h1>Chapter II: The Pool of Tears</h1>" ++
    "<p>'Curiouser and curiouser!' cried Alice (she was so much surprised, that for the moment " ++
    "she quite forgot how to speak good English); 'now I'm opening out like the largest " ++
    "telescope that ever was! Good-bye, feet!'</p>" ++
    "<p>And she went on rambling: 'Oh, my poor little feet, I wonder who will put on your shoes " ++
    "and stockings for you now, dears?'</p></body></html>";

const k_er_builtin_spine = [_][]const u8{ k_er_chapter1_xhtml, k_er_chapter2_xhtml };

extern const fw_gfx_font_8x16: t.fw_gfx_font_t;
extern const g_ra8_font_literata_latin1: u8;
extern const g_ra8_font_literata_latin1_len: c_uint;

extern fn fw_os_uptime_ms() callconv(.c) u32;
extern fn ra8_nsc_log_emit(tag: [*:0]const u8, msg: [*:0]const u8) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_sdramc_init() callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_backlight_get_caps(out_caps: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_backlight_init(initial_on: bool) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_backlight_set(on: bool) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_sw_init(sw_id: u8) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_sw_read(sw_id: u8, out_pressed: *bool) callconv(.c) t.ra8_err_t;
const ns_touch_open_cfg_t = extern struct { max_points: u8, irq_pin: u8 };
const ns_touch_pt_t = extern struct { x: u16 = 0, y: u16 = 0, track_id: u8 = 0, pressure: u8 = 0 };
const ns_backlight_cfg_t = extern struct {
    pwm: ?*const anyopaque = null,
    set_enable: ?*const fn (?*anyopaque, u8) callconv(.c) t.ra8_err_t = null,
    ctx: ?*anyopaque = null,
    pwm_period_ticks: u32 = 0,
    mode: u8 = 0,
    pwm_ch: u8 = 0,
    pwm_polarity: u8 = 0,
    reserved: u8 = 0,
};
const ns_backlight_policy_cfg_t = extern struct {
    dim_after_ms: u32,
    off_after_ms: u32,
    active_pct: u8,
    dimmed_pct: u8,
    supports_dim: u8,
    reserved: u8 = 0,
};
const ns_backlight_decision_t = extern struct { state: u8 = 0, target_pct: u8 = 0, changed: u8 = 0, on: u8 = 0 };
const ns_sdcard_cfg_t = extern struct { instance: u8, unused: u8 = 0 };

extern fn ra8_nsc_board_touch_open(cfg: *const ns_touch_open_cfg_t) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_touch_read(out_pts: *ns_touch_pt_t, max_cnt: u8, out_got: *u8) callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_lpm_standby_ms(period_ms: u32) callconv(.c) t.ra8_err_t;

extern fn er_panel_init_glcdc(state: *t.er_panel_state_t, fb_cfg: *const t.display_fb_cfg_t, timing: *const t.ra8_glcdc_timing_t, mode: t.er_refresh_mode_t, clean_every: u16) callconv(.c) t.ra8_err_t;
extern fn er_render_accel_ns_setup(fb: [*]u16, w: u16, h: u16) callconv(.c) void;
extern fn er_render_accel_ns_publish() callconv(.c) void;
extern fn er_lowpower_ns_setup(fb_base: u32) callconv(.c) void;
extern fn er_lowpower_ns_tick(sw1_down: bool, sw2_down: bool, dt_ms: u32, activity: bool, out_act: *t.er_lp_input_action_t) callconv(.c) void;
extern fn er_lowpower_ns_handle_hold(page: u32, fb_base: u32, fb_crc: u32, out_wake: *t.er_lp_wake_reason_t) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_ns_request_handoff() callconv(.c) t.ra8_err_t;
extern fn er_lowpower_ns_is_enabled() callconv(.c) bool;

extern fn display_backlight_init(dev: *anyopaque, cfg: *const ns_backlight_cfg_t) callconv(.c) t.ra8_err_t;
extern fn display_backlight_policy_init(pol: *anyopaque, cfg: *const ns_backlight_policy_cfg_t, now_ms: u32) callconv(.c) t.ra8_err_t;
extern fn display_backlight_set_brightness(dev: *anyopaque, pct: u8) callconv(.c) t.ra8_err_t;
extern fn display_backlight_policy_activity(pol: *anyopaque, now_ms: u32, dec: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn display_backlight_policy_step(pol: *anyopaque, now_ms: u32, dec: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn display_backlight_apply_decision(dev: *anyopaque, dec: *const anyopaque) callconv(.c) t.ra8_err_t;

extern fn display_policy_decide(p: *t.display_policy_t, event: t.display_turn_event_t, out: *t.display_policy_decision_t) callconv(.c) t.ra8_err_t;
extern fn display_flush(d: ?*const t.display_handle_t, r: t.display_rect_t, hint: t.display_refresh_hint_t) callconv(.c) t.ra8_err_t;
extern fn display_get_caps(d: ?*const t.display_handle_t, out: *t.display_caps_t) callconv(.c) t.ra8_err_t;
extern fn fw_gfx_clear(color: u32) callconv(.c) t.ra8_err_t;
extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) t.ra8_err_t;
extern fn fw_gfx_line(x0: i32, y0: i32, x1: i32, y1: i32, color: u32) callconv(.c) t.ra8_err_t;
extern fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const t.fw_gfx_font_t, fg: u32, bg: u32) callconv(.c) t.ra8_err_t;

extern fn reflow_init(w: u16, h: u16, font: *const u8, font_len: u32, px: u16, ink: u32, link: u32, engine: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn reflow_set_image_loader(engine: *anyopaque, loader: *const fn (?*anyopaque, ?[*:0]const u8, u32, *?[*]const u8, *usize) callconv(.c) t.ra8_err_t, ctx: ?*anyopaque, arena: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn reflow_layout_chapter(engine: *anyopaque, xhtml: [*]const u8, len: usize, out_pages: *u32) callconv(.c) t.ra8_err_t;
extern fn reflow_render_page_at(engine: *anyopaque, page: u32, x: i32, y: i32) callconv(.c) t.ra8_err_t;
extern fn reflow_hit_test_image(engine: *anyopaque, page: u32, tx: i32, ty: i32, out_idx: *u32) callconv(.c) t.ra8_err_t;

extern fn ra8_img_decode_gray8(arena: *anyopaque, bytes: [*]const u8, len: usize, dst: [*]u8, cap: usize, w: *u32, h: *u32) callconv(.c) t.ra8_err_t;
extern fn zoom_mem_src_init(out: *anyopaque, pixels: [*]const u8, w: u32, h: u32, stride: u32) callconv(.c) t.ra8_err_t;
extern fn zoom_mem_src_bind(src: *const anyopaque, out: *zoom_source_t) callconv(.c) t.ra8_err_t;
extern fn zoom_popup_open(p: *anyopaque, cfg: *const zoom_popup_cfg_t) callconv(.c) t.ra8_err_t;
extern fn zoom_popup_close(p: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn zoom_popup_active(p: *const anyopaque) callconv(.c) bool;
extern fn zoom_popup_tick(p: *anyopaque, now_ms: u32) callconv(.c) bool;
extern fn zoom_popup_tap(p: *anyopaque, x: i32, y: i32, now_ms: u32, act: *u8) callconv(.c) t.ra8_err_t;
extern fn zoom_popup_present(p: *anyopaque, out: *zoom_present_t) callconv(.c) t.ra8_err_t;
extern fn zoom_popup_render(p: *anyopaque) callconv(.c) t.ra8_err_t;

extern fn epub_open_streamed_fs(mount: ?*anyopaque, path: [*:0]const u8, io: *anyopaque, book: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn epub_get_chapter_count(book: *const anyopaque, out_count: *u16) callconv(.c) t.ra8_err_t;
extern fn epub_load_chapter(book: *anyopaque, idx: u16, buf: [*]u8, cap: usize, out_got: *usize) callconv(.c) t.ra8_err_t;
extern fn epub_get_resource(book: *anyopaque, href: [*:0]const u8, buf: [*]u8, cap: usize, out_got: *usize) callconv(.c) t.ra8_err_t;

extern fn ra8_board_sdhi_pins_init() callconv(.c) t.ra8_err_t;
extern fn ra8_sdcard_init(cfg: *const ns_sdcard_cfg_t) callconv(.c) t.ra8_err_t;
extern fn ra8_io_vfs_init() callconv(.c) t.ra8_err_t;
extern fn ra8_io_blockdev_sdhi_init(bd: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn ra8_io_blockdev_as_fs_backend(bd: *const anyopaque, be: *anyopaque) callconv(.c) t.ra8_err_t;
extern fn ra8_fs_mount(be: *const anyopaque, out_mount: *?*anyopaque) callconv(.c) t.ra8_err_t;
extern fn ra8_io_vfs_mount(prefix: [*:0]const u8, mount: ?*anyopaque) callconv(.c) t.ra8_err_t;

inline fn erTapToDir(x: i32, width: i32) i8 {
    if (width <= 0) return k_er_dir_none;
    const third = @divTrunc(width, 3);
    if (x >= (width - third)) return k_er_dir_next;
    if (x < third) return k_er_dir_prev;
    return k_er_dir_none;
}

inline fn erButtonsToDir(sw1_pressed: bool, sw2_pressed: bool) i8 {
    if (sw1_pressed) return k_er_dir_prev;
    if (sw2_pressed) return k_er_dir_next;
    return k_er_dir_none;
}

fn erPageturnStep(
    chapter: u32,
    page: u32,
    pages: u32,
    ch_count: u32,
    dir: i8,
    out_chap: *u32,
    out_page: *u32,
    out_crossed: *bool,
) bool {
    out_chap.* = chapter;
    out_page.* = page;
    out_crossed.* = false;
    if (dir == k_er_dir_next) {
        if (page + 1 < pages) {
            out_page.* = page + 1;
            return true;
        }
        if (chapter + 1 < ch_count) {
            out_chap.* = chapter + 1;
            out_page.* = 0;
            out_crossed.* = true;
            return true;
        }
        return false;
    }
    if (dir == k_er_dir_prev) {
        if (page > 0) {
            out_page.* = page - 1;
            return true;
        }
        if (chapter > 0) {
            out_chap.* = chapter - 1;
            out_page.* = k_er_page_last;
            out_crossed.* = true;
            return true;
        }
        return false;
    }
    return false;
}

pub fn nsNowMs() u32 {
    return fw_os_uptime_ms();
}

pub fn nsLogEmit(tag: [*:0]const u8, msg: [*:0]const u8) void {
    const g = guard.enter();
    _ = ra8_nsc_log_emit(tag, msg);
    guard.exit(g);
}

fn nsBacklightSetCb(_: ?*anyopaque, on: u8) callconv(.c) t.ra8_err_t {
    const g = guard.enter();
    const err = ra8_nsc_backlight_set(on != 0);
    guard.exit(g);
    return err;
}

pub fn ra8_ereader_backlight_notify_activity() callconv(.c) void {
    @as(*volatile bool, @volatileCast(&s_backlight_activity_pending)).* = true;
}

fn nsFbChecksum() u32 {
    var h: u32 = 2166136261;
    const bytes: [*]const u8 = @ptrCast(&s_framebuffer);
    const total = @sizeOf(@TypeOf(s_framebuffer));
    var i: usize = 0;
    while (i < total) : (i += 1) {
        h = (h ^ @as(u32, bytes[i])) *% 16777619;
    }
    return h;
}

fn nsPanelPublish() void {
    @as(*volatile u32, @volatileCast(&g_ns_refresh_mode)).* = @backingInt(s_ns_panel.mode);
    @as(*volatile u32, @volatileCast(&g_ns_refresh_hint)).* = @backingInt(s_ns_panel.last_hint);
    @as(*volatile u32, @volatileCast(&g_ns_frames_flushed)).* = s_ns_panel.frame_count;
    @as(*volatile u32, @volatileCast(&g_ns_fb_crc)).* = nsFbChecksum();
    er_render_accel_ns_publish();
}

pub fn nsPanelSetup() void {
    const g = guard.enter();
    var err = ra8_nsc_sdramc_init();
    guard.exit(g);
    if (err != t.k_ra8_ok) {
        @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_panel_init_err)).* = err;
        nsLogEmit("UI", "Panel SDRAM init failed");
        return;
    }
    const fb_cfg = t.display_fb_cfg_t{
        .pixels = @ptrCast(&s_framebuffer),
        .bytes = @sizeOf(@TypeOf(s_framebuffer)),
        .width_px = k_panel_width_px,
        .height_px = k_panel_height_px,
        .pixfmt = .rgb565,
    };
    err = er_panel_init_glcdc(&s_ns_panel, &fb_cfg, &s_ek_ra8d2_timing, .fast_clean, t.k_display_policy_clean_every_default);
    if (err != t.k_ra8_ok) {
        @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_panel_init_err)).* = err;
        nsLogEmit("UI", "Panel display PAL init failed");
        return;
    }
    er_render_accel_ns_setup(@ptrCast(&s_framebuffer), k_panel_width_px, k_panel_height_px);
    @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_panel_init_err)).* = t.k_ra8_ok;
    @as(*volatile u32, @volatileCast(&g_ns_panel_ready)).* = 1;
    nsPanelPublish();
    nsLogEmit("UI", "Panel initialized via display PAL");
}

pub fn nsBacklightSetup(now_ms: u32) void {
    var g = guard.enter();
    var err = ra8_nsc_backlight_get_caps(&s_ns_backlight_caps);
    guard.exit(g);
    if (err != t.k_ra8_ok) {
        @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_backlight_init_err)).* = err;
        return;
    }
    if (@as(*volatile u32, @volatileCast(&g_ns_panel_ready)).* == 0) {
        g = guard.enter();
        err = ra8_nsc_backlight_init(false);
        guard.exit(g);
        if (err != t.k_ra8_ok) {
            @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_backlight_init_err)).* = err;
            return;
        }
    }
    const cfg: ns_backlight_cfg_t = .{ .set_enable = nsBacklightSetCb, .mode = @as(u8, 0) };
    err = display_backlight_init(&s_ns_backlight, &cfg);
    if (err != t.k_ra8_ok) {
        @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_backlight_init_err)).* = err;
        return;
    }
    const supports_dim: u8 = if (s_ns_backlight_caps.supports_pwm) 1 else 0;
    const off_ms: u32 = if (lp_opts.emu_soak) 80 else k_display_backlight_default_off_ms;
    const pol_cfg: ns_backlight_policy_cfg_t = .{
        .dim_after_ms = if (supports_dim != 0) k_display_backlight_default_dim_ms else @as(u32, 0),
        .off_after_ms = off_ms,
        .active_pct = k_display_backlight_default_active_pct,
        .dimmed_pct = k_display_backlight_default_dimmed_pct,
        .supports_dim = supports_dim,
    };
    err = display_backlight_policy_init(&s_ns_backlight_policy, &pol_cfg, now_ms);
    if (err != t.k_ra8_ok) {
        @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_backlight_init_err)).* = err;
        return;
    }
    err = display_backlight_set_brightness(&s_ns_backlight, k_display_backlight_default_active_pct);
    if (err != t.k_ra8_ok) {
        @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_backlight_init_err)).* = err;
        return;
    }
    g = guard.enter();
    _ = ra8_nsc_sw_init(0);
    guard.exit(g);
    g = guard.enter();
    _ = ra8_nsc_sw_init(1);
    guard.exit(g);

    @as(*volatile t.ra8_err_t, @volatileCast(&g_ns_backlight_init_err)).* = t.k_ra8_ok;
    @as(*volatile u32, @volatileCast(&g_ns_backlight_state)).* = s_ns_backlight_policy[16];
    @as(*volatile u32, @volatileCast(&g_ns_backlight_pct)).* = s_ns_backlight[23];
    s_ns_backlight_ready = true;
}

pub fn nsBacklightTick(prev_sw1: *bool, prev_sw2: *bool, out_sw1_edge: *bool, out_sw2_edge: *bool, out_sw1_down: *bool, out_sw2_down: *bool) void {
    out_sw1_edge.* = false;
    out_sw2_edge.* = false;
    out_sw1_down.* = false;
    out_sw2_down.* = false;
    if (!s_ns_backlight_ready) return;

    var sw1_now: bool = false;
    var sw2_now: bool = false;
    var g = guard.enter();
    _ = ra8_nsc_sw_read(0, &sw1_now);
    guard.exit(g);
    g = guard.enter();
    _ = ra8_nsc_sw_read(1, &sw2_now);
    guard.exit(g);

    const sw1_edge = sw1_now and !prev_sw1.*;
    const sw2_edge = sw2_now and !prev_sw2.*;
    prev_sw1.* = sw1_now;
    prev_sw2.* = sw2_now;
    out_sw1_edge.* = sw1_edge;
    out_sw2_edge.* = sw2_edge;
    out_sw1_down.* = sw1_now;
    out_sw2_down.* = sw2_now;

    const now_ms = nsNowMs();
    var dec: ns_backlight_decision_t = .{};
    const pending = @as(*volatile bool, @volatileCast(&s_backlight_activity_pending));
    const err = if (sw1_edge or sw2_edge or pending.*) blk: {
        pending.* = false;
        break :blk display_backlight_policy_activity(&s_ns_backlight_policy, now_ms, &dec);
    } else display_backlight_policy_step(&s_ns_backlight_policy, now_ms, &dec);

    if (err == t.k_ra8_ok and dec.changed != 0) {
        if (display_backlight_apply_decision(&s_ns_backlight, &dec) == t.k_ra8_ok) {
            const tr = @as(*volatile u32, @volatileCast(&g_ns_backlight_transitions));
            tr.* = tr.* +% 1;
            @as(*volatile u32, @volatileCast(&g_ns_backlight_state)).* = dec.state;
            @as(*volatile u32, @volatileCast(&g_ns_backlight_pct)).* = dec.target_pct;
        }
    }
}

fn nsImageLoader(_: ?*anyopaque, href: ?[*:0]const u8, _: u32, out_bytes: *?[*]const u8, out_len: *usize) callconv(.c) t.ra8_err_t {
    if (s_book_loaded) {
        if (href) |h| {
            var got: usize = 0;
            if (epub_get_resource(&s_epub_book, h, &s_img_res_buf, s_img_res_buf.len, &got) == t.k_ra8_ok and got > 0) {
                out_bytes.* = &s_img_res_buf;
                out_len.* = got;
                return t.k_ra8_ok;
            }
        }
    }
    out_bytes.* = &fig.k_er_figure_png;
    out_len.* = fig.k_er_figure_png.len;
    return t.k_ra8_ok;
}

fn nsFigurePresent() void {
    if (zoom_popup_render(&s_fig_popup) != t.k_ra8_ok) return;
    var plan: zoom_present_t = .{};
    if (zoom_popup_present(&s_fig_popup, &plan) != t.k_ra8_ok or !plan.present) return;
    const hint: t.display_refresh_hint_t = if (plan.refresh == 0) .fast else .quality;
    const r = t.display_rect_t{
        .x = if (plan.rect.x >= 0) @intCast(plan.rect.x) else 0,
        .y = if (plan.rect.y >= 0) @intCast(plan.rect.y) else 0,
        .w = if (plan.rect.w >= 0) @intCast(plan.rect.w) else 0,
        .h = if (plan.rect.h >= 0) @intCast(plan.rect.h) else 0,
    };
    _ = display_flush(s_ns_panel.display, r, hint);
    s_ns_panel.last_hint = hint;
    s_ns_panel.last_rect = r;
    s_ns_panel.frame_count +%= 1;
    nsPanelPublish();
}

fn nsFigureOpen(img_idx: u32, tx: i32, ty: i32) bool {
    const box = readReflowImageBox(&s_reflow_engine, img_idx) orelse return false;
    var bytes: ?[*]const u8 = null;
    var len: usize = 0;
    const href = readReflowImageHref(&s_reflow_engine, box) orelse return false;
    if (nsImageLoader(null, href, box.src_len, &bytes, &len) != t.k_ra8_ok) return false;
    const img_bytes = bytes orelse return false;

    var arena: @TypeOf(s_reflow_img_arena) = .{ .base = &s_img_arena_buf, .cap = k_er_img_arena };
    var img_w: u32 = 0;
    var img_h: u32 = 0;
    if (ra8_img_decode_gray8(&arena, img_bytes, len, &s_fig_gray8, s_fig_gray8.len, &img_w, &img_h) != t.k_ra8_ok) return false;

    var zs: zoom_source_t = .{};
    if (zoom_mem_src_init(&s_fig_mem, &s_fig_gray8, img_w, img_h, 0) != t.k_ra8_ok or
        zoom_mem_src_bind(&s_fig_mem, &zs) != t.k_ra8_ok)
    {
        return false;
    }

    const focus_x: i32 = if (box.w > 0) @intCast(@divTrunc(@as(i64, tx - box.x) * @as(i64, img_w), @as(i64, box.w))) else @intCast(img_w / 2);
    const focus_y: i32 = if (box.h > 0) @intCast(@divTrunc(@as(i64, ty - box.y) * @as(i64, img_h), @as(i64, box.h))) else @intCast(img_h / 2);
    const cfg = zoom_popup_cfg_t{
        .src = zs,
        .scratch = .{
            .row = &s_zoom_row,
            .row_cap = s_zoom_row.len,
            .strip = &s_zoom_strip,
            .strip_cap = s_zoom_strip.len,
            .packed_buf = &s_zoom_packed,
            .packed_cap = s_zoom_packed.len,
        },
        .fb_w = k_panel_width_px,
        .fb_h = k_panel_height_px,
        .scale = 1,
        .scale_max = k_er_zoom_scale_max,
        .policy = 0,
        .focus_x = focus_x,
        .focus_y = focus_y,
    };
    if (zoom_popup_open(&s_fig_popup, &cfg) != t.k_ra8_ok) return false;
    @as(*volatile u32, @volatileCast(&g_ns_fig_active)).* = 1;
    @as(*volatile u32, @volatileCast(&g_ns_fig_scale)).* = s_fig_popup[72];
    nsFigurePresent();
    nsLogEmit("UI", "Figure zoom opened");
    return true;
}

fn appendStr(buf: []u8, pos_in: usize, s: []const u8) usize {
    var pos = pos_in;
    for (s) |ch| {
        if (pos + 1 >= buf.len) break;
        buf[pos] = ch;
        pos += 1;
    }
    buf[pos] = 0;
    return pos;
}

fn appendUint(buf: []u8, pos_in: usize, val: u32) usize {
    var tmp: [16]u8 = undefined;
    var v = val;
    var n: usize = 0;
    while (true) {
        tmp[n] = @as(u8, @intCast(v % 10)) + '0';
        n += 1;
        v /= 10;
        if (v == 0 or n >= tmp.len) break;
    }
    var pos = pos_in;
    while (n > 0 and pos + 1 < buf.len) {
        n -= 1;
        buf[pos] = tmp[n];
        pos += 1;
    }
    buf[pos] = 0;
    return pos;
}

pub fn nsRenderPage() void {
    if (!s_ns_panel.initialized or !s_reader_ready) return;
    const w: i32 = k_panel_width_px;
    const h: i32 = k_panel_height_px;
    const body_top: i32 = @intCast(k_er_statusbar_h + k_er_body_gap);

    _ = fw_gfx_clear(k_er_color_paper);
    _ = fw_gfx_rect(0, 0, w, @intCast(k_er_statusbar_h), k_er_color_statusbar, true);

    const epub_title: [*:0]const u8 = @ptrCast(&s_epub_book[181050]);
    const title: [*:0]const u8 = if (s_book_loaded and epub_title[0] != 0) epub_title else "Alice's Adventures in Wonderland";
    _ = fw_gfx_text_out(@intCast(k_er_margin_x), 24, title, &fw_gfx_font_8x16, k_er_color_paper, k_er_color_statusbar);

    const v_cur_p = @as(*volatile u32, @volatileCast(&g_ns_current_page));
    const v_tot_p = @as(*volatile u32, @volatileCast(&g_ns_total_pages)).*;
    if (v_cur_p.* >= v_tot_p) {
        v_cur_p.* = if (v_tot_p > 0) v_tot_p - 1 else 0;
    }
    _ = reflow_render_page_at(&s_reflow_engine, v_cur_p.*, @intCast(k_er_margin_x), body_top);

    const footer_rule_y: i32 = h - @as(i32, @intCast(k_er_footer_h));
    _ = fw_gfx_line(@intCast(k_er_margin_x), footer_rule_y, w - @as(i32, @intCast(k_er_margin_x)), footer_rule_y, k_er_color_rule);

    var footer_buf: [96]u8 = @splat(0);
    var pos: usize = 0;
    pos = appendStr(&footer_buf, pos, "Page ");
    pos = appendUint(&footer_buf, pos, v_cur_p.* + 1);
    pos = appendStr(&footer_buf, pos, " of ");
    pos = appendUint(&footer_buf, pos, v_tot_p);
    pos = appendStr(&footer_buf, pos, "  |  Chapter ");
    pos = appendUint(&footer_buf, pos, @as(*volatile u32, @volatileCast(&g_ns_current_chapter)).* + 1);
    pos = appendStr(&footer_buf, pos, " of ");
    pos = appendUint(&footer_buf, pos, @as(*volatile u32, @volatileCast(&g_ns_total_chapters)).*);
    _ = fw_gfx_text_out(@intCast(k_er_margin_x), footer_rule_y + 16, @ptrCast(&footer_buf), &fw_gfx_font_8x16, 0x0055_5555, k_er_color_paper);

    var dec: t.display_policy_decision_t = .{};
    _ = display_policy_decide(&s_ns_panel.policy, .turn, &dec);
    var caps: t.display_caps_t = .{};
    _ = display_get_caps(s_ns_panel.display, &caps);
    const full_rect = t.display_rect_t{ .x = 0, .y = 0, .w = caps.width_px, .h = caps.height_px };
    _ = display_flush(s_ns_panel.display, full_rect, dec.hint);
    s_ns_panel.last_hint = dec.hint;
    s_ns_panel.last_rect = full_rect;
    s_ns_panel.frame_count +%= 1;
    nsPanelPublish();
}

fn nsLoadChapter(ch_idx: u32) void {
    if (!s_reader_ready) return;
    var pages: u32 = 1;
    if (s_book_loaded) {
        var got: usize = 0;
        if (epub_load_chapter(&s_epub_book, @truncate(ch_idx), &s_chapter_xhtml, s_chapter_xhtml.len, &got) == t.k_ra8_ok and got > 0) {
            if (reflow_layout_chapter(&s_reflow_engine, &s_chapter_xhtml, got, &pages) == t.k_ra8_ok) {
                @as(*volatile u32, @volatileCast(&g_ns_total_pages)).* = if (pages > 0) pages else 1;
                @as(*volatile u32, @volatileCast(&g_ns_current_chapter)).* = ch_idx;
                return;
            }
        }
    }
    const idx = if (ch_idx < 2) ch_idx else 0;
    const ch = k_er_builtin_spine[idx];
    if (reflow_layout_chapter(&s_reflow_engine, ch.ptr, ch.len, &pages) == t.k_ra8_ok) {
        @as(*volatile u32, @volatileCast(&g_ns_total_pages)).* = if (pages > 0) pages else 1;
        @as(*volatile u32, @volatileCast(&g_ns_current_chapter)).* = idx;
    }
}

fn nsHandlePageTurn(dir: i8) void {
    var next_ch = @as(*volatile u32, @volatileCast(&g_ns_current_chapter)).*;
    var next_p = @as(*volatile u32, @volatileCast(&g_ns_current_page)).*;
    var crossed = false;
    if (erPageturnStep(
        next_ch,
        next_p,
        @as(*volatile u32, @volatileCast(&g_ns_total_pages)).*,
        @as(*volatile u32, @volatileCast(&g_ns_total_chapters)).*,
        dir,
        &next_ch,
        &next_p,
        &crossed,
    )) {
        const pt = @as(*volatile u32, @volatileCast(&g_ns_page_turns));
        pt.* = pt.* +% 1;
        if (crossed) {
            @as(*volatile u32, @volatileCast(&g_ns_current_chapter)).* = next_ch;
            nsLoadChapter(next_ch);
            const tot_p = @as(*volatile u32, @volatileCast(&g_ns_total_pages)).*;
            @as(*volatile u32, @volatileCast(&g_ns_current_page)).* = if (next_p == k_er_page_last) tot_p - 1 else 0;
        } else {
            @as(*volatile u32, @volatileCast(&g_ns_current_page)).* = next_p;
        }
        nsRenderPage();
        nsLogEmit("UI", "Page turn executed");
    }
}

pub fn nsReaderSetup() void {
    const body_w: i32 = @as(i32, k_panel_width_px) - @as(i32, @intCast(k_er_margin_x * 2));
    const body_h: i32 = @as(i32, k_panel_height_px) - @as(i32, @intCast(k_er_statusbar_h)) - @as(i32, @intCast(k_er_footer_h)) - @as(i32, @intCast(k_er_body_gap * 2));
    if (body_w <= 0 or body_h <= 0) return;

    if (reflow_init(@intCast(body_w), @intCast(body_h), &g_ra8_font_literata_latin1, g_ra8_font_literata_latin1_len, k_er_reflow_px, k_er_reflow_ink, k_er_reflow_link, &s_reflow_engine) != t.k_ra8_ok) {
        nsLogEmit("UI", "Reflow init failed");
        return;
    }
    s_reflow_img_arena = .{ .base = &s_img_arena_buf, .cap = k_er_img_arena };
    _ = reflow_set_image_loader(&s_reflow_engine, nsImageLoader, null, &s_reflow_img_arena);

    var pages: u32 = 1;
    const ch0 = k_er_builtin_spine[0];
    if (reflow_layout_chapter(&s_reflow_engine, ch0.ptr, ch0.len, &pages) == t.k_ra8_ok) {
        @as(*volatile u32, @volatileCast(&g_ns_total_pages)).* = if (pages > 0) pages else 1;
        @as(*volatile u32, @volatileCast(&g_ns_current_page)).* = 0;
        @as(*volatile u32, @volatileCast(&g_ns_current_chapter)).* = 0;
        @as(*volatile u32, @volatileCast(&g_ns_total_chapters)).* = 2;
        s_reader_ready = true;
        nsLogEmit("UI", "Reader subsystem ready");
    }
}

pub fn nsTouchSetup() void {
    const cfg: ns_touch_open_cfg_t = .{ .max_points = @as(u8, 1), .irq_pin = @as(u8, 32) };
    const g = guard.enter();
    const err = ra8_nsc_board_touch_open(&cfg);
    guard.exit(g);
    if (err == t.k_ra8_ok) {
        @as(*volatile u32, @volatileCast(&g_ns_touch_ready)).* = 1;
        nsLogEmit("UI", "Touch controller open: OK");
    } else {
        @as(*volatile u32, @volatileCast(&g_ns_touch_ready)).* = 0;
        nsLogEmit("UI", "Touch controller open: skipped/unavailable");
    }
}

pub fn nsTickZoom(now_ms: u32) void {
    if (zoom_popup_active(&s_fig_popup) and zoom_popup_tick(&s_fig_popup, now_ms)) {
        nsFigurePresent();
    }
}

pub fn nsPollTouch(now_ms: u32, io_activity: *bool) void {
    if (@as(*volatile u32, @volatileCast(&g_ns_touch_ready)).* == 0) return;
    var pt: ns_touch_pt_t = .{};
    var got: u8 = 0;
    const g = guard.enter();
    const err = ra8_nsc_touch_read(&pt, 1, &got);
    guard.exit(g);
    if (err != t.k_ra8_ok or got == 0) return;

    const te = @as(*volatile u32, @volatileCast(&g_ns_touch_events));
    te.* = te.* +% 1;
    io_activity.* = true;
    ra8_ereader_backlight_notify_activity();

    if (zoom_popup_active(&s_fig_popup)) {
        var act: u8 = 0;
        if (zoom_popup_tap(&s_fig_popup, pt.x, pt.y, now_ms, &act) == t.k_ra8_ok) {
            @as(*volatile u32, @volatileCast(&g_ns_fig_scale)).* = s_fig_popup[72];
            if (act == 1) {
                nsFigurePresent();
            } else if (act == 2) {
                _ = zoom_popup_close(&s_fig_popup);
                @as(*volatile u32, @volatileCast(&g_ns_fig_active)).* = 0;
                @as(*volatile u32, @volatileCast(&g_ns_fig_scale)).* = 0;
                nsRenderPage();
            }
        }
        return;
    }

    const body_top: i32 = @intCast(k_er_statusbar_h + k_er_body_gap);
    const tx: i32 = @as(i32, pt.x) - @as(i32, @intCast(k_er_margin_x));
    const ty: i32 = @as(i32, pt.y) - body_top;
    var img_idx: u32 = 0;
    if (reflow_hit_test_image(&s_reflow_engine, @as(*volatile u32, @volatileCast(&g_ns_current_page)).*, tx, ty, &img_idx) == t.k_ra8_ok) {
        if (nsFigureOpen(img_idx, tx, ty)) return;
    }

    const dir = erTapToDir(pt.x, k_panel_width_px);
    if (dir != k_er_dir_none) nsHandlePageTurn(dir);
}

pub fn nsHandleLpStep(sw1_edge: bool, sw1_down: bool, sw2_down: bool, prev_sw1: *bool, prev_sw2: *bool, ui_activity: bool) void {
    var lp_action: t.er_lp_input_action_t = .none;
    er_lowpower_ns_tick(sw1_down, sw2_down, k_ns_ui_frame_ticks, ui_activity, &lp_action);

    const sw2_short = lp_action == .sw2_short;
    if (s_ns_panel.initialized and (sw1_edge or sw2_short)) {
        const bdir = erButtonsToDir(sw1_edge, sw2_short);
        if (bdir != k_er_dir_none) nsHandlePageTurn(bdir);
    }

    if (lp_action != .enter_hold) return;

    var wake: t.er_lp_wake_reason_t = .none;
    const err = er_lowpower_ns_handle_hold(
        s_ns_panel.frame_count,
        @truncate(@intFromPtr(&s_framebuffer)),
        @as(*volatile u32, @volatileCast(&g_ns_fb_crc)).*,
        &wake,
    );
    prev_sw1.* = false;
    prev_sw2.* = false;
    if (err == t.k_ra8_ok and wake != .none) {
        ra8_ereader_backlight_notify_activity();
        if (wake == .next_page or wake == .auto_test) {
            if (s_ns_panel.initialized) nsHandlePageTurn(k_er_dir_next);
            nsLogEmit("LP", "M85 wake -> page turn completed");
        } else if (wake == .toggle) {
            nsLogEmit("LP", "M85 wake -> low-power toggle");
        }
    }
}

pub fn nsSysMountAndOpenSd() void {
    if (ra8_board_sdhi_pins_init() != t.k_ra8_ok) return;
    const scfg: ns_sdcard_cfg_t = .{ .instance = @as(u8, 1) };
    if (ra8_sdcard_init(&scfg) != t.k_ra8_ok) return;
    _ = ra8_io_vfs_init();
    if (ra8_io_blockdev_sdhi_init(&s_sd_bd) != t.k_ra8_ok) return;
    if (ra8_io_blockdev_as_fs_backend(&s_sd_bd, &s_sd_be) != t.k_ra8_ok) return;
    if (ra8_fs_mount(&s_sd_be, &s_sd_mount) != t.k_ra8_ok) return;
    _ = ra8_io_vfs_mount("sd", s_sd_mount);
    @as(*volatile u32, @volatileCast(&g_ns_sd_ready)).* = 1;
    nsLogEmit("SYS", "SD storage mounted at sd:/");

    const candidates = [_][*:0]const u8{
        "Alice's Adventures in Wonderland - Lewis Carroll.epub",
        "alice.epub",
        "book.epub",
    };
    for (candidates) |path| {
        if (epub_open_streamed_fs(s_sd_mount, path, &s_epub_io, &s_epub_book) == t.k_ra8_ok) {
            var ch_count: u16 = 0;
            if (epub_get_chapter_count(&s_epub_book, &ch_count) == t.k_ra8_ok and ch_count > 0) {
                @as(*volatile u32, @volatileCast(&g_ns_total_chapters)).* = ch_count;
                @as(*volatile u32, @volatileCast(&g_ns_book_ready)).* = 1;
                s_book_loaded = true;
                nsLogEmit("SYS", "EPUB book opened from SD library");
                return;
            }
        }
    }
    nsLogEmit("SYS", "SD mounted; default reading library ready");
}

pub fn nsFramebufferAddr() u32 {
    return @truncate(@intFromPtr(&s_framebuffer));
}

pub fn nsBacklightIsReady() bool {
    return s_ns_backlight_ready;
}

pub fn nsSysIdleStep(latched: *bool) void {
    const bl_state = @as(*volatile u32, @volatileCast(&g_ns_backlight_state)).*;
    if (s_ns_backlight_ready and bl_state == k_display_backlight_state_off) {
        if (!latched.*) {
            if (er_lowpower_ns_is_enabled()) {
                if (er_lowpower_ns_request_handoff() == t.k_ra8_ok) {
                    latched.* = true;
                    const r = @as(*volatile u32, @volatileCast(&g_ns_idle_handoff_requests));
                    r.* = r.* +% 1;
                    nsLogEmit("SYS", "Backlight OFF -> requested M33 hold handoff");
                }
            } else {
                const g = guard.enter();
                const lpm_err = ra8_nsc_lpm_standby_ms(100);
                guard.exit(g);
                if (lpm_err == t.k_ra8_ok) {
                    latched.* = true;
                    const w = @as(*volatile u32, @volatileCast(&g_ns_lpm_standby_wakes));
                    w.* = w.* +% 1;
                    nsLogEmit("SYS", "Backlight OFF -> LPM standby wake");
                }
            }
        }
    } else if (bl_state != k_display_backlight_state_off) {
        latched.* = false;
    }
}

test "readReflowImageBox and readReflowImageHref handle unaligned and out-of-bounds buffers" {
    const buf_len = k_reflow_image_boxes_off + 2 * @sizeOf(reflow_image_box_t);
    const backing = try std.testing.allocator.alloc(u8, buf_len + 8);
    defer std.testing.allocator.free(backing);
    @memset(backing, 0);

    // Shift by +1 byte so engine_buf.ptr is misaligned for reflow_image_box_t (align 4).
    const unaligned_engine = backing[1 .. 1 + buf_len];
    const href_str = "images/fig1.png";
    const src_off: u32 = 17; // odd offset inside text pool
    @memcpy(unaligned_engine[k_reflow_text_pool_off + src_off ..][0..href_str.len], href_str);
    unaligned_engine[k_reflow_text_pool_off + src_off + href_str.len] = 0;

    const expected = reflow_image_box_t{
        .x = 12,
        .y = 34,
        .w = 200,
        .h = 150,
        .src_off = src_off,
        .src_len = href_str.len,
        .reserved0 = 2,
        .reserved1 = 0,
    };
    @memcpy(
        unaligned_engine[k_reflow_image_boxes_off + @sizeOf(reflow_image_box_t) ..][0..@sizeOf(reflow_image_box_t)],
        std.mem.asBytes(&expected),
    );

    const got = readReflowImageBox(unaligned_engine, 1) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(expected, got);

    const got_href = readReflowImageHref(unaligned_engine, got) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqualStrings(href_str, std.mem.span(got_href));

    // Out-of-bounds and overflow indices must return null.
    try std.testing.expect(readReflowImageBox(unaligned_engine, 2) == null);
    try std.testing.expect(readReflowImageBox(unaligned_engine, std.math.maxInt(u32)) == null);
    try std.testing.expect(readReflowImageBox(unaligned_engine[0..64], 0) == null);

    // Missing NUL terminator or out-of-bounds href must return null.
    var bad_box = expected;
    bad_box.src_len = href_str.len - 1; // points at 'g' instead of NUL
    try std.testing.expect(readReflowImageHref(unaligned_engine, bad_box) == null);
    bad_box.src_off = std.math.maxInt(u32);
    try std.testing.expect(readReflowImageHref(unaligned_engine, bad_box) == null);
}

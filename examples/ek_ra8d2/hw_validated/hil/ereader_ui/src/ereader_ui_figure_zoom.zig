//! Tap-to-zoom overlay for inline raster figures in the Reading view.

const abi = @import("ui_api.zig");
const state = @import("ui_state.zig");
const screens = @import("ereader_ui_screens.zig");

var s_fig_gray8: [abi.k_er_fig_gray8_cap]u8 linksection(".sdram_data") = undefined;
var s_zoom_row: [abi.k_er_fb_w]u8 linksection(".sdram_data") = undefined;
var s_zoom_strip: [@as(usize, abi.k_er_fb_w) * abi.k_er_zoom_strip_rows]u8 linksection(".sdram_data") = undefined;
var s_zoom_packed: [(@as(usize, abi.k_er_fb_w) * abi.k_er_zoom_strip_rows) / 2]u8 linksection(".sdram_data") = undefined;

var s_fig_mem: abi.ZoomMemSrc = .{};
var s_fig_popup: abi.ZoomPopup = .{};

pub fn syncTelemetry() void {
    const open = abi.zoom_popup_active(&s_fig_popup);
    state.g_er_fig_active = if (open) 1 else 0;
    state.g_er_fig_scale = if (open) s_fig_popup.view.scale else 0;
}

fn figScratch() abi.ZoomScratch {
    return .{
        .row = &s_zoom_row,
        .row_cap = s_zoom_row.len,
        .strip = &s_zoom_strip,
        .strip_cap = s_zoom_strip.len,
        .@"packed" = &s_zoom_packed,
        .packed_cap = s_zoom_packed.len,
    };
}

fn focusAxis(tap_rel: i32, box_len: i32, src_len: u32) i32 {
    if (src_len == 0) return 0;
    if (box_len <= 0 or tap_rel < 0 or tap_rel >= box_len) {
        return @intCast(src_len / abi.k_er_fig_dim_half);
    }
    const scaled: i64 = @divTrunc(@as(i64, tap_rel) * @as(i64, src_len), box_len);
    const max_c: i32 = if (src_len - 1 > 0x7FFF_FFFF) 0x7FFF_FFFF else @intCast(src_len - 1);
    return if (scaled > max_c) max_c else @intCast(scaled);
}

pub fn active() bool {
    return abi.zoom_popup_active(&s_fig_popup);
}

pub fn readingFigureTap(x: i32, y: i32) bool {
    if (!state.s_reflow_open) return false;
    const body_top = abi.k_er_statusbar_h + abi.k_er_body_gap;
    const tx = x - abi.k_er_margin_x;
    const ty = y - body_top;
    var img_idx: u32 = 0;
    if (abi.reflow_hit_test_image(&state.s_reflow_engine, state.s_reading_page, tx, ty, &img_idx) != abi.k_ra8_ok) {
        return false;
    }
    if (img_idx >= state.s_reflow_engine.image_boxes.len) return false;
    const box = &state.s_reflow_engine.image_boxes[img_idx];
    var bytes: ?[*]const u8 = null;
    var len: usize = 0;
    const href: [*]const u8 = @ptrCast(&state.s_reflow_engine.text_pool[box.src_off]);
    if (screens.imageLoader(null, href, box.src_len, &bytes, &len) != abi.k_ra8_ok) return false;
    const img_bytes = bytes orelse return false;
    if (len == 0) return false;

    var arena: abi.Ra8ImgArena = .{
        .base = &state.s_img_arena_buf,
        .cap = abi.k_er_img_arena,
        .offset = 0,
        .live = 0,
    };
    var img_w: u32 = 0;
    var img_h: u32 = 0;
    if (abi.ra8_img_decode_gray8(&arena, img_bytes, len, &s_fig_gray8, s_fig_gray8.len, &img_w, &img_h) != abi.k_ra8_ok) {
        return false;
    }
    var zs: abi.ZoomSource = .{};
    if (abi.zoom_mem_src_init(&s_fig_mem, &s_fig_gray8, img_w, img_h, 0) != abi.k_ra8_ok or
        abi.zoom_mem_src_bind(&s_fig_mem, &zs) != abi.k_ra8_ok)
    {
        return false;
    }
    const cfg: abi.ZoomPopupCfg = .{
        .src = zs,
        .scratch = figScratch(),
        .fb_w = state.s_fb.width_px,
        .fb_h = state.s_fb.height_px,
        .scale = abi.k_zoom_scale_min,
        .scale_max = abi.k_er_zoom_scale_max,
        .policy = abi.k_zoom_policy_responsive,
        .focus_x = focusAxis(tx - box.x, box.w, img_w),
        .focus_y = focusAxis(ty - box.y, box.h, img_h),
    };
    if (abi.zoom_popup_open(&s_fig_popup, &cfg) != abi.k_ra8_ok) return false;
    syncTelemetry();
    return true;
}

pub fn render() void {
    if (abi.zoom_popup_active(&s_fig_popup)) {
        _ = abi.zoom_popup_render(&s_fig_popup);
    }
}

pub fn popupPtr() *abi.ZoomPopup {
    return &s_fig_popup;
}

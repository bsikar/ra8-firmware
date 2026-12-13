//! Concrete ra8_widget leaf widgets composited on the GLCDC panel.

const std = @import("std");
const abi = @import("widget_abi.zig");

const k_fb_w: u16 = 512;
const k_fb_h: u16 = 512;
const k_title_h: i16 = 44;
const k_footer_h: i16 = 28;
const k_body_h: i32 = 440;
const k_pad: i16 = 6;
const k_btn_gap: i16 = 8;
const k_btn_border: i16 = 2;

const k_col_clear: u32 = 0x000010;
const k_col_title_bg: u32 = 0x182438;
const k_col_footer_bg: u32 = 0x101018;
const k_col_text: u32 = 0xFFFFFF;
const k_col_dim: u32 = 0xA8A8B8;
const k_col_btn_a: u32 = 0x204060;
const k_col_btn_a_hi: u32 = 0x3A6CB0;
const k_col_btn_b: u32 = 0x603020;
const k_col_btn_b_hi: u32 = 0xB06030;
const k_col_btn_brd: u32 = 0x05080C;

const k_w_title: usize = 0;
const k_w_body: usize = 1;
const k_w_footer: usize = 2;
const k_root_n: u16 = 3;
const k_root_cap: u16 = 4;
const k_w_btn_a: usize = 0;
const k_w_btn_b: usize = 1;
const k_body_n: u16 = 2;
const k_body_cap: u16 = 3;
const k_act_a: u16 = 10;
const k_act_b: u16 = 11;

const k_touch_ax: i32 = 120;
const k_touch_bx: i32 = 392;
const k_touch_y: i32 = 264;
const k_uart_baud: u32 = 115200;
const k_frame_ms: u32 = 500;
const k_fnv_offset: u32 = 2166136261;
const k_fnv_prime: u32 = 16777619;

var s_framebuffer: [@as(usize, k_fb_w) * k_fb_h]u16 align(64) = @splat(0);

fn paintFill(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
    _ = abi.ra8_gfx_rect(x, y, w, h, color, true);
}

fn paintText(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) callconv(.c) void {
    _ = abi.ra8_gfx_text_out(x, y, str, &abi.ra8_gfx_font_8x16, fg, bg);
}

fn paintSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) callconv(.c) void {
    var pw: u32 = 0;
    var ph: u32 = 0;
    _ = abi.ra8_gfx_text_size(str, &abi.ra8_gfx_font_8x16, &pw, &ph);
    out_w.* = @intCast(pw);
    out_h.* = @intCast(ph);
}

const k_paint: abi.WidgetPaint = .{
    .fill_rect = paintFill,
    .draw_text = paintText,
    .text_size = paintSize,
};

fn onButtonPress(_: ?*abi.Widget) callconv(.c) void {
    _ = abi.ra8_widget_invalidate(&s_root_kids[k_w_body], abi.k_ra8_widget_refresh_fast);
}

var s_title: abi.WidgetLabel = .{
    .paint = &k_paint,
    .text = "widget_kit_demo",
    .fg = k_col_text,
    .bg = k_col_title_bg,
    .pad = k_pad,
    .@"align" = abi.k_ra8_widget_align_center,
};

var s_footer: abi.WidgetLabel = .{
    .paint = &k_paint,
    .text = "label + button leaves on ra8_widget_panel",
    .fg = k_col_dim,
    .bg = k_col_footer_bg,
    .pad = k_pad,
    .@"align" = abi.k_ra8_widget_align_left,
};

var s_btn_a: abi.WidgetButton = .{
    .paint = &k_paint,
    .text = "Prev",
    .on_press = onButtonPress,
    .fg = k_col_text,
    .face = k_col_btn_a,
    .face_pressed = k_col_btn_a_hi,
    .border = k_col_btn_brd,
    .pad = k_pad,
    .border_w = k_btn_border,
    .@"align" = abi.k_ra8_widget_align_center,
};

var s_btn_b: abi.WidgetButton = .{
    .paint = &k_paint,
    .text = "Next",
    .on_press = onButtonPress,
    .fg = k_col_text,
    .face = k_col_btn_b,
    .face_pressed = k_col_btn_b_hi,
    .border = k_col_btn_brd,
    .pad = k_pad,
    .border_w = k_btn_border,
    .@"align" = abi.k_ra8_widget_align_center,
};

var s_root_kids: [k_root_n]abi.Widget = .{ .{}, .{}, .{} };
var s_body_kids: [k_body_n]abi.Widget = .{ .{}, .{} };
var s_body_scratch: [k_body_cap]abi.Box = undefined;
var s_root_scratch: [k_root_cap]abi.Box = undefined;

var s_body_panel: abi.WidgetPanel = .{
    .children = &s_body_kids,
    .box_scratch = &s_body_scratch,
    .count = k_body_n,
    .box_cap = k_body_cap,
    .gap = k_btn_gap,
    .axis = abi.k_ra8_widget_axis_row,
};
var s_root_panel: abi.WidgetPanel = .{
    .children = &s_root_kids,
    .box_scratch = &s_root_scratch,
    .count = k_root_n,
    .box_cap = k_root_cap,
    .axis = abi.k_ra8_widget_axis_col,
};
var s_root: abi.Widget = .{};
var s_display: ?*anyopaque = null;
var s_tick: u32 = 0;

fn print(msg: []const u8) void {
    _ = abi.ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn failHalt(msg: []const u8) noreturn {
    print(msg);
    while (true) {
        asm volatile ("wfi");
    }
}

fn printHex(value: u32) void {
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    print(&buf);
}

fn fbHash() u32 {
    var hsh: u32 = k_fnv_offset;
    for (std.mem.sliceAsBytes(&s_framebuffer)) |b| {
        hsh = (hsh ^ b) *% k_fnv_prime;
    }
    return hsh;
}

fn buildTree() bool {
    if (abi.ra8_widget_label_init(&s_root_kids[k_w_title], &s_title) != abi.k_ra8_ok) return false;
    s_root_kids[k_w_title].fixed = k_title_h;
    if (abi.ra8_widget_label_init(&s_root_kids[k_w_footer], &s_footer) != abi.k_ra8_ok) return false;
    s_root_kids[k_w_footer].fixed = k_footer_h;
    if (abi.ra8_widget_button_init(&s_body_kids[k_w_btn_a], &s_btn_a) != abi.k_ra8_ok) return false;
    s_body_kids[k_w_btn_a].flex = 1;
    s_body_kids[k_w_btn_a].action_id = k_act_a;
    if (abi.ra8_widget_button_init(&s_body_kids[k_w_btn_b], &s_btn_b) != abi.k_ra8_ok) return false;
    s_body_kids[k_w_btn_b].flex = 1;
    s_body_kids[k_w_btn_b].action_id = k_act_b;
    if (abi.ra8_widget_panel_init(&s_root_kids[k_w_body], &s_body_panel) != abi.k_ra8_ok) return false;
    s_root_kids[k_w_body].flex = 1;
    return abi.ra8_widget_panel_init(&s_root, &s_root_panel) == abi.k_ra8_ok;
}

fn invalidateAll(refresh: u8) void {
    for (&s_root_kids) |*k| _ = abi.ra8_widget_invalidate(k, refresh);
}

fn compose(dmg: *abi.Rect, hint: *u8, dirty: *u16) u32 {
    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = k_fb_w, .h = k_fb_h };
    return abi.ra8_widget_panel_compose(&s_root, &frame, dmg, hint, dirty);
}

fn routeTouch(x: i32, y: i32) bool {
    const ev: abi.WidgetEvent = .{ .kind = abi.k_ra8_widget_ev_touch, .x = x, .y = y };
    const vt = s_root.vt orelse return false;
    const on_in = vt.on_input orelse return false;
    return on_in(&s_root, &ev);
}

const k_display_cfg: abi.DisplayCfg = .{
    .iface = &abi.k_display_backend_lcd_ra8_glcdc,
    .framebuffer = &s_framebuffer,
    .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
    .width_px = k_fb_w,
    .height_px = k_fb_h,
    .pixfmt = abi.k_display_pixfmt_rgb565,
    .panel_timing = &abi.k_ek_ra8d2_timing,
};

fn panelUp() bool {
    if (abi.display_init(&k_display_cfg, &s_display) != abi.k_ra8_ok or s_display == null) return false;
    var fb: abi.DisplayFb = .{};
    if (abi.display_get_framebuffer(s_display, &fb) != abi.k_ra8_ok) return false;
    if (fb.pixels != @as(?*anyopaque, @ptrCast(&s_framebuffer))) return false;
    return abi.displayBindGfx(&fb) == abi.k_ra8_ok;
}

fn flushRect(dmg: *const abi.Rect, hint: u8) void {
    const d = s_display orelse return;
    if (dmg.w <= 0 or dmg.h <= 0) return;
    const r: abi.DisplayRect = .{ .x = @intCast(dmg.x), .y = @intCast(dmg.y), .w = @intCast(dmg.w), .h = @intCast(dmg.h) };
    const dh = if (hint == abi.k_ra8_widget_refresh_fast) abi.k_display_refresh_fast else abi.k_display_refresh_quality;
    _ = abi.display_flush(d, r, dh);
}

fn selfcheck(crc0: *u32, crc1: *u32) bool {
    _ = abi.ra8_gfx_clear(k_col_clear);
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != k_root_n or dmg.w != k_fb_w or dmg.h != k_fb_h or hint != abi.k_ra8_widget_refresh_quality) return false;
    crc0.* = fbHash();

    if (!routeTouch(k_touch_ax, k_touch_y)) return false;
    if (s_btn_a.presses != 1 or !s_btn_a.pressed) return false;

    dmg = .{};
    hint = abi.k_ra8_widget_refresh_none;
    nd = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != 1 or dmg.y != k_title_h or dmg.h != k_body_h or hint != abi.k_ra8_widget_refresh_fast) return false;
    crc1.* = fbHash();
    return crc0.* != crc1.*;
}

export fn main() callconv(.c) void {
    const bcfg: abi.BringupCfg = .{ .console_baud = k_uart_baud };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) failHalt("widget-kit-demo: FAIL init\r\n");
    abi.ra8_isr_globals_enable();
    print("widget-kit-demo: boot\r\n");

    if (!panelUp()) failHalt("widget-kit-demo: FAIL panel\r\n");
    if (!buildTree()) failHalt("widget-kit-demo: FAIL tree\r\n");

    var crc0: u32 = 0;
    var crc1: u32 = 0;
    if (!selfcheck(&crc0, &crc1)) failHalt("widget-kit-demo: FAIL selfcheck\r\n");

    print("widget-kit-demo: dirty0=3 crc0=");
    printHex(crc0);
    print(" press=1 dirty1=1 crc1=");
    printHex(crc1);
    print(" flush=512x440 hint=fast PASS\r\n");

    _ = abi.ra8_gfx_clear(k_col_clear);
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) == abi.k_ra8_ok) flushRect(&dmg, hint);

    while (true) {
        const tx = if ((s_tick & 1) == 0) k_touch_ax else k_touch_bx;
        s_tick += 1;
        _ = routeTouch(tx, k_touch_y);
        var d2: abi.Rect = .{};
        var h2: u8 = abi.k_ra8_widget_refresh_none;
        var n2: u16 = 0;
        if (compose(&d2, &h2, &n2) == abi.k_ra8_ok) flushRect(&d2, h2);
        abi.ra8_delay_ms(k_frame_ms);
    }
}

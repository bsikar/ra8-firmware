//! Concrete fw_widget leaf widgets composited on the GLCDC panel.

const std = @import("std");
const abi = @import("example_helpers").widget_api;

const fb_w: u16 = 512;
const fb_h: u16 = 512;
const title_h: i16 = 44;
const footer_h: i16 = 28;
const body_h: i32 = 440;
const pad_val: i16 = 6;
const btn_gap: i16 = 8;
const btn_border: i16 = 2;

const col_clear: u32 = 0x000010;
const col_title_bg: u32 = 0x182438;
const col_footer_bg: u32 = 0x101018;
const col_text: u32 = 0xFFFFFF;
const col_dim: u32 = 0xA8A8B8;
const col_btn_a: u32 = 0x204060;
const col_btn_a_hi: u32 = 0x3A6CB0;
const col_btn_b: u32 = 0x603020;
const col_btn_b_hi: u32 = 0xB06030;
const col_btn_brd: u32 = 0x05080C;

const w_title: usize = 0;
const w_body: usize = 1;
const w_footer: usize = 2;
const root_n: u16 = 3;
const root_cap: u16 = 4;
const w_btn_a: usize = 0;
const w_btn_b: usize = 1;
const body_n: u16 = 2;
const body_cap: u16 = 3;
const act_a: u16 = 10;
const act_b: u16 = 11;

const touch_ax: i32 = 120;
const touch_bx: i32 = 392;
const touch_y: i32 = 264;
const uart_baud: u32 = 115200;
const frame_ms: u32 = 500;
const fnv_offset: u32 = 2166136261;
const fnv_prime: u32 = 16777619;

var framebuffer_val: [@as(usize, fb_w) * fb_h]u16 align(64) = @splat(0);

fn paintFill(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    _ = abi.fw_gfx_rect(x, y, w, h, color, true);
}

fn paintText(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) void {
    _ = abi.fw_gfx_text_out(x, y, str, &abi.fw_gfx_font_8x16, fg, bg);
}

fn paintSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) void {
    var pw: u32 = 0;
    var ph: u32 = 0;
    _ = abi.fw_gfx_text_size(str, &abi.fw_gfx_font_8x16, &pw, &ph);
    out_w.* = @intCast(pw);
    out_h.* = @intCast(ph);
}

const paint_val: abi.WidgetPaint = .{
    .fill_rect = paintFill,
    .draw_text = paintText,
    .text_size = paintSize,
};

fn onButtonPress(_: ?*abi.Widget) void {
    _ = abi.fw_widget_invalidate(&root_kids[w_body], abi.k_ra8_widget_refresh_fast);
}

var title: abi.WidgetLabel = .{
    .paint = &paint_val,
    .text = "widget_kit_demo",
    .fg = col_text,
    .bg = col_title_bg,
    .pad = pad_val,
    .@"align" = abi.k_ra8_widget_align_center,
};

var footer: abi.WidgetLabel = .{
    .paint = &paint_val,
    .text = "label + button leaves on fw_widget_panel",
    .fg = col_dim,
    .bg = col_footer_bg,
    .pad = pad_val,
    .@"align" = abi.k_ra8_widget_align_left,
};

var btn_a: abi.WidgetButton = .{
    .paint = &paint_val,
    .text = "Prev",
    .on_press = onButtonPress,
    .fg = col_text,
    .face = col_btn_a,
    .face_pressed = col_btn_a_hi,
    .border = col_btn_brd,
    .pad = pad_val,
    .border_w = btn_border,
    .@"align" = abi.k_ra8_widget_align_center,
};

var btn_b: abi.WidgetButton = .{
    .paint = &paint_val,
    .text = "Next",
    .on_press = onButtonPress,
    .fg = col_text,
    .face = col_btn_b,
    .face_pressed = col_btn_b_hi,
    .border = col_btn_brd,
    .pad = pad_val,
    .border_w = btn_border,
    .@"align" = abi.k_ra8_widget_align_center,
};

var root_kids: [root_n]abi.Widget = .{ .{}, .{}, .{} };
var body_kids: [body_n]abi.Widget = .{ .{}, .{} };
var body_scratch: [body_cap]abi.Box = undefined;
var root_scratch: [root_cap]abi.Box = undefined;

var body_panel: abi.WidgetPanel = .{
    .children = &body_kids,
    .box_scratch = &body_scratch,
    .count = body_n,
    .box_cap = body_cap,
    .gap = btn_gap,
    .axis = abi.k_ra8_widget_axis_row,
};
var root_panel: abi.WidgetPanel = .{
    .children = &root_kids,
    .box_scratch = &root_scratch,
    .count = root_n,
    .box_cap = root_cap,
    .axis = abi.k_ra8_widget_axis_col,
};
var root: abi.Widget = .{};
var display: ?*anyopaque = null;
var tick: u32 = 0;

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
    var hsh: u32 = fnv_offset;
    for (std.mem.sliceAsBytes(&framebuffer_val)) |b| {
        hsh = (hsh ^ b) *% fnv_prime;
    }
    return hsh;
}

fn buildTree() bool {
    if (abi.fw_widget_label_init(&root_kids[w_title], &title) != abi.k_ra8_ok) return false;
    root_kids[w_title].fixed = title_h;
    if (abi.fw_widget_label_init(&root_kids[w_footer], &footer) != abi.k_ra8_ok) return false;
    root_kids[w_footer].fixed = footer_h;
    if (abi.fw_widget_button_init(&body_kids[w_btn_a], &btn_a) != abi.k_ra8_ok) return false;
    body_kids[w_btn_a].flex = 1;
    body_kids[w_btn_a].action_id = act_a;
    if (abi.fw_widget_button_init(&body_kids[w_btn_b], &btn_b) != abi.k_ra8_ok) return false;
    body_kids[w_btn_b].flex = 1;
    body_kids[w_btn_b].action_id = act_b;
    if (abi.fw_widget_panel_init(&root_kids[w_body], &body_panel) != abi.k_ra8_ok) return false;
    root_kids[w_body].flex = 1;
    return abi.fw_widget_panel_init(&root, &root_panel) == abi.k_ra8_ok;
}

fn invalidateAll(refresh: u8) void {
    for (&root_kids) |*k| _ = abi.fw_widget_invalidate(k, refresh);
}

fn compose(dmg: *abi.Rect, hint: *u8, dirty: *u16) u32 {
    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = fb_w, .h = fb_h };
    return abi.fw_widget_panel_compose(&root, &frame, dmg, hint, dirty);
}

fn routeTouch(x: i32, y: i32) bool {
    const ev: abi.WidgetEvent = .{ .kind = abi.k_ra8_widget_ev_touch, .x = x, .y = y };
    const vt = root.vt orelse return false;
    const on_in = vt.on_input orelse return false;
    return on_in(&root, &ev);
}

const display_cfg: abi.DisplayCfg = .{
    .iface = &abi.display_backend_lcd_ra8_glcdc,
    .framebuffer = &framebuffer_val,
    .framebuffer_bytes = @sizeOf(@TypeOf(framebuffer_val)),
    .width_px = fb_w,
    .height_px = fb_h,
    .pixfmt = abi.display_pixfmt_rgb565_val,
    .panel_timing = &abi.ek_ra8d2_timing,
};

fn panelUp() bool {
    if (abi.display_init(&display_cfg, &display) != abi.k_ra8_ok or display == null) return false;
    var fb: abi.DisplayFb = .{};
    if (abi.display_get_framebuffer(display, &fb) != abi.k_ra8_ok) return false;
    if (fb.pixels != @as(?*anyopaque, @ptrCast(&framebuffer_val))) return false;
    return abi.displayBindGfx(&fb) == abi.k_ra8_ok;
}

fn flushRect(dmg: *const abi.Rect, hint: u8) void {
    const d = display orelse return;
    if (dmg.w <= 0 or dmg.h <= 0) return;
    const r: abi.DisplayRect = .{ .x = @intCast(dmg.x), .y = @intCast(dmg.y), .w = @intCast(dmg.w), .h = @intCast(dmg.h) };
    const dh = if (hint == abi.k_ra8_widget_refresh_fast) abi.display_refresh_fast else abi.display_refresh_quality;
    _ = abi.display_flush(d, r, dh);
}

fn selfcheck(crc0: *u32, crc1: *u32) bool {
    _ = abi.fw_gfx_clear(col_clear);
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != root_n or dmg.w != fb_w or dmg.h != fb_h or hint != abi.k_ra8_widget_refresh_quality) return false;
    crc0.* = fbHash();

    if (!routeTouch(touch_ax, touch_y)) return false;
    if (btn_a.presses != 1 or !btn_a.pressed) return false;

    dmg = .{};
    hint = abi.k_ra8_widget_refresh_none;
    nd = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != 1 or dmg.y != title_h or dmg.h != body_h or hint != abi.k_ra8_widget_refresh_fast) return false;
    crc1.* = fbHash();
    return crc0.* != crc1.*;
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{ .console_baud = uart_baud };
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

    _ = abi.fw_gfx_clear(col_clear);
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) == abi.k_ra8_ok) flushRect(&dmg, hint);

    while (true) {
        const tx = if ((tick & 1) == 0) touch_ax else touch_bx;
        tick += 1;
        _ = routeTouch(tx, touch_y);
        var d2: abi.Rect = .{};
        var h2: u8 = abi.k_ra8_widget_refresh_none;
        var n2: u16 = 0;
        if (compose(&d2, &h2, &n2) == abi.k_ra8_ok) flushRect(&d2, h2);
        abi.ra8_delay_ms(frame_ms);
    }
}

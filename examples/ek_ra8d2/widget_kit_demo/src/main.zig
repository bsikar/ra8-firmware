//! Concrete fw_widget leaf widgets composited on the GLCDC panel.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const gfx = @import("fw_gfx");
const display_pal = @import("ra8_display_pal");
const fw_widget = @import("fw_widget");

const ek_ra8d2_timing: hal.glcdc.Timing = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

fn displayBindGfx(fb: *const display_pal.Fb) u16 {
    if (fb.pixels == null) return core.err.null_ptr;
    const gfx_fmt: u8 = switch (fb.pixfmt) {
        0 => 2,
        1 => 3,
        2, 3 => return core.err.not_supported,
        else => return core.err.invalid_arg,
    };
    const surf: gfx.BindSurface = .{
        .pixels = fb.pixels,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return gfx.abi.fw_gfx_init_surface(&surf);
}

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
    _ = gfx.abi.fw_gfx_rect(x, y, w, h, color, true);
}

fn paintText(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) void {
    _ = gfx.abi.fw_gfx_text_out(x, y, str, gfx.font_8x16, fg, bg);
}

fn paintSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) void {
    var pw: u32 = 0;
    var ph: u32 = 0;
    _ = gfx.abi.fw_gfx_text_size(str, gfx.font_8x16, &pw, &ph);
    out_w.* = @intCast(pw);
    out_h.* = @intCast(ph);
}

const paint_val: fw_widget.types.Paint = .{
    .user = null,
    .fill_rect = paintFill,
    .draw_text = paintText,
    .text_size = paintSize,
    .draw_text_face = null,
    .text_size_face = null,
    .draw_text_style = null,
    .text_size_style = null,
    .draw_line = null,
    .blit = null,
    .push_clip = null,
    .pop_clip = null,
    .fill_rect_alpha = null,
    .caps = null,
};

fn onButtonPress(_: *fw_widget.types.Widget) void {
    _ = fw_widget.core.fw_widget_invalidate(&root_kids[w_body], .fast);
}

var title: fw_widget.label.Label = .{
    .paint = &paint_val,
    .text = "widget_kit_demo",
    .fg = col_text,
    .bg = col_title_bg,
    .pad = pad_val,
    .alignment = .center,
    .face = .sans,
};

var footer: fw_widget.label.Label = .{
    .paint = &paint_val,
    .text = "label + button leaves on fw_widget_panel",
    .fg = col_dim,
    .bg = col_footer_bg,
    .pad = pad_val,
    .alignment = .left,
    .face = .sans,
};

var btn_a: fw_widget.button.Button = .{
    .paint = &paint_val,
    .text = "Prev",
    .on_press = onButtonPress,
    .fg = col_text,
    .face = col_btn_a,
    .face_pressed = col_btn_a_hi,
    .border = col_btn_brd,
    .pad = pad_val,
    .border_w = btn_border,
    .alignment = .center,
    .presses = 0,
    .pressed = false,
    .reserved = 0,
};

var btn_b: fw_widget.button.Button = .{
    .paint = &paint_val,
    .text = "Next",
    .on_press = onButtonPress,
    .fg = col_text,
    .face = col_btn_b,
    .face_pressed = col_btn_b_hi,
    .border = col_btn_brd,
    .pad = pad_val,
    .border_w = btn_border,
    .alignment = .center,
    .presses = 0,
    .pressed = false,
    .reserved = 0,
};

var root_kids: [root_n]fw_widget.types.Widget = .{ .{}, .{}, .{} };
var body_kids: [body_n]fw_widget.types.Widget = .{ .{}, .{} };
var body_scratch: [body_cap]fw_widget.core.Box = undefined;
var root_scratch: [root_cap]fw_widget.core.Box = undefined;

var body_panel: fw_widget.panel.Panel = .{
    .children = &body_kids,
    .box_scratch = @ptrCast(&body_scratch),
    .count = body_n,
    .box_cap = body_cap,
    .gap = btn_gap,
    .axis = .row,
    .pad = 0,
    .reserved = 0,
};
var root_panel: fw_widget.panel.Panel = .{
    .children = &root_kids,
    .box_scratch = @ptrCast(&root_scratch),
    .count = root_n,
    .box_cap = root_cap,
    .axis = .col,
    .gap = 0,
    .pad = 0,
    .reserved = 0,
};
var root: fw_widget.types.Widget = .{};
var display: ?*display_pal.Handle = null;
var tick: u32 = 0;

fn print(msg: []const u8) void {
    _ = board.abi.ra8_board_uart_console_write(msg.ptr, msg.len);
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
    if (fw_widget.label.fw_widget_label_init(&root_kids[w_title], &title) != core.err.ok) return false;
    root_kids[w_title].fixed = title_h;
    if (fw_widget.label.fw_widget_label_init(&root_kids[w_footer], &footer) != core.err.ok) return false;
    root_kids[w_footer].fixed = footer_h;
    if (fw_widget.button.fw_widget_button_init(&body_kids[w_btn_a], &btn_a) != core.err.ok) return false;
    body_kids[w_btn_a].flex = 1;
    body_kids[w_btn_a].action_id = act_a;
    if (fw_widget.button.fw_widget_button_init(&body_kids[w_btn_b], &btn_b) != core.err.ok) return false;
    body_kids[w_btn_b].flex = 1;
    body_kids[w_btn_b].action_id = act_b;
    if (fw_widget.panel.fw_widget_panel_init(&root_kids[w_body], &body_panel) != core.err.ok) return false;
    root_kids[w_body].flex = 1;
    return fw_widget.panel.fw_widget_panel_init(&root, &root_panel) == core.err.ok;
}

fn invalidateAll(refresh: fw_widget.types.Refresh) void {
    for (&root_kids) |*k| _ = fw_widget.core.fw_widget_invalidate(k, refresh);
}

fn compose(dmg: *fw_widget.types.Rect, hint: *fw_widget.types.Refresh, dirty: *u16) u16 {
    const frame: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = fb_w, .h = fb_h };
    return fw_widget.panel.fw_widget_panel_compose(&root, &frame, dmg, hint, dirty);
}

fn routeTouch(x: i32, y: i32) bool {
    const ev: fw_widget.types.Event = .{ .kind = .touch, .reserved = 0, .button_id = 0, .x = x, .y = y };
    const vt = root.vt orelse return false;
    const on_in = vt.on_input orelse return false;
    return on_in(&root, &ev);
}

const display_cfg: display_pal.Config = .{
    .iface = &display_pal.backend_lcd_ra8_glcdc,
    .framebuffer = &framebuffer_val,
    .framebuffer_bytes = @sizeOf(@TypeOf(framebuffer_val)),
    .width_px = fb_w,
    .height_px = fb_h,
    .pixfmt = 0,
    .panel_timing = &ek_ra8d2_timing,
};

fn panelUp() bool {
    display_pal.lcd.setBoardHooks(display_pal.lcd.LcdBoardHooks.fromStateless(
        board.abi.ra8_board_lcd_panel_power_on,
        board.abi.ra8_board_glcdc_init,
    ));
    if (display_pal.display_init(&display_cfg, &display) != core.err.ok or display == null) return false;
    var fb: display_pal.Fb = .{};
    if (display_pal.display_get_framebuffer(display, &fb) != core.err.ok) return false;
    if (fb.pixels != @as(?*anyopaque, @ptrCast(&framebuffer_val))) return false;
    return displayBindGfx(&fb) == core.err.ok;
}

fn flushRect(dmg: *const fw_widget.types.Rect, hint: fw_widget.types.Refresh) void {
    const d = display orelse return;
    if (dmg.w <= 0 or dmg.h <= 0) return;
    const r: display_pal.Rect = .{ .x = @intCast(dmg.x), .y = @intCast(dmg.y), .w = @intCast(dmg.w), .h = @intCast(dmg.h) };
    const dh: u8 = if (hint == .fast) 0 else 1;
    _ = display_pal.display_flush(d, r, dh);
}

fn selfcheck(crc0: *u32, crc1: *u32) bool {
    _ = gfx.abi.fw_gfx_clear(col_clear);
    invalidateAll(.quality);
    var dmg: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: fw_widget.types.Refresh = .none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) != core.err.ok) return false;
    if (nd != root_n or dmg.w != fb_w or dmg.h != fb_h or hint != .quality) return false;
    crc0.* = fbHash();

    if (!routeTouch(touch_ax, touch_y)) return false;
    if (btn_a.presses != 1 or !btn_a.pressed) return false;

    dmg = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    hint = .none;
    nd = 0;
    if (compose(&dmg, &hint, &nd) != core.err.ok) return false;
    if (nd != 1 or dmg.y != title_h or dmg.h != body_h or hint != .fast) return false;
    crc1.* = fbHash();
    return crc0.* != crc1.*;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{ .console_baud = uart_baud };
    var bout: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &bout) != core.err.ok) failHalt("widget-kit-demo: FAIL init\r\n");
    hal.isr.enableGlobals();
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

    _ = gfx.abi.fw_gfx_clear(col_clear);
    invalidateAll(.quality);
    var dmg: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: fw_widget.types.Refresh = .none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) == core.err.ok) flushRect(&dmg, hint);

    while (true) {
        const tx = if ((tick & 1) == 0) touch_ax else touch_bx;
        tick += 1;
        _ = routeTouch(tx, touch_y);
        var d2: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        var h2: fw_widget.types.Refresh = .none;
        var n2: u16 = 0;
        if (compose(&d2, &h2, &n2) == core.err.ok) flushRect(&d2, h2);
        core.time.delayMs(frame_ms);
    }
}

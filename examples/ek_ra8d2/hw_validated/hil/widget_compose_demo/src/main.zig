//! Nested ra8_widget tree composited on the live GLCDC panel.

const std = @import("std");
const abi = @import("widget_abi.zig");

const k_fb_w: u16 = 512;
const k_fb_h: u16 = 512;
const k_status_h: i16 = 44;
const k_footer_h: i16 = 28;
const k_pad: i32 = 8;
const k_line_h: i32 = 18;
const k_tile_gap: i16 = 6;

const k_col_clear: u32 = 0x000008;
const k_col_status_bg: u32 = 0x1E2A40;
const k_col_footer_bg: u32 = 0x14141A;
const k_col_left_bg: u32 = 0x102038;
const k_col_right_bg: u32 = 0x382414;
const k_col_text: u32 = 0xFFFFFF;
const k_col_dim: u32 = 0xA0A0B0;

const k_w_status: usize = 0;
const k_w_body: usize = 1;
const k_w_footer: usize = 2;
const k_root_n: u16 = 3;
const k_root_cap: u16 = 4;
const k_w_left: usize = 0;
const k_w_right: usize = 1;
const k_body_n: u16 = 2;
const k_body_cap: u16 = 3;

const k_uart_baud: u32 = 115200;
const k_frame_ms: u32 = 500;
const k_fnv_offset: u32 = 2166136261;
const k_fnv_prime: u32 = 16777619;

const WcStatusCtx = struct {
    frame: u32 = 0,
    renders: u32 = 0,
};

const WcTileCtx = struct {
    label: [*:0]const u8 = "",
    bg: u32 = 0,
    renders: u32 = 0,
};

var s_framebuffer: [@as(usize, k_fb_w) * k_fb_h]u16 align(64) = @splat(0);
var s_status: WcStatusCtx = .{};
var s_left: WcTileCtx = .{ .label = "Left widget", .bg = k_col_left_bg };
var s_right: WcTileCtx = .{ .label = "Right widget", .bg = k_col_right_bg };
var s_root_kids: [k_root_n]abi.Widget = .{ .{}, .{}, .{} };
var s_body_kids: [k_body_n]abi.Widget = .{ .{}, .{} };
var s_body_scratch: [k_body_cap]abi.Box = undefined;
var s_root_scratch: [k_root_cap]abi.Box = undefined;

var s_body_panel: abi.WidgetPanel = .{
    .children = &s_body_kids,
    .box_scratch = &s_body_scratch,
    .count = k_body_n,
    .box_cap = k_body_cap,
    .gap = k_tile_gap,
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

fn printUint(v_in: u32) void {
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    var v = v_in;
    if (v == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (v > 0 and n < 10) {
        buf[n] = @intCast('0' + (v % 10));
        n += 1;
        v /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        print(buf[n - 1 - i ..][0..1]);
    }
}

fn fbHash() u32 {
    var hsh: u32 = k_fnv_offset;
    for (std.mem.sliceAsBytes(&s_framebuffer)) |b| {
        hsh = (hsh ^ b) *% k_fnv_prime;
    }
    return hsh;
}

fn fmtFrame(buf: *[24]u8, frame_in: u32) [*:0]const u8 {
    const prefix = "frame=";
    @memcpy(buf[0..prefix.len], prefix);
    var pos: usize = prefix.len;
    var digits: [10]u8 = undefined;
    var n: usize = 0;
    var f = frame_in;
    if (f == 0) {
        digits[0] = '0';
        n = 1;
    }
    while (f > 0 and n < 10) {
        digits[n] = @intCast('0' + (f % 10));
        n += 1;
        f /= 10;
    }
    for (0..n) |i| {
        buf[pos] = digits[n - 1 - i];
        pos += 1;
    }
    buf[pos] = 0;
    return @ptrCast(buf);
}

fn statusRender(w_opt: ?*abi.Widget) callconv(.c) void {
    const w = w_opt orelse return;
    const st: *WcStatusCtx = @ptrCast(@alignCast(w.ctx orelse return));
    st.renders += 1;
    var fbuf: [24]u8 = undefined;
    const fstr = fmtFrame(&fbuf, st.frame);
    _ = abi.ra8_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, k_col_status_bg, true);
    const tx = w.rect.x + k_pad;
    _ = abi.ra8_gfx_text_out(tx, w.rect.y + k_pad, "widget-compose-demo  status bar", &abi.ra8_gfx_font_8x16, k_col_text, k_col_status_bg);
    _ = abi.ra8_gfx_text_out(tx, w.rect.y + k_pad + k_line_h, fstr, &abi.ra8_gfx_font_8x16, k_col_dim, k_col_status_bg);
}

fn tileRender(w_opt: ?*abi.Widget) callconv(.c) void {
    const w = w_opt orelse return;
    const t: *WcTileCtx = @ptrCast(@alignCast(w.ctx orelse return));
    t.renders += 1;
    _ = abi.ra8_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, t.bg, true);
    const tx = w.rect.x + k_pad;
    _ = abi.ra8_gfx_text_out(tx, w.rect.y + k_pad, t.label, &abi.ra8_gfx_font_8x16, k_col_text, t.bg);
    _ = abi.ra8_gfx_text_out(tx, w.rect.y + k_pad + 2 * k_line_h, "nested in the body panel", &abi.ra8_gfx_font_8x16, k_col_dim, t.bg);
}

fn footerRender(w_opt: ?*abi.Widget) callconv(.c) void {
    const w = w_opt orelse return;
    _ = abi.ra8_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, k_col_footer_bg, true);
    _ = abi.ra8_gfx_text_out(w.rect.x + k_pad, w.rect.y + @divTrunc(@as(i32, k_footer_h), 4), "ra8_widget_panel: nested tree, damage-tracked flush", &abi.ra8_gfx_font_8x16, k_col_dim, k_col_footer_bg);
}

const k_status_vt: abi.WidgetVtable = .{ .render = statusRender };
const k_tile_vt: abi.WidgetVtable = .{ .render = tileRender };
const k_footer_vt: abi.WidgetVtable = .{ .render = footerRender };

fn leafInit(w: *abi.Widget, vt: *const abi.WidgetVtable, ctx: ?*anyopaque, fixed: i16, flex: u16) void {
    w.* = .{ .vt = vt, .ctx = ctx, .fixed = fixed, .flex = flex, .visible = true };
}

fn buildTree() bool {
    leafInit(&s_body_kids[k_w_left], &k_tile_vt, &s_left, 0, 1);
    leafInit(&s_body_kids[k_w_right], &k_tile_vt, &s_right, 0, 1);
    leafInit(&s_root_kids[k_w_status], &k_status_vt, &s_status, k_status_h, 0);
    leafInit(&s_root_kids[k_w_footer], &k_footer_vt, null, k_footer_h, 0);
    if (abi.ra8_widget_panel_init(&s_root_kids[k_w_body], &s_body_panel) != abi.k_ra8_ok) return false;
    s_root_kids[k_w_body].flex = 1;
    return abi.ra8_widget_panel_init(&s_root, &s_root_panel) == abi.k_ra8_ok;
}

fn compose(dmg: *abi.Rect, hint: *u8, dirty: *u16) u32 {
    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = k_fb_w, .h = k_fb_h };
    return abi.ra8_widget_panel_compose(&s_root, &frame, dmg, hint, dirty);
}

fn invalidateAll(refresh: u8) void {
    for (&s_root_kids) |*k| _ = abi.ra8_widget_invalidate(k, refresh);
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

fn selfcheck(crc0: *u32, d0: *u16, crc1: *u32, d1: *u16) bool {
    s_left.renders = 0;
    s_right.renders = 0;
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != k_root_n or dmg.w != k_fb_w or dmg.h != k_fb_h or hint != abi.k_ra8_widget_refresh_quality) return false;
    if (s_left.renders != 1 or s_right.renders != 1) return false;
    crc0.* = fbHash();
    d0.* = nd;

    s_left.renders = 0;
    s_right.renders = 0;
    s_status.frame += 1;
    _ = abi.ra8_widget_invalidate(&s_root_kids[k_w_status], abi.k_ra8_widget_refresh_fast);
    dmg = .{};
    hint = abi.k_ra8_widget_refresh_none;
    nd = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != 1 or dmg.x != 0 or dmg.y != 0 or dmg.w != k_fb_w or dmg.h != k_status_h or hint != abi.k_ra8_widget_refresh_fast) return false;
    if (s_left.renders != 0 or s_right.renders != 0) return false;
    crc1.* = fbHash();
    d1.* = nd;
    return crc0.* != crc1.*;
}

export fn main() callconv(.c) void {
    const bcfg: abi.BringupCfg = .{ .console_baud = k_uart_baud };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) failHalt("widget-compose-demo: FAIL init\r\n");
    abi.ra8_isr_globals_enable();
    print("widget-compose-demo: boot\r\n");

    if (!panelUp()) failHalt("widget-compose-demo: FAIL panel\r\n");
    if (!buildTree()) failHalt("widget-compose-demo: FAIL tree\r\n");

    var crc0: u32 = 0;
    var crc1: u32 = 0;
    var d0: u16 = 0;
    var d1: u16 = 0;
    if (!selfcheck(&crc0, &d0, &crc1, &d1)) failHalt("widget-compose-demo: FAIL selfcheck\r\n");

    print("widget-compose-demo: dirty0=");
    printUint(d0);
    print(" crc0=");
    printHex(crc0);
    print(" dirty1=");
    printUint(d1);
    print(" crc1=");
    printHex(crc1);
    print(" flush=512x44 hint=fast PASS\r\n");

    _ = abi.ra8_gfx_clear(k_col_clear);
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) == abi.k_ra8_ok) flushRect(&dmg, hint);

    while (true) {
        s_status.frame += 1;
        _ = abi.ra8_widget_invalidate(&s_root_kids[k_w_status], abi.k_ra8_widget_refresh_fast);
        var d2: abi.Rect = .{};
        var h2: u8 = abi.k_ra8_widget_refresh_none;
        var n2: u16 = 0;
        if (compose(&d2, &h2, &n2) == abi.k_ra8_ok) flushRect(&d2, h2);
        abi.ra8_delay_ms(k_frame_ms);
    }
}

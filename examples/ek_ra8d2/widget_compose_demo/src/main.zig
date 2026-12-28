//! Nested fw_widget tree composited on the live GLCDC panel.

const std = @import("std");
const abi = @import("example_helpers").widget_api;

const fb_w: u16 = 512;
const fb_h: u16 = 512;
const status_h: i16 = 44;
const footer_h: i16 = 28;
const pad: i32 = 8;
const line_h: i32 = 18;
const tile_gap: i16 = 6;

const col_clear: u32 = 0x000008;
const col_status_bg: u32 = 0x1E2A40;
const col_footer_bg: u32 = 0x14141A;
const col_left_bg: u32 = 0x102038;
const col_right_bg: u32 = 0x382414;
const col_text: u32 = 0xFFFFFF;
const col_dim: u32 = 0xA0A0B0;

const w_status: usize = 0;
const w_body: usize = 1;
const w_footer: usize = 2;
const root_n: u16 = 3;
const root_cap: u16 = 4;
const w_left: usize = 0;
const w_right: usize = 1;
const body_n: u16 = 2;
const body_cap: u16 = 3;

const uart_baud: u32 = 115200;
const frame_ms: u32 = 500;
const fnv_offset: u32 = 2166136261;
const fnv_prime: u32 = 16777619;

const WcStatusCtx = struct {
    frame: u32 = 0,
    renders: u32 = 0,
};

const WcTileCtx = struct {
    label: [:0]const u8 = "",
    bg: u32 = 0,
    renders: u32 = 0,
};

var framebuffer_val: [@as(usize, fb_w) * fb_h]u16 align(64) = @splat(0);
var status: WcStatusCtx = .{};
var left: WcTileCtx = .{ .label = "Left widget", .bg = col_left_bg };
var right: WcTileCtx = .{ .label = "Right widget", .bg = col_right_bg };
var root_kids: [root_n]abi.Widget = .{ .{}, .{}, .{} };
var body_kids: [body_n]abi.Widget = .{ .{}, .{} };
var body_scratch: [body_cap]abi.Box = undefined;
var root_scratch: [root_cap]abi.Box = undefined;

var body_panel: abi.WidgetPanel = .{
    .children = &body_kids,
    .box_scratch = &body_scratch,
    .count = body_n,
    .box_cap = body_cap,
    .gap = tile_gap,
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
    var hsh: u32 = fnv_offset;
    for (std.mem.sliceAsBytes(&framebuffer_val)) |b| {
        hsh = (hsh ^ b) *% fnv_prime;
    }
    return hsh;
}

fn fmtFrame(buf: *[24]u8, frame_in: u32) [:0]const u8 {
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
    return buf[0..pos :0];
}

fn statusRender(w_opt: ?*abi.Widget) void {
    const w = w_opt orelse return;
    const st: *WcStatusCtx = @ptrCast(@alignCast(w.ctx orelse return));
    st.renders += 1;
    var fbuf: [24]u8 = undefined;
    const fstr = fmtFrame(&fbuf, st.frame);
    _ = abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, col_status_bg, true);
    const tx = w.rect.x + pad;
    _ = abi.fw_gfx_text_out(tx, w.rect.y + pad, "widget-compose-demo  status bar", &abi.fw_gfx_font_8x16, col_text, col_status_bg);
    _ = abi.fw_gfx_text_out(tx, w.rect.y + pad + line_h, fstr.ptr, &abi.fw_gfx_font_8x16, col_dim, col_status_bg);
}

fn tileRender(w_opt: ?*abi.Widget) void {
    const w = w_opt orelse return;
    const t: *WcTileCtx = @ptrCast(@alignCast(w.ctx orelse return));
    t.renders += 1;
    _ = abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, t.bg, true);
    const tx = w.rect.x + pad;
    _ = abi.fw_gfx_text_out(tx, w.rect.y + pad, t.label.ptr, &abi.fw_gfx_font_8x16, col_text, t.bg);
    _ = abi.fw_gfx_text_out(tx, w.rect.y + pad + 2 * line_h, "nested in the body panel", &abi.fw_gfx_font_8x16, col_dim, t.bg);
}

fn footerRender(w_opt: ?*abi.Widget) void {
    const w = w_opt orelse return;
    _ = abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, col_footer_bg, true);
    _ = abi.fw_gfx_text_out(w.rect.x + pad, w.rect.y + @divTrunc(@as(i32, footer_h), 4), "fw_widget_panel: nested tree, damage-tracked flush", &abi.fw_gfx_font_8x16, col_dim, col_footer_bg);
}

const status_vt: abi.WidgetVtable = .{ .render = statusRender };
const tile_vt: abi.WidgetVtable = .{ .render = tileRender };
const footer_vt: abi.WidgetVtable = .{ .render = footerRender };

fn leafInit(w: *abi.Widget, vt: *const abi.WidgetVtable, ctx: ?*anyopaque, fixed: i16, flex: u16) void {
    w.* = .{ .vt = vt, .ctx = ctx, .fixed = fixed, .flex = flex, .visible = true };
}

fn buildTree() bool {
    leafInit(&body_kids[w_left], &tile_vt, &left, 0, 1);
    leafInit(&body_kids[w_right], &tile_vt, &right, 0, 1);
    leafInit(&root_kids[w_status], &status_vt, &status, status_h, 0);
    leafInit(&root_kids[w_footer], &footer_vt, null, footer_h, 0);
    if (abi.fw_widget_panel_init(&root_kids[w_body], &body_panel) != abi.k_ra8_ok) return false;
    root_kids[w_body].flex = 1;
    return abi.fw_widget_panel_init(&root, &root_panel) == abi.k_ra8_ok;
}

fn compose(dmg: *abi.Rect, hint: *u8, dirty: *u16) u32 {
    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = fb_w, .h = fb_h };
    return abi.fw_widget_panel_compose(&root, &frame, dmg, hint, dirty);
}

fn invalidateAll(refresh: u8) void {
    for (&root_kids) |*k| _ = abi.fw_widget_invalidate(k, refresh);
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

fn selfcheck(crc0: *u32, d0: *u16, crc1: *u32, d1: *u16) bool {
    left.renders = 0;
    right.renders = 0;
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != root_n or dmg.w != fb_w or dmg.h != fb_h or hint != abi.k_ra8_widget_refresh_quality) return false;
    if (left.renders != 1 or right.renders != 1) return false;
    crc0.* = fbHash();
    d0.* = nd;

    left.renders = 0;
    right.renders = 0;
    status.frame += 1;
    _ = abi.fw_widget_invalidate(&root_kids[w_status], abi.k_ra8_widget_refresh_fast);
    dmg = .{};
    hint = abi.k_ra8_widget_refresh_none;
    nd = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != 1 or dmg.x != 0 or dmg.y != 0 or dmg.w != fb_w or dmg.h != status_h or hint != abi.k_ra8_widget_refresh_fast) return false;
    if (left.renders != 0 or right.renders != 0) return false;
    crc1.* = fbHash();
    d1.* = nd;
    return crc0.* != crc1.*;
}

pub fn main() void {
    const bcfg: abi.BringupCfg = .{ .console_baud = uart_baud };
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

    _ = abi.fw_gfx_clear(col_clear);
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) == abi.k_ra8_ok) flushRect(&dmg, hint);

    while (true) {
        status.frame += 1;
        _ = abi.fw_widget_invalidate(&root_kids[w_status], abi.k_ra8_widget_refresh_fast);
        var d2: abi.Rect = .{};
        var h2: u8 = abi.k_ra8_widget_refresh_none;
        var n2: u16 = 0;
        if (compose(&d2, &h2, &n2) == abi.k_ra8_ok) flushRect(&d2, h2);
        abi.ra8_delay_ms(frame_ms);
    }
}

//! Nested fw_widget tree composited on the live GLCDC panel.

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
var root_kids: [root_n]fw_widget.types.Widget = .{ .{}, .{}, .{} };
var body_kids: [body_n]fw_widget.types.Widget = .{ .{}, .{} };
var body_scratch: [body_cap]fw_widget.core.Box = undefined;
var root_scratch: [root_cap]fw_widget.core.Box = undefined;

var body_panel: fw_widget.panel.Panel = .{
    .children = &body_kids,
    .box_scratch = @ptrCast(&body_scratch),
    .count = body_n,
    .box_cap = body_cap,
    .gap = tile_gap,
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

fn statusRender(w: *fw_widget.types.Widget) void {
    const st: *WcStatusCtx = @ptrCast(@alignCast(w.ctx orelse return));
    st.renders += 1;
    var fbuf: [24]u8 = undefined;
    const fstr = fmtFrame(&fbuf, st.frame);
    _ = gfx.abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, col_status_bg, true);
    const tx = w.rect.x + pad;
    _ = gfx.abi.fw_gfx_text_out(tx, w.rect.y + pad, "widget-compose-demo  status bar", gfx.font_8x16, col_text, col_status_bg);
    _ = gfx.abi.fw_gfx_text_out(tx, w.rect.y + pad + line_h, fstr.ptr, gfx.font_8x16, col_dim, col_status_bg);
}

fn tileRender(w: *fw_widget.types.Widget) void {
    const t: *WcTileCtx = @ptrCast(@alignCast(w.ctx orelse return));
    t.renders += 1;
    _ = gfx.abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, t.bg, true);
    const tx = w.rect.x + pad;
    _ = gfx.abi.fw_gfx_text_out(tx, w.rect.y + pad, t.label.ptr, gfx.font_8x16, col_text, t.bg);
    _ = gfx.abi.fw_gfx_text_out(tx, w.rect.y + pad + 2 * line_h, "nested in the body panel", gfx.font_8x16, col_dim, t.bg);
}

fn footerRender(w: *fw_widget.types.Widget) void {
    _ = gfx.abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, col_footer_bg, true);
    _ = gfx.abi.fw_gfx_text_out(w.rect.x + pad, w.rect.y + @divTrunc(@as(i32, footer_h), 4), "fw_widget_panel: nested tree, damage-tracked flush", gfx.font_8x16, col_dim, col_footer_bg);
}

const status_vt: fw_widget.types.Vtable = .{ .render = statusRender, .measure = null, .on_input = null };
const tile_vt: fw_widget.types.Vtable = .{ .render = tileRender, .measure = null, .on_input = null };
const footer_vt: fw_widget.types.Vtable = .{ .render = footerRender, .measure = null, .on_input = null };

fn leafInit(w: *fw_widget.types.Widget, vt: *const fw_widget.types.Vtable, ctx: ?*anyopaque, fixed: i16, flex: u16) void {
    w.* = .{ .vt = vt, .ctx = ctx, .fixed = fixed, .flex = flex, .visible = true };
}

fn buildTree() bool {
    leafInit(&body_kids[w_left], &tile_vt, &left, 0, 1);
    leafInit(&body_kids[w_right], &tile_vt, &right, 0, 1);
    leafInit(&root_kids[w_status], &status_vt, &status, status_h, 0);
    leafInit(&root_kids[w_footer], &footer_vt, null, footer_h, 0);
    if (fw_widget.panel.fw_widget_panel_init(&root_kids[w_body], &body_panel) != core.err.ok) return false;
    root_kids[w_body].flex = 1;
    return fw_widget.panel.fw_widget_panel_init(&root, &root_panel) == core.err.ok;
}

fn compose(dmg: *fw_widget.types.Rect, hint: *fw_widget.types.Refresh, dirty: *u16) u16 {
    const frame: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = fb_w, .h = fb_h };
    return fw_widget.panel.fw_widget_panel_compose(&root, &frame, dmg, hint, dirty);
}

fn invalidateAll(refresh: fw_widget.types.Refresh) void {
    for (&root_kids) |*k| _ = fw_widget.core.fw_widget_invalidate(k, refresh);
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

fn selfcheck(crc0: *u32, d0: *u16, crc1: *u32, d1: *u16) bool {
    left.renders = 0;
    right.renders = 0;
    invalidateAll(.quality);
    var dmg: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: fw_widget.types.Refresh = .none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) != core.err.ok) return false;
    if (nd != root_n or dmg.w != fb_w or dmg.h != fb_h or hint != .quality) return false;
    if (left.renders != 1 or right.renders != 1) return false;
    crc0.* = fbHash();
    d0.* = nd;

    left.renders = 0;
    right.renders = 0;
    status.frame += 1;
    _ = fw_widget.core.fw_widget_invalidate(&root_kids[w_status], .fast);
    dmg = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    hint = .none;
    nd = 0;
    if (compose(&dmg, &hint, &nd) != core.err.ok) return false;
    if (nd != 1 or dmg.x != 0 or dmg.y != 0 or dmg.w != fb_w or dmg.h != status_h or hint != .fast) return false;
    if (left.renders != 0 or right.renders != 0) return false;
    crc1.* = fbHash();
    d1.* = nd;
    return crc0.* != crc1.*;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{ .console_baud = uart_baud };
    var bout: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &bout) != core.err.ok) failHalt("widget-compose-demo: FAIL init\r\n");
    hal.isr.enableGlobals();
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

    _ = gfx.abi.fw_gfx_clear(col_clear);
    invalidateAll(.quality);
    var dmg: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: fw_widget.types.Refresh = .none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) == core.err.ok) flushRect(&dmg, hint);

    while (true) {
        status.frame += 1;
        _ = fw_widget.core.fw_widget_invalidate(&root_kids[w_status], .fast);
        var d2: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        var h2: fw_widget.types.Refresh = .none;
        var n2: u16 = 0;
        if (compose(&d2, &h2, &n2) == core.err.ok) flushRect(&d2, h2);
        core.time.delayMs(frame_ms);
    }
}

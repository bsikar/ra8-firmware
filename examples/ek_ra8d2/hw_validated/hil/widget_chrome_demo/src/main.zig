//! Concrete ereader chrome widgets composited on the live GLCDC panel.

const std = @import("std");
const abi = @import("widget_abi.zig");

const k_fb_w: u16 = 512;
const k_fb_h: u16 = 512;
const k_status_h: i16 = 44;
const k_toolbar_h: i16 = 40;
const k_prog_h: i16 = 12;
const k_nav_h: i16 = 40;
const k_pad: i16 = 8;
const k_gap: i16 = 8;
const k_label_h: i16 = 18;
const k_bar_h: i16 = 6;
const k_count_w: i16 = 96;

const k_col_clear: u32 = 0x000008;
const k_col_paper: u32 = 0xF4F0E8;
const k_col_status: u32 = 0x1E2A40;
const k_col_toolbar: u32 = 0x14141A;
const k_col_field: u32 = 0x2A2A34;
const k_col_rule: u32 = 0x50607A;
const k_col_ink: u32 = 0x101018;
const k_col_dim: u32 = 0x808494;
const k_col_white: u32 = 0xFFFFFF;
const k_col_track: u32 = 0x303038;
const k_col_fill: u32 = 0xE0A020;
const k_col_nav: u32 = 0x14141A;

const k_w_status: usize = 0;
const k_w_toolbar: usize = 1;
const k_w_grid: usize = 2;
const k_w_prog: usize = 3;
const k_w_nav: usize = 4;
const k_root_n: u16 = 5;
const k_root_cap: u16 = 6;
const k_uart_baud: u32 = 115200;
const k_frame_ms: u32 = 500;
const k_fnv_offset: u32 = 2166136261;
const k_fnv_prime: u32 = 16777619;

var s_framebuffer: [@as(usize, k_fb_w) * k_fb_h]u16 align(64) = @splat(0);
var s_display: ?*anyopaque = null;
var s_clock: [6]u8 = .{ '0', 0, 0, 0, 0, 0 };
var s_clock_val: u32 = 0;

const s_books = [_]abi.WidgetBook{
    .{ .title = "Dune", .author = "Herbert", .cover = 0x806040, .percent = 42 },
    .{ .title = "1984", .author = "Orwell", .cover = 0x404060, .percent = 100 },
    .{ .title = "Solaris", .author = "Lem", .cover = 0x406050, .percent = 12 },
    .{ .title = "Neuromancer", .author = "Gibson", .cover = 0x604048, .percent = 70 },
};
const s_nav_items = [_][*:0]const u8{ "Library", "Store", "Settings" };

fn paintFill(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) callconv(.c) void {
    _ = abi.ra8_gfx_rect(x, y, w, h, color, true);
}

fn paintText(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) callconv(.c) void {
    _ = abi.ra8_gfx_text_out(x, y, str, &abi.ra8_gfx_font_8x16, fg, bg);
}

fn paintSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) callconv(.c) void {
    var w: u32 = 0;
    var h: u32 = 0;
    _ = abi.ra8_gfx_text_size(str, &abi.ra8_gfx_font_8x16, &w, &h);
    out_w.* = @intCast(w);
    out_h.* = @intCast(h);
}

const k_paint: abi.WidgetPaint = .{
    .fill_rect = paintFill,
    .draw_text = paintText,
    .text_size = paintSize,
};

var s_status: abi.WidgetStatusBar = .{
    .paint = &k_paint,
    .left = "widget-chrome-demo  Library",
    .right = @ptrCast(&s_clock),
    .bg = k_col_status,
    .fg = k_col_white,
    .fg_right = k_col_dim,
    .rule = k_col_rule,
    .pad = k_pad,
    .rule_h = 1,
};

var s_toolbar: abi.WidgetToolbar = .{
    .paint = &k_paint,
    .hint = "Search",
    .count = "4 books",
    .bg = k_col_toolbar,
    .field = k_col_field,
    .border = k_col_rule,
    .hint_fg = k_col_dim,
    .count_fg = k_col_dim,
    .pad = k_pad,
    .border_w = 1,
    .count_w = k_count_w,
};

var s_grid: abi.WidgetBookGrid = .{
    .paint = &k_paint,
    .books = &s_books,
    .bg = k_col_paper,
    .title_fg = k_col_ink,
    .author_fg = k_col_dim,
    .bar_track = k_col_track,
    .bar_fill = k_col_fill,
    .count = 4,
    .cols = 2,
    .pad = k_pad,
    .gap = k_gap,
    .label_h = k_label_h,
    .bar_h = k_bar_h,
};

var s_prog: abi.WidgetProgressBar = .{
    .paint = &k_paint,
    .track = k_col_track,
    .fill = k_col_fill,
    .value = 3,
    .total = 10,
};

var s_nav: abi.WidgetNavBar = .{
    .paint = &k_paint,
    .items = &s_nav_items,
    .bg = k_col_nav,
    .fg_active = k_col_white,
    .fg_muted = k_col_dim,
    .count = 3,
    .active = 0,
};

var s_root_kids: [k_root_n]abi.Widget = .{ .{}, .{}, .{}, .{}, .{} };
var s_root_scratch: [k_root_cap]abi.Box = undefined;
var s_root_panel: abi.WidgetPanel = .{
    .children = &s_root_kids,
    .box_scratch = &s_root_scratch,
    .count = k_root_n,
    .box_cap = k_root_cap,
    .axis = abi.k_ra8_widget_axis_col,
};
var s_root: abi.Widget = .{};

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

fn clockFmt() void {
    var v = s_clock_val;
    var tmp: [6]u8 = undefined;
    var n: usize = 0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0 and n < s_clock.len - 1) {
        tmp[n] = @intCast('0' + (v % 10));
        n += 1;
        v /= 10;
    }
    for (0..n) |i| s_clock[i] = tmp[n - 1 - i];
    s_clock[n] = 0;
}

fn leafInit(w: *abi.Widget, vt: *const abi.WidgetVtable, ctx: ?*anyopaque, fixed: i16, flex: u16) void {
    w.* = .{ .vt = vt, .ctx = ctx, .fixed = fixed, .flex = flex, .visible = true };
}

fn buildTree() bool {
    leafInit(&s_root_kids[k_w_status], abi.ra8_widget_status_bar_vtable(), &s_status, k_status_h, 0);
    leafInit(&s_root_kids[k_w_toolbar], abi.ra8_widget_toolbar_vtable(), &s_toolbar, k_toolbar_h, 0);
    leafInit(&s_root_kids[k_w_grid], abi.ra8_widget_book_grid_vtable(), &s_grid, 0, 1);
    leafInit(&s_root_kids[k_w_prog], abi.ra8_widget_progress_bar_vtable(), &s_prog, k_prog_h, 0);
    leafInit(&s_root_kids[k_w_nav], abi.ra8_widget_nav_bar_vtable(), &s_nav, k_nav_h, 0);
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
    invalidateAll(abi.k_ra8_widget_refresh_quality);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != k_root_n or dmg.w != k_fb_w or dmg.h != k_fb_h or hint != abi.k_ra8_widget_refresh_quality) return false;
    crc0.* = fbHash();
    d0.* = nd;

    s_clock_val += 1;
    clockFmt();
    _ = abi.ra8_widget_invalidate(&s_root_kids[k_w_status], abi.k_ra8_widget_refresh_fast);
    dmg = .{};
    hint = abi.k_ra8_widget_refresh_none;
    nd = 0;
    if (compose(&dmg, &hint, &nd) != abi.k_ra8_ok) return false;
    if (nd != 1 or dmg.x != 0 or dmg.y != 0 or dmg.w != k_fb_w or dmg.h != k_status_h or hint != abi.k_ra8_widget_refresh_fast) return false;
    crc1.* = fbHash();
    d1.* = nd;
    return crc0.* != crc1.*;
}

export fn main() callconv(.c) void {
    const bcfg: abi.BringupCfg = .{ .console_baud = k_uart_baud };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) failHalt("widget-chrome-demo: FAIL init\r\n");
    abi.ra8_isr_globals_enable();
    print("widget-chrome-demo: boot\r\n");

    if (!panelUp()) failHalt("widget-chrome-demo: FAIL panel\r\n");
    if (!buildTree()) failHalt("widget-chrome-demo: FAIL tree\r\n");

    var crc0: u32 = 0;
    var crc1: u32 = 0;
    var d0: u16 = 0;
    var d1: u16 = 0;
    if (!selfcheck(&crc0, &d0, &crc1, &d1)) failHalt("widget-chrome-demo: FAIL selfcheck\r\n");

    print("widget-chrome-demo: dirty0=");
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
        s_clock_val += 1;
        clockFmt();
        _ = abi.ra8_widget_invalidate(&s_root_kids[k_w_status], abi.k_ra8_widget_refresh_fast);
        var d2: abi.Rect = .{};
        var h2: u8 = abi.k_ra8_widget_refresh_none;
        var n2: u16 = 0;
        if (compose(&d2, &h2, &n2) == abi.k_ra8_ok) flushRect(&d2, h2);
        abi.ra8_delay_ms(k_frame_ms);
    }
}

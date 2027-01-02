//! Concrete ereader chrome widgets composited on the live GLCDC panel.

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
const toolbar_h: i16 = 40;
const prog_h: i16 = 12;
const nav_h: i16 = 40;
const pad_val: i16 = 8;
const gap_val: i16 = 8;
const label_h_val: i16 = 18;
const bar_h_val: i16 = 6;
const count_w_val: i16 = 96;

const col_clear: u32 = 0x000008;
const col_paper: u32 = 0xF4F0E8;
const col_status: u32 = 0x1E2A40;
const col_toolbar: u32 = 0x14141A;
const col_field: u32 = 0x2A2A34;
const col_rule: u32 = 0x50607A;
const col_ink: u32 = 0x101018;
const col_dim: u32 = 0x808494;
const col_white: u32 = 0xFFFFFF;
const col_track: u32 = 0x303038;
const col_fill: u32 = 0xE0A020;
const col_nav: u32 = 0x14141A;

const w_status: usize = 0;
const w_toolbar: usize = 1;
const w_grid: usize = 2;
const w_prog: usize = 3;
const w_nav: usize = 4;
const root_n: u16 = 5;
const root_cap: u16 = 6;
const uart_baud: u32 = 115200;
const frame_ms: u32 = 500;
const fnv_offset: u32 = 2166136261;
const fnv_prime: u32 = 16777619;

var framebuffer_val: [@as(usize, fb_w) * fb_h]u16 align(64) = @splat(0);
var display: ?*display_pal.Handle = null;
var clock: [6]u8 = .{ '0', 0, 0, 0, 0, 0 };
var clock_val: u32 = 0;

const books_val = [_]fw_widget.book.Book{
    .{ .title = "Dune", .author = "Herbert", .cover = 0x806040, .percent = 42 },
    .{ .title = "1984", .author = "Orwell", .cover = 0x404060, .percent = 100 },
    .{ .title = "Solaris", .author = "Lem", .cover = 0x406050, .percent = 12 },
    .{ .title = "Neuromancer", .author = "Gibson", .cover = 0x604048, .percent = 70 },
};
const nav_items = [_]?[*:0]const u8{ "Library", "Store", "Settings" };

fn paintFill(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    _ = gfx.abi.fw_gfx_rect(x, y, w, h, color, true);
}

fn paintText(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) void {
    _ = gfx.abi.fw_gfx_text_out(x, y, str, gfx.font_8x16, fg, bg);
}

fn paintSize(_: ?*anyopaque, str: [*:0]const u8, out_w: *i32, out_h: *i32) void {
    var w: u32 = 0;
    var h: u32 = 0;
    _ = gfx.abi.fw_gfx_text_size(str, gfx.font_8x16, &w, &h);
    out_w.* = @intCast(w);
    out_h.* = @intCast(h);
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

var status: fw_widget.status_bar.StatusBar = .{
    .paint = &paint_val,
    .left = "widget-chrome-demo  Library",
    .right = @ptrCast(&clock),
    .bg = col_status,
    .fg = col_white,
    .fg_right = col_dim,
    .rule = col_rule,
    .pad = pad_val,
    .rule_h = 1,
};

var toolbar: fw_widget.toolbar.Toolbar = .{
    .paint = &paint_val,
    .hint = "Search",
    .count = "4 books",
    .bg = col_toolbar,
    .field = col_field,
    .border = col_rule,
    .hint_fg = col_dim,
    .count_fg = col_dim,
    .pad = pad_val,
    .border_w = 1,
    .count_w = count_w_val,
    .on_search = null,
    .searches = 0,
};

var grid: fw_widget.book.BookGrid = .{
    .paint = &paint_val,
    .books = &books_val,
    .bg = col_paper,
    .title_fg = col_ink,
    .author_fg = col_dim,
    .bar_track = col_track,
    .bar_fill = col_fill,
    .count = 4,
    .cols = 2,
    .pad = pad_val,
    .gap = gap_val,
    .label_h = label_h_val,
    .bar_h = bar_h_val,
    .on_open = null,
    .selected = 0,
};

var prog: fw_widget.progress_bar.ProgressBar = .{
    .paint = &paint_val,
    .track = col_track,
    .fill = col_fill,
    .value = 3,
    .total = 10,
};

var nav: fw_widget.nav_bar.NavBar = .{
    .paint = &paint_val,
    .items = &nav_items,
    .bg = col_nav,
    .fg_active = col_white,
    .fg_muted = col_dim,
    .count = 3,
    .active = 0,
    .on_select = null,
    .selected = 0,
};

var root_kids: [root_n]fw_widget.types.Widget = .{ .{}, .{}, .{}, .{}, .{} };
var root_scratch: [root_cap]fw_widget.core.Box = undefined;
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

fn clockFmt() void {
    var v = clock_val;
    var tmp: [6]u8 = undefined;
    var n: usize = 0;
    if (v == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (v > 0 and n < clock.len - 1) {
        tmp[n] = @intCast('0' + (v % 10));
        n += 1;
        v /= 10;
    }
    for (0..n) |i| clock[i] = tmp[n - 1 - i];
    clock[n] = 0;
}

fn leafInit(w: *fw_widget.types.Widget, vt: *const fw_widget.types.Vtable, ctx: ?*anyopaque, fixed: i16, flex: u16) void {
    w.* = .{ .vt = vt, .ctx = ctx, .fixed = fixed, .flex = flex, .visible = true };
}

fn buildTree() bool {
    leafInit(&root_kids[w_status], fw_widget.status_bar.fw_widget_status_bar_vtable(), &status, status_h, 0);
    leafInit(&root_kids[w_toolbar], fw_widget.toolbar.fw_widget_toolbar_vtable(), &toolbar, toolbar_h, 0);
    leafInit(&root_kids[w_grid], fw_widget.book.fw_widget_book_grid_vtable(), &grid, 0, 1);
    leafInit(&root_kids[w_prog], fw_widget.progress_bar.fw_widget_progress_bar_vtable(), &prog, prog_h, 0);
    leafInit(&root_kids[w_nav], fw_widget.nav_bar.fw_widget_nav_bar_vtable(), &nav, nav_h, 0);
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
    invalidateAll(.quality);
    var dmg: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: fw_widget.types.Refresh = .none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) != core.err.ok) return false;
    if (nd != root_n or dmg.w != fb_w or dmg.h != fb_h or hint != .quality) return false;
    crc0.* = fbHash();
    d0.* = nd;

    clock_val += 1;
    clockFmt();
    _ = fw_widget.core.fw_widget_invalidate(&root_kids[w_status], .fast);
    dmg = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    hint = .none;
    nd = 0;
    if (compose(&dmg, &hint, &nd) != core.err.ok) return false;
    if (nd != 1 or dmg.x != 0 or dmg.y != 0 or dmg.w != fb_w or dmg.h != status_h or hint != .fast) return false;
    crc1.* = fbHash();
    d1.* = nd;
    return crc0.* != crc1.*;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{ .console_baud = uart_baud };
    var bout: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &bout) != core.err.ok) failHalt("widget-chrome-demo: FAIL init\r\n");
    hal.isr.enableGlobals();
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

    _ = gfx.abi.fw_gfx_clear(col_clear);
    invalidateAll(.quality);
    var dmg: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: fw_widget.types.Refresh = .none;
    var nd: u16 = 0;
    if (compose(&dmg, &hint, &nd) == core.err.ok) flushRect(&dmg, hint);

    while (true) {
        clock_val += 1;
        clockFmt();
        _ = fw_widget.core.fw_widget_invalidate(&root_kids[w_status], .fast);
        var d2: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        var h2: fw_widget.types.Refresh = .none;
        var n2: u16 = 0;
        if (compose(&d2, &h2, &n2) == core.err.ok) flushRect(&d2, h2);
        core.time.delayMs(frame_ms);
    }
}

//! Interactive fw_widget + fw_app launcher on the live GLCDC panel.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const gfx = @import("fw_gfx");
const display_pal = @import("ra8_display_pal");
const fw_widget = @import("fw_widget");
const fw_app = @import("fw_app");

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
const tabbar_h: i16 = 56;
const pad: i32 = 8;
const line_h: i32 = 18;
const tab_inset: i32 = 3;

const col_clear: u32 = 0x000008;
const col_status_bg: u32 = 0x1E2A40;
const col_tabbar_bg: u32 = 0x14141A;
const col_tab_on: u32 = 0x3060C0;
const col_tab_off: u32 = 0x303038;
const col_text: u32 = 0xFFFFFF;
const col_dim: u32 = 0xA0A0B0;
const col_lib_bg: u32 = 0x102038;
const col_rdr_bg: u32 = 0x382414;
const col_set_bg: u32 = 0x102818;

const app_library: u16 = 1;
const app_reader: u16 = 2;
const app_settings: u16 = 3;
const btn_prev: u16 = 1;
const btn_next: u16 = 2;
const w_status: usize = 0;
const w_content: usize = 1;
const w_tabbar: usize = 2;
const w_count: usize = 3;
const box_cap: usize = 4;

const uart_baud: u32 = 115200;
const frame_ms: u32 = 25;
const fnv_offset: u32 = 2166136261;
const fnv_prime: u32 = 16777619;
const ra8_pin_none: u16 = 65535;
const ra8_level_low: u8 = 0;
const ra8_board_sw1: u8 = 0;
const ra8_board_sw2: u8 = 1;

const WaContent = struct {
    title: [:0]const u8 = "",
    lines: []const [:0]const u8 = &.{},
    bg: u32 = 0,
};

const WaChrome = struct {
    reg: *fw_app.Registry,
};

const WaAppState = struct {
    widgets: [w_count]fw_widget.types.Widget = .{ .{}, .{}, .{} },
    content: WaContent = .{},
    enters: u32 = 0,
    leaves: u32 = 0,
};

var sw1_pin: u16 = ra8_pin_none;
var sw2_pin: u16 = ra8_pin_none;
var framebuffer_val: [@as(usize, fb_w) * fb_h]u16 align(64) = @splat(0);
var reg_val: fw_app.Registry = .{};
var slots: [app_settings]?*fw_app.App = .{ null, null, null };
var chrome: WaChrome = .{ .reg = &reg_val };
var library_val: WaAppState = .{};
var reader_val: WaAppState = .{};
var settings_val: WaAppState = .{};
var wd_request: i16 = fw_app.none_index;
var display: ?*display_pal.Handle = null;
var was_sw1: bool = false;
var was_sw2: bool = false;

const lib_lines = [_][:0]const u8{
    "The Time Machine        H. G. Wells",
    "Frankenstein            M. Shelley",
    "Pride and Prejudice     J. Austen",
    "Open with SW2; browse with SW1/SW2.",
};
const rdr_lines = [_][:0]const u8{
    "Chapter 1",
    "The Time Traveller (for so it will be",
    "convenient to speak of him) was",
    "expounding a recondite matter to us.",
    "                              page 1/214",
};
const set_lines = [_][:0]const u8{
    "Refresh cadence   fast (A2)",
    "Margins           normal",
    "Font              8x16 mono",
    "This app is removable (WA_APP_SETTINGS).",
};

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

fn activeName(reg: *const fw_app.Registry) [*:0]const u8 {
    var act: ?*fw_app.App = null;
    if (fw_app.fw_app_active(reg, &act) != core.err.ok) return "?";
    return (act orelse return "?").name orelse "?";
}

fn statusRender(w: *fw_widget.types.Widget) void {
    const ch: *const WaChrome = @ptrCast(@alignCast(w.ctx orelse return));
    _ = gfx.abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, col_status_bg, true);
    const tx = w.rect.x + pad;
    _ = gfx.abi.fw_gfx_text_out(tx, w.rect.y + pad, activeName(ch.reg), gfx.font_8x16, col_text, col_status_bg);
    _ = gfx.abi.fw_gfx_text_out(tx, w.rect.y + pad + line_h, "SW1 < prev    SW2 next >    tap a tab", gfx.font_8x16, col_dim, col_status_bg);
}

fn contentRender(w: *fw_widget.types.Widget) void {
    const c: *const WaContent = @ptrCast(@alignCast(w.ctx orelse return));
    _ = gfx.abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, c.bg, true);
    const tx = w.rect.x + pad;
    var ty = w.rect.y + pad;
    _ = gfx.abi.fw_gfx_text_out(tx, ty, c.title.ptr, gfx.font_8x16, col_text, c.bg);
    ty += line_h + line_h;
    for (c.lines) |line| {
        _ = gfx.abi.fw_gfx_text_out(tx, ty, line.ptr, gfx.font_8x16, col_dim, c.bg);
        ty += line_h;
    }
}

fn tabbarRender(w: *fw_widget.types.Widget) void {
    const ch: *const WaChrome = @ptrCast(@alignCast(w.ctx orelse return));
    var n: u16 = 0;
    if (fw_app.fw_app_count(ch.reg, &n) != core.err.ok or n == 0) return;
    _ = gfx.abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, col_tabbar_bg, true);
    const tabw = @divTrunc(w.rect.w, @as(i32, n));
    for (0..n) |i| {
        var app: ?*fw_app.App = null;
        if (fw_app.fw_app_at(ch.reg, @intCast(i), &app) != core.err.ok) continue;
        const ap = app orelse continue;
        const cx = w.rect.x + @as(i32, @intCast(i)) * tabw;
        const on = (@as(i32, @intCast(i)) == ch.reg.active);
        const fill = if (on) col_tab_on else col_tab_off;
        _ = gfx.abi.fw_gfx_rect(cx + tab_inset, w.rect.y + tab_inset, tabw - 2 * tab_inset, w.rect.h - 2 * tab_inset, fill, true);
        _ = gfx.abi.fw_gfx_text_out(cx + pad, w.rect.y + @divTrunc(w.rect.h, 2) - @divTrunc(line_h, 2), ap.name orelse "", gfx.font_8x16, col_text, fill);
    }
}

fn tabbarOnInput(w: *fw_widget.types.Widget, ev: *const fw_widget.types.Event) bool {
    if (ev.kind != .touch) return false;
    const ch: *const WaChrome = @ptrCast(@alignCast(w.ctx orelse return false));
    var n: u16 = 0;
    if (fw_app.fw_app_count(ch.reg, &n) != core.err.ok or n == 0) return false;
    const tabw = @divTrunc(w.rect.w, @as(i32, n));
    if (tabw <= 0) return false;
    const col = @divTrunc(ev.x - w.rect.x, tabw);
    if (col < 0 or col >= @as(i32, n)) return false;
    var app: ?*fw_app.App = null;
    if (fw_app.fw_app_at(ch.reg, @intCast(col), &app) != core.err.ok) return false;
    const req: *volatile i16 = &wd_request;
    req.* = @intCast((app orelse return false).id);
    return true;
}

const status_vt: fw_widget.types.Vtable = .{ .render = statusRender, .measure = null, .on_input = null };
const content_vt: fw_widget.types.Vtable = .{ .render = contentRender, .measure = null, .on_input = null };
const tabbar_vt: fw_widget.types.Vtable = .{ .measure = null, .render = tabbarRender, .on_input = tabbarOnInput };

fn neighborId(dir: i32) i16 {
    var n: u16 = 0;
    if (fw_app.fw_app_count(&reg_val, &n) != core.err.ok or n == 0) return fw_app.none_index;
    var cur: i32 = reg_val.active;
    if (cur < 0) cur = 0;
    const nx: u16 = @intCast(@mod(cur + dir + @as(i32, n), @as(i32, n)));
    var app: ?*fw_app.App = null;
    if (fw_app.fw_app_at(&reg_val, nx, &app) != core.err.ok) return fw_app.none_index;
    return @intCast((app orelse return fw_app.none_index).id);
}

fn appOnInput(a: *fw_app.App, ev_raw: *const fw_app.WidgetEvent) bool {
    const ev: *const fw_widget.types.Event = @ptrCast(@alignCast(ev_raw));
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return false));
    if (ev.kind == .button) {
        const dir: i32 = if (ev.button_id == btn_prev) -1 else if (ev.button_id == btn_next) 1 else return false;
        const req: *volatile i16 = &wd_request;
        req.* = neighborId(dir);
        return true;
    }
    var handled = false;
    _ = fw_widget.core.fw_widget_dispatch(&st.widgets, w_count, ev, &handled);
    return handled;
}

fn appRender(a: *const fw_app.App) void {
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    var scratch: [box_cap]fw_widget.core.Box = undefined;
    const frame: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = fb_w, .h = fb_h };
    _ = gfx.abi.fw_gfx_clear(col_clear);
    _ = fw_widget.core.fw_widget_layout_stack(&st.widgets, w_count, &frame, .col, 0, 0, &scratch, box_cap);
    for (0..w_count) |i| {
        _ = fw_widget.core.fw_widget_invalidate(&st.widgets[i], .quality);
    }
    _ = fw_widget.core.fw_widget_render_dirty(&st.widgets, w_count);
}

fn appEnter(a: *fw_app.App) void {
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    st.enters += 1;
}

fn appLeave(a: *fw_app.App) void {
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    st.leaves += 1;
}

const app_vt: fw_app.Vtable = .{
    .on_enter = appEnter,
    .render = appRender,
    .on_input = appOnInput,
    .on_leave = appLeave,
};

fn stateInit(st: *WaAppState, title: [:0]const u8, lines: []const [:0]const u8, bg: u32) void {
    st.content = .{ .title = title, .lines = lines, .bg = bg };
    st.enters = 0;
    st.leaves = 0;
    st.widgets[w_status] = .{ .vt = &status_vt, .ctx = &chrome, .fixed = status_h, .visible = true };
    st.widgets[w_content] = .{ .vt = &content_vt, .ctx = &st.content, .flex = 1, .visible = true };
    st.widgets[w_tabbar] = .{ .vt = &tabbar_vt, .ctx = &chrome, .fixed = tabbar_h, .visible = true };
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

fn flushFull() void {
    const d = display orelse return;
    _ = display_pal.display_flush(d, display_pal.display_full_rect(d), 1);
}

fn swPressed(pin: u16) bool {
    var level: u8 = 1;
    const pins = hal.abi.ra8_pin_interface_default();
    const rd = pins.read.?;
    if (rd(pins.ctx, pin, &level) != core.err.ok) return false;
    return level == ra8_level_low;
}

fn routeButton(btn: u16) void {
    const ev: fw_widget.types.Event = .{ .kind = .button, .reserved = 0, .button_id = btn, .x = 0, .y = 0 };
    var handled = false;
    _ = fw_app.fw_app_route_input(&reg_val, @ptrCast(&ev), &handled);
}

fn pollButtons() void {
    const sw1 = swPressed(sw1_pin);
    const sw2 = swPressed(sw2_pin);
    const f1 = sw1 and !was_sw1;
    const f2 = sw2 and !was_sw2;
    was_sw1 = sw1;
    was_sw2 = sw2;
    if (f1) routeButton(btn_prev);
    if (f2) routeButton(btn_next);
}

fn serviceRequest() void {
    const req: *volatile i16 = &wd_request;
    const want = req.*;
    req.* = fw_app.none_index;
    if (want == fw_app.none_index) return;
    var act: ?*fw_app.App = null;
    _ = fw_app.fw_app_active(&reg_val, &act);
    if (act) |ap| {
        if (ap.id == @as(u16, @intCast(want))) return;
    }
    if (fw_app.fw_app_launch(&reg_val, @intCast(want)) == core.err.ok) {
        _ = fw_app.fw_app_render(&reg_val);
        flushFull();
    }
}

fn registerApps(library: *fw_app.App, reader: *fw_app.App, settings: *fw_app.App) bool {
    stateInit(&library_val, "Library", &lib_lines, col_lib_bg);
    stateInit(&reader_val, "Reader", &rdr_lines, col_rdr_bg);
    stateInit(&settings_val, "Settings", &set_lines, col_set_bg);
    library.* = .{ .vt = &app_vt, .ctx = &library_val, .id = app_library, .name = "Library" };
    reader.* = .{ .vt = &app_vt, .ctx = &reader_val, .id = app_reader, .name = "Reader" };
    settings.* = .{ .vt = &app_vt, .ctx = &settings_val, .id = app_settings, .name = "Settings", .removable = true };
    return fw_app.fw_app_registry_init(&reg_val, &slots, slots.len) == core.err.ok and
        fw_app.fw_app_register(&reg_val, library) == core.err.ok and
        fw_app.fw_app_register(&reg_val, reader) == core.err.ok and
        fw_app.fw_app_register(&reg_val, settings) == core.err.ok;
}

fn selfcheck(out_lib: *u32, out_rdr: *u32) bool {
    if (fw_app.fw_app_launch(&reg_val, app_library) != core.err.ok) return false;
    _ = fw_app.fw_app_render(&reg_val);
    const lib = fbHash();
    if (fw_app.fw_app_launch(&reg_val, app_reader) != core.err.ok) return false;
    _ = fw_app.fw_app_render(&reg_val);
    const rdr = fbHash();
    if (lib == rdr or library_val.leaves != 1 or reader_val.enters != 1 or library_val.enters != 1) return false;

    const tb = &reader_val.widgets[w_tabbar];
    var n: u16 = 0;
    if (fw_app.fw_app_count(&reg_val, &n) != core.err.ok or n == 0) return false;
    const tabw = @divTrunc(tb.rect.w, @as(i32, n));
    const tev: fw_widget.types.Event = .{
        .kind = .touch,
        .reserved = 0,
        .button_id = 0,
        .x = tb.rect.x + @divTrunc(tabw, 2),
        .y = tb.rect.y + @divTrunc(tb.rect.h, 2),
    };
    const req: *volatile i16 = &wd_request;
    req.* = fw_app.none_index;
    var handled = false;
    _ = fw_app.fw_app_route_input(&reg_val, @ptrCast(&tev), &handled);
    if (!handled or req.* != app_library) return false;

    _ = fw_widget.core.fw_widget_invalidate(&reader_val.widgets[w_status], .fast);
    var dmg: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: fw_widget.types.Refresh = .none;
    var nd: u16 = 0;
    _ = fw_widget.core.fw_widget_damage(&reader_val.widgets, w_count, &dmg, &hint, &nd);
    if (nd != 1 or dmg.h != status_h or hint != .fast) return false;

    out_lib.* = lib;
    out_rdr.* = rdr;
    return true;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{ .console_baud = uart_baud };
    var bout: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &bout) != core.err.ok) failHalt("widget-app-demo: FAIL init\r\n");
    _ = board.switches.pin(ra8_board_sw1, &sw1_pin);
    _ = board.switches.pin(ra8_board_sw2, &sw2_pin);
    _ = board.switches.init(ra8_board_sw1);
    _ = board.switches.init(ra8_board_sw2);
    hal.isr.enableGlobals();
    print("widget-app-demo: boot\r\n");

    if (!panelUp()) failHalt("widget-app-demo: FAIL panel\r\n");

    var library: fw_app.App = .{};
    var reader: fw_app.App = .{};
    var settings: fw_app.App = .{};
    if (!registerApps(&library, &reader, &settings)) failHalt("widget-app-demo: FAIL register\r\n");

    var lib_crc: u32 = 0;
    var rdr_crc: u32 = 0;
    if (!selfcheck(&lib_crc, &rdr_crc)) failHalt("widget-app-demo: FAIL selfcheck\r\n");

    var n: u16 = 0;
    _ = fw_app.fw_app_count(&reg_val, &n);
    print("widget-app-demo: apps=");
    printUint(n);
    print(" lib=");
    printHex(lib_crc);
    print(" rdr=");
    printHex(rdr_crc);
    print(" route=ok flush=512x44 hint=fast PASS\r\n");

    const req: *volatile i16 = &wd_request;
    req.* = fw_app.none_index;
    _ = fw_app.fw_app_launch(&reg_val, app_library);
    _ = fw_app.fw_app_render(&reg_val);
    flushFull();

    while (true) {
        pollButtons();
        serviceRequest();
        core.time.delayMs(frame_ms);
    }
}

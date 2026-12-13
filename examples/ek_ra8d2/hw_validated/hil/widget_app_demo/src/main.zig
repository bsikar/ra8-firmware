//! Interactive ra8_widget + ra8_app launcher on the live GLCDC panel.

const std = @import("std");
const abi = @import("widget_abi.zig");

const k_fb_w: u16 = 512;
const k_fb_h: u16 = 512;
const k_status_h: i16 = 44;
const k_tabbar_h: i16 = 56;
const k_pad: i32 = 8;
const k_line_h: i32 = 18;
const k_tab_inset: i32 = 3;

const k_col_clear: u32 = 0x000008;
const k_col_status_bg: u32 = 0x1E2A40;
const k_col_tabbar_bg: u32 = 0x14141A;
const k_col_tab_on: u32 = 0x3060C0;
const k_col_tab_off: u32 = 0x303038;
const k_col_text: u32 = 0xFFFFFF;
const k_col_dim: u32 = 0xA0A0B0;
const k_col_lib_bg: u32 = 0x102038;
const k_col_rdr_bg: u32 = 0x382414;
const k_col_set_bg: u32 = 0x102818;

const k_app_library: u16 = 1;
const k_app_reader: u16 = 2;
const k_app_settings: u16 = 3;
const k_btn_prev: u16 = 1;
const k_btn_next: u16 = 2;
const k_w_status: usize = 0;
const k_w_content: usize = 1;
const k_w_tabbar: usize = 2;
const k_w_count: usize = 3;
const k_box_cap: usize = 4;

const k_uart_baud: u32 = 115200;
const k_frame_ms: u32 = 25;
const k_fnv_offset: u32 = 2166136261;
const k_fnv_prime: u32 = 16777619;
const k_ra8_pin_none: u16 = 65535;
const k_ra8_level_low: u8 = 0;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_board_sw2: u8 = 1;

const WaContent = struct {
    title: [*:0]const u8 = "",
    lines: []const [*:0]const u8 = &.{},
    bg: u32 = 0,
};

const WaChrome = struct {
    reg: *abi.AppRegistry,
};

const WaAppState = struct {
    widgets: [k_w_count]abi.Widget = .{ .{}, .{}, .{} },
    content: WaContent = .{},
    enters: u32 = 0,
    leaves: u32 = 0,
};

var s_sw1_pin: u16 = k_ra8_pin_none;
var s_sw2_pin: u16 = k_ra8_pin_none;
var s_framebuffer: [@as(usize, k_fb_w) * k_fb_h]u16 align(64) = @splat(0);
var s_reg: abi.AppRegistry = .{};
var s_slots: [k_app_settings]?*abi.App = .{ null, null, null };
var s_chrome: WaChrome = .{ .reg = &s_reg };
var s_library: WaAppState = .{};
var s_reader: WaAppState = .{};
var s_settings: WaAppState = .{};
var g_wd_request: i16 = abi.k_ra8_app_none;
var s_display: ?*anyopaque = null;
var s_was_sw1: bool = false;
var s_was_sw2: bool = false;

const k_lib_lines = [_][*:0]const u8{
    "The Time Machine        H. G. Wells",
    "Frankenstein            M. Shelley",
    "Pride and Prejudice     J. Austen",
    "Open with SW2; browse with SW1/SW2.",
};
const k_rdr_lines = [_][*:0]const u8{
    "Chapter 1",
    "The Time Traveller (for so it will be",
    "convenient to speak of him) was",
    "expounding a recondite matter to us.",
    "                              page 1/214",
};
const k_set_lines = [_][*:0]const u8{
    "Refresh cadence   fast (A2)",
    "Margins           normal",
    "Font              8x16 mono",
    "This app is removable (WA_APP_SETTINGS).",
};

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

fn activeName(reg: *const abi.AppRegistry) [*:0]const u8 {
    var act: ?*abi.App = null;
    if (abi.ra8_app_active(reg, &act) != abi.k_ra8_ok) return "?";
    return (act orelse return "?").name orelse "?";
}

fn statusRender(w_opt: ?*abi.Widget) callconv(.c) void {
    const w = w_opt orelse return;
    const ch: *const WaChrome = @ptrCast(@alignCast(w.ctx orelse return));
    _ = abi.ra8_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, k_col_status_bg, true);
    const tx = w.rect.x + k_pad;
    _ = abi.ra8_gfx_text_out(tx, w.rect.y + k_pad, activeName(ch.reg), &abi.ra8_gfx_font_8x16, k_col_text, k_col_status_bg);
    _ = abi.ra8_gfx_text_out(tx, w.rect.y + k_pad + k_line_h, "SW1 < prev    SW2 next >    tap a tab", &abi.ra8_gfx_font_8x16, k_col_dim, k_col_status_bg);
}

fn contentRender(w_opt: ?*abi.Widget) callconv(.c) void {
    const w = w_opt orelse return;
    const c: *const WaContent = @ptrCast(@alignCast(w.ctx orelse return));
    _ = abi.ra8_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, c.bg, true);
    const tx = w.rect.x + k_pad;
    var ty = w.rect.y + k_pad;
    _ = abi.ra8_gfx_text_out(tx, ty, c.title, &abi.ra8_gfx_font_8x16, k_col_text, c.bg);
    ty += k_line_h + k_line_h;
    for (c.lines) |line| {
        _ = abi.ra8_gfx_text_out(tx, ty, line, &abi.ra8_gfx_font_8x16, k_col_dim, c.bg);
        ty += k_line_h;
    }
}

fn tabbarRender(w_opt: ?*abi.Widget) callconv(.c) void {
    const w = w_opt orelse return;
    const ch: *const WaChrome = @ptrCast(@alignCast(w.ctx orelse return));
    var n: u16 = 0;
    if (abi.ra8_app_count(ch.reg, &n) != abi.k_ra8_ok or n == 0) return;
    _ = abi.ra8_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, k_col_tabbar_bg, true);
    const tabw = @divTrunc(w.rect.w, @as(i32, n));
    for (0..n) |i| {
        var app: ?*abi.App = null;
        if (abi.ra8_app_at(ch.reg, @intCast(i), &app) != abi.k_ra8_ok) continue;
        const ap = app orelse continue;
        const cx = w.rect.x + @as(i32, @intCast(i)) * tabw;
        const on = (@as(i32, @intCast(i)) == ch.reg.active);
        const fill = if (on) k_col_tab_on else k_col_tab_off;
        _ = abi.ra8_gfx_rect(cx + k_tab_inset, w.rect.y + k_tab_inset, tabw - 2 * k_tab_inset, w.rect.h - 2 * k_tab_inset, fill, true);
        _ = abi.ra8_gfx_text_out(cx + k_pad, w.rect.y + @divTrunc(w.rect.h, 2) - @divTrunc(k_line_h, 2), ap.name orelse "", &abi.ra8_gfx_font_8x16, k_col_text, fill);
    }
}

fn tabbarOnInput(w_opt: ?*abi.Widget, ev: *const abi.WidgetEvent) callconv(.c) bool {
    const w = w_opt orelse return false;
    if (ev.kind != abi.k_ra8_widget_ev_touch) return false;
    const ch: *const WaChrome = @ptrCast(@alignCast(w.ctx orelse return false));
    var n: u16 = 0;
    if (abi.ra8_app_count(ch.reg, &n) != abi.k_ra8_ok or n == 0) return false;
    const tabw = @divTrunc(w.rect.w, @as(i32, n));
    if (tabw <= 0) return false;
    const col = @divTrunc(ev.x - w.rect.x, tabw);
    if (col < 0 or col >= @as(i32, n)) return false;
    var app: ?*abi.App = null;
    if (abi.ra8_app_at(ch.reg, @intCast(col), &app) != abi.k_ra8_ok) return false;
    const req: *volatile i16 = &g_wd_request;
    req.* = @intCast((app orelse return false).id);
    return true;
}

const k_status_vt: abi.WidgetVtable = .{ .render = statusRender };
const k_content_vt: abi.WidgetVtable = .{ .render = contentRender };
const k_tabbar_vt: abi.WidgetVtable = .{ .render = tabbarRender, .on_input = tabbarOnInput };

fn neighborId(dir: i32) i16 {
    var n: u16 = 0;
    if (abi.ra8_app_count(&s_reg, &n) != abi.k_ra8_ok or n == 0) return abi.k_ra8_app_none;
    var cur: i32 = s_reg.active;
    if (cur < 0) cur = 0;
    const nx: u16 = @intCast(@mod(cur + dir + @as(i32, n), @as(i32, n)));
    var app: ?*abi.App = null;
    if (abi.ra8_app_at(&s_reg, nx, &app) != abi.k_ra8_ok) return abi.k_ra8_app_none;
    return @intCast((app orelse return abi.k_ra8_app_none).id);
}

fn appOnInput(a_opt: ?*abi.App, ev: *const abi.WidgetEvent) callconv(.c) bool {
    const a = a_opt orelse return false;
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return false));
    if (ev.kind == abi.k_ra8_widget_ev_button) {
        const dir: i32 = if (ev.button_id == k_btn_prev) -1 else if (ev.button_id == k_btn_next) 1 else return false;
        const req: *volatile i16 = &g_wd_request;
        req.* = neighborId(dir);
        return true;
    }
    var handled = false;
    _ = abi.ra8_widget_dispatch(&st.widgets, k_w_count, ev, &handled);
    return handled;
}

fn appRender(a_opt: ?*const abi.App) callconv(.c) void {
    const a = a_opt orelse return;
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    var scratch: [k_box_cap]abi.Box = undefined;
    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = k_fb_w, .h = k_fb_h };
    _ = abi.ra8_gfx_clear(k_col_clear);
    _ = abi.ra8_widget_layout_stack(&st.widgets, k_w_count, &frame, abi.k_ra8_widget_axis_col, 0, 0, &scratch, k_box_cap);
    for (0..k_w_count) |i| {
        _ = abi.ra8_widget_invalidate(&st.widgets[i], abi.k_ra8_widget_refresh_quality);
    }
    _ = abi.ra8_widget_render_dirty(&st.widgets, k_w_count);
}

fn appEnter(a_opt: ?*abi.App) callconv(.c) void {
    const a = a_opt orelse return;
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    st.enters += 1;
}

fn appLeave(a_opt: ?*abi.App) callconv(.c) void {
    const a = a_opt orelse return;
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    st.leaves += 1;
}

const k_app_vt: abi.AppVtable = .{
    .on_enter = appEnter,
    .render = appRender,
    .on_input = appOnInput,
    .on_leave = appLeave,
};

fn stateInit(st: *WaAppState, title: [*:0]const u8, lines: []const [*:0]const u8, bg: u32) void {
    st.content = .{ .title = title, .lines = lines, .bg = bg };
    st.enters = 0;
    st.leaves = 0;
    st.widgets[k_w_status] = .{ .vt = &k_status_vt, .ctx = &s_chrome, .fixed = k_status_h, .visible = true };
    st.widgets[k_w_content] = .{ .vt = &k_content_vt, .ctx = &st.content, .flex = 1, .visible = true };
    st.widgets[k_w_tabbar] = .{ .vt = &k_tabbar_vt, .ctx = &s_chrome, .fixed = k_tabbar_h, .visible = true };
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

fn flushFull() void {
    const d = s_display orelse return;
    _ = abi.display_flush(d, abi.display_full_rect(d), abi.k_display_refresh_quality);
}

fn swPressed(pin: u16) bool {
    var level: u8 = 1;
    const pins = abi.ra8_pin_interface_default();
    const rd = pins.read orelse return false;
    if (rd(pins.ctx, pin, &level) != abi.k_ra8_ok) return false;
    return level == k_ra8_level_low;
}

fn routeButton(btn: u16) void {
    const ev: abi.WidgetEvent = .{ .kind = abi.k_ra8_widget_ev_button, .button_id = btn };
    var handled = false;
    _ = abi.ra8_app_route_input(&s_reg, &ev, &handled);
}

fn pollButtons() void {
    const sw1 = swPressed(s_sw1_pin);
    const sw2 = swPressed(s_sw2_pin);
    const f1 = sw1 and !s_was_sw1;
    const f2 = sw2 and !s_was_sw2;
    s_was_sw1 = sw1;
    s_was_sw2 = sw2;
    if (f1) routeButton(k_btn_prev);
    if (f2) routeButton(k_btn_next);
}

fn serviceRequest() void {
    const req: *volatile i16 = &g_wd_request;
    const want = req.*;
    req.* = abi.k_ra8_app_none;
    if (want == abi.k_ra8_app_none) return;
    var act: ?*abi.App = null;
    _ = abi.ra8_app_active(&s_reg, &act);
    if (act) |ap| {
        if (ap.id == @as(u16, @intCast(want))) return;
    }
    if (abi.ra8_app_launch(&s_reg, @intCast(want)) == abi.k_ra8_ok) {
        _ = abi.ra8_app_render(&s_reg);
        flushFull();
    }
}

fn registerApps(library: *abi.App, reader: *abi.App, settings: *abi.App) bool {
    stateInit(&s_library, "Library", &k_lib_lines, k_col_lib_bg);
    stateInit(&s_reader, "Reader", &k_rdr_lines, k_col_rdr_bg);
    stateInit(&s_settings, "Settings", &k_set_lines, k_col_set_bg);
    library.* = .{ .vt = &k_app_vt, .ctx = &s_library, .id = k_app_library, .name = "Library" };
    reader.* = .{ .vt = &k_app_vt, .ctx = &s_reader, .id = k_app_reader, .name = "Reader" };
    settings.* = .{ .vt = &k_app_vt, .ctx = &s_settings, .id = k_app_settings, .name = "Settings", .removable = true };
    return abi.ra8_app_registry_init(&s_reg, &s_slots, s_slots.len) == abi.k_ra8_ok and
        abi.ra8_app_register(&s_reg, library) == abi.k_ra8_ok and
        abi.ra8_app_register(&s_reg, reader) == abi.k_ra8_ok and
        abi.ra8_app_register(&s_reg, settings) == abi.k_ra8_ok;
}

fn selfcheck(out_lib: *u32, out_rdr: *u32) bool {
    if (abi.ra8_app_launch(&s_reg, k_app_library) != abi.k_ra8_ok) return false;
    _ = abi.ra8_app_render(&s_reg);
    const lib = fbHash();
    if (abi.ra8_app_launch(&s_reg, k_app_reader) != abi.k_ra8_ok) return false;
    _ = abi.ra8_app_render(&s_reg);
    const rdr = fbHash();
    if (lib == rdr or s_library.leaves != 1 or s_reader.enters != 1 or s_library.enters != 1) return false;

    const tb = &s_reader.widgets[k_w_tabbar];
    var n: u16 = 0;
    if (abi.ra8_app_count(&s_reg, &n) != abi.k_ra8_ok or n == 0) return false;
    const tabw = @divTrunc(tb.rect.w, @as(i32, n));
    const tev: abi.WidgetEvent = .{
        .kind = abi.k_ra8_widget_ev_touch,
        .x = tb.rect.x + @divTrunc(tabw, 2),
        .y = tb.rect.y + @divTrunc(tb.rect.h, 2),
    };
    const req: *volatile i16 = &g_wd_request;
    req.* = abi.k_ra8_app_none;
    var handled = false;
    _ = abi.ra8_app_route_input(&s_reg, &tev, &handled);
    if (!handled or req.* != k_app_library) return false;

    _ = abi.ra8_widget_invalidate(&s_reader.widgets[k_w_status], abi.k_ra8_widget_refresh_fast);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var nd: u16 = 0;
    _ = abi.ra8_widget_damage(&s_reader.widgets, k_w_count, &dmg, &hint, &nd);
    if (nd != 1 or dmg.h != k_status_h or hint != abi.k_ra8_widget_refresh_fast) return false;

    out_lib.* = lib;
    out_rdr.* = rdr;
    return true;
}

export fn main() callconv(.c) void {
    const bcfg: abi.BringupCfg = .{ .console_baud = k_uart_baud };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) failHalt("widget-app-demo: FAIL init\r\n");
    _ = abi.ra8_board_sw_pin(k_ra8_board_sw1, &s_sw1_pin);
    _ = abi.ra8_board_sw_pin(k_ra8_board_sw2, &s_sw2_pin);
    _ = abi.ra8_board_sw_init(k_ra8_board_sw1);
    _ = abi.ra8_board_sw_init(k_ra8_board_sw2);
    abi.ra8_isr_globals_enable();
    print("widget-app-demo: boot\r\n");

    if (!panelUp()) failHalt("widget-app-demo: FAIL panel\r\n");

    var library: abi.App = .{};
    var reader: abi.App = .{};
    var settings: abi.App = .{};
    if (!registerApps(&library, &reader, &settings)) failHalt("widget-app-demo: FAIL register\r\n");

    var lib_crc: u32 = 0;
    var rdr_crc: u32 = 0;
    if (!selfcheck(&lib_crc, &rdr_crc)) failHalt("widget-app-demo: FAIL selfcheck\r\n");

    var n: u16 = 0;
    _ = abi.ra8_app_count(&s_reg, &n);
    print("widget-app-demo: apps=");
    printUint(n);
    print(" lib=");
    printHex(lib_crc);
    print(" rdr=");
    printHex(rdr_crc);
    print(" route=ok flush=512x44 hint=fast PASS\r\n");

    const req: *volatile i16 = &g_wd_request;
    req.* = abi.k_ra8_app_none;
    _ = abi.ra8_app_launch(&s_reg, k_app_library);
    _ = abi.ra8_app_render(&s_reg);
    flushFull();

    while (true) {
        pollButtons();
        serviceRequest();
        abi.ra8_delay_ms(k_frame_ms);
    }
}

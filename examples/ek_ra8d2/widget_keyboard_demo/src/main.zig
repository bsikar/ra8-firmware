//! On-screen keyboard widget driven against fw_keyboard engine and GLCDC LCD.

const k_uart_chan: u8 = 8;
const k_uart_baud: u32 = 115200;
const k_frame_x: i32 = 0;
const k_frame_y: i32 = 160;
const k_frame_w: i32 = 1024;
const k_frame_h: i32 = 440;
const k_panel_w: u16 = 1024;
const k_panel_h: u16 = 600;
const k_kid_count: usize = 1;
const k_box_cap: usize = 2;
const k_glyph_w: i32 = 8;
const k_glyph_h: i32 = 16;
const k_bg: u32 = 0x00202020;
const k_key_face: u32 = 0x00404040;
const k_key_border: u32 = 0x00101010;
const k_key_fg: u32 = 0x00FFFFFF;
const k_border_w: i16 = 2;
const k_off_grid: i32 = 10000;
const k_settle_ms: u32 = 20;
const k_frame_ms: u32 = 50;
const k_col_hdr_bg: u32 = 0x001A2332;
const k_col_hdr_line: u32 = 0x003A7BD5;
const k_col_hdr_title: u32 = 0x0000D2FF;
const k_col_hdr_sub: u32 = 0x008899A6;
const k_col_box_bg: u32 = 0x002B394E;
const k_col_box_brd: u32 = 0x004A6B95;
const k_col_box_text: u32 = 0x0000FFCC;
const k_col_pass_bg: u32 = 0x00103A20;
const k_col_pass_brd: u32 = 0x0028A745;
const k_col_pass_text: u32 = 0x004CD964;
const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 259;
const k_ra8_err_not_supported: u16 = 263;
const k_ra8_err_null_ptr: u16 = 1284;
const k_display_pixfmt_rgb565: u8 = 0;
const k_display_pixfmt_rgb888: u8 = 1;
const k_display_pixfmt_grey4: u8 = 2;
const k_display_pixfmt_grey1: u8 = 3;
const k_display_refresh_quality: u8 = 1;
const k_ra8_gfx_format_rgb565: u8 = 2;
const k_ra8_gfx_format_rgb888: u8 = 3;
const k_ra8_widget_ev_touch: u8 = 0;
const k_ra8_widget_refresh_none: u8 = 0;
const k_ra8_widget_refresh_quality: u8 = 2;
const k_ra8_widget_axis_col: u8 = 0;
const k_ra8_widget_key_no_hit: u8 = 255;
const k_ra8_kbd_no_hit: u8 = 255;
const k_ra8_kbd_key_char: u8 = 0;
const k_ra8_kbd_key_space: u8 = 1;
const k_ra8_kbd_key_backspace: u8 = 2;
const k_ra8_kbd_key_enter: u8 = 3;
const k_ra8_kbd_key_shift: u8 = 4;
const k_ra8_kbd_key_layer: u8 = 5;

const Ra8Err = u16;
const DisplayHandle = opaque {};
const FwGfxFont = gfx.font.Font;
const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const Ra8IoStream = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const FwUiRect = extern struct { x: i32 = 0, y: i32 = 0, w: i32 = 0, h: i32 = 0 };
const Ra8KbdKey = kbd.Key;
const Ra8KbdLayout = kbd.Layout;
const Ra8KbdText = kbd.Text;
const FwWidgetEvent = extern struct { kind: u8 = 0, reserved: u8 = 0, button_id: u16 = 0, x: i32 = 0, y: i32 = 0 };
const FwWidgetVtable = extern struct { measure: ?*const anyopaque = null, render: ?*const anyopaque = null, on_input: ?*const anyopaque = null };
const FwWidget = extern struct { vt: ?*const FwWidgetVtable = null, ctx: ?*anyopaque = null, rect: FwUiRect = .{}, fixed: i16 = 0, flex: u16 = 0, action_id: u16 = 0, refresh: u8 = 0, visible: bool = false, dirty: bool = false };
const FwWidgetPaint = extern struct {
    user: ?*anyopaque = null,
    fill_rect: ?*const fn (?*anyopaque, i32, i32, i32, i32, u32) void = null,
    draw_text: ?*const fn (?*anyopaque, i32, i32, [*:0]const u8, u32, u32) void = null,
    text_size: ?*const fn (?*anyopaque, ?[*:0]const u8, ?*i32, ?*i32) void = null,
    draw_text_face: ?*const anyopaque = null,
    text_size_face: ?*const anyopaque = null,
    draw_text_style: ?*const anyopaque = null,
    text_size_style: ?*const anyopaque = null,
    draw_line: ?*const anyopaque = null,
    blit: ?*const anyopaque = null,
    push_clip: ?*const anyopaque = null,
    pop_clip: ?*const anyopaque = null,
    fill_rect_alpha: ?*const anyopaque = null,
    caps: ?*const anyopaque = null,
};
const FwWidgetKeyInfo = extern struct { rect: FwUiRect = .{}, label: ?[*:0]const u8 = null, glyph: u8 = 0, pad0: u8 = 0, pad1: u16 = 0 };
const FwWidgetKeyboardOps = extern struct {
    user: ?*anyopaque = null,
    count: ?*const fn (?*anyopaque) u8 = null,
    key_info: ?*const fn (?*anyopaque, u8, ?*FwWidgetKeyInfo) void = null,
    hit: ?*const fn (?*anyopaque, i32, i32) u8 = null,
    apply: ?*const fn (?*anyopaque, u8) bool = null,
};
const FwWidgetKeyboard = extern struct {
    paint: ?*const FwWidgetPaint = null,
    ops: ?*const FwWidgetKeyboardOps = null,
    on_commit: ?*const fn (?*FwWidget) void = null,
    bg: u32 = 0,
    key_face: u32 = 0,
    key_border: u32 = 0,
    key_fg: u32 = 0,
    border_w: i16 = 0,
    reserved: u16 = 0,
    focused_field: ?*FwWidget = null,
    damage: FwUiRect = .{},
};
const FwBox = extern struct { raw: [48]u8 align(4) = @splat(0) };
const FwWidgetPanel = extern struct {
    children: ?[*]FwWidget = null,
    box_scratch: ?[*]FwBox = null,
    count: u16 = 0,
    box_cap: u16 = 0,
    gap: i16 = 0,
    pad: i16 = 0,
    axis: u8 = 0,
    reserved: u8 = 0,
    paint: ?*const FwWidgetPaint = null,
    bg: u32 = 0,
};
const DisplayFbCfg = extern struct { pixels: ?*anyopaque = null, bytes: u32 = 0, width_px: u16 = 0, height_px: u16 = 0, pixfmt: u8 = 0 };
const DisplayFb = extern struct { pixels: ?*anyopaque = null, width_px: u16 = 0, height_px: u16 = 0, stride_bytes: u32 = 0, pixfmt: u8 = 0 };
const DisplayRect = extern struct { x: u16 = 0, y: u16 = 0, w: u16 = 0, h: u16 = 0 };
const Ra8GlcdcTiming = extern struct { h_active: u16, h_front: u16, h_back: u16, h_sync: u16, v_active: u16, v_front: u16, v_back: u16, v_sync: u16 };
const FwGfxSurface = extern struct { pixels: ?*anyopaque = null, w: u16 = 0, h: u16 = 0, stride_bytes: u32 = 0, fmt: u8 = 0 };

const fw_gfx_font_8x16 = gfx.font.font_8x16;
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");
const display_pal = @import("ra8_display_pal");
const gfx = @import("fw_gfx");
const kbd = @import("fw_keyboard");
const fw_widget = @import("fw_widget");

const ra8_log_init = core.log.init;
inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) Ra8Err {
    return board.bringup.run(@ptrCast(cfg), @ptrCast(out));
}
inline fn ra8_board_console_stream(out: *Ra8IoStream) Ra8Err {
    return board.console_stream.open(@ptrCast(out));
}
inline fn ra8_io_log_attach(s: *Ra8IoStream) Ra8Err {
    return io.abi.ra8_io_log_attach(@ptrCast(s));
}
inline fn ra8_io_stream_puts(s: *Ra8IoStream, str: [*:0]const u8) Ra8Err {
    return io.abi.ra8_io_stream_puts(@ptrCast(s), str);
}
const ra8_sci_flush = hal.abi.ra8_sci_flush;
const ra8_delay_ms = core.time.delayMs;
const ra8_sdramc_init = hal.abi.ra8_sdramc_init;
inline fn display_pal_bind_glcdc(out: *?*DisplayHandle, fb: *const DisplayFbCfg, timing: *const Ra8GlcdcTiming) Ra8Err {
    return display_pal.abi.display_pal_bind_glcdc(@ptrCast(out), @ptrCast(fb), @ptrCast(timing));
}
inline fn display_get_framebuffer(d: ?*const DisplayHandle, out: *DisplayFb) Ra8Err {
    return display_pal.abi.display_get_framebuffer(@ptrCast(@alignCast(d)), @ptrCast(out));
}
inline fn display_flush(d: ?*const DisplayHandle, rect: DisplayRect, hint: u8) Ra8Err {
    return display_pal.abi.display_flush(@ptrCast(@alignCast(d)), .{ .x = rect.x, .y = rect.y, .w = rect.w, .h = rect.h }, hint);
}
inline fn display_full_rect(d: ?*const DisplayHandle) DisplayRect {
    const r = display_pal.abi.display_full_rect(@ptrCast(@alignCast(d)));
    return .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
}
inline fn fw_gfx_init_surface(s: *const FwGfxSurface) Ra8Err {
    return gfx.abi.fw_gfx_init_surface(@ptrCast(s));
}
const fw_gfx_clear = gfx.abi.fw_gfx_clear;
const fw_gfx_rect = gfx.abi.fw_gfx_rect;
inline fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const FwGfxFont, fg_color: u32, bg_color: u32) Ra8Err {
    return gfx.abi.fw_gfx_text_out(x, y, str, @ptrCast(font), fg_color, bg_color);
}
fn ra8_kbd_text_init(t: *Ra8KbdText) Ra8Err {
    kbd.textInit(t);
    return k_ra8_ok;
}
fn ra8_kbd_layout_init(kb: *Ra8KbdLayout, frame: *const FwUiRect) Ra8Err {
    const r: kbd.Rect = .{ .x = frame.x, .y = frame.y, .w = frame.w, .h = frame.h };
    kbd.layoutInit(kb, &r) catch return 0x103;
    return k_ra8_ok;
}
fn ra8_kbd_hit(kb: *const Ra8KbdLayout, px: i32, py: i32) u8 {
    return kbd.hit(kb, px, py) orelse k_ra8_kbd_no_hit;
}
fn ra8_kbd_key_glyph(kb: *const Ra8KbdLayout, key_idx: u8) u8 {
    return kbd.keyGlyph(kb, key_idx);
}
fn ra8_kbd_apply(t: *Ra8KbdText, kb: *Ra8KbdLayout, key_idx: u8) Ra8Err {
    kbd.apply(t, kb, key_idx);
    return k_ra8_ok;
}
fn fw_widget_keyboard_vtable() ?*const FwWidgetVtable {
    return @ptrCast(fw_widget.keyboard.fw_widget_keyboard_vtable());
}
fn fw_widget_keyboard_init(w: *FwWidget, k: *FwWidgetKeyboard) Ra8Err {
    return fw_widget.keyboard.fw_widget_keyboard_init(@ptrCast(w), @ptrCast(k));
}
fn fw_widget_panel_init(w: *FwWidget, panel: *FwWidgetPanel) Ra8Err {
    return fw_widget.panel.fw_widget_panel_init(@ptrCast(w), @ptrCast(panel));
}
fn fw_widget_panel_compose(panel_w: *FwWidget, frame: *const FwUiRect, out_damage: *FwUiRect, out_hint: *u8, out_count: *u16) Ra8Err {
    var hint_val: fw_widget.types.Refresh = .none;
    const rc = fw_widget.panel.fw_widget_panel_compose(@ptrCast(panel_w), @ptrCast(frame), @ptrCast(out_damage), &hint_val, out_count);
    out_hint.* = @backingInt(hint_val);
    return rc;
}
fn fw_widget_dispatch(widgets: [*]FwWidget, count: u16, ev: *const FwWidgetEvent, out_handled: *bool) Ra8Err {
    return fw_widget.core.fw_widget_dispatch(@ptrCast(widgets), count, @ptrCast(ev), out_handled);
}
fn fw_widget_invalidate(w: *FwWidget, refresh: u8) Ra8Err {
    return fw_widget.core.fw_widget_invalidate(@ptrCast(w), @fromBackingInt(@intCast(refresh)));
}

const k_panel_timing = Ra8GlcdcTiming{ .h_active = k_panel_w, .h_front = 160, .h_back = 160, .h_sync = 4, .v_active = k_panel_h, .v_front = 12, .v_back = 23, .v_sync = 3 };
var s_framebuffer: [@as(usize, k_panel_w) * @as(usize, k_panel_h)]u16 align(64) linksection(".sdram_data") = @splat(0);
var s_display: ?*DisplayHandle = null;
var s_fb: DisplayFb = .{};
var s_uart: Ra8IoStream = .{};
var s_kb: Ra8KbdLayout = .{};
var s_text: Ra8KbdText = .{};
var s_fills: u32 = 0;
var s_texts: u32 = 0;
var s_commits: u32 = 0;
var s_kids: [k_kid_count]FwWidget = @splat(.{});
var s_scratch: [k_box_cap]FwBox = @splat(.{});
var s_root: FwWidget = .{};

comptime {
    if (@sizeOf(Ra8KbdLayout) != 820 or @sizeOf(FwWidget) != 36 or @sizeOf(FwWidgetPaint) != 56 or @sizeOf(FwWidgetKeyboard) != 52 or @sizeOf(FwWidgetPanel) != 28) {
        @compileError("widget/keyboard ABI size mismatch");
    }
}

fn printStr(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn wkdFill(_: ?*anyopaque, x: i32, y: i32, w: i32, h: i32, color: u32) void {
    _ = fw_gfx_rect(x, y, w, h, color, true);
    s_fills += 1;
}

fn wkdText(_: ?*anyopaque, x: i32, y: i32, str: [*:0]const u8, fg: u32, bg: u32) void {
    _ = fw_gfx_text_out(x, y, str, &fw_gfx_font_8x16, fg, bg);
    s_texts += 1;
}

fn wkdTextSize(_: ?*anyopaque, str: ?[*:0]const u8, out_w: ?*i32, out_h: ?*i32) void {
    const ow = out_w orelse return;
    const oh = out_h orelse return;
    var len: usize = 0;
    if (str) |s| while (s[len] != 0) : (len += 1) {};
    ow.* = @as(i32, @intCast(len)) * k_glyph_w;
    oh.* = k_glyph_h;
}

const k_wkd_paint = FwWidgetPaint{ .fill_rect = wkdFill, .draw_text = wkdText, .text_size = wkdTextSize };

fn wkdOpsCount(user: ?*anyopaque) u8 {
    const kb: *const Ra8KbdLayout = @ptrCast(@alignCast(user orelse return 0));
    return kb.count;
}

fn wkdSpecialLabel(kind: u8) ?[*:0]const u8 {
    return switch (kind) {
        k_ra8_kbd_key_space => "SPACE",
        k_ra8_kbd_key_backspace => "DEL",
        k_ra8_kbd_key_enter => "GO",
        k_ra8_kbd_key_shift => "SHIFT",
        k_ra8_kbd_key_layer => "123",
        else => null,
    };
}

fn wkdOpsKeyInfo(user: ?*anyopaque, idx: u8, out_opt: ?*FwWidgetKeyInfo) void {
    const out = out_opt orelse return;
    out.* = .{};
    const kb: *const Ra8KbdLayout = @ptrCast(@alignCast(user orelse return));
    if (idx >= kb.count) return;
    const r = kb.keys[idx].rect;
    out.rect = .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
    const glyph = ra8_kbd_key_glyph(kb, idx);
    out.glyph = glyph;
    out.label = if (glyph == 0) wkdSpecialLabel(kb.keys[idx].kind) else null;
}

fn wkdOpsHit(user: ?*anyopaque, x: i32, y: i32) u8 {
    const kb: *const Ra8KbdLayout = @ptrCast(@alignCast(user orelse return k_ra8_widget_key_no_hit));
    const hit = ra8_kbd_hit(kb, x, y);
    return if (hit == k_ra8_kbd_no_hit) k_ra8_widget_key_no_hit else hit;
}

fn wkdOpsApply(user: ?*anyopaque, idx: u8) bool {
    const kb: *Ra8KbdLayout = @ptrCast(@alignCast(user orelse return false));
    _ = ra8_kbd_apply(&s_text, kb, idx);
    return s_text.committed;
}

var s_ops = FwWidgetKeyboardOps{ .user = &s_kb, .count = wkdOpsCount, .key_info = wkdOpsKeyInfo, .hit = wkdOpsHit, .apply = wkdOpsApply };
fn wkdOnCommit(_: ?*FwWidget) void {
    s_commits += 1;
}
var s_kbd = FwWidgetKeyboard{ .paint = &k_wkd_paint, .ops = &s_ops, .on_commit = wkdOnCommit, .bg = k_bg, .key_face = k_key_face, .key_border = k_key_border, .key_fg = k_key_fg, .border_w = k_border_w };
var s_root_panel = FwWidgetPanel{ .children = &s_kids, .box_scratch = &s_scratch, .count = k_kid_count, .box_cap = k_box_cap, .axis = k_ra8_widget_axis_col };

fn wkdCompose(dmg: *FwUiRect, hint: *u8, dirty: *u16) Ra8Err {
    const frame = FwUiRect{ .x = k_frame_x, .y = k_frame_y, .w = k_frame_w, .h = k_frame_h };
    return fw_widget_panel_compose(&s_root, &frame, dmg, hint, dirty);
}

fn wkdKeyOfChar(ch: u8) u8 {
    for (s_kb.keys[0..s_kb.count], 0..) |k, i| if (k.kind == k_ra8_kbd_key_char and k.ch_lower == ch) return @intCast(i);
    return k_ra8_kbd_no_hit;
}

fn wkdKeyOfKind(kind: u8) u8 {
    for (s_kb.keys[0..s_kb.count], 0..) |k, i| if (k.kind == kind) return @intCast(i);
    return k_ra8_kbd_no_hit;
}

fn wkdTapRootKey(idx: u8) bool {
    if (idx >= s_kb.count) return false;
    const r = s_kb.keys[idx].rect;
    const ev = FwWidgetEvent{ .kind = k_ra8_widget_ev_touch, .x = r.x + @divTrunc(r.w, 2), .y = r.y + @divTrunc(r.h, 2) };
    var handled = false;
    if (fw_widget_dispatch(@ptrCast(&s_root), 1, &ev, &handled) != k_ra8_ok) return false;
    return handled;
}

fn wkdTapOffGrid(out_handled: *bool) Ra8Err {
    const ev = FwWidgetEvent{ .kind = k_ra8_widget_ev_touch, .x = k_off_grid, .y = k_off_grid };
    return fw_widget_dispatch(@ptrCast(&s_root), 1, &ev, out_handled);
}

fn cstrEq(buf: []const u8, literal: []const u8) bool {
    var i: usize = 0;
    while (i < buf.len and buf[i] != 0) : (i += 1) {}
    if (i != literal.len) return false;
    for (buf[0..i], literal) |a, b| if (a != b) return false;
    return true;
}

fn displayBindGfx(fb: *const DisplayFb) Ra8Err {
    if (fb.pixels == null) return k_ra8_err_null_ptr;
    const fmt: u8 = switch (fb.pixfmt) {
        k_display_pixfmt_rgb565 => k_ra8_gfx_format_rgb565,
        k_display_pixfmt_rgb888 => k_ra8_gfx_format_rgb888,
        k_display_pixfmt_grey4, k_display_pixfmt_grey1 => return k_ra8_err_not_supported,
        else => return k_ra8_err_invalid_arg,
    };
    const surface = FwGfxSurface{ .pixels = fb.pixels, .w = fb.width_px, .h = fb.height_px, .stride_bytes = fb.stride_bytes, .fmt = fmt };
    return fw_gfx_init_surface(&surface);
}

fn runKeyboardLegs() Ra8Err {
    var err = ra8_kbd_text_init(&s_text);
    if (err != k_ra8_ok) return err;
    err = fw_widget_keyboard_init(&s_kids[0], &s_kbd);
    if (err != k_ra8_ok) return err;
    s_kids[0].flex = 1;
    err = fw_widget_panel_init(&s_root, &s_root_panel);
    if (err != k_ra8_ok) return err;
    if (s_kids[0].vt != fw_widget_keyboard_vtable() or s_kids[0].ctx != @as(*anyopaque, &s_kbd) or !s_kids[0].visible) {
        printStr("widget_keyboard_demo: leg 1 bind FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    var dmg = FwUiRect{};
    var hint: u8 = k_ra8_widget_refresh_none;
    var dirty: u16 = 0;
    err = fw_widget_invalidate(&s_kids[0], k_ra8_widget_refresh_quality);
    if (err != k_ra8_ok) return err;
    err = wkdCompose(&dmg, &hint, &dirty);
    if (err != k_ra8_ok) return err;
    if (dirty != 1 or dmg.w <= 0 or dmg.h <= 0) {
        printStr("widget_keyboard_demo: leg 2 layout FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    const kbd_rect = s_kids[0].rect;
    err = ra8_kbd_layout_init(&s_kb, &kbd_rect);
    if (err != k_ra8_ok) return err;
    s_fills = 0;
    s_texts = 0;
    err = fw_widget_invalidate(&s_kids[0], k_ra8_widget_refresh_quality);
    if (err != k_ra8_ok) return err;
    err = wkdCompose(&dmg, &hint, &dirty);
    if (err != k_ra8_ok) return err;
    if (s_kb.count == 0 or s_fills < (@as(u32, s_kb.count) + 1) or s_texts == 0 or hint != k_ra8_widget_refresh_quality) {
        printStr("widget_keyboard_demo: leg 2 paint FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    const k_r = wkdKeyOfChar('r');
    const k_a = wkdKeyOfChar('a');
    const k_b = wkdKeyOfChar('b');
    if (k_r >= s_kb.count or k_a >= s_kb.count or k_b >= s_kb.count) {
        printStr("widget_keyboard_demo: leg 3 key lookup FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    if (!wkdTapRootKey(k_r) or !wkdTapRootKey(k_a)) {
        printStr("widget_keyboard_demo: leg 3 route FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    if (s_text.len != 2 or !cstrEq(&s_text.buf, "ra")) {
        printStr("widget_keyboard_demo: leg 3 text FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    const k_shift = wkdKeyOfKind(k_ra8_kbd_key_shift);
    const k_del = wkdKeyOfKind(k_ra8_kbd_key_backspace);
    if (k_shift >= s_kb.count or k_del >= s_kb.count) {
        printStr("widget_keyboard_demo: leg 4 key lookup FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    if (!wkdTapRootKey(k_shift) or !s_kb.shift) {
        printStr("widget_keyboard_demo: leg 4 shift FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    if (!wkdTapRootKey(k_b) or !cstrEq(&s_text.buf, "raB") or s_kb.shift) {
        printStr("widget_keyboard_demo: leg 4 shifted char FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    if (!wkdTapRootKey(k_del) or !cstrEq(&s_text.buf, "ra")) {
        printStr("widget_keyboard_demo: leg 4 backspace FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    var handled = true;
    err = wkdTapOffGrid(&handled);
    if (err != k_ra8_ok) return err;
    if (handled or !cstrEq(&s_text.buf, "ra")) {
        printStr("widget_keyboard_demo: leg 5 off-grid FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    const k_enter = wkdKeyOfKind(k_ra8_kbd_key_enter);
    if (k_enter >= s_kb.count) {
        printStr("widget_keyboard_demo: leg 6 key lookup FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    s_commits = 0;
    if (!wkdTapRootKey(k_enter) or !s_text.committed or s_commits != 1) {
        printStr("widget_keyboard_demo: leg 6 commit FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    if (!s_kids[0].dirty) {
        printStr("widget_keyboard_demo: leg 6 self-invalidate FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    err = wkdCompose(&dmg, &hint, &dirty);
    if (err != k_ra8_ok) return err;
    if (dirty != 1 or dmg.x != kbd_rect.x or dmg.y != kbd_rect.y or dmg.w != kbd_rect.w or dmg.h != kbd_rect.h) {
        printStr("widget_keyboard_demo: leg 6 damage FAIL\r\n");
        return k_ra8_err_invalid_arg;
    }
    return k_ra8_ok;
}

fn drawChrome() void {
    _ = fw_gfx_rect(0, 0, k_panel_w, 60, k_col_hdr_bg, true);
    _ = fw_gfx_rect(0, 58, k_panel_w, 2, k_col_hdr_line, true);
    _ = fw_gfx_text_out(24, 12, "ON-SCREEN KEYBOARD WIDGET", &fw_gfx_font_8x16, k_col_hdr_title, k_col_hdr_bg);
    _ = fw_gfx_text_out(24, 34, "Engine: fw_keyboard  |  Consumer: fw_widget_keyboard  |  Display: GLCDC 1024x600", &fw_gfx_font_8x16, k_col_hdr_sub, k_col_hdr_bg);
    _ = fw_gfx_rect(24, 76, 560, 48, k_col_box_bg, true);
    _ = fw_gfx_rect(24, 76, 560, 48, k_col_box_brd, false);
    _ = fw_gfx_text_out(40, 92, "Query: \"ra\" (shifted \"raB\", DEL -> \"ra\", RETURN)", &fw_gfx_font_8x16, k_col_box_text, k_col_box_bg);
    _ = fw_gfx_rect(610, 76, 390, 48, k_col_pass_bg, true);
    _ = fw_gfx_rect(610, 76, 390, 48, k_col_pass_brd, false);
    _ = fw_gfx_text_out(626, 92, "STATUS: ALL 6 LEGS PASS", &fw_gfx_font_8x16, k_col_pass_text, k_col_pass_bg);
}

pub fn main() void {
    ra8_log_init();
    const bcfg = Ra8BoardBringupCfg{ .console_baud = k_uart_baud };
    var bout = Ra8BoardBringupOut{};
    const bringup_err = ra8_board_bringup(&bcfg, &bout);
    _ = ra8_board_console_stream(&s_uart);
    _ = ra8_io_log_attach(&s_uart);
    printStr("widget_keyboard_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        printStr("widget_keyboard_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(k_uart_chan);
        while (true) {}
    }
    ra8_delay_ms(k_settle_ms);
    _ = ra8_sdramc_init();
    const fb_cfg = DisplayFbCfg{ .pixels = &s_framebuffer, .bytes = @sizeOf(@TypeOf(s_framebuffer)), .width_px = k_panel_w, .height_px = k_panel_h, .pixfmt = k_display_pixfmt_rgb565 };
    if (display_pal_bind_glcdc(&s_display, &fb_cfg, &k_panel_timing) != k_ra8_ok) {
        printStr("widget_keyboard_demo: display FAIL\r\n");
        _ = ra8_sci_flush(k_uart_chan);
        while (true) {}
    }
    _ = display_get_framebuffer(s_display, &s_fb);
    _ = displayBindGfx(&s_fb);
    _ = fw_gfx_clear(k_bg);
    if (runKeyboardLegs() == k_ra8_ok) {
        drawChrome();
        _ = display_flush(s_display, display_full_rect(s_display), k_display_refresh_quality);
        printStr("widget_keyboard_demo: PASS\r\n");
    } else {
        printStr("widget_keyboard_demo: FAIL\r\n");
    }
    _ = ra8_sci_flush(k_uart_chan);
    while (true) ra8_delay_ms(k_frame_ms);
}

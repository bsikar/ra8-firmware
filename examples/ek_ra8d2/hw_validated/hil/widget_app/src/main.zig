//! On-silicon HIL: ra8_widget compositor + ra8_app framework.

const std = @import("std");
const abi = @import("widget_abi.zig");

const k_wa_uart_baud: u32 = 115200;
const k_wa_fb_w: u16 = 160;
const k_wa_fb_h: u16 = 120;
const k_wa_statusbar_h: i16 = 16;
const k_wa_col_bg: u32 = 0x101018;
const k_wa_col_status: u32 = 0x808088;
const k_wa_col_library: u32 = 0x3050C0;
const k_wa_col_reader: u32 = 0xC05030;
const k_wa_fnv_offset: u32 = 0x811C9DC5;
const k_wa_fnv_prime: u32 = 0x01000193;
const k_wa_app_library: u16 = 1;
const k_wa_app_reader: u16 = 2;

const WaFill = extern struct {
    color: u32 = 0,
};

const WaAppState = struct {
    widgets: [2]abi.Widget = .{ .{}, .{} },
    status_fill: WaFill = .{},
    content_fill: WaFill = .{},
    enters: u32 = 0,
    leaves: u32 = 0,
};

var s_framebuffer: [@as(usize, k_wa_fb_h) * k_wa_fb_w]u16 = @splat(0);
var s_library: WaAppState = .{};
var s_reader: WaAppState = .{};

fn print(msg: []const u8) void {
    _ = abi.ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn panicHalt(msg: []const u8) noreturn {
    print(msg);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn fbHash() u32 {
    var hsh: u32 = k_wa_fnv_offset;
    for (std.mem.sliceAsBytes(&s_framebuffer)) |b| {
        hsh = (hsh ^ b) *% k_wa_fnv_prime;
    }
    return hsh;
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

fn fillRender(w_opt: ?*abi.Widget) callconv(.c) void {
    const w = w_opt orelse return;
    const fill: *const WaFill = @ptrCast(@alignCast(w.ctx orelse return));
    _ = abi.ra8_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, fill.color, true);
}

const k_fill_vt: abi.WidgetVtable = .{ .render = fillRender };

fn stateInit(st: *WaAppState, color: u32) void {
    st.status_fill.color = k_wa_col_status;
    st.content_fill.color = color;
    st.enters = 0;
    st.leaves = 0;
    st.widgets[0] = .{ .vt = &k_fill_vt, .ctx = &st.status_fill, .fixed = k_wa_statusbar_h, .visible = true };
    st.widgets[1] = .{ .vt = &k_fill_vt, .ctx = &st.content_fill, .flex = 1, .visible = true };
}

fn appRender(a_opt: ?*const abi.App) callconv(.c) void {
    const a = a_opt orelse return;
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    var scratch: [4]abi.Box = undefined;
    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = k_wa_fb_w, .h = k_wa_fb_h };
    _ = abi.ra8_gfx_clear(k_wa_col_bg);
    _ = abi.ra8_widget_layout_stack(&st.widgets, 2, &frame, abi.k_ra8_widget_axis_col, 0, 0, &scratch, 4);
    _ = abi.ra8_widget_invalidate(&st.widgets[0], abi.k_ra8_widget_refresh_quality);
    _ = abi.ra8_widget_invalidate(&st.widgets[1], abi.k_ra8_widget_refresh_quality);
    _ = abi.ra8_widget_render_dirty(&st.widgets, 2);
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
    .on_leave = appLeave,
};

export fn main() callconv(.c) void {
    const bcfg: abi.BringupCfg = .{ .console_baud = k_wa_uart_baud };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt("widget-app-hil: FAIL init\r\n");
    abi.ra8_isr_globals_enable();
    print("widget-app-hil: boot\r\n");

    if (abi.ra8_gfx_init(&s_framebuffer, k_wa_fb_w, k_wa_fb_h, abi.k_ra8_gfx_format_rgb565) != abi.k_ra8_ok) {
        panicHalt("widget-app-hil: FAIL init\r\n");
    }

    stateInit(&s_library, k_wa_col_library);
    stateInit(&s_reader, k_wa_col_reader);
    var library: abi.App = .{ .vt = &k_app_vt, .ctx = &s_library, .id = k_wa_app_library, .name = "Library" };
    var reader: abi.App = .{ .vt = &k_app_vt, .ctx = &s_reader, .id = k_wa_app_reader, .name = "Reader" };

    var slots: [2]?*abi.App = .{ null, null };
    var reg: abi.AppRegistry = .{};
    if (abi.ra8_app_registry_init(&reg, &slots, 2) != abi.k_ra8_ok or
        abi.ra8_app_register(&reg, &library) != abi.k_ra8_ok or
        abi.ra8_app_register(&reg, &reader) != abi.k_ra8_ok)
    {
        panicHalt("widget-app-hil: FAIL register\r\n");
    }

    if (abi.ra8_app_launch(&reg, k_wa_app_library) != abi.k_ra8_ok) panicHalt("widget-app-hil: FAIL register\r\n");
    _ = abi.ra8_app_render(&reg);
    const lib_crc = fbHash();

    if (abi.ra8_app_launch(&reg, k_wa_app_reader) != abi.k_ra8_ok) panicHalt("widget-app-hil: FAIL register\r\n");
    _ = abi.ra8_app_render(&reg);
    const rdr_crc = fbHash();

    if (lib_crc == rdr_crc) panicHalt("widget-app-hil: FAIL crc-equal\r\n");
    if (s_library.leaves != 1 or s_reader.enters != 1 or s_library.enters != 1) {
        panicHalt("widget-app-hil: FAIL lifecycle\r\n");
    }

    _ = abi.ra8_widget_invalidate(&s_reader.widgets[0], abi.k_ra8_widget_refresh_fast);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var ndirty: u16 = 0;
    _ = abi.ra8_widget_damage(&s_reader.widgets, 2, &dmg, &hint, &ndirty);
    if (ndirty != 1 or dmg.h != k_wa_statusbar_h or dmg.y != 0 or dmg.w != k_wa_fb_w or hint != abi.k_ra8_widget_refresh_fast) {
        panicHalt("widget-app-hil: FAIL damage\r\n");
    }

    print("widget-app-hil: apps=2 lib=");
    printHex(lib_crc);
    print(" rdr=");
    printHex(rdr_crc);
    print(" flush=160x16 hint=fast PASS\r\n");

    while (true) {
        asm volatile ("wfi");
    }
}

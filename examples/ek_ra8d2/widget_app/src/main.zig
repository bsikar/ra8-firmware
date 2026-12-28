//! On-silicon HIL: fw_widget compositor + fw_app framework.

const std = @import("std");
const abi = @import("example_helpers").widget_api;

const wa_uart_baud: u32 = 115200;
const wa_fb_w: u16 = 160;
const wa_fb_h: u16 = 120;
const wa_statusbar_h: i16 = 16;
const wa_col_bg: u32 = 0x101018;
const wa_col_status: u32 = 0x808088;
const wa_col_library: u32 = 0x3050C0;
const wa_col_reader: u32 = 0xC05030;
const wa_fnv_offset: u32 = 0x811C9DC5;
const wa_fnv_prime: u32 = 0x01000193;
const wa_app_library: u16 = 1;
const wa_app_reader: u16 = 2;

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

var framebuffer: [@as(usize, wa_fb_h) * wa_fb_w]u16 = @splat(0);
var library_val: WaAppState = .{};
var reader_val: WaAppState = .{};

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
    var hsh: u32 = wa_fnv_offset;
    for (std.mem.sliceAsBytes(&framebuffer)) |b| {
        hsh = (hsh ^ b) *% wa_fnv_prime;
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

fn fillRender(w_opt: ?*abi.Widget) void {
    const w = w_opt orelse return;
    const fill: *const WaFill = @ptrCast(@alignCast(w.ctx orelse return));
    _ = abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, fill.color, true);
}

const fill_vt: abi.WidgetVtable = .{ .render = fillRender };

fn stateInit(st: *WaAppState, color: u32) void {
    st.status_fill.color = wa_col_status;
    st.content_fill.color = color;
    st.enters = 0;
    st.leaves = 0;
    st.widgets[0] = .{ .vt = &fill_vt, .ctx = &st.status_fill, .fixed = wa_statusbar_h, .visible = true };
    st.widgets[1] = .{ .vt = &fill_vt, .ctx = &st.content_fill, .flex = 1, .visible = true };
}

fn appRender(a_opt: ?*const abi.App) callconv(.c) void {
    const a = a_opt orelse return;
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    var scratch: [4]abi.Box = undefined;
    const frame: abi.Rect = .{ .x = 0, .y = 0, .w = wa_fb_w, .h = wa_fb_h };
    _ = abi.fw_gfx_clear(wa_col_bg);
    _ = abi.fw_widget_layout_stack(&st.widgets, 2, &frame, abi.k_ra8_widget_axis_col, 0, 0, &scratch, 4);
    _ = abi.fw_widget_invalidate(&st.widgets[0], abi.k_ra8_widget_refresh_quality);
    _ = abi.fw_widget_invalidate(&st.widgets[1], abi.k_ra8_widget_refresh_quality);
    _ = abi.fw_widget_render_dirty(&st.widgets, 2);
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

const app_vt: abi.AppVtable = .{
    .on_enter = appEnter,
    .render = appRender,
    .on_leave = appLeave,
};

pub fn main() void {
    const bcfg: abi.BringupCfg = .{ .console_baud = wa_uart_baud };
    var bout: abi.BringupOut = .{};
    if (abi.ra8_board_bringup(&bcfg, &bout) != abi.k_ra8_ok) panicHalt("widget-app-hil: FAIL init\r\n");
    abi.ra8_isr_globals_enable();
    print("widget-app-hil: boot\r\n");

    if (abi.fw_gfx_init(&framebuffer, wa_fb_w, wa_fb_h, abi.k_ra8_gfx_format_rgb565) != abi.k_ra8_ok) {
        panicHalt("widget-app-hil: FAIL init\r\n");
    }

    stateInit(&library_val, wa_col_library);
    stateInit(&reader_val, wa_col_reader);
    var library: abi.App = .{ .vt = &app_vt, .ctx = &library_val, .id = wa_app_library, .name = "Library" };
    var reader: abi.App = .{ .vt = &app_vt, .ctx = &reader_val, .id = wa_app_reader, .name = "Reader" };

    var slots: [2]?*abi.App = .{ null, null };
    var reg: abi.AppRegistry = .{};
    if (abi.fw_app_registry_init(&reg, &slots, 2) != abi.k_ra8_ok or
        abi.fw_app_register(&reg, &library) != abi.k_ra8_ok or
        abi.fw_app_register(&reg, &reader) != abi.k_ra8_ok)
    {
        panicHalt("widget-app-hil: FAIL register\r\n");
    }

    if (abi.fw_app_launch(&reg, wa_app_library) != abi.k_ra8_ok) panicHalt("widget-app-hil: FAIL register\r\n");
    _ = abi.fw_app_render(&reg);
    const lib_crc = fbHash();

    if (abi.fw_app_launch(&reg, wa_app_reader) != abi.k_ra8_ok) panicHalt("widget-app-hil: FAIL register\r\n");
    _ = abi.fw_app_render(&reg);
    const rdr_crc = fbHash();

    if (lib_crc == rdr_crc) panicHalt("widget-app-hil: FAIL crc-equal\r\n");
    if (library_val.leaves != 1 or reader_val.enters != 1 or library_val.enters != 1) {
        panicHalt("widget-app-hil: FAIL lifecycle\r\n");
    }

    _ = abi.fw_widget_invalidate(&reader_val.widgets[0], abi.k_ra8_widget_refresh_fast);
    var dmg: abi.Rect = .{};
    var hint: u8 = abi.k_ra8_widget_refresh_none;
    var ndirty: u16 = 0;
    _ = abi.fw_widget_damage(&reader_val.widgets, 2, &dmg, &hint, &ndirty);
    if (ndirty != 1 or dmg.h != wa_statusbar_h or dmg.y != 0 or dmg.w != wa_fb_w or hint != abi.k_ra8_widget_refresh_fast) {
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

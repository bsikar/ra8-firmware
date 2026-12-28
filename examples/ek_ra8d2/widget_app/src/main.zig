//! On-silicon HIL: fw_widget compositor + fw_app framework.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const gfx = @import("fw_gfx");
const fw_widget = @import("fw_widget");
const fw_app = @import("fw_app");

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
    widgets: [2]fw_widget.types.Widget = .{ .{}, .{} },
    status_fill: WaFill = .{},
    content_fill: WaFill = .{},
    enters: u32 = 0,
    leaves: u32 = 0,
};

var framebuffer: [@as(usize, wa_fb_h) * wa_fb_w]u16 = @splat(0);
var library_val: WaAppState = .{};
var reader_val: WaAppState = .{};

fn print(msg: []const u8) void {
    _ = board.abi.ra8_board_uart_console_write(msg.ptr, msg.len);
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

fn fillRender(w: *fw_widget.types.Widget) void {
    const fill: *const WaFill = @ptrCast(@alignCast(w.ctx orelse return));
    _ = gfx.abi.fw_gfx_rect(w.rect.x, w.rect.y, w.rect.w, w.rect.h, fill.color, true);
}

const fill_vt: fw_widget.types.Vtable = .{ .render = fillRender, .measure = null, .on_input = null };

fn stateInit(st: *WaAppState, color: u32) void {
    st.status_fill.color = wa_col_status;
    st.content_fill.color = color;
    st.enters = 0;
    st.leaves = 0;
    st.widgets[0] = .{ .vt = &fill_vt, .ctx = &st.status_fill, .fixed = wa_statusbar_h, .visible = true };
    st.widgets[1] = .{ .vt = &fill_vt, .ctx = &st.content_fill, .flex = 1, .visible = true };
}

fn appRender(a: *const fw_app.App) callconv(.c) void {
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    var scratch: [4]fw_widget.core.Box = undefined;
    const frame: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = wa_fb_w, .h = wa_fb_h };
    _ = gfx.abi.fw_gfx_clear(wa_col_bg);
    _ = fw_widget.core.fw_widget_layout_stack(&st.widgets, 2, &frame, .col, 0, 0, &scratch, 4);
    _ = fw_widget.core.fw_widget_invalidate(&st.widgets[0], .quality);
    _ = fw_widget.core.fw_widget_invalidate(&st.widgets[1], .quality);
    _ = fw_widget.core.fw_widget_render_dirty(&st.widgets, 2);
}

fn appEnter(a: *fw_app.App) callconv(.c) void {
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    st.enters += 1;
}

fn appLeave(a: *fw_app.App) callconv(.c) void {
    const st: *WaAppState = @ptrCast(@alignCast(a.ctx orelse return));
    st.leaves += 1;
}

const app_vt: fw_app.Vtable = .{
    .on_enter = appEnter,
    .render = appRender,
    .on_leave = appLeave,
};

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{ .console_baud = wa_uart_baud };
    var bout: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &bout) != core.err.ok) panicHalt("widget-app-hil: FAIL init\r\n");
    hal.isr.enableGlobals();
    print("widget-app-hil: boot\r\n");

    if (gfx.abi.fw_gfx_init(&framebuffer, wa_fb_w, wa_fb_h, 2) != core.err.ok) {
        panicHalt("widget-app-hil: FAIL init\r\n");
    }

    stateInit(&library_val, wa_col_library);
    stateInit(&reader_val, wa_col_reader);
    var library: fw_app.App = .{ .vt = &app_vt, .ctx = &library_val, .id = wa_app_library, .name = "Library" };
    var reader: fw_app.App = .{ .vt = &app_vt, .ctx = &reader_val, .id = wa_app_reader, .name = "Reader" };

    var slots: [2]?*fw_app.App = .{ null, null };
    var reg: fw_app.Registry = .{};
    if (fw_app.fw_app_registry_init(&reg, &slots, 2) != core.err.ok or
        fw_app.fw_app_register(&reg, &library) != core.err.ok or
        fw_app.fw_app_register(&reg, &reader) != core.err.ok)
    {
        panicHalt("widget-app-hil: FAIL register\r\n");
    }

    if (fw_app.fw_app_launch(&reg, wa_app_library) != core.err.ok) panicHalt("widget-app-hil: FAIL register\r\n");
    _ = fw_app.fw_app_render(&reg);
    const lib_crc = fbHash();

    if (fw_app.fw_app_launch(&reg, wa_app_reader) != core.err.ok) panicHalt("widget-app-hil: FAIL register\r\n");
    _ = fw_app.fw_app_render(&reg);
    const rdr_crc = fbHash();

    if (lib_crc == rdr_crc) panicHalt("widget-app-hil: FAIL crc-equal\r\n");
    if (library_val.leaves != 1 or reader_val.enters != 1 or library_val.enters != 1) {
        panicHalt("widget-app-hil: FAIL lifecycle\r\n");
    }

    _ = fw_widget.core.fw_widget_invalidate(&reader_val.widgets[0], .fast);
    var dmg: fw_widget.types.Rect = .{ .x = 0, .y = 0, .w = 0, .h = 0 };
    var hint: fw_widget.types.Refresh = .none;
    var ndirty: u16 = 0;
    _ = fw_widget.core.fw_widget_damage(&reader_val.widgets, 2, &dmg, &hint, &ndirty);
    if (ndirty != 1 or dmg.h != wa_statusbar_h or dmg.y != 0 or dmg.w != wa_fb_w or hint != .fast) {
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

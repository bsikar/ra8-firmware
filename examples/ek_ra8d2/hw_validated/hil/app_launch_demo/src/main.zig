//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal chrome stub: register apps + launch + back-stack.
//! [Ring 6 / APP] {World: S}

const k_ra8_ok: u16 = 0;
const k_app_launch_hil_baud: u32 = 115200;
const k_app_launch_pass_banner = "app_launch_demo: demo PASS\r\n";

const k_ship_settings: bool = true;
const k_app_id_reader: u16 = 1;
const k_app_id_settings: u16 = 2;
const k_app_reg_cap: usize = 2;
const k_app_nav_cap: usize = 4;
const k_app_btn_back: u16 = 1;
const k_ra8_widget_ev_button: u8 = 1;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const Ra8WidgetEvent = extern struct {
    kind: u8 = 0,
    reserved: u8 = 0,
    button_id: u16 = 0,
    x: i32 = 0,
    y: i32 = 0,
};

const Ra8AppVtable = extern struct {
    init: ?*const fn (?*Ra8App) callconv(.c) u16 = null,
    on_enter: ?*const fn (?*Ra8App) callconv(.c) void = null,
    tick: ?*const fn (?*Ra8App) callconv(.c) void = null,
    render: ?*const fn (?*const Ra8App) callconv(.c) void = null,
    on_input: ?*const fn (?*Ra8App, ?*const Ra8WidgetEvent) callconv(.c) bool = null,
    on_leave: ?*const fn (?*Ra8App) callconv(.c) void = null,
    deinit: ?*const fn (?*Ra8App) callconv(.c) void = null,
};

const Ra8App = extern struct {
    vt: ?*const Ra8AppVtable = null,
    ctx: ?*anyopaque = null,
    id: u16 = 0,
    name: ?[*:0]const u8 = null,
    removable: bool = false,
    initialized: bool = false,
};

const Ra8AppRegistry = extern struct {
    apps: ?[*]?*Ra8App = null,
    cap: u16 = 0,
    count: u16 = 0,
    active: i16 = -1,
};

const Ra8AppNav = extern struct {
    reg: ?*Ra8AppRegistry = null,
    stack: ?[*]u16 = null,
    cap: u16 = 0,
    depth: u16 = 0,
};

const AppLaunchCtx = struct {
    name: [*:0]const u8,
    enters: u32 = 0,
    leaves: u32 = 0,
    renders: u32 = 0,
    inputs: u32 = 0,
};

comptime {
    if (@sizeOf(Ra8WidgetEvent) != 12 or @offsetOf(Ra8WidgetEvent, "button_id") != 2 or @offsetOf(Ra8WidgetEvent, "y") != 8) @compileError("Ra8WidgetEvent");
    if (@sizeOf(Ra8AppVtable) != 28) @compileError("Ra8AppVtable");
    if (@sizeOf(Ra8App) != 20 or @offsetOf(Ra8App, "id") != 8 or @offsetOf(Ra8App, "name") != 12 or @offsetOf(Ra8App, "removable") != 16 or @offsetOf(Ra8App, "initialized") != 17) @compileError("Ra8App");
    if (@sizeOf(Ra8AppRegistry) != 12) @compileError("Ra8AppRegistry");
    if (@sizeOf(Ra8AppNav) != 12) @compileError("Ra8AppNav");
}

var s_reg = Ra8AppRegistry{};
var s_slots: [k_app_reg_cap]?*Ra8App = @splat(null);
var s_nav_stack: [k_app_nav_cap]u16 = @splat(0);
var s_nav = Ra8AppNav{};
var s_reader_ctx = AppLaunchCtx{ .name = "reader" };
var s_reader_app = Ra8App{};
var s_settings_ctx = AppLaunchCtx{ .name = "settings" };
var s_settings_app = Ra8App{};

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: ?[*:0]const u8, msg: ?[*:0]const u8) callconv(.c) void;
extern fn ra8_log_emit_info_val(tag: ?[*:0]const u8, label: ?[*:0]const u8, val: u32) callconv(.c) void;
inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn fw_app_registry_init(reg: ?*Ra8AppRegistry, storage: ?[*]?*Ra8App, cap: u16) callconv(.c) u16;
extern fn fw_app_register(reg: ?*Ra8AppRegistry, app: ?*Ra8App) callconv(.c) u16;
extern fn fw_app_active(reg: ?*const Ra8AppRegistry, out_app: ?*?*Ra8App) callconv(.c) u16;
extern fn fw_app_route_input(reg: ?*Ra8AppRegistry, ev: ?*const Ra8WidgetEvent, out_handled: ?*bool) callconv(.c) u16;
extern fn fw_app_render(reg: ?*Ra8AppRegistry) callconv(.c) u16;
extern fn fw_app_count(reg: ?*const Ra8AppRegistry, out_count: ?*u16) callconv(.c) u16;
extern fn fw_app_nav_init(nav: ?*Ra8AppNav, reg: ?*Ra8AppRegistry, storage: ?[*]u16, cap: u16) callconv(.c) u16;
extern fn fw_app_nav_go(nav: ?*Ra8AppNav, id: u16) callconv(.c) u16;
extern fn fw_app_nav_back(nav: ?*Ra8AppNav, out_popped: ?*bool) callconv(.c) u16;
extern fn fw_app_nav_depth(nav: ?*const Ra8AppNav, out_depth: ?*u16) callconv(.c) u16;

fn ctxFrom(a: ?*const Ra8App) *AppLaunchCtx {
    return @ptrCast(@alignCast(a.?.ctx.?));
}

fn stubOnEnter(a: ?*Ra8App) callconv(.c) void {
    const c = ctxFrom(a);
    c.enters +%= 1;
    ra8_log_emit_info(c.name, "on_enter");
}

fn stubOnLeave(a: ?*Ra8App) callconv(.c) void {
    const c = ctxFrom(a);
    c.leaves +%= 1;
    ra8_log_emit_info(c.name, "on_leave");
}

fn stubRender(a: ?*const Ra8App) callconv(.c) void {
    const c = ctxFrom(a);
    c.renders +%= 1;
    ra8_log_emit_info(c.name, "render");
}

fn stubOnInput(a: ?*Ra8App, ev_opt: ?*const Ra8WidgetEvent) callconv(.c) bool {
    const c = ctxFrom(a);
    c.inputs +%= 1;
    const ev = ev_opt orelse return false;
    if (ev.kind != k_ra8_widget_ev_button or ev.button_id != k_app_btn_back) {
        return false;
    }
    ra8_log_emit_info(c.name, "back requested");
    return true;
}

const k_app_stub_vt = Ra8AppVtable{
    .init = null,
    .on_enter = stubOnEnter,
    .tick = null,
    .render = stubRender,
    .on_input = stubOnInput,
    .on_leave = stubOnLeave,
    .deinit = null,
};

fn hilConsoleInit() bool {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_app_launch_hil_baud };
    var out = Ra8BoardBringupOut{};
    return ra8_board_bringup(&cfg, &out) == k_ra8_ok;
}

fn hilEmitPass() void {
    _ = ra8_board_uart_console_write(k_app_launch_pass_banner.ptr, k_app_launch_pass_banner.len);
    _ = ra8_board_uart_console_flush();
}

fn registerApps() bool {
    if (fw_app_registry_init(&s_reg, &s_slots, k_app_reg_cap) != k_ra8_ok) return false;
    if (fw_app_nav_init(&s_nav, &s_reg, &s_nav_stack, k_app_nav_cap) != k_ra8_ok) return false;
    s_reader_app = .{
        .vt = &k_app_stub_vt,
        .ctx = &s_reader_ctx,
        .id = k_app_id_reader,
        .name = "reader",
        .removable = false,
    };
    var ok = fw_app_register(&s_reg, &s_reader_app) == k_ra8_ok;
    if (k_ship_settings) {
        s_settings_app = .{
            .vt = &k_app_stub_vt,
            .ctx = &s_settings_ctx,
            .id = k_app_id_settings,
            .name = "settings",
            .removable = true,
        };
        if (ok) {
            ok = fw_app_register(&s_reg, &s_settings_app) == k_ra8_ok;
        }
    }
    return ok;
}

fn enterReader() bool {
    var depth: u16 = 1;
    if (fw_app_nav_go(&s_nav, k_app_id_reader) != k_ra8_ok) return false;
    if (fw_app_render(&s_reg) != k_ra8_ok) return false;
    if (s_reader_ctx.enters != 1) return false;
    if (fw_app_nav_depth(&s_nav, &depth) != k_ra8_ok) return false;
    return depth == 0;
}

fn routeBack() bool {
    const back = Ra8WidgetEvent{ .kind = k_ra8_widget_ev_button, .button_id = k_app_btn_back };
    var handled = false;
    if (fw_app_route_input(&s_reg, &back, &handled) != k_ra8_ok) return false;
    if (!handled) return false;
    return s_reader_ctx.inputs == 1;
}

fn switchAndBack() bool {
    var depth: u16 = 0;
    var popped = false;
    if (fw_app_nav_go(&s_nav, k_app_id_settings) != k_ra8_ok) return false;
    if (s_reader_ctx.leaves != 1) return false;
    if (s_settings_ctx.enters != 1) return false;
    if (fw_app_nav_depth(&s_nav, &depth) != k_ra8_ok) return false;
    if (depth != 1) return false;
    if (fw_app_nav_back(&s_nav, &popped) != k_ra8_ok) return false;
    if (!popped) return false;
    if (s_settings_ctx.leaves != 1) return false;
    return s_reader_ctx.enters == 2;
}

fn selfcheck() bool {
    if (!enterReader()) return false;
    if (!routeBack()) return false;
    if (k_ship_settings and !switchAndBack()) return false;
    var act: ?*Ra8App = null;
    if (fw_app_active(&s_reg, &act) != k_ra8_ok) return false;
    const active = act orelse return false;
    return active.id == k_app_id_reader;
}

fn banner() void {
    var n: u16 = 0;
    _ = fw_app_count(&s_reg, &n);
    ra8_log_emit_info_val("app_launch", "apps", n);
    ra8_log_emit_info_val("app_launch", "reader enters", s_reader_ctx.enters);
    ra8_log_emit_info("app_launch", "demo PASS");
    hilEmitPass();
}

pub fn main() void {
    ra8_log_init();
    ra8_log_emit_info("app_launch", "boot");

    if (!hilConsoleInit()) {
        ra8_log_emit_info("app_launch", "VCOM console init failed -- HIL banner unavailable");
    }

    var ok = registerApps();
    if (!ok) {
        ra8_log_emit_info("app_launch", "FAIL register");
    } else {
        ok = selfcheck();
        if (!ok) ra8_log_emit_info("app_launch", "FAIL selfcheck");
    }
    if (ok) banner();

    while (true) {
        asm volatile ("wfi");
    }
}

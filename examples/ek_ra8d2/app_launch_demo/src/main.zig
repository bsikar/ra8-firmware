//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal chrome stub: register apps + launch + back-stack.
//! [Ring 6 / APP] {World: S}

const core = @import("fw_core");
const board = @import("ra8_board");
const fw_app = @import("fw_app");

const k_ra8_ok: u16 = core.err.ok;
const app_launch_hil_baud: u32 = 115200;
const app_launch_pass_banner = "app_launch_demo: demo PASS\r\n";

const ship_settings: bool = true;
const app_id_reader: u16 = 1;
const app_id_settings: u16 = 2;
const app_reg_cap: usize = 2;
const app_nav_cap: usize = 4;
const app_btn_back: u16 = 1;
const k_ra8_widget_ev_button: u8 = 1;

const Ra8WidgetEvent = extern struct {
    kind: u8 = 0,
    reserved: u8 = 0,
    button_id: u16 = 0,
    x: i32 = 0,
    y: i32 = 0,
};

const FwAppVtable = extern struct {
    init: ?*const fn (?*FwApp) callconv(.c) u16 = null,
    on_enter: ?*const fn (?*FwApp) callconv(.c) void = null,
    tick: ?*const fn (?*FwApp) callconv(.c) void = null,
    render: ?*const fn (?*const FwApp) callconv(.c) void = null,
    on_input: ?*const fn (?*FwApp, ?*const Ra8WidgetEvent) callconv(.c) bool = null,
    on_leave: ?*const fn (?*FwApp) callconv(.c) void = null,
    deinit: ?*const fn (?*FwApp) callconv(.c) void = null,
};

const FwApp = extern struct {
    vt: ?*const FwAppVtable = null,
    ctx: ?*anyopaque = null,
    id: u16 = 0,
    name: ?[*:0]const u8 = null,
    removable: bool = false,
    initialized: bool = false,
};

const FwAppRegistry = extern struct {
    apps: ?[*]?*FwApp = null,
    cap: u16 = 0,
    count: u16 = 0,
    active: i16 = -1,
};

const FwAppNav = extern struct {
    reg: ?*FwAppRegistry = null,
    stack: ?[*]u16 = null,
    cap: u16 = 0,
    depth: u16 = 0,
};

const AppLaunchCtx = struct {
    name: [:0]const u8,
    enters: u32 = 0,
    leaves: u32 = 0,
    renders: u32 = 0,
    inputs: u32 = 0,
};

comptime {
    if (@sizeOf(Ra8WidgetEvent) != 12 or @offsetOf(Ra8WidgetEvent, "button_id") != 2 or @offsetOf(Ra8WidgetEvent, "y") != 8) @compileError("Ra8WidgetEvent");
    if (@sizeOf(FwAppVtable) != 28) @compileError("FwAppVtable");
    if (@sizeOf(FwApp) != 20 or @offsetOf(FwApp, "id") != 8 or @offsetOf(FwApp, "name") != 12 or @offsetOf(FwApp, "removable") != 16 or @offsetOf(FwApp, "initialized") != 17) @compileError("FwApp");
    if (@sizeOf(FwAppRegistry) != 12) @compileError("FwAppRegistry");
    if (@sizeOf(FwAppNav) != 12) @compileError("FwAppNav");
}

var reg_val = FwAppRegistry{};
var slots: [app_reg_cap]?*FwApp = @splat(null);
var nav_stack: [app_nav_cap]u16 = @splat(0);
var nav_val = FwAppNav{};
var reader_ctx = AppLaunchCtx{ .name = "reader" };
var reader_app = FwApp{};
var settings_ctx = AppLaunchCtx{ .name = "settings" };
var settings_app = FwApp{};

fn fw_app_registry_init(reg: ?*FwAppRegistry, storage: ?[*]?*FwApp, cap: u16) u16 {
    return fw_app.fw_app_registry_init(if (reg) |r| @ptrCast(r) else null, if (storage) |s| @ptrCast(s) else null, cap);
}
fn fw_app_register(reg: ?*FwAppRegistry, app: ?*FwApp) u16 {
    return fw_app.fw_app_register(if (reg) |r| @ptrCast(r) else null, if (app) |a| @ptrCast(a) else null);
}
fn fw_app_active(reg: ?*const FwAppRegistry, out_app: ?*?*FwApp) u16 {
    return fw_app.fw_app_active(if (reg) |r| @ptrCast(r) else null, if (out_app) |o| @ptrCast(o) else null);
}
fn fw_app_route_input(reg: ?*FwAppRegistry, ev: ?*const Ra8WidgetEvent, out_handled: ?*bool) u16 {
    return fw_app.fw_app_route_input(if (reg) |r| @ptrCast(r) else null, if (ev) |e| @ptrCast(e) else null, out_handled);
}
fn fw_app_render(reg: ?*FwAppRegistry) u16 {
    return fw_app.fw_app_render(if (reg) |r| @ptrCast(r) else null);
}
fn fw_app_count(reg: ?*const FwAppRegistry, out_count: ?*u16) u16 {
    return fw_app.fw_app_count(if (reg) |r| @ptrCast(r) else null, out_count);
}
fn fw_app_nav_init(nav: ?*FwAppNav, reg: ?*FwAppRegistry, storage: ?[*]u16, cap: u16) u16 {
    return fw_app.fw_app_nav_init(if (nav) |n| @ptrCast(n) else null, if (reg) |r| @ptrCast(r) else null, storage, cap);
}
fn fw_app_nav_go(nav: ?*FwAppNav, id: u16) u16 {
    return fw_app.fw_app_nav_go(if (nav) |n| @ptrCast(n) else null, id);
}
fn fw_app_nav_back(nav: ?*FwAppNav, out_popped: ?*bool) u16 {
    return fw_app.fw_app_nav_back(if (nav) |n| @ptrCast(n) else null, out_popped);
}
fn fw_app_nav_depth(nav: ?*const FwAppNav, out_depth: ?*u16) u16 {
    return fw_app.fw_app_nav_depth(if (nav) |n| @ptrCast(n) else null, out_depth);
}

fn ctxFrom(a: ?*const FwApp) *AppLaunchCtx {
    return @ptrCast(@alignCast(a.?.ctx.?));
}

fn stubOnEnter(a: ?*FwApp) callconv(.c) void {
    const c = ctxFrom(a);
    c.enters +%= 1;
    core.log.emitInfo(c.name, "on_enter");
}

fn stubOnLeave(a: ?*FwApp) callconv(.c) void {
    const c = ctxFrom(a);
    c.leaves +%= 1;
    core.log.emitInfo(c.name, "on_leave");
}

fn stubRender(a: ?*const FwApp) callconv(.c) void {
    const c = ctxFrom(a);
    c.renders +%= 1;
    core.log.emitInfo(c.name, "render");
}

fn stubOnInput(a: ?*FwApp, ev_opt: ?*const Ra8WidgetEvent) callconv(.c) bool {
    const c = ctxFrom(a);
    c.inputs +%= 1;
    const ev = ev_opt orelse return false;
    if (ev.kind != k_ra8_widget_ev_button or ev.button_id != app_btn_back) {
        return false;
    }
    core.log.emitInfo(c.name, "back requested");
    return true;
}

const app_stub_vt = FwAppVtable{
    .init = null,
    .on_enter = stubOnEnter,
    .tick = null,
    .render = stubRender,
    .on_input = stubOnInput,
    .on_leave = stubOnLeave,
    .deinit = null,
};

fn hilConsoleInit() bool {
    const cfg: board.bringup.Cfg = .{ .console_baud = app_launch_hil_baud };
    var out: board.bringup.Rates = .{};
    return board.bringup.run(&cfg, &out) == k_ra8_ok;
}

fn hilEmitPass() void {
    _ = board.console.write(app_launch_pass_banner);
    _ = board.console.flush();
}

fn registerApps() bool {
    if (fw_app_registry_init(&reg_val, &slots, app_reg_cap) != k_ra8_ok) return false;
    if (fw_app_nav_init(&nav_val, &reg_val, &nav_stack, app_nav_cap) != k_ra8_ok) return false;
    reader_app = .{
        .vt = &app_stub_vt,
        .ctx = &reader_ctx,
        .id = app_id_reader,
        .name = "reader",
        .removable = false,
    };
    var ok = fw_app_register(&reg_val, &reader_app) == k_ra8_ok;
    if (ship_settings) {
        settings_app = .{
            .vt = &app_stub_vt,
            .ctx = &settings_ctx,
            .id = app_id_settings,
            .name = "settings",
            .removable = true,
        };
        if (ok) {
            ok = fw_app_register(&reg_val, &settings_app) == k_ra8_ok;
        }
    }
    return ok;
}

fn enterReader() bool {
    var depth: u16 = 1;
    if (fw_app_nav_go(&nav_val, app_id_reader) != k_ra8_ok) return false;
    if (fw_app_render(&reg_val) != k_ra8_ok) return false;
    if (reader_ctx.enters != 1) return false;
    if (fw_app_nav_depth(&nav_val, &depth) != k_ra8_ok) return false;
    return depth == 0;
}

fn routeBack() bool {
    const back = Ra8WidgetEvent{ .kind = k_ra8_widget_ev_button, .button_id = app_btn_back };
    var handled = false;
    if (fw_app_route_input(&reg_val, &back, &handled) != k_ra8_ok) return false;
    if (!handled) return false;
    return reader_ctx.inputs == 1;
}

fn switchAndBack() bool {
    var depth: u16 = 0;
    var popped = false;
    if (fw_app_nav_go(&nav_val, app_id_settings) != k_ra8_ok) return false;
    if (reader_ctx.leaves != 1) return false;
    if (settings_ctx.enters != 1) return false;
    if (fw_app_nav_depth(&nav_val, &depth) != k_ra8_ok) return false;
    if (depth != 1) return false;
    if (fw_app_nav_back(&nav_val, &popped) != k_ra8_ok) return false;
    if (!popped) return false;
    if (settings_ctx.leaves != 1) return false;
    return reader_ctx.enters == 2;
}

fn selfcheck() bool {
    if (!enterReader()) return false;
    if (!routeBack()) return false;
    if (ship_settings and !switchAndBack()) return false;
    var act: ?*FwApp = null;
    if (fw_app_active(&reg_val, &act) != k_ra8_ok) return false;
    const active = act orelse return false;
    return active.id == app_id_reader;
}

fn banner() void {
    var n: u16 = 0;
    _ = fw_app_count(&reg_val, &n);
    core.log.emitInfoVal("app_launch", "apps", n);
    core.log.emitInfoVal("app_launch", "reader enters", reader_ctx.enters);
    core.log.emitInfo("app_launch", "demo PASS");
    hilEmitPass();
}

pub fn main() void {
    core.log.init();
    core.log.emitInfo("app_launch", "boot");

    if (!hilConsoleInit()) {
        core.log.emitInfo("app_launch", "VCOM console init failed -- HIL banner unavailable");
    }

    var ok = registerApps();
    if (!ok) {
        core.log.emitInfo("app_launch", "FAIL register");
    } else {
        ok = selfcheck();
        if (!ok) core.log.emitInfo("app_launch", "FAIL selfcheck");
    }
    if (ok) banner();

    while (true) {
        asm volatile ("wfi");
    }
}

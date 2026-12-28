//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! App-shell chrome: launch reader / library / settings apps.
//! [Ring 6 / APP] {World: S}

const core = @import("fw_core");
const board = @import("ra8_board");
const fw_app = @import("fw_app");

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_not_supported: u16 = core.err.not_supported;
const k_app_shell_hil_baud: u32 = 115200;
const k_app_shell_pass_banner = "app_shell_demo: demo PASS\r\n";

const k_ship_settings: bool = true;
const k_app_id_library: u16 = 1;
const k_app_id_reader: u16 = 2;
const k_app_id_settings: u16 = 3;
const k_app_reg_cap: usize = 3;
const k_app_nav_cap: usize = 4;
const k_app_idx_library: u16 = 0;
const k_app_btn_back: u16 = 1;
const k_ra8_widget_ev_button: u8 = 1;
const k_ra8_app_state_unmounted: u8 = 0;
const k_ra8_app_state_foreground: u8 = 2;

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

const AppShellCtx = struct {
    name: [:0]const u8,
    inits: u32 = 0,
    enters: u32 = 0,
    leaves: u32 = 0,
    renders: u32 = 0,
    inputs: u32 = 0,
    deinits: u32 = 0,
};

comptime {
    if (@sizeOf(Ra8WidgetEvent) != 12 or @sizeOf(FwAppVtable) != 28 or @sizeOf(FwApp) != 20 or @sizeOf(FwAppRegistry) != 12 or @sizeOf(FwAppNav) != 12) {
        @compileError("ABI mismatch");
    }
}

var s_reg = FwAppRegistry{};
var s_slots: [k_app_reg_cap]?*FwApp = @splat(null);
var s_nav_stack: [k_app_nav_cap]u16 = @splat(0);
var s_nav = FwAppNav{};
var s_library_ctx = AppShellCtx{ .name = "library" };
var s_library_app = FwApp{};
var s_reader_ctx = AppShellCtx{ .name = "reader" };
var s_reader_app = FwApp{};
var s_settings_ctx = AppShellCtx{ .name = "settings" };
var s_settings_app = FwApp{};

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
fn fw_app_at(reg: ?*const FwAppRegistry, idx: u16, out_app: ?*?*FwApp) u16 {
    return fw_app.fw_app_at(if (reg) |r| @ptrCast(r) else null, idx, if (out_app) |o| @ptrCast(o) else null);
}
fn fw_app_state(reg: ?*const FwAppRegistry, id: u16, out_state: ?*u8) u16 {
    var st: fw_app.AppState = .unmounted;
    const rc = fw_app.fw_app_state(if (reg) |r| @ptrCast(r) else null, id, &st);
    if (out_state) |o| o.* = @backingInt(st);
    return rc;
}
fn fw_app_uninstall(reg: ?*FwAppRegistry, id: u16) u16 {
    return fw_app.fw_app_uninstall(if (reg) |r| @ptrCast(r) else null, id);
}
fn fw_app_nav_init(nav: ?*FwAppNav, reg: ?*FwAppRegistry, storage: ?[*]u16, cap: u16) u16 {
    return fw_app.fw_app_nav_init(if (nav) |n| @ptrCast(n) else null, if (reg) |r| @ptrCast(r) else null, storage, cap);
}
fn fw_app_nav_go(nav: ?*FwAppNav, id: u16) u16 {
    return fw_app.fw_app_nav_go(if (nav) |n| @ptrCast(n) else null, id);
}
fn fw_app_nav_go_index(nav: ?*FwAppNav, idx: u16) u16 {
    return fw_app.fw_app_nav_go_index(if (nav) |n| @ptrCast(n) else null, idx);
}
fn fw_app_nav_back(nav: ?*FwAppNav, out_popped: ?*bool) u16 {
    return fw_app.fw_app_nav_back(if (nav) |n| @ptrCast(n) else null, out_popped);
}
fn fw_app_nav_depth(nav: ?*const FwAppNav, out_depth: ?*u16) u16 {
    return fw_app.fw_app_nav_depth(if (nav) |n| @ptrCast(n) else null, out_depth);
}

fn ctxFrom(a: ?*const FwApp) *AppShellCtx {
    return @ptrCast(@alignCast(a.?.ctx.?));
}

fn stubInit(a: ?*FwApp) callconv(.c) u16 {
    const c = ctxFrom(a);
    c.inits +%= 1;
    core.log.emitInfo(c.name, "init");
    return k_ra8_ok;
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
    if (ev.kind != k_ra8_widget_ev_button or ev.button_id != k_app_btn_back) {
        return false;
    }
    core.log.emitInfo(c.name, "back requested");
    return true;
}

fn stubDeinit(a: ?*FwApp) callconv(.c) void {
    const c = ctxFrom(a);
    c.deinits +%= 1;
    core.log.emitInfo(c.name, "deinit");
}

const k_app_stub_vt = FwAppVtable{
    .init = stubInit,
    .on_enter = stubOnEnter,
    .tick = null,
    .render = stubRender,
    .on_input = stubOnInput,
    .on_leave = stubOnLeave,
    .deinit = stubDeinit,
};

fn hilConsoleInit() bool {
    const cfg: board.bringup.Cfg = .{ .console_baud = k_app_shell_hil_baud };
    var out: board.bringup.Rates = .{};
    return board.bringup.run(&cfg, &out) == k_ra8_ok;
}

fn hilEmitPass() void {
    _ = board.console.write(k_app_shell_pass_banner);
    _ = board.console.flush();
}

fn addApp(app: *FwApp, ctx: *AppShellCtx, id: u16, name: [:0]const u8, removable: bool) bool {
    app.* = .{
        .vt = &k_app_stub_vt,
        .ctx = ctx,
        .id = id,
        .name = name.ptr,
        .removable = removable,
    };
    return fw_app_register(&s_reg, app) == k_ra8_ok and ctx.inits == 1;
}

fn registerApps() bool {
    if (fw_app_registry_init(&s_reg, &s_slots, k_app_reg_cap) != k_ra8_ok) return false;
    if (fw_app_nav_init(&s_nav, &s_reg, &s_nav_stack, k_app_nav_cap) != k_ra8_ok) return false;
    if (!addApp(&s_library_app, &s_library_ctx, k_app_id_library, "library", false)) return false;
    if (!addApp(&s_reader_app, &s_reader_ctx, k_app_id_reader, "reader", false)) return false;
    if (k_ship_settings) {
        if (!addApp(&s_settings_app, &s_settings_ctx, k_app_id_settings, "settings", true)) return false;
    }
    return true;
}

fn logMenu() void {
    var n: u16 = 0;
    _ = fw_app_count(&s_reg, &n);
    var i: u16 = 0;
    while (i < n and i < k_app_reg_cap) : (i += 1) {
        var app_opt: ?*FwApp = null;
        if (fw_app_at(&s_reg, i, &app_opt) == k_ra8_ok) {
            if (app_opt) |app| {
                core.log.emitInfoVal(app.name orelse "", if (app.removable) "removable" else "core", app.id);
            }
        }
    }
}

fn launchLibrary() bool {
    var depth: u16 = 1;
    logMenu();
    if (fw_app_nav_go_index(&s_nav, k_app_idx_library) != k_ra8_ok) return false;
    if (fw_app_render(&s_reg) != k_ra8_ok) return false;
    if (s_library_ctx.enters != 1) return false;
    if (fw_app_nav_depth(&s_nav, &depth) != k_ra8_ok) return false;
    return depth == 0;
}

fn openReader() bool {
    var depth: u16 = 0;
    if (fw_app_nav_go(&s_nav, k_app_id_reader) != k_ra8_ok) return false;
    if (fw_app_render(&s_reg) != k_ra8_ok) return false;
    if (s_library_ctx.leaves != 1 or s_reader_ctx.enters != 1) return false;
    const back = Ra8WidgetEvent{ .kind = k_ra8_widget_ev_button, .button_id = k_app_btn_back };
    var handled = false;
    if (fw_app_route_input(&s_reg, &back, &handled) != k_ra8_ok) return false;
    if (!handled or s_reader_ctx.inputs != 1) return false;
    if (fw_app_nav_depth(&s_nav, &depth) != k_ra8_ok) return false;
    return depth == 1;
}

fn settingsRoundTrip() bool {
    var depth: u16 = 0;
    var popped = false;
    if (fw_app_nav_go(&s_nav, k_app_id_settings) != k_ra8_ok) return false;
    if (fw_app_render(&s_reg) != k_ra8_ok) return false;
    if (s_reader_ctx.leaves != 1 or s_settings_ctx.enters != 1) return false;
    if (fw_app_nav_depth(&s_nav, &depth) != k_ra8_ok or depth != 2) return false;
    if (fw_app_nav_back(&s_nav, &popped) != k_ra8_ok or !popped) return false;
    if (s_settings_ctx.leaves != 1) return false;
    return s_reader_ctx.enters == 2;
}

fn backToRoot() bool {
    var depth: u16 = 0;
    var popped = false;
    if (fw_app_nav_back(&s_nav, &popped) != k_ra8_ok or !popped) return false;
    if (s_library_ctx.enters != 2) return false;
    if (fw_app_nav_depth(&s_nav, &depth) != k_ra8_ok) return false;
    return depth == 0;
}

fn uninstallDemo() bool {
    if (fw_app_uninstall(&s_reg, k_app_id_library) != k_ra8_err_not_supported) return false;
    if (s_library_ctx.deinits != 0) return false;
    if (fw_app_uninstall(&s_reg, k_app_id_settings) != k_ra8_ok) return false;
    if (s_settings_ctx.deinits != 1) return false;
    var st: u8 = k_ra8_app_state_foreground;
    if (fw_app_state(&s_reg, k_app_id_settings, &st) != k_ra8_ok) return false;
    if (st != k_ra8_app_state_unmounted) return false;
    var n: u16 = 0;
    if (fw_app_count(&s_reg, &n) != k_ra8_ok) return false;
    return n == 2;
}

fn selfcheck() bool {
    if (!launchLibrary()) return false;
    if (!openReader()) return false;
    if (k_ship_settings and !settingsRoundTrip()) return false;
    if (!backToRoot()) return false;
    if (k_ship_settings and !uninstallDemo()) return false;
    var act: ?*FwApp = null;
    if (fw_app_active(&s_reg, &act) != k_ra8_ok) return false;
    const active = act orelse return false;
    return active.id == k_app_id_library;
}

fn banner() void {
    var n: u16 = 0;
    _ = fw_app_count(&s_reg, &n);
    core.log.emitInfoVal("app_shell", "apps", n);
    core.log.emitInfoVal("app_shell", "library enters", s_library_ctx.enters);
    core.log.emitInfo("app_shell", "app_shell_demo PASS");
    hilEmitPass();
}

pub fn main() void {
    core.log.init();
    core.log.emitInfo("app_shell", "boot");

    if (!hilConsoleInit()) {
        core.log.emitInfo("app_shell", "VCOM console init failed -- HIL banner unavailable");
    }

    var ok = registerApps();
    if (!ok) {
        core.log.emitInfo("app_shell", "FAIL register");
    } else {
        ok = selfcheck();
        if (!ok) core.log.emitInfo("app_shell", "FAIL selfcheck");
    }
    if (ok) banner();

    while (true) {
        asm volatile ("wfi");
    }
}

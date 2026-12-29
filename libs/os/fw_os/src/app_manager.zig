//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! App registry, foreground/background lifecycle controller, MRU app switcher,
//! memory-budget LRU suspension, and optional `.fwapp` MPU-sandboxed slot.
//! Audio daemon stays independent on `cpu1` regardless of M85 app suspension.

const std = @import("std");
const types = @import("types.zig");
const app_mod = @import("app.zig");
const bus_mod = @import("service_bus.zig");

const Error = types.Error;
const App = app_mod.App;
const AppContext = app_mod.AppContext;
const AppState = app_mod.AppState;
const AppSummary = app_mod.AppSummary;
const FwappSlotInfo = app_mod.FwappSlotInfo;
const ServiceBus = bus_mod.ServiceBus;

pub const AppHandle = u8;

pub const AppManagerConfig = struct {
    memory_budget_kb: u32 = 1024,
    home_app_id: []const u8 = "launcher",
};

const AppSlot = struct {
    occupied: bool = false,
    initialized: bool = false,
    app: App = undefined,
    state: AppState = .registered,
    last_used_seq: u64 = 0,
    fault_code: u32 = 0,
};

pub const AppManager = struct {
    slots: [types.MAX_APPS]AppSlot = @splat(.{}),
    count: usize = 0,
    foreground: ?AppHandle = null,
    home_app_id: []const u8 = "launcher",
    memory_budget_kb: u32 = 1024,
    use_seq: u64 = 0,

    // Dedicated `.fwapp` third-party MPU-sandboxed slot tracking.
    fwapp_handle: ?AppHandle = null,
    fwapp_info: ?FwappSlotInfo = null,

    // App Switcher state.
    switcher_open: bool = false,
    switcher_order: [types.MAX_APPS]AppHandle = @splat(0),
    switcher_count: usize = 0,
    switcher_cursor: usize = 0,

    pub fn init(cfg: AppManagerConfig) AppManager {
        return .{
            .home_app_id = cfg.home_app_id,
            .memory_budget_kb = cfg.memory_budget_kb,
        };
    }

    pub fn register(self: *AppManager, app: App) Error!AppHandle {
        if (app.id.len == 0) return Error.InvalidOperation;
        if (self.findById(app.id) != null) return Error.DuplicateAppId;

        for (&self.slots, 0..) |*slot, idx| {
            if (!slot.occupied) {
                slot.* = .{
                    .occupied = true,
                    .initialized = false,
                    .app = app,
                    .state = .registered,
                    .last_used_seq = 0,
                    .fault_code = 0,
                };
                self.count += 1;
                return @intCast(idx);
            }
        }
        return Error.AppTableFull;
    }

    /// Mount an optional third-party `.fwapp` into the dedicated sandbox slot.
    pub fn mountFwapp(self: *AppManager, app_in: App, info: FwappSlotInfo) Error!AppHandle {
        if (self.fwapp_handle != null) return Error.FwappSlotOccupied;
        var app = app_in;
        app.kind = .fwapp_sandbox;
        if (app.memory_budget_kb == 0 or app.memory_budget_kb > info.mpu_arena_kb) {
            app.memory_budget_kb = info.mpu_arena_kb;
        }
        const handle = try self.register(app);
        self.fwapp_handle = handle;
        self.fwapp_info = info;
        return handle;
    }

    /// Cleanly stop and remove any mounted `.fwapp`, returning home if it was foreground.
    pub fn unmountFwapp(self: *AppManager, ctx: *AppContext, bus: *ServiceBus) void {
        const handle = self.fwapp_handle orelse return;
        const was_fg = (self.foreground == handle);
        self.removeSlot(handle, ctx);
        self.fwapp_handle = null;
        self.fwapp_info = null;
        if (was_fg) {
            self.goHome(ctx, bus) catch {};
        }
    }

    /// Isolate a `.fwapp` MPU/runtime fault without crashing first-party apps or audio.
    pub fn reportFwappFault(self: *AppManager, fault_code: u32, ctx: *AppContext, bus: *ServiceBus) void {
        const handle = self.fwapp_handle orelse return;
        const slot = &self.slots[handle];
        if (!slot.occupied) return;

        slot.fault_code = fault_code;
        slot.state = .faulted;
        if (slot.initialized) {
            if (slot.app.vtable.deinit) |deinit_fn| {
                deinit_fn(slot.app.ptr, ctx);
            }
            slot.initialized = false;
        }
        if (self.foreground == handle) {
            self.foreground = null;
            self.goHome(ctx, bus) catch {};
        }
    }

    pub fn findById(self: *const AppManager, id: []const u8) ?AppHandle {
        for (self.slots, 0..) |slot, idx| {
            if (slot.occupied and std.mem.eql(u8, slot.app.id, id)) {
                return @intCast(idx);
            }
        }
        return null;
    }

    pub fn activeApp(self: *const AppManager) ?App {
        const fg = self.foreground orelse return null;
        if (!self.slots[fg].occupied) return null;
        return self.slots[fg].app;
    }

    pub fn activeHandle(self: *const AppManager) ?AppHandle {
        return self.foreground;
    }

    pub fn appState(self: *const AppManager, id: []const u8) ?AppState {
        const h = self.findById(id) orelse return null;
        return self.slots[h].state;
    }

    pub fn activeMemoryKb(self: *const AppManager) u32 {
        var total: u32 = 0;
        for (self.slots) |slot| {
            if (!slot.occupied) continue;
            if (slot.state == .running_foreground or slot.state == .running_background) {
                total += slot.app.memory_budget_kb;
            }
        }
        return total;
    }

    pub fn listApps(self: *const AppManager, out: []AppSummary) []AppSummary {
        var n: usize = 0;
        for (self.slots) |slot| {
            if (!slot.occupied) continue;
            if (n >= out.len) break;
            out[n] = .{
                .id = slot.app.id,
                .title = slot.app.title,
                .icon = slot.app.icon,
                .kind = slot.app.kind,
                .state = slot.state,
                .memory_budget_kb = slot.app.memory_budget_kb,
            };
            n += 1;
        }
        return out[0..n];
    }

    pub fn launch(self: *AppManager, id: []const u8, ctx: *AppContext, bus: *ServiceBus) Error!void {
        const target_handle = self.findById(id) orelse return Error.AppNotFound;
        if (self.slots[target_handle].state == .faulted) return Error.InvalidOperation;
        self.switcher_open = false;

        if (self.foreground) |prev_h| {
            if (prev_h == target_handle) return;
            const prev = &self.slots[prev_h];
            if (prev.occupied and prev.state == .running_foreground) {
                if (prev.app.vtable.onEvent) |ev_fn| {
                    _ = ev_fn(prev.app.ptr, ctx, .focus_lost);
                }
                prev.state = .running_background;
            }
        }

        const next = &self.slots[target_handle];
        const was_suspended = (next.state == .suspended);

        if (!next.initialized) {
            if (next.app.vtable.init) |init_fn| {
                init_fn(next.app.ptr, ctx) catch return Error.BackendFailed;
            }
            next.initialized = true;
        }

        self.use_seq += 1;
        next.last_used_seq = self.use_seq;
        next.state = .running_foreground;
        self.foreground = target_handle;

        if (was_suspended) {
            if (next.app.vtable.onResume) |resume_fn| {
                resume_fn(next.app.ptr, ctx);
            }
            _ = bus.publish(.{ .app_resumed = next.app.id });
        }
        if (next.app.vtable.onEvent) |ev_fn| {
            _ = ev_fn(next.app.ptr, ctx, .focus_gained);
        }
        _ = bus.publish(.{ .app_launched = next.app.id });

        _ = self.enforceMemoryBudget(ctx, bus);
    }

    pub fn goHome(self: *AppManager, ctx: *AppContext, bus: *ServiceBus) Error!void {
        if (self.findById(self.home_app_id) != null) {
            return self.launch(self.home_app_id, ctx, bus);
        }
        // Fall back to first registered healthy app if no explicit launcher exists.
        for (self.slots) |slot| {
            if (slot.occupied and slot.state != .faulted) {
                return self.launch(slot.app.id, ctx, bus);
            }
        }
        return Error.AppNotFound;
    }

    pub fn suspendApp(self: *AppManager, id: []const u8, ctx: *AppContext, bus: *ServiceBus) Error!void {
        const h = self.findById(id) orelse return Error.AppNotFound;
        self.suspendHandle(h, ctx, bus);
    }

    pub fn resumeApp(self: *AppManager, id: []const u8, ctx: *AppContext, bus: *ServiceBus) Error!void {
        const h = self.findById(id) orelse return Error.AppNotFound;
        const slot = &self.slots[h];
        if (slot.state != .suspended) return;
        slot.state = .running_background;
        self.use_seq += 1;
        slot.last_used_seq = self.use_seq;
        if (slot.app.vtable.onResume) |resume_fn| {
            resume_fn(slot.app.ptr, ctx);
        }
        _ = bus.publish(.{ .app_resumed = slot.app.id });
    }

    pub fn terminateApp(self: *AppManager, id: []const u8, ctx: *AppContext, bus: *ServiceBus) Error!void {
        const h = self.findById(id) orelse return Error.AppNotFound;
        const slot = &self.slots[h];
        const was_fg = (self.foreground == h);
        if (slot.initialized) {
            if (slot.app.vtable.deinit) |deinit_fn| {
                deinit_fn(slot.app.ptr, ctx);
            }
            slot.initialized = false;
        }
        slot.state = .stopped;
        if (was_fg) {
            self.foreground = null;
            self.goHome(ctx, bus) catch {};
        }
    }

    /// Suspend least-recently-used background apps until active SRAM stays within
    /// `memory_budget_kb`. Foreground and `keep_alive_background` apps are preserved.
    pub fn enforceMemoryBudget(self: *AppManager, ctx: *AppContext, bus: *ServiceBus) u8 {
        var suspended_count: u8 = 0;
        while (self.activeMemoryKb() > self.memory_budget_kb) {
            const victim = self.findLruSuspendable() orelse break;
            self.suspendHandle(victim, ctx, bus);
            suspended_count += 1;
        }
        return suspended_count;
    }

    pub fn handleMemoryPressure(
        self: *AppManager,
        level: types.MemoryPressure,
        ctx: *AppContext,
        bus: *ServiceBus,
    ) u8 {
        var suspended_count: u8 = 0;
        switch (level) {
            .low => {
                if (self.findLruSuspendable()) |victim| {
                    self.suspendHandle(victim, ctx, bus);
                    suspended_count += 1;
                }
            },
            .critical => {
                while (self.findLruSuspendable()) |victim| {
                    self.suspendHandle(victim, ctx, bus);
                    suspended_count += 1;
                }
            },
        }
        // Also notify foreground app so it can trim caches cleanly.
        if (self.foreground) |fg| {
            const slot = &self.slots[fg];
            if (slot.occupied) {
                if (slot.app.vtable.onEvent) |ev_fn| {
                    _ = ev_fn(slot.app.ptr, ctx, .{ .memory_pressure = level });
                }
            }
        }
        return suspended_count;
    }

    // --- App Switcher (MRU ordered) ---

    pub fn openSwitcher(self: *AppManager) void {
        self.rebuildSwitcherOrder();
        self.switcher_open = (self.switcher_count > 0);
        self.switcher_cursor = if (self.switcher_count > 1) 1 else 0;
    }

    pub fn closeSwitcher(self: *AppManager) void {
        self.switcher_open = false;
    }

    pub fn isSwitcherOpen(self: *const AppManager) bool {
        return self.switcher_open;
    }

    pub fn switcherSelectedId(self: *const AppManager) ?[]const u8 {
        if (!self.switcher_open or self.switcher_count == 0) return null;
        const h = self.switcher_order[self.switcher_cursor];
        if (!self.slots[h].occupied) return null;
        return self.slots[h].app.id;
    }

    pub fn switcherNext(self: *AppManager) void {
        if (!self.switcher_open or self.switcher_count == 0) return;
        self.switcher_cursor = (self.switcher_cursor + 1) % self.switcher_count;
    }

    pub fn switcherPrev(self: *AppManager) void {
        if (!self.switcher_open or self.switcher_count == 0) return;
        self.switcher_cursor = if (self.switcher_cursor == 0)
            self.switcher_count - 1
        else
            self.switcher_cursor - 1;
    }

    pub fn switcherCommit(self: *AppManager, ctx: *AppContext, bus: *ServiceBus) Error!void {
        const id = self.switcherSelectedId() orelse {
            self.switcher_open = false;
            return;
        };
        self.switcher_open = false;
        try self.launch(id, ctx, bus);
    }

    pub fn deinitAll(self: *AppManager, ctx: *AppContext) void {
        for (&self.slots) |*slot| {
            if (slot.occupied and slot.initialized) {
                if (slot.app.vtable.deinit) |deinit_fn| {
                    deinit_fn(slot.app.ptr, ctx);
                }
                slot.initialized = false;
                slot.state = .stopped;
            }
        }
        self.foreground = null;
        self.switcher_open = false;
    }

    fn suspendHandle(self: *AppManager, h: AppHandle, ctx: *AppContext, bus: *ServiceBus) void {
        const slot = &self.slots[h];
        if (!slot.occupied or slot.state == .suspended or slot.state == .stopped or slot.state == .faulted) {
            return;
        }
        if (self.foreground == h) {
            if (slot.app.vtable.onEvent) |ev_fn| {
                _ = ev_fn(slot.app.ptr, ctx, .focus_lost);
            }
            self.foreground = null;
        }
        slot.state = .suspended;
        if (slot.app.vtable.onSuspend) |suspend_fn| {
            suspend_fn(slot.app.ptr, ctx);
        }
        _ = bus.publish(.{ .app_suspended = slot.app.id });
    }

    fn findLruSuspendable(self: *const AppManager) ?AppHandle {
        var best: ?AppHandle = null;
        var best_seq: u64 = std.math.maxInt(u64);
        for (self.slots, 0..) |slot, idx| {
            if (!slot.occupied) continue;
            if (slot.state != .running_background) continue;
            if (slot.app.keep_alive_background) continue;
            if (slot.last_used_seq < best_seq) {
                best_seq = slot.last_used_seq;
                best = @intCast(idx);
            }
        }
        return best;
    }

    fn removeSlot(self: *AppManager, h: AppHandle, ctx: *AppContext) void {
        const slot = &self.slots[h];
        if (!slot.occupied) return;
        if (slot.initialized) {
            if (slot.app.vtable.deinit) |deinit_fn| {
                deinit_fn(slot.app.ptr, ctx);
            }
        }
        slot.* = .{};
        if (self.count > 0) self.count -= 1;
        if (self.foreground == h) self.foreground = null;
    }

    fn rebuildSwitcherOrder(self: *AppManager) void {
        self.switcher_count = 0;
        for (self.slots, 0..) |slot, idx| {
            if (!slot.occupied) continue;
            if (slot.state == .faulted) continue;
            self.switcher_order[self.switcher_count] = @intCast(idx);
            self.switcher_count += 1;
        }
        // Simple insertion sort descending by `last_used_seq` (N <= 16).
        var i: usize = 1;
        while (i < self.switcher_count) : (i += 1) {
            const key = self.switcher_order[i];
            const key_seq = self.slots[key].last_used_seq;
            var j: usize = i;
            while (j > 0 and self.slots[self.switcher_order[j - 1]].last_used_seq < key_seq) : (j -= 1) {
                self.switcher_order[j] = self.switcher_order[j - 1];
            }
            self.switcher_order[j] = key;
        }
    }
};

test "App.from supports both full and minimal hook structs" {
    var services = os.Services.init(.{});
    var bus = os.ServiceBus.init();
    var ctx = makeStandaloneCtx(&services, &bus);
    var mgr = os.AppManager.init(.{});

    var minimal = MinimalApp{};
    _ = try mgr.register(os.App.from(MinimalApp, &minimal, .{
        .id = "minimal",
        .title = "Minimal",
        .icon = .book,
    }));
    try mgr.launch("minimal", &ctx, &bus);
    try testing.expectEqual(os.AppState.running_foreground, mgr.appState("minimal").?);

    var dirty = os.DirtyTracker.init(100, 100, 8);
    var canvas = os.Canvas{ .viewport = os.Rect.init(0, 0, 100, 100), .dirty = &dirty };
    const active = mgr.activeApp().?;
    const mode = active.vtable.onFrame.?(active.ptr, &ctx, &canvas);
    try testing.expectEqual(os.RefreshMode.du, mode);
    try testing.expectEqual(@as(u32, 1), minimal.frames);
    try testing.expect(dirty.isDirty());
}

const testing = std.testing;
const os = @import("fw_os.zig");

const ProbeApp = struct {
    init_calls: u32 = 0,
    suspend_calls: u32 = 0,
    resume_calls: u32 = 0,
    deinit_calls: u32 = 0,
    focus_gained_calls: u32 = 0,
    focus_lost_calls: u32 = 0,
    pressure_calls: u32 = 0,
    fail_init: bool = false,

    pub fn init(self: *ProbeApp, _: *os.AppContext) !void {
        if (self.fail_init) return error.InitBoom;
        self.init_calls += 1;
    }

    pub fn onEvent(self: *ProbeApp, _: *os.AppContext, ev: os.Event) bool {
        switch (ev) {
            .focus_gained => self.focus_gained_calls += 1,
            .focus_lost => self.focus_lost_calls += 1,
            .memory_pressure => self.pressure_calls += 1,
            else => return false,
        }
        return true;
    }

    pub fn onFrame(_: *ProbeApp, _: *os.AppContext, _: *os.Canvas) os.RefreshMode {
        return .du;
    }

    pub fn onSuspend(self: *ProbeApp, _: *os.AppContext) void {
        self.suspend_calls += 1;
    }

    pub fn onResume(self: *ProbeApp, _: *os.AppContext) void {
        self.resume_calls += 1;
    }

    pub fn deinit(self: *ProbeApp, _: *os.AppContext) void {
        self.deinit_calls += 1;
    }
};

const MinimalApp = struct {
    frames: u32 = 0,

    pub fn onFrame(self: *MinimalApp, _: *os.AppContext, canvas: *os.Canvas) void {
        self.frames += 1;
        canvas.markDirty(os.Rect.init(0, 0, 10, 10));
    }
};

fn makeStandaloneCtx(services: *os.Services, bus: *os.ServiceBus) os.AppContext {
    return .{
        .services = services,
        .bus = bus,
        .viewport = os.Rect.init(0, os.STATUS_BAR_HEIGHT, os.DISPLAY_WIDTH, os.DISPLAY_HEIGHT - os.STATUS_BAR_HEIGHT),
    };
}

test "AppManager rejects duplicate, empty, and overflow registrations" {
    var mgr = os.AppManager.init(.{});
    var probes: [os.MAX_APPS + 1]ProbeApp = @splat(.{});

    try testing.expectError(os.Error.InvalidOperation, mgr.register(os.App.from(ProbeApp, &probes[0], .{
        .id = "",
        .title = "Empty",
    })));

    const ids = [_][]const u8{
        "a0", "a1", "a2",  "a3",  "a4",  "a5",  "a6",  "a7",
        "a8", "a9", "a10", "a11", "a12", "a13", "a14", "a15",
    };
    for (ids, 0..) |id, i| {
        _ = try mgr.register(os.App.from(ProbeApp, &probes[i], .{ .id = id, .title = id }));
    }
    try testing.expectError(os.Error.DuplicateAppId, mgr.register(os.App.from(ProbeApp, &probes[0], .{
        .id = "a0",
        .title = "Dup",
    })));
    try testing.expectError(os.Error.AppTableFull, mgr.register(os.App.from(ProbeApp, &probes[os.MAX_APPS], .{
        .id = "overflow",
        .title = "Overflow",
    })));
}

test "AppManager lifecycle transitions: launch, background, memory-budget LRU suspend, resume" {
    var services = os.Services.init(.{});
    var bus = os.ServiceBus.init();
    var ctx = makeStandaloneCtx(&services, &bus);
    var mgr = os.AppManager.init(.{ .memory_budget_kb = 600, .home_app_id = "launcher" });

    var launcher = ProbeApp{};
    var reader = ProbeApp{};
    var camera = ProbeApp{};
    var settings = ProbeApp{};

    _ = try mgr.register(os.App.from(ProbeApp, &launcher, .{
        .id = "launcher",
        .title = "Home",
        .memory_budget_kb = 100,
        .keep_alive_background = true,
    }));
    _ = try mgr.register(os.App.from(ProbeApp, &reader, .{
        .id = "reader",
        .title = "Reader",
        .memory_budget_kb = 300,
    }));
    _ = try mgr.register(os.App.from(ProbeApp, &camera, .{
        .id = "camera",
        .title = "Camera",
        .memory_budget_kb = 300,
    }));
    _ = try mgr.register(os.App.from(ProbeApp, &settings, .{
        .id = "settings",
        .title = "Settings",
        .memory_budget_kb = 250,
    }));

    // Launch launcher (100 KB) -> reader (400 KB total, within 600 KB budget).
    try mgr.launch("launcher", &ctx, &bus);
    try mgr.launch("reader", &ctx, &bus);
    try testing.expectEqual(@as(u32, 1), launcher.init_calls);
    try testing.expectEqual(@as(u32, 1), launcher.focus_lost_calls);
    try testing.expectEqual(@as(u32, 1), reader.focus_gained_calls);
    try testing.expectEqual(@as(u32, 400), mgr.activeMemoryKb());

    // Launch camera (+300 KB -> 700 > 600): LRU suspendable is reader (launcher is keep_alive).
    try mgr.launch("camera", &ctx, &bus);
    try testing.expectEqual(os.AppState.running_foreground, mgr.appState("camera").?);
    try testing.expectEqual(os.AppState.running_background, mgr.appState("launcher").?);
    try testing.expectEqual(os.AppState.suspended, mgr.appState("reader").?);
    try testing.expectEqual(@as(u32, 1), reader.suspend_calls);
    try testing.expectEqual(@as(u32, 400), mgr.activeMemoryKb());

    // Re-launch reader: triggers onResume (no second init), suspends camera (700 > 600).
    try mgr.launch("reader", &ctx, &bus);
    try testing.expectEqual(@as(u32, 1), reader.init_calls);
    try testing.expectEqual(@as(u32, 1), reader.resume_calls);
    try testing.expectEqual(os.AppState.running_foreground, mgr.appState("reader").?);
    try testing.expectEqual(os.AppState.suspended, mgr.appState("camera").?);

    // Launch settings: 100 + 300 + 250 = 650 > 600 -> reader suspends.
    try mgr.launch("settings", &ctx, &bus);
    try testing.expectEqual(os.AppState.suspended, mgr.appState("reader").?);
    try testing.expectEqual(@as(u32, 2), reader.suspend_calls);

    mgr.deinitAll(&ctx);
    try testing.expectEqual(@as(u32, 1), launcher.deinit_calls);
    try testing.expectEqual(@as(u32, 1), reader.deinit_calls);
    try testing.expectEqual(@as(u32, 1), camera.deinit_calls);
    try testing.expectEqual(@as(u32, 1), settings.deinit_calls);
}

test "AppManager memory pressure notifies foreground and trims background" {
    var services = os.Services.init(.{});
    var bus = os.ServiceBus.init();
    var ctx = makeStandaloneCtx(&services, &bus);
    var mgr = os.AppManager.init(.{ .memory_budget_kb = 2048 });

    var a = ProbeApp{};
    var b = ProbeApp{};
    var c = ProbeApp{};
    _ = try mgr.register(os.App.from(ProbeApp, &a, .{ .id = "a", .title = "A", .memory_budget_kb = 100 }));
    _ = try mgr.register(os.App.from(ProbeApp, &b, .{ .id = "b", .title = "B", .memory_budget_kb = 100 }));
    _ = try mgr.register(os.App.from(ProbeApp, &c, .{ .id = "c", .title = "C", .memory_budget_kb = 100 }));

    try mgr.launch("a", &ctx, &bus);
    try mgr.launch("b", &ctx, &bus);
    try mgr.launch("c", &ctx, &bus);

    const low_n = mgr.handleMemoryPressure(.low, &ctx, &bus);
    try testing.expectEqual(@as(u8, 1), low_n);
    try testing.expectEqual(os.AppState.suspended, mgr.appState("a").?);
    try testing.expectEqual(os.AppState.running_background, mgr.appState("b").?);
    try testing.expectEqual(@as(u32, 1), c.pressure_calls);

    const crit_n = mgr.handleMemoryPressure(.critical, &ctx, &bus);
    try testing.expectEqual(@as(u8, 1), crit_n);
    try testing.expectEqual(os.AppState.suspended, mgr.appState("b").?);
    try testing.expectEqual(os.AppState.running_foreground, mgr.appState("c").?);
    try testing.expectEqual(@as(u32, 2), c.pressure_calls);
}

test "AppManager MRU app switcher navigation and commit" {
    var services = os.Services.init(.{});
    var bus = os.ServiceBus.init();
    var ctx = makeStandaloneCtx(&services, &bus);
    var mgr = os.AppManager.init(.{});

    var launcher = ProbeApp{};
    var reader = ProbeApp{};
    var dap = ProbeApp{};
    _ = try mgr.register(os.App.from(ProbeApp, &launcher, .{ .id = "launcher", .title = "Home" }));
    _ = try mgr.register(os.App.from(ProbeApp, &reader, .{ .id = "reader", .title = "Reader" }));
    _ = try mgr.register(os.App.from(ProbeApp, &dap, .{ .id = "dap", .title = "Music" }));

    try mgr.launch("launcher", &ctx, &bus);
    try mgr.launch("reader", &ctx, &bus);
    try mgr.launch("dap", &ctx, &bus);

    // MRU order: dap (0), reader (1), launcher (2). Opening switcher highlights previous (reader).
    mgr.openSwitcher();
    try testing.expect(mgr.isSwitcherOpen());
    try testing.expectEqualStrings("reader", mgr.switcherSelectedId().?);

    mgr.switcherNext();
    try testing.expectEqualStrings("launcher", mgr.switcherSelectedId().?);
    mgr.switcherPrev();
    try testing.expectEqualStrings("reader", mgr.switcherSelectedId().?);

    try mgr.switcherCommit(&ctx, &bus);
    try testing.expect(!mgr.isSwitcherOpen());
    try testing.expectEqualStrings("reader", mgr.activeApp().?.id);
}

test "AppManager .fwapp sandbox slot mount, fault isolation, and unmount" {
    var services = os.Services.init(.{});
    var bus = os.ServiceBus.init();
    var ctx = makeStandaloneCtx(&services, &bus);
    var mgr = os.AppManager.init(.{ .home_app_id = "launcher" });

    var launcher = ProbeApp{};
    var third_party = ProbeApp{};
    var second_party = ProbeApp{};
    _ = try mgr.register(os.App.from(ProbeApp, &launcher, .{ .id = "launcher", .title = "Home" }));
    try mgr.launch("launcher", &ctx, &bus);

    _ = try mgr.mountFwapp(
        os.App.from(ProbeApp, &third_party, .{
            .id = "chess.fwapp",
            .title = "Chess",
            .icon = .third_party,
            .memory_budget_kb = 512,
        }),
        .{ .mpu_arena_kb = 128, .signature_verified = true },
    );

    // Second mount blocked while slot occupied.
    try testing.expectError(os.Error.FwappSlotOccupied, mgr.mountFwapp(
        os.App.from(ProbeApp, &second_party, .{ .id = "calc.fwapp", .title = "Calc" }),
        .{},
    ));

    // Memory budget clamped to MPU arena limit (128 KB).
    var list_buf: [8]os.AppSummary = undefined;
    const apps = mgr.listApps(&list_buf);
    try testing.expectEqual(@as(usize, 2), apps.len);
    try testing.expectEqual(os.AppKind.fwapp_sandbox, apps[1].kind);
    try testing.expectEqual(@as(u32, 128), apps[1].memory_budget_kb);

    try mgr.launch("chess.fwapp", &ctx, &bus);
    try testing.expectEqualStrings("chess.fwapp", mgr.activeApp().?.id);

    // Fault isolates .fwapp, runs deinit, and returns to launcher.
    mgr.reportFwappFault(0xDEAD_0001, &ctx, &bus);
    try testing.expectEqual(os.AppState.faulted, mgr.appState("chess.fwapp").?);
    try testing.expectEqual(@as(u32, 1), third_party.deinit_calls);
    try testing.expectEqualStrings("launcher", mgr.activeApp().?.id);
    try testing.expectError(os.Error.InvalidOperation, mgr.launch("chess.fwapp", &ctx, &bus));

    // Unmount frees the slot for another .fwapp.
    mgr.unmountFwapp(&ctx, &bus);
    try testing.expect(mgr.findById("chess.fwapp") == null);
    _ = try mgr.mountFwapp(
        os.App.from(ProbeApp, &second_party, .{ .id = "calc.fwapp", .title = "Calc" }),
        .{ .mpu_arena_kb = 64 },
    );
    try testing.expect(mgr.findById("calc.fwapp") != null);
}

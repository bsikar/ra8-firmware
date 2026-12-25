//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const os = @import("fw_os");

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

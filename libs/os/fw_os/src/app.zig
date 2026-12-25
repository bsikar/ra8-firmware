//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ergonomic `os.App` interface, `AppContext`, and `.fwapp` sandbox metadata.
//! Use `os.App.from(MyApp, &my_app, .{ ... })` to write a complete app in ~30 lines.

const types = @import("types.zig");
const canvas_mod = @import("canvas.zig");
const bus_mod = @import("service_bus.zig");
const services_mod = @import("services.zig");

const Error = types.Error;
const Rect = types.Rect;
const RefreshMode = types.RefreshMode;
const IconId = types.IconId;
const Canvas = canvas_mod.Canvas;
const ServiceBus = bus_mod.ServiceBus;
const ServiceEvent = bus_mod.ServiceEvent;
const Services = services_mod.Services;

/// Unified input, lifecycle, and service event delivered to apps.
pub const Event = union(enum) {
    touch: types.TouchEvent,
    button: types.ButtonEvent,
    tick: u32,
    service: ServiceEvent,
    memory_pressure: types.MemoryPressure,
    focus_gained,
    focus_lost,
};

pub const AppKind = enum(u8) {
    first_party = 0,
    fwapp_sandbox = 1,
};

pub const AppState = enum(u8) {
    registered = 0,
    running_foreground = 1,
    running_background = 2,
    suspended = 3,
    faulted = 4,
    stopped = 5,
};

pub const AppSummary = struct {
    id: []const u8 = "",
    title: []const u8 = "",
    icon: IconId = .none,
    kind: AppKind = .first_party,
    state: AppState = .registered,
    memory_budget_kb: u32 = 0,
};

/// Capability flags granted to a `.fwapp` MPU-sandboxed third-party module.
pub const FwappCapabilities = packed struct(u32) {
    display: bool = true,
    input: bool = true,
    storage_app_dir: bool = false,
    audio_control: bool = false,
    network: bool = false,
    frontlight: bool = false,
    _reserved: u26 = 0,
};

pub const FwappSlotInfo = struct {
    version_major: u16 = 1,
    version_minor: u16 = 0,
    mpu_arena_kb: u32 = 256,
    capabilities: FwappCapabilities = .{},
    signature_verified: bool = false,
};

/// Internal OS callbacks exposed through `AppContext` without circular imports.
pub const HostOps = struct {
    launchApp: *const fn (host: *anyopaque, id: []const u8) Error!void,
    goHome: *const fn (host: *anyopaque) Error!void,
    openSwitcher: *const fn (host: *anyopaque) void,
    requestRefresh: *const fn (host: *anyopaque, mode: RefreshMode) void,
    setFrontlight: *const fn (host: *anyopaque, warm: u8, cool: u8) void,
    setGc16Cadence: *const fn (host: *anyopaque, cadence: u16) void,
    listApps: *const fn (host: *anyopaque, out: []AppSummary) []AppSummary,
};

/// Per-call context passed into every `App` lifecycle and frame callback.
pub const AppContext = struct {
    services: *Services,
    bus: *ServiceBus,
    viewport: Rect,
    uptime_ms: u64 = 0,
    host_ptr: ?*anyopaque = null,
    host_ops: ?*const HostOps = null,

    pub fn launchApp(self: *AppContext, id: []const u8) Error!void {
        const ptr = self.host_ptr orelse return Error.NotSupported;
        const ops = self.host_ops orelse return Error.NotSupported;
        return ops.launchApp(ptr, id);
    }

    pub fn goHome(self: *AppContext) Error!void {
        const ptr = self.host_ptr orelse return Error.NotSupported;
        const ops = self.host_ops orelse return Error.NotSupported;
        return ops.goHome(ptr);
    }

    pub fn openSwitcher(self: *AppContext) void {
        const ptr = self.host_ptr orelse return;
        const ops = self.host_ops orelse return;
        ops.openSwitcher(ptr);
    }

    pub fn requestRefresh(self: *AppContext, mode: RefreshMode) void {
        const ptr = self.host_ptr orelse return;
        const ops = self.host_ops orelse return;
        ops.requestRefresh(ptr, mode);
    }

    pub fn setFrontlight(self: *AppContext, warm: u8, cool: u8) void {
        const ptr = self.host_ptr orelse return;
        const ops = self.host_ops orelse return;
        ops.setFrontlight(ptr, warm, cool);
    }

    pub fn setGc16Cadence(self: *AppContext, cadence: u16) void {
        const ptr = self.host_ptr orelse return;
        const ops = self.host_ops orelse return;
        ops.setGc16Cadence(ptr, cadence);
    }

    pub fn listApps(self: *const AppContext, out: []AppSummary) []AppSummary {
        const ptr = self.host_ptr orelse return out[0..0];
        const ops = self.host_ops orelse return out[0..0];
        return ops.listApps(ptr, out);
    }

    pub fn publish(self: *AppContext, event: ServiceEvent) bool {
        return self.bus.publish(event);
    }
};

pub const AppVTable = struct {
    init: ?*const fn (ptr: *anyopaque, ctx: *AppContext) anyerror!void = null,
    onEvent: ?*const fn (ptr: *anyopaque, ctx: *AppContext, event: Event) bool = null,
    onFrame: ?*const fn (ptr: *anyopaque, ctx: *AppContext, canvas: *Canvas) RefreshMode = null,
    onSuspend: ?*const fn (ptr: *anyopaque, ctx: *AppContext) void = null,
    onResume: ?*const fn (ptr: *anyopaque, ctx: *AppContext) void = null,
    deinit: ?*const fn (ptr: *anyopaque, ctx: *AppContext) void = null,
};

pub const AppDescriptor = struct {
    id: []const u8,
    title: []const u8,
    icon: IconId = .none,
    kind: AppKind = .first_party,
    memory_budget_kb: u32 = 256,
    keep_alive_background: bool = false,
};

pub const App = struct {
    id: []const u8,
    title: []const u8,
    icon: IconId = .none,
    kind: AppKind = .first_party,
    memory_budget_kb: u32 = 256,
    keep_alive_background: bool = false,
    ptr: *anyopaque,
    vtable: *const AppVTable,

    /// Zero-boilerplate comptime wrapper: converts any Zig struct `T` with
    /// optional `init`, `onEvent`, `onFrame`, `onSuspend`, `onResume`, `deinit`
    /// methods into an `os.App`.
    pub fn from(comptime T: type, self: *T, desc: AppDescriptor) App {
        const gen = struct {
            fn initFn(raw: *anyopaque, ctx: *AppContext) anyerror!void {
                const inst: *T = @ptrCast(@alignCast(raw));
                const Ret = @typeInfo(@TypeOf(T.init)).@"fn".return_type.?;
                if (@typeInfo(Ret) == .error_union) {
                    try inst.init(ctx);
                } else {
                    inst.init(ctx);
                }
            }

            fn onEventFn(raw: *anyopaque, ctx: *AppContext, event: Event) bool {
                const inst: *T = @ptrCast(@alignCast(raw));
                return inst.onEvent(ctx, event);
            }

            fn onFrameFn(raw: *anyopaque, ctx: *AppContext, canvas: *Canvas) RefreshMode {
                const inst: *T = @ptrCast(@alignCast(raw));
                const Ret = @typeInfo(@TypeOf(T.onFrame)).@"fn".return_type.?;
                if (Ret == RefreshMode) {
                    return inst.onFrame(ctx, canvas);
                } else {
                    inst.onFrame(ctx, canvas);
                    return .du;
                }
            }

            fn onSuspendFn(raw: *anyopaque, ctx: *AppContext) void {
                const inst: *T = @ptrCast(@alignCast(raw));
                inst.onSuspend(ctx);
            }

            fn onResumeFn(raw: *anyopaque, ctx: *AppContext) void {
                const inst: *T = @ptrCast(@alignCast(raw));
                inst.onResume(ctx);
            }

            fn deinitFn(raw: *anyopaque, ctx: *AppContext) void {
                const inst: *T = @ptrCast(@alignCast(raw));
                inst.deinit(ctx);
            }

            const vtable = AppVTable{
                .init = if (@hasDecl(T, "init")) initFn else null,
                .onEvent = if (@hasDecl(T, "onEvent")) onEventFn else null,
                .onFrame = if (@hasDecl(T, "onFrame")) onFrameFn else null,
                .onSuspend = if (@hasDecl(T, "onSuspend")) onSuspendFn else null,
                .onResume = if (@hasDecl(T, "onResume")) onResumeFn else null,
                .deinit = if (@hasDecl(T, "deinit")) deinitFn else null,
            };
        };

        return .{
            .id = desc.id,
            .title = desc.title,
            .icon = desc.icon,
            .kind = desc.kind,
            .memory_budget_kb = desc.memory_budget_kb,
            .keep_alive_background = desc.keep_alive_background,
            .ptr = @ptrCast(self),
            .vtable = &gen.vtable,
        };
    }
};

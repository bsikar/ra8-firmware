//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dependency-injection hooks seam (`RtosHooks`) for `fw_rtos`.
//!
//! Replaces scattered link-time weak `@extern` interposition (`ra8_time_on_tick`,
//! `ux_dcd_ra8_usb_irq_reenable`, `ra8_cgc_get_clock_hz`, `tx_application_define`)
//! with an explicit Zig hook table testable on host.
//!
//! When a hook field is `null` on freestanding Armv8-M targets, each dispatch
//! helper falls back to the corresponding thin weak C-ABI symbol for backward
//! compatibility with external examples and middleware until final integration
//! removes the legacy link-time weak seams.

const std = @import("std");
const cfg_mod = @import("config.zig");

/// Default CPU clock frequency (Hz) when neither `read_cpu_clk_hz` nor a
/// linked clock provider reports a non-zero rate.
pub const default_cpu_clk_hz: u32 = 1_000_000_000;

/// Platform and application hooks injected into `fw_rtos`.
pub const RtosHooks = struct {
    /// Invoked on each SysTick interrupt before kernel tick processing.
    on_tick: ?*const fn () void = null,
    /// Invoked on each SysTick interrupt to re-enable deferred USB IRQs if needed.
    on_usb_irq_reenable: ?*const fn () void = null,
    /// Returns live CPU clock rate in Hz (returning 0 falls back to default).
    read_cpu_clk_hz: ?*const fn () u32 = null,
    /// Application thread/object creation callback invoked during kernel startup.
    on_app_define: ?*const fn (first_unused_memory: *anyopaque) void = null,
    /// Notified when SysTick transitions ready/not-ready.
    on_systick_ready: ?*const fn (ready: bool) void = null,
    /// Optional notification fired on every context switch to `new_tid`.
    on_thread_switch: ?*const fn (new_tid: cfg_mod.ThreadId) void = null,
};

var active_hooks: RtosHooks = .{};

/// Install a complete hook table (overrides any prior hooks).
pub fn set(next: RtosHooks) void {
    active_hooks = next;
}

/// Read back the currently installed hook table.
pub fn get() RtosHooks {
    return active_hooks;
}

/// Clear all installed hooks back to defaults.
pub fn reset() void {
    active_hooks = .{};
}

/// Dispatch the per-tick timebase hook (injected hook first, weak Armv8-M compat fallback).
pub fn invokeTick() void {
    if (active_hooks.on_tick) |cb| {
        cb();
        return;
    }
    if (comptime cfg_mod.is_armv8m_target) {
        if (@extern(?*const fn () callconv(.c) void, .{ .name = "ra8_time_on_tick", .linkage = .weak })) |tick_fn| {
            tick_fn();
        }
    }
}

/// Dispatch the USB IRQ re-enable hook (injected hook first, weak Armv8-M compat fallback).
pub fn invokeUsbIrqReenable() void {
    if (active_hooks.on_usb_irq_reenable) |cb| {
        cb();
        return;
    }
    if (comptime cfg_mod.is_armv8m_target) {
        if (@extern(?*const fn () callconv(.c) void, .{ .name = "ux_dcd_ra8_usb_irq_reenable", .linkage = .weak })) |usb_fn| {
            usb_fn();
        }
    }
}

/// Resolve CPU clock Hz (injected hook first, weak Armv8-M CGC compat fallback, then default).
pub fn resolveCpuClkHz() u32 {
    if (active_hooks.read_cpu_clk_hz) |cb| {
        const hz = cb();
        if (hz != 0) return hz;
    }
    if (comptime cfg_mod.is_armv8m_target) {
        if (@extern(?*const fn (u8, *u32) callconv(.c) u16, .{ .name = "ra8_cgc_get_clock_hz", .linkage = .weak })) |get_clk| {
            var hz: u32 = 0;
            if (get_clk(0, &hz) == 0 and hz != 0) return hz;
        }
    }
    return default_cpu_clk_hz;
}

/// Invoke the application-define callback (injected hook first, weak Armv8-M compat fallback).
pub fn invokeAppDefine(first_unused_memory: *anyopaque) void {
    if (active_hooks.on_app_define) |cb| {
        cb(first_unused_memory);
        return;
    }
    if (comptime cfg_mod.is_armv8m_target) {
        if (@extern(?*const fn (?*anyopaque) callconv(.c) void, .{ .name = "tx_application_define", .linkage = .weak })) |app_def| {
            app_def(first_unused_memory);
        }
    }
}

/// Notify any installed SysTick-ready observer.
pub fn notifySystickReady(ready: bool) void {
    if (active_hooks.on_systick_ready) |cb| {
        cb(ready);
    }
}

/// Notify any installed thread-switch observer.
pub fn notifyThreadSwitch(new_tid: cfg_mod.ThreadId) void {
    if (active_hooks.on_thread_switch) |cb| {
        cb(new_tid);
    }
}

test "RtosHooks dispatches injected callbacks and resets cleanly" {
    const State = struct {
        var tick_calls: u32 = 0;
        var usb_calls: u32 = 0;
        var app_mem: usize = 0;
        var last_ready: bool = false;
        var last_tid: cfg_mod.ThreadId = cfg_mod.invalid_tid;

        fn onTick() void {
            tick_calls += 1;
        }
        fn onUsb() void {
            usb_calls += 1;
        }
        fn readClk() u32 {
            return 480_000_000;
        }
        fn onApp(mem: *anyopaque) void {
            app_mem = @intFromPtr(mem);
        }
        fn onReady(ready: bool) void {
            last_ready = ready;
        }
        fn onSwitch(tid: cfg_mod.ThreadId) void {
            last_tid = tid;
        }
    };

    reset();
    defer reset();

    try std.testing.expectEqual(default_cpu_clk_hz, resolveCpuClkHz());

    set(.{
        .on_tick = &State.onTick,
        .on_usb_irq_reenable = &State.onUsb,
        .read_cpu_clk_hz = &State.readClk,
        .on_app_define = &State.onApp,
        .on_systick_ready = &State.onReady,
        .on_thread_switch = &State.onSwitch,
    });

    var dummy: u64 = 0;
    invokeTick();
    invokeUsbIrqReenable();
    try std.testing.expectEqual(@as(u32, 480_000_000), resolveCpuClkHz());
    invokeAppDefine(&dummy);
    notifySystickReady(true);
    notifyThreadSwitch(3);

    try std.testing.expectEqual(@as(u32, 1), State.tick_calls);
    try std.testing.expectEqual(@as(u32, 1), State.usb_calls);
    try std.testing.expectEqual(@intFromPtr(&dummy), State.app_mem);
    try std.testing.expect(State.last_ready);
    try std.testing.expectEqual(@as(cfg_mod.ThreadId, 3), State.last_tid);

    reset();
    try std.testing.expectEqual(default_cpu_clk_hz, resolveCpuClkHz());
}

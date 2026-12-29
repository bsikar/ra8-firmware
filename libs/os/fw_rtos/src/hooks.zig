//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig dependency-injection hooks seam (`RtosHooks`) for `fw_rtos`
//! (zero `@extern`, zero weak C-ABI seams).

const std = @import("std");
const cfg_mod = @import("config.zig");
const rtos_options = @import("rtos_options");

/// Default CPU clock frequency (Hz) when `read_cpu_clk_hz` is not installed
/// or returns 0.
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
    /// Optional C-style nullable app-define callback set via `setAppDefine`.
    on_app_define_opt: ?*const fn (first_unused_memory: ?*anyopaque) void = null,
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

/// Register the application-define callback invoked by `_tx_initialize_kernel_enter`.
pub fn setAppDefine(cb: ?*const fn (first_unused_memory: ?*anyopaque) void) void {
    active_hooks.on_app_define_opt = cb;
}

/// Read back the currently installed hook table.
pub fn get() RtosHooks {
    return active_hooks;
}

/// Clear all installed hooks back to defaults.
pub fn reset() void {
    active_hooks = .{};
}

/// Dispatch the per-tick timebase hook (injected hook first, then direct `fw_core.time.onTick`).
pub fn invokeTick() void {
    if (active_hooks.on_tick) |cb| {
        cb();
        return;
    }
    if (comptime rtos_options.has_fw_core) {
        @import("fw_core").time.onTick();
    }
}

/// Dispatch the USB IRQ re-enable hook if installed.
pub fn invokeUsbIrqReenable() void {
    if (active_hooks.on_usb_irq_reenable) |cb| {
        cb();
    }
}

/// Resolve CPU clock Hz (injected hook first, then default).
pub fn resolveCpuClkHz() u32 {
    if (active_hooks.read_cpu_clk_hz) |cb| {
        const hz = cb();
        if (hz != 0) return hz;
    }
    return default_cpu_clk_hz;
}

/// Invoke the application-define callback.
pub fn invokeAppDefine(first_unused_memory: *anyopaque) void {
    if (active_hooks.on_app_define) |cb| {
        cb(first_unused_memory);
        return;
    }
    if (active_hooks.on_app_define_opt) |cb| {
        cb(first_unused_memory);
    }
}

/// Notify any installed SysTick-ready observer (and wire `fw_core.time` RTOS tick hook).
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
    notifyThreadSwitch(2);

    try std.testing.expectEqual(@as(u32, 1), State.tick_calls);
    try std.testing.expectEqual(@as(u32, 1), State.usb_calls);
    try std.testing.expectEqual(@intFromPtr(&dummy), State.app_mem);
    try std.testing.expect(State.last_ready);
    try std.testing.expectEqual(@as(cfg_mod.ThreadId, 2), State.last_tid);
}

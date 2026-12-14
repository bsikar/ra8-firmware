//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Armv8-M cross-compilation check (`zig build arm-check`).
//!
//! Compiled for BOTH `cortex_m85` and `cortex_m33` (`thumb-freestanding-eabihf`)
//! to prove that `PendSV_Handler`, `SVC_Handler`, `SysTick_Handler`, `PSPLIM`,
//! lazy FPU stacking (`vstmdbeq`/`vldmiaeq`), PMSAv8 MPU switching, and static
//! kernel instantiation assemble cleanly with zero heap dependencies.

const rtos = @import("ra8_zig_rtos");

const arm_cfg = rtos.KernelConfig{
    .max_threads = 16,
    .max_timers = 16,
    .timer_wheel_slots = 32,
    .max_mutexes = 8,
    .max_mpu_regions = 8,
    .max_grants_per_module = 4,
    .max_modules = 4,
};

const ArmKernel = rtos.Kernel(arm_cfg);
const ArmPort = rtos.Armv8mPort(arm_cfg);
const ArmModules = rtos.ModuleManager(arm_cfg);

var g_kernel: ArmKernel = undefined;
var g_stack_a: [512]u8 align(8) = undefined;
var g_modules: ArmModules = undefined;

fn workerA(_: usize) void {
    while (true) {
        g_kernel.yield() catch {};
    }
}

comptime {
    ArmPort.exportHandlers();
    ArmPort.exportModuleFaultHandlers();
}

export fn ra8_zig_rtos_arm_boot_check() callconv(.c) noreturn {
    g_kernel = ArmKernel.init();
    g_modules = ArmModules.init(&g_kernel, rtos.TzBoundary.ekRa8d2Canonical());
    rtos.ModulePortBinding(arm_cfg).bind(&g_modules);

    _ = g_kernel.createThread(.{
        .name = "worker_a",
        .entry = &workerA,
        .priority = rtos.config.prio_normal,
        .time_slice_ticks = 10,
        .stack = &g_stack_a,
        .use_fp = true,
    }) catch {};

    _ = g_kernel.start() catch {};
    rtos.arch_armv8m.initLowLevel(1_000_000_000, 1000) catch {};
    ArmPort.startFirstThread();
}

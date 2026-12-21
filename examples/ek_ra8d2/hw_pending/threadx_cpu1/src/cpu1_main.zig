//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! threadx_cpu1, CPU1 half (`RA8FW-404` / `RA8FW-1621`).

const cpu1_boot = @import("cpu1_boot");
const rtos = @import("fw_rtos");
const shared = @import("shared.zig");

pub const cpu1_hz: u32 = 250_000_000;
pub const stack_bytes = 1024;
pub const priority: rtos.Priority = 1;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 4,
    .max_timers = 4,
    .timer_wheel_slots = 8,
    .max_mutexes = 2,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = cpu1_boot.ticks_per_second,
};

const Kernel = rtos.Kernel(rtos_cfg);
const Port = rtos.Armv8mPort(rtos_cfg);

comptime {
    Port.exportHandlers();
}

var kernel: Kernel = undefined;
var stack: [stack_bytes]u8 align(8) = undefined;

fn ticker(_: usize) void {
    const block = shared.block();
    block.signature = shared.signature;
    while (true) {
        block.ticks = @truncate(kernel.ticks);
        kernel.sleep(1) catch {};
    }
}

fn cpu1Main() void {
    kernel = Kernel.init();
    Port.bind(&kernel);
    Port.initLowLevel(cpu1_hz, rtos_cfg.tick_hz) catch while (true) asm volatile ("wfi");
    _ = kernel.createThread(.{
        .name = "ticker",
        .entry = &ticker,
        .priority = priority,
        .stack = &stack,
    }) catch while (true) asm volatile ("wfi");
    _ = kernel.start() catch while (true) asm volatile ("wfi");
    Port.startFirstThread();
}

comptime {
    cpu1_boot.BindCpu1(cpu1Main).exportVectors();
}

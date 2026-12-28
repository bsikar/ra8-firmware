//! First-party Zig RTOS two-thread LED blink bring-up HIL test on the EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const rtos = @import("fw_rtos");

const blink_thread_stack_bytes: usize = 1024;
const blink_thread_priority: rtos.Priority = 4;
const blink_a_ticks: u32 = 500;
const blink_b_ticks: u32 = 1000;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 4,
    .max_timers = 2,
    .timer_wheel_slots = 4,
    .max_mutexes = 2,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = 1000,
};

const Kernel = rtos.Kernel(rtos_cfg);
const Port = rtos.Armv8mPort(rtos_cfg);

comptime {
    Port.exportHandlers();
}

var kernel: Kernel = undefined;
var thread_a_stack: [blink_thread_stack_bytes]u8 align(8) = undefined;
var thread_b_stack: [blink_thread_stack_bytes]u8 align(8) = undefined;

export var g_rtos_blink_tick: u32 = 0;

fn threadAEntry(_: usize) void {
    const tick: *volatile u32 = &g_rtos_blink_tick;
    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        tick.* += 1;
        kernel.sleep(blink_a_ticks) catch {};
    }
}

fn threadBEntry(_: usize) void {
    while (true) {
        _ = board.leds.toggle(board.leds.led2);
        kernel.sleep(blink_b_ticks) catch {};
    }
}

pub fn main() void {
    const cfg = board.bringup.Cfg{ .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2 };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) {
        while (true) asm volatile ("wfi");
    }
    kernel.initInPlace();
    Port.bind(&kernel);
    Port.initLowLevel(out.cpuclk0_hz, rtos_cfg.tick_hz) catch while (true) asm volatile ("wfi");
    _ = kernel.createThread(.{ .name = "blink_a", .entry = &threadAEntry, .priority = blink_thread_priority, .stack = &thread_a_stack }) catch while (true) asm volatile ("wfi");
    _ = kernel.createThread(.{ .name = "blink_b", .entry = &threadBEntry, .priority = blink_thread_priority, .stack = &thread_b_stack }) catch while (true) asm volatile ("wfi");
    _ = kernel.start() catch while (true) asm volatile ("wfi");
    Port.startFirstThread();
}

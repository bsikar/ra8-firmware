//! First-party Zig RTOS two-thread LED blink bring-up HIL test on the EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const rtos = @import("fw_rtos");

const k_blink_thread_stack_bytes: usize = 1024;
const k_blink_thread_priority: rtos.Priority = 4;
const k_blink_a_ticks: u32 = 500;
const k_blink_b_ticks: u32 = 1000;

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

var s_kernel: Kernel = undefined;
var s_thread_a_stack: [k_blink_thread_stack_bytes]u8 align(8) = undefined;
var s_thread_b_stack: [k_blink_thread_stack_bytes]u8 align(8) = undefined;

export var g_threadx_blink_tick: u32 = 0;

fn threadAEntry(_: usize) void {
    const tick: *volatile u32 = &g_threadx_blink_tick;
    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        tick.* += 1;
        s_kernel.sleep(k_blink_a_ticks) catch {};
    }
}

fn threadBEntry(_: usize) void {
    while (true) {
        _ = board.leds.toggle(board.leds.led2);
        s_kernel.sleep(k_blink_b_ticks) catch {};
    }
}

pub fn main() void {
    const cfg = board.bringup.Cfg{ .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2 };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) {
        while (true) asm volatile ("wfi");
    }
    s_kernel.initInPlace();
    Port.bind(&s_kernel);
    Port.initLowLevel(out.cpuclk0_hz, rtos_cfg.tick_hz) catch while (true) asm volatile ("wfi");
    _ = s_kernel.createThread(.{ .name = "blink_a", .entry = &threadAEntry, .priority = k_blink_thread_priority, .stack = &s_thread_a_stack }) catch while (true) asm volatile ("wfi");
    _ = s_kernel.createThread(.{ .name = "blink_b", .entry = &threadBEntry, .priority = k_blink_thread_priority, .stack = &s_thread_b_stack }) catch while (true) asm volatile ("wfi");
    _ = s_kernel.start() catch while (true) asm volatile ("wfi");
    Port.startFirstThread();
}

//! First-party Zig RTOS two-thread LED blink bring-up HIL test on the EK-RA8D2.

const rtos = @import("fw_rtos");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_ra8_board_bringup_led2: u32 = 1 << 1;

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

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}

var s_kernel: Kernel = undefined;
var s_thread_a_stack: [k_blink_thread_stack_bytes]u8 align(8) = undefined;
var s_thread_b_stack: [k_blink_thread_stack_bytes]u8 align(8) = undefined;

export var g_threadx_blink_tick: u32 = 0;

fn threadAEntry(_: usize) void {
    const tick: *volatile u32 = &g_threadx_blink_tick;
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        tick.* += 1;
        s_kernel.sleep(k_blink_a_ticks) catch {};
    }
}

fn threadBEntry(_: usize) void {
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led2);
        s_kernel.sleep(k_blink_b_ticks) catch {};
    }
}

pub fn main() void {
    const cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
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

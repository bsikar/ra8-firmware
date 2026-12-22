//! First-party Zig RTOS SysTick retune-to-live-CPUCLK0 demo.

const rtos = @import("fw_rtos");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_fw_clock_module_core: u8 = 1;
const k_ra8_rtos_tick_hz: u32 = 1000;

const k_retune_thread_stack_bytes: usize = 1024;
const k_retune_thread_priority: rtos.Priority = 4;
const k_retune_loop_ticks: u32 = 250;
const k_retune_syst_rvr_addr: usize = 0xE000E014;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 4,
    .max_timers = 2,
    .timer_wheel_slots = 4,
    .max_mutexes = 2,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = k_ra8_rtos_tick_hz,
};

const Kernel = rtos.Kernel(rtos_cfg);
const Port = rtos.Armv8mPort(rtos_cfg);

comptime {
    Port.exportHandlers();
}

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const FwClockModule = extern struct { kind: u8 = 0, index: u8 = 0 };

comptime {
    if (@sizeOf(FwClockModule) != 2) @compileError("FwClockModule size mismatch");
}

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn fw_clock_rate_for(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) callconv(.c) u16;

export var g_threadx_retune_tick: u32 = 0;
export var g_threadx_retune_reload: u32 = 0;
export var g_threadx_retune_bad: u32 = 0;

var s_kernel: Kernel = undefined;
var s_retune_stack: [k_retune_thread_stack_bytes]u8 align(8) = undefined;

fn readSystRvr() u32 {
    const rvr: *const volatile u32 = @ptrFromInt(k_retune_syst_rvr_addr);
    return rvr.*;
}

fn threadEntry(_: usize) void {
    const tick: *volatile u32 = &g_threadx_retune_tick;
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        tick.* += 1;
        s_kernel.sleep(k_retune_loop_ticks) catch {};
    }
}

pub fn main() void {
    const cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) while (true) asm volatile ("wfi");
    ra8_isr_globals_enable();

    var cpuclk_hz: u32 = 0;
    const clk_core = FwClockModule{ .kind = k_fw_clock_module_core, .index = 0 };
    const clk_err = fw_clock_rate_for(ra8_board_clock(), clk_core, &cpuclk_hz);

    s_kernel.initInPlace();
    Port.bind(&s_kernel);

    const expected = rtos.timer.systickReloadFor(cpuclk_hz, k_ra8_rtos_tick_hz) catch 0;
    const retune_ok = if (clk_err == k_ra8_ok and expected != 0) blk: {
        Port.initLowLevel(cpuclk_hz, k_ra8_rtos_tick_hz) catch break :blk false;
        break :blk true;
    } else false;

    const live_rvr = readSystRvr();
    const rel_ptr: *volatile u32 = &g_threadx_retune_reload;
    const bad_ptr: *volatile u32 = &g_threadx_retune_bad;
    rel_ptr.* = expected;
    if (!retune_ok or clk_err != k_ra8_ok or live_rvr != expected) {
        bad_ptr.* = 1;
    }

    _ = s_kernel.createThread(.{ .name = "retune", .entry = &threadEntry, .priority = k_retune_thread_priority, .stack = &s_retune_stack }) catch while (true) asm volatile ("wfi");
    _ = s_kernel.start() catch while (true) asm volatile ("wfi");
    Port.startFirstThread();
}

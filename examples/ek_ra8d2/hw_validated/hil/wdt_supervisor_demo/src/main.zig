//! WDT supervisor abstraction HIL demo for EK-RA8D2 on `fw_rtos`.

const rtos = @import("fw_rtos");

const k_ra8_ok: u32 = 0;
const k_ra8_wdt_timeout_1024: u8 = 0;
const k_ra8_wdt_clkdiv_4: u8 = 1;
const k_ra8_wdt_window_start_100: u8 = 3;
const k_ra8_wdt_window_end_0: u8 = 3;
const k_ra8_wdt_on_expiry_nmi: u8 = 0;
const k_ra8_wdt_sleep_stop_count: u8 = 1;

const k_stack_bytes: u32 = 1024;
const k_priority: rtos.Priority = 5;
const k_worker_a_period_ms: u32 = 100;
const k_worker_b_period_ms: u32 = 250;
const k_worker_a_deadline_ms: u32 = 500;
const k_worker_b_deadline_ms: u32 = 750;
const k_sup_period_ms: u32 = 50;

const k_step_start: u32 = 0;
const k_step_wdt_init: u32 = 1;
const k_step_supervisor_init: u32 = 2;
const k_step_worker_a_reg: u32 = 3;
const k_step_worker_b_reg: u32 = 4;
const k_step_supervisor_started: u32 = 5;
const k_err_none: u32 = 0xFFFFFFFF;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 6,
    .max_timers = 4,
    .timer_wheel_slots = 8,
    .max_mutexes = 4,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = 1000,
};

const Kernel = rtos.Kernel(rtos_cfg);
const Port = rtos.Armv8mPort(rtos_cfg);
const FwOs = rtos.FwOsRuntime(rtos_cfg);

comptime {
    Port.exportHandlers();
    FwOs.exportCSymbols();
}

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const WdtCfg = extern struct { timeout: u8 = 0, clock_div: u8 = 0, window_start: u8 = 0, window_end: u8 = 0, on_expiry: u8 = 0, stop_in_sleep: u8 = 0 };
const WdtSupCfg = extern struct { stack: ?*anyopaque = null, stack_size_bytes: u32 = 0, priority: u32 = 0, refresh_period_ms: u32 = 0, refresh: ?*const fn () callconv(.c) void = null };

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
inline fn ra8_wdt_init(cfg: *const WdtCfg) u32 {
    const Abi = struct {
        extern fn ra8_wdt_init(cfg: *const WdtCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_init(cfg));
}
extern fn ra8_wdt_refresh_deferred() callconv(.c) void;
inline fn fw_wdt_supervisor_init(cfg: *const WdtSupCfg) u32 {
    const Abi = struct {
        extern fn fw_wdt_supervisor_init(cfg: *const WdtSupCfg) callconv(.c) u16;
    };
    return @intCast(Abi.fw_wdt_supervisor_init(cfg));
}
inline fn fw_wdt_supervisor_register_thread(name: [*:0]const u8, deadline_ms: u32, out_handle: *u8) u32 {
    const Abi = struct {
        extern fn fw_wdt_supervisor_register_thread(name: [*:0]const u8, deadline_ms: u32, out_handle: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_wdt_supervisor_register_thread(name, deadline_ms, out_handle));
}
inline fn fw_wdt_supervisor_checkin(handle: u8) u32 {
    const Abi = struct {
        extern fn fw_wdt_supervisor_checkin(handle: u8) callconv(.c) u16;
    };
    return @intCast(Abi.fw_wdt_supervisor_checkin(handle));
}
inline fn fw_wdt_supervisor_start() u32 {
    const Abi = struct {
        extern fn fw_wdt_supervisor_start() callconv(.c) u16;
    };
    return @intCast(Abi.fw_wdt_supervisor_start());
}

var s_kernel: Kernel = undefined;
var s_thread_a_stack: [k_stack_bytes]u8 align(8) = undefined;
var s_thread_b_stack: [k_stack_bytes]u8 align(8) = undefined;
var s_sup_stack: [k_stack_bytes]u8 align(8) = undefined;
var s_handle_a: u8 = 0;
var s_handle_b: u8 = 0;

pub export var g_wdt_supervisor_demo_tick: u32 = 0;
pub export var g_wdt_supervisor_demo_step: u32 = k_step_start;
pub export var g_wdt_supervisor_demo_last_err: u32 = k_err_none;

fn halt() noreturn {
    while (true) asm volatile ("wfi");
}

fn bringUp() void {
    const wdt_cfg: WdtCfg = .{
        .timeout = k_ra8_wdt_timeout_1024,
        .clock_div = k_ra8_wdt_clkdiv_4,
        .window_start = k_ra8_wdt_window_start_100,
        .window_end = k_ra8_wdt_window_end_0,
        .on_expiry = k_ra8_wdt_on_expiry_nmi,
        .stop_in_sleep = k_ra8_wdt_sleep_stop_count,
    };
    const p_err: *volatile u32 = &g_wdt_supervisor_demo_last_err;
    const p_step: *volatile u32 = &g_wdt_supervisor_demo_step;

    var err = ra8_wdt_init(&wdt_cfg);
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_wdt_init;

    const sup_cfg: WdtSupCfg = .{
        .stack = &s_sup_stack,
        .stack_size_bytes = k_stack_bytes,
        .priority = k_priority + 1,
        .refresh_period_ms = k_sup_period_ms,
        .refresh = ra8_wdt_refresh_deferred,
    };
    err = fw_wdt_supervisor_init(&sup_cfg);
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_supervisor_init;

    err = fw_wdt_supervisor_register_thread("worker_a", k_worker_a_deadline_ms, &s_handle_a);
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_worker_a_reg;

    err = fw_wdt_supervisor_register_thread("worker_b", k_worker_b_deadline_ms, &s_handle_b);
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_worker_b_reg;

    err = fw_wdt_supervisor_start();
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_supervisor_started;
}

fn workerA(_: usize) void {
    bringUp();
    const p_tick: *volatile u32 = &g_wdt_supervisor_demo_tick;
    while (true) {
        if (fw_wdt_supervisor_checkin(s_handle_a) == k_ra8_ok) {
            p_tick.* += 1;
        }
        s_kernel.sleep(k_worker_a_period_ms) catch {};
    }
}

fn workerB(_: usize) void {
    s_kernel.sleep(k_worker_b_period_ms) catch {};
    while (true) {
        _ = fw_wdt_supervisor_checkin(s_handle_b);
        s_kernel.sleep(k_worker_b_period_ms) catch {};
    }
}

pub fn main() void {
    const bcfg: BringupCfg = .{};
    var bout: BringupOut = .{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) halt();

    s_kernel.initInPlace();
    Port.bind(&s_kernel);
    FwOs.bind(&s_kernel);
    Port.initLowLevel(bout.cpuclk0_hz, rtos_cfg.tick_hz) catch halt();
    _ = s_kernel.createThread(.{ .name = "wdt_sup_a", .entry = &workerA, .priority = k_priority, .stack = &s_thread_a_stack }) catch halt();
    _ = s_kernel.createThread(.{ .name = "wdt_sup_b", .entry = &workerB, .priority = k_priority, .stack = &s_thread_b_stack }) catch halt();
    _ = s_kernel.start() catch halt();
    Port.startFirstThread();
}

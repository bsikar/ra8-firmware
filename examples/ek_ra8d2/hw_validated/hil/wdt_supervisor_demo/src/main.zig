//! WDT supervisor abstraction HIL demo for EK-RA8D2.

const k_ra8_ok: u32 = 0;
const k_ra8_wdt_timeout_1024: u8 = 0;
const k_ra8_wdt_clkdiv_4: u8 = 1;
const k_ra8_wdt_window_start_100: u8 = 3;
const k_ra8_wdt_window_end_0: u8 = 3;
const k_ra8_wdt_on_expiry_nmi: u8 = 0;
const k_ra8_wdt_sleep_stop_count: u8 = 1;

const k_tx_success: u32 = 0;
const k_tx_no_time_slice: u32 = 0;
const k_tx_auto_start: u32 = 1;
const k_tx_thread_bytes: usize = 176;

const k_stack_bytes: u32 = 1024;
const k_priority: u32 = 5;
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

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
const WdtCfg = extern struct {
    timeout: u8 = 0,
    clock_div: u8 = 0,
    window_start: u8 = 0,
    window_end: u8 = 0,
    on_expiry: u8 = 0,
    stop_in_sleep: u8 = 0,
};
const WdtSupCfg = extern struct {
    stack: ?*anyopaque = null,
    stack_size_bytes: u32 = 0,
    priority: u32 = 0,
    refresh_period_ms: u32 = 0,
};

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
extern fn ra8_wdt_init(cfg: *const WdtCfg) callconv(.c) u32;
extern fn ra8_wdt_supervisor_init(cfg: *const WdtSupCfg) callconv(.c) u32;
extern fn ra8_wdt_supervisor_register_thread(name: [*:0]const u8, deadline_ms: u32, out_handle: *u8) callconv(.c) u32;
extern fn ra8_wdt_supervisor_checkin(handle: u8) callconv(.c) u32;
extern fn ra8_wdt_supervisor_start() callconv(.c) u32;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(
    thread_ptr: *anyopaque,
    name_ptr: [*:0]u8,
    entry_function: *const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    thread_control_block_size: u32,
) callconv(.c) u32;

var s_thread_a_stack: [k_stack_bytes]u8 align(8) = undefined;
var s_thread_b_stack: [k_stack_bytes]u8 align(8) = undefined;
var s_sup_stack: [k_stack_bytes]u8 align(8) = undefined;
var s_thread_a: [k_tx_thread_bytes]u8 align(4) = undefined;
var s_thread_b: [k_tx_thread_bytes]u8 align(4) = undefined;
var s_handle_a: u8 = 0;
var s_handle_b: u8 = 0;
var s_name_a: [10]u8 = "wdt_sup_a\x00".*;
var s_name_b: [10]u8 = "wdt_sup_b\x00".*;

pub export var g_wdt_supervisor_demo_tick: u32 = 0;
pub export var g_wdt_supervisor_demo_step: u32 = k_step_start;
pub export var g_wdt_supervisor_demo_last_err: u32 = k_err_none;

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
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
    };
    err = ra8_wdt_supervisor_init(&sup_cfg);
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_supervisor_init;

    err = ra8_wdt_supervisor_register_thread("worker_a", k_worker_a_deadline_ms, &s_handle_a);
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_worker_a_reg;

    err = ra8_wdt_supervisor_register_thread("worker_b", k_worker_b_deadline_ms, &s_handle_b);
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_worker_b_reg;

    err = ra8_wdt_supervisor_start();
    p_err.* = err;
    if (err != k_ra8_ok) halt();
    p_step.* = k_step_supervisor_started;
}

fn workerA(_: u32) callconv(.c) void {
    bringUp();
    const p_tick: *volatile u32 = &g_wdt_supervisor_demo_tick;
    while (true) {
        if (ra8_wdt_supervisor_checkin(s_handle_a) == k_ra8_ok) {
            p_tick.* += 1;
        }
        _ = _tx_thread_sleep(k_worker_a_period_ms);
    }
}

fn workerB(_: u32) callconv(.c) void {
    _ = _tx_thread_sleep(k_worker_b_period_ms);
    while (true) {
        _ = ra8_wdt_supervisor_checkin(s_handle_b);
        _ = _tx_thread_sleep(k_worker_b_period_ms);
    }
}

pub export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    if (_txe_thread_create(
        &s_thread_a,
        @ptrCast(&s_name_a),
        workerA,
        0,
        &s_thread_a_stack,
        k_stack_bytes,
        k_priority,
        k_priority,
        k_tx_no_time_slice,
        k_tx_auto_start,
        k_tx_thread_bytes,
    ) != k_tx_success) halt();
    if (_txe_thread_create(
        &s_thread_b,
        @ptrCast(&s_name_b),
        workerB,
        0,
        &s_thread_b_stack,
        k_stack_bytes,
        k_priority,
        k_priority,
        k_tx_no_time_slice,
        k_tx_auto_start,
        k_tx_thread_bytes,
    ) != k_tx_success) halt();
}

export fn main() callconv(.c) void {
    const bcfg: BringupCfg = .{};
    var bout: BringupOut = .{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) halt();
    _tx_initialize_kernel_enter();
    halt();
}

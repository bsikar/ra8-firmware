//! Eclipse ThreadX bring-up HIL test on the EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_ra8_board_bringup_led2: u32 = 1 << 1;

const k_blink_thread_stack_bytes: usize = 1024;
const k_blink_thread_priority: u32 = 4;
const k_blink_a_ticks: u32 = 500;
const k_blink_b_ticks: u32 = 1000;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

const TxThread = extern struct { raw: [44]u32 = @splat(0) };
const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

comptime {
    if (@sizeOf(TxThread) != 176) @compileError("TxThread size mismatch");
}

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u16;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u16;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(
    thread_ptr: *TxThread,
    name_ptr: [*:0]u8,
    entry_function: *const fn (u32) callconv(.c) void,
    entry_input: u32,
    stack_start: ?*anyopaque,
    stack_size: u32,
    priority: u32,
    preempt_threshold: u32,
    time_slice: u32,
    auto_start: u32,
    thread_control_block_size: u32,
) callconv(.c) u32;

var s_thread_a_stack: [k_blink_thread_stack_bytes]u8 align(8) = undefined;
var s_thread_b_stack: [k_blink_thread_stack_bytes]u8 align(8) = undefined;
var s_thread_a: TxThread = .{};
var s_thread_b: TxThread = .{};
var s_thread_a_name = "blink_a".*;
var s_thread_b_name = "blink_b".*;

export var g_threadx_blink_tick: u32 = 0;

fn threadAEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    const tick: *volatile u32 = &g_threadx_blink_tick;
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        tick.* += 1;
        _ = _tx_thread_sleep(k_blink_a_ticks);
    }
}

fn threadBEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led2);
        _ = _tx_thread_sleep(k_blink_b_ticks);
    }
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    if (_txe_thread_create(
        &s_thread_a,
        &s_thread_a_name,
        &threadAEntry,
        0,
        @ptrCast(&s_thread_a_stack),
        k_blink_thread_stack_bytes,
        k_blink_thread_priority,
        k_blink_thread_priority,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != TX_SUCCESS) {
        while (true) {
            asm volatile ("wfi");
        }
    }
    if (_txe_thread_create(
        &s_thread_b,
        &s_thread_b_name,
        &threadBEntry,
        0,
        @ptrCast(&s_thread_b_stack),
        k_blink_thread_stack_bytes,
        k_blink_thread_priority,
        k_blink_thread_priority,
        TX_NO_TIME_SLICE,
        TX_AUTO_START,
        @sizeOf(TxThread),
    ) != TX_SUCCESS) {
        while (true) {
            asm volatile ("wfi");
        }
    }
}

export fn main() callconv(.c) void {
    const cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        while (true) {
            asm volatile ("wfi");
        }
    }
    _tx_initialize_kernel_enter();
    while (true) {
        asm volatile ("wfi");
    }
}

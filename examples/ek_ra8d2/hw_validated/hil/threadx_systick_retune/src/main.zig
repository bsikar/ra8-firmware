//! Eclipse ThreadX SysTick retune-to-live-CPUCLK0 demo.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_fw_clock_module_core: u8 = 1;
const k_ra8_threadx_tick_hz: u32 = 1000;

const k_retune_thread_stack_bytes: usize = 1024;
const k_retune_thread_priority: u32 = 4;
const k_retune_loop_ticks: u32 = 250;
const k_retune_syst_rvr_addr: usize = 0xE000E014;

const TX_SUCCESS: u32 = 0;
const TX_NO_TIME_SLICE: u32 = 0;
const TX_AUTO_START: u32 = 1;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const FwClockModule = extern struct { kind: u8 = 0, index: u8 = 0 };
const TxThread = extern struct { raw: [44]u32 = @splat(0) };

comptime {
    if (@sizeOf(FwClockModule) != 2) @compileError("FwClockModule size mismatch");
    if (@sizeOf(TxThread) != 176) @compileError("TxThread size mismatch");
}

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u16;
extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn fw_clock_rate_for(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) callconv(.c) u16;
extern fn ra8_threadx_clock_bind(clk: ?*const anyopaque) callconv(.c) u16;
extern fn ra8_threadx_systick_retune() callconv(.c) u16;
extern fn ra8_threadx_systick_reload_for(cpuclk_hz: u32, tick_hz: u32, out_reload: *u32) callconv(.c) u16;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(t: *TxThread, n: [*:0]u8, e: *const fn (u32) callconv(.c) void, i: u32, s: ?*anyopaque, l: u32, p: u32, r: u32, c: u32, a: u32, sz: u32) callconv(.c) u32;

export var g_threadx_retune_tick: u32 = 0;
export var g_threadx_retune_reload: u32 = 0;
export var g_threadx_retune_bad: u32 = 0;

var s_retune_stack: [k_retune_thread_stack_bytes]u8 align(8) = undefined;
var s_retune_thread: TxThread = .{};
var s_thread_name = "retune".*;

fn readSystRvr() u32 {
    const rvr: *const volatile u32 = @ptrFromInt(k_retune_syst_rvr_addr);
    return rvr.*;
}

fn threadEntry(thread_input: u32) callconv(.c) void {
    _ = thread_input;
    const tick: *volatile u32 = &g_threadx_retune_tick;
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        tick.* += 1;
        _ = _tx_thread_sleep(k_retune_loop_ticks);
    }
}

export fn tx_application_define(first_unused_memory: ?*anyopaque) callconv(.c) void {
    _ = first_unused_memory;
    const bind_err = ra8_threadx_clock_bind(ra8_board_clock());
    const retune_err = if (bind_err == k_ra8_ok) ra8_threadx_systick_retune() else bind_err;

    var cpuclk_hz: u32 = 0;
    var expected: u32 = 0;
    const clk_core = FwClockModule{ .kind = k_fw_clock_module_core, .index = 0 };
    const clk_err = fw_clock_rate_for(ra8_board_clock(), clk_core, &cpuclk_hz);
    const rel_err = ra8_threadx_systick_reload_for(cpuclk_hz, k_ra8_threadx_tick_hz, &expected);
    const live_rvr = readSystRvr();

    const rel_ptr: *volatile u32 = &g_threadx_retune_reload;
    const bad_ptr: *volatile u32 = &g_threadx_retune_bad;
    rel_ptr.* = expected;
    if (retune_err != k_ra8_ok or clk_err != k_ra8_ok or rel_err != k_ra8_ok or live_rvr != expected) {
        bad_ptr.* = 1;
    }

    if (_txe_thread_create(&s_retune_thread, &s_thread_name, &threadEntry, 0, @ptrCast(&s_retune_stack), k_retune_thread_stack_bytes, k_retune_thread_priority, k_retune_thread_priority, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TxThread)) != TX_SUCCESS) {
        while (true) asm volatile ("wfi");
    }
}

export fn main() callconv(.c) void {
    const cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        while (true) asm volatile ("wfi");
    }
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
    while (true) asm volatile ("wfi");
}

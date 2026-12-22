//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT0 overflow interrupt -> NVIC -> ISR demo for EK-RA8D2.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_led1: u8 = 0;
const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_1: u8 = 0;

const k_gpt_irq_demo_period: u32 = 0x0000FFFF;
const k_gpt_irq_demo_loop_ms: u32 = 100;
const k_gpt_irq_demo_priority: u8 = 3;
const k_gpt_irq_demo_channel: u8 = 0;
const k_gpt_irq_demo_ovf_event: u16 = 0x0C1;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_gpt_cfg_t = extern struct {
    mode: u8,
    prescaler: u8,
    period: u32,
    duty_a: u32,
    duty_b: u32,
    auto_start: bool,
};
const IsrFn = *const fn (?*anyopaque) callconv(.c) void;

comptime {
    if (@sizeOf(ra8_gpt_cfg_t) != 20) @compileError("ra8_gpt_cfg_t");
}

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_toggle(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_init() callconv(.c) ra8_err_t;
extern fn ra8_isr_register(event: u16, handler: IsrFn, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) callconv(.c) ra8_err_t;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_gpt_init(channel: u8, cfg: *const ra8_gpt_cfg_t) callconv(.c) ra8_err_t;
extern fn ra8_gpt_start_free_run(channel: u8, period: u32) callconv(.c) ra8_err_t;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

pub export var g_gpt_irq_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn gptIrqIsr(_: ?*anyopaque) callconv(.c) void {
    const p: *volatile u32 = @ptrCast(&g_gpt_irq_count);
    p.* += 1;
    _ = ra8_board_led_toggle(k_ra8_board_led1);
}

fn setupOrHalt() void {
    const cfg: ra8_board_bringup_cfg_t = .{ .leds_mask = k_ra8_board_bringup_led1 };
    var out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn arm() ra8_err_t {
    var err = ra8_isr_init();
    if (err != k_ra8_ok) return err;
    err = ra8_isr_register(k_gpt_irq_demo_ovf_event, gptIrqIsr, null, k_gpt_irq_demo_priority, null);
    if (err != k_ra8_ok) return err;
    const cfg: ra8_gpt_cfg_t = .{
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_1,
        .period = k_gpt_irq_demo_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = false,
    };
    err = ra8_gpt_init(k_gpt_irq_demo_channel, &cfg);
    if (err != k_ra8_ok) return err;
    return ra8_gpt_start_free_run(k_gpt_irq_demo_channel, k_gpt_irq_demo_period);
}

pub fn main() void {
    setupOrHalt();
    if (arm() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    while (true) {
        ra8_delay_ms(k_gpt_irq_demo_loop_ms);
    }
}

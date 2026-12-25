//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT0 overflow interrupt -> NVIC -> ISR demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ra8_err_t = core.ra8_err_t;
const k_ra8_ok: ra8_err_t = core.err.ok;

const k_gpt_irq_demo_period: u32 = 0x0000FFFF;
const k_gpt_irq_demo_loop_ms: u32 = 100;
const k_gpt_irq_demo_priority: u8 = 3;
const k_gpt_irq_demo_channel: u8 = 0;
const k_gpt_irq_demo_ovf_event: u16 = 0x0C1;

extern fn ra8_gpt_start_free_run(channel: u8, period: u32) callconv(.c) ra8_err_t;

pub export var g_gpt_irq_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn gptIrqIsr(_: ?*anyopaque) callconv(.c) void {
    const p: *volatile u32 = @ptrCast(&g_gpt_irq_count);
    p.* += 1;
    _ = board.leds.toggle(board.leds.led1);
}

fn setupOrHalt() void {
    const cfg: board.bringup.Cfg = .{ .leds_mask = board.bringup.Leds.led1 };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn arm() ra8_err_t {
    var err = hal.isr.init();
    if (err != k_ra8_ok) return err;
    err = hal.isr.register(k_gpt_irq_demo_ovf_event, &gptIrqIsr, null, k_gpt_irq_demo_priority, null);
    if (err != k_ra8_ok) return err;
    const cfg: hal.gpt.Cfg = .{
        .mode = hal.gpt.Mode.saw_pwm,
        .prescaler = hal.gpt.Prescaler.div_1,
        .period = k_gpt_irq_demo_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = false,
    };
    err = hal.abi.ra8_gpt_init(k_gpt_irq_demo_channel, &cfg);
    if (err != k_ra8_ok) return err;
    return ra8_gpt_start_free_run(k_gpt_irq_demo_channel, k_gpt_irq_demo_period);
}

pub fn main() void {
    setupOrHalt();
    if (arm() != k_ra8_ok) panicHalt();
    hal.isr.enableGlobals();
    while (true) {
        core.time.delayMs(k_gpt_irq_demo_loop_ms);
    }
}

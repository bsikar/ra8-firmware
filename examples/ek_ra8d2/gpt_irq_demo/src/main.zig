//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT0 overflow interrupt -> NVIC -> ISR demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const Ra8Err = core.err.Err;

const gpt_irq_demo_period: u32 = 0x0000FFFF;
const gpt_irq_demo_loop_ms: u32 = 100;
const gpt_irq_demo_priority: u8 = 3;
const gpt_irq_demo_channel: u8 = 0;
const gpt_irq_demo_ovf_event: u16 = 0x0C1;

const ra8_gpt_start_free_run = hal.direct.ra8_gpt_start_free_run;
pub export var g_gpt_irq_count: u32 = 0;
pub export var g_gpt_irq_err: u32 = 0;

fn recordErr() void {
    const err_ptr: *volatile u32 = &g_gpt_irq_err;
    err_ptr.* +%= 1;
}

fn panicHalt() noreturn {
    recordErr();
    while (true) {
        asm volatile ("wfi");
    }
}

fn gptIrqIsr(_: ?*anyopaque) void {
    const p: *volatile u32 = @ptrCast(&g_gpt_irq_count);
    p.* += 1;
    if (board.leds.toggle(board.leds.led1) != core.err.ok) {
        recordErr();
    }
}

fn setupOrHalt() void {
    const cfg: board.bringup.Cfg = .{ .leds_mask = board.bringup.Leds.led1 };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != core.err.ok) panicHalt();
}

fn arm() Ra8Err {
    var err = hal.isr.init();
    if (err != core.err.ok) return err;
    err = hal.isr.register(gpt_irq_demo_ovf_event, &gptIrqIsr, null, gpt_irq_demo_priority, null);
    if (err != core.err.ok) return err;
    const cfg: hal.gpt.Cfg = .{
        .mode = hal.gpt.Mode.saw_pwm,
        .prescaler = hal.gpt.Prescaler.div_1,
        .period = gpt_irq_demo_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = false,
    };
    err = hal.abi.ra8_gpt_init(gpt_irq_demo_channel, &cfg);
    if (err != core.err.ok) return err;
    return ra8_gpt_start_free_run(gpt_irq_demo_channel, gpt_irq_demo_period);
}

pub fn main() void {
    setupOrHalt();
    if (arm() != core.err.ok) panicHalt();
    hal.isr.enableGlobals();
    while (true) {
        core.time.delayMs(gpt_irq_demo_loop_ms);
    }
}

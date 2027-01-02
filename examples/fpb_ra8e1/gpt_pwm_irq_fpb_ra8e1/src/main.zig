//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 GPT0 saw-wave PWM + overflow status/IRQ verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const gpt_channel: u8 = 0;
const gpt_period: u32 = 0x0000_0FFF;
const gpt_ovf_event: u16 = 0x0C1;
const gpt_irq_prio: u8 = 3;
const poll_limit: u32 = 200_000;

export var g_gpt_irq_count: u32 = 0;
export var g_gpt_pwm_pass: u32 = 0;
export var g_gpt_pwm_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_gpt_pwm_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

fn gptOvfIsr(_: ?*anyopaque) void {
    const p: *volatile u32 = &g_gpt_irq_count;
    p.* +%= 1;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL bringup\r\n");

    if (hal.isr.init() != ok) failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL isr_init\r\n");
    if (hal.isr.register(gpt_ovf_event, &gptOvfIsr, null, gpt_irq_prio, null) != ok) {
        failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL isr_register\r\n");
    }
    hal.isr.enableGlobals();

    const cfg: hal.gpt.Cfg = .{
        .mode = hal.gpt.Mode.saw_pwm,
        .prescaler = hal.gpt.Prescaler.div_1,
        .period = gpt_period,
        .duty_a = gpt_period / 4,
        .duty_b = 0,
        .auto_start = true,
    };
    if (hal.abi.ra8_gpt_init(gpt_channel, &cfg) != ok) failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL gpt_init\r\n");

    var first: u32 = 0;
    if (hal.abi.ra8_gpt_read(gpt_channel, &first) != ok) failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL read0\r\n");

    const duties = [_]u32{ gpt_period / 4, gpt_period / 2, (gpt_period * 3) / 4 };
    var saw_advance = false;
    var saw_event = false;

    for (duties) |duty| {
        if (hal.abi.ra8_gpt_set_duty(gpt_channel, hal.gpt.Ccr.a, duty) != ok) {
            failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL set_duty\r\n");
        }
        var iter: u32 = 0;
        while (iter < poll_limit) : (iter += 1) {
            var now: u32 = 0;
            if (hal.abi.ra8_gpt_read(gpt_channel, &now) != ok) {
                failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL read\r\n");
            }
            if (now != first) saw_advance = true;
            var st: u32 = 0;
            if (hal.abi.ra8_gpt_get_status(gpt_channel, &st) != ok) {
                failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL status\r\n");
            }
            const irq_cnt: u32 = @as(*const volatile u32, &g_gpt_irq_count).*;
            if (irq_cnt > 0 or (st & (hal.gpt.Status.overflow | hal.gpt.Status.ccra)) != 0) {
                saw_event = true;
                _ = hal.abi.ra8_gpt_clear_status(gpt_channel, st);
                break;
            }
        }
    }

    if (!saw_advance or !saw_event) failHalt("gpt_pwm_irq_fpb_ra8e1: FAIL no_tick\r\n");

    const pp: *volatile u32 = &g_gpt_pwm_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("gpt_pwm_irq_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}

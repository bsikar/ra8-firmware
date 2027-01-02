//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 GPT16E0 saw-wave PWM compare-match and overflow IRQ example.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const gpt0_mmio = hal.mmio.FixedMmio(0x4016_9000){};

const mstp_off_e: usize = 0x10;
const mstp_gpt0_bit: u32 = @as(u32, 1) << 31;

const gpt_off_gtcr: usize = 0x2C;
const gpt_off_gtior: usize = 0x34;
const gpt_off_gtst: usize = 0x3C;
const gpt_off_gtcnt: usize = 0x48;
const gpt_off_gtccra: usize = 0x4C;
const gpt_off_gtccrb: usize = 0x50;
const gpt_off_gtpr: usize = 0x64;

const event_gpt0_cca: u32 = 0x0C0;
const event_gpt0_ovf: u32 = 0x0C6;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

const pwm_period: u32 = 999;
const pwm_duty_a: u32 = 250;
const pwm_duty_b: u32 = 750;
const poll_budget: u32 = 400_000;

export var g_gpt_pwm_pass: u32 = 0;
export var g_gpt_pwm_fail: u32 = 0;
export var g_gpt_ovf_irqs: u32 = 0;
export var g_gpt_cca_irqs: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    gpt0_mmio.write32(gpt_off_gtst, gpt0_mmio.read32(gpt_off_gtst) & ~(@as(u32, 1) << 6));
    const ptr: *volatile u32 = &g_gpt_ovf_irqs;
    ptr.* = ptr.* +% 1;
}

pub export fn IRQ1_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 1 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    gpt0_mmio.write32(gpt_off_gtst, gpt0_mmio.read32(gpt_off_gtst) & ~(@as(u32, 1) << 0));
    const ptr: *volatile u32 = &g_gpt_cca_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_gpt_pwm_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

pub fn main() void {
    const cfg = board.bringup.Cfg{
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &rates) != board.Err.ok) {
        recordFail();
        return;
    }

    mstp_mmio.rmw32(mstp_off_e, mstp_gpt0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_e);

    gpt0_mmio.write32(gpt_off_gtcr, 0);
    gpt0_mmio.write32(gpt_off_gtcnt, 0);
    gpt0_mmio.write32(gpt_off_gtpr, pwm_period);
    gpt0_mmio.write32(gpt_off_gtccra, pwm_duty_a);
    gpt0_mmio.write32(gpt_off_gtccrb, pwm_duty_b);
    gpt0_mmio.write32(gpt_off_gtior, 0x0000_0109);

    if (gpt0_mmio.read32(gpt_off_gtpr) != pwm_period or
        gpt0_mmio.read32(gpt_off_gtccra) != pwm_duty_a or
        gpt0_mmio.read32(gpt_off_gtccrb) != pwm_duty_b)
    {
        recordFail();
        return;
    }

    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_gpt0_ovf);
    icu_mmio.write32(dev_map.ielsr_off + 1 * 4, event_gpt0_cca);
    nvic_icpr.write32(0, 0x03);
    nvic_iser.write32(0, 0x03);
    hal.isr.enableGlobals();

    gpt0_mmio.write32(gpt_off_gtcr, 1);

    const pass_ptr: *volatile u32 = &g_gpt_pwm_pass;
    const ovf_ptr: *const volatile u32 = &g_gpt_ovf_irqs;
    const cca_ptr: *const volatile u32 = &g_gpt_cca_irqs;

    while (true) {
        const prev_ovf = ovf_ptr.*;
        const prev_cca = cca_ptr.*;
        var waited: u32 = 0;
        var saw_advance = false;
        while (waited < poll_budget) : (waited += 1) {
            if (ovf_ptr.* != prev_ovf and cca_ptr.* != prev_cca) {
                saw_advance = true;
                break;
            }
        }
        if (!saw_advance or
            gpt0_mmio.read32(gpt_off_gtpr) != pwm_period or
            gpt0_mmio.read32(gpt_off_gtccra) != pwm_duty_a)
        {
            recordFail();
            break;
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(8_000);
    }
}

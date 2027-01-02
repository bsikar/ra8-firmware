//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 ELC software event -> GPT0 start & ADC120 scan trigger verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const elc_mmio = hal.mmio.FixedMmio(0x4008_2000){};
const gpt0_mmio = hal.mmio.FixedMmio(0x4016_9000){};
const adc_mmio = hal.mmio.FixedMmio(dev_map.adc_base){};

const mstp_off_c: usize = 0x08;
const mstp_off_d: usize = 0x0C;
const mstp_off_e: usize = 0x10;
const mstp_elc_bit: u32 = @as(u32, 1) << 14;
const mstp_adc0_bit: u32 = @as(u32, 1) << 16;
const mstp_gpt0_bit: u32 = @as(u32, 1) << 31;

const elc_off_elcr: usize = 0x00;
const elc_off_elsegr0: usize = 0x02;
const elc_off_elsr0: usize = 0x10;
const elc_slot_gpt_a: usize = 0;
const elc_slot_adc0_a: usize = 8;

const gpt_off_gtssr: usize = 0x10;
const gpt_off_gtcr: usize = 0x2C;
const gpt_off_gtcnt: usize = 0x48;
const gpt_off_gtpr: usize = 0x64;

const event_elc_sw0: u16 = 0x0B5;
const event_adc0_scan_end: u32 = 0x160;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;
const adcsr_trge: u16 = @as(u16, 1) << 9;

export var g_elc_event_pass: u32 = 0;
export var g_elc_event_fail: u32 = 0;
export var g_elc_adc_irqs: u32 = 0;
export var g_elc_last_sample: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    const ptr: *volatile u32 = &g_elc_adc_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_elc_event_fail;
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

    mstp_mmio.rmw32(mstp_off_c, mstp_elc_bit, 0);
    mstp_mmio.rmw32(mstp_off_d, mstp_adc0_bit, 0);
    mstp_mmio.rmw32(mstp_off_e, mstp_gpt0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_e);

    if (hal.adc12.init(adc_mmio, .{ .channel_mask = 1 << 0 }) != hal.adc12.ok) {
        recordFail();
        return;
    }
    adc_mmio.write16(hal.regs.adc12.off_adstrgr, 0x0900);
    adc_mmio.write16(hal.regs.adc12.off_adcsr, adcsr_trge);

    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_adc0_scan_end);
    nvic_icpr.write32(0, 0x01);
    nvic_iser.write32(0, 0x01);
    hal.isr.enableGlobals();

    gpt0_mmio.write32(gpt_off_gtcr, 0);
    gpt0_mmio.write32(gpt_off_gtpr, 0xFFFF);
    gpt0_mmio.write32(gpt_off_gtcnt, 0);
    gpt0_mmio.write32(gpt_off_gtssr, 1 << 16);

    elc_mmio.write16(elc_off_elsr0 + elc_slot_gpt_a * 4, event_elc_sw0);
    elc_mmio.write16(elc_off_elsr0 + elc_slot_adc0_a * 4, event_elc_sw0);
    elc_mmio.write8(elc_off_elcr, 0x80);

    if (elc_mmio.read8(elc_off_elcr) != 0x80 or
        elc_mmio.read16(elc_off_elsr0 + elc_slot_adc0_a * 4) != event_elc_sw0)
    {
        recordFail();
        return;
    }

    const pass_ptr: *volatile u32 = &g_elc_event_pass;
    const irq_ptr: *const volatile u32 = &g_elc_adc_irqs;
    const sample_ptr: *volatile u32 = &g_elc_last_sample;

    while (true) {
        gpt0_mmio.write32(gpt_off_gtcr, 0);
        const prev_irqs = irq_ptr.*;

        elc_mmio.write8(elc_off_elsegr0, 0x40);
        elc_mmio.write8(elc_off_elsegr0, 0x41);

        var waited: u32 = 0;
        while (waited < 200_000 and irq_ptr.* == prev_irqs) : (waited += 1) {}

        const raw = adc_mmio.read16(hal.regs.adc12.off_addr0);
        sample_ptr.* = raw;

        if (irq_ptr.* == prev_irqs or (gpt0_mmio.read32(gpt_off_gtcr) & 1) == 0 or raw > 4095) {
            recordFail();
            break;
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}

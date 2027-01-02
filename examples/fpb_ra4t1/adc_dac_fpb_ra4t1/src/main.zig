//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 ADC120 + TSN/OCVREF + DAC12 conversion and IRQ verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const adc_regs = hal.regs.adc12;
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const adc_mmio = hal.mmio.FixedMmio(dev_map.adc_base){};
const dac_mmio = hal.mmio.FixedMmio(0x4017_1000){};

const mstp_off_d: usize = 0x0C;
const mstp_adc0_bit: u32 = @as(u32, 1) << 16;
const mstp_dac12_bit: u32 = @as(u32, 1) << 20;
const mstp_tsn_bit: u32 = @as(u32, 1) << 22;

const dac_off_dadr0: usize = 0x00;
const dac_off_dacr: usize = 0x04;
const dac_off_dadpr: usize = 0x05;

const event_adc0_scan_end: u32 = 0x160;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

export var g_adc_dac_pass: u32 = 0;
export var g_adc_dac_fail: u32 = 0;
export var g_adc_irqs: u32 = 0;
export var g_adc_last_ch0: u32 = 0;
export var g_adc_last_tsn: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    const ptr: *volatile u32 = &g_adc_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_adc_dac_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

fn verifyDac12(code: u16) bool {
    dac_mmio.write8(dac_off_dadpr, 0x00);
    dac_mmio.write16(dac_off_dadr0, code);
    dac_mmio.write8(dac_off_dacr, 0x40);
    if (dac_mmio.read16(dac_off_dadr0) != code) return false;
    if ((dac_mmio.read8(dac_off_dacr) & 0x40) == 0) return false;

    dac_mmio.write8(dac_off_dadpr, 0x80);
    const left: u16 = code << 4;
    dac_mmio.write16(dac_off_dadr0, left);
    if (dac_mmio.read16(dac_off_dadr0) != left) return false;

    dac_mmio.write8(dac_off_dadpr, 0x00);
    dac_mmio.write16(dac_off_dadr0, code);
    return true;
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

    mstp_mmio.rmw32(mstp_off_d, mstp_adc0_bit | mstp_dac12_bit | mstp_tsn_bit, 0);
    _ = mstp_mmio.read32(mstp_off_d);

    if (hal.adc12.init(adc_mmio, .{ .channel_mask = (1 << 0) | (1 << 1) }) != hal.adc12.ok) {
        recordFail();
        return;
    }
    // Enable internal temperature sensor (TSN) and internal reference voltage (OCVREF).
    adc_mmio.write16(adc_regs.off_adexicr, (1 << 8) | (1 << 9));

    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_adc0_scan_end);
    nvic_icpr.write32(0, 0x01);
    nvic_iser.write32(0, 0x01);
    hal.isr.enableGlobals();

    const pass_ptr: *volatile u32 = &g_adc_dac_pass;
    const irq_ptr: *const volatile u32 = &g_adc_irqs;
    const ch0_ptr: *volatile u32 = &g_adc_last_ch0;
    const tsn_ptr: *volatile u32 = &g_adc_last_tsn;
    const dac_steps = [_]u16{ 1024, 2048, 3072 };
    var idx: usize = 0;

    while (true) : (idx = (idx + 1) % dac_steps.len) {
        if (!verifyDac12(dac_steps[idx])) {
            recordFail();
            break;
        }

        const prev_irqs = irq_ptr.*;
        var sample: u16 = 0;
        if (hal.adc12.startAndRead(adc_mmio, 0, &sample) != hal.adc12.ok) {
            recordFail();
            break;
        }

        var wait: u32 = 0;
        while (wait < 100_000 and irq_ptr.* == prev_irqs) : (wait += 1) {}

        const tsn = adc_mmio.read16(adc_regs.off_adtsdr);
        const ocvref = adc_mmio.read16(adc_regs.off_adocdr);
        ch0_ptr.* = sample;
        tsn_ptr.* = tsn;

        if (sample > 4095 or tsn == 0 or tsn > 4095 or ocvref == 0 or ocvref > 4095 or irq_ptr.* == prev_irqs) {
            recordFail();
            break;
        }

        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}

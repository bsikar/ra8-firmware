//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 AGT0 periodic underflow and compare-match A IRQ example.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const agt0_mmio = hal.mmio.FixedMmio(0x400E_8000){};

const mstp_off_d: usize = 0x0C;
const mstp_agt0_bit: u32 = @as(u32, 1) << 3;

const agt_off_agt: usize = 0x00;
const agt_off_agtcma: usize = 0x02;
const agt_off_agtcr: usize = 0x08;
const agt_off_agtmr1: usize = 0x09;
const agt_off_agtmr2: usize = 0x0A;
const agt_off_agtcmsr: usize = 0x0C;

const agtcr_tstart: u8 = 0x01;
const agtcr_tundf: u8 = 1 << 5;
const agtcr_tcmaf: u8 = 1 << 6;

const event_agt0_int: u32 = 0x040;
const event_agt0_cma: u32 = 0x041;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

const agt_reload: u16 = 3999;
const agt_match_a: u16 = 2000;
const poll_budget: u32 = 400_000;

export var g_agt_periodic_pass: u32 = 0;
export var g_agt_periodic_fail: u32 = 0;
export var g_agt_udf_irqs: u32 = 0;
export var g_agt_cma_irqs: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    agt0_mmio.write8(agt_off_agtcr, agt0_mmio.read8(agt_off_agtcr) & ~agtcr_tundf);
    const ptr: *volatile u32 = &g_agt_udf_irqs;
    ptr.* = ptr.* +% 1;
}

pub export fn IRQ1_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 1 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    agt0_mmio.write8(agt_off_agtcr, agt0_mmio.read8(agt_off_agtcr) & ~agtcr_tcmaf);
    const ptr: *volatile u32 = &g_agt_cma_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_agt_periodic_fail;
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

    mstp_mmio.rmw32(mstp_off_d, mstp_agt0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_d);

    agt0_mmio.write8(agt_off_agtcr, 0);
    agt0_mmio.write8(agt_off_agtmr1, 0x00);
    agt0_mmio.write8(agt_off_agtmr2, 0x00);
    agt0_mmio.write16(agt_off_agt, agt_reload);
    agt0_mmio.write16(agt_off_agtcma, agt_match_a);
    agt0_mmio.write8(agt_off_agtcmsr, 0x01);

    if (agt0_mmio.read16(agt_off_agtcma) != agt_match_a) {
        recordFail();
        return;
    }

    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_agt0_int);
    icu_mmio.write32(dev_map.ielsr_off + 1 * 4, event_agt0_cma);
    nvic_icpr.write32(0, 0x03);
    nvic_iser.write32(0, 0x03);
    hal.isr.enableGlobals();

    agt0_mmio.write8(agt_off_agtcr, agtcr_tstart);

    const pass_ptr: *volatile u32 = &g_agt_periodic_pass;
    const udf_ptr: *const volatile u32 = &g_agt_udf_irqs;
    const cma_ptr: *const volatile u32 = &g_agt_cma_irqs;

    while (true) {
        const prev_udf = udf_ptr.*;
        const prev_cma = cma_ptr.*;
        var waited: u32 = 0;
        var ok = false;
        while (waited < poll_budget) : (waited += 1) {
            if (udf_ptr.* != prev_udf and cma_ptr.* != prev_cma) {
                ok = true;
                break;
            }
        }
        if (!ok or agt0_mmio.read16(agt_off_agtcma) != agt_match_a) {
            recordFail();
            break;
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(8_000);
    }
}

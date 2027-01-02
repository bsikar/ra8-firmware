//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 POEG0 software shutoff, IRQ delivery, and recovery verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const poeg0_mmio = hal.mmio.FixedMmio(0x4008_A000){};
const gpt0_mmio = hal.mmio.FixedMmio(0x4016_9000){};

const mstp_off_d: usize = 0x0C;
const mstp_off_e: usize = 0x10;
const mstp_poeg0_bit: u32 = @as(u32, 1) << 14;
const mstp_gpt0_bit: u32 = @as(u32, 1) << 31;

const poegg_off: usize = 0x00;
const poegg_ssf: u32 = 1 << 3;

const gpt_off_gtcr: usize = 0x2C;
const gpt_off_gtior: usize = 0x34;
const gpt_off_gtintad: usize = 0x38;
const gpt_off_gtccra: usize = 0x4C;
const gpt_off_gtpr: usize = 0x64;

const event_poeg0: u32 = 0x0B7;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

export var g_poeg_shutoff_pass: u32 = 0;
export var g_poeg_shutoff_fail: u32 = 0;
export var g_poeg_irqs: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    const ptr: *volatile u32 = &g_poeg_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_poeg_shutoff_fail;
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

    mstp_mmio.rmw32(mstp_off_d, mstp_poeg0_bit, 0);
    mstp_mmio.rmw32(mstp_off_e, mstp_gpt0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_e);

    gpt0_mmio.write32(gpt_off_gtcr, 0);
    gpt0_mmio.write32(gpt_off_gtpr, 999);
    gpt0_mmio.write32(gpt_off_gtccra, 500);
    gpt0_mmio.write32(gpt_off_gtior, 0x0000_0109);
    gpt0_mmio.write32(gpt_off_gtintad, 0x0000_0000);
    gpt0_mmio.write32(gpt_off_gtcr, 1);

    poeg0_mmio.write32(poegg_off, poeg0_mmio.read32(poegg_off) & ~poegg_ssf);
    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_poeg0);
    nvic_icpr.write32(0, 0x01);
    nvic_iser.write32(0, 0x01);
    hal.isr.enableGlobals();

    const pass_ptr: *volatile u32 = &g_poeg_shutoff_pass;
    const irq_ptr: *const volatile u32 = &g_poeg_irqs;

    while (true) {
        const prev_irqs = irq_ptr.*;

        poeg0_mmio.write32(poegg_off, poeg0_mmio.read32(poegg_off) | poegg_ssf);
        if ((poeg0_mmio.read32(poegg_off) & poegg_ssf) == 0) {
            recordFail();
            break;
        }

        var waited: u32 = 0;
        while (waited < 200_000 and irq_ptr.* == prev_irqs) : (waited += 1) {}
        if (irq_ptr.* == prev_irqs) {
            recordFail();
            break;
        }

        poeg0_mmio.write32(poegg_off, poeg0_mmio.read32(poegg_off) & ~poegg_ssf);
        if ((poeg0_mmio.read32(poegg_off) & poegg_ssf) != 0) {
            recordFail();
            break;
        }

        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}

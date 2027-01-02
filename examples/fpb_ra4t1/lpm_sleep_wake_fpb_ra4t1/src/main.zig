//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 LPM Sleep mode (SBYCR.SSBY=0 + WFI) woken by AGT0 periodic IRQ.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const sysc_mmio = hal.mmio.FixedMmio(dev_map.sysc_base){};
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const agt0_mmio = hal.mmio.FixedMmio(0x400E_8000){};

const off_sbycr: usize = 0x00C;
const prcr_unlock_lpm: u16 = 0xA502;
const prcr_lock: u16 = 0xA500;

const mstp_off_d: usize = 0x0C;
const mstp_agt0_bit: u32 = @as(u32, 1) << 3;

const icu_off_wupen0: usize = 0x1A0;
const agt_off_agt: usize = 0x00;
const agt_off_agtcr: usize = 0x08;
const agt_off_agtmr1: usize = 0x09;
const agt_off_agtmr2: usize = 0x0A;

const agtcr_tstart: u8 = 0x01;
const agtcr_tundf: u8 = 1 << 5;
const event_agt0_int: u32 = 0x040;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

export var g_lpm_sleep_pass: u32 = 0;
export var g_lpm_sleep_fail: u32 = 0;
export var g_lpm_wake_irqs: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    agt0_mmio.write8(agt_off_agtcr, agt0_mmio.read8(agt_off_agtcr) & ~agtcr_tundf);
    const ptr: *volatile u32 = &g_lpm_wake_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_lpm_sleep_fail;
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

    // Configure SYSC.SBYCR = 0x0000 (Sleep mode: SSBY=0) under PRCR.PRC1 protection.
    sysc_mmio.write16(dev_map.prcr_off, prcr_unlock_lpm);
    sysc_mmio.write16(off_sbycr, 0x0000);
    const sbycr_read = sysc_mmio.read16(off_sbycr);
    sysc_mmio.write16(dev_map.prcr_off, prcr_lock);
    if ((sbycr_read & 0x8000) != 0) {
        recordFail();
        return;
    }

    // Configure AGT0 periodic timer as Sleep wake interrupt source.
    mstp_mmio.rmw32(mstp_off_d, mstp_agt0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_d);

    agt0_mmio.write8(agt_off_agtcr, 0);
    agt0_mmio.write8(agt_off_agtmr1, 0x00);
    agt0_mmio.write8(agt_off_agtmr2, 0x00);
    agt0_mmio.write16(agt_off_agt, 3999);

    // Enable AGT1/AGT0 wake bit in ICU.WUPEN0 and route AGT0_INT -> IRQ0.
    icu_mmio.write32(icu_off_wupen0, @as(u32, 1) << 28);
    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_agt0_int);
    nvic_icpr.write32(0, 0x01);
    nvic_iser.write32(0, 0x01);
    hal.isr.enableGlobals();

    agt0_mmio.write8(agt_off_agtcr, agtcr_tstart);

    const pass_ptr: *volatile u32 = &g_lpm_sleep_pass;
    const wake_ptr: *const volatile u32 = &g_lpm_wake_irqs;

    while (true) {
        const before = wake_ptr.*;
        asm volatile ("dsb sy" ::: .{ .memory = true });
        asm volatile ("wfi" ::: .{ .memory = true });

        if (wake_ptr.* == before) {
            // Spurious wake (e.g., SysTick); wait for AGT0 wake interrupt.
            var spin: u32 = 0;
            while (spin < 200_000 and wake_ptr.* == before) : (spin += 1) {
                asm volatile ("wfi" ::: .{ .memory = true });
            }
        }
        if (wake_ptr.* == before) {
            recordFail();
            break;
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
    }
}

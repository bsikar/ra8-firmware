//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 GPIO output/readback, SW1 ICU IRQ9 config, and NVIC dispatch verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const port_mmio = hal.mmio.FixedMmio(dev_map.port0_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_ispr = hal.mmio.FixedMmio(0xE000_E200){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};

// LED2 = P206 (Port 2, bit 6).
const port2_off_pcntr1: usize = 2 * 0x20 + 0x00;
const port2_off_pcntr2: usize = 2 * 0x20 + 0x04;
const led2_bit: u32 = @as(u32, 1) << 6;
const led2_podr_bit: u32 = @as(u32, 1) << (6 + 16);

// SW1 = P304 / IRQ9 -> ICU event 0x001 + 9 = 0x00A.
const irqcr9_off: usize = 9;
const irqcr_falling_flten: u8 = 0x80; // FLTEN=1, IRQMD=00 (falling edge)
const event_icu_irq9: u32 = 0x00A;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

export var g_gpio_icu_pass: u32 = 0;
export var g_gpio_icu_fail: u32 = 0;
export var g_icu_irq_hits: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    const ptr: *volatile u32 = &g_icu_irq_hits;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_gpio_icu_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

pub fn main() void {
    const cfg = board.bringup.Cfg{
        .leds_mask = board.bringup.Leds.all,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &rates) != board.Err.ok) {
        recordFail();
        return;
    }

    if (board.switches.init(board.switches.sw1) != board.Err.ok) {
        recordFail();
        return;
    }

    // Configure ICU IRQCR9 (SW1 external interrupt) and route to NVIC IRQ0.
    icu_mmio.write8(irqcr9_off, irqcr_falling_flten);
    if ((icu_mmio.read8(irqcr9_off) & irqcr_falling_flten) != irqcr_falling_flten) {
        recordFail();
        return;
    }

    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_icu_irq9);
    nvic_icpr.write32(0, 0x01);
    nvic_iser.write32(0, 0x01);
    hal.isr.enableGlobals();

    const pass_ptr: *volatile u32 = &g_gpio_icu_pass;
    const irq_ptr: *const volatile u32 = &g_icu_irq_hits;

    while (true) {
        // Verify LED2 high and low output drive and register readback.
        if (board.leds.set(board.leds.led2, true) != board.Err.ok) {
            recordFail();
            break;
        }
        if ((port_mmio.read32(port2_off_pcntr1) & led2_podr_bit) == 0 or
            (port_mmio.read32(port2_off_pcntr2) & led2_bit) == 0)
        {
            recordFail();
            break;
        }

        if (board.leds.set(board.leds.led2, false) != board.Err.ok) {
            recordFail();
            break;
        }
        if ((port_mmio.read32(port2_off_pcntr1) & led2_podr_bit) != 0 or
            (port_mmio.read32(port2_off_pcntr2) & led2_bit) != 0)
        {
            recordFail();
            break;
        }

        // Read SW1 input state cleanly.
        var pressed: u8 = 0;
        if (board.switches.read(board.switches.sw1, &pressed) != board.Err.ok) {
            recordFail();
            break;
        }

        // Software-pend NVIC IRQ0 to verify ICU/NVIC vector dispatch path end-to-end.
        const prev_hits = irq_ptr.*;
        nvic_ispr.write32(0, 0x01);
        var wait: u32 = 0;
        while (wait < 50_000 and irq_ptr.* == prev_hits) : (wait += 1) {}
        if (irq_ptr.* == prev_hits) {
            recordFail();
            break;
        }

        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}

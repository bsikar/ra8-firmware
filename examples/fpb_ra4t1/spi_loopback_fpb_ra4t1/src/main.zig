//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 SPI0 internal normal (SPLP2) and inverted (SPLP) loopback verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const spi0_mmio = hal.mmio.FixedMmio(0x4011_A000){};

const mstp_off_b: usize = 0x04;
const mstp_spi0_bit: u32 = @as(u32, 1) << 19;

const spi_off_spcr: usize = 0x00;
const spi_off_sppcr: usize = 0x02;
const spi_off_spsr: usize = 0x03;
const spi_off_spdr: usize = 0x04;
const spi_off_spbr: usize = 0x0A;
const spi_off_spdcr: usize = 0x0B;
const spi_off_spcmd0: usize = 0x10;

const spcr_mstr: u8 = 1 << 3;
const spcr_spe: u8 = 1 << 6;
const spcr_sprie: u8 = 1 << 7;
const spsr_sptef: u8 = 1 << 5;
const spsr_sprf: u8 = 1 << 7;
const sppcr_splp_inv: u8 = 0x01;
const sppcr_splp2_norm: u8 = 0x02;

const event_spi0_rxi: u32 = 0x1C4;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

const pattern = [_]u8{ 0xA5, 0x5A, 0x3C, 0xC3, 0x12, 0x34, 0x56, 0x78 };

export var g_spi_loopback_pass: u32 = 0;
export var g_spi_loopback_fail: u32 = 0;
export var g_spi_rxi_irqs: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    const ptr: *volatile u32 = &g_spi_rxi_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_spi_loopback_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

fn exchangeByte(tx: u8) ?u8 {
    var wait: u32 = 0;
    while (wait < 100_000 and (spi0_mmio.read8(spi_off_spsr) & spsr_sptef) == 0) : (wait += 1) {}
    if ((spi0_mmio.read8(spi_off_spsr) & spsr_sptef) == 0) return null;

    spi0_mmio.write8(spi_off_spdr, tx);

    wait = 0;
    while (wait < 100_000 and (spi0_mmio.read8(spi_off_spsr) & spsr_sprf) == 0) : (wait += 1) {}
    if ((spi0_mmio.read8(spi_off_spsr) & spsr_sprf) == 0) return null;

    return spi0_mmio.read8(spi_off_spdr);
}

fn runLoopbackMode(sppcr_mode: u8, inverted: bool) bool {
    spi0_mmio.write8(spi_off_spcr, 0);
    spi0_mmio.write8(spi_off_spbr, 4);
    spi0_mmio.write8(spi_off_spdcr, 0x00);
    spi0_mmio.write16(spi_off_spcmd0, 0x0700);
    spi0_mmio.write8(spi_off_sppcr, sppcr_mode);
    spi0_mmio.write8(spi_off_spcr, spcr_sprie | spcr_spe | spcr_mstr);

    for (pattern) |tx| {
        const rx = exchangeByte(tx) orelse return false;
        const expected = if (inverted) ~tx else tx;
        if (rx != expected) return false;
    }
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

    mstp_mmio.rmw32(mstp_off_b, mstp_spi0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_b);

    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_spi0_rxi);
    nvic_icpr.write32(0, 0x01);
    nvic_iser.write32(0, 0x01);
    hal.isr.enableGlobals();

    const pass_ptr: *volatile u32 = &g_spi_loopback_pass;
    const irq_ptr: *const volatile u32 = &g_spi_rxi_irqs;

    while (true) {
        const prev_irqs = irq_ptr.*;
        if (!runLoopbackMode(sppcr_splp2_norm, false) or
            !runLoopbackMode(sppcr_splp_inv, true))
        {
            recordFail();
            break;
        }
        var wait_irq: u32 = 0;
        while (wait_irq < 100_000 and irq_ptr.* == prev_irqs) : (wait_irq += 1) {}
        if (irq_ptr.* == prev_irqs) {
            recordFail();
            break;
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}

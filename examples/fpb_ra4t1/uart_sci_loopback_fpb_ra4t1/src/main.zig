//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 classic SCI0 UART configuration, FIFO, and TXI/TEI IRQ verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const sci_regs = hal.regs.sci_classic;
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const sci0_mmio = hal.mmio.FixedMmio(sci_regs.ra8_sci_classic_base(0).?){};

const mstp_off_b: usize = 0x04;
const mstp_sci0_bit: u32 = @as(u32, 1) << 31;

const scr_teie: u8 = 1 << 2;
const event_sci0_txi: u32 = 0x181;
const event_sci0_tei: u32 = 0x182;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

const tx_frame = "RA4T1-SCI0-OK!\r\n";

export var g_uart_sci_pass: u32 = 0;
export var g_uart_sci_fail: u32 = 0;
export var g_sci_txi_irqs: u32 = 0;
export var g_sci_tei_irqs: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    const ptr: *volatile u32 = &g_sci_txi_irqs;
    ptr.* = ptr.* +% 1;
}

pub export fn IRQ1_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 1 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    const ptr: *volatile u32 = &g_sci_tei_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_uart_sci_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

pub fn main() void {
    const cfg = board.bringup.Cfg{
        .console_baud = 115_200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &rates) != board.Err.ok) {
        recordFail();
        return;
    }

    mstp_mmio.rmw32(mstp_off_b, mstp_sci0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_b);

    const sci_cfg = hal.sci_classic.Config{
        .pclk_hz = rates.pclka_hz,
        .baud = 115_200,
        .double_speed = true,
    };
    const expected_brr = hal.sci_classic.computeBrr(sci_cfg) orelse {
        recordFail();
        return;
    };
    if (hal.sci_classic.init(sci0_mmio, sci_cfg) != hal.sci_classic.ok) {
        recordFail();
        return;
    }

    // Verify BRR retention and write-lock while TE/RE are set.
    if (sci0_mmio.read8(sci_regs.off_brr) != expected_brr) {
        recordFail();
        return;
    }
    sci0_mmio.write8(sci_regs.off_brr, expected_brr ^ 0x55);
    if (sci0_mmio.read8(sci_regs.off_brr) != expected_brr) {
        recordFail();
        return;
    }

    // Verify FIFO enable and self-clearing RFRST/TFRST bits.
    sci0_mmio.write16(sci_regs.off_fcr, 0x0007);
    const fcr_after = sci0_mmio.read16(sci_regs.off_fcr);
    if ((fcr_after & 0x0001) == 0 or (fcr_after & 0x0006) != 0) {
        recordFail();
        return;
    }
    if ((sci0_mmio.read16(sci_regs.off_fdr) & 0x1F) != 0) {
        recordFail();
        return;
    }

    // Disable FIFO for clean single-byte TXI/TEI framing, route IRQs.
    sci0_mmio.write16(sci_regs.off_fcr, 0x0000);
    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_sci0_txi);
    icu_mmio.write32(dev_map.ielsr_off + 1 * 4, event_sci0_tei);
    nvic_icpr.write32(0, 0x03);
    nvic_iser.write32(0, 0x03);
    hal.isr.enableGlobals();

    sci0_mmio.write8(
        sci_regs.off_scr,
        sci_regs.scr_te | sci_regs.scr_re | sci_regs.scr_tie | scr_teie,
    );

    const pass_ptr: *volatile u32 = &g_uart_sci_pass;
    const txi_ptr: *const volatile u32 = &g_sci_txi_irqs;
    const tei_ptr: *const volatile u32 = &g_sci_tei_irqs;

    while (true) {
        const prev_txi = txi_ptr.*;
        const prev_tei = tei_ptr.*;

        var tx_ok = true;
        for (tx_frame) |byte| {
            if (hal.sci_classic.writeByte(sci0_mmio, byte) != hal.sci_classic.ok) {
                tx_ok = false;
                break;
            }
        }
        var flush_wait: u32 = 0;
        while (flush_wait < 200_000 and (sci0_mmio.read8(sci_regs.off_ssr) & sci_regs.ssr_tend) == 0) : (flush_wait += 1) {}

        var irq_wait: u32 = 0;
        while (irq_wait < 100_000 and (txi_ptr.* == prev_txi or tei_ptr.* == prev_tei)) : (irq_wait += 1) {}

        if (!tx_ok or
            (sci0_mmio.read8(sci_regs.off_ssr) & sci_regs.ssr_tend) == 0 or
            txi_ptr.* == prev_txi or
            tei_ptr.* == prev_tei)
        {
            recordFail();
            break;
        }

        _ = board.console.write("uart_sci_loopback_fpb_ra4t1: ok\r\n");
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}

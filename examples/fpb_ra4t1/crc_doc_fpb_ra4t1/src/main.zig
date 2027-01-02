//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 hardware CRC KAT + 16-bit DOC compare/add/subtract IRQ verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const crc_mmio = hal.mmio.FixedMmio(0x4010_8000){};
const doc_mmio = hal.mmio.FixedMmio(0x4010_9000){};

const mstp_off_c: usize = 0x08;
const mstp_crc_bit: u32 = @as(u32, 1) << 1;
const mstp_doc_bit: u32 = @as(u32, 1) << 13;

const crc_off_cr0: usize = 0x00;
const crc_off_dir: usize = 0x04;
const crc_off_dor: usize = 0x08;
const crc_dorclr: u8 = 0x80;
const crc_lms_msb: u8 = 0x40;

const doc_off_docr: usize = 0x00;
const doc_off_dodir: usize = 0x02;
const doc_off_dodsr: usize = 0x04;
const docr_dopcie: u8 = 1 << 4;
const docr_dopcf: u8 = 1 << 5;
const docr_dopcfcl: u8 = 1 << 6;

const event_doc_int: u32 = 0x1DB;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

const kat_msg = "123456789";

export var g_crc_doc_pass: u32 = 0;
export var g_crc_doc_fail: u32 = 0;
export var g_doc_irqs: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    const ptr: *volatile u32 = &g_doc_irqs;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_crc_doc_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

fn runCrcKat() bool {
    crc_mmio.write8(crc_off_cr0, crc_dorclr | hal.regs.crc.ra8_crc_poly_32_ieee802_3);
    crc_mmio.write32(crc_off_dor, 0xFFFF_FFFF);
    for (kat_msg) |b| crc_mmio.write8(crc_off_dir, b);
    if (~crc_mmio.read32(crc_off_dor) != 0xCBF4_3926) return false;

    crc_mmio.write8(crc_off_cr0, crc_dorclr | hal.regs.crc.ra8_crc_poly_32c_rev);
    crc_mmio.write32(crc_off_dor, 0xFFFF_FFFF);
    for (kat_msg) |b| crc_mmio.write8(crc_off_dir, b);
    if (~crc_mmio.read32(crc_off_dor) != 0xE306_9283) return false;

    crc_mmio.write8(crc_off_cr0, crc_dorclr | crc_lms_msb | hal.regs.crc.ra8_crc_poly_16_ccitt);
    crc_mmio.write16(crc_off_dor, 0xFFFF);
    for (kat_msg) |b| crc_mmio.write8(crc_off_dir, b);
    if (crc_mmio.read16(crc_off_dor) != 0x29B1) return false;

    return true;
}

fn runDocChecks() bool {
    const irq_ptr: *const volatile u32 = &g_doc_irqs;
    const prev_irqs = irq_ptr.*;

    doc_mmio.write16(doc_off_dodsr, 0x1234);
    doc_mmio.write8(doc_off_docr, docr_dopcfcl | docr_dopcie);
    doc_mmio.write16(doc_off_dodir, 0x1234);
    if ((doc_mmio.read8(doc_off_docr) & docr_dopcf) != 0) return false;

    doc_mmio.write16(doc_off_dodir, 0x9999);
    if ((doc_mmio.read8(doc_off_docr) & docr_dopcf) == 0) return false;

    var waited: u32 = 0;
    while (waited < 100_000 and irq_ptr.* == prev_irqs) : (waited += 1) {}
    if (irq_ptr.* == prev_irqs) return false;

    doc_mmio.write8(doc_off_docr, docr_dopcfcl | 0x01);
    doc_mmio.write16(doc_off_dodsr, 0xFFF0);
    doc_mmio.write16(doc_off_dodir, 0x0020);
    if (doc_mmio.read16(doc_off_dodsr) != 0x0010) return false;
    if ((doc_mmio.read8(doc_off_docr) & docr_dopcf) == 0) return false;

    doc_mmio.write8(doc_off_docr, docr_dopcfcl | 0x02);
    doc_mmio.write16(doc_off_dodsr, 0x0010);
    doc_mmio.write16(doc_off_dodir, 0x0020);
    if (doc_mmio.read16(doc_off_dodsr) != 0xFFF0) return false;
    if ((doc_mmio.read8(doc_off_docr) & docr_dopcf) == 0) return false;

    doc_mmio.write8(doc_off_docr, docr_dopcfcl);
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

    mstp_mmio.rmw32(mstp_off_c, mstp_crc_bit | mstp_doc_bit, 0);
    _ = mstp_mmio.read32(mstp_off_c);

    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_doc_int);
    nvic_icpr.write32(0, 0x01);
    nvic_iser.write32(0, 0x01);
    hal.isr.enableGlobals();

    const pass_ptr: *volatile u32 = &g_crc_doc_pass;

    while (true) {
        if (!runCrcKat() or !runDocChecks()) {
            recordFail();
            break;
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}

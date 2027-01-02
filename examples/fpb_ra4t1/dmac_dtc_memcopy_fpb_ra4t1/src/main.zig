//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 DMAC0 + DTC SRAM-to-SRAM memory copy verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const dmac0_mmio = hal.mmio.FixedMmio(0x4000_5000){};
const dma_bank_mmio = hal.mmio.FixedMmio(0x4000_5200){};
const dtc_mmio = hal.mmio.FixedMmio(0x4000_5400){};
const elc_mmio = hal.mmio.FixedMmio(0x4008_2000){};

const mstp_off_a: usize = 0x00;
const mstp_off_c: usize = 0x08;
const mstp_dma_bit: u32 = @as(u32, 1) << 22;
const mstp_elc_bit: u32 = @as(u32, 1) << 14;

const dmac_off_dmsar: usize = 0x00;
const dmac_off_dmdar: usize = 0x04;
const dmac_off_dmcra: usize = 0x08;
const dmac_off_dmcrb: usize = 0x0C;
const dmac_off_dmtmd: usize = 0x10;
const dmac_off_dmint: usize = 0x13;
const dmac_off_dmamd: usize = 0x14;
const dmac_off_dmcnt: usize = 0x1C;
const dmac_off_dmreq: usize = 0x1D;
const dmac_off_dmsts: usize = 0x1E;

const dtc_off_dtccr: usize = 0x00;
const dtc_off_dtcvbr: usize = 0x04;
const dtc_off_dtcst: usize = 0x0C;

const elc_off_elcr: usize = 0x00;
const elc_off_elsegr0: usize = 0x02;
const event_elc_sw0: u32 = 0x0B5;
const ielsr_dtce_bit: u32 = @as(u32, 1) << 24;

const word_count: usize = 16;

var dmac_src: [word_count]u32 align(4) = undefined;
var dmac_dst: [word_count]u32 align(4) = undefined;

var dtc_vec_table: [96]u32 align(1024) = @splat(0);
var dtc_desc: [4]u32 align(16) = @splat(0);
var dtc_src_word: u32 align(4) = 0;
var dtc_dst_word: u32 align(4) = 0;

export var g_dmac_dtc_pass: u32 = 0;
export var g_dmac_dtc_fail: u32 = 0;

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_dmac_dtc_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

fn verifyDmacCopy(iter: u32) bool {
    for (0..word_count) |i| {
        const dst_elem: *volatile u32 = &dmac_dst[i];
        dmac_src[i] = 0xA500_0000 ^ (iter << 8) ^ @as(u32, @intCast(i * 0x11 + 1));
        dst_elem.* = 0;
    }

    dma_bank_mmio.write8(0x00, 0x01);
    dmac0_mmio.write8(dmac_off_dmcnt, 0x00);
    dmac0_mmio.write8(dmac_off_dmsts, 0x00);
    dmac0_mmio.write32(dmac_off_dmsar, @intFromPtr(&dmac_src[0]));
    dmac0_mmio.write32(dmac_off_dmdar, @intFromPtr(&dmac_dst[0]));
    dmac0_mmio.write32(dmac_off_dmcra, word_count);
    dmac0_mmio.write16(dmac_off_dmcrb, 0);
    dmac0_mmio.write16(dmac_off_dmtmd, 0x0200);
    dmac0_mmio.write8(dmac_off_dmint, 0x10);
    dmac0_mmio.write16(dmac_off_dmamd, 0x8080);

    dmac0_mmio.write8(dmac_off_dmcnt, 0x01);
    dmac0_mmio.write8(dmac_off_dmreq, 0x11);

    var waited: u32 = 0;
    while (waited < 100_000) : (waited += 1) {
        if ((dmac0_mmio.read8(dmac_off_dmcnt) & 0x01) == 0) break;
    }
    if ((dmac0_mmio.read8(dmac_off_dmcnt) & 0x01) != 0) return false;

    for (0..word_count) |i| {
        const dst_elem: *const volatile u32 = &dmac_dst[i];
        if (dst_elem.* != dmac_src[i]) return false;
    }
    return true;
}

fn verifyDtcCopy(iter: u32) bool {
    const expected: u32 = 0xCAFE_0000 ^ (iter * 0x0101 + 0x5A);
    const src_ptr: *volatile u32 = &dtc_src_word;
    const dst_ptr: *volatile u32 = &dtc_dst_word;
    src_ptr.* = expected;
    dst_ptr.* = 0;

    dtc_desc[0] = (@as(u32, 0x28) << 24) | (@as(u32, 0x08) << 16);
    dtc_desc[1] = @intFromPtr(&dtc_src_word);
    dtc_desc[2] = @intFromPtr(&dtc_dst_word);
    dtc_desc[3] = @as(u32, 1) << 16;

    const slot: usize = 2;
    dtc_vec_table[slot] = @intFromPtr(&dtc_desc[0]);

    dtc_mmio.write8(dtc_off_dtccr, hal.regs.dtc.ra8_dtccr_rrs_disable);
    dtc_mmio.write32(dtc_off_dtcvbr, @intFromPtr(&dtc_vec_table[0]));
    dtc_mmio.write8(dtc_off_dtcst, 0x01);

    const ielsr_off = dev_map.ielsr_off + slot * 4;
    icu_mmio.write32(ielsr_off, ielsr_dtce_bit | event_elc_sw0);
    elc_mmio.write8(elc_off_elcr, 0x80);
    elc_mmio.write8(elc_off_elsegr0, 0x40);
    elc_mmio.write8(elc_off_elsegr0, 0x41);

    var waited: u32 = 0;
    while (waited < 100_000) : (waited += 1) {
        if (dst_ptr.* == expected) break;
    }
    if (dst_ptr.* != expected) return false;
    if ((icu_mmio.read32(ielsr_off) & ielsr_dtce_bit) != 0) return false;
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

    mstp_mmio.rmw32(mstp_off_a, mstp_dma_bit, 0);
    mstp_mmio.rmw32(mstp_off_c, mstp_elc_bit, 0);
    _ = mstp_mmio.read32(mstp_off_c);

    const pass_ptr: *volatile u32 = &g_dmac_dtc_pass;
    var iter: u32 = 1;

    while (true) : (iter +%= 1) {
        if (!verifyDmacCopy(iter) or !verifyDtcCopy(iter)) {
            recordFail();
            break;
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}

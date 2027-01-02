//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 WDT configuration, countdown observation, and clean refresh verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const wdt_regs = hal.regs.wdt;
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const icu_mmio = hal.mmio.FixedMmio(dev_map.icu_base){};
const nvic_iser = hal.mmio.FixedMmio(0xE000_E100){};
const nvic_icpr = hal.mmio.FixedMmio(0xE000_E280){};
const agt0_mmio = hal.mmio.FixedMmio(0x400E_8000){};
const wdt_mmio = hal.mmio.FixedMmio(0x4008_3400){};

const off_wdtrr: usize = 0x00;
const off_wdtcr: usize = 0x02;
const off_wdtsr: usize = 0x04;
const off_wdtrcr: usize = 0x06;
const off_wdtcstpr: usize = 0x08;

const mstp_off_d: usize = 0x0C;
const mstp_agt0_bit: u32 = @as(u32, 1) << 3;

const agt_off_agt: usize = 0x00;
const agt_off_agtcr: usize = 0x08;
const agt_off_agtmr1: usize = 0x09;
const agt_off_agtmr2: usize = 0x0A;
const agtcr_tstart: u8 = 0x01;
const agtcr_tundf: u8 = 1 << 5;
const event_agt0_int: u32 = 0x040;
const ielsr_ir_bit: u32 = @as(u32, 1) << 16;

// TOPS=0 (1024 cycles), CKS=1 (/4), RPES=3 (0%), RPSS=3 (100%).
const wdtcr_cfg: u16 = 0x3310;

export var g_wdt_window_pass: u32 = 0;
export var g_wdt_window_fail: u32 = 0;
export var g_wdt_last_cnt: u32 = 0;
var g_agt_ticks: u32 = 0;

pub export fn IRQ0_Handler() callconv(.c) void {
    const off = dev_map.ielsr_off + 0 * 4;
    icu_mmio.write32(off, icu_mmio.read32(off) & ~ielsr_ir_bit);
    agt0_mmio.write8(agt_off_agtcr, agt0_mmio.read8(agt_off_agtcr) & ~agtcr_tundf);
    const ptr: *volatile u32 = &g_agt_ticks;
    ptr.* = ptr.* +% 1;
}

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_wdt_window_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

fn refreshWdt() void {
    wdt_mmio.write8(off_wdtrr, wdt_regs.ra8_wdt_refresh_a);
    wdt_mmio.write8(off_wdtrr, wdt_regs.ra8_wdt_refresh_b);
}

fn waitTicks(ticks: u32) void {
    const ptr: *const volatile u32 = &g_agt_ticks;
    const start = ptr.*;
    while (ptr.* -% start < ticks) {
        asm volatile ("wfi" ::: .{ .memory = true });
    }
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

    // Configure AGT0 at ~10 ms tick (PCLKB/8 = 2.5 MHz -> 25000 counts = 10 ms)
    // so WFI sleeps cleanly without burning CPU cycles while WDT counts down.
    mstp_mmio.rmw32(mstp_off_d, mstp_agt0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_d);
    agt0_mmio.write8(agt_off_agtcr, 0);
    agt0_mmio.write8(agt_off_agtmr1, 0x10); // TCK = PCLKB/8
    agt0_mmio.write8(agt_off_agtmr2, 0x00);
    agt0_mmio.write16(agt_off_agt, 24_999);
    icu_mmio.write32(dev_map.ielsr_off + 0 * 4, event_agt0_int);
    nvic_icpr.write32(0, 0x01);
    nvic_iser.write32(0, 0x01);
    hal.isr.enableGlobals();
    agt0_mmio.write8(agt_off_agtcr, agtcr_tstart);

    // One-time WDT register configuration after reset (keep counting in Sleep mode).
    wdt_mmio.write16(off_wdtcr, wdtcr_cfg);
    wdt_mmio.write8(off_wdtrcr, 0x00);
    wdt_mmio.write8(off_wdtcstpr, 0x00);

    if (wdt_mmio.read16(off_wdtcr) != wdtcr_cfg) {
        recordFail();
        return;
    }

    refreshWdt();

    const pass_ptr: *volatile u32 = &g_wdt_window_pass;
    const cnt_ptr: *volatile u32 = &g_wdt_last_cnt;

    while (true) {
        const sr_start = wdt_mmio.read16(off_wdtsr);
        const cnt_start = sr_start & wdt_regs.ra8_wdt_sr_cnt_mask;
        if ((sr_start & (wdt_regs.ra8_wdt_sr_undff | wdt_regs.ra8_wdt_sr_refef)) != 0) {
            recordFail();
            break;
        }

        // Wait up to 80 ms (8 x 10 ms AGT0 WFI ticks) for CNTVAL to count down.
        var tries: u32 = 0;
        var cnt_now: u16 = cnt_start;
        while (tries < 8) : (tries += 1) {
            waitTicks(1);
            const sr_cur = wdt_mmio.read16(off_wdtsr);
            if ((sr_cur & (wdt_regs.ra8_wdt_sr_undff | wdt_regs.ra8_wdt_sr_refef)) != 0) {
                recordFail();
                return;
            }
            cnt_now = sr_cur & wdt_regs.ra8_wdt_sr_cnt_mask;
            if (cnt_now < cnt_start) break;
        }
        cnt_ptr.* = cnt_now;
        if (cnt_now >= cnt_start) {
            recordFail();
            break;
        }

        // Refresh inside valid window and confirm reload with zero error flags.
        refreshWdt();
        const sr_after = wdt_mmio.read16(off_wdtsr);
        const cnt_after = sr_after & wdt_regs.ra8_wdt_sr_cnt_mask;
        if ((sr_after & (wdt_regs.ra8_wdt_sr_undff | wdt_regs.ra8_wdt_sr_refef)) != 0 or
            cnt_after <= cnt_now)
        {
            recordFail();
            break;
        }

        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
    }
}

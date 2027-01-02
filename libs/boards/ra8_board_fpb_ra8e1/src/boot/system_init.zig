//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cortex-M85 core bring-up for FPB-RA8E1 (`R7FA8E1AFDCFB`), called from
//! `Reset_Handler` after `.data` copy and `.bss` zero.

const boot_options = @import("boot_options");
const ra8_hal = @import("ra8_hal");
const tz_init = @import("trustzone_init");

const scb = ra8_hal.mmio.FixedMmio(0xE000_ED00){};
const scb_ext = ra8_hal.mmio.FixedMmio(0xE000_EF00){};

const off_vtor: usize = 0x08;
const off_aircr: usize = 0x0C;
const off_ccr: usize = 0x14;
const off_shcsr: usize = 0x24;
const off_cpacr: usize = 0x88;
const off_fpccr: usize = 0x34;
const off_iciallu: usize = 0x50;

extern const g_ra8_vector_table_start: u32;

const cpacr_fpu_full: u32 = 0x00F0_0000;
const fpccr_lspen: u32 = 1 << 30;
const fpccr_aspen: u32 = 1 << 31;
const ccr_ic: u32 = 1 << 17;
const ccr_dc: u32 = 1 << 16;
const ccr_bp: u32 = 1 << 18;
const ccr_div_0_trp: u32 = 1 << 4;
const shcsr_faults: u32 = (1 << 16) | (1 << 17) | (1 << 18) | (1 << 19);
const aircr_prigroup_4: u32 = 0x05FA_0300;

fn dsb() void {
    asm volatile ("dsb 0xF" ::: .{ .memory = true });
}

fn isb() void {
    asm volatile ("isb 0xF" ::: .{ .memory = true });
}

pub fn systemInit() void {
    asm volatile ("cpsid i" ::: .{ .memory = true });
    scb.write32(off_vtor, @truncate(@intFromPtr(&g_ra8_vector_table_start)));
    scb.rmw32(off_cpacr, 0, cpacr_fpu_full);
    dsb();
    isb();
    scb_ext.rmw32(off_fpccr, 0, fpccr_lspen | fpccr_aspen);
    scb.rmw32(off_shcsr, 0, shcsr_faults);
    scb.rmw32(off_ccr, 0, ccr_div_0_trp);
    dsb();
    isb();

    if (boot_options.cache_mpu) {
        if (boot_options.cache_via_hal) {
            ra8_hal.sys.cache.ra8_cache_icache_enable();
            ra8_hal.sys.cache.ra8_cache_dcache_enable();
        } else {
            dsb();
            scb_ext.write32(off_iciallu, 0);
            dsb();
            isb();
            scb.rmw32(off_ccr, 0, ccr_ic | ccr_bp);
            if ((scb.read32(off_ccr) & ccr_dc) == 0) {
                ra8_hal.sys.cache.ra8_cache_dcache_invalidate_all();
                scb.rmw32(off_ccr, 0, ccr_dc);
            }
            dsb();
            isb();
        }
    }

    scb.write32(off_aircr, aircr_prigroup_4);
    if (boot_options.trust_zone) {
        tz_init.trustzoneInit();
    }
}

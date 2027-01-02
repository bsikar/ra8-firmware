//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared Cortex-M85 / Cortex-M33 RA SoC core bring-up, called from
//! `Reset_Handler` after the `.data` copy and `.bss` zero. [Ring 1 / Boot] {World: S}
//!
//! Parameterized via `regs/device_map.zig` across RA8D2 (R7KA8D2KFLCAC),
//! RA8P1 (R7KA8P1KFLCAC), RA8E1 (R7FA8E1AFDCFB), RA4T1 (R7FA4T1BB3CFM), and
//! RA8D2/RA8P1 CPU1 Cortex-M33. RA8D2 and RA8P1 share the Cortex-M85 core,
//! cache/MPU/TCM geometry (16 KiB I-cache + 16 KiB D-cache, 128 KiB ITCM +
//! 128 KiB DTCM physical ECC capacity with 64 KiB linker floor; M33 64 KiB
//! CTCM/STCM + 16 KiB C-Cache + 16 KiB S-Cache external bus caches per RA8P1
//! HUM R01UH1064EJ0130 Sec 2.1.1 & Sec 2.16.1.1 Table 2.34 and RA8D2 HUM
//! R01UH1065EJ), and CGC-reset posture.
//!
//! Everything here runs on the reset stack and touches CPU / SCB / cache
//! registers only: VTOR at the linker-pinned vector table, FPU grant and lazy
//! stacking, always-on fault diagnostics (SHCSR fault enables and divide-by-
//! zero trap), and behind `boot_options.cache_mpu` the per-MCU MPU map plus
//! the core-appropriate caches (M85 I/D-cache + BP on RA8D2/RA8P1/RA8E1 CPU0;
//! optional M33 C-Cache/S-Cache on RA8D2/RA8P1 CPU1; FCACHE on RA4T1 M33).
//!
//! The per-app gates arrive through `@import("boot_options")`:
//! `cache_mpu`, `mpu_via_hal`, `cache_via_hal`, `cgc_before_tz`, `trust_zone`,
//! plus optional `mcu_variant`, `is_ra8p1`, and `is_cpu1`.

const builtin = @import("builtin");
const boot_options = @import("boot_options");
const ra8_mpu = @import("ra8_mpu");
const ra8_hal = @import("ra8_hal");
const tz_init = @import("trustzone_init");

const device_map = ra8_hal.regs.device_map;
pub const Ra8Device = device_map.Ra8Device;
pub const DeviceMap = device_map.DeviceMap;

/// Active MCU variant selected via `boot_options.mcu_variant` (falling back to
/// `boot_options.is_ra8p1` and then `ra8_hal`'s `mcu_variant` build option).
pub const active_device: Ra8Device = if (@hasDecl(boot_options, "mcu_variant"))
    device_map.resolveDevice(boot_options.mcu_variant)
else if (@hasDecl(boot_options, "is_ra8p1") and boot_options.is_ra8p1)
    .ra8p1
else
    ra8_hal.bus.active_device;

/// True when booting the secondary Cortex-M33 CPU1 core on dual-core RA8D2/RA8P1.
pub const is_cpu1: bool = if (@hasDecl(boot_options, "is_cpu1")) boot_options.is_cpu1 else false;

/// Silicon device map for `active_device`.
pub const active_map: DeviceMap = device_map.mapFor(active_device);

/// `ra8_err_t` is `enum : uint16_t`; success is the only zero value.
const ErrCode = u16;

// Core / SCB / NVIC register addresses (direct, no CMSIS dep).

const scb_vtor: usize = 0xE000ED08;
const scb_ccr: usize = 0xE000ED14;
const scb_shcsr: usize = 0xE000ED24;
const scb_cpacr: usize = 0xE000ED88;
const scb_iciallu: usize = 0xE000EF50;
const scb_fpu_fpccr: usize = 0xE000EF34;
const nvic_aircr: usize = 0xE000ED0C;
const mpu_type: usize = 0xE000ED90;
const mpu_ctrl: usize = 0xE000ED94;
const mpu_rnr: usize = 0xE000ED98;
const mpu_rbar: usize = 0xE000ED9C;
const mpu_rlar: usize = 0xE000EDA0;
const mpu_mair0: usize = 0xE000EDC0;
const mpu_mair1: usize = 0xE000EDC4;

/// The vector table sits at the start of `.vectors`, pinned by the linker
/// script; VTOR stores its absolute address.
extern const g_ra8_vector_table_start: u32;

const ra8_cache_dcache_invalidate_all = ra8_hal.abi.ra8_cache_dcache_invalidate_all;
const ra8_cache_icache_enable = ra8_hal.abi.ra8_cache_icache_enable;
const ra8_cache_dcache_enable = ra8_hal.abi.ra8_cache_dcache_enable;
const ra8_cgc_init = ra8_hal.abi.ra8_cgc_init;

// Volatile MMIO and barrier helpers for target boot units.
fn read32(addr: usize) u32 {
    const p: *const volatile u32 = @ptrFromInt(addr);
    return p.*;
}

fn write32(addr: usize, value: u32) void {
    const p: *volatile u32 = @ptrFromInt(addr);
    p.* = value;
}

fn dsb() void {
    if (comptime builtin.os.tag == .freestanding) {
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
    }
}

fn isb() void {
    if (comptime builtin.os.tag == .freestanding) {
        asm volatile ("isb 0xF" ::: .{ .memory = true });
    }
}

fn disableIrq() void {
    if (comptime builtin.os.tag == .freestanding) {
        asm volatile ("cpsid i" ::: .{ .memory = true });
    }
}

// Core init steps

/// Point VTOR at the physical vector table base.
fn setVtor() void {
    write32(scb_vtor, @truncate(@intFromPtr(&g_ra8_vector_table_start)));
}

const cpacr_cp10_cp11_full_access: u32 = 0x00F00000;

/// Grant full access to CP10 / CP11 (the FPU coprocessors).
fn enableFpu() void {
    write32(scb_cpacr, read32(scb_cpacr) | cpacr_cp10_cp11_full_access);
    dsb();
    isb();
}

const fpccr_lspen: u32 = 1 << 30;
const fpccr_aspen: u32 = 1 << 31;

/// Turn on FPU lazy stacking (FPCCR.LSPEN = 1, ASPEN = 1).
fn enableFpuLazyStack() void {
    write32(scb_fpu_fpccr, read32(scb_fpu_fpccr) | fpccr_lspen | fpccr_aspen);
}

const ccr_ic: u32 = 1 << 17;
const ccr_dc: u32 = 1 << 16;
const ccr_bp: u32 = 1 << 18;
const ccr_div_0_trp: u32 = 1 << 4;

/// Invalidate, then enable the Cortex-M85 I-cache through CCR.IC.
fn enableIcache() void {
    dsb();
    write32(scb_iciallu, 0);
    dsb();
    isb();
    write32(scb_ccr, read32(scb_ccr) | ccr_ic);
    dsb();
    isb();
}

/// Run the CCSIDR-driven set/way invalidate BEFORE setting CCR.DC so no random
/// power-on line content is ever treated as valid once the cache is enabled.
/// Guard against re-entry when CCR.DC is already set (RA8FW-2229).
fn enableDcache() void {
    if ((read32(scb_ccr) & ccr_dc) != 0) return;
    ra8_cache_dcache_invalidate_all();
    write32(scb_ccr, read32(scb_ccr) | ccr_dc);
    dsb();
    isb();
}

/// Enable branch-target prediction through CCR.BP (Cortex-M85 only).
fn enableBranchPredictor() void {
    write32(scb_ccr, read32(scb_ccr) | ccr_bp);
    dsb();
    isb();
}

const shcsr_memfaultena: u32 = 1 << 16;
const shcsr_busfaultena: u32 = 1 << 17;
const shcsr_usgfaultena: u32 = 1 << 18;
const shcsr_securefaultena: u32 = 1 << 19;

/// Enable the configurable-fault handlers so faults decode by class.
fn enableFaultHandlers() void {
    const bits: u32 = shcsr_memfaultena | shcsr_busfaultena |
        shcsr_usgfaultena | shcsr_securefaultena;
    write32(scb_shcsr, read32(scb_shcsr) | bits);
    dsb();
    isb();
}

/// Make integer divide-by-zero trap as a decoded UsageFault.
fn enableDiv0Trap() void {
    write32(scb_ccr, read32(scb_ccr) | ccr_div_0_trp);
    dsb();
    isb();
}

const aircr_vectkey: u32 = 0x05FA0000;
const aircr_prigroup_4: u32 = 0x00000300;

/// Set NVIC priority grouping to 4 preempt bits / 0 sub-priority.
fn setPriorityGrouping() void {
    write32(nvic_aircr, aircr_vectkey | aircr_prigroup_4);
}

// MPU: MAIR0 0x000444FF, enabled with PRIVDEFENA.

// RBAR attribute bits[4:0] = { SH[4:3], AP[2:1], XN[0] }. The memory TYPE is
// NOT here: it is the RLAR AttrIndx, which selects the MAIR byte.
const rbar_attr_ro_x: u32 = 0x06; // AP=11 (RO any), X
const rbar_attr_priv_rw_xn: u32 = 0x01; // AP=00 (RW priv only), XN
const rbar_attr_rw_x: u32 = 0x02; // AP=01 (RW any), X
const rbar_attr_rw_xn: u32 = 0x03; // AP=01 (RW any), XN
const rbar_attr_shram_rw_xn: u32 = 0x13; // SH=10 (Outer Shareable), AP=01 (RW any), XN (RA8FW-2213)
const mpu_rlar_enable: u32 = 1 << 0;
const mpu_rlar_attridx_shift: u5 = 1;

const attridx_normal_wbwa: u32 = 0;
const attridx_noncacheable: u32 = 1;
const attridx_device: u32 = 2;

const mpu_mair0_default: u32 = 0x000444FF;
const mpu_ctrl_enable: u32 = 1 << 0;
const mpu_ctrl_privdefena: u32 = 1 << 2;
const mpu_region_quantum: u32 = 32;

/// Parameterized memory-map windows for the boot MPU. Defaults preserve the
/// canonical RA8D2/RA8P1 silicon map; call `memoryMapFor(dev)` for RA8E1/RA4T1.
pub const MemoryMap = struct {
    mram_base: u32 = 0x0200_0000,
    mram_size: u32 = 0x0010_0000, // 1 MiB code MRAM / Code Flash
    sram_base: u32 = 0x2200_0000,
    sram_size: u32 = 0x0010_0000, // 1 MiB M85 private SRAM0+1
    sdram_base: u32 = 0x6800_0000,
    sdram_size: u32 = 0x0400_0000, // 64 MiB external SDRAM (0 when absent)
    peri_base: u32 = 0x4000_0000,
    peri_size: u32 = 0x0800_0000, // 128 MiB peripheral MMIO window
    // Shared M85<->M33 SRAM bank (576 KiB shared window + 64 KiB CPU1 SRAM):
    // kept Normal non-cacheable on M85 so cross-core hand-offs stay coherent
    // with the M85 16 KiB I-cache + 16 KiB D-cache enabled. The M33's external
    // bus caches (16 KiB C-Cache + 16 KiB S-Cache) remain disabled out of reset.
    shram_base: u32 = 0x2210_0000,
    shram_size: u32 = 0x000A_0000, // 640 KiB shared + CPU1 SRAM (0 when single-core)
    dtcm_base: u32 = 0x2000_0000,
    dtcm_size: u32 = 0x0002_0000, // 128 KiB M85 DTCM (16 KiB on RA8E1; 0 on RA4T1)
};

/// Build a `MemoryMap` directly from `regs/device_map.mapFor(dev)`.
pub fn memoryMapFor(dev: Ra8Device) MemoryMap {
    const m = device_map.mapFor(dev);
    return .{
        .mram_base = m.code_base,
        .mram_size = m.code_size,
        .sram_base = m.sram_base,
        .sram_size = m.sram_size,
        .sdram_base = m.sdram_base,
        .sdram_size = m.sdram_size,
        .peri_base = m.peri_base,
        .peri_size = m.peri_size,
        .shram_base = m.shram_base,
        .shram_size = m.shram_size,
        .dtcm_base = m.dtcm_base,
        .dtcm_size = m.dtcm_size,
    };
}

/// Map `(dev, cpu1)` to the matching `ra8_mpu.BootProfile`.
pub fn bootProfileFor(dev: Ra8Device, cpu1: bool) ra8_mpu.BootProfile {
    if (cpu1 and (dev == .ra8d2 or dev == .ra8p1)) return .cpu1_m33;
    return switch (dev) {
        .ra8d2 => .ra8d2,
        .ra8p1 => .ra8p1,
        .ra8e1 => .ra8e1,
        .ra4t1 => .ra4t1,
    };
}

/// Region base and limit addresses. RLAR limits are <region-end> minus the
/// ARMv8-M 32-byte region quantum, OR-ed with the enable bit at write time.
pub const Region = struct {
    base: u32,
    limit: u32,
    rbar_attr: u32,
    attridx: u32,

    pub fn fromSpan(base: u32, size: u32, rbar_attr: u32, attridx: u32) Region {
        std_assert_aligned(base, size);
        return .{
            .base = base,
            .limit = base + size - mpu_region_quantum,
            .rbar_attr = rbar_attr,
            .attridx = attridx,
        };
    }
};

fn std_assert_aligned(base: u32, size: u32) void {
    if (size < mpu_region_quantum or (base % mpu_region_quantum) != 0 or (size % mpu_region_quantum) != 0) {
        @compileError("MPU boot region base and size must be 32-byte aligned and non-empty");
    }
}

pub fn buildMpuRegions(comptime map: MemoryMap) [5]Region {
    return .{
        Region.fromSpan(map.mram_base, map.mram_size, rbar_attr_ro_x, attridx_normal_wbwa),
        Region.fromSpan(map.sram_base, map.sram_size, rbar_attr_priv_rw_xn, attridx_normal_wbwa),
        Region.fromSpan(map.sdram_base, map.sdram_size, rbar_attr_rw_xn, attridx_normal_wbwa),
        Region.fromSpan(map.peri_base, map.peri_size, rbar_attr_priv_rw_xn, attridx_device),
        Region.fromSpan(map.shram_base, map.shram_size, rbar_attr_shram_rw_xn, attridx_noncacheable),
    };
}

/// Build the per-MCU / per-core boot MPU region slice driven by `device_map.mapFor(dev)`.
pub fn buildMpuRegionsFor(comptime dev: Ra8Device, comptime cpu1: bool) []const Region {
    const regions = comptime blk: {
        const m = memoryMapFor(dev);
        if (cpu1 and (dev == .ra8d2 or dev == .ra8p1)) {
            break :blk &[_]Region{
                Region.fromSpan(0x0000_0000, 0x0001_0000, rbar_attr_rw_x, attridx_noncacheable), // 64 KiB CTCM
                Region.fromSpan(0x020C_0000, 0x0004_0000, rbar_attr_ro_x, attridx_normal_wbwa), // 256 KiB MRAM_CPU1
                Region.fromSpan(0x2000_0000, 0x0001_0000, rbar_attr_priv_rw_xn, attridx_noncacheable), // 64 KiB STCM
                Region.fromSpan(m.shram_base, m.shram_size, rbar_attr_shram_rw_xn, attridx_noncacheable), // 640 KiB shared + CPU1 SRAM
                Region.fromSpan(m.peri_base, m.peri_size, rbar_attr_priv_rw_xn, attridx_device), // Peripheral MMIO
            };
        }
        break :blk switch (dev) {
            .ra8d2, .ra8p1 => &buildMpuRegions(m),
            .ra8e1 => &[_]Region{
                Region.fromSpan(m.mram_base, m.mram_size, rbar_attr_ro_x, attridx_normal_wbwa), // 1 MiB Code Flash
                Region.fromSpan(m.sram_base, m.sram_size, rbar_attr_priv_rw_xn, attridx_normal_wbwa), // 512 KiB SRAM1 (0x2206_0000)
                Region.fromSpan(m.dtcm_base, m.dtcm_size, rbar_attr_priv_rw_xn, attridx_noncacheable), // 16 KiB DTCM
                Region.fromSpan(m.peri_base, m.peri_size, rbar_attr_priv_rw_xn, attridx_device), // 8 MiB Peripheral MMIO
            },
            .ra4t1 => &[_]Region{
                Region.fromSpan(m.mram_base, m.mram_size, rbar_attr_ro_x, attridx_normal_wbwa), // 256 KiB Code Flash (0x0000_0000)
                Region.fromSpan(m.sram_base, m.sram_size, rbar_attr_priv_rw_xn, attridx_noncacheable), // 40 KiB SRAM0 (0x2000_0000)
                Region.fromSpan(m.peri_base, m.peri_size, rbar_attr_priv_rw_xn, attridx_device), // 8 MiB Peripheral MMIO + FLBIU
            },
        };
    };
    return regions;
}

const mpu_regions = buildMpuRegionsFor(active_device, is_cpu1);

/// Program a single MPU region via RNR/RBAR/RLAR.
fn mpuSetRegion(region: u32, r: Region) void {
    write32(mpu_rnr, region);
    write32(mpu_rbar, r.base | r.rbar_attr);
    write32(mpu_rlar, r.limit | mpu_rlar_enable | (r.attridx << mpu_rlar_attridx_shift));
}

/// Program and enable the Armv8-M core MPU with full PMSAv8 teardown:
/// verify DREGION, disable MPU_CTRL between barriers, clear stale high
/// regions, program the MCU-appropriate regions, and re-enable (RA8FW-2192).
fn mpuInit() bool {
    const dregion = (read32(mpu_type) >> 8) & 0xFF;
    if (dregion < mpu_regions.len) return false;
    dsb();
    write32(mpu_ctrl, 0);
    dsb();
    isb();
    write32(mpu_mair0, mpu_mair0_default);
    write32(mpu_mair1, 0);
    var idx: u32 = @intCast(mpu_regions.len);
    while (idx < dregion) : (idx += 1) {
        write32(mpu_rnr, idx);
        write32(mpu_rlar, 0);
    }
    for (mpu_regions, 0..) |r, i| mpuSetRegion(@intCast(i), r);
    dsb();
    write32(mpu_ctrl, mpu_ctrl_enable | mpu_ctrl_privdefena);
    dsb();
    isb();
    return true;
}

/// Install the canonical boot memory-attribute map for `(active_device, is_cpu1)`.
fn bootMapInstall() bool {
    if (boot_options.mpu_via_hal) {
        return ra8_mpu.applyBootMapFor(bootProfileFor(active_device, is_cpu1)) == 0;
    }
    return mpuInit();
}

/// Park forever after a Secure clock-tree bring-up failure so a failed boot
/// never enters Non-Secure execution on an unconfigured clock tree.
fn haltSecureClockFault() noreturn {
    while (true) {
        if (comptime builtin.os.tag == .freestanding) {
            asm volatile ("wfi");
        }
    }
}

// Public entry point

pub fn systemInit() void {
    // Mask global IRQs so the application gets a deterministic init window.
    disableIrq();
    setVtor();
    enableFpu();
    enableFpuLazyStack();
    // Always-on fault diagnostics, independent of the cache / MPU build flag.
    enableFaultHandlers();
    enableDiv0Trap();
    if (boot_options.cache_mpu) {
        // MPU memory-attribute map FIRST (so caches see Device-nGnRE MMIO and
        // non-cacheable shared SRAM, not Normal cacheable), then core caches.
        if (bootMapInstall()) {
            if (comptime active_map.has_m85_cache and !is_cpu1) {
                // Cortex-M85 primary core (RA8D2/RA8P1 CPU0, RA8E1): L1 I/D-cache + BP.
                if (boot_options.cache_via_hal) {
                    ra8_cache_icache_enable();
                    ra8_cache_dcache_enable();
                } else {
                    enableIcache();
                    enableDcache();
                }
                enableBranchPredictor();
            } else if (comptime is_cpu1) {
                // Cortex-M33 CPU1 (RA8D2/RA8P1): optional Renesas external bus caches
                // (16 KiB C-Cache + 16 KiB S-Cache); never poke M85 CCR.IC/DC/BP.
                if (boot_options.cache_via_hal) {
                    _ = ra8_hal.cache_m33.enableAllHw();
                }
            } else if (comptime active_map.has_fcache) {
                // Cortex-M33 single-core (RA4T1): enable Flash Cache (FCACHE).
                ra8_hal.fcache.enableHw();
            }
        }
    }
    setPriorityGrouping();
    if (boot_options.cgc_before_tz) {
        if (ra8_cgc_init() != 0) haltSecureClockFault();
    }
    if (boot_options.trust_zone) {
        tz_init.trustzoneInit();
    }
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SoC identity, memory window bases, supported allocation sizes, and silicon
//! bank capacities, matching `libs/ra8_core/inc/ra8_device.h`.

/// Stable numeric identity of each supported RA8 device.
pub const DeviceId = enum(u16) {
    ra8d2 = 0x8D2,
    ra8p1 = 0x8F1,
};

/// On-chip and external memory window bases and software allocation floors.
pub const mem = struct {
    pub const mram_base: u32 = 0x0200_0000;
    pub const itcm_base: u32 = 0x0000_0000;
    pub const dtcm_base: u32 = 0x2000_0000;
    pub const sram_base: u32 = 0x2200_0000;
    pub const sdram_base: u32 = 0x6800_0000;
    pub const ospi_cs0_base: u32 = 0x8000_0000;
    pub const ospi_cs1_base: u32 = 0x9000_0000;

    pub const mram_size: u32 = 0x0010_0000;
    pub const sram_size: u32 = 0x001A_0000;
    pub const itcm_size: u32 = 0x0001_0000;
    pub const dtcm_size: u32 = 0x0001_0000;
};

/// Silicon capacities (bytes) of each memory / cache / TCM bank.
pub const capacity = struct {
    pub const mram_bytes: u32 = 0x0010_0000;
    pub const user_sram_bytes: u32 = 0x001A_0000;
    pub const m85_itcm_bytes: u32 = 0x0002_0000;
    pub const m85_dtcm_bytes: u32 = 0x0002_0000;
    pub const m85_icache_bytes: u32 = 0x0000_4000;
    pub const m85_dcache_bytes: u32 = 0x0000_4000;
    pub const m33_ctcm_bytes: u32 = 0x0001_0000;
    pub const m33_stcm_bytes: u32 = 0x0001_0000;
    pub const m33_ccache_bytes: u32 = 0x0000_4000;
    pub const m33_scache_bytes: u32 = 0x0000_4000;
    pub const sram_island_bytes: u32 = 0x0020_0000;
};

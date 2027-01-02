//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Renesas Bus Master MPU (`RMPU` @ `0x4000_0000`, HUM R01UH1065EJ Ch 16.3,
//! `RA8FW-2468`): per-master enable, access-control/start/end region registers
//! for all 8 non-CPU bus masters plus `MMPUSARA`/`MMPUSARB` security attribution.

pub const ra8_rmpu_base_addr: usize = 0x4000_0000;
pub const ra8_rmpu_ns_base_addr: usize = 0x5000_0000;
pub const ra8_rmpu_write_key: u16 = 0xA500;

/// Non-CPU bus masters governed by the RA8D2/RA8P1 RMPU.
pub const Master = enum(u8) {
    dmac0 = 0, // 8 regions
    dmac1 = 1, // 8 regions
    edmac_gwca = 2, // 5 regions
    glcdc = 3, // 2 regions
    drw = 4, // 3 regions
    mipi_dsi = 5, // 1 region
    mipi_csi_vin = 6, // 3 regions
    ceu = 7, // 2 regions
};

pub const MasterLayout = struct {
    region_count: u8,
    en_off: usize,
    ac_base_off: usize,
    stride: usize = 0x10,
};

pub fn masterLayout(m: Master) MasterLayout {
    return switch (m) {
        .dmac0 => .{ .region_count = 8, .en_off = 0x0000, .ac_base_off = 0x0100 },
        .dmac1 => .{ .region_count = 8, .en_off = 0x0004, .ac_base_off = 0x0200 },
        .edmac_gwca => .{ .region_count = 5, .en_off = 0x0008, .ac_base_off = 0x0300 },
        .glcdc => .{ .region_count = 2, .en_off = 0x000C, .ac_base_off = 0x0400 },
        .drw => .{ .region_count = 3, .en_off = 0x0010, .ac_base_off = 0x0500 },
        .mipi_dsi => .{ .region_count = 1, .en_off = 0x0014, .ac_base_off = 0x0600 },
        .mipi_csi_vin => .{ .region_count = 3, .en_off = 0x0018, .ac_base_off = 0x0700 },
        .ceu => .{ .region_count = 2, .en_off = 0x0D00, .ac_base_off = 0x0D10 },
    };
}

// Per-region register sub-offsets from `ac_base_off + region * stride`
pub const reg_off_ac: usize = 0x00; // MMPUAC<M>n (u16)
pub const reg_off_start: usize = 0x04; // MMPUS<M>n  (u32)
pub const reg_off_end: usize = 0x08; // MMPUE<M>n  (u32)

// Bus master security attribution registers (TrustZone S/NS per master)
pub const off_mmpusara: usize = 0x0F00;
pub const off_mmpusarb: usize = 0x0F04;

pub const mmpuen_enable: u16 = 1 << 0;
pub const mmpuac_enable: u16 = 1 << 0;
pub const mmpuac_rp: u16 = 1 << 1; // Read permission
pub const mmpuac_wp: u16 = 1 << 2; // Write permission

pub inline fn ra8_rmpu_reg32(off: usize) *volatile u32 {
    return @ptrFromInt(ra8_rmpu_base_addr + off);
}
pub inline fn ra8_rmpu_reg16(off: usize) *volatile u16 {
    return @ptrFromInt(ra8_rmpu_base_addr + off);
}

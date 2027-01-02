//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 (Cortex-M33) external bus cache controller (`CACHE` @ `0x4001_C000`:
//! 16 KB C-Cache + 16 KB S-Cache, `RA8FW-2469`).

pub const ra8_cache_m33_base_addr: usize = 0x4001_C000;
pub const ra8_cache_m33_ns_base_addr: usize = 0x5001_C000;

pub const off_ccactl: usize = 0x0000; // C-Cache control
pub const off_ccafct: usize = 0x0004; // C-Cache flush control
pub const off_ccalcf: usize = 0x0008; // C-Cache line config
pub const off_ccamon: usize = 0x000C; // C-Cache monitor
pub const off_scactl: usize = 0x0040; // S-Cache control
pub const off_scafct: usize = 0x0044; // S-Cache flush control
pub const off_scalcf: usize = 0x0048; // S-Cache line config
pub const off_scamon: usize = 0x004C; // S-Cache monitor
pub const off_caprc: usize = 0x0080; // Cache protection

pub const ctl_enc: u32 = 1 << 0; // Cache enable
pub const fct_fc: u32 = 1 << 0; // Flush command (self-clearing)
pub const line_size_bytes: u32 = 32;
pub const ccache_size_bytes: u32 = 16 * 1024;
pub const scache_size_bytes: u32 = 16 * 1024;

pub inline fn ra8_cache_m33_reg32(off: usize) *volatile u32 {
    return @ptrFromInt(ra8_cache_m33_base_addr + off);
}

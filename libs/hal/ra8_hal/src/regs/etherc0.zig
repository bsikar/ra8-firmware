//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Renesas `EDMAC0` (`0x4011_4000`) & `ETHERC0` (`0x4011_4100`) register map
//! for RA8E1 10/100 RMII Ethernet (`RA8FW-2475`).

pub const ra8_edmac0_base_addr: usize = 0x4011_4000;
pub const ra8_edmac0_ns_base_addr: usize = 0x5011_4000;
pub const ra8_etherc0_base_addr: usize = 0x4011_4100;
pub const ra8_etherc0_ns_base_addr: usize = 0x5011_4100;

// EDMAC0 register offsets (relative to 0x4011_4000)
pub const off_edmr: usize = 0x0000;
pub const off_edtrr: usize = 0x0008;
pub const off_edrrr: usize = 0x0010;
pub const off_tdlar: usize = 0x0018;
pub const off_rdlar: usize = 0x0020;
pub const off_eesr: usize = 0x0028;
pub const off_eesipr: usize = 0x0030;
pub const off_trscer: usize = 0x0038;
pub const off_rmfcr: usize = 0x0040;
pub const off_tftr: usize = 0x0048;
pub const off_fdr: usize = 0x0050;
pub const off_rmcr: usize = 0x0058;

// ETHERC0 register offsets (relative to 0x4011_4000, i.e. 0x100 + offset)
pub const off_ecmr: usize = 0x0100;
pub const off_rflr: usize = 0x0108;
pub const off_ecsr: usize = 0x0110;
pub const off_ecsipr: usize = 0x0118;
pub const off_pir: usize = 0x0120;
pub const off_psr: usize = 0x0128;
pub const off_rdmlr: usize = 0x0140;
pub const off_ipgr: usize = 0x0150;
pub const off_apr: usize = 0x0154;
pub const off_mpr: usize = 0x0158;
pub const off_mahr: usize = 0x01C0;
pub const off_malr: usize = 0x01C8;

pub const edmr_swr: u32 = 1 << 0;
pub const edmr_dl_16b: u32 = 0 << 4;
pub const edmr_de_little: u32 = 1 << 6;
pub const edtrr_tr: u32 = 1 << 0;
pub const edrrr_rr: u32 = 1 << 0;

pub const ecmr_prm: u32 = 1 << 0;
pub const ecmr_dm_full: u32 = 1 << 1;
pub const ecmr_rtm_100m: u32 = 1 << 2;
pub const ecmr_te: u32 = 1 << 5;
pub const ecmr_re: u32 = 1 << 6;

pub const Desc = extern struct {
    status: u32 = 0,
    buf_size: u16 = 0,
    data_len: u16 = 0,
    buf_ptr: u32 = 0,
    pad: u32 = 0,
};

pub const desc_tact: u32 = 1 << 31;
pub const desc_tdle: u32 = 1 << 30;
pub const desc_tfp_single: u32 = (1 << 29) | (1 << 28);
pub const desc_ract: u32 = 1 << 31;
pub const desc_rdle: u32 = 1 << 30;

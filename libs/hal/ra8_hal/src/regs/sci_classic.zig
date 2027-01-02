//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Classic 8-bit Renesas SCI register map for RA4T1 (`0x4011_8000`, `RA8FW-2475`).

pub const Ra8SciClassicAddr = usize;
pub const ra8_sci_classic_base_addr: Ra8SciClassicAddr = 0x4011_8000;
pub const ra8_sci_classic_ns_base_addr: Ra8SciClassicAddr = 0x5011_8000;
pub const ra8_sci_classic_stride: usize = 0x0100;
pub const ra8_sci_classic_channel_count: u8 = 10;

pub const off_smr: usize = 0x00;
pub const off_brr: usize = 0x01;
pub const off_scr: usize = 0x02;
pub const off_tdr: usize = 0x03;
pub const off_ssr: usize = 0x04;
pub const off_rdr: usize = 0x05;
pub const off_scmr: usize = 0x06;
pub const off_semr: usize = 0x07;
pub const off_snfr: usize = 0x08;
pub const off_simr1: usize = 0x09;
pub const off_simr2: usize = 0x0A;
pub const off_simr3: usize = 0x0B;
pub const off_sisr: usize = 0x0C;
pub const off_spmr: usize = 0x0D;
pub const off_mddr: usize = 0x12;
pub const off_fcr: usize = 0x14;
pub const off_fdr: usize = 0x16;
pub const off_lsr: usize = 0x18;
pub const off_sptr: usize = 0x20;

pub const scr_re: u8 = 1 << 4;
pub const scr_te: u8 = 1 << 5;
pub const scr_rie: u8 = 1 << 6;
pub const scr_tie: u8 = 1 << 7;

pub const ssr_tend: u8 = 1 << 2;
pub const ssr_per: u8 = 1 << 3;
pub const ssr_fer: u8 = 1 << 4;
pub const ssr_orer: u8 = 1 << 5;
pub const ssr_rdrf: u8 = 1 << 6;
pub const ssr_tdre: u8 = 1 << 7;
pub const ssr_err_mask: u8 = ssr_per | ssr_fer | ssr_orer;

pub const semr_abcs: u8 = 1 << 4;
pub const semr_bgdm: u8 = 1 << 6;
pub const semr_brme: u8 = 1 << 2;

pub inline fn ra8_sci_classic_base(channel: u8) ?usize {
    if (channel >= ra8_sci_classic_channel_count) return null;
    return ra8_sci_classic_base_addr + @as(usize, channel) * ra8_sci_classic_stride;
}

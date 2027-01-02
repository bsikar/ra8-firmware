//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Renesas FACI (Flash Application Command Interface) register definitions for
//! RA8E1 and RA4T1 Code Flash and Data Flash (`RA8FW-2475`).

pub const Ra8FaciAddr = usize;
pub const ra8_faci_base_addr: Ra8FaciAddr = 0x407F_E000;
pub const ra8_faci_ns_base_addr: Ra8FaciAddr = 0x507F_E000;
pub const ra8_faci_cmd_addr: Ra8FaciAddr = 0x407E_0000;
pub const ra8_faci_cmd_ns_addr: Ra8FaciAddr = 0x507E_0000;
pub const ra8_faci_fcu_code_base_addr: Ra8FaciAddr = 0x4010_0000;
pub const ra8_faci_fcu_code_ns_base_addr: Ra8FaciAddr = 0x5010_0000;

pub const off_fastat: usize = 0x0010;
pub const off_faeint: usize = 0x0014;
pub const off_frdyie: usize = 0x0018;
pub const off_fsaddr: usize = 0x0030;
pub const off_feaddr: usize = 0x0034;
pub const off_fmeprot: usize = 0x0044;
pub const off_fbprot0: usize = 0x0078;
pub const off_fbprot1: usize = 0x007C;
pub const off_fstatr: usize = 0x0080;
pub const off_fentryr: usize = 0x0084;
pub const off_fsuinitr: usize = 0x008C;
pub const off_fcmdr: usize = 0x00A0;
pub const off_fprotr: usize = 0x00B4;
pub const off_fcpsr: usize = 0x00E0;
pub const off_fpckar: usize = 0x00E4;
pub const off_fwepror: usize = 0x0416;

pub const fentryr_key: u16 = 0xAA00;
pub const fentryr_read_mode: u16 = 0x0000;
pub const fentryr_cfpe: u16 = 1 << 0;
pub const fentryr_dfpe: u16 = 1 << 7;

pub const fstatr_flweerr: u32 = 1 << 6;
pub const fstatr_prgspd: u32 = 1 << 8;
pub const fstatr_ersspd: u32 = 1 << 9;
pub const fstatr_dbusfull: u32 = 1 << 10;
pub const fstatr_susrd: u32 = 1 << 11;
pub const fstatr_prgerr: u32 = 1 << 12;
pub const fstatr_erserr: u32 = 1 << 13;
pub const fstatr_ilglerr: u32 = 1 << 14;
pub const fstatr_frdy: u32 = 1 << 15;
pub const fstatr_oterr: u32 = 1 << 20;
pub const fstatr_secerr: u32 = 1 << 21;
pub const fstatr_feset: u32 = 1 << 22;
pub const fstatr_ilgcomerr: u32 = 1 << 23;
pub const fstatr_err_mask: u32 = fstatr_flweerr | fstatr_prgerr | fstatr_erserr | fstatr_ilglerr | fstatr_oterr | fstatr_secerr | fstatr_ilgcomerr;

pub const fastat_cmdlk: u8 = 1 << 4;
pub const fastat_dflae: u8 = 1 << 3;
pub const fastat_cflae: u8 = 1 << 7;

pub const cmd_program: u8 = 0xE8;
pub const cmd_block_erase: u8 = 0x20;
pub const cmd_blank_check: u8 = 0x71;
pub const cmd_status_clear: u8 = 0x50;
pub const cmd_forced_stop: u8 = 0xB3;
pub const cmd_confirm: u8 = 0xD0;
pub const cmd_read_mode: u8 = 0xFF;

pub inline fn ra8_faci_reg32(off: usize) *volatile u32 {
    return @ptrFromInt(ra8_faci_base_addr + off);
}
pub inline fn ra8_faci_reg16(off: usize) *volatile u16 {
    return @ptrFromInt(ra8_faci_base_addr + off);
}
pub inline fn ra8_faci_reg8(off: usize) *volatile u8 {
    return @ptrFromInt(ra8_faci_base_addr + off);
}
pub inline fn ra8_faci_cmd8() *volatile u8 {
    return @ptrFromInt(ra8_faci_cmd_addr);
}
pub inline fn ra8_faci_cmd16() *volatile u16 {
    return @ptrFromInt(ra8_faci_cmd_addr);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `flash` peripheral register definitions and MMIO accessors.

pub const Ra8FlashMap = usize;
pub const k_ra8_flash_code_start: Ra8FlashMap = 0x02000000;
pub const k_ra8_flash_code_size: Ra8FlashMap = 0x00100000;
pub const k_ra8_flash_extra_start: Ra8FlashMap = 0x02E07600;
pub const k_ra8_flash_extra_size: Ra8FlashMap = 0x00010400;
pub const k_ra8_flash_gpotp_start: Ra8FlashMap = 0x02E076A0;
pub const k_ra8_flash_gpotp_size: Ra8FlashMap = 0x00000060;
pub const k_ra8_flash_extra_locked_start: Ra8FlashMap = 0x02E17700;
pub const k_ra8_flash_ofs_start: Ra8FlashMap = 0x02C9F000;
pub const k_ra8_flash_ofs_size: Ra8FlashMap = 0x00001000;
pub const k_ra8_flash_ofs_arccs_addr: Ra8FlashMap = 0x02E17932;
pub const k_ra8_flash_ofs_arc_sec_addr: Ra8FlashMap = 0x02F27E00;
pub const k_ra8_flash_ofs_arc_nsec_addr: Ra8FlashMap = 0x02F27E08;

pub const Ra8MramBaseAddr = usize;
pub const k_ra8_mram_base_addr: Ra8MramBaseAddr = 0x4013C000;
pub const k_ra8_mram_base_addr_ns: Ra8MramBaseAddr = 0x5013C000;
pub const k_ra8_mram_cmd_base: Ra8MramBaseAddr = 0x40120000;

pub const Ra8MramOff = u16;
pub const k_ra8_mram_off_mrcpfb: Ra8MramOff = 0x0000;
pub const k_ra8_mram_off_mrcfreq: Ra8MramOff = 0x0004;
pub const k_ra8_mram_off_mrefreq: Ra8MramOff = 0x0008;
pub const k_ra8_mram_off_mrcdecc: Ra8MramOff = 0x0010;
pub const k_ra8_mram_off_mrcraeint: Ra8MramOff = 0x0014;
pub const k_ra8_mram_off_mrcraes: Ra8MramOff = 0x0018;
pub const k_ra8_mram_off_mrcrtea: Ra8MramOff = 0x001C;
pub const k_ra8_mram_off_mrcrdea: Ra8MramOff = 0x0020;
pub const k_ra8_mram_off_mreraint: Ra8MramOff = 0x0034;
pub const k_ra8_mram_off_mreraes: Ra8MramOff = 0x0038;
pub const k_ra8_mram_off_mrertea: Ra8MramOff = 0x003C;
pub const k_ra8_mram_off_mrerdea: Ra8MramOff = 0x0040;
pub const k_ra8_mram_off_msar: Ra8MramOff = 0x0100;
pub const k_ra8_mram_off_mrezs: Ra8MramOff = 0x0400;
pub const k_ra8_mram_off_mrezc: Ra8MramOff = 0x0404;
pub const k_ra8_mram_off_mastat: Ra8MramOff = 0x2010;
pub const k_ra8_mram_off_mpaeint: Ra8MramOff = 0x2014;
pub const k_ra8_mram_off_mrdyie: Ra8MramOff = 0x2018;
pub const k_ra8_mram_off_msaddr: Ra8MramOff = 0x2030;
pub const k_ra8_mram_off_mcntselr: Ra8MramOff = 0x2048;
pub const k_ra8_mram_off_mcntdtr0: Ra8MramOff = 0x204C;
pub const k_ra8_mram_off_mcntdtr1: Ra8MramOff = 0x2050;
pub const k_ra8_mram_off_mctrcntr: Ra8MramOff = 0x2060;
pub const k_ra8_mram_off_mctrlsr: Ra8MramOff = 0x2064;
pub const k_ra8_mram_off_mctrstatr: Ra8MramOff = 0x206C;
pub const k_ra8_mram_off_mstatr: Ra8MramOff = 0x2080;
pub const k_ra8_mram_off_mentryr: Ra8MramOff = 0x2084;
pub const k_ra8_mram_off_msuinitr: Ra8MramOff = 0x208C;
pub const k_ra8_mram_off_mcmdr: Ra8MramOff = 0x20A0;
pub const k_ra8_mram_off_msuasmon: Ra8MramOff = 0x20DC;
pub const k_ra8_mram_off_msuacr: Ra8MramOff = 0x20E8;
pub const k_ra8_mram_off_mrpsc: Ra8MramOff = 0x2800;
pub const k_ra8_mram_off_mrcpc0: Ra8MramOff = 0x3000;
pub const k_ra8_mram_off_mrcpc1: Ra8MramOff = 0x3004;
pub const k_ra8_mram_off_mrcbprot0: Ra8MramOff = 0x3008;
pub const k_ra8_mram_off_mrcbprot1: Ra8MramOff = 0x300C;
pub const k_ra8_mram_off_mrcps: Ra8MramOff = 0x3010;
pub const k_ra8_mram_off_mrcpaeint: Ra8MramOff = 0x3014;
pub const k_ra8_mram_off_mrcpea: Ra8MramOff = 0x3018;
pub const k_ra8_mram_off_mrcflr: Ra8MramOff = 0x3030;
pub const k_ra8_mram_off_mrceecc: Ra8MramOff = 0x3804;

pub const Ra8MrcpsMask = u8;
pub const k_ra8_mrcps_mask_prgerrc: Ra8MrcpsMask = 0x01;
pub const k_ra8_mrcps_mask_eccerrc: Ra8MrcpsMask = 0x02;
pub const k_ra8_mrcps_mask_abufemp: Ra8MrcpsMask = 0x20;
pub const k_ra8_mrcps_mask_abuffull: Ra8MrcpsMask = 0x40;
pub const k_ra8_mrcps_mask_prgbsyc: Ra8MrcpsMask = 0x80;
pub const k_ra8_mrcps_mask_errors: Ra8MrcpsMask = 0x03;

pub const Ra8MrceeccMask = u16;
pub const k_ra8_mrceecc_mask_eccen: Ra8MrceeccMask = 0x0001;
pub const k_ra8_mrceecc_key_shift: Ra8MrceeccMask = 0xC000;

pub const Ra8MrcdeccMask = u16;
pub const k_ra8_mrcdecc_mask_dececen: Ra8MrcdeccMask = 0x0002;
pub const k_ra8_mrcdecc_key_shift: Ra8MrcdeccMask = 0x8C00;

pub const Ra8MrcraesMask = u8;
pub const k_ra8_mrcraes_mask_decerrc: Ra8MrcraesMask = 0x01;
pub const k_ra8_mrcraes_mask_tederrc: Ra8MrcraesMask = 0x02;
pub const k_ra8_mrcraes_mask_any: Ra8MrcraesMask = 0x03;

pub const Ra8MrcraeintMask = u8;
pub const k_ra8_mrcraeint_mask_intenbdc: Ra8MrcraeintMask = 0x01;
pub const k_ra8_mrcraeint_mask_intenbtc: Ra8MrcraeintMask = 0x02;

pub const Ra8MrcpaeintMask = u8;
pub const k_ra8_mrcpaeint_mask_mrcaeie: Ra8MrcpaeintMask = 0x80;

pub const Ra8MpaeintMask = u8;
pub const k_ra8_mpaeint_mask_mreaeie: Ra8MpaeintMask = 0x08;
pub const k_ra8_mpaeint_mask_cmdlkie: Ra8MpaeintMask = 0x10;

pub const Ra8MrdyieMask = u8;
pub const k_ra8_mrdyie_mask_mrdyie: Ra8MrdyieMask = 0x01;

pub const Ra8MastatMask = u8;
pub const k_ra8_mastat_mask_mreae: Ra8MastatMask = 0x08;
pub const k_ra8_mastat_mask_cmdlk: Ra8MastatMask = 0x10;

pub const Ra8MrezsMask = u8;
pub const k_ra8_mrezs_mask_whukzf: Ra8MrezsMask = 0x01;
pub const k_ra8_mrezs_mask_whukexe: Ra8MrezsMask = 0x02;

pub const Ra8Mrezc = u16;
pub const k_ra8_mrezc_full_zero: Ra8Mrezc = 0xA505;

pub const Ra8Mentryr = u16;
pub const k_ra8_mentryr_pe_enter: Ra8Mentryr = 0xAA80;
pub const k_ra8_mentryr_read_mode: Ra8Mentryr = 0xAA00;
pub const k_ra8_mentryr_mask_pe_mode: Ra8Mentryr = 0x0080;
pub const k_ra8_mentryr_mask_pcka: Ra8Mentryr = 0x0040;
pub const k_ra8_mentryr_pe_pause: Ra8Mentryr = 0xAAC0;
pub const k_ra8_mentryr_pe_resume: Ra8Mentryr = 0xAA80;

pub const Ra8Msuacr = u16;
pub const k_ra8_msuacr_key: Ra8Msuacr = 0x6600;
pub const k_ra8_msuacr_swap_default: Ra8Msuacr = 0x0000;
pub const k_ra8_msuacr_swap_alternate: Ra8Msuacr = 0x0001;

pub const Ra8MsuasmonMask = u32;
pub const k_ra8_msuasmon_mask_fspr: Ra8MsuasmonMask = 0x00008000;
pub const k_ra8_msuasmon_mask_btflg: Ra8MsuasmonMask = 0x80000000;

pub const Ra8Msuinitr = u16;
pub const k_ra8_msuinitr_full_init: Ra8Msuinitr = 0xAA01;
pub const k_ra8_msuinitr_mask_suinit: Ra8Msuinitr = 0x0001;

pub const Ra8McmdrMask = u16;
pub const k_ra8_mcmdr_mask_pcmdr: Ra8McmdrMask = 0x00FF;
pub const k_ra8_mcmdr_mask_cmdr: Ra8McmdrMask = 0xFF00;
pub const k_ra8_mcmdr_mask_cmd_progress: Ra8McmdrMask = 0xFFFF;

pub const Ra8MstatrMask = u32;
pub const k_ra8_mstatr_mask_cfgseterr: Ra8MstatrMask = 0x00000020;
pub const k_ra8_mstatr_mask_prgerr: Ra8MstatrMask = 0x00001000;
pub const k_ra8_mstatr_mask_ilglerr: Ra8MstatrMask = 0x00004000;
pub const k_ra8_mstatr_mask_mrdy: Ra8MstatrMask = 0x00008000;
pub const k_ra8_mstatr_mask_tzferr: Ra8MstatrMask = 0x00080000;
pub const k_ra8_mstatr_mask_oterr: Ra8MstatrMask = 0x00100000;
pub const k_ra8_mstatr_mask_secerr: Ra8MstatrMask = 0x00200000;
pub const k_ra8_mstatr_mask_ilgcomerr: Ra8MstatrMask = 0x00800000;
pub const k_ra8_mstatr_mask_any_err: Ra8MstatrMask = 0x00B85020;

pub const Ra8MrpscMask = u8;
pub const k_ra8_mrpsc_mask_mhspen: Ra8MrpscMask = 0x01;

pub const Ra8Mrcpc0 = u16;
pub const k_ra8_mrcpc0_key_enable: Ra8Mrcpc0 = 0x8601;
pub const k_ra8_mrcpc0_key_disable: Ra8Mrcpc0 = 0x8600;

pub const Ra8Mrcpc1 = u16;
pub const k_ra8_mrcpc1_key_enable: Ra8Mrcpc1 = 0x6801;
pub const k_ra8_mrcpc1_key_disable: Ra8Mrcpc1 = 0x6800;

pub const Ra8Mrcbprot0 = u16;
pub const k_ra8_mrcbprot0_key_lock: Ra8Mrcbprot0 = 0x8800;
pub const k_ra8_mrcbprot0_key_unlock: Ra8Mrcbprot0 = 0x8801;

pub const Ra8Mrcbprot1 = u16;
pub const k_ra8_mrcbprot1_key_lock: Ra8Mrcbprot1 = 0x4400;
pub const k_ra8_mrcbprot1_key_unlock: Ra8Mrcbprot1 = 0x4401;

pub const Ra8Mrcflr = u16;
pub const k_ra8_mrcflr_key_flush: Ra8Mrcflr = 0xC301;

pub const Ra8Mctrcntr = u16;
pub const k_ra8_mctrcntr_key: Ra8Mctrcntr = 0xA500;
pub const k_ra8_mctrcntr_mask_start: Ra8Mctrcntr = 0x0001;

pub const Ra8MctrlsrMask = u8;
pub const k_ra8_mctrlsr_mask_list_sel: Ra8MctrlsrMask = 0x07;

pub const Ra8MctrstatrMask = u16;
pub const k_ra8_mctrstatr_mask_busy: Ra8MctrstatrMask = 0x0001;
pub const k_ra8_mctrstatr_mask_done: Ra8MctrstatrMask = 0x0004;
pub const k_ra8_mctrstatr_mask_err: Ra8MctrstatrMask = 0x00F8;

pub const Ra8Mcntselr = u8;
pub const k_ra8_mcntselr_sec: Ra8Mcntselr = 1;
pub const k_ra8_mcntselr_oembl: Ra8Mcntselr = 2;
pub const k_ra8_mcntselr_nsec_0: Ra8Mcntselr = 4;
pub const k_ra8_mcntselr_mask: Ra8Mcntselr = 0x07;

pub const Ra8ArcLimits = u32;
pub const k_ra8_arc_sec_max_bits: Ra8ArcLimits = 64;
pub const k_ra8_arc_oembl_max_bits: Ra8ArcLimits = 64;
pub const k_ra8_arc_nsec_single: Ra8ArcLimits = 256;
pub const k_ra8_arc_nsec_multiple: Ra8ArcLimits = 64;
pub const k_ra8_arc_arccs_mask: Ra8ArcLimits = 0x03;
pub const k_ra8_arc_arcns_single: Ra8ArcLimits = 1;

pub const Ra8MaciCmd = u8;
pub const k_ra8_maci_cmd_status_clear: Ra8MaciCmd = 0x50;
pub const k_ra8_maci_cmd_forced_stop: Ra8MaciCmd = 0xB3;
pub const k_ra8_maci_cmd_program: Ra8MaciCmd = 0xE8;
pub const k_ra8_maci_cmd_config_set: Ra8MaciCmd = 0x40;
pub const k_ra8_maci_cmd_word_count_n: Ra8MaciCmd = 0x08;
pub const k_ra8_maci_cmd_increment_counter: Ra8MaciCmd = 0x35;
pub const k_ra8_maci_cmd_read_counter: Ra8MaciCmd = 0x39;
pub const k_ra8_maci_cmd_final: Ra8MaciCmd = 0xD0;

pub const Ra8Msaddr = u32;
pub const k_ra8_msaddr_config_set_startup: Ra8Msaddr = 0x02C9F070;
pub const k_ra8_msaddr_ofs_sas: Ra8Msaddr = 0x02C9F074;

pub const Ra8MramDataConst = u32;
pub const k_ra8_mram_write_size_bytes: Ra8MramDataConst = 32;
pub const k_ra8_mram_block_size_bytes: Ra8MramDataConst = 32;
pub const k_ra8_mram_config_set_word_count: Ra8MramDataConst = 8;
pub const k_ra8_mram_config_set_bytes: Ra8MramDataConst = 16;
pub const k_ra8_mram_arc_max_words: Ra8MramDataConst = 16;

pub inline fn ra8_mram_reg8(off: u16) *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_mram_base_addr + off)));
}

pub inline fn ra8_mram_reg16(off: u16) *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_mram_base_addr + off)));
}

pub inline fn ra8_mram_reg32(off: u16) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_mram_base_addr + off)));
}

pub inline fn ra8_mram_cmd8() *volatile u8 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mram_cmd_base)));
}

pub inline fn ra8_mram_cmd16() *volatile u16 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_mram_cmd_base)));
}

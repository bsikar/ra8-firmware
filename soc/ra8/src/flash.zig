//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `flash` peripheral register definitions and MMIO accessors.

pub const ra8_flash_map_t = usize;
pub const k_ra8_flash_code_start: ra8_flash_map_t = 0x02000000;
pub const k_ra8_flash_code_size: ra8_flash_map_t = 0x00100000;
pub const k_ra8_flash_extra_start: ra8_flash_map_t = 0x02E07600;
pub const k_ra8_flash_extra_size: ra8_flash_map_t = 0x00010400;
pub const k_ra8_flash_gpotp_start: ra8_flash_map_t = 0x02E076A0;
pub const k_ra8_flash_gpotp_size: ra8_flash_map_t = 0x00000060;
pub const k_ra8_flash_extra_locked_start: ra8_flash_map_t = 0x02E17700;
pub const k_ra8_flash_ofs_start: ra8_flash_map_t = 0x02C9F000;
pub const k_ra8_flash_ofs_size: ra8_flash_map_t = 0x00001000;
pub const k_ra8_flash_ofs_arccs_addr: ra8_flash_map_t = 0x02E17932;
pub const k_ra8_flash_ofs_arc_sec_addr: ra8_flash_map_t = 0x02F27E00;
pub const k_ra8_flash_ofs_arc_nsec_addr: ra8_flash_map_t = 0x02F27E08;

pub const ra8_mram_base_addr_t = usize;
pub const k_ra8_mram_base_addr: ra8_mram_base_addr_t = 0x4013C000;
pub const k_ra8_mram_base_addr_ns: ra8_mram_base_addr_t = 0x5013C000;
pub const k_ra8_mram_cmd_base: ra8_mram_base_addr_t = 0x40120000;

pub const ra8_mram_off_t = u16;
pub const k_ra8_mram_off_mrcpfb: ra8_mram_off_t = 0x0000;
pub const k_ra8_mram_off_mrcfreq: ra8_mram_off_t = 0x0004;
pub const k_ra8_mram_off_mrefreq: ra8_mram_off_t = 0x0008;
pub const k_ra8_mram_off_mrcdecc: ra8_mram_off_t = 0x0010;
pub const k_ra8_mram_off_mrcraeint: ra8_mram_off_t = 0x0014;
pub const k_ra8_mram_off_mrcraes: ra8_mram_off_t = 0x0018;
pub const k_ra8_mram_off_mrcrtea: ra8_mram_off_t = 0x001C;
pub const k_ra8_mram_off_mrcrdea: ra8_mram_off_t = 0x0020;
pub const k_ra8_mram_off_mreraint: ra8_mram_off_t = 0x0034;
pub const k_ra8_mram_off_mreraes: ra8_mram_off_t = 0x0038;
pub const k_ra8_mram_off_mrertea: ra8_mram_off_t = 0x003C;
pub const k_ra8_mram_off_mrerdea: ra8_mram_off_t = 0x0040;
pub const k_ra8_mram_off_msar: ra8_mram_off_t = 0x0100;
pub const k_ra8_mram_off_mrezs: ra8_mram_off_t = 0x0400;
pub const k_ra8_mram_off_mrezc: ra8_mram_off_t = 0x0404;
pub const k_ra8_mram_off_mastat: ra8_mram_off_t = 0x2010;
pub const k_ra8_mram_off_mpaeint: ra8_mram_off_t = 0x2014;
pub const k_ra8_mram_off_mrdyie: ra8_mram_off_t = 0x2018;
pub const k_ra8_mram_off_msaddr: ra8_mram_off_t = 0x2030;
pub const k_ra8_mram_off_mcntselr: ra8_mram_off_t = 0x2048;
pub const k_ra8_mram_off_mcntdtr0: ra8_mram_off_t = 0x204C;
pub const k_ra8_mram_off_mcntdtr1: ra8_mram_off_t = 0x2050;
pub const k_ra8_mram_off_mctrcntr: ra8_mram_off_t = 0x2060;
pub const k_ra8_mram_off_mctrlsr: ra8_mram_off_t = 0x2064;
pub const k_ra8_mram_off_mctrstatr: ra8_mram_off_t = 0x206C;
pub const k_ra8_mram_off_mstatr: ra8_mram_off_t = 0x2080;
pub const k_ra8_mram_off_mentryr: ra8_mram_off_t = 0x2084;
pub const k_ra8_mram_off_msuinitr: ra8_mram_off_t = 0x208C;
pub const k_ra8_mram_off_mcmdr: ra8_mram_off_t = 0x20A0;
pub const k_ra8_mram_off_msuasmon: ra8_mram_off_t = 0x20DC;
pub const k_ra8_mram_off_msuacr: ra8_mram_off_t = 0x20E8;
pub const k_ra8_mram_off_mrpsc: ra8_mram_off_t = 0x2800;
pub const k_ra8_mram_off_mrcpc0: ra8_mram_off_t = 0x3000;
pub const k_ra8_mram_off_mrcpc1: ra8_mram_off_t = 0x3004;
pub const k_ra8_mram_off_mrcbprot0: ra8_mram_off_t = 0x3008;
pub const k_ra8_mram_off_mrcbprot1: ra8_mram_off_t = 0x300C;
pub const k_ra8_mram_off_mrcps: ra8_mram_off_t = 0x3010;
pub const k_ra8_mram_off_mrcpaeint: ra8_mram_off_t = 0x3014;
pub const k_ra8_mram_off_mrcpea: ra8_mram_off_t = 0x3018;
pub const k_ra8_mram_off_mrcflr: ra8_mram_off_t = 0x3030;
pub const k_ra8_mram_off_mrceecc: ra8_mram_off_t = 0x3804;

pub const ra8_mrcps_mask_t = u8;
pub const k_ra8_mrcps_mask_prgerrc: ra8_mrcps_mask_t = 0x01;
pub const k_ra8_mrcps_mask_eccerrc: ra8_mrcps_mask_t = 0x02;
pub const k_ra8_mrcps_mask_abufemp: ra8_mrcps_mask_t = 0x20;
pub const k_ra8_mrcps_mask_abuffull: ra8_mrcps_mask_t = 0x40;
pub const k_ra8_mrcps_mask_prgbsyc: ra8_mrcps_mask_t = 0x80;
pub const k_ra8_mrcps_mask_errors: ra8_mrcps_mask_t = 0x03;

pub const ra8_mrceecc_mask_t = u16;
pub const k_ra8_mrceecc_mask_eccen: ra8_mrceecc_mask_t = 0x0001;
pub const k_ra8_mrceecc_key_shift: ra8_mrceecc_mask_t = 0xC000;

pub const ra8_mrcdecc_mask_t = u16;
pub const k_ra8_mrcdecc_mask_dececen: ra8_mrcdecc_mask_t = 0x0002;
pub const k_ra8_mrcdecc_key_shift: ra8_mrcdecc_mask_t = 0x8C00;

pub const ra8_mrcraes_mask_t = u8;
pub const k_ra8_mrcraes_mask_decerrc: ra8_mrcraes_mask_t = 0x01;
pub const k_ra8_mrcraes_mask_tederrc: ra8_mrcraes_mask_t = 0x02;
pub const k_ra8_mrcraes_mask_any: ra8_mrcraes_mask_t = 0x03;

pub const ra8_mrcraeint_mask_t = u8;
pub const k_ra8_mrcraeint_mask_intenbdc: ra8_mrcraeint_mask_t = 0x01;
pub const k_ra8_mrcraeint_mask_intenbtc: ra8_mrcraeint_mask_t = 0x02;

pub const ra8_mrcpaeint_mask_t = u8;
pub const k_ra8_mrcpaeint_mask_mrcaeie: ra8_mrcpaeint_mask_t = 0x80;

pub const ra8_mpaeint_mask_t = u8;
pub const k_ra8_mpaeint_mask_mreaeie: ra8_mpaeint_mask_t = 0x08;
pub const k_ra8_mpaeint_mask_cmdlkie: ra8_mpaeint_mask_t = 0x10;

pub const ra8_mrdyie_mask_t = u8;
pub const k_ra8_mrdyie_mask_mrdyie: ra8_mrdyie_mask_t = 0x01;

pub const ra8_mastat_mask_t = u8;
pub const k_ra8_mastat_mask_mreae: ra8_mastat_mask_t = 0x08;
pub const k_ra8_mastat_mask_cmdlk: ra8_mastat_mask_t = 0x10;

pub const ra8_mrezs_mask_t = u8;
pub const k_ra8_mrezs_mask_whukzf: ra8_mrezs_mask_t = 0x01;
pub const k_ra8_mrezs_mask_whukexe: ra8_mrezs_mask_t = 0x02;

pub const ra8_mrezc_t = u16;
pub const k_ra8_mrezc_full_zero: ra8_mrezc_t = 0xA505;

pub const ra8_mentryr_t = u16;
pub const k_ra8_mentryr_pe_enter: ra8_mentryr_t = 0xAA80;
pub const k_ra8_mentryr_read_mode: ra8_mentryr_t = 0xAA00;
pub const k_ra8_mentryr_mask_pe_mode: ra8_mentryr_t = 0x0080;
pub const k_ra8_mentryr_mask_pcka: ra8_mentryr_t = 0x0040;
pub const k_ra8_mentryr_pe_pause: ra8_mentryr_t = 0xAAC0;
pub const k_ra8_mentryr_pe_resume: ra8_mentryr_t = 0xAA80;

pub const ra8_msuacr_t = u16;
pub const k_ra8_msuacr_key: ra8_msuacr_t = 0x6600;
pub const k_ra8_msuacr_swap_default: ra8_msuacr_t = 0x0000;
pub const k_ra8_msuacr_swap_alternate: ra8_msuacr_t = 0x0001;

pub const ra8_msuasmon_mask_t = u32;
pub const k_ra8_msuasmon_mask_fspr: ra8_msuasmon_mask_t = 0x00008000;
pub const k_ra8_msuasmon_mask_btflg: ra8_msuasmon_mask_t = 0x80000000;

pub const ra8_msuinitr_t = u16;
pub const k_ra8_msuinitr_full_init: ra8_msuinitr_t = 0xAA01;
pub const k_ra8_msuinitr_mask_suinit: ra8_msuinitr_t = 0x0001;

pub const ra8_mcmdr_mask_t = u16;
pub const k_ra8_mcmdr_mask_pcmdr: ra8_mcmdr_mask_t = 0x00FF;
pub const k_ra8_mcmdr_mask_cmdr: ra8_mcmdr_mask_t = 0xFF00;
pub const k_ra8_mcmdr_mask_cmd_progress: ra8_mcmdr_mask_t = 0xFFFF;

pub const ra8_mstatr_mask_t = u32;
pub const k_ra8_mstatr_mask_cfgseterr: ra8_mstatr_mask_t = 0x00000020;
pub const k_ra8_mstatr_mask_prgerr: ra8_mstatr_mask_t = 0x00001000;
pub const k_ra8_mstatr_mask_ilglerr: ra8_mstatr_mask_t = 0x00004000;
pub const k_ra8_mstatr_mask_mrdy: ra8_mstatr_mask_t = 0x00008000;
pub const k_ra8_mstatr_mask_tzferr: ra8_mstatr_mask_t = 0x00080000;
pub const k_ra8_mstatr_mask_oterr: ra8_mstatr_mask_t = 0x00100000;
pub const k_ra8_mstatr_mask_secerr: ra8_mstatr_mask_t = 0x00200000;
pub const k_ra8_mstatr_mask_ilgcomerr: ra8_mstatr_mask_t = 0x00800000;
pub const k_ra8_mstatr_mask_any_err: ra8_mstatr_mask_t = 0x00B85020;

pub const ra8_mrpsc_mask_t = u8;
pub const k_ra8_mrpsc_mask_mhspen: ra8_mrpsc_mask_t = 0x01;

pub const ra8_mrcpc0_t = u16;
pub const k_ra8_mrcpc0_key_enable: ra8_mrcpc0_t = 0x8601;
pub const k_ra8_mrcpc0_key_disable: ra8_mrcpc0_t = 0x8600;

pub const ra8_mrcpc1_t = u16;
pub const k_ra8_mrcpc1_key_enable: ra8_mrcpc1_t = 0x6801;
pub const k_ra8_mrcpc1_key_disable: ra8_mrcpc1_t = 0x6800;

pub const ra8_mrcbprot0_t = u16;
pub const k_ra8_mrcbprot0_key_lock: ra8_mrcbprot0_t = 0x8800;
pub const k_ra8_mrcbprot0_key_unlock: ra8_mrcbprot0_t = 0x8801;

pub const ra8_mrcbprot1_t = u16;
pub const k_ra8_mrcbprot1_key_lock: ra8_mrcbprot1_t = 0x4400;
pub const k_ra8_mrcbprot1_key_unlock: ra8_mrcbprot1_t = 0x4401;

pub const ra8_mrcflr_t = u16;
pub const k_ra8_mrcflr_key_flush: ra8_mrcflr_t = 0xC301;

pub const ra8_mctrcntr_t = u16;
pub const k_ra8_mctrcntr_key: ra8_mctrcntr_t = 0xA500;
pub const k_ra8_mctrcntr_mask_start: ra8_mctrcntr_t = 0x0001;

pub const ra8_mctrlsr_mask_t = u8;
pub const k_ra8_mctrlsr_mask_list_sel: ra8_mctrlsr_mask_t = 0x07;

pub const ra8_mctrstatr_mask_t = u16;
pub const k_ra8_mctrstatr_mask_busy: ra8_mctrstatr_mask_t = 0x0001;
pub const k_ra8_mctrstatr_mask_done: ra8_mctrstatr_mask_t = 0x0004;
pub const k_ra8_mctrstatr_mask_err: ra8_mctrstatr_mask_t = 0x00F8;

pub const ra8_mcntselr_t = u8;
pub const k_ra8_mcntselr_sec: ra8_mcntselr_t = 1;
pub const k_ra8_mcntselr_oembl: ra8_mcntselr_t = 2;
pub const k_ra8_mcntselr_nsec_0: ra8_mcntselr_t = 4;
pub const k_ra8_mcntselr_mask: ra8_mcntselr_t = 0x07;

pub const ra8_arc_limits_t = u32;
pub const k_ra8_arc_sec_max_bits: ra8_arc_limits_t = 64;
pub const k_ra8_arc_oembl_max_bits: ra8_arc_limits_t = 64;
pub const k_ra8_arc_nsec_single: ra8_arc_limits_t = 256;
pub const k_ra8_arc_nsec_multiple: ra8_arc_limits_t = 64;
pub const k_ra8_arc_arccs_mask: ra8_arc_limits_t = 0x03;
pub const k_ra8_arc_arcns_single: ra8_arc_limits_t = 1;

pub const ra8_maci_cmd_t = u8;
pub const k_ra8_maci_cmd_status_clear: ra8_maci_cmd_t = 0x50;
pub const k_ra8_maci_cmd_forced_stop: ra8_maci_cmd_t = 0xB3;
pub const k_ra8_maci_cmd_program: ra8_maci_cmd_t = 0xE8;
pub const k_ra8_maci_cmd_config_set: ra8_maci_cmd_t = 0x40;
pub const k_ra8_maci_cmd_word_count_n: ra8_maci_cmd_t = 0x08;
pub const k_ra8_maci_cmd_increment_counter: ra8_maci_cmd_t = 0x35;
pub const k_ra8_maci_cmd_read_counter: ra8_maci_cmd_t = 0x39;
pub const k_ra8_maci_cmd_final: ra8_maci_cmd_t = 0xD0;

pub const ra8_msaddr_t = u32;
pub const k_ra8_msaddr_config_set_startup: ra8_msaddr_t = 0x02C9F070;
pub const k_ra8_msaddr_ofs_sas: ra8_msaddr_t = 0x02C9F074;

pub const ra8_mram_data_const_t = u32;
pub const k_ra8_mram_write_size_bytes: ra8_mram_data_const_t = 32;
pub const k_ra8_mram_block_size_bytes: ra8_mram_data_const_t = 32;
pub const k_ra8_mram_config_set_word_count: ra8_mram_data_const_t = 8;
pub const k_ra8_mram_config_set_bytes: ra8_mram_data_const_t = 16;
pub const k_ra8_mram_arc_max_words: ra8_mram_data_const_t = 16;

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

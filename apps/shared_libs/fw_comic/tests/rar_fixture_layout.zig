//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Layout constants and memory budgets for the synthetic RAR fixtures.

pub const k_tr_off_high_pos_av: u8 = 7;
pub const k_tr_len_high_pos_av: u8 = 6;
pub const k_tr_len_signature: u8 = 5;

pub const k_t_r4_off_head_size: u8 = 5;
pub const k_t_r4_off_pack_size: u8 = 7;
pub const k_t_r4_off_unp_size: u8 = 11;
pub const k_t_r4_off_host_os: u8 = 15;
pub const k_t_r4_off_ftime: u8 = 20;
pub const k_t_r4_off_unp_ver: u8 = 24;
pub const k_t_r4_off_method: u8 = 25;
pub const k_t_r4_off_name_size: u8 = 26;
pub const k_t_r4_off_attr: u8 = 28;

pub const k_t_r4_type_main: u16 = 0x73;
pub const k_t_r4_type_file: u16 = 0x74;
pub const k_t_r4_type_end: u16 = 0x7B;
pub const k_t_r4_flag_long: u16 = 0x8000;
pub const k_t_r4_unp_ver_20: u16 = 20;
pub const k_t_r4_method_store: u16 = 0x30;
pub const k_t_r4_main_hdr_len: u16 = 13;
pub const k_t_r4_end_hdr_len: u16 = 7;

pub const k_t_vint_payload_mask: u8 = 0x7F;
pub const k_t_vint_shift: u8 = 7;
pub const k_t_vint_more_flag: u8 = 0x80;
pub const k_t_le32_hi_shift: u8 = 24;

pub const k_t_r5_type_end: u8 = 5;
pub const k_t_r5_off_hdr_flags: u8 = 5;

pub const k_t_img2_h: u16 = 5;
pub const k_t_img4_w: u16 = 5;
pub const k_t_img3_h: u16 = 7;
pub const k_t_filler_stride: u16 = 31;
pub const k_t_short_arc_len: u16 = 5;
pub const k_t_backing_len: u16 = 100;
pub const k_t_member_len: u16 = 20;
pub const k_t_off_overrun: u16 = 990;
pub const k_t_off_shortread: u16 = 50;
pub const k_t_extract_buf: u16 = 256;

pub const k_tr_img_count: u32 = 4;
pub const k_tr_page_cap: u32 = 16;
pub const k_tr_name_cap: u32 = 1024;
pub const k_tr_filler: u32 = 100 * 1024;
pub const k_tr_arc_cap: u32 = 256 * 1024;
pub const k_tr_name_buf: u32 = 64;
pub const k_tr_body_max: u32 = 256;

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone `fs_h` entry points and type re-exports for syntax checking.

const types = @import("standalone_fs_types.zig");
const __root = @This();
pub const k_ra8_ok = types.k_ra8_ok;
pub const k_ra8_err_no_mem = types.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = types.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = types.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = types.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = types.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = types.k_ra8_err_not_supported;
pub const k_ra8_err_busy = types.k_ra8_err_busy;
pub const k_ra8_err_exists = types.k_ra8_err_exists;
pub const k_ra8_err_not_empty = types.k_ra8_err_not_empty;
pub const k_ra8_err_access_denied = types.k_ra8_err_access_denied;
pub const k_ra8_err_out_of_range = types.k_ra8_err_out_of_range;
pub const k_ra8_err_protocol_error = types.k_ra8_err_protocol_error;
pub const k_ra8_err_validation_failed = types.k_ra8_err_validation_failed;
pub const k_ra8_err_null_ptr = types.k_ra8_err_null_ptr;
pub const ra8_err_t = types.ra8_err_t;
pub const k_ra8_fs_max_files = types.k_ra8_fs_max_files;
pub const k_ra8_fs_max_mounts = types.k_ra8_fs_max_mounts;
pub const k_ra8_fs_short_name_len = types.k_ra8_fs_short_name_len;
pub const k_ra8_fs_sector_min = types.k_ra8_fs_sector_min;
pub const k_ra8_fs_sector_max = types.k_ra8_fs_sector_max;
pub const k_ra8_fs_dir_entry_bytes = types.k_ra8_fs_dir_entry_bytes;
pub const k_ra8_fs_dir_state_bytes = types.k_ra8_fs_dir_state_bytes;
pub const k_ra8_fs_fat_max_file_bytes = types.k_ra8_fs_fat_max_file_bytes;
pub const k_ra8_fs_mode_read = types.k_ra8_fs_mode_read;
pub const k_ra8_fs_mode_write = types.k_ra8_fs_mode_write;
pub const k_ra8_fs_mode_append = types.k_ra8_fs_mode_append;
pub const ra8_fs_mode_t = types.ra8_fs_mode_t;
pub const k_ra8_fs_attr_read_only = types.k_ra8_fs_attr_read_only;
pub const k_ra8_fs_attr_volume_id = types.k_ra8_fs_attr_volume_id;
pub const k_ra8_fs_attr_directory = types.k_ra8_fs_attr_directory;
pub const k_ra8_fs_attr_archive = types.k_ra8_fs_attr_archive;
pub const k_ra8_fs_attr_lfn = types.k_ra8_fs_attr_lfn;
pub const k_ra8_fs_type_unknown = types.k_ra8_fs_type_unknown;
pub const k_ra8_fs_type_fat12 = types.k_ra8_fs_type_fat12;
pub const k_ra8_fs_type_fat16 = types.k_ra8_fs_type_fat16;
pub const k_ra8_fs_type_fat32 = types.k_ra8_fs_type_fat32;
pub const k_ra8_fs_type_exfat = types.k_ra8_fs_type_exfat;
pub const ra8_fs_type_t = types.ra8_fs_type_t;
pub const ra8_fs_format_opts_t = types.ra8_fs_format_opts_t;
pub const ra8_fs_dirent_t = types.ra8_fs_dirent_t;
pub const ra8_fs_datetime_t = types.ra8_fs_datetime_t;
pub const ra8_fs_timestamp_t = types.ra8_fs_timestamp_t;
pub const ra8_fs_stat_t = types.ra8_fs_stat_t;
pub const ra8_fs_listdir_cb_t = types.ra8_fs_listdir_cb_t;
pub const k_ra8_fs_partition_auto = types.k_ra8_fs_partition_auto;
pub const k_fs_free_unknown = types.k_fs_free_unknown;
pub const k_fs_alloc_slots = types.k_fs_alloc_slots;
pub const k_fs_fsinfo_absent = types.k_fs_fsinfo_absent;
pub const k_fs_cache_empty = types.k_fs_cache_empty;
pub const k_fs_bitmap_unknown = types.k_fs_bitmap_unknown;
pub const k_bpb_off_bytes_per_sec = types.k_bpb_off_bytes_per_sec;
pub const k_bpb_off_sec_per_clus = types.k_bpb_off_sec_per_clus;
pub const k_bpb_off_rsvd_sec_cnt = types.k_bpb_off_rsvd_sec_cnt;
pub const k_bpb_off_num_fats = types.k_bpb_off_num_fats;
pub const k_bpb_off_root_ent_cnt = types.k_bpb_off_root_ent_cnt;
pub const k_bpb_off_tot_sec_16 = types.k_bpb_off_tot_sec_16;
pub const k_bpb_off_fat_sz_16 = types.k_bpb_off_fat_sz_16;
pub const k_bpb_off_tot_sec_32 = types.k_bpb_off_tot_sec_32;
pub const k_bpb_off_fat_sz_32 = types.k_bpb_off_fat_sz_32;
pub const k_bpb_off_root_clus = types.k_bpb_off_root_clus;
pub const k_bpb_off_signature_lo = types.k_bpb_off_signature_lo;
pub const k_bpb_off_signature_hi = types.k_bpb_off_signature_hi;
pub const k_dir_off_name = types.k_dir_off_name;
pub const k_dir_off_attr = types.k_dir_off_attr;
pub const k_dir_off_ntres = types.k_dir_off_ntres;
pub const k_dir_off_fst_clus_hi = types.k_dir_off_fst_clus_hi;
pub const k_dir_off_fst_clus_lo = types.k_dir_off_fst_clus_lo;
pub const k_dir_off_file_size = types.k_dir_off_file_size;
pub const k_dir_name_field_len = types.k_dir_name_field_len;
pub const k_ntres_base_lower = types.k_ntres_base_lower;
pub const k_ntres_ext_lower = types.k_ntres_ext_lower;
pub const k_dir_marker_free_perm = types.k_dir_marker_free_perm;
pub const k_dir_marker_free_used = types.k_dir_marker_free_used;
pub const k_dir_marker_kanji_e5 = types.k_dir_marker_kanji_e5;
pub const k_dir_marker_dot = types.k_dir_marker_dot;
pub const k_bpb_sig_lo = types.k_bpb_sig_lo;
pub const k_bpb_sig_hi = types.k_bpb_sig_hi;
pub const k_mbr_off_part0_type = types.k_mbr_off_part0_type;
pub const k_mbr_off_part0_lba = types.k_mbr_off_part0_lba;
pub const k_mbr_part_entry_stride = types.k_mbr_part_entry_stride;
pub const k_mbr_part_entry_count = types.k_mbr_part_entry_count;
pub const k_gpt_part_type_protective = types.k_gpt_part_type_protective;
pub const k_gpt_header_lba = types.k_gpt_header_lba;
pub const k_gpt_off_entry_lba = types.k_gpt_off_entry_lba;
pub const k_gpt_off_entry_count = types.k_gpt_off_entry_count;
pub const k_gpt_off_entry_size = types.k_gpt_off_entry_size;
pub const k_gpt_entry_bytes = types.k_gpt_entry_bytes;
pub const k_gpt_entry_scan_max = types.k_gpt_entry_scan_max;
pub const k_gpt_entry_off_first_lba = types.k_gpt_entry_off_first_lba;
pub const k_gpt_guid_len = types.k_gpt_guid_len;
pub const k_exfat_off_fsname = types.k_exfat_off_fsname;
pub const k_exfat_off_fat_lba = types.k_exfat_off_fat_lba;
pub const k_exfat_off_fat_len = types.k_exfat_off_fat_len;
pub const k_exfat_off_heap_lba = types.k_exfat_off_heap_lba;
pub const k_exfat_off_clus_count = types.k_exfat_off_clus_count;
pub const k_exfat_off_root_clus = types.k_exfat_off_root_clus;
pub const k_exfat_off_bps_shift = types.k_exfat_off_bps_shift;
pub const k_exfat_off_spc_shift = types.k_exfat_off_spc_shift;
pub const k_exfat_off_num_fats = types.k_exfat_off_num_fats;
pub const k_exfat_strm_off_flags = types.k_exfat_strm_off_flags;
pub const k_exfat_strm_off_nlen = types.k_exfat_strm_off_nlen;
pub const k_exfat_strm_off_clus = types.k_exfat_strm_off_clus;
pub const k_exfat_strm_off_dlen = types.k_exfat_strm_off_dlen;
pub const k_exfat_name_off = types.k_exfat_name_off;
pub const k_exfat_upc_off_csum = types.k_exfat_upc_off_csum;
pub const k_exfat_entry_eod = types.k_exfat_entry_eod;
pub const k_exfat_entry_bitmap = types.k_exfat_entry_bitmap;
pub const k_exfat_entry_file = types.k_exfat_entry_file;
pub const k_exfat_entry_stream = types.k_exfat_entry_stream;
pub const k_exfat_entry_name = types.k_exfat_entry_name;
pub const k_exfat_secflag_no_fat = types.k_exfat_secflag_no_fat;
pub const k_exfat_secflag_poss = types.k_exfat_secflag_poss;
pub const k_exfat_secflag_alloc = types.k_exfat_secflag_alloc;
pub const k_exfat_attr_read_only = types.k_exfat_attr_read_only;
pub const k_exfat_attr_directory = types.k_exfat_attr_directory;
pub const k_exfat_attr_archive = types.k_exfat_attr_archive;
pub const k_exfat_fsname_len = types.k_exfat_fsname_len;
pub const k_exfat_name_per_entry = types.k_exfat_name_per_entry;
pub const k_exfat_entry_bytes = types.k_exfat_entry_bytes;
pub const k_exfat_bps_shift_min = types.k_exfat_bps_shift_min;
pub const k_exfat_bps_shift_max = types.k_exfat_bps_shift_max;
pub const k_exfat_scan_limit = types.k_exfat_scan_limit;
pub const k_exfat_name_cap = types.k_exfat_name_cap;
pub const k_exfat_name_u8_cap = types.k_exfat_name_u8_cap;
pub const k_exfat_upc_words = types.k_exfat_upc_words;
pub const k_exfat_upc_run_tag = types.k_exfat_upc_run_tag;
pub const k_exfat_csum_hi_bit = types.k_exfat_csum_hi_bit;
pub const k_exfat_off_file_secnt = types.k_exfat_off_file_secnt;
pub const k_exfat_off_file_csum = types.k_exfat_off_file_csum;
pub const k_exfat_off_file_attr = types.k_exfat_off_file_attr;
pub const k_exfat_off_strm_hash = types.k_exfat_off_strm_hash;
pub const k_exfat_off_strm_valid = types.k_exfat_off_strm_valid;
pub const k_exfat_bit_mask = types.k_exfat_bit_mask;
pub const k_exfat_bit_shift = types.k_exfat_bit_shift;
pub const k_exfat_inuse_bit = types.k_exfat_inuse_bit;
pub const k_exfat_max_set_bytes = types.k_exfat_max_set_bytes;
pub const k_exfat_path_depth = types.k_exfat_path_depth;
pub const k_exfat_dir_grow_max = types.k_exfat_dir_grow_max;
pub const k_exfat_foff_jump = types.k_exfat_foff_jump;
pub const k_exfat_foff_part_off = types.k_exfat_foff_part_off;
pub const k_exfat_foff_vol_len = types.k_exfat_foff_vol_len;
pub const k_exfat_foff_serial = types.k_exfat_foff_serial;
pub const k_exfat_foff_fs_rev = types.k_exfat_foff_fs_rev;
pub const k_exfat_foff_drive = types.k_exfat_foff_drive;
pub const k_exfat_foff_percent = types.k_exfat_foff_percent;
pub const k_exfat_foff_ext_sig = types.k_exfat_foff_ext_sig;
pub const k_exfat_foff_boot_sig = types.k_exfat_foff_boot_sig;
pub const k_exfat_de_second = types.k_exfat_de_second;
pub const k_exfat_de_third = types.k_exfat_de_third;
pub const k_exfat_de_first_clus = types.k_exfat_de_first_clus;
pub const k_exfat_de_data_len = types.k_exfat_de_data_len;
pub const k_exfat_de_upc_csum = types.k_exfat_de_upc_csum;
pub const k_exfat_de_lbl_cnt = types.k_exfat_de_lbl_cnt;
pub const k_exfat_de_lbl_name = types.k_exfat_de_lbl_name;
pub const k_exfat_entry_upcase = types.k_exfat_entry_upcase;
pub const k_exfat_entry_label = types.k_exfat_entry_label;
pub const k_exfat_fmt_jump0 = types.k_exfat_fmt_jump0;
pub const k_exfat_fmt_jump1 = types.k_exfat_fmt_jump1;
pub const k_exfat_fmt_jump2 = types.k_exfat_fmt_jump2;
pub const k_exfat_fmt_fs_rev = types.k_exfat_fmt_fs_rev;
pub const k_exfat_fmt_drive = types.k_exfat_fmt_drive;
pub const k_exfat_fmt_percent = types.k_exfat_fmt_percent;
pub const k_exfat_fmt_boot_sig = types.k_exfat_fmt_boot_sig;
pub const k_exfat_fmt_ext_sig = types.k_exfat_fmt_ext_sig;
pub const k_exfat_fmt_fat_media = types.k_exfat_fmt_fat_media;
pub const k_exfat_fmt_fat_eoc = types.k_exfat_fmt_fat_eoc;
pub const k_exfat_fmt_first_clus = types.k_exfat_fmt_first_clus;
pub const k_exfat_fmt_num_fats = types.k_exfat_fmt_num_fats;
pub const k_exfat_fmt_boot_secs = types.k_exfat_fmt_boot_secs;
pub const k_exfat_fmt_backup_lba = types.k_exfat_fmt_backup_lba;
pub const k_exfat_fmt_ext_first = types.k_exfat_fmt_ext_first;
pub const k_exfat_fmt_ext_count = types.k_exfat_fmt_ext_count;
pub const k_exfat_fmt_oem_lba = types.k_exfat_fmt_oem_lba;
pub const k_exfat_fmt_resv_lba = types.k_exfat_fmt_resv_lba;
pub const k_exfat_fmt_csum_lba = types.k_exfat_fmt_csum_lba;
pub const k_exfat_fmt_csum_skip0 = types.k_exfat_fmt_csum_skip0;
pub const k_exfat_fmt_csum_skip2 = types.k_exfat_fmt_csum_skip2;
pub const k_exfat_fmt_csum_hibit = types.k_exfat_fmt_csum_hibit;
pub const k_exfat_fmt_min_sectors = types.k_exfat_fmt_min_sectors;
pub const k_exfat_fmt_thr_256m = types.k_exfat_fmt_thr_256m;
pub const k_exfat_fmt_thr_32g = types.k_exfat_fmt_thr_32g;
pub const k_exfat_fmt_thr_256g = types.k_exfat_fmt_thr_256g;
pub const k_exfat_fmt_clus_4k = types.k_exfat_fmt_clus_4k;
pub const k_exfat_fmt_clus_32k = types.k_exfat_fmt_clus_32k;
pub const k_exfat_fmt_clus_128k = types.k_exfat_fmt_clus_128k;
pub const k_exfat_fmt_clus_256k = types.k_exfat_fmt_clus_256k;
pub const k_exfat_fmt_geom_iters = types.k_exfat_fmt_geom_iters;
pub const k_exfat_fmt_upc_std_bytes = types.k_exfat_fmt_upc_std_bytes;
pub const k_exfat_fmt_part_align = types.k_exfat_fmt_part_align;
pub const k_exfat_fmt_serial = types.k_exfat_fmt_serial;
pub const k_exfat_fmt_label_max = types.k_exfat_fmt_label_max;
pub const k_exfat_fmt_byte_bits = types.k_exfat_fmt_byte_bits;
pub const k_exfat_fmt_byte_full = types.k_exfat_fmt_byte_full;
pub const k_mbr_fmt_disk_sig_off = types.k_mbr_fmt_disk_sig_off;
pub const k_mbr_fmt_part0_off = types.k_mbr_fmt_part0_off;
pub const k_mbr_fmt_pe_boot = types.k_mbr_fmt_pe_boot;
pub const k_mbr_fmt_pe_chs_start = types.k_mbr_fmt_pe_chs_start;
pub const k_mbr_fmt_pe_type = types.k_mbr_fmt_pe_type;
pub const k_mbr_fmt_pe_chs_end = types.k_mbr_fmt_pe_chs_end;
pub const k_mbr_fmt_pe_lba = types.k_mbr_fmt_pe_lba;
pub const k_mbr_fmt_pe_nsect = types.k_mbr_fmt_pe_nsect;
pub const k_mbr_fmt_boot_none = types.k_mbr_fmt_boot_none;
pub const k_mbr_fmt_type_exfat = types.k_mbr_fmt_type_exfat;
pub const k_mbr_fmt_chs_heads = types.k_mbr_fmt_chs_heads;
pub const k_mbr_fmt_chs_spt = types.k_mbr_fmt_chs_spt;
pub const k_mbr_fmt_chs_max = types.k_mbr_fmt_chs_max;
pub const k_mbr_fmt_chs_ovf_h = types.k_mbr_fmt_chs_ovf_h;
pub const k_mbr_fmt_chs_ovf_m = types.k_mbr_fmt_chs_ovf_m;
pub const k_mbr_fmt_chs_ovf_l = types.k_mbr_fmt_chs_ovf_l;
pub const k_mbr_fmt_chs_sec_mask = types.k_mbr_fmt_chs_sec_mask;
pub const k_mbr_fmt_chs_cyl_hi_mask = types.k_mbr_fmt_chs_cyl_hi_mask;
pub const k_mbr_fmt_chs_cyl_hi_shift = types.k_mbr_fmt_chs_cyl_hi_shift;
pub const k_mbr_fmt_disk_sig_base = types.k_mbr_fmt_disk_sig_base;
pub const k_cluster_first_data = types.k_cluster_first_data;
pub const k_cluster_eoc_min_fat12 = types.k_cluster_eoc_min_fat12;
pub const k_cluster_eoc_min_fat16 = types.k_cluster_eoc_min_fat16;
pub const k_cluster_eoc_min_fat32 = types.k_cluster_eoc_min_fat32;
pub const k_cluster_mask_fat32 = types.k_cluster_mask_fat32;
pub const k_cluster_eoc_min_exfat = types.k_cluster_eoc_min_exfat;
pub const k_cluster_eoc_write_fat12 = types.k_cluster_eoc_write_fat12;
pub const k_cluster_eoc_write_fat16 = types.k_cluster_eoc_write_fat16;
pub const k_cluster_eoc_write_fat32 = types.k_cluster_eoc_write_fat32;
pub const k_cluster_eoc_write_exfat = types.k_cluster_eoc_write_exfat;
pub const k_cluster_free = types.k_cluster_free;
pub const k_cluster_count_fat12_max = types.k_cluster_count_fat12_max;
pub const k_cluster_count_fat16_max = types.k_cluster_count_fat16_max;
pub const k_fat12_value_mask = types.k_fat12_value_mask;
pub const k_fat12_low_nibble_mask = types.k_fat12_low_nibble_mask;
pub const k_fat12_high_nibble_mask = types.k_fat12_high_nibble_mask;
pub const k_fmt_off_jmp0 = types.k_fmt_off_jmp0;
pub const k_fmt_off_jmp1 = types.k_fmt_off_jmp1;
pub const k_fmt_off_jmp2 = types.k_fmt_off_jmp2;
pub const k_fmt_off_oem = types.k_fmt_off_oem;
pub const k_fmt_off_media = types.k_fmt_off_media;
pub const k_fmt_off_sec_per_trk = types.k_fmt_off_sec_per_trk;
pub const k_fmt_off_num_heads = types.k_fmt_off_num_heads;
pub const k_fmt_off_f16_drvnum = types.k_fmt_off_f16_drvnum;
pub const k_fmt_off_f16_bootsig = types.k_fmt_off_f16_bootsig;
pub const k_fmt_off_f16_volid = types.k_fmt_off_f16_volid;
pub const k_fmt_off_f16_label = types.k_fmt_off_f16_label;
pub const k_fmt_off_f16_fstype = types.k_fmt_off_f16_fstype;
pub const k_fmt_off_f32_fsinfo = types.k_fmt_off_f32_fsinfo;
pub const k_fmt_off_f32_bkboot = types.k_fmt_off_f32_bkboot;
pub const k_fmt_off_f32_drvnum = types.k_fmt_off_f32_drvnum;
pub const k_fmt_off_f32_bootsig = types.k_fmt_off_f32_bootsig;
pub const k_fmt_off_f32_volid = types.k_fmt_off_f32_volid;
pub const k_fmt_off_f32_label = types.k_fmt_off_f32_label;
pub const k_fmt_off_f32_fstype = types.k_fmt_off_f32_fstype;
pub const k_fmt_fsi_off_lead = types.k_fmt_fsi_off_lead;
pub const k_fmt_fsi_off_struct = types.k_fmt_fsi_off_struct;
pub const k_fmt_fsi_off_free = types.k_fmt_fsi_off_free;
pub const k_fmt_fsi_off_nxtfree = types.k_fmt_fsi_off_nxtfree;
pub const k_fmt_fsi_off_trail = types.k_fmt_fsi_off_trail;
pub const k_fmt_jmp_byte0 = types.k_fmt_jmp_byte0;
pub const k_fmt_jmp_byte1 = types.k_fmt_jmp_byte1;
pub const k_fmt_jmp_byte2 = types.k_fmt_jmp_byte2;
pub const k_fmt_media_fixed = types.k_fmt_media_fixed;
pub const k_fmt_drvnum_hd = types.k_fmt_drvnum_hd;
pub const k_fmt_ext_bootsig = types.k_fmt_ext_bootsig;
pub const k_fmt_sec_per_trk = types.k_fmt_sec_per_trk;
pub const k_fmt_num_heads = types.k_fmt_num_heads;
pub const k_fmt_num_fats = types.k_fmt_num_fats;
pub const k_fmt_root_ents_f16 = types.k_fmt_root_ents_f16;
pub const k_fmt_resv_f16 = types.k_fmt_resv_f16;
pub const k_fmt_resv_f32 = types.k_fmt_resv_f32;
pub const k_fmt_root_clus_f32 = types.k_fmt_root_clus_f32;
pub const k_fmt_fsinfo_sector = types.k_fmt_fsinfo_sector;
pub const k_fmt_bkboot_sector = types.k_fmt_bkboot_sector;
pub const k_fmt_volid_base = types.k_fmt_volid_base;
pub const k_fmt_fsi_lead_sig = types.k_fmt_fsi_lead_sig;
pub const k_fmt_fsi_struct_sig = types.k_fmt_fsi_struct_sig;
pub const k_fmt_fsi_trail_sig = types.k_fmt_fsi_trail_sig;
pub const k_fmt_label_len = types.k_fmt_label_len;
pub const k_fmt_spc_max = types.k_fmt_spc_max;
pub const k_fmt_fat32_entry_bytes = types.k_fmt_fat32_entry_bytes;
pub const k_fmt_fat16_entry_bytes = types.k_fmt_fat16_entry_bytes;
pub const k_fmt_fat32_clus_cap = types.k_fmt_fat32_clus_cap;
pub const k_fmt_fsi_unknown = types.k_fmt_fsi_unknown;
pub const k_fmt_fat32_nxt_free = types.k_fmt_fat32_nxt_free;
pub const k_fmt_f32_thr_260m = types.k_fmt_f32_thr_260m;
pub const k_fmt_f32_thr_8g = types.k_fmt_f32_thr_8g;
pub const k_fmt_f32_thr_16g = types.k_fmt_f32_thr_16g;
pub const k_fmt_f32_thr_32g = types.k_fmt_f32_thr_32g;
pub const k_fmt_f32_clus_512b = types.k_fmt_f32_clus_512b;
pub const k_fmt_f32_clus_4k = types.k_fmt_f32_clus_4k;
pub const k_fmt_f32_clus_8k = types.k_fmt_f32_clus_8k;
pub const k_fmt_f32_clus_16k = types.k_fmt_f32_clus_16k;
pub const k_fmt_f32_clus_32k = types.k_fmt_f32_clus_32k;
pub const k_byte_mask = types.k_byte_mask;
pub const k_word_mask = types.k_word_mask;
pub const k_max_8_3_name = types.k_max_8_3_name;
pub const k_filename_base_len = types.k_filename_base_len;
pub const k_filename_ext_len = types.k_filename_ext_len;
pub const dir_walk_t = types.dir_walk_t;
pub const dir_loc_t = types.dir_loc_t;
pub const k_lfn_off_seq = types.k_lfn_off_seq;
pub const k_lfn_off_checksum = types.k_lfn_off_checksum;
pub const k_lfn_seq_order_mask = types.k_lfn_seq_order_mask;
pub const k_lfn_seq_last = types.k_lfn_seq_last;
pub const k_lfn_chars_per_ent = types.k_lfn_chars_per_ent;
pub const k_lfn_max_entries = types.k_lfn_max_entries;
pub const k_lfn_utf8_cap = types.k_lfn_utf8_cap;
pub const k_lfn_unicode_pad = types.k_lfn_unicode_pad;
pub const k_lfn_write_max = types.k_lfn_write_max;
pub const k_lfn_erase_max = types.k_lfn_erase_max;
pub const k_lfn_alias_tail_max = types.k_lfn_alias_tail_max;
pub const k_name_kind_invalid = types.k_name_kind_invalid;
pub const k_name_kind_short = types.k_name_kind_short;
pub const k_name_kind_long = types.k_name_kind_long;
pub const ra8_fs_name_kind_t = types.ra8_fs_name_kind_t;
pub const dir_pos_t = types.dir_pos_t;
pub const dir_slot_t = types.dir_slot_t;
pub const dir_target_t = types.dir_target_t;
pub const dir_insert_t = types.dir_insert_t;
pub const exfat_cursor_t = types.exfat_cursor_t;
pub const k_exfat_set_max_entries = types.k_exfat_set_max_entries;
pub const k_exfat_set_writable = types.k_exfat_set_writable;
pub const k_exfat_set_min_entries = types.k_exfat_set_min_entries;
pub const exfat_setpos_t = types.exfat_setpos_t;
pub const k_dir_off_crt_time_tenth = types.k_dir_off_crt_time_tenth;
pub const k_dir_off_crt_time = types.k_dir_off_crt_time;
pub const k_dir_off_crt_date = types.k_dir_off_crt_date;
pub const k_dir_off_lst_acc_date = types.k_dir_off_lst_acc_date;
pub const k_dir_off_wrt_time = types.k_dir_off_wrt_time;
pub const k_dir_off_wrt_date = types.k_dir_off_wrt_date;
pub const k_exfat_off_file_ctime = types.k_exfat_off_file_ctime;
pub const k_exfat_off_file_mtime = types.k_exfat_off_file_mtime;
pub const k_exfat_off_file_atime = types.k_exfat_off_file_atime;
pub const k_exfat_off_file_c10ms = types.k_exfat_off_file_c10ms;
pub const k_exfat_off_file_m10ms = types.k_exfat_off_file_m10ms;
pub const k_exfat_off_file_cutc = types.k_exfat_off_file_cutc;
pub const k_exfat_off_file_mutc = types.k_exfat_off_file_mutc;
pub const k_exfat_off_file_autc = types.k_exfat_off_file_autc;
pub const k_fs_time_epoch_year = types.k_fs_time_epoch_year;
pub const k_fs_time_year_max = types.k_fs_time_year_max;
pub const k_fs_time_month_min = types.k_fs_time_month_min;
pub const k_fs_time_month_max = types.k_fs_time_month_max;
pub const k_fs_time_day_min = types.k_fs_time_day_min;
pub const k_fs_time_day_max = types.k_fs_time_day_max;
pub const k_fs_time_hour_max = types.k_fs_time_hour_max;
pub const k_fs_time_minute_max = types.k_fs_time_minute_max;
pub const k_fs_time_second_max = types.k_fs_time_second_max;
pub const k_fs_time_centi_max = types.k_fs_time_centi_max;
pub const k_fs_date_shift_year = types.k_fs_date_shift_year;
pub const k_fs_date_shift_month = types.k_fs_date_shift_month;
pub const k_fs_time_shift_hour = types.k_fs_time_shift_hour;
pub const k_fs_time_shift_minute = types.k_fs_time_shift_minute;
pub const k_fs_time_second_div = types.k_fs_time_second_div;
pub const k_fs_xf_shift_date = types.k_fs_xf_shift_date;
pub const k_fs_xf_shift_month = types.k_fs_xf_shift_month;
pub const k_fs_xf_shift_year = types.k_fs_xf_shift_year;
pub const k_fs_centi_per_second = types.k_fs_centi_per_second;
pub const k_fs_utc_step_min = types.k_fs_utc_step_min;
pub const k_fs_utc_valid_bit = types.k_fs_utc_valid_bit;
pub const k_fs_utc_field_mask = types.k_fs_utc_field_mask;
pub const k_fs_utc_unknown = types.k_fs_utc_unknown;
pub const k_fs_utc_span_min = types.k_fs_utc_span_min;
pub const k_fs_utc_span_max = types.k_fs_utc_span_max;
pub const k_utf_byte_mask = types.k_utf_byte_mask;
pub const k_utf_byte_shift = types.k_utf_byte_shift;
pub const ra8_fs_space_t = types.ra8_fs_space_t;
pub const k_ra8_fs_attr_settable = types.k_ra8_fs_attr_settable;
pub const k_ra8_fs_check_unknown = types.k_ra8_fs_check_unknown;
pub const k_ra8_fs_check_fault_bad_fat_value = types.k_ra8_fs_check_fault_bad_fat_value;
pub const k_ra8_fs_check_fault_crosslink = types.k_ra8_fs_check_fault_crosslink;
pub const k_ra8_fs_check_fault_lost_cluster = types.k_ra8_fs_check_fault_lost_cluster;
pub const k_ra8_fs_check_fault_bad_chain = types.k_ra8_fs_check_fault_bad_chain;
pub const k_ra8_fs_check_fault_bad_dir_entry = types.k_ra8_fs_check_fault_bad_dir_entry;
pub const k_ra8_fs_check_fault_bad_set_checksum = types.k_ra8_fs_check_fault_bad_set_checksum;
pub const k_ra8_fs_check_fault_bad_name_hash = types.k_ra8_fs_check_fault_bad_name_hash;
pub const k_ra8_fs_check_fault_bitmap_ref_unset = types.k_ra8_fs_check_fault_bitmap_ref_unset;
pub const k_ra8_fs_check_fault_free_count_bad = types.k_ra8_fs_check_fault_free_count_bad;
pub const k_ra8_fs_check_fault_scan_truncated = types.k_ra8_fs_check_fault_scan_truncated;
pub const ra8_fs_check_fault_kind_t = types.ra8_fs_check_fault_kind_t;
pub const ra8_fs_check_report_t = types.ra8_fs_check_report_t;
pub const k_ra8_fs_check_max_dirs = types.k_ra8_fs_check_max_dirs;
pub const fat_dir_stack_t = types.fat_dir_stack_t;
pub const ra8_fs_backend_t = extern struct {
    read_block: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) ra8_err_t,
    write_block: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) ra8_err_t,
    get_capacity: ?*const fn (ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) ra8_err_t,
    erase_blocks: ?*const fn (ctx: ?*anyopaque, lba: u64, count: u64) callconv(.c) ra8_err_t,
    ctx: ?*anyopaque,
    pub const ra8_fs_format = __root.ra8_fs_format;
    pub const ra8_fs_probe = __root.ra8_fs_probe;
    pub const ra8_fs_mount = __root.ra8_fs_mount;
    pub const ra8_fs_mount_partition = __root.ra8_fs_mount_partition;
    pub const priv_exfat_format = __root.priv_exfat_format;
    pub const priv_exfat_write_upcase = __root.priv_exfat_write_upcase;
    pub const priv_fmt_clear_region = __root.priv_fmt_clear_region;
    pub const priv_fmt_emit_volume = __root.priv_fmt_emit_volume;
    pub const format = __root.ra8_fs_format;
    pub const probe = __root.ra8_fs_probe;
    pub const mount = __root.ra8_fs_mount;
    pub const partition = __root.ra8_fs_mount_partition;
    pub const upcase = __root.priv_exfat_write_upcase;
    pub const region = __root.priv_fmt_clear_region;
    pub const volume = __root.priv_fmt_emit_volume;
};
pub const ra8_fs_mount_t = extern struct {
    backend: ra8_fs_backend_t,
    type: ra8_fs_type_t,
    bytes_per_sector: u32,
    sectors_per_cluster: u32,
    reserved_sectors: u32,
    num_fats: u32,
    root_entries: u32,
    total_sectors: u64,
    fat_size_sectors: u32,
    root_cluster: u32,
    first_fat_lba: u64,
    first_root_lba: u64,
    first_data_lba: u64,
    count_of_clusters: u32,
    partition_base_lba: u64,
    in_use: u8,
    exfat_upcase_ok: u8,
    pub const ra8_fs_unmount = __root.ra8_fs_unmount;
    pub const ra8_fs_open = __root.ra8_fs_open;
    pub const ra8_fs_write_file = __root.ra8_fs_write_file;
    pub const ra8_fs_stat = __root.ra8_fs_stat;
    pub const ra8_fs_listdir = __root.ra8_fs_listdir;
    pub const ra8_fs_dir_open = __root.ra8_fs_dir_open;
    pub const ra8_fs_unlink = __root.ra8_fs_unlink;
    pub const ra8_fs_rename = __root.ra8_fs_rename;
    pub const ra8_fs_mkdir = __root.ra8_fs_mkdir;
    pub const ra8_fs_rmdir = __root.ra8_fs_rmdir;
    pub const priv_alloc_state_bind = __root.priv_alloc_state_bind;
    pub const priv_alloc_state_release = __root.priv_alloc_state_release;
    pub const priv_fat_sector_read = __root.priv_fat_sector_read;
    pub const priv_fat_sector_wrote = __root.priv_fat_sector_wrote;
    pub const priv_alloc_hint_get = __root.priv_alloc_hint_get;
    pub const priv_alloc_hint_set = __root.priv_alloc_hint_set;
    pub const priv_alloc_hint_lower = __root.priv_alloc_hint_lower;
    pub const priv_free_count_took = __root.priv_free_count_took;
    pub const priv_free_count_gave = __root.priv_free_count_gave;
    pub const priv_free_count_peek = __root.priv_free_count_peek;
    pub const priv_free_count_cache = __root.priv_free_count_cache;
    pub const priv_fsinfo_seed = __root.priv_fsinfo_seed;
    pub const priv_fsinfo_flush = __root.priv_fsinfo_flush;
    pub const priv_exfat_bitmap_lba = __root.priv_exfat_bitmap_lba;
    pub const priv_bps = __root.priv_bps;
    pub const priv_cluster_bytes = __root.priv_cluster_bytes;
    pub const priv_dir_eps = __root.priv_dir_eps;
    pub const priv_exfat_dir_root = __root.priv_exfat_dir_root;
    pub const priv_exfat_dir_from_set = __root.priv_exfat_dir_from_set;
    pub const priv_exfat_step_cluster = __root.priv_exfat_step_cluster;
    pub const priv_exfat_resolve_parent = __root.priv_exfat_resolve_parent;
    pub const priv_exfat_resolve_dir = __root.priv_exfat_resolve_dir;
    pub const priv_exfat_lookup = __root.priv_exfat_lookup;
    pub const priv_exfat_mkdir = __root.priv_exfat_mkdir;
    pub const priv_exfat_rmdir = __root.priv_exfat_rmdir;
    pub const priv_exfat_bitmap_clear = __root.priv_exfat_bitmap_clear;
    pub const priv_exfat_zero_cluster = __root.priv_exfat_zero_cluster;
    pub const priv_exfat_seal_cluster = __root.priv_exfat_seal_cluster;
    pub const priv_exfat_find_dir_space = __root.priv_exfat_find_dir_space;
    pub const priv_exfat_drop_set = __root.priv_exfat_drop_set;
    pub const priv_exfat_unlink_at = __root.priv_exfat_unlink_at;
    pub const priv_exfat_get_label = __root.priv_exfat_get_label;
    pub const priv_exfat_set_label = __root.priv_exfat_set_label;
    pub const priv_exfat_bitmap_test = __root.priv_exfat_bitmap_test;
    pub const internal_exfat_put_entry = __root.internal_exfat_put_entry;
    pub const priv_exfat_bitmap_scan = __root.priv_exfat_bitmap_scan;
    pub const priv_exfat_bitmap_mark = __root.priv_exfat_bitmap_mark;
    pub const priv_exfat_grow_dir = __root.priv_exfat_grow_dir;
    pub const priv_exfat_find_set = __root.priv_exfat_find_set;
    pub const priv_exfat_free_clusters = __root.priv_exfat_free_clusters;
    pub const priv_exfat_link = __root.priv_exfat_link;
    pub const priv_exfat_open_write = __root.priv_exfat_open_write;
    pub const priv_gpt_locate_volume = __root.priv_gpt_locate_volume;
    pub const priv_gpt_locate_partition = __root.priv_gpt_locate_partition;
    pub const priv_dir_find_free_run = __root.priv_dir_find_free_run;
    pub const priv_dir_reserve = __root.priv_dir_reserve;
    pub const priv_dir_commit = __root.priv_dir_commit;
    pub const priv_dir_lookup_any = __root.priv_dir_lookup_any;
    pub const priv_dir_erase_chain = __root.priv_dir_erase_chain;
    pub const priv_alloc_cluster = __root.priv_alloc_cluster;
    pub const priv_alloc_eoc_cluster = __root.priv_alloc_eoc_cluster;
    pub const priv_cluster_to_lba = __root.priv_cluster_to_lba;
    pub const priv_dir_find = __root.priv_dir_find;
    pub const priv_dir_find_long = __root.priv_dir_find_long;
    pub const priv_dir_walk_init_loc = __root.priv_dir_walk_init_loc;
    pub const priv_dir_walk_next_sector = __root.priv_dir_walk_next_sector;
    pub const priv_eoc_write = __root.priv_eoc_write;
    pub const priv_exfat_bmp_switch = __root.priv_exfat_bmp_switch;
    pub const priv_exfat_find = __root.priv_exfat_find;
    pub const priv_exfat_find_bitmap = __root.priv_exfat_find_bitmap;
    pub const priv_exfat_listdir = __root.priv_exfat_listdir;
    pub const priv_exfat_dir_next = __root.priv_exfat_dir_next;
    pub const priv_exfat_name_to_units = __root.priv_exfat_name_to_units;
    pub const priv_exfat_needle_units = __root.priv_exfat_needle_units;
    pub const priv_exfat_next_entry = __root.priv_exfat_next_entry;
    pub const priv_exfat_open = __root.priv_exfat_open;
    pub const priv_exfat_rename = __root.priv_exfat_rename;
    pub const priv_exfat_unlink = __root.priv_exfat_unlink;
    pub const priv_exfat_upcase_verify = __root.priv_exfat_upcase_verify;
    pub const priv_exfat_write_dir_set = __root.priv_exfat_write_dir_set;
    pub const priv_fat_get = __root.priv_fat_get;
    pub const priv_fat_set = __root.priv_fat_set;
    pub const priv_free_chain = __root.priv_free_chain;
    pub const priv_is_eoc = __root.priv_is_eoc;
    pub const priv_open_locked = __root.priv_open_locked;
    pub const priv_parse_bpb_into_mount = __root.priv_parse_bpb_into_mount;
    pub const priv_parse_volume = __root.priv_parse_volume;
    pub const priv_read_sector = __root.priv_read_sector;
    pub const priv_resolve_dir = __root.priv_resolve_dir;
    pub const priv_resolve_parent = __root.priv_resolve_parent;
    pub const priv_write_into_sector = __root.priv_write_into_sector;
    pub const priv_write_sector = __root.priv_write_sector;
    pub const ra8_fs_free_space = __root.ra8_fs_free_space;
    pub const ra8_fs_get_label = __root.ra8_fs_get_label;
    pub const ra8_fs_set_label = __root.ra8_fs_set_label;
    pub const ra8_fs_utime = __root.ra8_fs_utime;
    pub const ra8_fs_set_attr = __root.ra8_fs_set_attr;
    pub const ra8_fs_check = __root.ra8_fs_check;
    pub const internal_fat_bad_marker = __root.internal_fat_bad_marker;
    pub const unmount = __root.ra8_fs_unmount;
    pub const open = __root.ra8_fs_open;
    pub const file = __root.ra8_fs_write_file;
    pub const stat = __root.ra8_fs_stat;
    pub const listdir = __root.ra8_fs_listdir;
    pub const unlink = __root.ra8_fs_unlink;
    pub const rename = __root.ra8_fs_rename;
    pub const mkdir = __root.ra8_fs_mkdir;
    pub const rmdir = __root.ra8_fs_rmdir;
    pub const bind = __root.priv_alloc_state_bind;
    pub const release = __root.priv_alloc_state_release;
    pub const read = __root.priv_fat_sector_read;
    pub const wrote = __root.priv_fat_sector_wrote;
    pub const get = __root.priv_alloc_hint_get;
    pub const set = __root.priv_alloc_hint_set;
    pub const lower = __root.priv_alloc_hint_lower;
    pub const took = __root.priv_free_count_took;
    pub const gave = __root.priv_free_count_gave;
    pub const peek = __root.priv_free_count_peek;
    pub const cache = __root.priv_free_count_cache;
    pub const seed = __root.priv_fsinfo_seed;
    pub const flush = __root.priv_fsinfo_flush;
    pub const lba = __root.priv_exfat_bitmap_lba;
    pub const bps = __root.priv_bps;
    pub const bytes = __root.priv_cluster_bytes;
    pub const eps = __root.priv_dir_eps;
    pub const root = __root.priv_exfat_dir_root;
    pub const cluster = __root.priv_exfat_step_cluster;
    pub const parent = __root.priv_exfat_resolve_parent;
    pub const dir = __root.priv_exfat_resolve_dir;
    pub const lookup = __root.priv_exfat_lookup;
    pub const clear = __root.priv_exfat_bitmap_clear;
    pub const space = __root.priv_exfat_find_dir_space;
    pub const at = __root.priv_exfat_unlink_at;
    pub const label = __root.priv_exfat_get_label;
    pub const @"test" = __root.priv_exfat_bitmap_test;
    pub const entry = __root.internal_exfat_put_entry;
    pub const scan = __root.priv_exfat_bitmap_scan;
    pub const mark = __root.priv_exfat_bitmap_mark;
    pub const clusters = __root.priv_exfat_free_clusters;
    pub const link = __root.priv_exfat_link;
    pub const write = __root.priv_exfat_open_write;
    pub const volume = __root.priv_gpt_locate_volume;
    pub const partition = __root.priv_gpt_locate_partition;
    pub const run = __root.priv_dir_find_free_run;
    pub const reserve = __root.priv_dir_reserve;
    pub const commit = __root.priv_dir_commit;
    pub const any = __root.priv_dir_lookup_any;
    pub const chain = __root.priv_dir_erase_chain;
    pub const find = __root.priv_dir_find;
    pub const long = __root.priv_dir_find_long;
    pub const loc = __root.priv_dir_walk_init_loc;
    pub const sector = __root.priv_dir_walk_next_sector;
    pub const @"switch" = __root.priv_exfat_bmp_switch;
    pub const bitmap = __root.priv_exfat_find_bitmap;
    pub const next = __root.priv_exfat_dir_next;
    pub const units = __root.priv_exfat_name_to_units;
    pub const verify = __root.priv_exfat_upcase_verify;
    pub const eoc = __root.priv_is_eoc;
    pub const locked = __root.priv_open_locked;
    pub const mount = __root.priv_parse_bpb_into_mount;
    pub const utime = __root.ra8_fs_utime;
    pub const attr = __root.ra8_fs_set_attr;
    pub const check = __root.ra8_fs_check;
    pub const marker = __root.internal_fat_bad_marker;
};
pub const ra8_fs_dir_t = extern struct {
    state: [640]u8 align(8),
    is_open: bool,
    pub const ra8_fs_dir_next = __root.ra8_fs_dir_next;
    pub const ra8_fs_dir_close = __root.ra8_fs_dir_close;
    pub const next = __root.ra8_fs_dir_next;
    pub const close = __root.ra8_fs_dir_close;
};
pub const ra8_fs_file_t = extern struct {
    mount: [*c]ra8_fs_mount_t,
    first_cluster: u32,
    cur_cluster: u32,
    walk_cache_idx: u32,
    walk_cache_cluster: u32,
    size_bytes: u64,
    offset: u64,
    dir_entry_lba: u64,
    dir_entry_idx: u32,
    valid_bytes: u64,
    entry_set_cluster: u32,
    entry_set_index: u32,
    entry_set_count: u32,
    alloc_clusters: u32,
    tail_cluster: u32,
    mode: ra8_fs_mode_t,
    in_use: u8,
    no_fat_chain: u8,
    dirty: u8,
    pub const ra8_fs_close = __root.ra8_fs_close;
    pub const ra8_fs_read = __root.ra8_fs_read;
    pub const ra8_fs_write = __root.ra8_fs_write;
    pub const ra8_fs_seek = __root.ra8_fs_seek;
    pub const ra8_fs_tell = __root.ra8_fs_tell;
    pub const ra8_fs_size = __root.ra8_fs_size;
    pub const priv_exfat_write_stream = __root.priv_exfat_write_stream;
    pub const priv_exfat_ensure_clusters = __root.priv_exfat_ensure_clusters;
    pub const priv_exfat_flush_set = __root.priv_exfat_flush_set;
    pub const priv_close_locked = __root.priv_close_locked;
    pub const ra8_fs_truncate = __root.ra8_fs_truncate;
    pub const close = __root.ra8_fs_close;
    pub const read = __root.ra8_fs_read;
    pub const write = __root.ra8_fs_write;
    pub const seek = __root.ra8_fs_seek;
    pub const tell = __root.ra8_fs_tell;
    pub const size = __root.ra8_fs_size;
    pub const stream = __root.priv_exfat_write_stream;
    pub const clusters = __root.priv_exfat_ensure_clusters;
    pub const set = __root.priv_exfat_flush_set;
    pub const locked = __root.priv_close_locked;
    pub const truncate = __root.ra8_fs_truncate;
};
pub const ra8_fs_clock_t = extern struct {
    now: ?*const fn (ctx: ?*anyopaque, out: [*c]ra8_fs_datetime_t) callconv(.c) ra8_err_t,
    ctx: ?*anyopaque,
    pub const ra8_fs_set_clock = __root.ra8_fs_set_clock;
    pub const clock = __root.ra8_fs_set_clock;
};
pub const lfn_state_t = extern struct {
    units: [247]u16,
    checksum: u8,
    have: u8,
    pub const priv_lfn_add = __root.priv_lfn_add;
    pub const priv_lfn_units_for = __root.priv_lfn_units_for;
    pub const priv_lfn_reset = __root.priv_lfn_reset;
    pub const add = __root.priv_lfn_add;
    pub const @"for" = __root.priv_lfn_units_for;
    pub const reset = __root.priv_lfn_reset;
};
pub const exfat_dir_t = extern struct {
    cluster: u32,
    contig_end: u32,
    self_cluster: u32,
    self_index: u32,
    pub const priv_exfat_cursor_init = __root.priv_exfat_cursor_init;
    pub const init = __root.priv_exfat_cursor_init;
};
pub const exfat_dir_stack_t = extern struct {
    items: [*c]exfat_dir_t,
    top: u32,
    truncated: u8,
};
pub const ra8_fs_fmt_geom_t = extern struct {
    type: ra8_fs_type_t,
    total_sectors: u64,
    bytes_per_sector: u32,
    sectors_per_cluster: u32,
    reserved_sectors: u32,
    fat_size_sectors: u32,
    root_entries: u32,
    root_sectors: u32,
    count_of_clusters: u32,
    pub const priv_fmt_choose_geometry = __root.priv_fmt_choose_geometry;
    pub const geometry = __root.priv_fmt_choose_geometry;
};
pub const ra8_fs_check_ctx_t = extern struct {
    m: [*c]ra8_fs_mount_t,
    rep: [*c]ra8_fs_check_report_t,
    bitmap: [*c]u8,
    bitmap_bits: u32,
    pub const priv_check_fault = __root.priv_check_fault;
    pub const priv_check_in_range = __root.priv_check_in_range;
    pub const priv_check_mark = __root.priv_check_mark;
    pub const priv_check_visit = __root.priv_check_visit;
    pub const priv_check_zero_bitmap = __root.priv_check_zero_bitmap;
    pub const internal_fat_classify_one = __root.internal_fat_classify_one;
    pub const internal_fat_classify = __root.internal_fat_classify;
    pub const internal_fat_mark_chain = __root.internal_fat_mark_chain;
    pub const internal_fat_push = __root.internal_fat_push;
    pub const internal_fat_entry = __root.internal_fat_entry;
    pub const internal_fat_visit_sector = __root.internal_fat_visit_sector;
    pub const internal_fat_scan_fixed_root = __root.internal_fat_scan_fixed_root;
    pub const internal_fat_scan_cluster_dir = __root.internal_fat_scan_cluster_dir;
    pub const internal_fat_tree = __root.internal_fat_tree;
    pub const priv_check_fat = __root.priv_check_fat;
    pub const ra8_fs_check_test_fat_scan_cluster_dir = __root.ra8_fs_check_test_fat_scan_cluster_dir;
    pub const ra8_fs_check_test_fat_push_overflow = __root.ra8_fs_check_test_fat_push_overflow;
    pub const ra8_fs_check_test_exfat_push_overflow = __root.ra8_fs_check_test_exfat_push_overflow;
    pub const ra8_fs_check_test_exfat_mark_run = __root.ra8_fs_check_test_exfat_mark_run;
    pub const ra8_fs_check_test_exfat_mark_fatchain = __root.ra8_fs_check_test_exfat_mark_fatchain;
    pub const ra8_fs_check_test_exfat_mark_dir_alloc = __root.ra8_fs_check_test_exfat_mark_dir_alloc;
    pub const priv_check_exfat = __root.priv_check_exfat;
    pub const fault = __root.priv_check_fault;
    pub const range = __root.priv_check_in_range;
    pub const mark = __root.priv_check_mark;
    pub const visit = __root.priv_check_visit;
    pub const one = __root.internal_fat_classify_one;
    pub const classify = __root.internal_fat_classify;
    pub const chain = __root.internal_fat_mark_chain;
    pub const push = __root.internal_fat_push;
    pub const entry = __root.internal_fat_entry;
    pub const sector = __root.internal_fat_visit_sector;
    pub const root = __root.internal_fat_scan_fixed_root;
    pub const dir = __root.internal_fat_scan_cluster_dir;
    pub const tree = __root.internal_fat_tree;
    pub const fat = __root.priv_check_fat;
    pub const overflow = __root.ra8_fs_check_test_fat_push_overflow;
    pub const run = __root.ra8_fs_check_test_exfat_mark_run;
    pub const fatchain = __root.ra8_fs_check_test_exfat_mark_fatchain;
    pub const alloc = __root.ra8_fs_check_test_exfat_mark_dir_alloc;
    pub const exfat = __root.priv_check_exfat;
};

pub const k_ra8_err_hw_error = types.k_ra8_err_hw_error;
pub const k_ra8_fs_attr_hidden = types.k_ra8_fs_attr_hidden;
pub const k_ra8_fs_attr_system = types.k_ra8_fs_attr_system;
pub const k_fs_time_epoch_fat_date = types.k_fs_time_epoch_fat_date;

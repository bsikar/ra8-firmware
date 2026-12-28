//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig facade for `tests/storage/tests/ra8_fs*.zig` built directly on
//! `@import("fw_core")` and `@import("fw_fs")` (zero `extern fn`, zero C-ABI mirrors).

const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const fc = fw_fs.c;

// ---- fw_core.err -----------------------------------------------------------
pub const Ra8Err = fw_core.err.Err;
pub const ok = fw_core.err.ok;
pub const fail = fw_core.err.fail;
pub const no_mem = fw_core.err.no_mem;
pub const invalid_arg = fw_core.err.invalid_arg;
pub const invalid_state = fw_core.err.invalid_state;
pub const invalid_size = fw_core.err.invalid_size;
pub const not_found = fw_core.err.not_found;
pub const not_supported = fw_core.err.not_supported;
pub const timeout = fw_core.err.timeout;
pub const busy = fw_core.err.busy;
pub const no_data = fw_core.err.no_data;
pub const would_block = fw_core.err.would_block;
pub const exists = fw_core.err.exists;
pub const empty = fw_core.err.empty;
pub const cancelled = fw_core.err.cancelled;
pub const not_initialized = fw_core.err.not_initialized;
pub const estop = fw_core.err.estop;
pub const not_empty = fw_core.err.not_empty;
pub const access_denied = fw_core.err.access_denied;
pub const hw_init_failed = fw_core.err.hw_init_failed;
pub const hw_not_ready = fw_core.err.hw_not_ready;
pub const hw_timeout = fw_core.err.hw_timeout;
pub const hw_error = fw_core.err.hw_error;
pub const out_of_range = fw_core.err.out_of_range;
pub const protocol_error = fw_core.err.protocol_error;
pub const validation_failed = fw_core.err.validation_failed;
pub const null_ptr = fw_core.err.null_ptr;

// ---- fw_fs types & constants (direct from fw_fs.c) -------------------------
pub const Ra8FsMode = fc.FsMode;
pub const ra8_fs_mode_read = fc.ra8_fs_mode_read;
pub const ra8_fs_mode_write = fc.ra8_fs_mode_write;
pub const ra8_fs_mode_append = fc.ra8_fs_mode_append;

pub const Ra8FsType = fc.FsType;
pub const ra8_fs_type_unknown = fc.ra8_fs_type_unknown;
pub const ra8_fs_type_fat12 = fc.ra8_fs_type_fat12;
pub const ra8_fs_type_fat16 = fc.ra8_fs_type_fat16;
pub const ra8_fs_type_fat32 = fc.ra8_fs_type_fat32;
pub const ra8_fs_type_exfat = fc.ra8_fs_type_exfat;

pub const ra8_fs_max_files = fc.ra8_fs_max_files;
pub const ra8_fs_max_mounts = fc.ra8_fs_max_mounts;
pub const ra8_fs_short_name_len = fc.ra8_fs_short_name_len;
pub const ra8_fs_sector_min = fc.ra8_fs_sector_min;
pub const ra8_fs_sector_max = fc.ra8_fs_sector_max;
pub const ra8_fs_dir_entry_bytes = fc.ra8_fs_dir_entry_bytes;
pub const ra8_fs_dir_state_bytes = fc.ra8_fs_dir_state_bytes;
pub const ra8_fs_fat_max_file_bytes = fc.ra8_fs_fat_max_file_bytes;
pub const ra8_fs_partition_auto = fc.ra8_fs_partition_auto;
pub const ra8_fs_label_cap: usize = 12;

pub const ra8_fs_attr_read_only = fc.ra8_fs_attr_read_only;
pub const ra8_fs_attr_hidden = fc.ra8_fs_attr_hidden;
pub const ra8_fs_attr_system = fc.ra8_fs_attr_system;
pub const ra8_fs_attr_volume_id = fc.ra8_fs_attr_volume_id;
pub const ra8_fs_attr_directory = fc.ra8_fs_attr_directory;
pub const ra8_fs_attr_archive = fc.ra8_fs_attr_archive;
pub const ra8_fs_attr_lfn = fc.ra8_fs_attr_lfn;

pub const Ra8FsBackend = fc.FsBackend;
pub const Ra8FsMount = fc.FsMount;
pub const Ra8FsFile = fc.FsFile;
pub const Ra8FsDir = fc.FsDir;
pub const Ra8FsDirent = fc.FsDirent;
pub const Ra8FsDatetime = fc.FsDateTime;
pub const Ra8FsTimestamp = fc.FsTimestamp;
pub const Ra8FsStat = fc.FsStat;
pub const Ra8FsSpace = fc.FsSpace;
pub const Ra8FsClock = fc.FsClock;
pub const Ra8FsLock = fw_fs.lock.Lock;
pub const Ra8FsFormatOpts = fc.FsFormatOpts;
pub const Ra8FsListdirCb = fc.FsListDirCb;
pub const Ra8FsCheckReport = fc.FsCheckReport;
pub const Ra8FsFmtGeom = fc.FsFmtGeom;
pub const Ra8FsNameKind = fc.FsNameKind;

pub const DirWalk = fc.DirWalk;
pub const DirLoc = fc.DirLoc;
pub const DirSlot = fc.DirSlot;
pub const LfnState = fc.LfnState;
pub const ExfatCursor = fc.ExfatCursor;

pub const ra8_fs_check_unknown = fc.ra8_fs_check_unknown;
pub const ra8_fs_check_fault_none: u8 = 0;
pub const ra8_fs_check_fault_bad_fat_value = fc.ra8_fs_check_fault_bad_fat_value;
pub const ra8_fs_check_fault_crosslink = fc.ra8_fs_check_fault_crosslink;
pub const ra8_fs_check_fault_lost_cluster = fc.ra8_fs_check_fault_lost_cluster;
pub const ra8_fs_check_fault_bad_chain = fc.ra8_fs_check_fault_bad_chain;
pub const ra8_fs_check_fault_bad_dir_entry = fc.ra8_fs_check_fault_bad_dir_entry;
pub const ra8_fs_check_fault_bad_set_checksum = fc.ra8_fs_check_fault_bad_set_checksum;
pub const ra8_fs_check_fault_bad_name_hash = fc.ra8_fs_check_fault_bad_name_hash;
pub const ra8_fs_check_fault_bitmap_ref_unset = fc.ra8_fs_check_fault_bitmap_ref_unset;
pub const ra8_fs_check_fault_free_count_bad = fc.ra8_fs_check_fault_free_count_bad;
pub const ra8_fs_check_fault_scan_truncated = fc.ra8_fs_check_fault_scan_truncated;

pub const bpb_off_bytes_per_sec = fc.bpb_off_bytes_per_sec;
pub const bpb_off_sec_per_clus = fc.bpb_off_sec_per_clus;
pub const bpb_off_rsvd_sec_cnt = fc.bpb_off_rsvd_sec_cnt;
pub const bpb_off_num_fats = fc.bpb_off_num_fats;
pub const bpb_off_root_ent_cnt = fc.bpb_off_root_ent_cnt;
pub const bpb_off_tot_sec_16 = fc.bpb_off_tot_sec_16;
pub const bpb_off_fat_sz_16 = fc.bpb_off_fat_sz_16;
pub const bpb_off_signature_lo = fc.bpb_off_signature_lo;
pub const bpb_off_signature_hi = fc.bpb_off_signature_hi;
pub const bpb_sig_lo = fc.bpb_sig_lo;
pub const bpb_sig_hi = fc.bpb_sig_hi;
pub const cluster_first_data = fc.cluster_first_data;
pub const dir_off_name = fc.dir_off_name;
pub const dir_off_attr = fc.dir_off_attr;
pub const dir_off_fst_clus_hi = fc.dir_off_fst_clus_hi;
pub const dir_off_fst_clus_lo = fc.dir_off_fst_clus_lo;
pub const dir_marker_free_perm = fc.dir_marker_free_perm;
pub const dir_marker_free_used = fc.dir_marker_free_used;
pub const dir_marker_kanji_e5 = fc.dir_marker_kanji_e5;
pub const exfat_entry_bytes = fc.exfat_entry_bytes;
pub const exfat_name_off = fc.exfat_name_off;
pub const exfat_scan_limit = fc.exfat_scan_limit;
pub const exfat_strm_off_clus = fc.exfat_strm_off_clus;
pub const exfat_strm_off_dlen = fc.exfat_strm_off_dlen;
pub const filename_base_len = fc.filename_base_len;
pub const max_8_3_name = fc.max_8_3_name;
pub const lfn_off_seq = fc.lfn_off_seq;
pub const lfn_off_checksum = fc.lfn_off_checksum;
pub const lfn_off_type: u32 = 12;
pub const lfn_off_clus_lo: u32 = 26;
pub const lfn_seq_last = fc.lfn_seq_last;
pub const lfn_utf8_cap = fc.lfn_utf8_cap;
pub const lfn_write_max = fc.lfn_write_max;
pub const name_kind_invalid = fc.name_kind_invalid;
pub const name_kind_short = fc.name_kind_short;
pub const name_kind_long = fc.name_kind_long;
pub const sfn_csum_high_bit: u8 = 0x80;

pub const fs_scratch = &fw_fs.fat_state.fs_scratch;

// ---- fw_fs pure-Zig functions ----------------------------------------------
pub const ra8_fs_format = fw_fs.fat_mount.ra8_fs_format;
pub const ra8_fs_mount = fw_fs.fat_mount.ra8_fs_mount;
pub const ra8_fs_mount_partition = fw_fs.fat_mount.ra8_fs_mount_partition;
pub const ra8_fs_unmount = fw_fs.fat_mount.ra8_fs_unmount;
pub const ra8_fs_open = fw_fs.file.ra8_fs_open;
pub const ra8_fs_close = fw_fs.file.ra8_fs_close;
pub const ra8_fs_read = fw_fs.fat_fileio.ra8_fs_read;
pub const ra8_fs_write = fw_fs.fat_fileio.ra8_fs_write;
pub const ra8_fs_write_file = fw_fs.fat_fileio.ra8_fs_write_file;
pub const ra8_fs_seek = fw_fs.fat_fileio.ra8_fs_seek;
pub const ra8_fs_tell = fw_fs.fat_fileio.ra8_fs_tell;
pub const ra8_fs_size = fw_fs.fat_fileio.ra8_fs_size;
pub const ra8_fs_truncate = fw_fs.trunc.ra8_fs_truncate;
pub const ra8_fs_stat = fw_fs.stat.ra8_fs_stat;
pub const ra8_fs_set_attr = fw_fs.attr.ra8_fs_set_attr;
pub const ra8_fs_utime = fw_fs.utime.ra8_fs_utime;
pub const ra8_fs_mkdir = fw_fs.dirmk.ra8_fs_mkdir;
pub const ra8_fs_rmdir = fw_fs.dirmk.ra8_fs_rmdir;
pub const ra8_fs_listdir = fw_fs.fat_dir.ra8_fs_listdir;
pub const ra8_fs_dir_open = fw_fs.fat_dir.ra8_fs_dir_open;
pub const ra8_fs_dir_next = fw_fs.fat_dir.ra8_fs_dir_next;
pub const ra8_fs_dir_close = fw_fs.fat_dir.ra8_fs_dir_close;
pub const ra8_fs_unlink = fw_fs.fat_dir.ra8_fs_unlink;
pub const ra8_fs_rename = fw_fs.fat_dir.ra8_fs_rename;
pub const ra8_fs_get_label = fw_fs.label.ra8_fs_get_label;
pub const ra8_fs_set_label = fw_fs.label.ra8_fs_set_label;
pub const ra8_fs_free_space = fw_fs.space.ra8_fs_free_space;
pub const ra8_fs_set_lock = fw_fs.lock.ra8_fs_set_lock;
pub const ra8_fs_set_clock = fw_fs.time.ra8_fs_set_clock;
pub const ra8_fs_check = fw_fs.check.ra8_fs_check;

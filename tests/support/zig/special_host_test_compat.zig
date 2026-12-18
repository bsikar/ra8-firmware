//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/host/tests/exfat_fs_test.zig`
//! and the 8 special `tests/misc/tests/*` suites wired by `tests/zig_host/special_tests.zig`:
//! - `psa_real_kat_test.zig`
//! - `ra8_npu_test.zig`, `ra8_npu_loader_test.zig`
//! - `vfs_port_demo_consumer_test.zig`
//! - `ra8_cache_store_test.zig`, `cache_store_demo_test.zig`
//! - `lx_fs_backend_test.zig`, `lx_fs_vfs_e2e_test.zig`

const std = @import("std");
const common = @import("ui_common_compat");
const support = @import("support_test_compat");
const soc = @import("soc_ra8");

pub const max_align_t = u128;

// ---- Re-exports from ui_common_compat --------------------------------------
pub const ra8_err_t = common.ra8_err_t;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_no_data = common.k_ra8_err_no_data;
pub const k_ra8_err_would_block = common.k_ra8_err_would_block;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_empty = common.k_ra8_err_empty;
pub const k_ra8_err_cancelled = common.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_access_denied = common.k_ra8_err_access_denied;
pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = common.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_checksum_mismatch = common.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_mstp = common.ra8_mstp;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_log_byte_sink_fn_t = common.ra8_log_byte_sink_fn_t;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;

// ---- Re-exports from support_test_compat (fw_if_fs & fw_if_fs_ra8_vfs) -----
pub const k_fw_fs_path_cap = support.k_fw_fs_path_cap;
pub const fw_fs_node_type_t = support.fw_fs_node_type_t;
pub const k_fw_fs_node_none = support.k_fw_fs_node_none;
pub const k_fw_fs_node_file = support.k_fw_fs_node_file;
pub const k_fw_fs_node_directory = support.k_fw_fs_node_directory;
pub const k_fw_fs_node_symlink = support.k_fw_fs_node_symlink;
pub const k_fw_fs_node_other = support.k_fw_fs_node_other;

pub const fw_fs_open_mode_t = support.fw_fs_open_mode_t;
pub const k_fw_fs_open_read = support.k_fw_fs_open_read;
pub const k_fw_fs_open_write_truncate = support.k_fw_fs_open_write_truncate;
pub const k_fw_fs_open_append = support.k_fw_fs_open_append;
pub const k_fw_fs_open_create_new = support.k_fw_fs_open_create_new;

pub const fw_fs_transaction_policy_t = support.fw_fs_transaction_policy_t;
pub const k_fw_fs_txn_create_new = support.k_fw_fs_txn_create_new;
pub const k_fw_fs_txn_replace_atomic = support.k_fw_fs_txn_replace_atomic;

pub const fw_fs_capability_t = support.fw_fs_capability_t;
pub const k_fw_fs_cap_namespace = support.k_fw_fs_cap_namespace;
pub const k_fw_fs_cap_stream = support.k_fw_fs_cap_stream;
pub const k_fw_fs_cap_space_query = support.k_fw_fs_cap_space_query;
pub const k_fw_fs_cap_same_volume_rename = support.k_fw_fs_cap_same_volume_rename;
pub const k_fw_fs_cap_atomic_replace = support.k_fw_fs_cap_atomic_replace;
pub const k_fw_fs_cap_atomic_noreplace = support.k_fw_fs_cap_atomic_noreplace;
pub const k_fw_fs_cap_create_exclusive = support.k_fw_fs_cap_create_exclusive;
pub const k_fw_fs_cap_file_sync = support.k_fw_fs_cap_file_sync;
pub const k_fw_fs_cap_durable_file_sync = support.k_fw_fs_cap_durable_file_sync;
pub const k_fw_fs_cap_durable_directory_sync = support.k_fw_fs_cap_durable_directory_sync;
pub const k_fw_fs_cap_transactions = support.k_fw_fs_cap_transactions;
pub const k_fw_fs_cap_symlinks = support.k_fw_fs_cap_symlinks;
pub const k_fw_fs_cap_rejects_symlink_walk = support.k_fw_fs_cap_rejects_symlink_walk;
pub const k_fw_fs_cap_case_sensitive = support.k_fw_fs_cap_case_sensitive;
pub const k_fw_fs_cap_removable_media = support.k_fw_fs_cap_removable_media;
pub const k_fw_fs_cap_thread_safe = support.k_fw_fs_cap_thread_safe;

pub const fw_fs_caps_t = support.fw_fs_caps_t;
pub const fw_fs_datetime_t = support.fw_fs_datetime_t;
pub const fw_fs_timestamp_t = support.fw_fs_timestamp_t;
pub const fw_fs_stat_t = support.fw_fs_stat_t;
pub const fw_fs_dirent_t = support.fw_fs_dirent_t;
pub const fw_fs_dirent_value_t = support.fw_fs_dirent_value_t;
pub const fw_fs_space_t = support.fw_fs_space_t;
pub const fw_fs_list_fn_t = support.fw_fs_list_fn_t;
pub const fw_fs_validate_fn_t = support.fw_fs_validate_fn_t;
pub const fw_fs_namespace_iface_t = support.fw_fs_namespace_iface_t;
pub const fw_fs_stream_iface_t = support.fw_fs_stream_iface_t;
pub const fw_fs_transaction_iface_t = support.fw_fs_transaction_iface_t;
pub const fw_fs_namespace_t = support.fw_fs_namespace_t;
pub const fw_fs_stream_port_t = support.fw_fs_stream_port_t;
pub const fw_fs_transaction_port_t = support.fw_fs_transaction_port_t;
pub const fw_fs_t = support.fw_fs_t;
pub const fw_fs_file_t = support.fw_fs_file_t;
pub const fw_fs_dir_t = support.fw_fs_dir_t;
pub const fw_fs_transaction_t = support.fw_fs_transaction_t;
pub const fw_fs_ra8_vfs_cfg_t = support.fw_fs_ra8_vfs_cfg_t;
pub const fw_fs_ra8_vfs_state_t = support.fw_fs_ra8_vfs_state_t;

pub const fw_fs_bind = support.fw_fs_bind;
pub const fw_fs_get_caps = support.fw_fs_get_caps;
pub const fw_fs_stat = support.fw_fs_stat;
pub const fw_fs_listdir = support.fw_fs_listdir;
pub const fw_fs_dir_open = support.fw_fs_dir_open;
pub const fw_fs_dir_next = support.fw_fs_dir_next;
pub const fw_fs_dir_close = support.fw_fs_dir_close;
pub const fw_fs_mkdir = support.fw_fs_mkdir;
pub const fw_fs_unlink = support.fw_fs_unlink;
pub const fw_fs_rmdir = support.fw_fs_rmdir;
pub const fw_fs_rename = support.fw_fs_rename;
pub const fw_fs_space = support.fw_fs_space;
pub const fw_fs_open = support.fw_fs_open;
pub const fw_fs_read = support.fw_fs_read;
pub const fw_fs_write = support.fw_fs_write;
pub const fw_fs_seek = support.fw_fs_seek;
pub const fw_fs_tell = support.fw_fs_tell;
pub const fw_fs_file_size = support.fw_fs_file_size;
pub const fw_fs_sync = support.fw_fs_sync;
pub const fw_fs_close = support.fw_fs_close;
pub const fw_fs_transaction_begin = support.fw_fs_transaction_begin;
pub const fw_fs_transaction_write = support.fw_fs_transaction_write;
pub const fw_fs_transaction_seek = support.fw_fs_transaction_seek;
pub const fw_fs_transaction_validate = support.fw_fs_transaction_validate;
pub const fw_fs_transaction_commit = support.fw_fs_transaction_commit;
pub const fw_fs_transaction_abort = support.fw_fs_transaction_abort;
pub const fw_fs_ra8_vfs_init = support.fw_fs_ra8_vfs_init;

// ---- fw_fs & ra8_io_blockdev & ra8_io_vfs ----------------------------------
pub const ra8_fs_mode_t = u8;
pub const k_ra8_fs_mode_read: ra8_fs_mode_t = 0;
pub const k_ra8_fs_mode_write: ra8_fs_mode_t = 1;
pub const k_ra8_fs_mode_append: ra8_fs_mode_t = 2;

pub const ra8_fs_attr_t = u8;
pub const k_ra8_fs_attr_read_only: ra8_fs_attr_t = 0x01;
pub const k_ra8_fs_attr_hidden: ra8_fs_attr_t = 0x02;
pub const k_ra8_fs_attr_system: ra8_fs_attr_t = 0x04;
pub const k_ra8_fs_attr_volume_id: ra8_fs_attr_t = 0x08;
pub const k_ra8_fs_attr_directory: ra8_fs_attr_t = 0x10;
pub const k_ra8_fs_attr_archive: ra8_fs_attr_t = 0x20;

pub const ra8_fs_type_t = support.ra8_fs_type_t;
pub const k_ra8_fs_type_unknown: ra8_fs_type_t = 0;
pub const k_ra8_fs_type_fat12: ra8_fs_type_t = 12;
pub const k_ra8_fs_type_fat16: ra8_fs_type_t = 16;
pub const k_ra8_fs_type_fat32: ra8_fs_type_t = 32;
pub const k_ra8_fs_type_exfat: ra8_fs_type_t = 64;

pub const ra8_fs_backend_t = support.ra8_fs_backend_t;
pub const ra8_fs_mount_t = support.ra8_fs_mount_t;

pub const ra8_fs_format_opts_t = extern struct {
    type: ra8_fs_type_t = 0,
    label: [*c]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const ra8_fs_file_t = extern struct {
    mount: [*c]ra8_fs_mount_t = null,
    first_cluster: u32 = 0,
    cur_cluster: u32 = 0,
    walk_cache_idx: u32 = 0,
    walk_cache_cluster: u32 = 0,
    size_bytes: u64 = 0,
    offset: u64 = 0,
    dir_entry_lba: u64 = 0,
    dir_entry_idx: u32 = 0,
    valid_bytes: u64 = 0,
    entry_set_cluster: u32 = 0,
    entry_set_index: u32 = 0,
    entry_set_count: u32 = 0,
    alloc_clusters: u32 = 0,
    tail_cluster: u32 = 0,
    mode: ra8_fs_mode_t = 0,
    in_use: u8 = 0,
    no_fat_chain: u8 = 0,
    dirty: u8 = 0,
};

pub const ra8_fs_datetime_t = extern struct {
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    centisecond: u8 = 0,
};

pub const ra8_fs_timestamp_t = extern struct {
    value: ra8_fs_datetime_t = .{},
    valid: bool = false,
    utc_offset_valid: bool = false,
};

pub const ra8_fs_stat_t = extern struct {
    size_bytes: u64 = 0,
    first_cluster: u32 = 0,
    created: ra8_fs_timestamp_t = .{},
    modified: ra8_fs_timestamp_t = .{},
    accessed: ra8_fs_timestamp_t = .{},
    attr: u8 = 0,
    is_directory: bool = false,
};

pub const ra8_fs_listdir_cb_t = ?*const fn ([*c]const u8, u8, u64, ?*anyopaque) callconv(.c) void;

pub extern fn ra8_fs_format(backend: ?*const ra8_fs_backend_t, opts: ?*const ra8_fs_format_opts_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_mount(backend: ?*const ra8_fs_backend_t, out_mount: ?*?*ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unmount(mount: ?*ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_open(mount: ?*ra8_fs_mount_t, path: [*c]const u8, mode: ra8_fs_mode_t, out_file: ?*?*ra8_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_read(file: ?*ra8_fs_file_t, buf: ?*anyopaque, bytes: u32, out_read: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_close(file: ?*ra8_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_stat(mount: ?*ra8_fs_mount_t, path: [*c]const u8, out: ?*ra8_fs_stat_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_listdir(mount: ?*ra8_fs_mount_t, path: [*c]const u8, cb: ra8_fs_listdir_cb_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_write_file(mount: ?*ra8_fs_mount_t, path: [*c]const u8, data: ?*const anyopaque, bytes: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_rename(mount: ?*ra8_fs_mount_t, old_path: [*c]const u8, new_path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unlink(mount: ?*ra8_fs_mount_t, path: [*c]const u8) callconv(.c) ra8_err_t;

pub const k_ra8_io_block_size_bytes: u16 = 512;
pub const ra8_io_blockdev_iface_t = opaque {};
pub const ra8_io_blockdev_t = extern struct {
    iface: ?*const ra8_io_blockdev_iface_t = null,
    ctx: ?*anyopaque = null,
};
pub const ra8_io_blockdev_ram_state_t = extern struct {
    storage: [*c]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub extern fn ra8_io_blockdev_ram_init(bd: ?*ra8_io_blockdev_t, state: ?*ra8_io_blockdev_ram_state_t, storage: [*c]u8, block_count: u32, read_only: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_as_fs_backend(bd: ?*const ra8_io_blockdev_t, out: ?*ra8_fs_backend_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_init() callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_mount(name: [*c]const u8, mount: ?*ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_unmount(name: [*c]const u8) callconv(.c) ra8_err_t;

// ---- PSA Crypto (implemented by fw_tls_compat) -----------------------------
pub const psa_status_t = i32;
pub const psa_key_id_t = u32;
pub const psa_key_type_t = u16;
pub const psa_algorithm_t = u32;
pub const psa_key_usage_t = u32;

pub const psa_key_policy_t = extern struct {
    usage: u32 = 0,
    alg: u32 = 0,
    alg2: u32 = 0,
};

pub const psa_key_attributes_t = extern struct {
    type: u16 = 0,
    bits: u16 = 0,
    lifetime: u32 = 0,
    policy: psa_key_policy_t = .{},
    id: u32 = 0,
};

pub const PSA_SUCCESS: psa_status_t = 0;
pub const PSA_ERROR_INVALID_SIGNATURE: psa_status_t = -149;

pub const PSA_KEY_TYPE_AES: psa_key_type_t = 0x2400;
pub const PSA_ECC_FAMILY_SECP_R1: u16 = 0x0012;
pub fn PSA_KEY_TYPE_ECC_PUBLIC_KEY(curve: u16) psa_key_type_t {
    return 0x4100 | curve;
}

pub const PSA_ALG_SHA_256: psa_algorithm_t = 0x02000009;
pub const PSA_ALG_GCM: psa_algorithm_t = 0x05500200;
pub fn PSA_ALG_ECDSA(hash: psa_algorithm_t) psa_algorithm_t {
    return 0x06000600 | (hash & 0xff);
}

pub const PSA_KEY_USAGE_ENCRYPT: psa_key_usage_t = 0x00000100;
pub const PSA_KEY_USAGE_DECRYPT: psa_key_usage_t = 0x00000200;
pub const PSA_KEY_USAGE_VERIFY_HASH: psa_key_usage_t = 0x00002000;

pub extern fn psa_crypto_init() callconv(.c) psa_status_t;
pub extern fn psa_key_attributes_init() callconv(.c) psa_key_attributes_t;
pub extern fn psa_set_key_type(attributes: *psa_key_attributes_t, key_type: psa_key_type_t) callconv(.c) void;
pub extern fn psa_set_key_algorithm(attributes: *psa_key_attributes_t, alg: psa_algorithm_t) callconv(.c) void;
pub extern fn psa_set_key_usage_flags(attributes: *psa_key_attributes_t, usage_flags: psa_key_usage_t) callconv(.c) void;
pub extern fn psa_import_key(attributes: *const psa_key_attributes_t, data: [*]const u8, data_length: usize, key: *psa_key_id_t) callconv(.c) psa_status_t;
pub extern fn psa_destroy_key(key: psa_key_id_t) callconv(.c) psa_status_t;
pub extern fn psa_hash_compute(alg: psa_algorithm_t, input: [*]const u8, input_length: usize, hash: [*]u8, hash_size: usize, hash_length: *usize) callconv(.c) psa_status_t;
pub extern fn psa_verify_hash(key: psa_key_id_t, alg: psa_algorithm_t, hash: [*]const u8, hash_length: usize, signature: [*]const u8, signature_length: usize) callconv(.c) psa_status_t;
pub extern fn psa_aead_encrypt(key: psa_key_id_t, alg: psa_algorithm_t, nonce: [*]const u8, nonce_length: usize, additional_data: ?[*]const u8, additional_data_length: usize, plaintext: [*]const u8, plaintext_length: usize, ciphertext: [*]u8, ciphertext_size: usize, ciphertext_length: *usize) callconv(.c) psa_status_t;
pub extern fn psa_aead_decrypt(key: psa_key_id_t, alg: psa_algorithm_t, nonce: [*]const u8, nonce_length: usize, additional_data: ?[*]const u8, additional_data_length: usize, ciphertext: [*]const u8, ciphertext_length: usize, plaintext: [*]u8, plaintext_size: usize, plaintext_length: *usize) callconv(.c) psa_status_t;

// ---- NPU registers (soc_ra8.npu) & HAL/loader/blob -------------------------
pub const k_ra8_mem_mram_base: u32 = 0x0200_0000;
pub const k_ra8_mem_ospi_cs0_base: u32 = 0x8000_0000;
pub const k_ra8_mem_ospi_cs1_base: u32 = 0x9000_0000;

pub const k_ra8_npu_base_addr = soc.npu.k_ra8_npu_base_addr;
pub const k_ra8_npu_off_id = soc.npu.k_ra8_npu_off_id;
pub const k_ra8_npu_off_status = soc.npu.k_ra8_npu_off_status;
pub const k_ra8_npu_off_cmd = soc.npu.k_ra8_npu_off_cmd;
pub const k_ra8_npu_off_reset = soc.npu.k_ra8_npu_off_reset;
pub const k_ra8_npu_off_qbase_lo = soc.npu.k_ra8_npu_off_qbase_lo;
pub const k_ra8_npu_off_qbase_hi = soc.npu.k_ra8_npu_off_qbase_hi;
pub const k_ra8_npu_off_qread = soc.npu.k_ra8_npu_off_qread;
pub const k_ra8_npu_off_qsize = soc.npu.k_ra8_npu_off_qsize;
pub const k_ra8_npu_off_prot = soc.npu.k_ra8_npu_off_prot;
pub const k_ra8_npu_off_config = soc.npu.k_ra8_npu_off_config;
pub const k_ra8_npu_off_basep0_lo = soc.npu.k_ra8_npu_off_basep0_lo;
pub const ra8_npu_region_idx_t = soc.npu.ra8_npu_region_idx_t;
pub const k_ra8_npu_region_0 = soc.npu.k_ra8_npu_region_0;
pub const k_ra8_npu_region_1 = soc.npu.k_ra8_npu_region_1;
pub const k_ra8_npu_region_2 = soc.npu.k_ra8_npu_region_2;
pub const k_ra8_npu_region_count = soc.npu.k_ra8_npu_region_count;
pub const k_ra8_npu_reg_hi_offset = soc.npu.k_ra8_npu_reg_hi_offset;
pub const k_ra8_npu_basep_stride_bytes = soc.npu.k_ra8_npu_basep_stride_bytes;
pub const k_ra8_npu_cmd_run_bit = soc.npu.k_ra8_npu_cmd_run_bit;
pub const k_ra8_npu_cmd_clear_irq_bit = soc.npu.k_ra8_npu_cmd_clear_irq_bit;
pub const k_ra8_npu_status_state_bit = soc.npu.k_ra8_npu_status_state_bit;
pub const k_ra8_npu_status_irq_raised_bit = soc.npu.k_ra8_npu_status_irq_raised_bit;
pub const k_ra8_npu_status_bus_error_bit = soc.npu.k_ra8_npu_status_bus_error_bit;
pub const k_ra8_npu_status_reset_bit = soc.npu.k_ra8_npu_status_reset_bit;
pub const k_ra8_npu_status_cmd_parse_bit = soc.npu.k_ra8_npu_status_cmd_parse_bit;
pub const k_ra8_npu_status_cmd_end_bit = soc.npu.k_ra8_npu_status_cmd_end_bit;
pub const k_ra8_npu_status_ecc_fault_bit = soc.npu.k_ra8_npu_status_ecc_fault_bit;
pub const ra8_npu_reg = soc.npu.ra8_npu_reg;

pub const ra8_npu_job_t = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [k_ra8_npu_region_count]u64 = @splat(0),
};

pub const ra8_npu_status_t = extern struct {
    raw: u32 = 0,
    running: bool = false,
    irq_raised: bool = false,
    cmd_end: bool = false,
    fault: bool = false,
};

pub extern fn ra8_npu_init() callconv(.c) ra8_err_t;
pub extern fn ra8_npu_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_npu_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_npu_read_id(out_id: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_read_config(out_config: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_read_prot(out_prot: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_read_qread(out_qread: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_submit(job: ?*const ra8_npu_job_t) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_run() callconv(.c) ra8_err_t;
pub extern fn ra8_npu_poll(out_done: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_wait() callconv(.c) ra8_err_t;
pub extern fn ra8_npu_read_status(out: ?*ra8_npu_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_clear_irq() callconv(.c) ra8_err_t;
pub extern fn ra8_npu_irq_arm() callconv(.c) ra8_err_t;
pub extern fn ra8_npu_irq_handler(ctx: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_npu_wait_irq() callconv(.c) ra8_err_t;

pub const k_ra8_npu_fake_magic: u32 = 0x5E55_0000;
pub const k_ra8_npu_fake_magic_mask: u32 = 0xFFFF_0000;
pub const k_ra8_npu_fake_op_mask: u32 = 0x0000_FFFF;
pub const k_ra8_npu_fake_op_copy: u32 = 0x0001;
pub const k_ra8_npu_fake_op_addk: u32 = 0x0002;
pub const k_ra8_npu_fake_word_op: u32 = 0;
pub const k_ra8_npu_fake_word_src: u32 = 1;
pub const k_ra8_npu_fake_word_dst: u32 = 2;
pub const k_ra8_npu_fake_word_count: u32 = 3;
pub const k_ra8_npu_fake_word_const: u32 = 4;
pub const k_ra8_npu_fake_word_num: u32 = 5;
pub const k_ra8_npu_fake_header_bytes: u32 = 20;
pub const k_ra8_npu_fake_max_bytes: u32 = 4096;
pub const k_ra8_npu_fake_byte_mask: u32 = 0xFF;

pub const k_ra8_npu_blob_magic: u32 = 0x3155_504E;
pub const k_ra8_npu_blob_version: u32 = 1;
pub const k_ra8_npu_blob_word_magic: u32 = 0;
pub const k_ra8_npu_blob_word_version: u32 = 1;
pub const k_ra8_npu_blob_word_total_bytes: u32 = 2;
pub const k_ra8_npu_blob_word_region_count: u32 = 3;
pub const k_ra8_npu_blob_word_cmd_offset: u32 = 4;
pub const k_ra8_npu_blob_word_cmd_bytes: u32 = 5;
pub const k_ra8_npu_blob_word_accel: u32 = 6;
pub const k_ra8_npu_blob_word_checksum: u32 = 7;
pub const k_ra8_npu_blob_header_words: u32 = 8;

pub const ra8_npu_blob_rdesc_t = u32;
pub const k_ra8_npu_blob_rdesc_role: ra8_npu_blob_rdesc_t = 0;
pub const k_ra8_npu_blob_rdesc_flags: ra8_npu_blob_rdesc_t = 1;
pub const k_ra8_npu_blob_rdesc_size: ra8_npu_blob_rdesc_t = 2;
pub const k_ra8_npu_blob_rdesc_data_offset: ra8_npu_blob_rdesc_t = 3;
pub const k_ra8_npu_blob_region_words: ra8_npu_blob_rdesc_t = 4;

pub const k_ra8_npu_blob_header_bytes: u32 = 32;
pub const k_ra8_npu_blob_region_desc_bytes: u32 = 16;
pub const k_ra8_npu_blob_word_bytes: u32 = 4;
pub const k_ra8_npu_blob_arena_align: u32 = 16;

pub const k_ra8_npu_blob_role_weights: u32 = 0;
pub const k_ra8_npu_blob_role_scratch: u32 = 1;
pub const k_ra8_npu_blob_role_input: u32 = 2;
pub const k_ra8_npu_blob_role_output: u32 = 3;
pub const k_ra8_npu_blob_role_other: u32 = 4;

pub const k_ra8_npu_blob_rflag_baked: u32 = 0x1;
pub const k_ra8_npu_blob_rflag_alias: u32 = 0x2;
pub const k_ra8_npu_blob_accel_ethos_u55_256: u32 = 256;
pub const k_ra8_npu_blob_fnv_offset: u32 = 0x811C_9DC5;
pub const k_ra8_npu_blob_fnv_prime: u32 = 0x0100_0193;

pub fn ra8_npu_blob_read_word(buf: [*c]const u8, byte_off: u32) u32 {
    var value: u32 = 0;
    for (0..4) |i| {
        value |= @as(u32, buf[byte_off + @as(u32, @intCast(i))]) << @intCast(i * 8);
    }
    return value;
}

pub const k_ra8_npu_max_models: u32 = 16;
pub const k_ra8_npu_xip_ospi_cs0_min: u32 = 0x8000_0000;
pub const k_ra8_npu_xip_ospi_cs1_min: u32 = 0x9000_0000;
pub const k_ra8_npu_xip_ospi_cs_size: u32 = 0x1000_0000;

pub const ra8_npu_arena_t = extern struct {
    base: [*c]u8 = null,
    bytes: u32 = 0,
};

pub const ra8_npu_flash_window_t = extern struct {
    mapped_base: ?*const anyopaque = null,
    xip_base: u32 = 0,
    window_bytes: u32 = 0,
};

pub const ra8_npu_model_entry_t = extern struct {
    blob: ?*const anyopaque = null,
    blob_bytes: u32 = 0,
    xip_addr: u32 = 0,
};

pub const ra8_npu_model_table_t = extern struct {
    models: [*c]const ra8_npu_model_entry_t = null,
    count: u32 = 0,
};

pub extern fn ra8_npu_load(blob: ?*const anyopaque, blob_bytes: u32, arena: ?*const ra8_npu_arena_t, out_job: ?*ra8_npu_job_t) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_arena_bytes(blob: ?*const anyopaque, blob_bytes: u32, out_bytes: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_model_from_flash(window: ?*const ra8_npu_flash_window_t, xip_offset: u32, blob_bytes: u32, out_entry: ?*ra8_npu_model_entry_t) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_shared_arena_bytes(table: ?*const ra8_npu_model_table_t, out_bytes: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_table_load(table: ?*const ra8_npu_model_table_t, model_index: u32, shared_arena: ?*const ra8_npu_arena_t, out_job: ?*ra8_npu_job_t) callconv(.c) ra8_err_t;

const s_ra8_npu_model_addk_fake_data align(4) = [_]u8{
    0x4E, 0x50, 0x55, 0x31, 0x01, 0x00, 0x00, 0x00, 0xE4, 0x00, 0x00, 0x00, 0x03, 0x00, 0x00, 0x00,
    0x50, 0x00, 0x00, 0x00, 0x14, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x47, 0x1D, 0x0E, 0x41,
    0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x64, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0xA4, 0x00, 0x00, 0x00,
    0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x02, 0x00, 0x55, 0x5E, 0x01, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00,
    0x11, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x03, 0x0A, 0x11, 0x18, 0x1F, 0x26, 0x2D, 0x34, 0x3B, 0x42, 0x49, 0x50,
    0x57, 0x5E, 0x65, 0x6C, 0x73, 0x7A, 0x81, 0x88, 0x8F, 0x96, 0x9D, 0xA4, 0xAB, 0xB2, 0xB9, 0xC0,
    0xC7, 0xCE, 0xD5, 0xDC, 0xE3, 0xEA, 0xF1, 0xF8, 0xFF, 0x06, 0x0D, 0x14, 0x1B, 0x22, 0x29, 0x30,
    0x37, 0x3E, 0x45, 0x4C, 0x53, 0x5A, 0x61, 0x68, 0x6F, 0x76, 0x7D, 0x84, 0x8B, 0x92, 0x99, 0xA0,
    0xA7, 0xAE, 0xB5, 0xBC,
};

pub fn ra8_npu_model_addk_fake_blob() [*c]const u8 {
    return &s_ra8_npu_model_addk_fake_data;
}

pub fn ra8_npu_model_addk_fake_bytes() u32 {
    return @intCast(s_ra8_npu_model_addk_fake_data.len);
}

// ---- LevelX & lx_fs_backend & lx_nor_fake_ram ------------------------------
pub const ULONG = c_ulong;
pub const UINT = c_uint;
pub const LX_SUCCESS: UINT = 0;

pub const LxReadFn = *const fn (?*ULONG, ?*ULONG, ULONG) callconv(.c) UINT;
pub const LxWriteFn = *const fn (?*ULONG, ?*ULONG, ULONG) callconv(.c) UINT;
pub const LxEraseFn = *const fn (ULONG, ULONG) callconv(.c) UINT;
pub const LxVerifyFn = *const fn (ULONG) callconv(.c) UINT;
pub const LxSysErrFn = *const fn (UINT) callconv(.c) UINT;
pub const LxInitFn = *const fn (?*LX_NOR_FLASH) callconv(.c) UINT;

pub const LX_NOR_FLASH = extern struct {
    lx_nor_flash_state: ULONG = 0,
    lx_nor_flash_total_blocks: ULONG = 0,
    lx_nor_flash_words_per_block: ULONG = 0,
    lx_nor_flash_total_physical_sectors: ULONG = 0,
    lx_nor_flash_physical_sectors_per_block: ULONG = 0,
    lx_nor_flash_base_address: ?[*]ULONG = null,

    lx_nor_flash_words_per_sector: ULONG = 0,
    lx_nor_flash_mapped_block_sectors: ULONG = 0,
    lx_nor_flash_obsolete_block_sectors: ULONG = 0,
    lx_nor_flash_free_block_sectors: ULONG = 0,
    lx_nor_flash_sector_mapping_cache_enabled: ULONG = 0,
    lx_nor_flash_free_physical_sectors: ULONG = 0,
    lx_nor_flash_mapped_physical_sectors: ULONG = 0,
    lx_nor_flash_obsolete_physical_sectors: ULONG = 0,
    lx_nor_flash_minimum_erase_count: ULONG = 0,
    lx_nor_flash_minimum_erased_blocks: ULONG = 0,
    lx_nor_flash_maximum_erase_count: ULONG = 0,
    lx_nor_flash_maximum_erased_blocks: ULONG = 0,
    _lx_reserved_counter_12: ULONG = 0,
    _lx_reserved_counter_13: ULONG = 0,
    lx_nor_flash_diagnostic_sector_writes: ULONG = 0,
    lx_nor_flash_diagnostic_sector_reads: ULONG = 0,
    lx_nor_flash_diagnostic_sector_cache_hits: ULONG = 0,
    lx_nor_flash_diagnostic_sector_cache_misses: ULONG = 0,
    lx_nor_flash_diagnostic_physical_block_allocates: ULONG = 0,
    _lx_reserved_counters: [12]ULONG = @splat(0),

    lx_nor_flash_driver_read: ?LxReadFn = null,
    lx_nor_flash_driver_write: ?LxWriteFn = null,
    lx_nor_flash_driver_block_erase: ?LxEraseFn = null,
    lx_nor_flash_driver_block_erased_verify: ?LxVerifyFn = null,
    lx_nor_flash_driver_system_error: ?LxSysErrFn = null,
    lx_nor_flash_sector_buffer: ?[*]ULONG = null,

    _tail: if (@sizeOf(ULONG) == 8) [64]u64 else [79]u32 = @splat(0),
};

pub extern fn _lx_nor_flash_initialize() callconv(.c) UINT;
pub extern fn _lx_nor_flash_format(nor_flash: ?*LX_NOR_FLASH, name: [*c]u8, driver_init: ?LxInitFn, extended_info: ?*anyopaque) callconv(.c) UINT;
pub extern fn _lx_nor_flash_open(nor_flash: ?*LX_NOR_FLASH, name: [*c]u8, driver_init: ?LxInitFn) callconv(.c) UINT;
pub extern fn _lx_nor_flash_close(nor_flash: ?*LX_NOR_FLASH) callconv(.c) UINT;

pub const lx_nor_flash_initialize = _lx_nor_flash_initialize;
pub const lx_nor_flash_format = _lx_nor_flash_format;
pub const lx_nor_flash_open = _lx_nor_flash_open;
pub const lx_nor_flash_close = _lx_nor_flash_close;

pub extern fn lx_fs_backend_bind(nor_flash: ?*LX_NOR_FLASH, out: ?*ra8_fs_backend_t) callconv(.c) ra8_err_t;
pub extern fn lx_nor_fake_ram_init(nor_flash: ?*LX_NOR_FLASH) callconv(.c) UINT;
pub extern fn lx_nor_fake_ram_wipe() callconv(.c) void;
pub extern fn lx_nor_fake_ram_fail_writes(count: UINT) callconv(.c) void;

// ---- fw_cache_store & ra8_vsource & cache-store test fixture constants -----
pub const fw_cache_store_nor_init_fn = ?*const fn (?*LX_NOR_FLASH) callconv(.c) UINT;

pub const k_ra8_cache_store_sector_bytes: u32 = 512;
pub const k_ra8_cache_store_min_sectors: u32 = 8;
pub const k_ra8_cache_store_overprov_pct: u32 = 20;
pub const k_ra8_cache_store_max_overprov: u32 = 90;

pub const k_ra8_cs_super_magic: u32 = 0x5243_5331;
pub const k_ra8_cs_entry_magic: u32 = 0x5243_5345;
pub const k_ra8_cs_format_version: u32 = 1;
pub const k_ra8_cs_dirty: u32 = 0;
pub const k_ra8_cs_clean: u32 = 1;

pub const fw_cache_store_entry_t = extern struct {
    key: u32 = 0,
    start_sector: u32 = 0,
    byte_len: u32 = 0,
    sector_count: u16 = 0,
    flags: u8 = 0,
    reserved: u8 = 0,
};

pub const fw_cache_store_t = extern struct {
    flash: ?*LX_NOR_FLASH = null,
    index: [*c]fw_cache_store_entry_t = null,
    staging: [*c]u8 = null,
    index_cap: u16 = 0,
    checkpoint_dirs: u16 = 0,
    logical_sectors: u32 = 0,
    log_start: u32 = 0,
    data_capacity: u32 = 0,
    live_sectors: u32 = 0,
    next_seq: u32 = 0,
    checkpoint_seq: u32 = 0,
    flash_state: u8 = 0,
    inited: bool = false,
};

pub const fw_cache_store_reader_t = extern struct {
    store: ?*const fw_cache_store_t = null,
    data_start: u32 = 0,
    data_sectors: u32 = 0,
    byte_len: u32 = 0,
};

pub const fw_cache_store_cfg_t = extern struct {
    nor_flash: ?*LX_NOR_FLASH = null,
    nor_driver_init: fw_cache_store_nor_init_fn = null,
    name: [*c]const u8 = null,
    index: [*c]fw_cache_store_entry_t = null,
    staging: [*c]u8 = null,
    staging_bytes: u32 = 0,
    logical_sectors: u32 = 0,
    index_cap: u16 = 0,
    overprovision_pct: u8 = 0,
    format: bool = false,
};

pub const ra8_cs_super_t = extern struct {
    magic: u32 = 0,
    version: u32 = 0,
    seq: u32 = 0,
    clean: u32 = 0,
    entry_count: u32 = 0,
    live_sectors: u32 = 0,
    next_seq: u32 = 0,
    log_start: u32 = 0,
    data_capacity: u32 = 0,
    logical_sectors: u32 = 0,
    crc: u32 = 0,
};

pub const ra8_cs_entry_hdr_t = extern struct {
    magic: u32 = 0,
    seq: u32 = 0,
    key: u32 = 0,
    byte_len: u32 = 0,
    start_sector: u32 = 0,
    sector_count: u16 = 0,
    flags: u16 = 0,
    hdr_crc: u32 = 0,
};

pub extern fn fw_cache_store_init(store: ?*fw_cache_store_t, cfg: ?*const fw_cache_store_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_cache_store_put(store: ?*fw_cache_store_t, key: u32, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn fw_cache_store_get(store: ?*const fw_cache_store_t, key: u32, out_reader: ?*fw_cache_store_reader_t) callconv(.c) ra8_err_t;
pub extern fn fw_cache_store_read(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn fw_cache_store_evict(store: ?*fw_cache_store_t, key: u32) callconv(.c) ra8_err_t;
pub extern fn fw_cache_store_pin(store: ?*fw_cache_store_t, key: u32, pin: bool) callconv(.c) ra8_err_t;
pub extern fn fw_cache_store_sync(store: ?*fw_cache_store_t) callconv(.c) ra8_err_t;
pub extern fn fw_cache_store_close(store: ?*fw_cache_store_t) callconv(.c) ra8_err_t;

pub extern fn priv_cache_store_crc32(data: [*c]const u8, len: u32) callconv(.c) u32;
pub extern fn priv_cache_store_sector_read(store: ?*const fw_cache_store_t, sector: u32, out512: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn priv_cache_store_sector_write(store: ?*fw_cache_store_t, sector: u32, in512: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn priv_cache_store_sector_release(store: ?*fw_cache_store_t, sector: u32) callconv(.c) ra8_err_t;
pub extern fn priv_cache_store_index_find(store: ?*const fw_cache_store_t, key: u32) callconv(.c) i32;
pub extern fn priv_cache_store_index_add(store: ?*fw_cache_store_t, key: u32, start_sector: u32, sector_count: u16, byte_len: u32, pinned: bool) callconv(.c) i32;

pub const ra8_vsource_read_fn = ?*const fn (?*anyopaque, u64, [*c]u8, u32) callconv(.c) ra8_err_t;
pub const ra8_vsource_obj_t = extern struct {
    read: ra8_vsource_read_fn = null,
    ctx: ?*anyopaque = null,
    xip: [*c]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};
pub const ra8_vsource_t = extern struct {
    objs: [*c]ra8_vsource_obj_t = null,
    cap: u32 = 0,
    count: u32 = 0,
};

pub extern fn ra8_vsource_init(vs: ?*ra8_vsource_t, objs: [*c]ra8_vsource_obj_t, cap: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_add_paged(vs: ?*ra8_vsource_t, read: ra8_vsource_read_fn, ctx: ?*anyopaque, base: u64, size: u64, out_id: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, frame: [*c]u8, frame_bytes: u32) callconv(.c) ra8_err_t;

// Cache-store test fixture constants (from ra8_cache_store_fixture.h)
pub const k_cs_seed_roundtrip: u8 = 7;
pub const k_cs_seed_vsource: u8 = 33;
pub const k_cs_seed_evict_reuse: u8 = 9;
pub const k_cs_seed_pinned: u8 = 5;
pub const k_cs_seed_checkpoint_a: u8 = 11;
pub const k_cs_seed_checkpoint_b: u8 = 22;
pub const k_cs_seed_replay_a: u8 = 44;
pub const k_cs_seed_replay_b: u8 = 55;
pub const k_cs_seed_post_replay: u8 = 66;
pub const k_cs_seed_torn_tail: u8 = 0x5A;
pub const k_cs_seed_evicted_before_crash: u8 = 12;
pub const k_cs_seed_survives_crash: u8 = 34;
pub const k_cs_seed_bad_header_scan: u8 = 21;
pub const k_cs_seed_corrupt_super_base: u8 = 70;

pub const k_cs_plant_sector_bad_start: u16 = 20;
pub const k_cs_plant_sector_zero_count: u16 = 22;
pub const k_cs_plant_sector_overrun: u16 = 24;
pub const k_cs_plant_sector_bad_crc: u16 = 26;
pub const k_cs_plant_start_mismatch: u16 = 999;
pub const k_cs_plant_count_past_media: u16 = 60000;

pub const k_cs_bytes_index_filler: u16 = 100;
pub const k_cs_bytes_sub_sector: u16 = 300;
pub const k_cs_bytes_post_replay: u16 = 400;
pub const k_cs_bytes_survives_crash: u16 = 500;
pub const k_cs_bytes_two_sector: u16 = 600;
pub const k_cs_bytes_entry_a: u16 = 700;
pub const k_cs_bytes_replay_b: u16 = 900;
pub const k_cs_bytes_evict_reuse: u16 = 1000;
pub const k_cs_bytes_checkpoint_b: u16 = 1300;
pub const k_cs_bytes_three_sector: u16 = 1500;
pub const k_cs_bytes_budget_hog: u16 = 24000;

pub const k_cs_tail_frame_payload_bytes: u16 = 476;
pub const k_cs_key_budget_base: u16 = 2000;
pub const k_cs_budget_put_attempts: u16 = 20;

pub const k_cs_plant_key_base: u32 = 0xDEAD_0000;
pub const k_cs_super_crc_corrupt: u32 = 0xDEAD_BEEF;
pub const k_cs_super_magic_corrupt: u32 = 0x0BAD_C0DE;
pub const k_cs_hdr_crc_corrupt: u32 = 0x1234_ABCD;

pub const k_cs_overprovision_pct_rejected: u8 = 99;

pub const k_t_index_cap: u32 = 16;
pub const k_t_logical: u32 = 200;
pub const k_t_sector_bytes: u32 = 512;
pub const k_t_key_a: u32 = 0xA1A1_A1A1;
pub const k_t_key_b: u32 = 0xB2B2_B2B2;
pub const k_t_key_c: u32 = 0xC3C3_C3C3;
pub const k_t_flash_pool: u32 = 40;

// ---- libc getenv & pure-Zig fixture file read helper for exfat_fs_test -----
pub extern fn getenv(name: [*:0]const u8) callconv(.c) ?[*:0]const u8;

pub const k_ra8_test_file_ok: u32 = 0;
pub const k_ra8_test_file_invalid: u32 = 1;
pub const k_ra8_test_file_capacity: u32 = 2;
pub const k_ra8_test_file_error: u32 = 3;

pub const ra8_test_file_result_t = struct {
    status: u32 = k_ra8_test_file_invalid,
    required: usize = 0,
    supplied: usize = 0,
    transferred: usize = 0,
    error_number: c_int = 0,
};

pub fn internal_test_file_read(
    path: [*:0]const u8,
    destination: ?[*]u8,
    destination_capacity: usize,
    staging: ?[*]u8,
    staging_capacity: usize,
) ra8_test_file_result_t {
    const supplied = @min(destination_capacity, staging_capacity);
    var res: ra8_test_file_result_t = .{ .supplied = supplied };
    const fd = std.c.open(path, .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true, .NONBLOCK = true }, @as(std.c.mode_t, 0));
    if (fd < 0) {
        res.status = k_ra8_test_file_error;
        return res;
    }
    defer _ = std.c.close(fd);
    const end_off = std.c.lseek(fd, 0, std.c.SEEK.END);
    if (end_off < 0) {
        res.status = k_ra8_test_file_error;
        return res;
    }
    const size: usize = @intCast(end_off);
    res.required = size;
    if (size > supplied) {
        res.status = k_ra8_test_file_capacity;
        return res;
    }
    if (size == 0) {
        res.status = k_ra8_test_file_ok;
        return res;
    }
    const dst = destination orelse return res;
    const stg = staging orelse return res;
    var off: usize = 0;
    while (off < size) {
        const n = std.c.pread(fd, stg + off, size - off, @intCast(off));
        if (n <= 0) {
            res.status = k_ra8_test_file_error;
            return res;
        }
        off += @intCast(n);
    }
    @memcpy(dst[0..size], stg[0..size]);
    res.transferred = size;
    res.status = k_ra8_test_file_ok;
    return res;
}

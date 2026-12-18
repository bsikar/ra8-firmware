// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/zig_host/misc_part1_a_tests.zig`
//! and `tests/zig_host/misc_part1_b_tests.zig` (except `ra8_board_ra8p1_cov_test.zig`,
//! which uses `misc_part1_ra8p1_compat.zig`).
//!
//! Every `extern struct` layout, enum width, constant value, and `extern fn`
//! signature is verified directly against the authoritative C headers and Zig
//! C-ABI implementations.

const builtin = @import("builtin");
const std = @import("std");
const common = @import("ui_common_compat");
const soc = @import("soc_ra8");
const fw_epub = @import("fw_epub");
const fw_comic = @import("fw_comic");

// ============================================================================
// Re-exports from ui_common_compat
// ============================================================================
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
pub const k_ra8_err_estop = common.k_ra8_err_estop;
pub const k_ra8_err_not_empty = common.k_ra8_err_not_empty;
pub const k_ra8_err_access_denied = common.k_ra8_err_access_denied;

pub const k_ra8_err_hw_init_failed = common.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = common.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_gpio_conflict = common.k_ra8_err_gpio_conflict;
pub const k_ra8_err_gpio_invalid_port = common.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = common.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_out_of_range = common.k_ra8_err_out_of_range;
pub const k_ra8_err_hw_unmapped = common.k_ra8_err_hw_unmapped;

pub const k_ra8_err_rtos_error = common.k_ra8_err_rtos_error;
pub const k_ra8_err_rtos_thread_create = common.k_ra8_err_rtos_thread_create;
pub const k_ra8_err_rtos_semaphore = common.k_ra8_err_rtos_semaphore;
pub const k_ra8_err_rtos_mutex = common.k_ra8_err_rtos_mutex;
pub const k_ra8_err_rtos_queue = common.k_ra8_err_rtos_queue;
pub const k_ra8_err_rtos_timer = common.k_ra8_err_rtos_timer;

pub const k_ra8_err_comm_error = common.k_ra8_err_comm_error;
pub const k_ra8_err_spi_error = common.k_ra8_err_spi_error;
pub const k_ra8_err_uart_error = common.k_ra8_err_uart_error;
pub const k_ra8_err_i2c_error = common.k_ra8_err_i2c_error;
pub const k_ra8_err_crc_mismatch = common.k_ra8_err_crc_mismatch;
pub const k_ra8_err_protocol_error = common.k_ra8_err_protocol_error;
pub const k_ra8_err_nack = common.k_ra8_err_nack;
pub const k_ra8_err_conflict = common.k_ra8_err_conflict;
pub const k_ra8_err_retry_limit = common.k_ra8_err_retry_limit;

pub const k_ra8_err_validation_failed = common.k_ra8_err_validation_failed;
pub const k_ra8_err_checksum_mismatch = common.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_range_check_failed = common.k_ra8_err_range_check_failed;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;
pub const k_ra8_err_decomp_output_cap = common.k_ra8_err_decomp_output_cap;
pub const k_ra8_err_decomp_ratio = common.k_ra8_err_decomp_ratio;
pub const k_ra8_err_decomp_entries = common.k_ra8_err_decomp_entries;
pub const k_ra8_err_decomp_depth = common.k_ra8_err_decomp_depth;
pub const k_ra8_err_decomp_iterations = common.k_ra8_err_decomp_iterations;

pub inline fn ra8_err_is_error(err: ra8_err_t) bool {
    return err != k_ra8_ok;
}

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_limits_t = common.ra8_fake_mmio_limits_t;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const ra8_mstp_t = common.ra8_mstp_t;
pub const ra8_mstp = common.ra8_mstp;
pub const r_mstp_regs_t = common.r_mstp_regs_t;
pub const k_ra8_mstp_sram0 = common.k_ra8_mstp_sram0;
pub const k_ra8_mstp_sram1 = common.k_ra8_mstp_sram1;
pub const k_ra8_mstp_sram2 = common.k_ra8_mstp_sram2;
pub const k_ra8_mstp_sram3 = common.k_ra8_mstp_sram3;
pub const k_ra8_mstp_dmac0_dtc0 = common.k_ra8_mstp_dmac0_dtc0;
pub const k_ra8_mstp_dmac1_dtc1 = common.k_ra8_mstp_dmac1_dtc1;
pub const k_ra8_mstp_i3c = common.k_ra8_mstp_i3c;
pub const k_ra8_mstp_iic2 = common.k_ra8_mstp_iic2;
pub const k_ra8_mstp_iic1 = common.k_ra8_mstp_iic1;
pub const k_ra8_mstp_iic0 = common.k_ra8_mstp_iic0;
pub const k_ra8_mstp_usbfs = common.k_ra8_mstp_usbfs;
pub const k_ra8_mstp_usbhs = common.k_ra8_mstp_usbhs;
pub const k_ra8_mstp_ospi0 = common.k_ra8_mstp_ospi0;
pub const k_ra8_mstp_ospi1 = common.k_ra8_mstp_ospi1;
pub const k_ra8_mstp_spi1 = common.k_ra8_mstp_spi1;
pub const k_ra8_mstp_spi0 = common.k_ra8_mstp_spi0;
pub const k_ra8_mstp_sci9 = common.k_ra8_mstp_sci9;
pub const k_ra8_mstp_sci8 = common.k_ra8_mstp_sci8;
pub const k_ra8_mstp_sci7 = common.k_ra8_mstp_sci7;
pub const k_ra8_mstp_sci6 = common.k_ra8_mstp_sci6;
pub const k_ra8_mstp_sci5 = common.k_ra8_mstp_sci5;
pub const k_ra8_mstp_sci4 = common.k_ra8_mstp_sci4;
pub const k_ra8_mstp_sci3 = common.k_ra8_mstp_sci3;
pub const k_ra8_mstp_sci2 = common.k_ra8_mstp_sci2;
pub const k_ra8_mstp_sci1 = common.k_ra8_mstp_sci1;
pub const k_ra8_mstp_sci0 = common.k_ra8_mstp_sci0;
pub const k_ra8_mstp_cac = common.k_ra8_mstp_cac;
pub const k_ra8_mstp_crc = common.k_ra8_mstp_crc;
pub const k_ra8_mstp_glcdc = common.k_ra8_mstp_glcdc;
pub const k_ra8_mstp_drw = common.k_ra8_mstp_drw;
pub const k_ra8_mstp_ssie1 = common.k_ra8_mstp_ssie1;
pub const k_ra8_mstp_ssie0 = common.k_ra8_mstp_ssie0;
pub const k_ra8_mstp_mipi_dsi = common.k_ra8_mstp_mipi_dsi;
pub const k_ra8_mstp_sdhi1 = common.k_ra8_mstp_sdhi1;
pub const k_ra8_mstp_sdhi0 = common.k_ra8_mstp_sdhi0;
pub const k_ra8_mstp_doc = common.k_ra8_mstp_doc;
pub const k_ra8_mstp_elc = common.k_ra8_mstp_elc;
pub const k_ra8_mstp_ceu = common.k_ra8_mstp_ceu;
pub const k_ra8_mstp_mipi_csi = common.k_ra8_mstp_mipi_csi;
pub const k_ra8_mstp_pdmif = common.k_ra8_mstp_pdmif;
pub const k_ra8_mstp_canfd1 = common.k_ra8_mstp_canfd1;
pub const k_ra8_mstp_canfd0 = common.k_ra8_mstp_canfd0;
pub const k_ra8_mstp_ethphyclk = common.k_ra8_mstp_ethphyclk;
pub const k_ra8_mstp_eswm = common.k_ra8_mstp_eswm;
pub const k_ra8_mstp_rsip = common.k_ra8_mstp_rsip;
pub const k_ra8_mstp_agt1 = common.k_ra8_mstp_agt1;
pub const k_ra8_mstp_agt0 = common.k_ra8_mstp_agt0;
pub const k_ra8_mstp_pdg = common.k_ra8_mstp_pdg;
pub const k_ra8_mstp_poeg_d = common.k_ra8_mstp_poeg_d;
pub const k_ra8_mstp_poeg_c = common.k_ra8_mstp_poeg_c;
pub const k_ra8_mstp_poeg_b = common.k_ra8_mstp_poeg_b;
pub const k_ra8_mstp_poeg_a = common.k_ra8_mstp_poeg_a;
pub const k_ra8_mstp_dac12_1 = common.k_ra8_mstp_dac12_1;
pub const k_ra8_mstp_dac12_0 = common.k_ra8_mstp_dac12_0;
pub const k_ra8_mstp_adc16h = common.k_ra8_mstp_adc16h;
pub const k_ra8_mstp_tsn = common.k_ra8_mstp_tsn;
pub const k_ra8_mstp_acmphs3 = common.k_ra8_mstp_acmphs3;
pub const k_ra8_mstp_acmphs2 = common.k_ra8_mstp_acmphs2;
pub const k_ra8_mstp_acmphs1 = common.k_ra8_mstp_acmphs1;
pub const k_ra8_mstp_acmphs0 = common.k_ra8_mstp_acmphs0;
pub const k_ra8_mstp_ulpt1 = common.k_ra8_mstp_ulpt1;
pub const k_ra8_mstp_ulpt0 = common.k_ra8_mstp_ulpt0;
pub const k_ra8_mstp_gpt13 = common.k_ra8_mstp_gpt13;
pub const k_ra8_mstp_gpt12 = common.k_ra8_mstp_gpt12;
pub const k_ra8_mstp_gpt11 = common.k_ra8_mstp_gpt11;
pub const k_ra8_mstp_gpt10 = common.k_ra8_mstp_gpt10;
pub const k_ra8_mstp_gpt4_9 = common.k_ra8_mstp_gpt4_9;
pub const k_ra8_mstp_gpt3 = common.k_ra8_mstp_gpt3;
pub const k_ra8_mstp_gpt2 = common.k_ra8_mstp_gpt2;
pub const k_ra8_mstp_gpt1 = common.k_ra8_mstp_gpt1;
pub const k_ra8_mstp_gpt0 = common.k_ra8_mstp_gpt0;

pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

pub const ra8_log_byte_sink_fn_t = common.ra8_log_byte_sink_fn_t;
pub const ra8_log_emit_error = common.ra8_log_emit_error;
pub const ra8_log_emit_warn = common.ra8_log_emit_warn;
pub const ra8_log_emit_info = common.ra8_log_emit_info;
pub const ra8_log_emit_error_val = common.ra8_log_emit_error_val;
pub const ra8_log_emit_info_val = common.ra8_log_emit_info_val;
pub const ra8_log_emit_debug = common.ra8_log_emit_debug;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;

// ============================================================================
// Standard C / POSIX libc bindings (x86_64-linux-gnu & macOS)
// ============================================================================
pub const SIZE_MAX: usize = std.math.maxInt(usize);

pub const max_align_t = extern struct {
    ll: c_longlong = 0,
    ld: c_longdouble = 0,
};

pub const mode_t = if (builtin.os.tag == .macos) u16 else u32;

pub const struct_stat = if (builtin.os.tag == .macos) extern struct {
    st_dev: i32 = 0,
    st_mode: u16 = 0,
    st_nlink: u16 = 0,
    st_ino: u64 = 0,
    _pad: [128]u8 = @splat(0),
} else extern struct {
    st_dev: u64 = 0,
    st_ino: u64 = 0,
    _pad: [128]u8 = @splat(0),
};

pub const O_RDONLY: c_int = 0;
pub const O_WRONLY: c_int = 1;
pub const O_CREAT: c_int = if (builtin.os.tag == .macos) 0x0200 else 0x0040;
pub const O_EXCL: c_int = if (builtin.os.tag == .macos) 0x0800 else 0x0080;
pub const O_DIRECTORY: c_int = if (builtin.os.tag == .macos) 0x00100000 else 0x00010000;
pub const O_NOFOLLOW: c_int = if (builtin.os.tag == .macos) 0x00000100 else 0x00020000;
pub const O_CLOEXEC: c_int = if (builtin.os.tag == .macos) 0x01000000 else 0x00080000;
pub const AT_REMOVEDIR: c_int = if (builtin.os.tag == .macos) 0x0080 else 0x0200;

pub const EINTR: c_int = 4;
pub const EIO: c_int = 5;
pub const EINVAL: c_int = 22;

pub const RA8_POSIX_CLOSE_WRAP_TEST: c_int = 1;

pub extern "c" fn open(path: [*c]const u8, oflag: c_int, ...) callconv(.c) c_int;
pub extern "c" fn openat(dirfd: c_int, path: [*c]const u8, oflag: c_int, ...) callconv(.c) c_int;
pub extern "c" fn close(fd: c_int) callconv(.c) c_int;
pub extern "c" fn write(fd: c_int, buf: ?*const anyopaque, count: usize) callconv(.c) isize;
pub extern "c" fn mkdir(path: [*c]const u8, mode: mode_t) callconv(.c) c_int;
pub extern "c" fn mkdirat(dirfd: c_int, path: [*c]const u8, mode: mode_t) callconv(.c) c_int;
pub extern "c" fn rmdir(path: [*c]const u8) callconv(.c) c_int;
pub extern "c" fn unlink(path: [*c]const u8) callconv(.c) c_int;
pub extern "c" fn unlinkat(dirfd: c_int, path: [*c]const u8, flags: c_int) callconv(.c) c_int;
pub extern "c" fn symlink(target: [*c]const u8, linkpath: [*c]const u8) callconv(.c) c_int;
pub extern "c" fn symlinkat(target: [*c]const u8, newdirfd: c_int, linkpath: [*c]const u8) callconv(.c) c_int;
pub extern "c" fn stat(path: [*c]const u8, buf: [*c]struct_stat) callconv(.c) c_int;
pub extern "c" fn fstat(fd: c_int, buf: [*c]struct_stat) callconv(.c) c_int;
pub extern "c" fn mkdtemp(template: [*c]u8) callconv(.c) [*c]u8;
pub extern "c" fn chdir(path: [*c]const u8) callconv(.c) c_int;
pub extern "c" fn fchdir(fd: c_int) callconv(.c) c_int;

// ============================================================================
// fw_if_fs*.h / fw_fs.h / ra8_io_*.h
// ============================================================================
pub const k_fw_fs_path_cap: u16 = 512;

pub const fw_fs_node_type_t = u8;
pub const k_fw_fs_node_none: fw_fs_node_type_t = 0;
pub const k_fw_fs_node_file: fw_fs_node_type_t = 1;
pub const k_fw_fs_node_directory: fw_fs_node_type_t = 2;
pub const k_fw_fs_node_symlink: fw_fs_node_type_t = 3;
pub const k_fw_fs_node_other: fw_fs_node_type_t = 4;

pub const fw_fs_open_mode_t = u8;
pub const k_fw_fs_open_read: fw_fs_open_mode_t = 0;
pub const k_fw_fs_open_write_truncate: fw_fs_open_mode_t = 1;
pub const k_fw_fs_open_append: fw_fs_open_mode_t = 2;
pub const k_fw_fs_open_create_new: fw_fs_open_mode_t = 3;

pub const fw_fs_transaction_policy_t = u8;
pub const k_fw_fs_txn_create_new: fw_fs_transaction_policy_t = 0;
pub const k_fw_fs_txn_replace_atomic: fw_fs_transaction_policy_t = 1;

pub const fw_fs_capability_t = u32;
pub const k_fw_fs_cap_namespace: fw_fs_capability_t = 1 << 0;
pub const k_fw_fs_cap_stream: fw_fs_capability_t = 1 << 1;
pub const k_fw_fs_cap_space_query: fw_fs_capability_t = 1 << 2;
pub const k_fw_fs_cap_same_volume_rename: fw_fs_capability_t = 1 << 3;
pub const k_fw_fs_cap_atomic_replace: fw_fs_capability_t = 1 << 4;
pub const k_fw_fs_cap_atomic_noreplace: fw_fs_capability_t = 1 << 5;
pub const k_fw_fs_cap_create_exclusive: fw_fs_capability_t = 1 << 6;
pub const k_fw_fs_cap_file_sync: fw_fs_capability_t = 1 << 7;
pub const k_fw_fs_cap_durable_file_sync: fw_fs_capability_t = 1 << 8;
pub const k_fw_fs_cap_durable_directory_sync: fw_fs_capability_t = 1 << 9;
pub const k_fw_fs_cap_transactions: fw_fs_capability_t = 1 << 10;
pub const k_fw_fs_cap_symlinks: fw_fs_capability_t = 1 << 11;
pub const k_fw_fs_cap_rejects_symlink_walk: fw_fs_capability_t = 1 << 12;
pub const k_fw_fs_cap_case_sensitive: fw_fs_capability_t = 1 << 13;
pub const k_fw_fs_cap_removable_media: fw_fs_capability_t = 1 << 14;
pub const k_fw_fs_cap_thread_safe: fw_fs_capability_t = 1 << 15;
pub const k_fw_fs_cap_created_time: fw_fs_capability_t = 1 << 16;
pub const k_fw_fs_cap_modified_time: fw_fs_capability_t = 1 << 17;
pub const k_fw_fs_cap_accessed_time: fw_fs_capability_t = 1 << 18;

pub const fw_fs_caps_t = extern struct {
    max_file_bytes: u64 = 0,
    flags: u32 = 0,
    file_workspace_bytes: u32 = 0,
    directory_workspace_bytes: u32 = 0,
    transaction_workspace_bytes: u32 = 0,
    path_max_bytes: u16 = 0,
    name_max_bytes: u16 = 0,
    max_open_files: u16 = 0,
    max_open_directories: u16 = 0,
    file_workspace_align: u8 = 0,
    directory_workspace_align: u8 = 0,
    transaction_workspace_align: u8 = 0,
};

pub const fw_fs_datetime_t = extern struct {
    nanosecond: u32 = 0,
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
};

pub const fw_fs_timestamp_t = extern struct {
    value: fw_fs_datetime_t = .{},
    valid: bool = false,
    utc_offset_valid: bool = false,
};

pub const fw_fs_stat_t = extern struct {
    size_bytes: u64 = 0,
    created: fw_fs_timestamp_t = .{},
    modified: fw_fs_timestamp_t = .{},
    accessed: fw_fs_timestamp_t = .{},
    type: fw_fs_node_type_t = 0,
    exists: bool = false,
};

pub const fw_fs_dirent_t = extern struct {
    name: [*c]const u8 = null,
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    type: fw_fs_node_type_t = 0,
};

pub const fw_fs_dirent_value_t = extern struct {
    name: [k_fw_fs_path_cap]u8 = @splat(0),
    size_bytes: u64 = 0,
    name_bytes: u16 = 0,
    type: fw_fs_node_type_t = 0,
};

pub const fw_fs_space_t = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
};

pub const fw_fs_list_fn_t = ?*const fn (?*anyopaque, [*c]const fw_fs_dirent_t, [*c]bool) callconv(.c) ra8_err_t;
pub const fw_fs_validate_fn_t = ?*const fn (?*anyopaque, [*c]fw_fs_file_t) callconv(.c) ra8_err_t;

pub const fw_fs_namespace_iface_t = extern struct {
    stat: ?*const fn (?*anyopaque, [*c]const u8, [*c]fw_fs_stat_t) callconv(.c) ra8_err_t = null,
    listdir: ?*const fn (?*anyopaque, [*c]const u8, u32, fw_fs_list_fn_t, ?*anyopaque, [*c]u32, [*c]bool) callconv(.c) ra8_err_t = null,
    dir_open: ?*const fn (?*anyopaque, [*c]const u8, ?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    dir_next: ?*const fn (?*anyopaque, ?*anyopaque, [*c]fw_fs_dirent_value_t, [*c]bool) callconv(.c) ra8_err_t = null,
    dir_close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
    mkdir: ?*const fn (?*anyopaque, [*c]const u8) callconv(.c) ra8_err_t = null,
    unlink: ?*const fn (?*anyopaque, [*c]const u8) callconv(.c) ra8_err_t = null,
    rmdir: ?*const fn (?*anyopaque, [*c]const u8) callconv(.c) ra8_err_t = null,
    rename: ?*const fn (?*anyopaque, [*c]const u8, [*c]const u8, bool) callconv(.c) ra8_err_t = null,
    space: ?*const fn (?*anyopaque, [*c]fw_fs_space_t) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_stream_iface_t = extern struct {
    open: ?*const fn (?*anyopaque, [*c]const u8, fw_fs_open_mode_t, ?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, ?*anyopaque, [*c]u8, u32, [*c]u32) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*c]const u8, u32, [*c]u32) callconv(.c) ra8_err_t = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) ra8_err_t = null,
    tell: ?*const fn (?*anyopaque, ?*anyopaque, [*c]u64) callconv(.c) ra8_err_t = null,
    size: ?*const fn (?*anyopaque, ?*anyopaque, [*c]u64) callconv(.c) ra8_err_t = null,
    sync: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_transaction_iface_t = extern struct {
    begin: ?*const fn (?*anyopaque, ?*anyopaque, u32, [*c]const u8, fw_fs_transaction_policy_t) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*c]const u8, u32, [*c]u32) callconv(.c) ra8_err_t = null,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) callconv(.c) ra8_err_t = null,
    validate: ?*const fn (?*anyopaque, ?*anyopaque, fw_fs_validate_fn_t, ?*anyopaque) callconv(.c) ra8_err_t = null,
    commit: ?*const fn (?*anyopaque, ?*anyopaque, [*c]bool) callconv(.c) ra8_err_t = null,
    abort: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const fw_fs_namespace_t = extern struct {
    iface: [*c]const fw_fs_namespace_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_stream_port_t = extern struct {
    iface: [*c]const fw_fs_stream_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_transaction_port_t = extern struct {
    iface: [*c]const fw_fs_transaction_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_t = extern struct {
    names: fw_fs_namespace_t = .{},
    streams: fw_fs_stream_port_t = .{},
    transactions: fw_fs_transaction_port_t = .{},
    caps: fw_fs_caps_t = .{},
};

pub const fw_fs_file_t = extern struct {
    iface: [*c]const fw_fs_stream_iface_t = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

pub const fw_fs_dir_t = extern struct {
    iface: [*c]const fw_fs_namespace_iface_t = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    caps: fw_fs_caps_t = .{},
    is_open: bool = false,
};

pub const fw_fs_transaction_t = extern struct {
    iface: [*c]const fw_fs_transaction_iface_t = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    active: bool = false,
    validated: bool = false,
};

pub extern fn fw_fs_path_validate(caps: [*c]const fw_fs_caps_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_get_caps(fs: [*c]const fw_fs_t, out: [*c]fw_fs_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_stat(names: [*c]const fw_fs_namespace_t, path: [*c]const u8, out: [*c]fw_fs_stat_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_listdir(names: [*c]const fw_fs_namespace_t, path: [*c]const u8, max_entries: u32, callback: fw_fs_list_fn_t, callback_ctx: ?*anyopaque, out_count: [*c]u32, out_complete: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn fw_fs_dir_open(names: [*c]const fw_fs_namespace_t, path: [*c]const u8, directory: [*c]fw_fs_dir_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_dir_next(directory: [*c]fw_fs_dir_t, out: [*c]fw_fs_dirent_value_t, out_entry: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn fw_fs_dir_close(directory: [*c]fw_fs_dir_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_mkdir(names: [*c]const fw_fs_namespace_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_unlink(names: [*c]const fw_fs_namespace_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_rmdir(names: [*c]const fw_fs_namespace_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_rename(names: [*c]const fw_fs_namespace_t, old_path: [*c]const u8, new_path: [*c]const u8, replace: bool) callconv(.c) ra8_err_t;
pub extern fn fw_fs_space(names: [*c]const fw_fs_namespace_t, out: [*c]fw_fs_space_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_open(streams: [*c]const fw_fs_stream_port_t, path: [*c]const u8, mode: fw_fs_open_mode_t, file: [*c]fw_fs_file_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_read(file: [*c]fw_fs_file_t, dst: [*c]u8, cap: u32, out_read: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_write(file: [*c]fw_fs_file_t, source: [*c]const u8, length: u32, out_written: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_seek(file: [*c]fw_fs_file_t, absolute_offset: u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_tell(file: [*c]fw_fs_file_t, out_offset: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_file_size(file: [*c]fw_fs_file_t, out_size: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_sync(file: [*c]fw_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_close(file: [*c]fw_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_begin(port: [*c]const fw_fs_transaction_port_t, destination: [*c]const u8, policy: fw_fs_transaction_policy_t, transaction: [*c]fw_fs_transaction_t, workspace: ?*anyopaque, workspace_size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_write(transaction: [*c]fw_fs_transaction_t, source: [*c]const u8, length: u32, out_written: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_seek(transaction: [*c]fw_fs_transaction_t, absolute_offset: u64) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_validate(transaction: [*c]fw_fs_transaction_t, validator: fw_fs_validate_fn_t, validator_ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_commit(transaction: [*c]fw_fs_transaction_t, out_published: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn fw_fs_transaction_abort(transaction: [*c]fw_fs_transaction_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_bind(out: [*c]fw_fs_t, namespace_iface: [*c]const fw_fs_namespace_iface_t, stream_iface: [*c]const fw_fs_stream_iface_t, transaction_iface: [*c]const fw_fs_transaction_iface_t, ctx: ?*anyopaque, caps: [*c]const fw_fs_caps_t) callconv(.c) ra8_err_t;

// ---- fw_if_fs_posix.h / fw_if_fs_posix_internal.h --------------------------
pub const fw_fs_posix_cfg_t = extern struct {
    root_path: [*c]const u8 = null,
    removable_media: bool = false,
};

pub const fw_fs_posix_state_t = extern struct {
    root_fd: c_int = 0,
    transaction_id: u32 = 0,
    removable_media: bool = false,
    atomic_noreplace: bool = false,
    initialized: bool = false,
};

pub const k_posix_component_cap: u16 = 256;

pub const posix_root_alias_t = u8;
pub const k_posix_root_alias_none: posix_root_alias_t = 0;
pub const k_posix_root_alias_tmp: posix_root_alias_t = 1;
pub const k_posix_root_alias_var: posix_root_alias_t = 2;

pub const fw_fs_posix_test_dir_read_fn_t = ?*const fn (?*anyopaque, c_int, [*c]u8, u32, [*c]c_int) callconv(.c) i64;

pub extern fn fw_fs_posix_init(out: [*c]fw_fs_t, state: [*c]fw_fs_posix_state_t, cfg: [*c]const fw_fs_posix_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_fs_posix_deinit(state: [*c]fw_fs_posix_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_posix_test_set_directory_reader(reader: fw_fs_posix_test_dir_read_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn priv_fs_posix_close_fd(fd: [*c]c_int) callconv(.c) ra8_err_t;
pub extern fn priv_fs_posix_close_fd_preserve(fd: [*c]c_int, primary: ra8_err_t) callconv(.c) ra8_err_t;
pub extern fn priv_fs_posix_root_alias_classify(component: [*c]const u8, target: [*c]const u8, target_bytes: usize, out_alias: [*c]posix_root_alias_t) callconv(.c) ra8_err_t;
pub extern fn priv_fs_posix_root_alias_open(root_fd: c_int, alias: posix_root_alias_t, out_fd: [*c]c_int) callconv(.c) ra8_err_t;

// ---- fw_fs.h / ra8_io_blockdev*.h / ra8_io_vfs.h / fw_if_fs_ra8_vfs.h ------
pub const k_ra8_io_block_size_bytes: u16 = 512;
pub const k_ra8_io_vfs_name_max: u8 = 16;
pub const k_fw_fs_ra8_vfs_full_path_cap: u16 = k_fw_fs_path_cap + k_ra8_io_vfs_name_max + 2;

pub const ra8_fs_type_t = u8;
pub const k_ra8_fs_type_unknown: ra8_fs_type_t = 0;
pub const k_ra8_fs_type_fat12: ra8_fs_type_t = 12;
pub const k_ra8_fs_type_fat16: ra8_fs_type_t = 16;
pub const k_ra8_fs_type_fat32: ra8_fs_type_t = 32;
pub const k_ra8_fs_type_exfat: ra8_fs_type_t = 64;

pub const ra8_fs_backend_t = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, [*c]u8) callconv(.c) ra8_err_t = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, [*c]const u8) callconv(.c) ra8_err_t = null,
    get_capacity: ?*const fn (?*anyopaque, [*c]u64, [*c]u32) callconv(.c) ra8_err_t = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_fs_format_opts_t = extern struct {
    type: ra8_fs_type_t = 0,
    label: [*c]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const ra8_fs_mount_t = extern struct {
    backend: ra8_fs_backend_t = .{},
    type: ra8_fs_type_t = 0,
    bytes_per_sector: u32 = 0,
    sectors_per_cluster: u32 = 0,
    reserved_sectors: u32 = 0,
    num_fats: u32 = 0,
    root_entries: u32 = 0,
    total_sectors: u64 = 0,
    fat_size_sectors: u32 = 0,
    root_cluster: u32 = 0,
    first_fat_lba: u64 = 0,
    first_root_lba: u64 = 0,
    first_data_lba: u64 = 0,
    count_of_clusters: u32 = 0,
    partition_base_lba: u64 = 0,
    in_use: u8 = 0,
    exfat_upcase_ok: u8 = 0,
};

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

pub const ra8_io_stream_iface_t = opaque {};
pub const ra8_io_stream_t = extern struct {
    iface: ?*const ra8_io_stream_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_io_stream_ram_state_t = extern struct {
    buf: [*c]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

pub const fw_fs_ra8_vfs_cfg_t = extern struct {
    mount_name: [*c]const u8 = null,
    mount: [*c]ra8_fs_mount_t = null,
    removable_media: bool = false,
};

pub const fw_fs_ra8_vfs_state_t = extern struct {
    mount_name: [k_ra8_io_vfs_name_max]u8 = @splat(0),
    path_a: [k_fw_fs_ra8_vfs_full_path_cap]u8 = @splat(0),
    path_b: [k_fw_fs_ra8_vfs_full_path_cap]u8 = @splat(0),
    mount: [*c]ra8_fs_mount_t = null,
    directory_workspace_bytes: u32 = 0,
    transaction_id: u32 = 0,
    max_open_directories: u16 = 0,
    directory_workspace_align: u8 = 0,
    removable_media: bool = false,
};

pub extern fn ra8_fs_format(backend: [*c]const ra8_fs_backend_t, opts: [*c]const ra8_fs_format_opts_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_mount(backend: [*c]const ra8_fs_backend_t, out_handle: [*c][*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unmount(handle: [*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_as_fs_backend(bd: [*c]const ra8_io_blockdev_t, out: [*c]ra8_fs_backend_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_ram_init(bd: [*c]ra8_io_blockdev_t, state: [*c]ra8_io_blockdev_ram_state_t, storage: [*c]u8, block_count: u32, read_only: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_init() callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_mount(name: [*c]const u8, mount: [*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_unmount(name: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_fs_ra8_vfs_init(out: [*c]fw_fs_t, state: [*c]fw_fs_ra8_vfs_state_t, cfg: [*c]const fw_fs_ra8_vfs_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_puts(s: [*c]ra8_io_stream_t, str: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_ram_init(s: [*c]ra8_io_stream_t, state: [*c]ra8_io_stream_ram_state_t, buf: [*c]u8, cap: u32) callconv(.c) ra8_err_t;

// ---- fw_if_fs_contract_test.h / fw_if_fs_cursor_test.h ---------------------
pub extern fn ra8_test_fw_if_fs_check_contract_guards(fs: [*c]const fw_fs_t) callconv(.c) void;
pub extern fn ra8_test_fw_if_fs_vfs_init_guards(mount: [*c]ra8_fs_mount_t) callconv(.c) void;
pub extern fn fw_if_fs_test_directory_cursors(fs: [*c]const fw_fs_t) callconv(.c) void;

// ============================================================================
// fw_os.h / fw_os_host_test.h
// ============================================================================
pub const K_FW_OS_THREAD_STORAGE_WORDS: usize = 32;
pub const K_FW_OS_MUTEX_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_SEM_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_WAIT_FOREVER: u32 = std.math.maxInt(u32);
pub const K_FW_OS_NO_WAIT: u32 = 0;

pub const fw_os_priority_t = u8;
pub const k_fw_os_priority_idle: fw_os_priority_t = 0;
pub const k_fw_os_priority_low: fw_os_priority_t = 1;
pub const k_fw_os_priority_normal: fw_os_priority_t = 2;
pub const k_fw_os_priority_high: fw_os_priority_t = 3;

pub const fw_os_thread_t = extern struct {
    storage: [K_FW_OS_THREAD_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_mutex_t = extern struct {
    storage: [K_FW_OS_MUTEX_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_sem_t = extern struct {
    storage: [K_FW_OS_SEM_STORAGE_WORDS]u64 = @splat(0),
};

pub const fw_os_irq_key_t = u32;

pub const fw_os_thread_cfg_t = extern struct {
    name: [*c]const u8 = null,
    entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    stack: ?*anyopaque = null,
    stack_bytes: usize = 0,
    priority: fw_os_priority_t = 0,
};

pub extern fn fw_os_thread_create(thread: [*c]fw_os_thread_t, cfg: [*c]const fw_os_thread_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_os_thread_delete(thread: [*c]fw_os_thread_t) callconv(.c) ra8_err_t;
pub extern fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void;
pub extern fn fw_os_thread_yield() callconv(.c) void;
pub extern fn fw_os_mutex_init(mutex: [*c]fw_os_mutex_t, recursive: bool) callconv(.c) ra8_err_t;
pub extern fn fw_os_mutex_deinit(mutex: [*c]fw_os_mutex_t) callconv(.c) ra8_err_t;
pub extern fn fw_os_mutex_lock(mutex: [*c]fw_os_mutex_t, timeout_ms: u32) callconv(.c) ra8_err_t;
pub extern fn fw_os_mutex_unlock(mutex: [*c]fw_os_mutex_t) callconv(.c) ra8_err_t;
pub extern fn fw_os_sem_init(sem: [*c]fw_os_sem_t, initial_count: u32) callconv(.c) ra8_err_t;
pub extern fn fw_os_sem_deinit(sem: [*c]fw_os_sem_t) callconv(.c) ra8_err_t;
pub extern fn fw_os_sem_take(sem: [*c]fw_os_sem_t, timeout_ms: u32) callconv(.c) ra8_err_t;
pub extern fn fw_os_sem_give(sem: [*c]fw_os_sem_t) callconv(.c) ra8_err_t;
pub extern fn fw_os_irq_lock() callconv(.c) fw_os_irq_key_t;
pub extern fn fw_os_irq_unlock(key: fw_os_irq_key_t) callconv(.c) void;
pub extern fn fw_os_uptime_ms() callconv(.c) u32;
pub extern fn fw_os_tick_hz() callconv(.c) u32;

pub const k_fw_os_host_test_max_threads: u32 = 4;
pub const fw_os_host_test_call_t = u32;
pub const k_fw_os_host_test_call_none: fw_os_host_test_call_t = 0;
pub const k_fw_os_host_test_call_thread_create: fw_os_host_test_call_t = 1;
pub const k_fw_os_host_test_call_thread_delete: fw_os_host_test_call_t = 2;
pub const k_fw_os_host_test_call_mutex_init: fw_os_host_test_call_t = 3;
pub const k_fw_os_host_test_call_mutex_deinit: fw_os_host_test_call_t = 4;
pub const k_fw_os_host_test_call_mutex_lock: fw_os_host_test_call_t = 5;
pub const k_fw_os_host_test_call_mutex_unlock: fw_os_host_test_call_t = 6;
pub const k_fw_os_host_test_call_sem_init: fw_os_host_test_call_t = 7;
pub const k_fw_os_host_test_call_sem_deinit: fw_os_host_test_call_t = 8;
pub const k_fw_os_host_test_call_sem_take: fw_os_host_test_call_t = 9;
pub const k_fw_os_host_test_call_sem_give: fw_os_host_test_call_t = 10;

pub extern fn fw_os_host_test_fail_next(call: fw_os_host_test_call_t, err: ra8_err_t) callconv(.c) ra8_err_t;
pub extern fn fw_os_host_test_failure_armed() callconv(.c) bool;
pub extern fn fw_os_host_test_reset() callconv(.c) void;
pub extern fn fw_os_host_test_run_thread(index: u32) callconv(.c) ra8_err_t;
pub extern fn fw_os_host_test_thread_count() callconv(.c) u32;
pub extern fn fw_os_host_test_yield_count() callconv(.c) u32;
pub extern fn fw_os_host_test_irq_is_masked() callconv(.c) bool;
pub extern fn fw_os_host_test_irq_lock_count() callconv(.c) u32;
pub extern fn fw_os_host_test_irq_unlock_count() callconv(.c) u32;

// ============================================================================
// Port, GPIO, Time, Bit Constants, CGC, ISR, Fake IRQ, Exception
// ============================================================================
pub const ra8_port_t = u8;
pub const k_ra8_port_0: ra8_port_t = 0;
pub const k_ra8_port_1: ra8_port_t = 1;
pub const k_ra8_port_2: ra8_port_t = 2;
pub const k_ra8_port_3: ra8_port_t = 3;
pub const k_ra8_port_4: ra8_port_t = 4;
pub const k_ra8_port_5: ra8_port_t = 5;
pub const k_ra8_port_6: ra8_port_t = 6;
pub const k_ra8_port_7: ra8_port_t = 7;
pub const k_ra8_port_8: ra8_port_t = 8;
pub const k_ra8_port_9: ra8_port_t = 9;
pub const k_ra8_port_10: ra8_port_t = 10;
pub const k_ra8_port_11: ra8_port_t = 11;
pub const k_ra8_port_12: ra8_port_t = 12;
pub const k_ra8_port_13: ra8_port_t = 13;
pub const k_ra8_port_14: ra8_port_t = 14;
pub const k_ra8_port_count: ra8_port_t = 15;
pub const k_ra8_port_max: ra8_port_t = 14;

pub const ra8_pin_t = u8;
pub const k_ra8_pin_0: ra8_pin_t = 0;
pub const k_ra8_pin_1: ra8_pin_t = 1;
pub const k_ra8_pin_2: ra8_pin_t = 2;
pub const k_ra8_pin_3: ra8_pin_t = 3;
pub const k_ra8_pin_4: ra8_pin_t = 4;
pub const k_ra8_pin_5: ra8_pin_t = 5;
pub const k_ra8_pin_6: ra8_pin_t = 6;
pub const k_ra8_pin_7: ra8_pin_t = 7;
pub const k_ra8_pin_8: ra8_pin_t = 8;
pub const k_ra8_pin_9: ra8_pin_t = 9;
pub const k_ra8_pin_10: ra8_pin_t = 10;
pub const k_ra8_pin_11: ra8_pin_t = 11;
pub const k_ra8_pin_12: ra8_pin_t = 12;
pub const k_ra8_pin_13: ra8_pin_t = 13;
pub const k_ra8_pin_14: ra8_pin_t = 14;
pub const k_ra8_pin_15: ra8_pin_t = 15;
pub const k_ra8_pin_count: ra8_pin_t = 16;
pub const k_ra8_pin_max: ra8_pin_t = 15;

pub const ra8_port_pin_t = u16;
pub const k_ra8_pin_none: ra8_port_pin_t = 0xFFFF;
pub const k_ra8_pin_led1: ra8_port_pin_t = 0x0600;
pub const k_ra8_pin_led2: ra8_port_pin_t = 0x0303;
pub const k_ra8_pin_led3: ra8_port_pin_t = 0x0A07;
pub const k_ra8_pin_lcd_reset_l: ra8_port_pin_t = 0x0606;
pub const k_ra8_pin_lcd_blen: ra8_port_pin_t = 0x050E;

pub inline fn RA8_PIN(port: anytype, pin: anytype) ra8_port_pin_t {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}
pub inline fn RA8_PIN_PORT(p: anytype) ra8_port_t {
    return @truncate((@as(u16, @intCast(p)) >> 8) & 0xFF);
}
pub inline fn RA8_PIN_PIN(p: anytype) ra8_pin_t {
    return @truncate(@as(u16, @intCast(p)) & 0xFF);
}

pub const ra8_level_t = u8;
pub const k_ra8_level_low: ra8_level_t = 0;
pub const k_ra8_level_high: ra8_level_t = 1;

pub const ra8_pin_pull_t = u8;
pub const k_ra8_pull_none: ra8_pin_pull_t = 0;
pub const k_ra8_pull_up: ra8_pin_pull_t = 1;
pub const k_ra8_pull_down: ra8_pin_pull_t = 2;

pub const ra8_psel_t = u8;
pub const k_ra8_psel_gpio: ra8_psel_t = 0x00;
pub const k_ra8_psel_sci_async: ra8_psel_t = 0x04;
pub const k_ra8_psel_ceu: ra8_psel_t = 0x0F;
pub const k_ra8_psel_usb_fs: ra8_psel_t = 0x13;
pub const k_ra8_psel_usb_hs: ra8_psel_t = 0x14;

pub extern fn ra8_gpio_output_init(pin: ra8_port_pin_t, init_level: ra8_level_t) callconv(.c) ra8_err_t;

pub const k_ra8_cpuclk0_hz: u32 = 1000000000;
pub const k_ra8_pclka_hz: u32 = 125000000;

pub const ra8_clock_id_t = u8;
pub const k_ra8_clock_id_cpuclk0: ra8_clock_id_t = 0;
pub const k_ra8_clock_id_cpuclk1: ra8_clock_id_t = 1;
pub const k_ra8_clock_id_iclk: ra8_clock_id_t = 2;
pub const k_ra8_clock_id_pclka: ra8_clock_id_t = 3;
pub const k_ra8_clock_id_pclkb: ra8_clock_id_t = 4;
pub const k_ra8_clock_id_pclkc: ra8_clock_id_t = 5;
pub const k_ra8_clock_id_pclkd: ra8_clock_id_t = 6;
pub const k_ra8_clock_id_pclke: ra8_clock_id_t = 7;
pub const k_ra8_clock_id_fclk: ra8_clock_id_t = 8;
pub const k_ra8_clock_id_mriclk: ra8_clock_id_t = 9;

pub extern fn ra8_cgc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_cgc_get_clock_hz(id: ra8_clock_id_t, out_hz: [*c]u32) callconv(.c) ra8_err_t;

// ---- ra8_bit_constants.h ---------------------------------------------------
pub const k_ra8_bit_0: u8 = 0;
pub const k_ra8_bit_7: u8 = 7;
pub const k_ra8_bit_15: u8 = 15;
pub const k_ra8_bit_31: u8 = 31;
pub const k_ra8_mask_nibble: u16 = 0x000F;
pub const k_ra8_mask_byte: u16 = 0x00FF;
pub const k_ra8_mask_word: u16 = 0xFFFF;
pub const k_ra8_mask_lsn2: u16 = 0x0003;
pub const k_ra8_mask_lsn5: u16 = 0x001F;
pub const k_ra8_bits_per_byte: u8 = 8;
pub const k_ra8_bits_per_u16: u8 = 16;
pub const k_ra8_bits_per_u32: u8 = 32;
pub const k_ra8_bits_per_u64: u8 = 64;

// ---- ra8_isr.h / ra8_fake_irq.h / ra8_exception.h --------------------------
pub const k_ra8_isr_slot_count: u16 = 96;
pub const k_ra8_isr_prio_max: u8 = 15;
pub const k_ra8_isr_prio_default: u8 = 8;
pub const k_ra8_isr_slot_none: u16 = 0xFFFF;
pub const ra8_isr_handler_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_isr_init() callconv(.c) ra8_err_t;
pub extern fn ra8_isr_register(event: soc.elc.ra8_elc_event_t, handler: ra8_isr_handler_t, ctx: ?*anyopaque, priority: u8, out_slot: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_isr_unregister(event: soc.elc.ra8_elc_event_t) callconv(.c) ra8_err_t;
pub extern fn ra8_isr_lookup_slot(event: soc.elc.ra8_elc_event_t, out_slot: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_irq_fire(event: soc.elc.ra8_elc_event_t) callconv(.c) ra8_err_t;

pub const ra8_exception_frame_t = extern struct {
    r0: u32 = 0,
    r1: u32 = 0,
    r2: u32 = 0,
    r3: u32 = 0,
    r12: u32 = 0,
    lr: u32 = 0,
    pc: u32 = 0,
    xpsr: u32 = 0,
};

pub extern fn ra8_exception_report(frame: [*c]const ra8_exception_frame_t, exc_number: u32) callconv(.c) noreturn;

// ============================================================================
// EK-RA8D2 Board, Panel, Touch, OV5640, Clock/PWM/Timer Interfaces, PDM
// ============================================================================
pub const k_ra8_board_sram_base: usize = 0x22000000;
pub const k_ra8_board_sdram_base: usize = 0x68000000;
pub const k_ra8_board_sdram_size: u32 = 0x04000000;
pub const k_ra8_board_xspi_flash_size: u32 = 0x04000000;

pub const k_panel_width_px: u16 = 1024;
pub const k_panel_height_px: u16 = 600;
pub const k_ra8_board_fb_align_bytes: u16 = 64;

pub const ra8_board_info_t = extern struct {
    name: [*c]const u8 = null,
    doc_rev: [*c]const u8 = null,
    mcu: [*c]const u8 = null,
};

pub const ra8_board_led_id_t = u8;
pub const k_ra8_board_led1: ra8_board_led_id_t = 0;
pub const k_ra8_board_led2: ra8_board_led_id_t = 1;
pub const k_ra8_board_led3: ra8_board_led_id_t = 2;
pub const k_ra8_board_led_blue: ra8_board_led_id_t = k_ra8_board_led1;
pub const k_ra8_board_led_green: ra8_board_led_id_t = k_ra8_board_led2;
pub const k_ra8_board_led_red: ra8_board_led_id_t = k_ra8_board_led3;
pub const k_ra8_board_led_count: ra8_board_led_id_t = 3;

pub const ra8_board_sw_id_t = u8;
pub const k_ra8_board_sw1: ra8_board_sw_id_t = 0;
pub const k_ra8_board_sw2: ra8_board_sw_id_t = 1;
pub const k_ra8_board_sw_count: ra8_board_sw_id_t = 2;
pub const k_ra8_board_sw1_irq: u8 = 13;
pub const k_ra8_board_sw2_irq: u8 = 12;

pub const ra8_board_sw_state_t = u8;
pub const k_ra8_board_sw_released: ra8_board_sw_state_t = 0;
pub const k_ra8_board_sw_pressed: ra8_board_sw_state_t = 1;
pub const ra8_board_sw_irq_cb_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub const ra8_board_glcdc_fmt_t = u8;
pub const k_ra8_board_glcdc_fmt_rgb888: ra8_board_glcdc_fmt_t = 0;
pub const k_ra8_board_glcdc_fmt_rgb666: ra8_board_glcdc_fmt_t = 1;
pub const k_ra8_board_glcdc_fmt_rgb565: ra8_board_glcdc_fmt_t = 2;

pub const ra8_board_glcdc_pin_t = extern struct {
    signal: [*c]const u8 = null,
    pin: ra8_port_pin_t = 0,
};

pub extern const g_ra8_board_glcdc_rgb888_pins: [35]ra8_board_glcdc_pin_t;
pub extern const g_ra8_board_glcdc_rgb666_pins: [29]ra8_board_glcdc_pin_t;
pub extern const g_ra8_board_glcdc_rgb565_pins: [27]ra8_board_glcdc_pin_t;
pub extern const g_ra8_board_glcdc_rgb888_pin_count: u32;
pub extern const g_ra8_board_glcdc_rgb666_pin_count: u32;
pub extern const g_ra8_board_glcdc_rgb565_pin_count: u32;

pub const ra8_board_backlight_caps_t = extern struct {
    min_pct: u8 = 0,
    max_pct: u8 = 0,
    supports_pwm: bool = false,
};

pub const k_ra8_board_audio_pin_bclk: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_3);
pub const k_ra8_board_audio_pin_wclk: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_4);
pub const k_ra8_board_audio_pin_datin: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_5);
pub const k_ra8_board_audio_pin_datout: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_6);
pub const k_ra8_board_audio_pin_mclk: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_6);
pub const k_ra8_board_audio_pin_i2c_sda: ra8_port_pin_t = RA8_PIN(k_ra8_port_5, k_ra8_pin_11);
pub const k_ra8_board_audio_pin_i2c_scl: ra8_port_pin_t = RA8_PIN(k_ra8_port_5, k_ra8_pin_12);

pub const ra8_board_arduino_pin_t = u16;
pub const k_ra8_board_arduino_d2: ra8_board_arduino_pin_t = RA8_PIN(k_ra8_port_0, k_ra8_pin_11);
pub const k_ra8_board_arduino_d3: ra8_board_arduino_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_11);
pub const k_ra8_board_arduino_d4: ra8_board_arduino_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_10);
pub const k_ra8_board_arduino_d6: ra8_board_arduino_pin_t = RA8_PIN(k_ra8_port_1, k_ra8_pin_5);
pub const k_ra8_board_arduino_d8: ra8_board_arduino_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_1);
pub const k_ra8_board_arduino_d13: ra8_board_arduino_pin_t = RA8_PIN(k_ra8_port_1, k_ra8_pin_2);
pub const k_ra8_board_arduino_a0: ra8_board_arduino_pin_t = RA8_PIN(k_ra8_port_0, k_ra8_pin_1);
pub const k_ra8_board_arduino_a5: ra8_board_arduino_pin_t = RA8_PIN(k_ra8_port_0, k_ra8_pin_15);

pub const ra8_board_arduino_mode_t = u8;
pub const k_ra8_board_arduino_mode_input: ra8_board_arduino_mode_t = 0;
pub const k_ra8_board_arduino_mode_input_pullup: ra8_board_arduino_mode_t = 1;
pub const k_ra8_board_arduino_mode_output: ra8_board_arduino_mode_t = 2;

pub const k_ra8_board_pmod1_spi_cs: ra8_port_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_4);
pub const k_ra8_board_pmod1_spi_copi: ra8_port_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_1);
pub const k_ra8_board_pmod1_spi_cipo: ra8_port_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_2);
pub const k_ra8_board_pmod1_spi_sck: ra8_port_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_3);
pub const k_ra8_board_pmod2_spi_cs: ra8_port_pin_t = RA8_PIN(k_ra8_port_6, k_ra8_pin_4);
pub const k_ra8_board_pmod2_spi_copi: ra8_port_pin_t = RA8_PIN(k_ra8_port_6, k_ra8_pin_3);
pub const k_ra8_board_pmod2_spi_cipo: ra8_port_pin_t = RA8_PIN(k_ra8_port_6, k_ra8_pin_2);
pub const k_ra8_board_pmod2_spi_sck: ra8_port_pin_t = RA8_PIN(k_ra8_port_6, k_ra8_pin_1);

pub const k_ra8_board_cam_d0: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_0);
pub const k_ra8_board_cam_d7: ra8_port_pin_t = RA8_PIN(k_ra8_port_7, k_ra8_pin_3);
pub const k_ra8_board_cam_vsync: ra8_port_pin_t = RA8_PIN(k_ra8_port_11, k_ra8_pin_2);
pub const k_ra8_board_cam_hsync: ra8_port_pin_t = RA8_PIN(k_ra8_port_11, k_ra8_pin_3);
pub const k_ra8_board_cam_pclk: ra8_port_pin_t = RA8_PIN(k_ra8_port_11, k_ra8_pin_4);
pub const k_ra8_board_cam_xclk: ra8_port_pin_t = RA8_PIN(k_ra8_port_5, k_ra8_pin_1);
pub const k_ra8_board_cam_rst: ra8_port_pin_t = RA8_PIN(k_ra8_port_7, k_ra8_pin_9);
pub const k_ra8_board_camera_i2c_channel: u8 = 1;

pub const k_ra8_board_xspi_cs: ra8_port_pin_t = RA8_PIN(k_ra8_port_1, k_ra8_pin_4);
pub const k_ra8_board_xspi_clk: ra8_port_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_8);
pub const k_ra8_board_xspi_reset: ra8_port_pin_t = RA8_PIN(k_ra8_port_1, k_ra8_pin_6);
pub const k_ra8_board_xspi_dq0: ra8_port_pin_t = RA8_PIN(k_ra8_port_1, k_ra8_pin_0);

pub const k_ra8_board_mipi_dsi_te: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_11);
pub const k_ra8_board_mipi_dsi_reset_n: ra8_port_pin_t = RA8_PIN(k_ra8_port_6, k_ra8_pin_6);
pub const k_ra8_board_mipi_dsi_backlight: ra8_port_pin_t = RA8_PIN(k_ra8_port_5, k_ra8_pin_14);
pub const k_ra8_board_mipi_dsi_touch_int: ra8_port_pin_t = RA8_PIN(k_ra8_port_1, k_ra8_pin_11);

pub const k_ra8_board_uart_console: u8 = 0;
pub const k_ra8_board_uart_console_sci_channel: u8 = 8;
pub const k_ra8_board_uart_console_pin_txd: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_2);
pub const k_ra8_board_uart_console_pin_rxd: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_3);
pub const k_ra8_board_uart_console_pin_rts: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_4);
pub const k_ra8_board_uart_console_pin_cts: ra8_port_pin_t = RA8_PIN(k_ra8_port_13, k_ra8_pin_5);

pub const k_ra8_board_eth_pin_mdint: ra8_port_pin_t = RA8_PIN(k_ra8_port_1, k_ra8_pin_7);
pub const k_ra8_board_eth_pin_mdc: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_15);
pub const k_ra8_board_eth_pin_mdio: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_14);
pub const k_ra8_board_eth_pin_txd0: ra8_port_pin_t = RA8_PIN(k_ra8_port_3, k_ra8_pin_7);
pub const k_ra8_board_eth_pin_txd1: ra8_port_pin_t = RA8_PIN(k_ra8_port_3, k_ra8_pin_6);
pub const k_ra8_board_eth_pin_txd2: ra8_port_pin_t = RA8_PIN(k_ra8_port_3, k_ra8_pin_5);
pub const k_ra8_board_eth_pin_txd3: ra8_port_pin_t = RA8_PIN(k_ra8_port_3, k_ra8_pin_4);
pub const k_ra8_board_eth_pin_tx_ctl: ra8_port_pin_t = RA8_PIN(k_ra8_port_3, k_ra8_pin_10);
pub const k_ra8_board_eth_pin_tx_clk: ra8_port_pin_t = RA8_PIN(k_ra8_port_3, k_ra8_pin_9);
pub const k_ra8_board_eth_pin_rxd0: ra8_port_pin_t = RA8_PIN(k_ra8_port_9, k_ra8_pin_6);
pub const k_ra8_board_eth_pin_rxd1: ra8_port_pin_t = RA8_PIN(k_ra8_port_9, k_ra8_pin_7);
pub const k_ra8_board_eth_pin_rxd2: ra8_port_pin_t = RA8_PIN(k_ra8_port_9, k_ra8_pin_8);
pub const k_ra8_board_eth_pin_rxd3: ra8_port_pin_t = RA8_PIN(k_ra8_port_9, k_ra8_pin_9);
pub const k_ra8_board_eth_pin_rx_ctl: ra8_port_pin_t = RA8_PIN(k_ra8_port_2, k_ra8_pin_6);
pub const k_ra8_board_eth_pin_rx_clk: ra8_port_pin_t = RA8_PIN(k_ra8_port_9, k_ra8_pin_5);
pub const k_ra8_board_eth_pin_rstn: ra8_port_pin_t = RA8_PIN(k_ra8_port_7, k_ra8_pin_8);
pub const k_ra8_board_eth_etha_port: u8 = 1;
pub const k_ra8_board_eth_rmac_port: u8 = 1;
pub const k_ra8_board_eth_phy_addr: u8 = 0;

pub const k_ra8_board_usbfs_pin_dp: ra8_port_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_14);
pub const k_ra8_board_usbfs_pin_dm: ra8_port_pin_t = RA8_PIN(k_ra8_port_8, k_ra8_pin_15);
pub const k_ra8_board_usbfs_pin_vbus: ra8_port_pin_t = RA8_PIN(k_ra8_port_4, k_ra8_pin_7);
pub const k_ra8_board_usbfs_pin_vbusen: ra8_port_pin_t = RA8_PIN(k_ra8_port_5, k_ra8_pin_0);

pub const ra8_board_usb_port_t = u8;
pub const k_ra8_board_usb_port_fs: ra8_board_usb_port_t = 0;
pub const k_ra8_board_usb_port_hs: ra8_board_usb_port_t = 1;

pub const ra8_board_usb_role_t = u8;
pub const k_ra8_board_usb_role_device: ra8_board_usb_role_t = 0;
pub const k_ra8_board_usb_role_host: ra8_board_usb_role_t = 1;

pub const k_ra8_board_bringup_leds_none: u32 = 0x0;
pub const k_ra8_board_bringup_led1: u32 = 0x1;
pub const k_ra8_board_bringup_led2: u32 = 0x2;
pub const k_ra8_board_bringup_led3: u32 = 0x4;
pub const k_ra8_board_bringup_leds_all: u32 = 0x7;

pub const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

pub const ra8_board_bringup_out_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const ra8_board_clock_rates_t = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const k_ra8_board_shared_ram_base: usize = 0x22100000;
pub const k_ra8_board_cpu1_sram_base: usize = 0x22190000;
pub const k_ra8_board_cpu1_image_base: usize = 0x020C0000;
pub const k_ra8_board_shared_ram_size_bytes: u32 = 0x90000;
pub const k_ra8_board_cpu1_sram_size_bytes: u32 = 0x10000;
pub const k_ra8_board_cpu1_image_size_bytes: u32 = 0x40000;

pub const ra8_board_shared_ram_t = extern struct {
    base: ?*anyopaque = null,
    size_bytes: u32 = 0,
    non_cacheable: bool = false,
};

pub const ra8_board_camera_mode_t = u8;
pub const k_ra8_board_camera_mode_vga_uyvy: ra8_board_camera_mode_t = 0;
pub const k_ra8_board_camera_mode_vga_jpeg: ra8_board_camera_mode_t = 1;
pub const k_ra8_board_camera_mode_count: ra8_board_camera_mode_t = 2;

pub const ra8_board_camera_ceu_config_t = extern struct {
    ceu: ra8_ceu_config_t = .{},
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    xclk_hz: u32 = 0,
    settle_ms: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
};

pub const k_ra8_touch_max_points: u8 = 5;
pub const k_ra8_touch_irq_pin_unset: u8 = 32;

pub const ra8_board_touch_cfg_t = extern struct {
    max_points: u8 = 0,
    irq_pin: u8 = 0,
};

pub extern fn ra8_board_get_info(out: [*c]ra8_board_info_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_led_init(led: ra8_board_led_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_led_on(led: ra8_board_led_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_led_off(led: ra8_board_led_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_led_toggle(led: ra8_board_led_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_led_pin(led: ra8_board_led_id_t, out_pin: [*c]ra8_port_pin_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_sw_init(sw: ra8_board_sw_id_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_sw_read(sw: ra8_board_sw_id_t, out_pressed: [*c]ra8_board_sw_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_sw_attach_irq(sw: ra8_board_sw_id_t, cb: ra8_board_sw_irq_cb_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_board_sw_pin(sw: ra8_board_sw_id_t, out_pin: [*c]ra8_port_pin_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_glcdc_init(fmt: ra8_board_glcdc_fmt_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_lcd_panel_power_on() callconv(.c) ra8_err_t;
pub extern fn ra8_board_backlight_set(on: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_board_backlight_init(initial_on: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_board_backlight_caps(out_caps: [*c]ra8_board_backlight_caps_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_backlight_set_brightness(percent: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_board_audio_init(sample_rate_hz: u32, bit_depth: u8, channels: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_board_audio_play_sample_block(buf: [*c]const i16, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_board_arduino_pin_init(pin: ra8_board_arduino_pin_t, mode: ra8_board_arduino_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_arduino_gpio_write(pin: ra8_board_arduino_pin_t, level: ra8_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_arduino_gpio_read(pin: ra8_board_arduino_pin_t, out_level: [*c]ra8_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_sdhi_pins_init() callconv(.c) ra8_err_t;
pub extern fn ra8_board_xspi_pins_init() callconv(.c) ra8_err_t;
pub extern fn ra8_board_mipi_dsi_init() callconv(.c) ra8_err_t;
pub extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_board_uart_console_write(data: [*c]const u8, len: usize) callconv(.c) ra8_err_t;
pub extern fn ra8_board_uart_console_read(out: [*c]u8, cap: usize, out_len: [*c]usize) callconv(.c) ra8_err_t;
pub extern fn ra8_board_uart_console_flush() callconv(.c) ra8_err_t;
pub extern fn ra8_board_ethernet_init() callconv(.c) ra8_err_t;
pub extern fn ra8_board_clocks_init(out_rates: [*c]ra8_board_clock_rates_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_io_expander_apply_sw4(output_byte: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_board_io_expander_set_usbhs_device_mode() callconv(.c) ra8_err_t;
pub extern fn ra8_board_usbhs_device_init() callconv(.c) ra8_err_t;
pub extern fn ra8_board_usbhs_host_init() callconv(.c) ra8_err_t;
pub extern fn ra8_board_usb_port_init(port: ra8_board_usb_port_t, role: ra8_board_usb_role_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_bringup(cfg: [*c]const ra8_board_bringup_cfg_t, out: [*c]ra8_board_bringup_out_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_shared_ram(out: [*c]ra8_board_shared_ram_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_camera_xclk_start(frequency_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_board_camera_select_parallel() callconv(.c) ra8_err_t;
pub extern fn ra8_board_camera_route_parallel_pins() callconv(.c) ra8_err_t;
pub extern fn ra8_board_camera_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, milliseconds: u32) callconv(.c) void;
pub extern fn ra8_board_camera_i2c_ops(out: [*c]ra8_i2c_bus_ops_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_camera_get_ceu_config(mode: ra8_board_camera_mode_t, frame_bytes_max: u32, out_config: [*c]ra8_board_camera_ceu_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_touch_open(cfg: [*c]const ra8_board_touch_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_touch_close() callconv(.c) ra8_err_t;

// ---- fw_if_clock.h / ra8_board_ek_ra8d2_clock_profile.h --------------------
pub const fw_clock_module_kind_t = u8;
pub const k_fw_clock_module_none: fw_clock_module_kind_t = 0;
pub const k_fw_clock_module_core: fw_clock_module_kind_t = 1;
pub const k_fw_clock_module_uart: fw_clock_module_kind_t = 2;
pub const k_fw_clock_module_spi: fw_clock_module_kind_t = 3;
pub const k_fw_clock_module_i2c: fw_clock_module_kind_t = 4;
pub const k_fw_clock_module_can: fw_clock_module_kind_t = 5;
pub const k_fw_clock_module_timer: fw_clock_module_kind_t = 6;
pub const k_fw_clock_module_pwm: fw_clock_module_kind_t = 7;
pub const k_fw_clock_module_adc: fw_clock_module_kind_t = 8;
pub const k_fw_clock_module_dac: fw_clock_module_kind_t = 9;
pub const k_fw_clock_module_dma: fw_clock_module_kind_t = 10;
pub const k_fw_clock_module_display: fw_clock_module_kind_t = 11;
pub const k_fw_clock_module_camera: fw_clock_module_kind_t = 12;
pub const k_fw_clock_module_usb: fw_clock_module_kind_t = 13;
pub const k_fw_clock_module_ethernet: fw_clock_module_kind_t = 14;
pub const k_fw_clock_module_sdhost: fw_clock_module_kind_t = 15;
pub const k_fw_clock_module_crypto: fw_clock_module_kind_t = 16;
pub const k_fw_clock_module_rtc: fw_clock_module_kind_t = 17;
pub const k_fw_clock_module_watchdog: fw_clock_module_kind_t = 18;
pub const k_fw_clock_module_memory: fw_clock_module_kind_t = 19;
pub const K_FW_CLOCK_MODULE_KIND_COUNT: u32 = 20;

pub const fw_clock_module_t = extern struct {
    kind: fw_clock_module_kind_t = 0,
    index: u8 = 0,
};

pub const fw_clock_iface_t = extern struct {
    rate_for: ?*const fn (?*anyopaque, fw_clock_module_t, [*c]u32) callconv(.c) ra8_err_t = null,
    set_gate: ?*const fn (?*anyopaque, fw_clock_module_t, bool) callconv(.c) ra8_err_t = null,
    has_module: ?*const fn (?*anyopaque, fw_clock_module_t, [*c]bool) callconv(.c) ra8_err_t = null,
};

pub const fw_clock_t = extern struct {
    iface: [*c]const fw_clock_iface_t = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

pub extern fn fw_clock_has_module(clk: [*c]const fw_clock_t, module: fw_clock_module_t, out_present: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_board_clock_profile_to_chip(module: fw_clock_module_t, out_chip: [*c]fw_clock_module_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_clock_profile_count(kind: fw_clock_module_kind_t) callconv(.c) u8;
pub extern fn ra8_board_clock_profile_bind(clk: [*c]fw_clock_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_clock() callconv(.c) [*c]const fw_clock_t;

// ---- fw_if_pwm.h / fw_if_timer.h -------------------------------------------
pub const fw_pwm_duty_t = u32;
pub const fw_pwm_polarity_t = u8;
pub const k_fw_pwm_pol_none: fw_pwm_polarity_t = 0;
pub const k_fw_pwm_pol_active_high: fw_pwm_polarity_t = 1;
pub const k_fw_pwm_pol_active_low: fw_pwm_polarity_t = 2;

pub const fw_pwm_ch_t = extern struct {
    index: u8 = 0,
};

pub const fw_pwm_caps_t = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    period_max: u32 = 0,
    has_active_low: bool = false,
};

pub const fw_pwm_iface_t = extern struct {
    get_caps: ?*const fn (?*anyopaque, [*c]fw_pwm_caps_t) callconv(.c) ra8_err_t = null,
    open: ?*const fn (?*anyopaque, fw_pwm_ch_t, u32, fw_pwm_polarity_t) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque, fw_pwm_ch_t) callconv(.c) ra8_err_t = null,
    start: ?*const fn (?*anyopaque, fw_pwm_ch_t) callconv(.c) ra8_err_t = null,
    stop: ?*const fn (?*anyopaque, fw_pwm_ch_t) callconv(.c) ra8_err_t = null,
    set_period: ?*const fn (?*anyopaque, fw_pwm_ch_t, u32) callconv(.c) ra8_err_t = null,
    set_duty: ?*const fn (?*anyopaque, fw_pwm_ch_t, fw_pwm_duty_t) callconv(.c) ra8_err_t = null,
};

pub const fw_pwm_t = extern struct {
    iface: [*c]const fw_pwm_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_pwm_caps_t = .{},
    bound: bool = false,
};

pub extern fn fw_pwm_get_caps(pwm: [*c]const fw_pwm_t, out: [*c]fw_pwm_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_open(pwm: [*c]const fw_pwm_t, ch: fw_pwm_ch_t, period: u32, pol: fw_pwm_polarity_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_close(pwm: [*c]const fw_pwm_t, ch: fw_pwm_ch_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_start(pwm: [*c]const fw_pwm_t, ch: fw_pwm_ch_t) callconv(.c) ra8_err_t;

pub const fw_timer_mode_t = u8;
pub const k_fw_timer_mode_none: fw_timer_mode_t = 0;
pub const k_fw_timer_mode_free_run: fw_timer_mode_t = 1;
pub const k_fw_timer_mode_one_shot: fw_timer_mode_t = 2;
pub const k_fw_timer_mode_capture: fw_timer_mode_t = 3;

pub const fw_timer_ch_t = extern struct {
    index: u8 = 0,
};

pub const fw_timer_caps_t = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    counter_max: u32 = 0,
    has_capture: bool = false,
    has_one_shot: bool = false,
};

pub const fw_timer_iface_t = extern struct {
    get_caps: ?*const fn (?*anyopaque, [*c]fw_timer_caps_t) callconv(.c) ra8_err_t = null,
    open: ?*const fn (?*anyopaque, fw_timer_ch_t, fw_timer_mode_t, u32) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque, fw_timer_ch_t) callconv(.c) ra8_err_t = null,
    start: ?*const fn (?*anyopaque, fw_timer_ch_t) callconv(.c) ra8_err_t = null,
    stop: ?*const fn (?*anyopaque, fw_timer_ch_t) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, fw_timer_ch_t, [*c]u32) callconv(.c) ra8_err_t = null,
    set_period: ?*const fn (?*anyopaque, fw_timer_ch_t, u32) callconv(.c) ra8_err_t = null,
    capture_read: ?*const fn (?*anyopaque, fw_timer_ch_t, [*c]u32) callconv(.c) ra8_err_t = null,
    take_wrap: ?*const fn (?*anyopaque, fw_timer_ch_t, [*c]bool) callconv(.c) ra8_err_t = null,
};

pub const fw_timer_t = extern struct {
    iface: [*c]const fw_timer_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_timer_caps_t = .{},
    bound: bool = false,
};

pub extern fn fw_timer_get_caps(tmr: [*c]const fw_timer_t, out: [*c]fw_timer_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_timer_open(tmr: [*c]const fw_timer_t, ch: fw_timer_ch_t, mode: fw_timer_mode_t, period: u32) callconv(.c) ra8_err_t;
pub extern fn fw_timer_close(tmr: [*c]const fw_timer_t, ch: fw_timer_ch_t) callconv(.c) ra8_err_t;
pub extern fn fw_timer_start(tmr: [*c]const fw_timer_t, ch: fw_timer_ch_t) callconv(.c) ra8_err_t;

// ---- fw_ov5640.h -----------------------------------------------------------
pub const ra8_i2c_bus_ops_t = extern struct {
    write: ?*const fn (?*anyopaque, u8, [*c]const u8, u32, bool) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, u8, [*c]u8, u32) callconv(.c) ra8_err_t = null,
    transfer: ?*const fn (?*anyopaque, u8, [*c]const u8, u32, [*c]u8, u32) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const fw_ov5640_read_fn_t = ?*const fn (?*anyopaque, u8, u16, [*c]u8) callconv(.c) ra8_err_t;
pub const fw_ov5640_write_fn_t = ?*const fn (?*anyopaque, u8, u16, u8) callconv(.c) ra8_err_t;
pub const fw_ov5640_delay_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const fw_ov5640_bus_t = extern struct {
    read_reg: fw_ov5640_read_fn_t = null,
    write_reg: fw_ov5640_write_fn_t = null,
    delay_ms: fw_ov5640_delay_fn_t = null,
    ctx: ?*anyopaque = null,
};

pub const fw_ov5640_t = extern struct {
    bus: fw_ov5640_bus_t = .{},
    address: u8 = 0,
    initialized: bool = false,
};

pub const fw_ov5640_i2c_ctx_t = extern struct {
    bus: ra8_i2c_bus_ops_t = .{},
};

pub extern fn fw_ov5640_bind_i2c(out_dev: [*c]fw_ov5640_t, out_ctx: [*c]fw_ov5640_i2c_ctx_t, ops: [*c]const ra8_i2c_bus_ops_t, delay_ms: fw_ov5640_delay_fn_t) callconv(.c) ra8_err_t;
pub extern fn fw_ov5640_read_reg(dev: [*c]fw_ov5640_t, reg: u16, out_value: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn fw_ov5640_write_reg(dev: [*c]fw_ov5640_t, reg: u16, value: u8) callconv(.c) ra8_err_t;

// ---- ra8_pdm.h -------------------------------------------------------------
pub const k_ra8_pdm_ch0: u8 = 0;
pub const k_ra8_pdm_ch1: u8 = 1;
pub const k_ra8_pdm_ch2: u8 = 2;
pub const k_ra8_pdm_hpf_h_count: usize = 2;
pub const k_ra8_pdm_comp_h_count: usize = 11;
pub const k_ra8_pdm_lpf_h1_count: usize = 20;

pub const ra8_pdm_channel_cfg_t = extern struct {
    sinc_order: u8 = 0,
    clock_div: u8 = 0,
    sinc_dec: u8 = 0,
    sinc_range: u8 = 0,
    data_shift: u8 = 0,
    edge: u8 = 0,
    hpf_shift: u8 = 0,
    cf_shift: u8 = 0,
    lpf_shift: u8 = 0,
    rx_threshold: u8 = 0,
    hpf_s0: u16 = 0,
    hpf_k1: u16 = 0,
    hpf_h: [k_ra8_pdm_hpf_h_count]u16 = @splat(0),
    comp_h: [k_ra8_pdm_comp_h_count]u16 = @splat(0),
    lpf_h0: u16 = 0,
    lpf_h1: [k_ra8_pdm_lpf_h1_count]u16 = @splat(0),
};

pub extern fn ra8_pdm_init() callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_pdm_configure(ch: u8, cfg: [*c]const ra8_pdm_channel_cfg_t) callconv(.c) ra8_err_t;

// ============================================================================
// HAL Peripherals: ADC, ACMPHS, SRAM, BLE, CRC, Dual-Core, I2C, Arena, GFX, JPEG
// ============================================================================
// ---- ra8_adc.h -------------------------------------------------------------
pub const ra8_adc_trigger_src_t = u8;
pub const k_ra8_adc_trig_src_software: ra8_adc_trigger_src_t = 0;
pub const k_ra8_adc_trig_src_elc: ra8_adc_trigger_src_t = 1;
pub const k_ra8_adc_trig_src_gpt: ra8_adc_trigger_src_t = 2;
pub const k_ra8_adc_trig_src_pin: ra8_adc_trigger_src_t = 3;

pub const ra8_adc_priority_t = u8;
pub const k_ra8_adc_priority_low: ra8_adc_priority_t = 0;
pub const k_ra8_adc_priority_high: ra8_adc_priority_t = 1;

pub const k_ra8_adc_scan_group_max_channels: usize = 8;

pub const ra8_adc_scan_group_cfg_t = extern struct {
    num_channels: u8 = 0,
    channels: [k_ra8_adc_scan_group_max_channels]u8 = @splat(0),
    trigger: ra8_adc_trigger_src_t = 0,
    priority: ra8_adc_priority_t = 0,
};

pub extern fn ra8_adc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_adc_read_channel(channel: u8, out_raw: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_adc_configure_scan_group(group: u8, cfg: [*c]const ra8_adc_scan_group_cfg_t) callconv(.c) ra8_err_t;

// ---- ra8_acmphs.h ----------------------------------------------------------
pub const ra8_acmphs_edge_t = u8;
pub const k_ra8_acmphs_edge_none: ra8_acmphs_edge_t = 0;
pub const k_ra8_acmphs_edge_rise: ra8_acmphs_edge_t = 1;
pub const k_ra8_acmphs_edge_fall: ra8_acmphs_edge_t = 2;
pub const k_ra8_acmphs_edge_both: ra8_acmphs_edge_t = 3;

pub const ra8_acmphs_cfg_t = extern struct {
    ivpsel: u8 = 0,
    ivrefsel: u8 = 0,
    edge: ra8_acmphs_edge_t = 0,
    filter_en: bool = false,
    invert_out: bool = false,
};

pub const ra8_acmphs_event_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_acmphs_init() callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_channel_init(channel: u8, cfg: [*c]const ra8_acmphs_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_channel_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_channel_enable(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_read_output(channel: u8, out: [*c]ra8_level_t) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_set_inputs(channel: u8, ivpsel: u8, ivrefsel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_get_status(channel: u8, out_mask: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_clear_status(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_attach_handler(fn_ptr: ra8_acmphs_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_enter_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_exit_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_acmphs_dispatch(channel: u8) callconv(.c) void;

// ---- ra8_sram.h ------------------------------------------------------------
pub const k_ra8_sram_bank_count: usize = soc.sram.k_ra8_sram_bank_count;

pub const ra8_sram_ecc_mode_t = u8;
pub const k_ra8_sram_ecc_disabled: ra8_sram_ecc_mode_t = 0;
pub const k_ra8_sram_ecc_no_check: ra8_sram_ecc_mode_t = 1;
pub const k_ra8_sram_ecc_with_chk: ra8_sram_ecc_mode_t = 2;

pub const ra8_sram_on_error_t = u8;
pub const k_ra8_sram_on_error_interrupt: ra8_sram_on_error_t = 0;
pub const k_ra8_sram_on_error_reset: ra8_sram_on_error_t = 1;

pub const ra8_sram_eccrgn_size_t = u8;
pub const k_ra8_sram_region_off: ra8_sram_eccrgn_size_t = 0;
pub const k_ra8_sram_region_128kb: ra8_sram_eccrgn_size_t = 1;
pub const k_ra8_sram_region_256kb: ra8_sram_eccrgn_size_t = 2;
pub const k_ra8_sram_region_384kb: ra8_sram_eccrgn_size_t = 3;
pub const k_ra8_sram_region_512kb: ra8_sram_eccrgn_size_t = 4;

pub const ra8_sram_bank_cfg_t = extern struct {
    ecc_mode: ra8_sram_ecc_mode_t = 0,
    on_error: ra8_sram_on_error_t = 0,
    enable_1bit_latch: bool = false,
    eccrgn: ra8_sram_eccrgn_size_t = 0,
    zero_init: bool = false,
};

pub const ra8_sram_security_cfg_t = extern struct {
    bank_ns: [k_ra8_sram_bank_count]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    boundary_offset: [k_ra8_sram_bank_count]u32 = @splat(0),
};

pub const ra8_sram_config_t = extern struct {
    banks: [k_ra8_sram_bank_count]ra8_sram_bank_cfg_t = @splat(.{}),
    security: ra8_sram_security_cfg_t = .{},
    apply_security: bool = false,
};

pub const ra8_sram_status_t = extern struct {
    raw_esr: u16 = 0,
    one_bit_mask: u8 = 0,
    two_bit_mask: u8 = 0,
    addr_1bit: [k_ra8_sram_bank_count]usize = @splat(0),
    addr_2bit: [k_ra8_sram_bank_count]usize = @splat(0),
};

pub extern fn ra8_sram_init(cfg: [*c]const ra8_sram_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_get_status(out: [*c]ra8_sram_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_clear_status(esr_mask: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_self_test(bank: u8, probe_offset: u32, inject_two_bit: bool, out_caught: [*c]bool) callconv(.c) ra8_err_t;

// ---- ra8_ble.h -------------------------------------------------------------
pub const k_ra8_ble_addr_bytes: usize = 6;
pub const k_ra8_ble_adv_data_max: u16 = 31;

pub const ra8_ble_config_t = extern struct {
    use_external_osc: u8 = 0,
    deep_sleep_enable: u8 = 0,
};

pub const ra8_ble_transport_t = extern struct {
    send: ?*const fn (?*anyopaque, [*c]const u8, u16) callconv(.c) ra8_err_t = null,
    poll: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_ble_event_fn_t = ?*const fn (?*anyopaque, u8, [*c]const u8, u8) callconv(.c) void;
pub const ra8_ble_acl_fn_t = ?*const fn (?*anyopaque, u16, [*c]const u8, u16) callconv(.c) void;

pub extern fn ra8_ble_open(cfg: [*c]const ra8_ble_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_close() callconv(.c) ra8_err_t;
pub extern fn ra8_ble_bind_transport(transport: [*c]const ra8_ble_transport_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_unbind_transport() callconv(.c) ra8_err_t;
pub extern fn ra8_ble_rx_push(h4_pkt: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_hci_send_command(opcode: u16, params: [*c]const u8, params_len: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_hci_send_acl_data(handle: u16, payload: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_attach_event_handler(fn_ptr: ra8_ble_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_attach_acl_handler(fn_ptr: ra8_ble_acl_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_dispatch() callconv(.c) ra8_err_t;
pub extern fn ra8_ble_set_random_address(addr: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_set_advertising_data(data: [*c]const u8, len: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_set_advertising_enable(enable: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_scan_start(active: u8, interval: u16, window: u16) callconv(.c) ra8_err_t;

// ---- ra8_crc.h -------------------------------------------------------------
pub extern fn ra8_crc_init(poly: soc.crc.ra8_crc_poly_t) callconv(.c) ra8_err_t;
pub extern fn ra8_crc_compute(data: [*c]const u8, len: u32, out_crc: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_crc_reset() callconv(.c) void;
pub extern fn ra8_crc_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_crc_set_poly(poly: soc.crc.ra8_crc_poly_t) callconv(.c) ra8_err_t;
pub extern fn ra8_crc_get_status(out_poly: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_crc_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_crc_exit_stop() callconv(.c) ra8_err_t;

// ---- ra8_dual_core.h -------------------------------------------------------
pub extern fn ra8_cpu1_release(entry: ?*anyopaque, sp: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_cpu1_halt() callconv(.c) ra8_err_t;
pub extern fn ra8_cpu1_is_running() callconv(.c) bool;
pub extern fn ra8_dual_core_test_actcsr_key() callconv(.c) ?*const volatile anyopaque;

// ---- ra8_i2c.h / ra8_i2c_internal.h ----------------------------------------
pub const ra8_i2c_speed_t = u32;
pub const k_ra8_i2c_speed_standard: ra8_i2c_speed_t = 100000;
pub const k_ra8_i2c_speed_fast: ra8_i2c_speed_t = 400000;
pub const k_ra8_i2c_speed_fast_plus: ra8_i2c_speed_t = 1000000;

pub const ra8_i2c_cfg_t = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub const ra8_i2c_peripheral_slot_t = u8;
pub const k_ra8_i2c_peripheral_slot_0: ra8_i2c_peripheral_slot_t = 0;
pub const k_ra8_i2c_peripheral_slot_1: ra8_i2c_peripheral_slot_t = 1;
pub const k_ra8_i2c_peripheral_slot_2: ra8_i2c_peripheral_slot_t = 2;

pub const ra8_i2c_peripheral_cfg_t = extern struct {
    own_addr_7b: u8 = 0,
    slot: ra8_i2c_peripheral_slot_t = 0,
    general_call: bool = false,
    clock_stretch: bool = false,
    irq_enable: bool = false,
};

pub extern fn ra8_i2c_init(channel: u8, cfg: [*c]const ra8_i2c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_write(channel: u8, peripheral_7b: u8, data: [*c]const u8, len: u32, send_stop: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_init(channel: u8, cfg: [*c]const ra8_i2c_peripheral_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_i2c_internal_target_drain_rx(reg: ?*volatile soc.i2c.r_i2c_regs_t, buf: [*c]u8, capacity: u32, out_count: [*c]u32) callconv(.c) ra8_err_t;

// ---- fw_arena.h / fw_gfx.h / fw_jpeg_sw.h ----------------------------------
pub const k_ra8_arena_slot_cap: u32 = 16;

pub const fw_arena_t = extern struct {
    base: [*c]u8 = null,
    size: u32 = 0,
    used: u32 = 0,
    high_water: u32 = 0,
};

pub const fw_arena_slot_t = extern struct {
    bytes: u32 = 0,
    @"align": u32 = 0,
    out_ptr: [*c]?*anyopaque = null,
};

pub extern fn fw_arena_init(arena: [*c]fw_arena_t, base: ?*anyopaque, size: u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_carve(arena: [*c]fw_arena_t, bytes: u32, alignment: u32, out_ptr: [*c]?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_arena_remaining(arena: [*c]const fw_arena_t, out_remaining: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_carve_all(arena: [*c]fw_arena_t, slots: [*c]const fw_arena_slot_t, slot_count: u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_carve_remaining(arena: [*c]fw_arena_t, alignment: u32, out_ptr: [*c]?*anyopaque, out_bytes: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_high_water(arena: [*c]const fw_arena_t, out_high_water: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_arena_reset(arena: [*c]fw_arena_t) callconv(.c) ra8_err_t;

pub const fw_gfx_format_t = u8;
pub const k_ra8_gfx_format_rgb565: fw_gfx_format_t = 2;
pub const k_ra8_gfx_format_rgb888: fw_gfx_format_t = 3;
pub const k_ra8_gfx_format_argb8888: fw_gfx_format_t = 4;

pub extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: fw_gfx_format_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_clear(color: u32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_reset_clip() callconv(.c) ra8_err_t;
pub extern fn fw_gfx_blit_gray8(src: [*c]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) callconv(.c) ra8_err_t;

pub const k_ra8_jpeg_sw_quality_default: u8 = 75;
pub extern fn fw_jpeg_sw_get_dimensions(jpeg_buf: [*c]const u8, jpeg_len: u32, out_w: [*c]u16, out_h: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn fw_jpeg_sw_decode(jpeg_buf: [*c]const u8, jpeg_len: u32, out_buf: [*c]u8, out_buf_len: u32, out_w: [*c]u16, out_h: [*c]u16) callconv(.c) ra8_err_t;

// ============================================================================
// Camera, CEU, and DRW
// ============================================================================
pub const fw_camera_format_t = u8;
pub const k_ra8_camera_format_rgb888: fw_camera_format_t = 0;
pub const k_ra8_camera_format_uyvy422: fw_camera_format_t = 1;
pub const k_ra8_camera_format_jpeg: fw_camera_format_t = 2;

pub const fw_camera_source_info_t = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: fw_camera_format_t = 0,
};

pub const fw_camera_codec_jpeg_sw_cfg_t = extern struct {
    rgb_workspace: [*c]u8 = null,
    rgb_workspace_capacity: u32 = 0,
    output_width: u16 = 0,
    output_height: u16 = 0,
    quality: u8 = 0,
};

pub const fw_camera_codec_jpeg_sw_state_t = extern struct {
    cfg: fw_camera_codec_jpeg_sw_cfg_t = .{},
};

pub const ra8_ceu_capture_format_t = u8;
pub const k_ra8_ceu_fmt_image_capture: ra8_ceu_capture_format_t = 0;
pub const k_ra8_ceu_fmt_data_synchronous: ra8_ceu_capture_format_t = 1;
pub const k_ra8_ceu_fmt_data_enable: ra8_ceu_capture_format_t = 2;

pub const ra8_ceu_capture_mode_t = u8;
pub const k_ra8_ceu_capture_single: ra8_ceu_capture_mode_t = 0;
pub const k_ra8_ceu_capture_continuous: ra8_ceu_capture_mode_t = 1;

pub const ra8_ceu_data_bus_t = u8;
pub const k_ra8_ceu_bus_8_bit: ra8_ceu_data_bus_t = 0;
pub const k_ra8_ceu_bus_16_bit: ra8_ceu_data_bus_t = 1;

pub const ra8_ceu_polarity_t = u8;
pub const k_ra8_ceu_pol_high_active: ra8_ceu_polarity_t = 0;
pub const k_ra8_ceu_pol_low_active: ra8_ceu_polarity_t = 1;

pub const ra8_ceu_edge_t = u8;
pub const k_ra8_ceu_edge_rising: ra8_ceu_edge_t = 0;
pub const k_ra8_ceu_edge_falling: ra8_ceu_edge_t = 1;

pub const ra8_ceu_input_order_t = u8;
pub const k_ra8_ceu_input_cb0_y0_cr0_y1: ra8_ceu_input_order_t = 0;
pub const k_ra8_ceu_input_cr0_y0_cb0_y1: ra8_ceu_input_order_t = 1;
pub const k_ra8_ceu_input_y0_cb0_y1_cr0: ra8_ceu_input_order_t = 2;
pub const k_ra8_ceu_input_y0_cr0_y1_cb0: ra8_ceu_input_order_t = 3;

pub const ra8_ceu_output_format_t = u8;
pub const k_ra8_ceu_output_ycbcr_420: ra8_ceu_output_format_t = 0;
pub const k_ra8_ceu_output_ycbcr_422: ra8_ceu_output_format_t = 1;

pub const ra8_ceu_burst_mode_t = u8;
pub const k_ra8_ceu_burst_32: ra8_ceu_burst_mode_t = 0;
pub const k_ra8_ceu_burst_64: ra8_ceu_burst_mode_t = 1;
pub const k_ra8_ceu_burst_128: ra8_ceu_burst_mode_t = 2;
pub const k_ra8_ceu_burst_256: ra8_ceu_burst_mode_t = 3;

pub const ra8_ceu_field_select_t = u8;
pub const k_ra8_ceu_field_immediate: ra8_ceu_field_select_t = 0;
pub const k_ra8_ceu_field_top: ra8_ceu_field_select_t = 1;
pub const k_ra8_ceu_field_bottom: ra8_ceu_field_select_t = 2;

pub const ra8_ceu_plane_t = u8;
pub const k_ra8_ceu_plane_a: ra8_ceu_plane_t = 0;
pub const k_ra8_ceu_plane_b: ra8_ceu_plane_t = 1;

pub const ra8_ceu_byte_swap_t = extern struct {
    swap_8_bit: bool = false,
    swap_16_bit: bool = false,
    swap_32_bit: bool = false,
};

pub const ra8_ceu_edge_info_t = extern struct {
    data: ra8_ceu_edge_t = 0,
    hsync: ra8_ceu_edge_t = 0,
    vsync: ra8_ceu_edge_t = 0,
    field: ra8_ceu_edge_t = 0,
};

pub const ra8_ceu_scale_t = extern struct {
    h_mantissa: u16 = 0,
    h_fraction: u16 = 0,
    v_mantissa: u16 = 0,
    v_fraction: u16 = 0,
    h_output_clip: u16 = 0,
    v_output_clip: u16 = 0,
};

pub const ra8_ceu_config_t = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    x_start_px: u16 = 0,
    y_start_px: u16 = 0,
    x_capture_px: u16 = 0,
    y_capture_lines: u16 = 0,
    dst_stride: u16 = 0,
    frame_drop: u8 = 0,
    bytes_per_pixel: u8 = 0,
    interrupts: u32 = 0,
    capture_format: ra8_ceu_capture_format_t = 0,
    capture_mode: ra8_ceu_capture_mode_t = 0,
    data_bus: ra8_ceu_data_bus_t = 0,
    hsync_polarity: ra8_ceu_polarity_t = 0,
    vsync_polarity: ra8_ceu_polarity_t = 0,
    field_polarity: ra8_ceu_polarity_t = 0,
    input_order: ra8_ceu_input_order_t = 0,
    output_format: ra8_ceu_output_format_t = 0,
    burst_mode: ra8_ceu_burst_mode_t = 0,
    first_field: ra8_ceu_field_select_t = 0,
    edge: ra8_ceu_edge_info_t = .{},
    byte_swap: ra8_ceu_byte_swap_t = .{},
    scale: ra8_ceu_scale_t = .{},
    interlace: bool = false,
    one_field_only: bool = false,
    bundle_write: bool = false,
    low_pass_filter: bool = false,
    image_area_size: u32 = 0,
};

pub const ra8_ceu_status_t = extern struct {
    events: u32 = 0,
    data_size: u32 = 0,
    capturing: bool = false,
    reset_in_flight: bool = false,
    active_plane: ra8_ceu_plane_t = 0,
    top_field: bool = false,
};

pub const ra8_ceu_buffers_t = extern struct {
    y_top: [*c]u8 = null,
    c_top: [*c]u8 = null,
    y_bottom: [*c]u8 = null,
    c_bottom: [*c]u8 = null,
    y_top_2: [*c]u8 = null,
    c_top_2: [*c]u8 = null,
    y_bottom_2: [*c]u8 = null,
    c_bottom_2: [*c]u8 = null,
    bundle_size_bytes: u32 = 0,
};

pub const ra8_ceu_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const fw_camera_source_ceu_cfg_t = extern struct {
    ceu: ra8_ceu_config_t = .{},
    output: fw_camera_source_info_t = .{},
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
};

pub const fw_camera_source_ceu_state_t = extern struct {
    info: fw_camera_source_info_t = .{},
    capture_format: ra8_ceu_capture_format_t = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    last_events: u32 = 0,
    initialized: bool = false,
};

pub extern fn fw_camera_source_ceu_get_last_events(state: [*c]const fw_camera_source_ceu_state_t, out_events: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_init(cfg: [*c]const ra8_ceu_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_get_status(out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_status_snapshot(out: [*c]ra8_ceu_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_data_size_get(out_bytes: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_interrupts_set(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_attach_handler(fn_ptr: ra8_ceu_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_dispatch() callconv(.c) void;
pub extern fn ra8_ceu_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_capture_arm(buffer: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_capture_start_ex(bufs: [*c]const ra8_ceu_buffers_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_capture_disarm() callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_plane_b_program(bufs: [*c]const ra8_ceu_buffers_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_plane_swap_force() callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_firewall_set(enable: bool, upper_bound: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_byte_swap_set(swap: [*c]const ra8_ceu_byte_swap_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_bundle_size_set(size_bytes: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_low_pass_set(enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_capture_mode_set(mode: ra8_ceu_capture_mode_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_frame_drop_set(count: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_dma_pump(channel: u8, src: [*c]const u8, dst: [*c]u8, bytes: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_set_dma_buffer(buf: [*c]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_capture_start(num_frames: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ceu_capture_stop() callconv(.c) ra8_err_t;

// ---- ra8_drw.h -------------------------------------------------------------
pub const ra8_drw_config_t = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: soc.drw.ra8_drw_writeformat_t = 0,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

pub const ra8_drw_rect_t = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const ra8_drw_blend_t = extern struct {
    use_alpha_channel: bool = false,
    src_factor: bool = false,
    dst_factor: bool = false,
    src_invert: bool = false,
    dst_invert: bool = false,
    src_factor_alpha: bool = false,
    dst_factor_alpha: bool = false,
    src_invert_alpha: bool = false,
    dst_invert_alpha: bool = false,
    use_color2_dst: bool = false,
    global_alpha: u8 = 0,
};

pub const ra8_drw_texture_t = extern struct {
    base_addr: usize = 0,
    pitch_px: u16 = 0,
    u_mask: u16 = 0,
    v_mask: u32 = 0,
    format: soc.drw.ra8_drw_readformat_t = 0,
    clamp_x: bool = false,
    clamp_y: bool = false,
    filter_x: bool = false,
    filter_y: bool = false,
    enable_clut: bool = false,
    clut_565: bool = false,
    enable_color_key: bool = false,
    color_key_rgb: u32 = 0,
    enable_rle: bool = false,
    rle_pixel_width: soc.drw.ra8_drw_rlepixel_t = 0,
    clut_offset: u8 = 0,
};

pub const ra8_drw_line_t = extern struct {
    x0: i16 = 0,
    y0: i16 = 0,
    x1: i16 = 0,
    y1: i16 = 0,
    width_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const ra8_drw_triangle_t = extern struct {
    x0: i16 = 0,
    y0: i16 = 0,
    x1: i16 = 0,
    y1: i16 = 0,
    x2: i16 = 0,
    y2: i16 = 0,
    color_argb8888: u32 = 0,
};

pub const ra8_drw_gradient_t = extern struct {
    color1_argb8888: u32 = 0,
    color2_argb8888: u32 = 0,
};

pub const ra8_drw_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub extern fn ra8_drw_init(cfg: [*c]const ra8_drw_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_drw_get_status(out_mask: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_get_hwrevision(out: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_clear_status(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_set_irq_enables(enable_mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_attach_handler(fn_ptr: ra8_drw_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_dispatch() callconv(.c) void;
pub extern fn ra8_drw_wait_idle(poll_budget: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_drw_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_drw_reset() callconv(.c) ra8_err_t;
pub extern fn ra8_drw_cache_flush(flush_fb: bool, flush_texture: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_set_gradient(grad: [*c]const ra8_drw_gradient_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_set_pattern(pattern_byte: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_set_pattern_enable(enable: bool, source_from_l5: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_set_blend(blend: [*c]const ra8_drw_blend_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_set_color_key(key_rgb: u32, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_set_texture(tex: [*c]const ra8_drw_texture_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_clear_texture() callconv(.c) ra8_err_t;
pub extern fn ra8_drw_load_clut(start_index: u8, entries: [*c]const u32, count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_fill_rect(rect: [*c]const ra8_drw_rect_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_blit_textured_subrect(rect: [*c]const ra8_drw_rect_t, src_x: u16, src_y: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_blit_textured_rect(rect: [*c]const ra8_drw_rect_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_draw_line(line: [*c]const ra8_drw_line_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_draw_triangle(tri: [*c]const ra8_drw_triangle_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_run_dlist(dlist_addr: [*c]const u32) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_perf_arm(event_ctr1: soc.drw.ra8_drw_perftrigger_t, event_ctr2: soc.drw.ra8_drw_perftrigger_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_perf_read(id: soc.drw.ra8_drw_perfcounter_id_t, out: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_perf_reset(id: soc.drw.ra8_drw_perfcounter_id_t) callconv(.c) ra8_err_t;

// ============================================================================
// DFU, Decompression Limits, Comic, EPUB, and Miniz
// ============================================================================
// ---- ra8_dfu.h -------------------------------------------------------------
pub const k_ra8_dfu_slot_a_base: u32 = 0x02020000;
pub const k_ra8_dfu_slot_b_base: u32 = 0x0208F000;
pub const k_ra8_dfu_page_size: u32 = 0x00000020;
pub const k_ra8_dfu_img_max: u32 = 0x0006EFE0;
pub const k_ra8_dfu_hdr_offset: u32 = 0x0006EFE0;
pub const k_ra8_dfu_hdr_magic: u32 = 0x52413844;
pub const k_ra8_dfu_run_base: u32 = 0x22020000;

pub const ra8_dfu_slot_t = u8;
pub const k_ra8_dfu_slot_a: ra8_dfu_slot_t = 0;
pub const k_ra8_dfu_slot_b: ra8_dfu_slot_t = 1;
pub const k_ra8_dfu_slot_none: ra8_dfu_slot_t = 2;

pub const k_ra8_dfu_boot_state_crc_span: u32 = 28;
pub const k_ra8_dfu_boot_state_default_tries: u32 = 3;

pub const ra8_dfu_boot_state_t = extern struct {
    magic: u32 = 0,
    write_seq: u32 = 0,
    trial_slot: u8 = 0,
    tries_left: u8 = 0,
    confirmed: u8 = 0,
    reserved0: u8 = 0,
    slot_seq: u32 = 0,
    reserved1: u32 = 0,
    reserved2: u32 = 0,
    reserved3: u32 = 0,
    crc32: u32 = 0,
};

pub const ra8_dfu_action_t = u8;
pub const k_ra8_dfu_action_dfu: ra8_dfu_action_t = 0;
pub const k_ra8_dfu_action_jump_a: ra8_dfu_action_t = 1;
pub const k_ra8_dfu_action_jump_b: ra8_dfu_action_t = 2;

pub const ra8_dfu_img_hdr_t = extern struct {
    magic: u32 = 0,
    seq: u32 = 0,
    img_len: u32 = 0,
    img_crc32: u32 = 0,
    entry: u32 = 0,
    rsv0: u32 = 0,
    rsv1: u32 = 0,
    rsv2: u32 = 0,
};

pub const ra8_dfu_boot_plan_t = extern struct {
    action: ra8_dfu_action_t = 0,
    is_trial: bool = false,
    next_tries: u8 = 0,
    dfu_target: ra8_dfu_slot_t = 0,
};

pub const ra8_dfu_bundle_crypto_t = extern struct {
    sha256_init: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    sha256_update: ?*const fn (?*anyopaque, [*c]const u8, u32) callconv(.c) ra8_err_t = null,
    sha256_final: ?*const fn (?*anyopaque, [*c]u8) callconv(.c) ra8_err_t = null,
    ecdsa_verify: ?*const fn (?*anyopaque, u32, [*c]const u8, [*c]const u8, u32) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_dfu_bundle_rollback_t = extern struct {
    read_floor: ?*const fn (?*anyopaque, [*c]u32) callconv(.c) ra8_err_t = null,
    commit_floor: ?*const fn (?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_dfu_crc32(data: [*c]const u8, len: u32) callconv(.c) u32;
pub extern fn ra8_dfu_hdr_valid(hdr: [*c]const ra8_dfu_img_hdr_t, computed_crc: u32) callconv(.c) bool;
pub extern fn ra8_dfu_run_target_valid(entry: u32, img_len: u32) callconv(.c) bool;
pub extern fn ra8_dfu_launch_unverified(src: usize, img_len: u32, entry: u32) callconv(.c) void;
pub extern fn ra8_dfu_select_slot(a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32) callconv(.c) ra8_dfu_slot_t;
pub extern fn ra8_dfu_boot_decide(dfu_trigger: bool, a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32) callconv(.c) ra8_dfu_action_t;
pub extern fn ra8_dfu_boot_decide_trial(dfu_trigger: bool, a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32, state: [*c]const ra8_dfu_boot_state_t, out_plan: [*c]ra8_dfu_boot_plan_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_slot_base(slot: ra8_dfu_slot_t) callconv(.c) usize;
pub extern fn ra8_dfu_other_slot(slot: ra8_dfu_slot_t) callconv(.c) ra8_dfu_slot_t;
pub extern fn ra8_dfu_read_header(slot: ra8_dfu_slot_t, out_hdr: [*c]ra8_dfu_img_hdr_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_slot_valid(slot: ra8_dfu_slot_t) callconv(.c) bool;
pub extern fn ra8_dfu_slot_seq(slot: ra8_dfu_slot_t, out_seq: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_program_prepare(inactive: ra8_dfu_slot_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_program_image(inactive: ra8_dfu_slot_t, img_offset: u32, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_program_commit(inactive: ra8_dfu_slot_t, img_len: u32, seq: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_program_verify(slot: ra8_dfu_slot_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_boot_state_valid(state: [*c]const ra8_dfu_boot_state_t) callconv(.c) bool;
pub extern fn ra8_dfu_boot_state_prepare(trial_slot: ra8_dfu_slot_t, tries_left: u8, confirmed: bool, slot_seq: u32, write_seq: u32, out_state: [*c]ra8_dfu_boot_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_boot_state_pick(copy0: [*c]const ra8_dfu_boot_state_t, copy1: [*c]const ra8_dfu_boot_state_t, out_state: [*c]ra8_dfu_boot_state_t, out_copy_idx: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_boot_state_read(out_state: [*c]ra8_dfu_boot_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_boot_state_write(trial_slot: ra8_dfu_slot_t, tries_left: u8, confirmed: bool, slot_seq: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_boot_state_erase_all() callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_confirm() callconv(.c) ra8_err_t;
pub extern fn ra8_dfu_set_bundle_hooks(crypto: [*c]const ra8_dfu_bundle_crypto_t, pubkey_handle: u32, rollback: [*c]const ra8_dfu_bundle_rollback_t) callconv(.c) ra8_err_t;

// ---- ra8_decomp_limits.h ---------------------------------------------------
pub const k_ra8_decomp_def_output_bytes: u64 = 64 * 1024 * 1024;
pub const k_ra8_decomp_def_max_ratio: u64 = 1024;
pub const k_ra8_decomp_def_ratio_grace: u64 = 64 * 1024;
pub const k_ra8_decomp_def_max_entries: u64 = 4096;
pub const k_ra8_decomp_def_max_iters: u64 = 1048576;
pub const k_ra8_decomp_def_max_depth: u64 = 2;

pub const ra8_decomp_limits_t = extern struct {
    max_output_bytes: u64 = 0,
    max_ratio: u32 = 0,
    ratio_grace_bytes: u32 = 0,
    max_entries: u32 = 0,
    max_iterations: u32 = 0,
    max_depth: u8 = 0,
};

pub const ra8_decomp_budget_t = extern struct {
    limits: ra8_decomp_limits_t = .{},
    out_bytes: u64 = 0,
    in_bytes: u64 = 0,
    entries: u32 = 0,
    iters: u32 = 0,
    depth: u8 = 0,
};

pub const ra8_decomp_read_fn = ?*const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub extern fn ra8_decomp_limits_default() callconv(.c) ra8_decomp_limits_t;
pub extern fn ra8_decomp_budget_init(b: [*c]ra8_decomp_budget_t, limits: [*c]const ra8_decomp_limits_t) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_charge_output(b: [*c]ra8_decomp_budget_t, in_total: u64, out_delta: u64) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_charge_entry(b: [*c]ra8_decomp_budget_t) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_charge_iter(b: [*c]ra8_decomp_budget_t) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_enter(b: [*c]ra8_decomp_budget_t) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_budget_leave(b: [*c]ra8_decomp_budget_t) callconv(.c) void;
pub extern fn ra8_decomp_check_declared(limits: [*c]const ra8_decomp_limits_t, comp_size: u64, out_size: u64) callconv(.c) ra8_err_t;
pub extern fn ra8_decomp_zip_entry_preflight(read_fn: ra8_decomp_read_fn, ctx: ?*anyopaque, archive_size: u64) callconv(.c) ra8_err_t;

// ---- comic.h / epub.h / miniz.h --------------------------------------------
pub const comic_t = fw_comic.Comic;
pub const comic_page_t = fw_comic.ComicPage;
pub const comic_kind_t = u8;
pub const k_comic_kind_none: comic_kind_t = fw_comic.k_comic_kind_none;
pub const comic_read_fn = ?*const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub extern fn comic_open(c: [*c]comic_t, read_fn: comic_read_fn, ctx: ?*anyopaque, size: u64, pages: [*c]comic_page_t, page_cap: u32, names: [*c]u8, names_cap: u32) callconv(.c) ra8_err_t;
pub extern fn comic_close(c: [*c]comic_t) callconv(.c) ra8_err_t;

pub inline fn comic_kind(c: [*c]const comic_t) comic_kind_t {
    if (c == null) return k_comic_kind_none;
    return c[0].kind;
}

pub inline fn comic_page_count(c: [*c]const comic_t) u32 {
    if (c == null) return 0;
    if (c[0].kind == k_comic_kind_none) return 0;
    return c[0].page_count;
}

pub const epub_book_t = fw_epub.EpubBook;
pub const epub_mem_media_t = fw_epub.EpubMemMedia;
pub extern fn epub_open(media: ?*const anyopaque, path: [*c]const u8, out_book: [*c]epub_book_t) callconv(.c) ra8_err_t;

pub const mz_bool = c_int;
pub const mz_uint = c_uint;
pub const MZ_TRUE: mz_bool = 1;
pub const MZ_NO_COMPRESSION: mz_uint = 0;

pub const mz_zip_archive = extern struct {
    m_archive_size: u64 = 0,
    m_central_directory_file_ofs: u64 = 0,
    m_total_files: u32 = 0,
    m_zip_mode: c_int = 0,
    m_zip_type: c_int = 0,
    m_last_error: c_int = 0,
    m_file_offset_alignment: u64 = 0,
    m_pAlloc: ?*anyopaque = null,
    m_pFree: ?*anyopaque = null,
    m_pRealloc: ?*anyopaque = null,
    m_pAlloc_opaque: ?*anyopaque = null,
    m_pRead: ?*anyopaque = null,
    m_pWrite: ?*anyopaque = null,
    m_pNeeds_keepalive: ?*anyopaque = null,
    m_pIO_opaque: ?*anyopaque = null,
    m_pState: ?*anyopaque = null,
};

pub const mz_zip_archive_file_stat = extern struct {
    m_file_index: u32 = 0,
    m_central_dir_ofs: u64 = 0,
    m_version_made_by: u16 = 0,
    m_version_needed: u16 = 0,
    m_bit_flag: u16 = 0,
    m_method: u16 = 0,
    m_crc32: u32 = 0,
    m_comp_size: u64 = 0,
    m_uncomp_size: u64 = 0,
    m_internal_attr: u16 = 0,
    m_external_attr: u32 = 0,
    m_local_header_ofs: u64 = 0,
    m_comment_size: u32 = 0,
    m_is_directory: c_int = 0,
    m_is_encrypted: c_int = 0,
    m_is_supported: c_int = 0,
    m_filename: [512]u8 = @splat(0),
    m_comment: [512]u8 = @splat(0),
    m_time: c_long = 0,
};

pub extern fn mz_free(p: ?*anyopaque) callconv(.c) void;
pub extern fn mz_zip_reader_init_mem(pZip: [*c]mz_zip_archive, pMem: ?*const anyopaque, size: usize, flags: u32) callconv(.c) mz_bool;
pub extern fn mz_zip_reader_end(pZip: [*c]mz_zip_archive) callconv(.c) mz_bool;
pub extern fn mz_zip_writer_init_heap(pZip: [*c]mz_zip_archive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) callconv(.c) mz_bool;
pub extern fn mz_zip_writer_add_mem(pZip: [*c]mz_zip_archive, pArchive_name: [*c]const u8, pBuf: ?*const anyopaque, buf_size: usize, level_and_flags: mz_uint) callconv(.c) mz_bool;
pub extern fn mz_zip_writer_finalize_heap_archive(pZip: [*c]mz_zip_archive, ppBuf: [*c]?*anyopaque, pSize: [*c]usize) callconv(.c) mz_bool;
pub extern fn mz_zip_writer_end(pZip: [*c]mz_zip_archive) callconv(.c) mz_bool;

// ============================================================================
// ABI layout assertions
// ============================================================================
comptime {
    std.debug.assert(@sizeOf(ra8_dfu_boot_state_t) == 32);
    std.debug.assert(@sizeOf(ra8_dfu_img_hdr_t) == 32);
    std.debug.assert(@sizeOf(ra8_dfu_boot_plan_t) == 4);
    std.debug.assert(@sizeOf(struct_stat) == 144);
}

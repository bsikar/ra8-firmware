// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/zig_host/misc_part1_a_tests.zig`
//! and `tests/zig_host/misc_part1_b_tests.zig` (except `ra8_board_ra8p1_cov.zig`,
//! which uses `misc_ra8p1_api.zig`).
//!
//! Every `extern struct` layout, enum width, constant value, and `extern fn`
//! signature is verified directly against the authoritative C headers and Zig
//! C-ABI implementations.

const builtin = @import("builtin");
const std = @import("std");
const common = @import("host_common_api");
const support = @import("support_api");
const soc = @import("ra8_regs");
const ra8_dfu = @import("ra8_dfu");

// ============================================================================
// Re-exports from host_common_api
// ============================================================================
pub const Ra8Err = common.Ra8Err;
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

pub inline fn ra8_err_is_error(err: Ra8Err) bool {
    return err != k_ra8_ok;
}

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const Ra8FakeMmioLimits = common.Ra8FakeMmioLimits;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const Ra8Mstp = common.Ra8Mstp;
pub const ra8_mstp = common.ra8_mstp;
pub const RMstpRegs = common.RMstpRegs;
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

pub const Ra8LogByteSinkFn = common.Ra8LogByteSinkFn;
pub const ra8_log_emit_error = common.ra8_log_emit_error;
pub const ra8_log_emit_warn = common.ra8_log_emit_warn;
pub const ra8_log_emit_info = common.ra8_log_emit_info;
pub const ra8_log_emit_error_val = common.ra8_log_emit_error_val;
pub const ra8_log_emit_info_val = common.ra8_log_emit_info_val;
pub const ra8_log_emit_debug = common.ra8_log_emit_debug;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;

// Standard C / POSIX libc bindings (x86_64-linux-gnu & macOS)
pub const SIZE_MAX: usize = std.math.maxInt(usize);

pub const MaxAlign = extern struct {
    ll: c_longlong = 0,
    ld: c_longdouble = 0,
};

pub const Mode = if (builtin.os.tag == .macos) u16 else u32;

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

pub const RA8_POSIX_CLOSE_WRAP_TEST: i32 = 1;

pub extern "c" fn open(path: ?[*:0]const u8, oflag: c_int, ...) callconv(.c) c_int;
pub extern "c" fn openat(dirfd: c_int, path: ?[*:0]const u8, oflag: c_int, ...) callconv(.c) c_int;
pub extern "c" fn close(fd: c_int) callconv(.c) c_int;
pub extern "c" fn write(fd: c_int, buf: ?*const anyopaque, count: usize) callconv(.c) isize;
pub extern "c" fn mkdir(path: ?[*:0]const u8, mode: Mode) callconv(.c) c_int;
pub extern "c" fn mkdirat(dirfd: c_int, path: ?[*:0]const u8, mode: Mode) callconv(.c) c_int;
pub extern "c" fn rmdir(path: ?[*:0]const u8) callconv(.c) c_int;
pub extern "c" fn unlink(path: ?[*:0]const u8) callconv(.c) c_int;
pub extern "c" fn unlinkat(dirfd: c_int, path: ?[*:0]const u8, flags: c_int) callconv(.c) c_int;
pub extern "c" fn symlink(target: ?[*:0]const u8, linkpath: ?[*:0]const u8) callconv(.c) c_int;
pub extern "c" fn symlinkat(target: ?[*:0]const u8, newdirfd: c_int, linkpath: ?[*:0]const u8) callconv(.c) c_int;
pub extern "c" fn stat(path: ?[*:0]const u8, buf: ?*struct_stat) callconv(.c) c_int;
pub extern "c" fn fstat(fd: c_int, buf: ?*struct_stat) callconv(.c) c_int;
pub extern "c" fn mkdtemp(template: ?[*:0]u8) callconv(.c) ?[*:0]u8;
pub extern "c" fn chdir(path: ?[*:0]const u8) callconv(.c) c_int;
pub extern "c" fn fchdir(fd: c_int) callconv(.c) c_int;

// fw_if_fs*.h / fw_fs.h / ra8_io_*.h
// ============================================================================
pub const k_fw_fs_path_cap = support.k_fw_fs_path_cap;

pub const FwFsNodeType = support.FwFsNodeType;
pub const k_fw_fs_node_none = support.k_fw_fs_node_none;
pub const k_fw_fs_node_file = support.k_fw_fs_node_file;
pub const k_fw_fs_node_directory = support.k_fw_fs_node_directory;
pub const k_fw_fs_node_symlink = support.k_fw_fs_node_symlink;
pub const k_fw_fs_node_other = support.k_fw_fs_node_other;

pub const FwFsOpenMode = support.FwFsOpenMode;
pub const k_fw_fs_open_read = support.k_fw_fs_open_read;
pub const k_fw_fs_open_write_truncate = support.k_fw_fs_open_write_truncate;
pub const k_fw_fs_open_append = support.k_fw_fs_open_append;
pub const k_fw_fs_open_create_new = support.k_fw_fs_open_create_new;

pub const FwFsTransactionPolicy = support.FwFsTransactionPolicy;
pub const k_fw_fs_txn_create_new = support.k_fw_fs_txn_create_new;
pub const k_fw_fs_txn_replace_atomic = support.k_fw_fs_txn_replace_atomic;

pub const FwFsCapability = support.FwFsCapability;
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
pub const k_fw_fs_cap_created_time = support.k_fw_fs_cap_created_time;
pub const k_fw_fs_cap_modified_time = support.k_fw_fs_cap_modified_time;
pub const k_fw_fs_cap_accessed_time = support.k_fw_fs_cap_accessed_time;

pub const FwFsCaps = support.FwFsCaps;

pub const FwFsDatetime = support.FwFsDatetime;

pub const FwFsTimestamp = support.FwFsTimestamp;

pub const FwFsStat = support.FwFsStat;

pub const FwFsDirent = support.FwFsDirent;

pub const FwFsDirentValue = support.FwFsDirentValue;

pub const FwFsSpace = support.FwFsSpace;

pub const FwFsListFn = support.FwFsListFn;
pub const FwFsValidateFn = support.FwFsValidateFn;

pub const FwFsNamespaceIface = support.FwFsNamespaceIface;

pub const FwFsStreamIface = support.FwFsStreamIface;

pub const FwFsTransactionIface = support.FwFsTransactionIface;

pub const FwFsNamespace = support.FwFsNamespace;

pub const FwFsStreamPort = support.FwFsStreamPort;

pub const FwFsTransactionPort = support.FwFsTransactionPort;

pub const FwFs = support.FwFs;

pub const FwFsFile = support.FwFsFile;

pub const FwFsDir = support.FwFsDir;

pub const FwFsTransaction = support.FwFsTransaction;

pub extern fn fw_fs_path_validate(caps: ?*const FwFsCaps, path: ?[*:0]const u8) callconv(.c) Ra8Err;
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
pub const fw_fs_bind = support.fw_fs_bind;

// ---- fw_if_fs_posix.h / fw_if_fs_posix_internal.h --------------------------
pub const FwFsPosixCfg = extern struct {
    root_path: ?[*:0]const u8 = null,
    removable_media: bool = false,
};

pub const FwFsPosixState = extern struct {
    root_fd: c_int = 0,
    transaction_id: u32 = 0,
    removable_media: bool = false,
    atomic_noreplace: bool = false,
    initialized: bool = false,
};

pub const k_posix_component_cap: u16 = 256;

pub const PosixRootAlias = u8;
pub const k_posix_root_alias_none: PosixRootAlias = 0;
pub const k_posix_root_alias_tmp: PosixRootAlias = 1;
pub const k_posix_root_alias_var: PosixRootAlias = 2;

pub const FwFsPosixTestDirReadFn = ?*const fn (?*anyopaque, c_int, ?[*]u8, u32, ?*c_int) callconv(.c) i64;

pub extern fn fw_fs_posix_init(out: ?*FwFs, state: ?*FwFsPosixState, cfg: ?*const FwFsPosixCfg) callconv(.c) Ra8Err;
pub extern fn fw_fs_posix_deinit(state: ?*FwFsPosixState) callconv(.c) Ra8Err;
pub extern fn ra8_fs_posix_test_set_directory_reader(reader: FwFsPosixTestDirReadFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn priv_fs_posix_close_fd(fd: ?*c_int) callconv(.c) Ra8Err;
pub extern fn priv_fs_posix_close_fd_preserve(fd: ?*c_int, primary: Ra8Err) callconv(.c) Ra8Err;
pub extern fn priv_fs_posix_root_alias_classify(component: ?[*:0]const u8, target: ?[*]const u8, target_bytes: usize, out_alias: ?*PosixRootAlias) callconv(.c) Ra8Err;
pub extern fn priv_fs_posix_root_alias_open(root_fd: c_int, alias: PosixRootAlias, out_fd: ?*c_int) callconv(.c) Ra8Err;

// ---- fw_fs.h / ra8_io_blockdev*.h / ra8_io_vfs.h / fw_if_fs_ra8_vfs.h ------
pub const k_ra8_io_block_size_bytes: u16 = 512;
pub const k_ra8_io_vfs_name_max = support.k_ra8_io_vfs_name_max;
pub const k_fw_fs_ra8_vfs_full_path_cap = support.k_fw_fs_ra8_vfs_full_path_cap;

pub const Ra8FsType = support.Ra8FsType;
pub const k_ra8_fs_type_unknown: Ra8FsType = 0;
pub const k_ra8_fs_type_fat12: Ra8FsType = 12;
pub const k_ra8_fs_type_fat16: Ra8FsType = 16;
pub const k_ra8_fs_type_fat32: Ra8FsType = 32;
pub const k_ra8_fs_type_exfat: Ra8FsType = 64;

pub const Ra8FsBackend = support.Ra8FsBackend;

pub const Ra8FsFormatOpts = extern struct {
    type: Ra8FsType = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const Ra8FsMount = support.Ra8FsMount;

pub const Ra8IoBlockdevIface = opaque {};
pub const Ra8IoBlockdev = extern struct {
    iface: ?*const Ra8IoBlockdevIface = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoBlockdevRamState = extern struct {
    storage: ?[*]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub const Ra8IoStreamIface = opaque {};
pub const Ra8IoStream = extern struct {
    iface: ?*const Ra8IoStreamIface = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoStreamRamState = extern struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

pub const FwFsRa8VfsCfg = support.FwFsRa8VfsCfg;

pub const FwFsRa8VfsState = support.FwFsRa8VfsState;

pub extern fn ra8_fs_format(backend: ?*const Ra8FsBackend, opts: ?*const Ra8FsFormatOpts) callconv(.c) Ra8Err;
pub extern fn ra8_fs_mount(backend: ?*const Ra8FsBackend, out_handle: ?*?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_fs_unmount(handle: ?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_as_fs_backend(bd: ?*const Ra8IoBlockdev, out: ?*Ra8FsBackend) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_ram_init(bd: ?*Ra8IoBlockdev, state: ?*Ra8IoBlockdevRamState, storage: ?[*]u8, block_count: u32, read_only: bool) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_init() callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_mount(name: ?[*:0]const u8, mount: ?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_unmount(name: ?[*:0]const u8) callconv(.c) Ra8Err;
pub const fw_fs_ra8_vfs_init = support.fw_fs_ra8_vfs_init;
pub extern fn ra8_io_stream_puts(s: ?*Ra8IoStream, str: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_stream_ram_init(s: ?*Ra8IoStream, state: ?*Ra8IoStreamRamState, buf: ?[*]u8, cap: u32) callconv(.c) Ra8Err;

// ---- fw_if_fs_contract_test.h / fw_if_fs_cursor_test.h ---------------------
pub extern fn ra8_test_fw_if_fs_check_contract_guards(fs: ?*const FwFs) callconv(.c) void;
pub extern fn ra8_test_fw_if_fs_vfs_init_guards(mount: ?*Ra8FsMount) callconv(.c) void;
pub extern fn fw_if_fs_test_directory_cursors(fs: ?*const FwFs) callconv(.c) void;

// fw_os.h / fw_os_host_test.h
pub const K_FW_OS_THREAD_STORAGE_WORDS: usize = 32;
pub const K_FW_OS_MUTEX_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_SEM_STORAGE_WORDS: usize = 16;
pub const K_FW_OS_WAIT_FOREVER: u32 = std.math.maxInt(u32);
pub const K_FW_OS_NO_WAIT: u32 = 0;

pub const FwOsPriority = u8;
pub const k_fw_os_priority_idle: FwOsPriority = 0;
pub const k_fw_os_priority_low: FwOsPriority = 1;
pub const k_fw_os_priority_normal: FwOsPriority = 2;
pub const k_fw_os_priority_high: FwOsPriority = 3;

pub const FwOsThread = extern struct {
    storage: [K_FW_OS_THREAD_STORAGE_WORDS]u64 = @splat(0),
};

pub const FwOsMutex = extern struct {
    storage: [K_FW_OS_MUTEX_STORAGE_WORDS]u64 = @splat(0),
};

pub const FwOsSem = extern struct {
    storage: [K_FW_OS_SEM_STORAGE_WORDS]u64 = @splat(0),
};

pub const FwOsIrqKey = u32;

pub const FwOsThreadCfg = extern struct {
    name: ?[*:0]const u8 = null,
    entry: ?*const fn (?*anyopaque) callconv(.c) void = null,
    arg: ?*anyopaque = null,
    stack: ?*anyopaque = null,
    stack_bytes: usize = 0,
    priority: FwOsPriority = 0,
};

pub extern fn fw_os_thread_create(thread: ?*FwOsThread, cfg: ?*const FwOsThreadCfg) callconv(.c) Ra8Err;
pub extern fn fw_os_thread_delete(thread: ?*FwOsThread) callconv(.c) Ra8Err;
pub extern fn fw_os_thread_sleep_ms(ms: u32) callconv(.c) void;
pub extern fn fw_os_thread_yield() callconv(.c) void;
pub extern fn fw_os_mutex_init(mutex: ?*FwOsMutex, recursive: bool) callconv(.c) Ra8Err;
pub extern fn fw_os_mutex_deinit(mutex: ?*FwOsMutex) callconv(.c) Ra8Err;
pub extern fn fw_os_mutex_lock(mutex: ?*FwOsMutex, timeout_ms: u32) callconv(.c) Ra8Err;
pub extern fn fw_os_mutex_unlock(mutex: ?*FwOsMutex) callconv(.c) Ra8Err;
pub extern fn fw_os_sem_init(sem: ?*FwOsSem, initial_count: u32) callconv(.c) Ra8Err;
pub extern fn fw_os_sem_deinit(sem: ?*FwOsSem) callconv(.c) Ra8Err;
pub extern fn fw_os_sem_take(sem: ?*FwOsSem, timeout_ms: u32) callconv(.c) Ra8Err;
pub extern fn fw_os_sem_give(sem: ?*FwOsSem) callconv(.c) Ra8Err;
pub extern fn fw_os_irq_lock() callconv(.c) FwOsIrqKey;
pub extern fn fw_os_irq_unlock(key: FwOsIrqKey) callconv(.c) void;
pub extern fn fw_os_uptime_ms() callconv(.c) u32;
pub extern fn fw_os_tick_hz() callconv(.c) u32;

pub const k_fw_os_host_test_max_threads: u32 = 4;
pub const FwOsHostTestCall = u32;
pub const k_fw_os_host_test_call_none: FwOsHostTestCall = 0;
pub const k_fw_os_host_test_call_thread_create: FwOsHostTestCall = 1;
pub const k_fw_os_host_test_call_thread_delete: FwOsHostTestCall = 2;
pub const k_fw_os_host_test_call_mutex_init: FwOsHostTestCall = 3;
pub const k_fw_os_host_test_call_mutex_deinit: FwOsHostTestCall = 4;
pub const k_fw_os_host_test_call_mutex_lock: FwOsHostTestCall = 5;
pub const k_fw_os_host_test_call_mutex_unlock: FwOsHostTestCall = 6;
pub const k_fw_os_host_test_call_sem_init: FwOsHostTestCall = 7;
pub const k_fw_os_host_test_call_sem_deinit: FwOsHostTestCall = 8;
pub const k_fw_os_host_test_call_sem_take: FwOsHostTestCall = 9;
pub const k_fw_os_host_test_call_sem_give: FwOsHostTestCall = 10;

pub extern fn fw_os_host_test_fail_next(call: FwOsHostTestCall, err: Ra8Err) callconv(.c) Ra8Err;
pub extern fn fw_os_host_test_failure_armed() callconv(.c) bool;
pub extern fn fw_os_host_test_reset() callconv(.c) void;
pub extern fn fw_os_host_test_run_thread(index: u32) callconv(.c) Ra8Err;
pub extern fn fw_os_host_test_thread_count() callconv(.c) u32;
pub extern fn fw_os_host_test_yield_count() callconv(.c) u32;
pub extern fn fw_os_host_test_irq_is_masked() callconv(.c) bool;
pub extern fn fw_os_host_test_irq_lock_count() callconv(.c) u32;
pub extern fn fw_os_host_test_irq_unlock_count() callconv(.c) u32;

// Port, GPIO, Time, Bit Constants, CGC, ISR, Fake IRQ, Exception
pub const Ra8Port = u8;
pub const k_ra8_port_0: Ra8Port = 0;
pub const k_ra8_port_1: Ra8Port = 1;
pub const k_ra8_port_2: Ra8Port = 2;
pub const k_ra8_port_3: Ra8Port = 3;
pub const k_ra8_port_4: Ra8Port = 4;
pub const k_ra8_port_5: Ra8Port = 5;
pub const k_ra8_port_6: Ra8Port = 6;
pub const k_ra8_port_7: Ra8Port = 7;
pub const k_ra8_port_8: Ra8Port = 8;
pub const k_ra8_port_9: Ra8Port = 9;
pub const k_ra8_port_10: Ra8Port = 10;
pub const k_ra8_port_11: Ra8Port = 11;
pub const k_ra8_port_12: Ra8Port = 12;
pub const k_ra8_port_13: Ra8Port = 13;
pub const k_ra8_port_14: Ra8Port = 14;
pub const k_ra8_port_count: Ra8Port = 15;
pub const k_ra8_port_max: Ra8Port = 14;

pub const Ra8Pin = u8;
pub const k_ra8_pin_0: Ra8Pin = 0;
pub const k_ra8_pin_1: Ra8Pin = 1;
pub const k_ra8_pin_2: Ra8Pin = 2;
pub const k_ra8_pin_3: Ra8Pin = 3;
pub const k_ra8_pin_4: Ra8Pin = 4;
pub const k_ra8_pin_5: Ra8Pin = 5;
pub const k_ra8_pin_6: Ra8Pin = 6;
pub const k_ra8_pin_7: Ra8Pin = 7;
pub const k_ra8_pin_8: Ra8Pin = 8;
pub const k_ra8_pin_9: Ra8Pin = 9;
pub const k_ra8_pin_10: Ra8Pin = 10;
pub const k_ra8_pin_11: Ra8Pin = 11;
pub const k_ra8_pin_12: Ra8Pin = 12;
pub const k_ra8_pin_13: Ra8Pin = 13;
pub const k_ra8_pin_14: Ra8Pin = 14;
pub const k_ra8_pin_15: Ra8Pin = 15;
pub const k_ra8_pin_count: Ra8Pin = 16;
pub const k_ra8_pin_max: Ra8Pin = 15;

pub const Ra8PortPin = u16;
pub const k_ra8_pin_none: Ra8PortPin = 0xFFFF;
pub const k_ra8_pin_led1: Ra8PortPin = 0x0600;
pub const k_ra8_pin_led2: Ra8PortPin = 0x0303;
pub const k_ra8_pin_led3: Ra8PortPin = 0x0A07;
pub const k_ra8_pin_lcd_reset_l: Ra8PortPin = 0x0606;
pub const k_ra8_pin_lcd_blen: Ra8PortPin = 0x050E;

pub inline fn RA8_PIN(port: anytype, pin: anytype) Ra8PortPin {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}
pub inline fn RA8_PIN_PORT(p: anytype) Ra8Port {
    return @truncate((@as(u16, @intCast(p)) >> 8) & 0xFF);
}
pub inline fn RA8_PIN_PIN(p: anytype) Ra8Pin {
    return @truncate(@as(u16, @intCast(p)) & 0xFF);
}

pub const Ra8Level = u8;
pub const k_ra8_level_low: Ra8Level = 0;
pub const k_ra8_level_high: Ra8Level = 1;

pub const Ra8PinPull = u8;
pub const k_ra8_pull_none: Ra8PinPull = 0;
pub const k_ra8_pull_up: Ra8PinPull = 1;
pub const k_ra8_pull_down: Ra8PinPull = 2;

pub const Ra8Psel = u8;
pub const k_ra8_psel_gpio: Ra8Psel = 0x00;
pub const k_ra8_psel_sci_async: Ra8Psel = 0x04;
pub const k_ra8_psel_ceu: Ra8Psel = 0x0F;
pub const k_ra8_psel_usb_fs: Ra8Psel = 0x13;
pub const k_ra8_psel_usb_hs: Ra8Psel = 0x14;

pub extern fn ra8_gpio_output_init(pin: Ra8PortPin, init_level: Ra8Level) callconv(.c) Ra8Err;

pub const k_ra8_cpuclk0_hz: u32 = 1000000000;
pub const k_ra8_pclka_hz: u32 = 125000000;

pub const Ra8ClockId = u8;
pub const k_ra8_clock_id_cpuclk0: Ra8ClockId = 0;
pub const k_ra8_clock_id_cpuclk1: Ra8ClockId = 1;
pub const k_ra8_clock_id_iclk: Ra8ClockId = 2;
pub const k_ra8_clock_id_pclka: Ra8ClockId = 3;
pub const k_ra8_clock_id_pclkb: Ra8ClockId = 4;
pub const k_ra8_clock_id_pclkc: Ra8ClockId = 5;
pub const k_ra8_clock_id_pclkd: Ra8ClockId = 6;
pub const k_ra8_clock_id_pclke: Ra8ClockId = 7;
pub const k_ra8_clock_id_fclk: Ra8ClockId = 8;
pub const k_ra8_clock_id_mriclk: Ra8ClockId = 9;

pub extern fn ra8_cgc_init() callconv(.c) Ra8Err;
pub extern fn ra8_cgc_get_clock_hz(id: Ra8ClockId, out_hz: ?*u32) callconv(.c) Ra8Err;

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
pub const Ra8IsrHandler = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_isr_init() callconv(.c) Ra8Err;
pub extern fn ra8_isr_register(event: soc.elc.ra8_elc_event_t, handler: Ra8IsrHandler, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_isr_unregister(event: soc.elc.ra8_elc_event_t) callconv(.c) Ra8Err;
pub extern fn ra8_isr_lookup_slot(event: soc.elc.ra8_elc_event_t, out_slot: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_fake_irq_fire(event: soc.elc.ra8_elc_event_t) callconv(.c) Ra8Err;

pub const Ra8ExceptionFrame = extern struct {
    r0: u32 = 0,
    r1: u32 = 0,
    r2: u32 = 0,
    r3: u32 = 0,
    r12: u32 = 0,
    lr: u32 = 0,
    pc: u32 = 0,
    xpsr: u32 = 0,
};

pub extern fn ra8_exception_report(frame: ?*const Ra8ExceptionFrame, exc_number: u32) callconv(.c) noreturn;

// EK-RA8D2 Board, Panel, Touch, OV5640, Clock/PWM/Timer Interfaces, PDM
pub const k_ra8_board_sram_base: usize = 0x22000000;
pub const k_ra8_board_sdram_base: usize = 0x68000000;
pub const k_ra8_board_sdram_size: u32 = 0x04000000;
pub const k_ra8_board_xspi_flash_size: u32 = 0x04000000;

pub const k_panel_width_px: u16 = 1024;
pub const k_panel_height_px: u16 = 600;
pub const k_ra8_board_fb_align_bytes: u16 = 64;

pub const Ra8BoardInfo = extern struct {
    name: ?[*:0]const u8 = null,
    doc_rev: ?[*:0]const u8 = null,
    mcu: ?[*:0]const u8 = null,
};

pub const Ra8BoardLedId = u8;
pub const k_ra8_board_led1: Ra8BoardLedId = 0;
pub const k_ra8_board_led2: Ra8BoardLedId = 1;
pub const k_ra8_board_led3: Ra8BoardLedId = 2;
pub const k_ra8_board_led_blue: Ra8BoardLedId = k_ra8_board_led1;
pub const k_ra8_board_led_green: Ra8BoardLedId = k_ra8_board_led2;
pub const k_ra8_board_led_red: Ra8BoardLedId = k_ra8_board_led3;
pub const k_ra8_board_led_count: Ra8BoardLedId = 3;

pub const Ra8BoardSwId = u8;
pub const k_ra8_board_sw1: Ra8BoardSwId = 0;
pub const k_ra8_board_sw2: Ra8BoardSwId = 1;
pub const k_ra8_board_sw_count: Ra8BoardSwId = 2;
pub const k_ra8_board_sw1_irq: u8 = 13;
pub const k_ra8_board_sw2_irq: u8 = 12;

pub const Ra8BoardSwState = u8;
pub const k_ra8_board_sw_released: Ra8BoardSwState = 0;
pub const k_ra8_board_sw_pressed: Ra8BoardSwState = 1;
pub const Ra8BoardSwIrqCb = ?*const fn (?*anyopaque) callconv(.c) void;

pub const Ra8BoardGlcdcFmt = u8;
pub const k_ra8_board_glcdc_fmt_rgb888: Ra8BoardGlcdcFmt = 0;
pub const k_ra8_board_glcdc_fmt_rgb666: Ra8BoardGlcdcFmt = 1;
pub const k_ra8_board_glcdc_fmt_rgb565: Ra8BoardGlcdcFmt = 2;

pub const Ra8BoardGlcdcPin = extern struct {
    signal: ?[*]const u8 = null,
    pin: Ra8PortPin = 0,
};

pub extern const g_ra8_board_glcdc_rgb888_pins: [35]Ra8BoardGlcdcPin;
pub extern const g_ra8_board_glcdc_rgb666_pins: [29]Ra8BoardGlcdcPin;
pub extern const g_ra8_board_glcdc_rgb565_pins: [27]Ra8BoardGlcdcPin;
pub extern const g_ra8_board_glcdc_rgb888_pin_count: u32;
pub extern const g_ra8_board_glcdc_rgb666_pin_count: u32;
pub extern const g_ra8_board_glcdc_rgb565_pin_count: u32;

pub const Ra8BoardBacklightCaps = extern struct {
    min_pct: u8 = 0,
    max_pct: u8 = 0,
    supports_pwm: bool = false,
};

pub const k_ra8_board_audio_pin_bclk: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_3);
pub const k_ra8_board_audio_pin_wclk: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_4);
pub const k_ra8_board_audio_pin_datin: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_5);
pub const k_ra8_board_audio_pin_datout: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_6);
pub const k_ra8_board_audio_pin_mclk: Ra8PortPin = RA8_PIN(k_ra8_port_13, k_ra8_pin_6);
pub const k_ra8_board_audio_pin_i2c_sda: Ra8PortPin = RA8_PIN(k_ra8_port_5, k_ra8_pin_11);
pub const k_ra8_board_audio_pin_i2c_scl: Ra8PortPin = RA8_PIN(k_ra8_port_5, k_ra8_pin_12);

pub const Ra8BoardArduinoPin = u16;
pub const k_ra8_board_arduino_d2: Ra8BoardArduinoPin = RA8_PIN(k_ra8_port_0, k_ra8_pin_11);
pub const k_ra8_board_arduino_d3: Ra8BoardArduinoPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_11);
pub const k_ra8_board_arduino_d4: Ra8BoardArduinoPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_10);
pub const k_ra8_board_arduino_d6: Ra8BoardArduinoPin = RA8_PIN(k_ra8_port_1, k_ra8_pin_5);
pub const k_ra8_board_arduino_d8: Ra8BoardArduinoPin = RA8_PIN(k_ra8_port_13, k_ra8_pin_1);
pub const k_ra8_board_arduino_d13: Ra8BoardArduinoPin = RA8_PIN(k_ra8_port_1, k_ra8_pin_2);
pub const k_ra8_board_arduino_a0: Ra8BoardArduinoPin = RA8_PIN(k_ra8_port_0, k_ra8_pin_1);
pub const k_ra8_board_arduino_a5: Ra8BoardArduinoPin = RA8_PIN(k_ra8_port_0, k_ra8_pin_15);

pub const Ra8BoardArduinoMode = u8;
pub const k_ra8_board_arduino_mode_input: Ra8BoardArduinoMode = 0;
pub const k_ra8_board_arduino_mode_input_pullup: Ra8BoardArduinoMode = 1;
pub const k_ra8_board_arduino_mode_output: Ra8BoardArduinoMode = 2;

pub const k_ra8_board_pmod1_spi_cs: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_4);
pub const k_ra8_board_pmod1_spi_copi: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_1);
pub const k_ra8_board_pmod1_spi_cipo: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_2);
pub const k_ra8_board_pmod1_spi_sck: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_3);
pub const k_ra8_board_pmod2_spi_cs: Ra8PortPin = RA8_PIN(k_ra8_port_6, k_ra8_pin_4);
pub const k_ra8_board_pmod2_spi_copi: Ra8PortPin = RA8_PIN(k_ra8_port_6, k_ra8_pin_3);
pub const k_ra8_board_pmod2_spi_cipo: Ra8PortPin = RA8_PIN(k_ra8_port_6, k_ra8_pin_2);
pub const k_ra8_board_pmod2_spi_sck: Ra8PortPin = RA8_PIN(k_ra8_port_6, k_ra8_pin_1);

pub const k_ra8_board_cam_d0: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_0);
pub const k_ra8_board_cam_d7: Ra8PortPin = RA8_PIN(k_ra8_port_7, k_ra8_pin_3);
pub const k_ra8_board_cam_vsync: Ra8PortPin = RA8_PIN(k_ra8_port_11, k_ra8_pin_2);
pub const k_ra8_board_cam_hsync: Ra8PortPin = RA8_PIN(k_ra8_port_11, k_ra8_pin_3);
pub const k_ra8_board_cam_pclk: Ra8PortPin = RA8_PIN(k_ra8_port_11, k_ra8_pin_4);
pub const k_ra8_board_cam_xclk: Ra8PortPin = RA8_PIN(k_ra8_port_5, k_ra8_pin_1);
pub const k_ra8_board_cam_rst: Ra8PortPin = RA8_PIN(k_ra8_port_7, k_ra8_pin_9);
pub const k_ra8_board_camera_i2c_channel: u8 = 1;

pub const k_ra8_board_xspi_cs: Ra8PortPin = RA8_PIN(k_ra8_port_1, k_ra8_pin_4);
pub const k_ra8_board_xspi_clk: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_8);
pub const k_ra8_board_xspi_reset: Ra8PortPin = RA8_PIN(k_ra8_port_1, k_ra8_pin_6);
pub const k_ra8_board_xspi_dq0: Ra8PortPin = RA8_PIN(k_ra8_port_1, k_ra8_pin_0);

pub const k_ra8_board_mipi_dsi_te: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_11);
pub const k_ra8_board_mipi_dsi_reset_n: Ra8PortPin = RA8_PIN(k_ra8_port_6, k_ra8_pin_6);
pub const k_ra8_board_mipi_dsi_backlight: Ra8PortPin = RA8_PIN(k_ra8_port_5, k_ra8_pin_14);
pub const k_ra8_board_mipi_dsi_touch_int: Ra8PortPin = RA8_PIN(k_ra8_port_1, k_ra8_pin_11);

pub const k_ra8_board_uart_console: u8 = 0;
pub const k_ra8_board_uart_console_sci_channel: u8 = 8;
pub const k_ra8_board_uart_console_pin_txd: Ra8PortPin = RA8_PIN(k_ra8_port_13, k_ra8_pin_2);
pub const k_ra8_board_uart_console_pin_rxd: Ra8PortPin = RA8_PIN(k_ra8_port_13, k_ra8_pin_3);
pub const k_ra8_board_uart_console_pin_rts: Ra8PortPin = RA8_PIN(k_ra8_port_13, k_ra8_pin_4);
pub const k_ra8_board_uart_console_pin_cts: Ra8PortPin = RA8_PIN(k_ra8_port_13, k_ra8_pin_5);

pub const k_ra8_board_eth_pin_mdint: Ra8PortPin = RA8_PIN(k_ra8_port_1, k_ra8_pin_7);
pub const k_ra8_board_eth_pin_mdc: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_15);
pub const k_ra8_board_eth_pin_mdio: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_14);
pub const k_ra8_board_eth_pin_txd0: Ra8PortPin = RA8_PIN(k_ra8_port_3, k_ra8_pin_7);
pub const k_ra8_board_eth_pin_txd1: Ra8PortPin = RA8_PIN(k_ra8_port_3, k_ra8_pin_6);
pub const k_ra8_board_eth_pin_txd2: Ra8PortPin = RA8_PIN(k_ra8_port_3, k_ra8_pin_5);
pub const k_ra8_board_eth_pin_txd3: Ra8PortPin = RA8_PIN(k_ra8_port_3, k_ra8_pin_4);
pub const k_ra8_board_eth_pin_tx_ctl: Ra8PortPin = RA8_PIN(k_ra8_port_3, k_ra8_pin_10);
pub const k_ra8_board_eth_pin_tx_clk: Ra8PortPin = RA8_PIN(k_ra8_port_3, k_ra8_pin_9);
pub const k_ra8_board_eth_pin_rxd0: Ra8PortPin = RA8_PIN(k_ra8_port_9, k_ra8_pin_6);
pub const k_ra8_board_eth_pin_rxd1: Ra8PortPin = RA8_PIN(k_ra8_port_9, k_ra8_pin_7);
pub const k_ra8_board_eth_pin_rxd2: Ra8PortPin = RA8_PIN(k_ra8_port_9, k_ra8_pin_8);
pub const k_ra8_board_eth_pin_rxd3: Ra8PortPin = RA8_PIN(k_ra8_port_9, k_ra8_pin_9);
pub const k_ra8_board_eth_pin_rx_ctl: Ra8PortPin = RA8_PIN(k_ra8_port_2, k_ra8_pin_6);
pub const k_ra8_board_eth_pin_rx_clk: Ra8PortPin = RA8_PIN(k_ra8_port_9, k_ra8_pin_5);
pub const k_ra8_board_eth_pin_rstn: Ra8PortPin = RA8_PIN(k_ra8_port_7, k_ra8_pin_8);
pub const k_ra8_board_eth_etha_port: u8 = 1;
pub const k_ra8_board_eth_rmac_port: u8 = 1;
pub const k_ra8_board_eth_phy_addr: u8 = 0;

pub const k_ra8_board_usbfs_pin_dp: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_14);
pub const k_ra8_board_usbfs_pin_dm: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_15);
pub const k_ra8_board_usbfs_pin_vbus: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_7);
pub const k_ra8_board_usbfs_pin_vbusen: Ra8PortPin = RA8_PIN(k_ra8_port_5, k_ra8_pin_0);

pub const Ra8BoardUsbPort = u8;
pub const k_ra8_board_usb_port_fs: Ra8BoardUsbPort = 0;
pub const k_ra8_board_usb_port_hs: Ra8BoardUsbPort = 1;

pub const Ra8BoardUsbRole = u8;
pub const k_ra8_board_usb_role_device: Ra8BoardUsbRole = 0;
pub const k_ra8_board_usb_role_host: Ra8BoardUsbRole = 1;

pub const k_ra8_board_bringup_leds_none: u32 = 0x0;
pub const k_ra8_board_bringup_led1: u32 = 0x1;
pub const k_ra8_board_bringup_led2: u32 = 0x2;
pub const k_ra8_board_bringup_led3: u32 = 0x4;
pub const k_ra8_board_bringup_leds_all: u32 = 0x7;

pub const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

pub const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const Ra8BoardClockRates = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const k_ra8_board_shared_ram_base: usize = 0x22100000;
pub const k_ra8_board_cpu1_sram_base: usize = 0x22190000;
pub const k_ra8_board_cpu1_image_base: usize = 0x020C0000;
pub const k_ra8_board_shared_ram_size_bytes: u32 = 0x90000;
pub const k_ra8_board_cpu1_sram_size_bytes: u32 = 0x10000;
pub const k_ra8_board_cpu1_image_size_bytes: u32 = 0x40000;

pub const Ra8BoardSharedRam = extern struct {
    base: ?*anyopaque = null,
    size_bytes: u32 = 0,
    non_cacheable: bool = false,
};

pub const Ra8BoardCameraMode = u8;
pub const k_ra8_board_camera_mode_vga_uyvy: Ra8BoardCameraMode = 0;
pub const k_ra8_board_camera_mode_vga_jpeg: Ra8BoardCameraMode = 1;
pub const k_ra8_board_camera_mode_count: Ra8BoardCameraMode = 2;

pub const Ra8BoardCameraCeuConfig = extern struct {
    ceu: Ra8CeuConfig = .{},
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

pub const Ra8BoardTouchCfg = extern struct {
    max_points: u8 = 0,
    irq_pin: u8 = 0,
};

pub extern fn ra8_board_get_info(out: ?*Ra8BoardInfo) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_init(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_on(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_off(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_toggle(led: Ra8BoardLedId) callconv(.c) Ra8Err;
pub extern fn ra8_board_led_pin(led: Ra8BoardLedId, out_pin: ?*Ra8PortPin) callconv(.c) Ra8Err;
pub extern fn ra8_board_sw_init(sw: Ra8BoardSwId) callconv(.c) Ra8Err;
pub extern fn ra8_board_sw_read(sw: Ra8BoardSwId, out_pressed: ?*Ra8BoardSwState) callconv(.c) Ra8Err;
pub extern fn ra8_board_sw_attach_irq(sw: Ra8BoardSwId, cb: Ra8BoardSwIrqCb, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_board_sw_pin(sw: Ra8BoardSwId, out_pin: ?*Ra8PortPin) callconv(.c) Ra8Err;
pub extern fn ra8_board_glcdc_init(fmt: Ra8BoardGlcdcFmt) callconv(.c) Ra8Err;
pub extern fn ra8_board_lcd_panel_power_on() callconv(.c) Ra8Err;
pub extern fn ra8_board_backlight_set(on: bool) callconv(.c) Ra8Err;
pub extern fn ra8_board_backlight_init(initial_on: bool) callconv(.c) Ra8Err;
pub extern fn ra8_board_backlight_caps(out_caps: ?*Ra8BoardBacklightCaps) callconv(.c) Ra8Err;
pub extern fn ra8_board_backlight_set_brightness(percent: u8) callconv(.c) Ra8Err;
pub extern fn ra8_board_audio_init(sample_rate_hz: u32, bit_depth: u8, channels: u8) callconv(.c) Ra8Err;
pub extern fn ra8_board_audio_play_sample_block(buf: ?[*]const i16, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_board_arduino_pin_init(pin: Ra8BoardArduinoPin, mode: Ra8BoardArduinoMode) callconv(.c) Ra8Err;
pub extern fn ra8_board_arduino_gpio_write(pin: Ra8BoardArduinoPin, level: Ra8Level) callconv(.c) Ra8Err;
pub extern fn ra8_board_arduino_gpio_read(pin: Ra8BoardArduinoPin, out_level: ?*Ra8Level) callconv(.c) Ra8Err;
pub extern fn ra8_board_sdhi_pins_init() callconv(.c) Ra8Err;
pub extern fn ra8_board_xspi_pins_init() callconv(.c) Ra8Err;
pub extern fn ra8_board_mipi_dsi_init() callconv(.c) Ra8Err;
pub extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) Ra8Err;
pub extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) Ra8Err;
pub extern fn ra8_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) Ra8Err;
pub extern fn ra8_board_uart_console_flush() callconv(.c) Ra8Err;
pub extern fn ra8_board_ethernet_init() callconv(.c) Ra8Err;
pub extern fn ra8_board_clocks_init(out_rates: ?*Ra8BoardClockRates) callconv(.c) Ra8Err;
pub extern fn ra8_board_io_expander_apply_sw4(output_byte: u8) callconv(.c) Ra8Err;
pub extern fn ra8_board_io_expander_set_usbhs_device_mode() callconv(.c) Ra8Err;
pub extern fn ra8_board_usbhs_device_init() callconv(.c) Ra8Err;
pub extern fn ra8_board_usbhs_host_init() callconv(.c) Ra8Err;
pub extern fn ra8_board_usb_port_init(port: Ra8BoardUsbPort, role: Ra8BoardUsbRole) callconv(.c) Ra8Err;
pub extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) Ra8Err;
pub extern fn ra8_board_shared_ram(out: ?*Ra8BoardSharedRam) callconv(.c) Ra8Err;
pub extern fn ra8_board_camera_xclk_start(frequency_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_board_camera_select_parallel() callconv(.c) Ra8Err;
pub extern fn ra8_board_camera_route_parallel_pins() callconv(.c) Ra8Err;
pub extern fn ra8_board_camera_reset() callconv(.c) Ra8Err;
pub extern fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, milliseconds: u32) callconv(.c) void;
pub extern fn ra8_board_camera_i2c_ops(out: ?*Ra8I2cBusOps) callconv(.c) Ra8Err;
pub extern fn ra8_board_camera_get_ceu_config(mode: Ra8BoardCameraMode, frame_bytes_max: u32, out_config: ?*Ra8BoardCameraCeuConfig) callconv(.c) Ra8Err;
pub extern fn ra8_board_touch_open(cfg: ?*const Ra8BoardTouchCfg) callconv(.c) Ra8Err;
pub extern fn ra8_touch_close() callconv(.c) Ra8Err;

// ---- fw_if_clock.h / ra8_board_ek_ra8d2_clock_profile.h --------------------
pub const FwClockModuleKind = u8;
pub const k_fw_clock_module_none: FwClockModuleKind = 0;
pub const k_fw_clock_module_core: FwClockModuleKind = 1;
pub const k_fw_clock_module_uart: FwClockModuleKind = 2;
pub const k_fw_clock_module_spi: FwClockModuleKind = 3;
pub const k_fw_clock_module_i2c: FwClockModuleKind = 4;
pub const k_fw_clock_module_can: FwClockModuleKind = 5;
pub const k_fw_clock_module_timer: FwClockModuleKind = 6;
pub const k_fw_clock_module_pwm: FwClockModuleKind = 7;
pub const k_fw_clock_module_adc: FwClockModuleKind = 8;
pub const k_fw_clock_module_dac: FwClockModuleKind = 9;
pub const k_fw_clock_module_dma: FwClockModuleKind = 10;
pub const k_fw_clock_module_display: FwClockModuleKind = 11;
pub const k_fw_clock_module_camera: FwClockModuleKind = 12;
pub const k_fw_clock_module_usb: FwClockModuleKind = 13;
pub const k_fw_clock_module_ethernet: FwClockModuleKind = 14;
pub const k_fw_clock_module_sdhost: FwClockModuleKind = 15;
pub const k_fw_clock_module_crypto: FwClockModuleKind = 16;
pub const k_fw_clock_module_rtc: FwClockModuleKind = 17;
pub const k_fw_clock_module_watchdog: FwClockModuleKind = 18;
pub const k_fw_clock_module_memory: FwClockModuleKind = 19;
pub const K_FW_CLOCK_MODULE_KIND_COUNT: u32 = 20;

pub const FwClockModule = extern struct {
    kind: FwClockModuleKind = 0,
    index: u8 = 0,
};

pub const FwClockIface = extern struct {
    rate_for: ?*const fn (?*anyopaque, FwClockModule, ?*u32) callconv(.c) Ra8Err = null,
    set_gate: ?*const fn (?*anyopaque, FwClockModule, bool) callconv(.c) Ra8Err = null,
    has_module: ?*const fn (?*anyopaque, FwClockModule, ?*bool) callconv(.c) Ra8Err = null,
};

pub const FwClock = extern struct {
    iface: ?*const FwClockIface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

pub extern fn fw_clock_has_module(clk: ?*const FwClock, module: FwClockModule, out_present: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_board_clock_profile_to_chip(module: FwClockModule, out_chip: ?*FwClockModule) callconv(.c) Ra8Err;
pub extern fn ra8_board_clock_profile_count(kind: FwClockModuleKind) callconv(.c) u8;
pub extern fn ra8_board_clock_profile_bind(clk: ?*FwClock) callconv(.c) Ra8Err;
pub extern fn ra8_board_clock() callconv(.c) *const FwClock;

// ---- fw_if_pwm.h / fw_if_timer.h -------------------------------------------
pub const FwPwmDuty = u32;
pub const FwPwmPolarity = u8;
pub const k_fw_pwm_pol_none: FwPwmPolarity = 0;
pub const k_fw_pwm_pol_active_high: FwPwmPolarity = 1;
pub const k_fw_pwm_pol_active_low: FwPwmPolarity = 2;

pub const FwPwmCh = extern struct {
    index: u8 = 0,
};

pub const FwPwmCaps = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    period_max: u32 = 0,
    has_active_low: bool = false,
};

pub const FwPwmIface = extern struct {
    get_caps: ?*const fn (?*anyopaque, ?*FwPwmCaps) callconv(.c) Ra8Err = null,
    open: ?*const fn (?*anyopaque, FwPwmCh, u32, FwPwmPolarity) callconv(.c) Ra8Err = null,
    close: ?*const fn (?*anyopaque, FwPwmCh) callconv(.c) Ra8Err = null,
    start: ?*const fn (?*anyopaque, FwPwmCh) callconv(.c) Ra8Err = null,
    stop: ?*const fn (?*anyopaque, FwPwmCh) callconv(.c) Ra8Err = null,
    set_period: ?*const fn (?*anyopaque, FwPwmCh, u32) callconv(.c) Ra8Err = null,
    set_duty: ?*const fn (?*anyopaque, FwPwmCh, FwPwmDuty) callconv(.c) Ra8Err = null,
};

pub const FwPwm = extern struct {
    iface: ?*const FwPwmIface = null,
    ctx: ?*anyopaque = null,
    caps: FwPwmCaps = .{},
    bound: bool = false,
};

pub extern fn fw_pwm_get_caps(pwm: ?*const FwPwm, out: ?*FwPwmCaps) callconv(.c) Ra8Err;
pub extern fn fw_pwm_open(pwm: ?*const FwPwm, ch: FwPwmCh, period: u32, pol: FwPwmPolarity) callconv(.c) Ra8Err;
pub extern fn fw_pwm_close(pwm: ?*const FwPwm, ch: FwPwmCh) callconv(.c) Ra8Err;
pub extern fn fw_pwm_start(pwm: ?*const FwPwm, ch: FwPwmCh) callconv(.c) Ra8Err;

pub const FwTimerMode = u8;
pub const k_fw_timer_mode_none: FwTimerMode = 0;
pub const k_fw_timer_mode_free_run: FwTimerMode = 1;
pub const k_fw_timer_mode_one_shot: FwTimerMode = 2;
pub const k_fw_timer_mode_capture: FwTimerMode = 3;

pub const FwTimerCh = extern struct {
    index: u8 = 0,
};

pub const FwTimerCaps = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    counter_max: u32 = 0,
    has_capture: bool = false,
    has_one_shot: bool = false,
};

pub const FwTimerIface = extern struct {
    get_caps: ?*const fn (?*anyopaque, ?*FwTimerCaps) callconv(.c) Ra8Err = null,
    open: ?*const fn (?*anyopaque, FwTimerCh, FwTimerMode, u32) callconv(.c) Ra8Err = null,
    close: ?*const fn (?*anyopaque, FwTimerCh) callconv(.c) Ra8Err = null,
    start: ?*const fn (?*anyopaque, FwTimerCh) callconv(.c) Ra8Err = null,
    stop: ?*const fn (?*anyopaque, FwTimerCh) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, FwTimerCh, ?*u32) callconv(.c) Ra8Err = null,
    set_period: ?*const fn (?*anyopaque, FwTimerCh, u32) callconv(.c) Ra8Err = null,
    capture_read: ?*const fn (?*anyopaque, FwTimerCh, ?*u32) callconv(.c) Ra8Err = null,
    take_wrap: ?*const fn (?*anyopaque, FwTimerCh, ?*bool) callconv(.c) Ra8Err = null,
};

pub const FwTimer = extern struct {
    iface: ?*const FwTimerIface = null,
    ctx: ?*anyopaque = null,
    caps: FwTimerCaps = .{},
    bound: bool = false,
};

pub extern fn fw_timer_get_caps(tmr: ?*const FwTimer, out: ?*FwTimerCaps) callconv(.c) Ra8Err;
pub extern fn fw_timer_open(tmr: ?*const FwTimer, ch: FwTimerCh, mode: FwTimerMode, period: u32) callconv(.c) Ra8Err;
pub extern fn fw_timer_close(tmr: ?*const FwTimer, ch: FwTimerCh) callconv(.c) Ra8Err;
pub extern fn fw_timer_start(tmr: ?*const FwTimer, ch: FwTimerCh) callconv(.c) Ra8Err;

// ---- fw_ov5640.h -----------------------------------------------------------
pub const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const FwOv5640ReadFn = ?*const fn (?*anyopaque, u8, u16, ?[*]u8) callconv(.c) Ra8Err;
pub const FwOv5640WriteFn = ?*const fn (?*anyopaque, u8, u16, u8) callconv(.c) Ra8Err;
pub const FwOv5640DelayFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const FwOv5640Bus = extern struct {
    read_reg: FwOv5640ReadFn = null,
    write_reg: FwOv5640WriteFn = null,
    delay_ms: FwOv5640DelayFn = null,
    ctx: ?*anyopaque = null,
};

pub const FwOv5640 = extern struct {
    bus: FwOv5640Bus = .{},
    address: u8 = 0,
    initialized: bool = false,
};

pub const FwOv5640I2cCtx = extern struct {
    bus: Ra8I2cBusOps = .{},
};

pub extern fn fw_ov5640_bind_i2c(out_dev: ?*FwOv5640, out_ctx: ?*FwOv5640I2cCtx, ops: ?*const Ra8I2cBusOps, delay_ms: FwOv5640DelayFn) callconv(.c) Ra8Err;
pub extern fn fw_ov5640_read_reg(dev: ?*FwOv5640, reg: u16, out_value: ?*u8) callconv(.c) Ra8Err;
pub extern fn fw_ov5640_write_reg(dev: ?*FwOv5640, reg: u16, value: u8) callconv(.c) Ra8Err;

// ---- ra8_pdm.h -------------------------------------------------------------
pub const k_ra8_pdm_ch0: u8 = 0;
pub const k_ra8_pdm_ch1: u8 = 1;
pub const k_ra8_pdm_ch2: u8 = 2;
pub const k_ra8_pdm_hpf_h_count: usize = 2;
pub const k_ra8_pdm_comp_h_count: usize = 11;
pub const k_ra8_pdm_lpf_h1_count: usize = 20;

pub const Ra8PdmChannelCfg = extern struct {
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

pub extern fn ra8_pdm_init() callconv(.c) Ra8Err;
pub extern fn ra8_pdm_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_pdm_configure(ch: u8, cfg: ?*const Ra8PdmChannelCfg) callconv(.c) Ra8Err;

// HAL Peripherals: ADC, ACMPHS, SRAM, BLE, CRC, Dual-Core, I2C, Arena, GFX, JPEG
// ---- ra8_adc.h -------------------------------------------------------------
pub const Ra8AdcTriggerSrc = u8;
pub const k_ra8_adc_trig_src_software: Ra8AdcTriggerSrc = 0;
pub const k_ra8_adc_trig_src_elc: Ra8AdcTriggerSrc = 1;
pub const k_ra8_adc_trig_src_gpt: Ra8AdcTriggerSrc = 2;
pub const k_ra8_adc_trig_src_pin: Ra8AdcTriggerSrc = 3;

pub const Ra8AdcPriority = u8;
pub const k_ra8_adc_priority_low: Ra8AdcPriority = 0;
pub const k_ra8_adc_priority_high: Ra8AdcPriority = 1;

pub const k_ra8_adc_scan_group_max_channels: usize = 8;

pub const Ra8AdcScanGroupCfg = extern struct {
    num_channels: u8 = 0,
    channels: [k_ra8_adc_scan_group_max_channels]u8 = @splat(0),
    trigger: Ra8AdcTriggerSrc = 0,
    priority: Ra8AdcPriority = 0,
};

pub extern fn ra8_adc_init() callconv(.c) Ra8Err;
pub extern fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_adc_configure_scan_group(group: u8, cfg: ?*const Ra8AdcScanGroupCfg) callconv(.c) Ra8Err;

// ---- ra8_acmphs.h ----------------------------------------------------------
pub const Ra8AcmphsEdge = u8;
pub const k_ra8_acmphs_edge_none: Ra8AcmphsEdge = 0;
pub const k_ra8_acmphs_edge_rise: Ra8AcmphsEdge = 1;
pub const k_ra8_acmphs_edge_fall: Ra8AcmphsEdge = 2;
pub const k_ra8_acmphs_edge_both: Ra8AcmphsEdge = 3;

pub const Ra8AcmphsCfg = extern struct {
    ivpsel: u8 = 0,
    ivrefsel: u8 = 0,
    edge: Ra8AcmphsEdge = 0,
    filter_en: bool = false,
    invert_out: bool = false,
};

pub const Ra8AcmphsEventFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_acmphs_init() callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_channel_init(channel: u8, cfg: ?*const Ra8AcmphsCfg) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_channel_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_channel_enable(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_read_output(channel: u8, out: ?*Ra8Level) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_set_inputs(channel: u8, ivpsel: u8, ivrefsel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_get_status(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_clear_status(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_attach_handler(fn_ptr: Ra8AcmphsEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_enter_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_exit_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_acmphs_dispatch(channel: u8) callconv(.c) void;

// ---- ra8_sram.h ------------------------------------------------------------
pub const k_ra8_sram_bank_count: usize = soc.sram.k_ra8_sram_bank_count;

pub const Ra8SramEccMode = u8;
pub const k_ra8_sram_ecc_disabled: Ra8SramEccMode = 0;
pub const k_ra8_sram_ecc_no_check: Ra8SramEccMode = 1;
pub const k_ra8_sram_ecc_with_chk: Ra8SramEccMode = 2;

pub const Ra8SramOnError = u8;
pub const k_ra8_sram_on_error_interrupt: Ra8SramOnError = 0;
pub const k_ra8_sram_on_error_reset: Ra8SramOnError = 1;

pub const Ra8SramEccrgnSize = u8;
pub const k_ra8_sram_region_off: Ra8SramEccrgnSize = 0;
pub const k_ra8_sram_region_128kb: Ra8SramEccrgnSize = 1;
pub const k_ra8_sram_region_256kb: Ra8SramEccrgnSize = 2;
pub const k_ra8_sram_region_384kb: Ra8SramEccrgnSize = 3;
pub const k_ra8_sram_region_512kb: Ra8SramEccrgnSize = 4;

pub const Ra8SramBankCfg = extern struct {
    ecc_mode: Ra8SramEccMode = 0,
    on_error: Ra8SramOnError = 0,
    enable_1bit_latch: bool = false,
    eccrgn: Ra8SramEccrgnSize = 0,
    zero_init: bool = false,
};

pub const Ra8SramSecurityCfg = extern struct {
    bank_ns: [k_ra8_sram_bank_count]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    boundary_offset: [k_ra8_sram_bank_count]u32 = @splat(0),
};

pub const Ra8SramConfig = extern struct {
    banks: [k_ra8_sram_bank_count]Ra8SramBankCfg = @splat(.{}),
    security: Ra8SramSecurityCfg = .{},
    apply_security: bool = false,
};

pub const Ra8SramStatus = extern struct {
    raw_esr: u16 = 0,
    one_bit_mask: u8 = 0,
    two_bit_mask: u8 = 0,
    addr_1bit: [k_ra8_sram_bank_count]usize = @splat(0),
    addr_2bit: [k_ra8_sram_bank_count]usize = @splat(0),
};

pub extern fn ra8_sram_init(cfg: ?*const Ra8SramConfig) callconv(.c) Ra8Err;
pub extern fn ra8_sram_get_status(out: ?*Ra8SramStatus) callconv(.c) Ra8Err;
pub extern fn ra8_sram_clear_status(esr_mask: u16) callconv(.c) Ra8Err;
pub extern fn ra8_sram_self_test(bank: u8, probe_offset: u32, inject_two_bit: bool, out_caught: ?*bool) callconv(.c) Ra8Err;

// ---- ra8_ble.h -------------------------------------------------------------
pub const k_ra8_ble_addr_bytes: usize = 6;
pub const k_ra8_ble_adv_data_max: u16 = 31;

pub const Ra8BleConfig = extern struct {
    use_external_osc: u8 = 0,
    deep_sleep_enable: u8 = 0,
};

pub const Ra8BleTransport = extern struct {
    send: ?*const fn (?*anyopaque, ?[*]const u8, u16) callconv(.c) Ra8Err = null,
    poll: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8BleEventFn = ?*const fn (?*anyopaque, u8, ?[*]const u8, u8) callconv(.c) void;
pub const Ra8BleAclFn = ?*const fn (?*anyopaque, u16, ?[*]const u8, u16) callconv(.c) void;

pub extern fn ra8_ble_open(cfg: ?*const Ra8BleConfig) callconv(.c) Ra8Err;
pub extern fn ra8_ble_close() callconv(.c) Ra8Err;
pub extern fn ra8_ble_bind_transport(transport: ?*const Ra8BleTransport) callconv(.c) Ra8Err;
pub extern fn ra8_ble_unbind_transport() callconv(.c) Ra8Err;
pub extern fn ra8_ble_rx_push(h4_pkt: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_ble_hci_send_command(opcode: u16, params: ?[*]const u8, params_len: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ble_hci_send_acl_data(handle: u16, payload: ?[*]const u8, len: u16) callconv(.c) Ra8Err;
pub extern fn ra8_ble_attach_event_handler(fn_ptr: Ra8BleEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_ble_attach_acl_handler(fn_ptr: Ra8BleAclFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_ble_dispatch() callconv(.c) Ra8Err;
pub extern fn ra8_ble_set_random_address(addr: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_ble_set_advertising_data(data: ?[*]const u8, len: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ble_set_advertising_enable(enable: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ble_scan_start(active: u8, interval: u16, window: u16) callconv(.c) Ra8Err;

// ---- ra8_crc.h -------------------------------------------------------------
pub extern fn ra8_crc_init(poly: soc.crc.ra8_crc_poly_t) callconv(.c) Ra8Err;
pub extern fn ra8_crc_compute(data: ?[*]const u8, len: u32, out_crc: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_crc_reset() callconv(.c) void;
pub extern fn ra8_crc_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_crc_set_poly(poly: soc.crc.ra8_crc_poly_t) callconv(.c) Ra8Err;
pub extern fn ra8_crc_get_status(out_poly: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_crc_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_crc_exit_stop() callconv(.c) Ra8Err;

// ---- ra8_dual_core.h -------------------------------------------------------
pub extern fn ra8_cpu1_release(entry: ?*anyopaque, sp: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_cpu1_halt() callconv(.c) Ra8Err;
pub extern fn ra8_cpu1_is_running() callconv(.c) bool;
pub extern fn ra8_dual_core_test_actcsr_key() callconv(.c) ?*const volatile anyopaque;

// ---- ra8_i2c.h / ra8_i2c_internal.h ----------------------------------------
pub const Ra8I2cSpeed = u32;
pub const k_ra8_i2c_speed_standard: Ra8I2cSpeed = 100000;
pub const k_ra8_i2c_speed_fast: Ra8I2cSpeed = 400000;
pub const k_ra8_i2c_speed_fast_plus: Ra8I2cSpeed = 1000000;

pub const Ra8I2cCfg = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub const Ra8I2cPeripheralSlot = u8;
pub const k_ra8_i2c_peripheral_slot_0: Ra8I2cPeripheralSlot = 0;
pub const k_ra8_i2c_peripheral_slot_1: Ra8I2cPeripheralSlot = 1;
pub const k_ra8_i2c_peripheral_slot_2: Ra8I2cPeripheralSlot = 2;

pub const Ra8I2cPeripheralCfg = extern struct {
    own_addr_7b: u8 = 0,
    slot: Ra8I2cPeripheralSlot = 0,
    general_call: bool = false,
    clock_stretch: bool = false,
    irq_enable: bool = false,
};

pub extern fn ra8_i2c_init(channel: u8, cfg: ?*const Ra8I2cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_write(channel: u8, peripheral_7b: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_init(channel: u8, cfg: ?*const Ra8I2cPeripheralCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn priv_ra8_i2c_internal_target_drain_rx(reg: ?*volatile soc.i2c.r_i2c_regs_t, buf: ?[*]u8, capacity: u32, out_count: ?*u32) callconv(.c) Ra8Err;

// ---- fw_arena.h / fw_gfx.h / fw_jpeg_sw.h ----------------------------------
pub const k_ra8_arena_slot_cap: u32 = 16;

pub const FwArena = extern struct {
    base: ?[*]u8 = null,
    size: u32 = 0,
    used: u32 = 0,
    high_water: u32 = 0,
};

pub const FwArenaSlot = extern struct {
    bytes: u32 = 0,
    @"align": u32 = 0,
    out_ptr: ?*?*anyopaque = null,
};

pub extern fn fw_arena_init(arena: ?*FwArena, base: ?*anyopaque, size: u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_carve(arena: ?*FwArena, bytes: u32, alignment: u32, out_ptr: ?*?*anyopaque) callconv(.c) Ra8Err;
pub extern fn fw_arena_remaining(arena: ?*const FwArena, out_remaining: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_carve_all(arena: ?*FwArena, slots: ?[*]const FwArenaSlot, slot_count: u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_carve_remaining(arena: ?*FwArena, alignment: u32, out_ptr: ?*?*anyopaque, out_bytes: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_high_water(arena: ?*const FwArena, out_high_water: ?*u32) callconv(.c) Ra8Err;
pub extern fn fw_arena_reset(arena: ?*FwArena) callconv(.c) Ra8Err;

pub const FwGfxFormat = u8;
pub const k_ra8_gfx_format_rgb565: FwGfxFormat = 2;
pub const k_ra8_gfx_format_rgb888: FwGfxFormat = 3;
pub const k_ra8_gfx_format_argb8888: FwGfxFormat = 4;

pub extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: FwGfxFormat) callconv(.c) Ra8Err;
pub extern fn fw_gfx_clear(color: u32) callconv(.c) Ra8Err;
pub extern fn fw_gfx_reset_clip() callconv(.c) Ra8Err;
pub extern fn fw_gfx_blit_gray8(src: ?[*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) callconv(.c) Ra8Err;

pub const k_ra8_jpeg_sw_quality_default: u8 = 75;
pub extern fn fw_jpeg_sw_get_dimensions(jpeg_buf: ?[*]const u8, jpeg_len: u32, out_w: ?*u16, out_h: ?*u16) callconv(.c) Ra8Err;
pub extern fn fw_jpeg_sw_decode(jpeg_buf: ?[*]const u8, jpeg_len: u32, out_buf: ?[*]u8, out_buf_len: u32, out_w: ?*u16, out_h: ?*u16) callconv(.c) Ra8Err;

// Camera, CEU, and DRW
pub const FwCameraFormat = u8;
pub const k_ra8_camera_format_rgb888: FwCameraFormat = 0;
pub const k_ra8_camera_format_uyvy422: FwCameraFormat = 1;
pub const k_ra8_camera_format_jpeg: FwCameraFormat = 2;

pub const FwCameraSourceInfo = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: FwCameraFormat = 0,
};

pub const FwCameraCodecJpegSwCfg = extern struct {
    rgb_workspace: ?[*]u8 = null,
    rgb_workspace_capacity: u32 = 0,
    output_width: u16 = 0,
    output_height: u16 = 0,
    quality: u8 = 0,
};

pub const FwCameraCodecJpegSwState = extern struct {
    cfg: FwCameraCodecJpegSwCfg = .{},
};

pub const Ra8CeuCaptureFormat = u8;
pub const k_ra8_ceu_fmt_image_capture: Ra8CeuCaptureFormat = 0;
pub const k_ra8_ceu_fmt_data_synchronous: Ra8CeuCaptureFormat = 1;
pub const k_ra8_ceu_fmt_data_enable: Ra8CeuCaptureFormat = 2;

pub const Ra8CeuCaptureMode = u8;
pub const k_ra8_ceu_capture_single: Ra8CeuCaptureMode = 0;
pub const k_ra8_ceu_capture_continuous: Ra8CeuCaptureMode = 1;

pub const Ra8CeuDataBus = u8;
pub const k_ra8_ceu_bus_8_bit: Ra8CeuDataBus = 0;
pub const k_ra8_ceu_bus_16_bit: Ra8CeuDataBus = 1;

pub const Ra8CeuPolarity = u8;
pub const k_ra8_ceu_pol_high_active: Ra8CeuPolarity = 0;
pub const k_ra8_ceu_pol_low_active: Ra8CeuPolarity = 1;

pub const Ra8CeuEdge = u8;
pub const k_ra8_ceu_edge_rising: Ra8CeuEdge = 0;
pub const k_ra8_ceu_edge_falling: Ra8CeuEdge = 1;

pub const Ra8CeuInputOrder = u8;
pub const k_ra8_ceu_input_cb0_y0_cr0_y1: Ra8CeuInputOrder = 0;
pub const k_ra8_ceu_input_cr0_y0_cb0_y1: Ra8CeuInputOrder = 1;
pub const k_ra8_ceu_input_y0_cb0_y1_cr0: Ra8CeuInputOrder = 2;
pub const k_ra8_ceu_input_y0_cr0_y1_cb0: Ra8CeuInputOrder = 3;

pub const Ra8CeuOutputFormat = u8;
pub const k_ra8_ceu_output_ycbcr_420: Ra8CeuOutputFormat = 0;
pub const k_ra8_ceu_output_ycbcr_422: Ra8CeuOutputFormat = 1;

pub const Ra8CeuBurstMode = u8;
pub const k_ra8_ceu_burst_32: Ra8CeuBurstMode = 0;
pub const k_ra8_ceu_burst_64: Ra8CeuBurstMode = 1;
pub const k_ra8_ceu_burst_128: Ra8CeuBurstMode = 2;
pub const k_ra8_ceu_burst_256: Ra8CeuBurstMode = 3;

pub const Ra8CeuFieldSelect = u8;
pub const k_ra8_ceu_field_immediate: Ra8CeuFieldSelect = 0;
pub const k_ra8_ceu_field_top: Ra8CeuFieldSelect = 1;
pub const k_ra8_ceu_field_bottom: Ra8CeuFieldSelect = 2;

pub const Ra8CeuPlane = u8;
pub const k_ra8_ceu_plane_a: Ra8CeuPlane = 0;
pub const k_ra8_ceu_plane_b: Ra8CeuPlane = 1;

pub const Ra8CeuByteSwap = extern struct {
    swap_8_bit: bool = false,
    swap_16_bit: bool = false,
    swap_32_bit: bool = false,
};

pub const Ra8CeuEdgeInfo = extern struct {
    data: Ra8CeuEdge = 0,
    hsync: Ra8CeuEdge = 0,
    vsync: Ra8CeuEdge = 0,
    field: Ra8CeuEdge = 0,
};

pub const Ra8CeuScale = extern struct {
    h_mantissa: u16 = 0,
    h_fraction: u16 = 0,
    v_mantissa: u16 = 0,
    v_fraction: u16 = 0,
    h_output_clip: u16 = 0,
    v_output_clip: u16 = 0,
};

pub const Ra8CeuConfig = extern struct {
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
    capture_format: Ra8CeuCaptureFormat = 0,
    capture_mode: Ra8CeuCaptureMode = 0,
    data_bus: Ra8CeuDataBus = 0,
    hsync_polarity: Ra8CeuPolarity = 0,
    vsync_polarity: Ra8CeuPolarity = 0,
    field_polarity: Ra8CeuPolarity = 0,
    input_order: Ra8CeuInputOrder = 0,
    output_format: Ra8CeuOutputFormat = 0,
    burst_mode: Ra8CeuBurstMode = 0,
    first_field: Ra8CeuFieldSelect = 0,
    edge: Ra8CeuEdgeInfo = .{},
    byte_swap: Ra8CeuByteSwap = .{},
    scale: Ra8CeuScale = .{},
    interlace: bool = false,
    one_field_only: bool = false,
    bundle_write: bool = false,
    low_pass_filter: bool = false,
    image_area_size: u32 = 0,
};

pub const Ra8CeuStatus = extern struct {
    events: u32 = 0,
    data_size: u32 = 0,
    capturing: bool = false,
    reset_in_flight: bool = false,
    active_plane: Ra8CeuPlane = 0,
    top_field: bool = false,
};

pub const Ra8CeuBuffers = extern struct {
    y_top: ?[*]u8 = null,
    c_top: ?[*]u8 = null,
    y_bottom: ?[*]u8 = null,
    c_bottom: ?[*]u8 = null,
    y_top_2: ?[*]u8 = null,
    c_top_2: ?[*]u8 = null,
    y_bottom_2: ?[*]u8 = null,
    c_bottom_2: ?[*]u8 = null,
    bundle_size_bytes: u32 = 0,
};

pub const Ra8CeuEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const FwCameraSourceCeuCfg = extern struct {
    ceu: Ra8CeuConfig = .{},
    output: FwCameraSourceInfo = .{},
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
};

pub const FwCameraSourceCeuState = extern struct {
    info: FwCameraSourceInfo = .{},
    capture_format: Ra8CeuCaptureFormat = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    last_events: u32 = 0,
    initialized: bool = false,
};

pub extern fn fw_camera_source_ceu_get_last_events(state: ?*const FwCameraSourceCeuState, out_events: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_init(cfg: ?*const Ra8CeuConfig) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_ceu_reset() callconv(.c) Ra8Err;
pub extern fn ra8_ceu_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_status_snapshot(out: ?*Ra8CeuStatus) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_data_size_get(out_bytes: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_interrupts_set(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_attach_handler(fn_ptr: Ra8CeuEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_dispatch() callconv(.c) void;
pub extern fn ra8_ceu_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_ceu_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_ceu_capture_arm(buffer: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_capture_start_ex(bufs: ?*const Ra8CeuBuffers) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_capture_disarm() callconv(.c) Ra8Err;
pub extern fn ra8_ceu_plane_b_program(bufs: ?*const Ra8CeuBuffers) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_plane_swap_force() callconv(.c) Ra8Err;
pub extern fn ra8_ceu_firewall_set(enable: bool, upper_bound: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_byte_swap_set(swap: ?*const Ra8CeuByteSwap) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_bundle_size_set(size_bytes: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_low_pass_set(enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_capture_mode_set(mode: Ra8CeuCaptureMode) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_frame_drop_set(count: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_dma_pump(channel: u8, src: ?[*]const u8, dst: ?[*]u8, bytes: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_set_dma_buffer(buf: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_capture_start(num_frames: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ceu_capture_stop() callconv(.c) Ra8Err;

// ---- ra8_drw.h -------------------------------------------------------------
pub const Ra8DrwConfig = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: soc.drw.ra8_drw_writeformat_t = 0,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

pub const Ra8DrwRect = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const Ra8DrwBlend = extern struct {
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

pub const Ra8DrwTexture = extern struct {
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

pub const Ra8DrwLine = extern struct {
    x0: i16 = 0,
    y0: i16 = 0,
    x1: i16 = 0,
    y1: i16 = 0,
    width_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const Ra8DrwTriangle = extern struct {
    x0: i16 = 0,
    y0: i16 = 0,
    x1: i16 = 0,
    y1: i16 = 0,
    x2: i16 = 0,
    y2: i16 = 0,
    color_argb8888: u32 = 0,
};

pub const Ra8DrwGradient = extern struct {
    color1_argb8888: u32 = 0,
    color2_argb8888: u32 = 0,
};

pub const Ra8DrwEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub extern fn ra8_drw_init(cfg: ?*const Ra8DrwConfig) callconv(.c) Ra8Err;
pub extern fn ra8_drw_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_drw_get_status(out_mask: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_drw_get_hwrevision(out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_drw_clear_status(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_drw_set_irq_enables(enable_mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_drw_attach_handler(fn_ptr: Ra8DrwEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_drw_dispatch() callconv(.c) void;
pub extern fn ra8_drw_wait_idle(poll_budget: u32) callconv(.c) Ra8Err;
pub extern fn ra8_drw_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_drw_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_drw_reset() callconv(.c) Ra8Err;
pub extern fn ra8_drw_cache_flush(flush_fb: bool, flush_texture: bool) callconv(.c) Ra8Err;
pub extern fn ra8_drw_set_gradient(grad: ?*const Ra8DrwGradient) callconv(.c) Ra8Err;
pub extern fn ra8_drw_set_pattern(pattern_byte: u8) callconv(.c) Ra8Err;
pub extern fn ra8_drw_set_pattern_enable(enable: bool, source_from_l5: bool) callconv(.c) Ra8Err;
pub extern fn ra8_drw_set_blend(blend: ?*const Ra8DrwBlend) callconv(.c) Ra8Err;
pub extern fn ra8_drw_set_color_key(key_rgb: u32, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_drw_set_texture(tex: ?*const Ra8DrwTexture) callconv(.c) Ra8Err;
pub extern fn ra8_drw_clear_texture() callconv(.c) Ra8Err;
pub extern fn ra8_drw_load_clut(start_index: u8, entries: ?[*]const u32, count: u32) callconv(.c) Ra8Err;
pub extern fn ra8_drw_fill_rect(rect: ?*const Ra8DrwRect) callconv(.c) Ra8Err;
pub extern fn ra8_drw_blit_textured_subrect(rect: ?*const Ra8DrwRect, src_x: u16, src_y: u16) callconv(.c) Ra8Err;
pub extern fn ra8_drw_blit_textured_rect(rect: ?*const Ra8DrwRect) callconv(.c) Ra8Err;
pub extern fn ra8_drw_draw_line(line: ?*const Ra8DrwLine) callconv(.c) Ra8Err;
pub extern fn ra8_drw_draw_triangle(tri: ?*const Ra8DrwTriangle) callconv(.c) Ra8Err;
pub extern fn ra8_drw_run_dlist(dlist_addr: ?[*]const u32) callconv(.c) Ra8Err;
pub extern fn ra8_drw_perf_arm(event_ctr1: soc.drw.ra8_drw_perftrigger_t, event_ctr2: soc.drw.ra8_drw_perftrigger_t) callconv(.c) Ra8Err;
pub extern fn ra8_drw_perf_read(id: soc.drw.ra8_drw_perfcounter_id_t, out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_drw_perf_reset(id: soc.drw.ra8_drw_perfcounter_id_t) callconv(.c) Ra8Err;

// DFU, Decompression Limits, Comic, EPUB, and Miniz
// ---- ra8_dfu.h -------------------------------------------------------------
pub const k_ra8_dfu_slot_a_base: u32 = 0x02020000;
pub const k_ra8_dfu_slot_b_base: u32 = 0x0208F000;
pub const k_ra8_dfu_page_size: u32 = 0x00000020;
pub const k_ra8_dfu_img_max: u32 = 0x0006EFE0;
pub const k_ra8_dfu_hdr_offset: u32 = 0x0006EFE0;
pub const k_ra8_dfu_hdr_magic: u32 = 0x52413844;
pub const k_ra8_dfu_run_base: u32 = 0x22020000;

pub const Ra8DfuSlot = u8;
pub const k_ra8_dfu_slot_a: Ra8DfuSlot = 0;
pub const k_ra8_dfu_slot_b: Ra8DfuSlot = 1;
pub const k_ra8_dfu_slot_none: Ra8DfuSlot = 2;

pub const k_ra8_dfu_boot_state_crc_span: u32 = 28;
pub const k_ra8_dfu_boot_state_default_tries: u32 = 3;

pub const Ra8DfuBootState = extern struct {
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

pub const Ra8DfuAction = u8;
pub const k_ra8_dfu_action_dfu: Ra8DfuAction = 0;
pub const k_ra8_dfu_action_jump_a: Ra8DfuAction = 1;
pub const k_ra8_dfu_action_jump_b: Ra8DfuAction = 2;

pub const Ra8DfuImgHdr = extern struct {
    magic: u32 = 0,
    seq: u32 = 0,
    img_len: u32 = 0,
    img_crc32: u32 = 0,
    entry: u32 = 0,
    rsv0: u32 = 0,
    rsv1: u32 = 0,
    rsv2: u32 = 0,
};

pub const Ra8DfuBootPlan = extern struct {
    action: Ra8DfuAction = 0,
    is_trial: bool = false,
    next_tries: u8 = 0,
    dfu_target: Ra8DfuSlot = 0,
};

pub const Ra8DfuBundleCrypto = extern struct {
    sha256_init: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
    sha256_update: ?*const fn (?*anyopaque, ?[*]const u8, u32) callconv(.c) Ra8Err = null,
    sha256_final: ?*const fn (?*anyopaque, ?[*]u8) callconv(.c) Ra8Err = null,
    ecdsa_verify: ?*const fn (?*anyopaque, u32, ?[*]const u8, ?[*]const u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8DfuBundleRollback = extern struct {
    read_floor: ?*const fn (?*anyopaque, ?*u32) callconv(.c) Ra8Err = null,
    commit_floor: ?*const fn (?*anyopaque, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_dfu_crc32 = ra8_dfu.abi.ra8_dfu_crc32;
pub fn ra8_dfu_hdr_valid(hdr: ?*const Ra8DfuImgHdr, computed_crc: u32) bool {
    return ra8_dfu.abi.ra8_dfu_hdr_valid(@ptrCast(@alignCast(hdr)), computed_crc);
}
pub const ra8_dfu_run_target_valid = ra8_dfu.abi.ra8_dfu_run_target_valid;
pub const ra8_dfu_launch_unverified = ra8_dfu.abi.ra8_dfu_launch_unverified;
pub fn ra8_dfu_select_slot(a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32) Ra8DfuSlot {
    return ra8_dfu.abi.ra8_dfu_select_slot(a_valid, a_seq, b_valid, b_seq);
}
pub fn ra8_dfu_boot_decide(dfu_trigger: bool, a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32) Ra8DfuAction {
    return ra8_dfu.abi.ra8_dfu_boot_decide(dfu_trigger, a_valid, a_seq, b_valid, b_seq);
}
pub fn ra8_dfu_boot_decide_trial(dfu_trigger: bool, a_valid: bool, a_seq: u32, b_valid: bool, b_seq: u32, state: ?*const Ra8DfuBootState, out_plan: ?*Ra8DfuBootPlan) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_decide_trial(dfu_trigger, a_valid, a_seq, b_valid, b_seq, @ptrCast(@alignCast(state)), @ptrCast(@alignCast(out_plan)));
}
pub const ra8_dfu_slot_base = ra8_dfu.abi.ra8_dfu_slot_base;
pub const ra8_dfu_other_slot = ra8_dfu.abi.ra8_dfu_other_slot;
pub fn ra8_dfu_read_header(slot: Ra8DfuSlot, out_hdr: ?*Ra8DfuImgHdr) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_read_header(@fromBackingInt(slot), @ptrCast(@alignCast(out_hdr)));
}
pub fn ra8_dfu_slot_valid(slot: Ra8DfuSlot) bool {
    return ra8_dfu.abi.ra8_dfu_slot_valid(@fromBackingInt(slot));
}
pub const ra8_dfu_slot_seq = ra8_dfu.abi.ra8_dfu_slot_seq;
pub const ra8_dfu_program_prepare = ra8_dfu.abi.ra8_dfu_program_prepare;
pub const ra8_dfu_program_image = ra8_dfu.abi.ra8_dfu_program_image;
pub const ra8_dfu_program_commit = ra8_dfu.abi.ra8_dfu_program_commit;
pub fn ra8_dfu_program_verify(slot: Ra8DfuSlot) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_program_verify(@fromBackingInt(slot));
}
pub fn ra8_dfu_boot_state_valid(state: ?*const Ra8DfuBootState) bool {
    return ra8_dfu.abi.ra8_dfu_boot_state_valid(@ptrCast(@alignCast(state)));
}
pub fn ra8_dfu_boot_state_prepare(trial_slot: Ra8DfuSlot, tries_left: u8, confirmed: bool, slot_seq: u32, write_seq: u32, out_state: ?*Ra8DfuBootState) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_state_prepare(trial_slot, tries_left, confirmed, slot_seq, write_seq, @ptrCast(@alignCast(out_state)));
}
pub fn ra8_dfu_boot_state_pick(copy0: ?*const Ra8DfuBootState, copy1: ?*const Ra8DfuBootState, out_state: ?*Ra8DfuBootState, out_copy_idx: ?*u8) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_state_pick(@ptrCast(@alignCast(copy0)), @ptrCast(@alignCast(copy1)), @ptrCast(@alignCast(out_state)), out_copy_idx);
}
pub fn ra8_dfu_boot_state_read(out_state: ?*Ra8DfuBootState) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_state_read(@ptrCast(@alignCast(out_state)));
}
pub fn ra8_dfu_boot_state_write(trial_slot: Ra8DfuSlot, tries_left: u8, confirmed: bool, slot_seq: u32) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_boot_state_write(trial_slot, tries_left, confirmed, slot_seq);
}
pub const ra8_dfu_boot_state_erase_all = ra8_dfu.abi.ra8_dfu_boot_state_erase_all;
pub const ra8_dfu_confirm = ra8_dfu.abi.ra8_dfu_confirm;
pub fn ra8_dfu_set_bundle_hooks(crypto: ?*const Ra8DfuBundleCrypto, pubkey_handle: u32, rollback: ?*const Ra8DfuBundleRollback) Ra8Err {
    return ra8_dfu.abi.ra8_dfu_set_bundle_hooks(@ptrCast(@alignCast(crypto)), pubkey_handle, @ptrCast(@alignCast(rollback)));
}
pub fn priv_dfu_boot_state_corrupt_copy(copy_idx: u8, raw32: [*]const u8) Ra8Err {
    return ra8_dfu.abi.priv_dfu_boot_state_corrupt_copy(copy_idx, @ptrCast(raw32));
}
pub const priv_dfu_boot_state_reset_store = ra8_dfu.abi.priv_dfu_boot_state_reset_store;

// ---- ra8_decomp_limits.h ---------------------------------------------------
pub const k_ra8_decomp_def_output_bytes: u64 = 64 * 1024 * 1024;
pub const k_ra8_decomp_def_max_ratio: u64 = 1024;
pub const k_ra8_decomp_def_ratio_grace: u64 = 64 * 1024;
pub const k_ra8_decomp_def_max_entries: u64 = 4096;
pub const k_ra8_decomp_def_max_iters: u64 = 1048576;
pub const k_ra8_decomp_def_max_depth: u64 = 2;

pub const Ra8DecompLimits = extern struct {
    max_output_bytes: u64 = 0,
    max_ratio: u32 = 0,
    ratio_grace_bytes: u32 = 0,
    max_entries: u32 = 0,
    max_iterations: u32 = 0,
    max_depth: u8 = 0,
};

pub const Ra8DecompBudget = extern struct {
    limits: Ra8DecompLimits = .{},
    out_bytes: u64 = 0,
    in_bytes: u64 = 0,
    entries: u32 = 0,
    iters: u32 = 0,
    depth: u8 = 0,
};

pub const ra8_decomp_read_fn = ?*const fn (?*anyopaque, u64, ?*anyopaque, usize) callconv(.c) usize;

pub extern fn ra8_decomp_limits_default() callconv(.c) Ra8DecompLimits;
pub extern fn ra8_decomp_budget_init(b: ?*Ra8DecompBudget, limits: ?*const Ra8DecompLimits) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_charge_output(b: ?*Ra8DecompBudget, in_total: u64, out_delta: u64) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_charge_entry(b: ?*Ra8DecompBudget) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_charge_iter(b: ?*Ra8DecompBudget) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_enter(b: ?*Ra8DecompBudget) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_budget_leave(b: ?*Ra8DecompBudget) callconv(.c) void;
pub extern fn ra8_decomp_check_declared(limits: ?*const Ra8DecompLimits, comp_size: u64, out_size: u64) callconv(.c) Ra8Err;
pub extern fn ra8_decomp_zip_entry_preflight(read_fn: ra8_decomp_read_fn, ctx: ?*anyopaque, archive_size: u64) callconv(.c) Ra8Err;

// ---- miniz.h --------------------------------------------------------------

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

pub extern fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void;
pub extern fn fw_zip_reader_init_mem(pZip: ?*mz_zip_archive, pMem: ?*const anyopaque, size: usize, flags: u32) callconv(.c) mz_bool;
pub extern fn fw_zip_reader_end(pZip: ?*mz_zip_archive) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_init_heap(pZip: ?*mz_zip_archive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_add_mem(pZip: ?*mz_zip_archive, pArchive_name: ?[*:0]const u8, pBuf: ?*const anyopaque, buf_size: usize, level_and_flags: mz_uint) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_finalize_heap_archive(pZip: ?*mz_zip_archive, ppBuf: ?*?*anyopaque, pSize: ?*usize) callconv(.c) mz_bool;
pub extern fn fw_zip_writer_end(pZip: ?*mz_zip_archive) callconv(.c) mz_bool;

// ABI layout assertions
comptime {
    std.debug.assert(@sizeOf(Ra8DfuBootState) == 32);
    std.debug.assert(@sizeOf(Ra8DfuImgHdr) == 32);
    std.debug.assert(@sizeOf(Ra8DfuBootPlan) == 4);
    std.debug.assert(@sizeOf(struct_stat) == 144);
}

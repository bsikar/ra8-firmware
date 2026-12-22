// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig C-ABI compatibility surface for `tests/storage/tests/*.zig`,
//! replacing per-suite `translate_c` header translation without altering test behavior.

const std = @import("std");
const common = @import("host_common_api");
const soc = @import("soc_ra8");

// ---- libc & C runtime helpers ----------------------------------------------
pub const FILE = opaque {};
pub const malloc = std.c.malloc;
pub const calloc = std.c.calloc;
pub const free = std.c.free;
pub extern "c" fn getenv(name: [*:0]const u8) callconv(.c) ?[*:0]const u8;
pub extern "c" fn fopen(path: [*c]const u8, mode: [*c]const u8) callconv(.c) ?*FILE;
pub extern "c" fn fwrite(ptr: ?*const anyopaque, size: usize, nmemb: usize, stream: ?*FILE) callconv(.c) usize;
pub extern "c" fn fclose(stream: ?*FILE) callconv(.c) c_int;

pub const max_align_t = extern struct {
    ll: c_longlong = 0,
    ld: c_longdouble = 0,
};

// ---- Shared host_common_api re-exports ----------------------------------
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

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_limits_t = common.ra8_fake_mmio_limits_t;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const ra8_fake_xspi_flash_vals_t = common.ra8_fake_xspi_flash_vals_t;
pub const k_ra8_fake_xspi_flash_bytes = common.k_ra8_fake_xspi_flash_bytes;
pub const k_ra8_fake_xspi_flash_jedec_id = common.k_ra8_fake_xspi_flash_jedec_id;
pub const k_ra8_fake_xspi_flash_status_idle = common.k_ra8_fake_xspi_flash_status_idle;
pub const k_ra8_fake_xspi_flash_busy_forever = common.k_ra8_fake_xspi_flash_busy_forever;
pub const ra8_fake_xspi_flash_install = common.ra8_fake_xspi_flash_install;
pub const ra8_fake_xspi_flash_set_busy_polls = common.ra8_fake_xspi_flash_set_busy_polls;

pub const ra8_mstp_t = common.ra8_mstp_t;
pub const ra8_mstp = common.ra8_mstp;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;
pub const k_ra8_mstp_sram0 = common.k_ra8_mstp_sram0;
pub const k_ra8_mstp_sram1 = common.k_ra8_mstp_sram1;
pub const k_ra8_mstp_sram2 = common.k_ra8_mstp_sram2;
pub const k_ra8_mstp_sram3 = common.k_ra8_mstp_sram3;
pub const k_ra8_mstp_ospi0 = common.k_ra8_mstp_ospi0;
pub const k_ra8_mstp_ospi1 = common.k_ra8_mstp_ospi1;
pub const k_ra8_mstp_sdhi0 = common.k_ra8_mstp_sdhi0;
pub const k_ra8_mstp_sdhi1 = common.k_ra8_mstp_sdhi1;
pub const k_ra8_mstp_usbfs = common.k_ra8_mstp_usbfs;
pub const k_ra8_mstp_usbhs = common.k_ra8_mstp_usbhs;

// Exact C ABI from libs/fw_core/inc/ra8_log.h (per-byte sink: (void* ctx, uint8_t byte)).
pub const ra8_log_byte_sink_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(sink: ra8_log_byte_sink_fn_t, ctx: ?*anyopaque) callconv(.c) void;

// ---- SoC registers, constants, and inline accessors (`soc_ra8`) ------------
pub const ra8_port_t = soc.common.ra8_port_t;
pub const ra8_pin_t = soc.common.ra8_pin_t;
pub const ra8_port_pin_t = soc.common.ra8_port_pin_t;
pub const k_ra8_port_10 = soc.common.k_ra8_port_10;
pub const k_ra8_pin_3 = soc.common.k_ra8_pin_3;
pub const k_ra8_pin_none = soc.common.k_ra8_pin_none;

pub inline fn RA8_PIN(port: anytype, pin: anytype) ra8_port_pin_t {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}

pub const ra8_psel_t = u8;
pub const k_ra8_psel_bus: ra8_psel_t = 0x0B;

pub extern fn ra8_pfs_route_peripheral(pin: ra8_port_pin_t, psel: ra8_psel_t, owner: [*c]const u8) callconv(.c) ra8_err_t;

// Flash / MRAM
pub const k_ra8_flash_code_start = soc.flash.k_ra8_flash_code_start;
pub const k_ra8_flash_extra_start = soc.flash.k_ra8_flash_extra_start;
pub const k_ra8_mram_off_mrcps = soc.flash.k_ra8_mram_off_mrcps;
pub const k_ra8_mrcps_mask_abufemp = soc.flash.k_ra8_mrcps_mask_abufemp;
pub const k_ra8_mrcps_mask_prgbsyc = soc.flash.k_ra8_mrcps_mask_prgbsyc;
pub const ra8_mram_reg8 = soc.flash.ra8_mram_reg8;

// OSPI / xSPI
pub const ra8_xspi_lio_mode_t = soc.ospi.ra8_xspi_lio_mode_t;
pub const k_ra8_xspi_lio_1s1s1s = soc.ospi.k_ra8_xspi_lio_1s1s1s;
pub inline fn ra8_xspi(instance: u8) [*c]volatile soc.ospi.r_xspi_regs_t {
    return @ptrCast(soc.ospi.ra8_xspi(instance));
}

// SCI
pub const k_ra8_sci_csr_bit_rdrf = soc.sci.k_ra8_sci_csr_bit_rdrf;
pub const k_ra8_sci_csr_bit_tdre = soc.sci.k_ra8_sci_csr_bit_tdre;
pub inline fn ra8_sci(channel: u8) [*c]volatile soc.sci.r_sci_regs_t {
    return @ptrCast(soc.sci.ra8_sci(channel));
}

// SDHI
pub const r_sdhi_regs_t = soc.sdhi.r_sdhi_regs_t;
pub const k_ra8_sdhi_option_bus_1bit = soc.sdhi.k_ra8_sdhi_option_bus_1bit;
pub const k_ra8_sdhi_option_bus_4bit = soc.sdhi.k_ra8_sdhi_option_bus_4bit;
pub const k_ra8_sdhi_r1_app_cmd_mask = soc.sdhi.k_ra8_sdhi_r1_app_cmd_mask;
pub inline fn ra8_sdhi(instance: u8) [*c]volatile soc.sdhi.r_sdhi_regs_t {
    return @ptrCast(soc.sdhi.ra8_sdhi(instance));
}

// SDRAMC
pub const ra8_sdramc = soc.sdramc.ra8_sdramc;
pub const ra8_sdramc_sdckocr = soc.sdramc.ra8_sdramc_sdckocr;

// System
pub const k_ra8_prcr_lock_all = soc.system.k_ra8_prcr_lock_all;
pub const ra8_sys_prcr = soc.system.ra8_sys_prcr;

// SRAM regs
pub const k_ra8_sram_bank_count = soc.sram.k_ra8_sram_bank_count;
pub const k_ra8_sram_bank012_size = soc.sram.k_ra8_sram_bank012_size;
pub const k_ra8_sram_bank3_size = soc.sram.k_ra8_sram_bank3_size;
pub const k_ra8_sram_bank1_data_off = soc.sram.k_ra8_sram_bank1_data_off;
pub const k_ra8_sram_data_base_addr = soc.sram.k_ra8_sram_data_base_addr;
pub const k_ra8_sram_ecc_bank012_sz = soc.sram.k_ra8_sram_ecc_bank012_sz;
pub const k_ra8_sram_ecc_bank1_off = soc.sram.k_ra8_sram_ecc_bank1_off;
pub const k_ra8_sram_ecc_bank3_sz = soc.sram.k_ra8_sram_ecc_bank3_sz;
pub const k_ra8_sram_ecc_word_shift = soc.sram.k_ra8_sram_ecc_word_shift;
pub const k_ra8_sram_cr_mask_e1stsen = soc.sram.k_ra8_sram_cr_mask_e1stsen;
pub const k_ra8_sram_cr_mask_oad = soc.sram.k_ra8_sram_cr_mask_oad;
pub const k_ra8_sram_cr_self_test_phase_verify = soc.sram.k_ra8_sram_cr_self_test_phase_verify;
pub const k_ra8_sram_ear_slot_1bit = soc.sram.k_ra8_sram_ear_slot_1bit;
pub const k_ra8_sram_ear_slot_2bit = soc.sram.k_ra8_sram_ear_slot_2bit;
pub const k_ra8_sram_eccmod_with_chk = soc.sram.k_ra8_sram_eccmod_with_chk;
pub const k_ra8_sram_eccrgn_256kb = soc.sram.k_ra8_sram_eccrgn_256kb;
pub const k_ra8_sram_eccrgn_384kb = soc.sram.k_ra8_sram_eccrgn_384kb;
pub const k_ra8_sram_eccrgn_512kb = soc.sram.k_ra8_sram_eccrgn_512kb;
pub const k_ra8_sram_err_bank0_1bit = soc.sram.k_ra8_sram_err_bank0_1bit;
pub const k_ra8_sram_err_bank1_1bit = soc.sram.k_ra8_sram_err_bank1_1bit;
pub const k_ra8_sram_err_bank1_2bit = soc.sram.k_ra8_sram_err_bank1_2bit;
pub const k_ra8_sram_err_bank2_2bit = soc.sram.k_ra8_sram_err_bank2_2bit;
pub const k_ra8_sram_err_bank3_1bit = soc.sram.k_ra8_sram_err_bank3_1bit;
pub const k_ra8_sram_err_bank3_2bit = soc.sram.k_ra8_sram_err_bank3_2bit;
pub const k_ra8_sram_esar_bit_esa = soc.sram.k_ra8_sram_esar_bit_esa;
pub const k_ra8_sram_prcr_lock = soc.sram.k_ra8_sram_prcr_lock;
pub const k_ra8_sram_sar_bit_sa0 = soc.sram.k_ra8_sram_sar_bit_sa0;
pub const k_ra8_sram_sar_bit_sa1 = soc.sram.k_ra8_sram_sar_bit_sa1;
pub const k_ra8_sram_sar_bit_wtsa = soc.sram.k_ra8_sram_sar_bit_wtsa;
pub const k_ra8_sram_wtsc_wten = soc.sram.k_ra8_sram_wtsc_wten;
pub const ra8_sram_regs = soc.sram.ra8_sram_regs;
pub const ra8_sram_cpscu_regs = soc.sram.ra8_sram_cpscu_regs;
pub const ra8_sram_cr_ptr = soc.sram.ra8_sram_cr_ptr;
pub const ra8_sram_eccrgn_ptr = soc.sram.ra8_sram_eccrgn_ptr;
pub inline fn ra8_sram_bank_data_ptr(bank: u8) [*c]volatile u64 {
    return @ptrCast(soc.sram.ra8_sram_bank_data_ptr(bank));
}
pub const ra8_sram_bank_size_bytes = soc.sram.ra8_sram_bank_size_bytes;

// ---- fw_fs public API (`fw_fs.h`, `ra8_fs_types.h`, `ra8_fs_seams.h`, `ra8_fs_meta.h`, `ra8_fs_check.h`) ----
pub const ra8_fs_limits_t = u8;
pub const k_ra8_fs_max_files: ra8_fs_limits_t = 4;
pub const k_ra8_fs_max_mounts: ra8_fs_limits_t = 2;
pub const k_ra8_fs_short_name_len: ra8_fs_limits_t = 12;

pub const ra8_fs_byte_sizes_t = u16;
pub const k_ra8_fs_sector_min: ra8_fs_byte_sizes_t = 512;
pub const k_ra8_fs_sector_max: ra8_fs_byte_sizes_t = 4096;
pub const k_ra8_fs_dir_entry_bytes: ra8_fs_byte_sizes_t = 32;
pub const k_ra8_fs_dir_name_cap: ra8_fs_byte_sizes_t = 742;
pub const k_ra8_fs_dir_state_bytes: ra8_fs_byte_sizes_t = 640;

pub const ra8_fs_fat_limit_t = u32;
pub const k_ra8_fs_fat_max_file_bytes: ra8_fs_fat_limit_t = 0xFFFF_FFFF;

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
pub const k_ra8_fs_attr_lfn: ra8_fs_attr_t = 0x0F;

pub const ra8_fs_type_t = u8;
pub const k_ra8_fs_type_unknown: ra8_fs_type_t = 0;
pub const k_ra8_fs_type_fat12: ra8_fs_type_t = 12;
pub const k_ra8_fs_type_fat16: ra8_fs_type_t = 16;
pub const k_ra8_fs_type_fat32: ra8_fs_type_t = 32;
pub const k_ra8_fs_type_exfat: ra8_fs_type_t = 64;

pub const ra8_fs_partition_sel_t = u8;
pub const k_ra8_fs_partition_auto: ra8_fs_partition_sel_t = 0xFF;

pub const ra8_fs_label_limit_t = u8;
pub const k_ra8_fs_label_cap: ra8_fs_label_limit_t = 12;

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

pub const ra8_fs_dirent_t = extern struct {
    name: [k_ra8_fs_dir_name_cap]u8 = @splat(0),
    size_bytes: u64 = 0,
    attr: u8 = 0,
};

pub const ra8_fs_dir_t = extern struct {
    state: [k_ra8_fs_dir_state_bytes]u8 align(@alignOf(u64)) = @splat(0),
    is_open: bool = false,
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

pub const ra8_fs_lock_t = extern struct {
    acquire: ?*const fn (?*anyopaque) callconv(.c) void = null,
    release: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_fs_clock_t = extern struct {
    now: ?*const fn (?*anyopaque, [*c]ra8_fs_datetime_t) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_fs_space_t = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
    bytes_per_cluster: u32 = 0,
    total_clusters: u32 = 0,
    free_clusters: u32 = 0,
    used_clusters: u32 = 0,
};

pub const ra8_fs_check_const_t = u32;
pub const k_ra8_fs_check_unknown: ra8_fs_check_const_t = 0xFFFF_FFFF;

pub const ra8_fs_check_fault_kind_t = u8;
pub const k_ra8_fs_check_fault_none: ra8_fs_check_fault_kind_t = 0;
pub const k_ra8_fs_check_fault_bad_fat_value: ra8_fs_check_fault_kind_t = 1;
pub const k_ra8_fs_check_fault_crosslink: ra8_fs_check_fault_kind_t = 2;
pub const k_ra8_fs_check_fault_lost_cluster: ra8_fs_check_fault_kind_t = 3;
pub const k_ra8_fs_check_fault_bad_chain: ra8_fs_check_fault_kind_t = 4;
pub const k_ra8_fs_check_fault_bad_dir_entry: ra8_fs_check_fault_kind_t = 5;
pub const k_ra8_fs_check_fault_bad_set_checksum: ra8_fs_check_fault_kind_t = 6;
pub const k_ra8_fs_check_fault_bad_name_hash: ra8_fs_check_fault_kind_t = 7;
pub const k_ra8_fs_check_fault_bitmap_ref_unset: ra8_fs_check_fault_kind_t = 8;
pub const k_ra8_fs_check_fault_free_count_bad: ra8_fs_check_fault_kind_t = 9;
pub const k_ra8_fs_check_fault_scan_truncated: ra8_fs_check_fault_kind_t = 10;

pub const ra8_fs_check_fault_t = extern struct {
    kind: ra8_fs_check_fault_kind_t = 0,
    cluster: u32 = 0,
    lba: u64 = 0,
    entry_off: u32 = 0,
};

pub const ra8_fs_check_report_t = extern struct {
    type: ra8_fs_type_t = 0,
    referenced_scan: bool = false,
    clusters_total: u32 = 0,
    clusters_free: u32 = 0,
    clusters_used: u32 = 0,
    clusters_bad: u32 = 0,
    clusters_lost: u32 = 0,
    chains_crosslinked: u32 = 0,
    bitmap_mismatches: u32 = 0,
    entries_bad: u32 = 0,
    dirs_visited: u32 = 0,
    files_visited: u32 = 0,
    faults_total: u32 = 0,
    first_fault: ra8_fs_check_fault_t = .{},
};

pub extern fn ra8_fs_format(backend: [*c]const ra8_fs_backend_t, opts: [*c]const ra8_fs_format_opts_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_probe(backend: [*c]const ra8_fs_backend_t, out_type: [*c]ra8_fs_type_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_mount(backend: [*c]const ra8_fs_backend_t, out_handle: [*c][*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_mount_partition(backend: [*c]const ra8_fs_backend_t, index: u8, out_handle: [*c][*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unmount(handle: [*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_open(handle: [*c]ra8_fs_mount_t, path: [*c]const u8, mode: ra8_fs_mode_t, out_file: [*c][*c]ra8_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_close(file: [*c]ra8_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_read(file: [*c]ra8_fs_file_t, buf: [*c]u8, max_len: u32, got_len: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_write(file: [*c]ra8_fs_file_t, buf: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_write_file(handle: [*c]ra8_fs_mount_t, path: [*c]const u8, data: [*c]const u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_seek(file: [*c]ra8_fs_file_t, offset_bytes: u64) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_tell(file: [*c]const ra8_fs_file_t, out_offset: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_size(file: [*c]const ra8_fs_file_t, out_bytes: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_stat(handle: [*c]const ra8_fs_mount_t, path: [*c]const u8, out: [*c]ra8_fs_stat_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_listdir(handle: [*c]const ra8_fs_mount_t, path: [*c]const u8, cb: ra8_fs_listdir_cb_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_dir_open(handle: [*c]ra8_fs_mount_t, path: [*c]const u8, directory: [*c]ra8_fs_dir_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_dir_next(directory: [*c]ra8_fs_dir_t, out: [*c]ra8_fs_dirent_t, out_entry: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_dir_close(directory: [*c]ra8_fs_dir_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unlink(handle: [*c]const ra8_fs_mount_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_rename(handle: [*c]const ra8_fs_mount_t, old_path: [*c]const u8, new_path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_mkdir(handle: [*c]const ra8_fs_mount_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_rmdir(handle: [*c]const ra8_fs_mount_t, path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_set_lock(lock: [*c]const ra8_fs_lock_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_set_clock(clock: [*c]const ra8_fs_clock_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_free_space(handle: [*c]const ra8_fs_mount_t, out: [*c]ra8_fs_space_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_get_label(handle: [*c]const ra8_fs_mount_t, out: [*c]u8, out_len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_set_label(handle: [*c]const ra8_fs_mount_t, label: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_utime(handle: [*c]const ra8_fs_mount_t, path: [*c]const u8, create: [*c]const ra8_fs_datetime_t, modify: [*c]const ra8_fs_datetime_t, access: [*c]const ra8_fs_datetime_t) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_truncate(file: [*c]ra8_fs_file_t, new_size: u64) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_set_attr(handle: [*c]const ra8_fs_mount_t, path: [*c]const u8, set_mask: u8, clear_mask: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_check(handle: [*c]ra8_fs_mount_t, bitmap: [*c]u8, bitmap_bytes: u32, report: [*c]ra8_fs_check_report_t) callconv(.c) ra8_err_t;

// ---- fw_fs internal symbols (`ra8_fs_fat_internal.h`) ----------------------
pub const ra8_fs_bpb_off_t = u16;
pub const k_bpb_off_bytes_per_sec: ra8_fs_bpb_off_t = 11;
pub const k_bpb_off_sec_per_clus: ra8_fs_bpb_off_t = 13;
pub const k_bpb_off_rsvd_sec_cnt: ra8_fs_bpb_off_t = 14;
pub const k_bpb_off_num_fats: ra8_fs_bpb_off_t = 16;
pub const k_bpb_off_root_ent_cnt: ra8_fs_bpb_off_t = 17;
pub const k_bpb_off_tot_sec_16: ra8_fs_bpb_off_t = 19;
pub const k_bpb_off_fat_sz_16: ra8_fs_bpb_off_t = 22;
pub const k_bpb_off_tot_sec_32: ra8_fs_bpb_off_t = 32;
pub const k_bpb_off_fat_sz_32: ra8_fs_bpb_off_t = 36;
pub const k_bpb_off_root_clus: ra8_fs_bpb_off_t = 44;
pub const k_bpb_off_signature_lo: ra8_fs_bpb_off_t = 510;
pub const k_bpb_off_signature_hi: ra8_fs_bpb_off_t = 511;

pub const ra8_fs_dir_off_t = u8;
pub const k_dir_off_name: ra8_fs_dir_off_t = 0;
pub const k_dir_off_attr: ra8_fs_dir_off_t = 11;
pub const k_dir_off_ntres: ra8_fs_dir_off_t = 12;
pub const k_dir_off_fst_clus_hi: ra8_fs_dir_off_t = 20;
pub const k_dir_off_fst_clus_lo: ra8_fs_dir_off_t = 26;
pub const k_dir_off_file_size: ra8_fs_dir_off_t = 28;
pub const k_dir_name_field_len: ra8_fs_dir_off_t = 11;

pub const ra8_fs_dir_marker_t = u8;
pub const k_dir_marker_free_perm: ra8_fs_dir_marker_t = 0x00;
pub const k_dir_marker_free_used: ra8_fs_dir_marker_t = 0xE5;
pub const k_dir_marker_kanji_e5: ra8_fs_dir_marker_t = 0x05;
pub const k_dir_marker_dot: ra8_fs_dir_marker_t = 0x2E;

pub const ra8_fs_sig_t = u8;
pub const k_bpb_sig_lo: ra8_fs_sig_t = 0x55;
pub const k_bpb_sig_hi: ra8_fs_sig_t = 0xAA;

pub const ra8_fs_exfat_off_t = u16;
pub const k_exfat_strm_off_clus: ra8_fs_exfat_off_t = 0x14;
pub const k_exfat_strm_off_dlen: ra8_fs_exfat_off_t = 0x18;
pub const k_exfat_name_off: ra8_fs_exfat_off_t = 2;

pub const ra8_fs_exfat_val_t = u32;
pub const k_exfat_entry_bytes: ra8_fs_exfat_val_t = 32;
pub const k_exfat_scan_limit: ra8_fs_exfat_val_t = 65536;

pub const ra8_fs_cluster_t = u32;
pub const k_cluster_first_data: ra8_fs_cluster_t = 2;

pub const ra8_fs_misc_t = u16;
pub const k_max_8_3_name: ra8_fs_misc_t = 11;
pub const k_filename_base_len: ra8_fs_misc_t = 8;

pub const ra8_fs_lfn_t = u32;
pub const k_lfn_off_seq: ra8_fs_lfn_t = 0;
pub const k_lfn_off_type: ra8_fs_lfn_t = 12;
pub const k_lfn_off_checksum: ra8_fs_lfn_t = 13;
pub const k_lfn_off_clus_lo: ra8_fs_lfn_t = 26;
pub const k_lfn_seq_last: ra8_fs_lfn_t = 0x40;
pub const k_lfn_utf8_cap: ra8_fs_lfn_t = 742;
pub const k_sfn_csum_high_bit: ra8_fs_lfn_t = 0x80;
pub const k_lfn_write_max: ra8_fs_lfn_t = 247;

pub const ra8_fs_name_kind_t = u8;
pub const k_name_kind_invalid: ra8_fs_name_kind_t = 0;
pub const k_name_kind_short: ra8_fs_name_kind_t = 1;
pub const k_name_kind_long: ra8_fs_name_kind_t = 2;

pub const dir_walk_t = extern struct {
    is_root_fixed: u8 = 0,
    fixed_remaining: u32 = 0,
    cluster: u32 = 0,
    sector_in_cluster: u32 = 0,
    cur_lba: u64 = 0,
    entry_idx: u32 = 0,
    cluster_hops: u32 = 0,
};

pub const dir_loc_t = extern struct {
    is_root: u8 = 0,
    cluster: u32 = 0,
};

pub const dir_slot_t = extern struct {
    w: dir_walk_t = .{},
    ent: u32 = 0,
};

pub const lfn_state_t = extern struct {
    units: [k_lfn_write_max]u16 = @splat(0),
    checksum: u8 = 0,
    have: u8 = 0,
};

pub const exfat_cursor_t = extern struct {
    cluster: u32 = 0,
    entry_in_cluster: u32 = 0,
    scanned: u32 = 0,
    contig_end: u32 = 0,
};

pub const ra8_fs_fmt_geom_t = extern struct {
    type: ra8_fs_type_t = 0,
    total_sectors: u64 = 0,
    bytes_per_sector: u32 = 0,
    sectors_per_cluster: u32 = 0,
    reserved_sectors: u32 = 0,
    fat_size_sectors: u32 = 0,
    root_entries: u32 = 0,
    root_sectors: u32 = 0,
    count_of_clusters: u32 = 0,
};

pub extern var g_fs_scratch: [k_ra8_fs_sector_max]u8;

pub extern fn priv_rd16(p: [*c]const u8) callconv(.c) u16;
pub extern fn priv_wr16(p: [*c]u8, v: u16) callconv(.c) void;
pub extern fn priv_wr32(p: [*c]u8, v: u32) callconv(.c) void;
pub extern fn priv_wr64(p: [*c]u8, v: u64) callconv(.c) void;
pub extern fn priv_83_to_str(in11: [*c]const u8, ntres: u8, out13: [*c]u8) callconv(.c) void;
pub inline fn priv_ascii_upper(ch: u8) u8 {
    const Abi = struct {
        extern fn priv_ascii_upper(ch: u8) callconv(.c) c_char;
    };
    return @bitCast(Abi.priv_ascii_upper(ch));
}
pub extern fn priv_to_upper(ch: u8) callconv(.c) u8;
pub extern fn priv_path_to_83(path: [*c]const u8, out11: [*c]u8) callconv(.c) u8;
pub extern fn priv_parse_bpb_into_mount(m: [*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn priv_dir_find_long(m: [*c]const ra8_fs_mount_t, loc: [*c]const dir_loc_t, want: [*c]const u8, out_lba: [*c]u64, out_entry_off: [*c]u32, out_entry: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn priv_dir_walk_next_sector(m: [*c]const ra8_fs_mount_t, w: [*c]dir_walk_t, out_eod: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn priv_dir_find_free_run(m: [*c]const ra8_fs_mount_t, loc: [*c]const dir_loc_t, need: u32, out: [*c]dir_slot_t) callconv(.c) ra8_err_t;
pub extern fn priv_fat_get(m: [*c]const ra8_fs_mount_t, cluster: u32, out_value: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn priv_fat_set(m: [*c]const ra8_fs_mount_t, cluster: u32, value: u32) callconv(.c) ra8_err_t;
pub extern fn priv_free_chain(m: [*c]const ra8_fs_mount_t, start: u32) callconv(.c) ra8_err_t;
pub extern fn priv_fmt_choose_geometry(g: [*c]ra8_fs_fmt_geom_t, spc_hint: u32) callconv(.c) ra8_err_t;
pub extern fn priv_fmt_clear_region(backend: [*c]const ra8_fs_backend_t, lba: u64, count: u64, bps: u32) callconv(.c) ra8_err_t;
pub extern fn priv_lfn_add(s: [*c]lfn_state_t, ent: [*c]const u8) callconv(.c) void;
pub extern fn priv_lfn_units_for(s: [*c]const lfn_state_t, name83: [*c]const u8, out_units: [*c]u32) callconv(.c) [*c]const u16;
pub extern fn priv_lfn_reset(s: [*c]lfn_state_t) callconv(.c) void;
pub extern fn priv_name_classify(leaf: [*c]const u8, out_units: [*c]u16, out_nunits: [*c]u32, out83: [*c]u8, out_ntres: [*c]u8) callconv(.c) ra8_fs_name_kind_t;
pub extern fn priv_lfn_alias_basis(leaf: [*c]const u16, n: u32, tail: u32, out11: [*c]u8) callconv(.c) void;
pub extern fn priv_sfn_checksum(name83: [*c]const u8) callconv(.c) u8;
pub extern fn priv_lfn_fill_slot(ent: [*c]u8, name: [*c]const u16, nlen: u32, order: u32, is_last: u8, csum: u8) callconv(.c) void;
pub extern fn priv_alloc_state_bind(m: [*c]const ra8_fs_mount_t) callconv(.c) void;
pub extern fn priv_alloc_state_release(m: [*c]const ra8_fs_mount_t) callconv(.c) void;
pub extern fn priv_alloc_hint_get(m: [*c]const ra8_fs_mount_t) callconv(.c) u32;
pub extern fn priv_alloc_hint_set(m: [*c]const ra8_fs_mount_t, cluster: u32) callconv(.c) void;
pub extern fn priv_alloc_hint_lower(m: [*c]const ra8_fs_mount_t, cluster: u32) callconv(.c) void;
pub extern fn priv_free_count_took(m: [*c]const ra8_fs_mount_t, n: u32) callconv(.c) void;
pub extern fn priv_free_count_gave(m: [*c]const ra8_fs_mount_t, n: u32) callconv(.c) void;
pub extern fn priv_fsinfo_seed(m: [*c]const ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn priv_fsinfo_flush(m: [*c]const ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn priv_exfat_bitmap_lba(m: [*c]const ra8_fs_mount_t, out_lba: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn priv_exfat_bmp_switch(m: [*c]const ra8_fs_mount_t, lba: u64, loaded: [*c]u64, sec: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn priv_exfat_dir_next(m: [*c]const ra8_fs_mount_t, cur: [*c]exfat_cursor_t, out: [*c]ra8_fs_dirent_t, out_entry: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn priv_exfat_free_clusters(m: [*c]const ra8_fs_mount_t, strm: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn priv_exfat_name_chunk_eq(entry: [*c]const u8, name: [*c]const u16, pos: u32, nlen: u32) callconv(.c) u8;
pub extern fn priv_exfat_next_entry(m: [*c]const ra8_fs_mount_t, cur: [*c]exfat_cursor_t, out: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn priv_exfat_upcase_unit(unit: u16) callconv(.c) u16;
pub extern fn priv_exfat_upcase_checksum() callconv(.c) u32;
pub extern fn priv_utf8_to_utf16(in: [*c]const u8, out: [*c]u16, cap: u32, out_units: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn priv_utf16_to_utf8(in: [*c]const u16, units: u32, out: [*c]u8, cap: u32) callconv(.c) ra8_err_t;
pub extern fn priv_utf16_ieq(a: [*c]const u16, an: u32, b: [*c]const u16, bn: u32) callconv(.c) u8;
pub extern fn priv_utf16_all_ascii(in: [*c]const u16, units: u32) callconv(.c) u8;

// ---- ra8_io blockdev / fsfmt / vfs -----------------------------------------
pub const ra8_io_block_size_t = u16;
pub const k_ra8_io_block_size_bytes: ra8_io_block_size_t = 512;

pub const ra8_io_erase_value_t = u8;
pub const k_ra8_io_erase_value_zero: ra8_io_erase_value_t = 0x00;
pub const k_ra8_io_erase_value_ones: ra8_io_erase_value_t = 0xFF;

pub const ra8_io_blockdev_caps_t = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

pub const ra8_io_blockdev_iface_t = opaque {};

pub const ra8_io_blockdev_t = extern struct {
    iface: ?*const ra8_io_blockdev_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_blockdev_read(bd: [*c]const ra8_io_blockdev_t, lba: u32, count: u32, buf: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_write(bd: [*c]const ra8_io_blockdev_t, lba: u32, count: u32, buf: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_erase(bd: [*c]const ra8_io_blockdev_t, lba: u32, count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_get_caps(bd: [*c]const ra8_io_blockdev_t, out: [*c]ra8_io_blockdev_caps_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_sync(bd: [*c]const ra8_io_blockdev_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_as_fs_backend(bd: [*c]const ra8_io_blockdev_t, out: [*c]ra8_fs_backend_t) callconv(.c) ra8_err_t;

pub const ra8_io_blockdev_cache_slot_t = extern struct {
    lba: u32 = 0,
    last_use: u32 = 0,
    valid: bool = false,
};

pub const ra8_io_blockdev_cache_state_t = extern struct {
    under: [*c]const ra8_io_blockdev_t = null,
    data: [*c]u8 = null,
    slots: [*c]ra8_io_blockdev_cache_slot_t = null,
    n_slots: u32 = 0,
    clock: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
};

pub extern fn ra8_io_blockdev_cache_init(bd: [*c]ra8_io_blockdev_t, state: [*c]ra8_io_blockdev_cache_state_t, under: [*c]const ra8_io_blockdev_t, data: [*c]u8, slots: [*c]ra8_io_blockdev_cache_slot_t, n_slots: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_cache_stats(state: [*c]const ra8_io_blockdev_cache_state_t, out_hits: [*c]u32, out_misses: [*c]u32) callconv(.c) ra8_err_t;

pub const ra8_io_blockdev_mram_fence_t = usize;
pub const k_ra8_io_mram_scratch_start: ra8_io_blockdev_mram_fence_t = 0x0208_0000;
pub const k_ra8_io_mram_scratch_size: ra8_io_blockdev_mram_fence_t = 0x0008_0000;

pub const ra8_io_blockdev_mram_state_t = extern struct {
    base: usize = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub extern fn ra8_io_blockdev_mram_init(bd: [*c]ra8_io_blockdev_t, state: [*c]ra8_io_blockdev_mram_state_t, base_addr: usize, block_count: u32, read_only: bool) callconv(.c) ra8_err_t;

pub const ra8_io_blockdev_ram_state_t = extern struct {
    storage: [*c]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub extern fn ra8_io_blockdev_ram_init(bd: [*c]ra8_io_blockdev_t, state: [*c]ra8_io_blockdev_ram_state_t, storage: [*c]u8, block_count: u32, read_only: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_sdhi_init(bd: [*c]ra8_io_blockdev_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_sdram_init(bd: [*c]ra8_io_blockdev_t, state: [*c]ra8_io_blockdev_ram_state_t, block_count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_sdspi_init(bd: [*c]ra8_io_blockdev_t) callconv(.c) ra8_err_t;

pub const ra8_io_blockdev_usbmsc_state_t = extern struct {
    lun: u8 = 0,
};

pub extern fn ra8_io_blockdev_usbmsc_init(bd: [*c]ra8_io_blockdev_t, state: [*c]ra8_io_blockdev_usbmsc_state_t, lun: u8) callconv(.c) ra8_err_t;

pub const ra8_io_blockdev_xspi_state_t = extern struct {
    instance: u8 = 0,
    base_off: u32 = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub extern fn ra8_io_blockdev_xspi_init(bd: [*c]ra8_io_blockdev_t, state: [*c]ra8_io_blockdev_xspi_state_t, instance: u8, base_off: u32, block_count: u32, read_only: bool) callconv(.c) ra8_err_t;

pub const ra8_io_fsfmt_limits_t = u8;
pub const k_ra8_io_fsfmt_max: ra8_io_fsfmt_limits_t = 8;

pub const ra8_io_fsfmt_caps_t = extern struct {
    directory_workspace_bytes: u32 = 0,
    max_name_len: u16 = 0,
    max_open_directories: u16 = 0,
    directory_workspace_align: u8 = 0,
    read_only: bool = false,
    supports_mkdir: bool = false,
    supports_rmdir: bool = false,
    supports_streaming_write: bool = false,
    supports_timestamps: bool = false,
    supports_free_space: bool = false,
    supports_dir_cursor: bool = false,
    supports_sync: bool = false,
    atomic_rename: bool = false,
    durable_sync: bool = false,
    unicode_names: bool = false,
    case_sensitive: bool = false,
};

pub const ra8_io_fsfmt_probe_fn_t = ?*const fn ([*c]const ra8_fs_backend_t) callconv(.c) bool;
pub const ra8_io_fsfmt_mount_fn_t = ?*const fn ([*c]const ra8_fs_backend_t, [*c]?*anyopaque) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_unmount_fn_t = ?*const fn (?*anyopaque) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_open_fn_t = ?*const fn (?*anyopaque, [*c]const u8, ra8_fs_mode_t, [*c]?*anyopaque) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_close_fn_t = ?*const fn (?*anyopaque) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_read_fn_t = ?*const fn (?*anyopaque, ?*anyopaque, u32, [*c]u32) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_write_fn_t = ?*const fn (?*anyopaque, ?*const anyopaque, u32) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_seek_fn_t = ?*const fn (?*anyopaque, u64) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_tell_fn_t = ?*const fn (?*const anyopaque, [*c]u64) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_size_fn_t = ?*const fn (?*const anyopaque, [*c]u64) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_sync_fn_t = ?*const fn (?*anyopaque) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_stat_fn_t = ?*const fn (?*anyopaque, [*c]const u8, [*c]ra8_fs_stat_t) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_listdir_fn_t = ?*const fn (?*anyopaque, [*c]const u8, ra8_fs_listdir_cb_t, ?*anyopaque) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_dir_open_fn_t = ?*const fn (?*anyopaque, [*c]const u8, ?*anyopaque, u32) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_dir_next_fn_t = ?*const fn (?*anyopaque, [*c]ra8_fs_dirent_t, [*c]bool) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_dir_close_fn_t = ?*const fn (?*anyopaque) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_path_fn_t = ?*const fn (?*anyopaque, [*c]const u8) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_rename_fn_t = ?*const fn (?*anyopaque, [*c]const u8, [*c]const u8) callconv(.c) ra8_err_t;
pub const ra8_io_fsfmt_space_fn_t = ?*const fn (?*anyopaque, [*c]ra8_fs_space_t) callconv(.c) ra8_err_t;

pub const ra8_io_fsfmt_ops_t = extern struct {
    probe: ra8_io_fsfmt_probe_fn_t = null,
    mount: ra8_io_fsfmt_mount_fn_t = null,
    unmount: ra8_io_fsfmt_unmount_fn_t = null,
    open: ra8_io_fsfmt_open_fn_t = null,
    close: ra8_io_fsfmt_close_fn_t = null,
    read: ra8_io_fsfmt_read_fn_t = null,
    write: ra8_io_fsfmt_write_fn_t = null,
    seek: ra8_io_fsfmt_seek_fn_t = null,
    tell: ra8_io_fsfmt_tell_fn_t = null,
    size: ra8_io_fsfmt_size_fn_t = null,
    sync: ra8_io_fsfmt_sync_fn_t = null,
    stat: ra8_io_fsfmt_stat_fn_t = null,
    listdir: ra8_io_fsfmt_listdir_fn_t = null,
    dir_open: ra8_io_fsfmt_dir_open_fn_t = null,
    dir_next: ra8_io_fsfmt_dir_next_fn_t = null,
    dir_close: ra8_io_fsfmt_dir_close_fn_t = null,
    unlink: ra8_io_fsfmt_path_fn_t = null,
    rename: ra8_io_fsfmt_rename_fn_t = null,
    mkdir: ra8_io_fsfmt_path_fn_t = null,
    rmdir: ra8_io_fsfmt_path_fn_t = null,
    free_space: ra8_io_fsfmt_space_fn_t = null,
};

pub const ra8_io_fsfmt_t = extern struct {
    name: [*c]const u8 = null,
    caps: ra8_io_fsfmt_caps_t = .{},
    ops: [*c]const ra8_io_fsfmt_ops_t = null,
};

pub extern fn ra8_io_fsfmt_init() callconv(.c) ra8_err_t;
pub extern fn ra8_io_fsfmt_register(fmt: [*c]const ra8_io_fsfmt_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_fsfmt_get_builtin(fs_type: ra8_fs_type_t, out: [*c][*c]const ra8_io_fsfmt_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_fsfmt_probe(backend: [*c]const ra8_fs_backend_t, out: [*c][*c]const ra8_io_fsfmt_t) callconv(.c) ra8_err_t;

pub const ra8_io_vfs_limits_t = u8;
pub const k_ra8_io_vfs_max_mounts: ra8_io_vfs_limits_t = 4;
pub const k_ra8_io_vfs_max_files: ra8_io_vfs_limits_t = 4;
pub const k_ra8_io_vfs_name_max: ra8_io_vfs_limits_t = 16;

pub const ra8_io_vfs_file_t = opaque {};

pub const ra8_io_vfs_dir_t = extern struct {
    format: [*c]const ra8_io_fsfmt_t = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

pub const ra8_io_vfs_stat_t = extern struct {
    size_bytes: u64 = 0,
    created: ra8_fs_timestamp_t = .{},
    modified: ra8_fs_timestamp_t = .{},
    accessed: ra8_fs_timestamp_t = .{},
    attr: u8 = 0,
    is_directory: bool = false,
    exists: bool = false,
};

pub const vfs_slot_t = extern struct {
    name: [k_ra8_io_vfs_name_max]u8 = @splat(0),
    format: [*c]const ra8_io_fsfmt_t = null,
    mount_ctx: ?*anyopaque = null,
    owned: bool = false,
    native: bool = false,
    in_use: bool = false,
};

pub extern fn ra8_io_vfs_init() callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_mount(name: [*c]const u8, mount: [*c]ra8_fs_mount_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_mount_auto(name: [*c]const u8, backend: [*c]const ra8_fs_backend_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_unmount(name: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_open(path: [*c]const u8, mode: ra8_fs_mode_t, out_file: [*c][*c]ra8_fs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_file_open(path: [*c]const u8, mode: ra8_fs_mode_t, out_file: [*c]?*ra8_io_vfs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_file_close(file: ?*ra8_io_vfs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_file_read(file: ?*ra8_io_vfs_file_t, buf: ?*anyopaque, bytes: u32, out_read: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_file_write(file: ?*ra8_io_vfs_file_t, buf: ?*const anyopaque, bytes: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_file_seek(file: ?*ra8_io_vfs_file_t, offset_bytes: u64) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_file_tell(file: ?*const ra8_io_vfs_file_t, out_offset: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_file_size(file: ?*const ra8_io_vfs_file_t, out_bytes: [*c]u64) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_file_sync(file: ?*ra8_io_vfs_file_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_unlink(path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_rename(old_path: [*c]const u8, new_path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_stat(path: [*c]const u8, out: [*c]ra8_io_vfs_stat_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_get_caps(name: [*c]const u8, out: [*c]ra8_io_fsfmt_caps_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_free_space(name: [*c]const u8, out: [*c]ra8_fs_space_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_listdir(path: [*c]const u8, cb: ra8_fs_listdir_cb_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_dir_requirements(path: [*c]const u8, out_bytes: [*c]u32, out_align: [*c]u8, out_max_open: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_dir_open(path: [*c]const u8, directory: [*c]ra8_io_vfs_dir_t, workspace: ?*anyopaque, workspace_bytes: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_dir_next(directory: [*c]ra8_io_vfs_dir_t, out: [*c]ra8_fs_dirent_t, out_entry: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_dir_close(directory: [*c]ra8_io_vfs_dir_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_mkdir(path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_rmdir(path: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_vfs_init_slot_test(slot: [*c]vfs_slot_t) callconv(.c) ra8_err_t;

// ---- fw_ftl (`fw_ftl.h`) ---------------------------------------------------
pub const fw_ftl_const_t = u16;
pub const k_ra8_ftl_unmapped: fw_ftl_const_t = 0xFFFF;
pub const k_ra8_ftl_max_pblocks: fw_ftl_const_t = 0xFFFE;
pub const k_ra8_ftl_min_spare: fw_ftl_const_t = 1;

pub const fw_ftl_pstate_t = u8;
pub const k_ra8_ftl_pstate_free: fw_ftl_pstate_t = 0;
pub const k_ra8_ftl_pstate_live: fw_ftl_pstate_t = 1;
pub const k_ra8_ftl_pstate_stale: fw_ftl_pstate_t = 2;

pub const fw_ftl_mount_state_t = u8;
pub const k_ra8_ftl_mount_cold: fw_ftl_mount_state_t = 0;
pub const k_ra8_ftl_mount_resumed: fw_ftl_mount_state_t = 1;

pub const fw_ftl_pblock_t = extern struct {
    erase_count: u32 = 0,
    state: u8 = 0,
};

pub const fw_ftl_t = extern struct {
    raw: [*c]const ra8_io_blockdev_t = null,
    map: [*c]u16 = null,
    pblocks: [*c]fw_ftl_pblock_t = null,
    scratch: [*c]u8 = null,
    checkpoint: [*c]u8 = null,
    ck_bytes: u32 = 0,
    logical_blocks: u32 = 0,
    physical_blocks: u32 = 0,
    reserved_lba: u32 = 0,
    reserved_blocks: u32 = 0,
    erase_value: u8 = 0,
};

pub const fw_ftl_cfg_t = extern struct {
    raw: [*c]const ra8_io_blockdev_t = null,
    map: [*c]u16 = null,
    pblocks: [*c]fw_ftl_pblock_t = null,
    scratch: [*c]u8 = null,
    checkpoint: [*c]u8 = null,
    checkpoint_bytes: u32 = 0,
    logical_blocks: u32 = 0,
    reserved_tail_blocks: u32 = 0,
};

pub extern fn fw_ftl_init(bd: [*c]fw_ftl_t, raw: [*c]const ra8_io_blockdev_t, map: [*c]u16, logical_blocks: u32, pblocks: [*c]fw_ftl_pblock_t, physical_blocks: u32, scratch: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn fw_ftl_as_blockdev(ftl: [*c]fw_ftl_t, out: [*c]ra8_io_blockdev_t) callconv(.c) ra8_err_t;
pub extern fn fw_ftl_phys_of(ftl: [*c]const fw_ftl_t, lbn: u32, phys_out: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn fw_ftl_mount(ftl: [*c]fw_ftl_t, cfg: [*c]const fw_ftl_cfg_t, state_out: [*c]fw_ftl_mount_state_t) callconv(.c) ra8_err_t;
pub extern fn fw_ftl_sync(ftl: [*c]fw_ftl_t) callconv(.c) ra8_err_t;
pub extern fn fw_ftl_unmount(ftl: [*c]fw_ftl_t) callconv(.c) ra8_err_t;

// ---- Storage HAL drivers (`ra8_sdcard.h`, `ra8_sdhi.h`, `ra8_sdmmc_spi.h`, `ra8_sdramc.h`, `ra8_sram.h`, `ra8_usb_hmsc.h`, `ra8_xspi.h`) ----
pub const ra8_sdhi_bus_width_t = u8;
pub const k_ra8_sdhi_bus_width_unset: ra8_sdhi_bus_width_t = 0;
pub const k_ra8_sdhi_bus_width_1bit: ra8_sdhi_bus_width_t = 1;
pub const k_ra8_sdhi_bus_width_4bit: ra8_sdhi_bus_width_t = 4;
pub const k_ra8_sdhi_bus_width_8bit: ra8_sdhi_bus_width_t = 8;

pub const ra8_sdcard_card_type_t = u8;
pub const k_ra8_sdcard_type_unknown: ra8_sdcard_card_type_t = 0;
pub const k_ra8_sdcard_type_sdsc: ra8_sdcard_card_type_t = 1;
pub const k_ra8_sdcard_type_sdhc: ra8_sdcard_card_type_t = 2;
pub const k_ra8_sdcard_type_sdxc: ra8_sdcard_card_type_t = 3;

pub const ra8_sdcard_cfg_t = extern struct {
    instance: u8 = 0,
    bus_width: ra8_sdhi_bus_width_t = 0,
};

pub extern fn ra8_sdcard_init(cfg: [*c]const ra8_sdcard_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sdcard_read_blocks(lba: u32, buf: [*c]u8, count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdcard_write_blocks(lba: u32, buf: [*c]const u8, count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdcard_get_capacity(out_blocks: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdcard_get_type(out_type: [*c]ra8_sdcard_card_type_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sdcard_deinit() callconv(.c) ra8_err_t;

pub const ra8_sdmmc_spi_limits_t = u16;
pub const k_ra8_sdmmc_spi_block_size: ra8_sdmmc_spi_limits_t = 512;
pub const k_ra8_sdmmc_spi_cmd_frame_bytes: ra8_sdmmc_spi_limits_t = 6;
pub const k_ra8_sdmmc_spi_csd_response_len: ra8_sdmmc_spi_limits_t = 16;

pub const ra8_sdmmc_spi_clock_t = u32;
pub const k_ra8_sdmmc_spi_clock_init_hz: ra8_sdmmc_spi_clock_t = 400_000;
pub const k_ra8_sdmmc_spi_clock_data_hz: ra8_sdmmc_spi_clock_t = 25_000_000;

pub const ra8_sdmmc_spi_card_type_t = u8;
pub const k_ra8_sdmmc_spi_type_unknown: ra8_sdmmc_spi_card_type_t = 0;
pub const k_ra8_sdmmc_spi_type_sdv1: ra8_sdmmc_spi_card_type_t = 1;
pub const k_ra8_sdmmc_spi_type_sdv2: ra8_sdmmc_spi_card_type_t = 2;
pub const k_ra8_sdmmc_spi_type_sdhc: ra8_sdmmc_spi_card_type_t = 3;

pub const ra8_sdmmc_spi_set_clock_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) ra8_err_t;
pub const ra8_sdmmc_spi_cs_fn_t = ?*const fn (?*anyopaque, bool) callconv(.c) ra8_err_t;
pub const ra8_sdmmc_spi_xfer_fn_t = ?*const fn (?*anyopaque, [*c]const u8, [*c]u8, u32) callconv(.c) ra8_err_t;

pub const ra8_sdmmc_spi_transport_t = extern struct {
    set_clock: ra8_sdmmc_spi_set_clock_fn_t = null,
    cs: ra8_sdmmc_spi_cs_fn_t = null,
    xfer: ra8_sdmmc_spi_xfer_fn_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_sdmmc_spi_sci_pins_t = extern struct {
    sck: ra8_port_pin_t = 0,
    cipo: ra8_port_pin_t = 0,
    copi: ra8_port_pin_t = 0,
    cs: ra8_port_pin_t = 0,
};

pub extern fn ra8_sdmmc_spi_transport_sci(sci_channel: u8, pclk_hz: u32, pins: [*c]const ra8_sdmmc_spi_sci_pins_t, out: [*c]ra8_sdmmc_spi_transport_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_init(transport: [*c]const ra8_sdmmc_spi_transport_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_read_block(lba: u32, buf: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_read_blocks(lba: u32, buf: [*c]u8, count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_write_block(lba: u32, buf: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_write_blocks(lba: u32, buf: [*c]const u8, count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_erase_blocks(lba: u32, count: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_get_capacity(out_blocks: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_get_card_type(out_type: [*c]ra8_sdmmc_spi_card_type_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_bind_fs_backend(out_backend: [*c]ra8_fs_backend_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sdmmc_spi_crc7(data: [*c]const u8, len: u32) callconv(.c) u8;
pub extern fn ra8_sdmmc_spi_crc16(data: [*c]const u8, len: u32) callconv(.c) u16;

pub extern fn ra8_sdramc_init() callconv(.c) ra8_err_t;
pub extern fn ra8_sdramc_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_sdramc_set_refresh_interval(sdrfcr: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_sdramc_get_status(out_enabled: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sdramc_enter_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_sdramc_exit_stop() callconv(.c) ra8_err_t;
pub extern fn ra8_sdramc_enter_self_refresh() callconv(.c) ra8_err_t;
pub extern fn ra8_sdramc_exit_self_refresh() callconv(.c) ra8_err_t;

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

pub const ra8_sram_bank_info_t = extern struct {
    bank: u8 = 0,
    data_base: usize = 0,
    data_size: u32 = 0,
    ecc_base: usize = 0,
    ecc_size: u32 = 0,
};

pub const ra8_sram_error_fn_t = ?*const fn (?*anyopaque, u8, bool, usize) callconv(.c) void;

pub extern fn ra8_sram_init(cfg: [*c]const ra8_sram_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_sram_enter_stop(bank: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_exit_stop(bank: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_set_mode(bank: u8, cfg: [*c]const ra8_sram_bank_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_set_eccrgn(bank: u8, region: ra8_sram_eccrgn_size_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_set_wait_state_for_clock(iclk_hz: u32, iclk_max_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_get_status(out: [*c]ra8_sram_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_clear_status(esr_mask: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_clear_address(bank: u8, slot: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_zero_init_bank(bank: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_self_test(bank: u8, probe_offset: u32, inject_two_bit: bool, out_caught: [*c]bool) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_get_bank_info(bank: u8, out: [*c]ra8_sram_bank_info_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_set_security(sa_mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_set_ecc_security(non_secure: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_set_boundary(bank: u8, offset: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_attach_handler(func: ra8_sram_error_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_attach_bank_handler(bank: u8, func: ra8_sram_error_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_sram_dispatch(bank: u8, is_2bit: bool, err_addr: usize) callconv(.c) void;
pub extern fn ra8_sram_dispatch_from_esr(out_status: [*c]ra8_sram_status_t) callconv(.c) u16;

pub const ra8_usb_speed_t = u8;
pub const k_ra8_usb_speed_fs: ra8_usb_speed_t = 0;
pub const k_ra8_usb_speed_hs: ra8_usb_speed_t = 1;

pub extern fn ra8_usb_hmsc_init(speed: ra8_usb_speed_t) callconv(.c) ra8_err_t;
pub extern fn ra8_usb_hmsc_close() callconv(.c) ra8_err_t;

pub extern fn ra8_xspi_init(instance: u8, mode: ra8_xspi_lio_mode_t) callconv(.c) ra8_err_t;

// ---- fw_mem (`ra8_vsource.h`) ----------------------------------------------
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

pub extern fn ra8_vsource_init(vs: [*c]ra8_vsource_t, objs: [*c]ra8_vsource_obj_t, cap: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_add_paged(vs: [*c]ra8_vsource_t, read: ra8_vsource_read_fn, ctx: ?*anyopaque, base: u64, size: u64, out_id: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, frame: [*c]u8, frame_bytes: u32) callconv(.c) ra8_err_t;

// ---- Test file & output pure-Zig helpers (`ra8_test_file*.h`, `ra8_test_output.h`) ----
pub const ra8_test_file_status_t = u8;
pub const k_ra8_test_file_ok: ra8_test_file_status_t = 0;
pub const k_ra8_test_file_invalid: ra8_test_file_status_t = 1;
pub const k_ra8_test_file_short: ra8_test_file_status_t = 4;
pub const k_ra8_test_file_error: ra8_test_file_status_t = 7;

pub const ra8_test_file_result_t = extern struct {
    status: ra8_test_file_status_t = 0,
    required: usize = 0,
    supplied: usize = 0,
    transferred: usize = 0,
    os_error: c_int = 0,
    cleanup_error: c_int = 0,
    published: bool = false,
};

pub fn internal_test_file_replace(path: [*c]const u8, bytes: ?*const anyopaque, length: usize) ra8_test_file_result_t {
    if (path == null or (bytes == null and length != 0)) {
        return .{ .status = k_ra8_test_file_invalid };
    }
    const fp = fopen(path, "wb") orelse {
        return .{ .status = k_ra8_test_file_error };
    };
    defer _ = fclose(fp);
    const written = if (length == 0) 0 else fwrite(bytes, 1, length, fp);
    if (written != length) {
        return .{ .status = k_ra8_test_file_short, .supplied = length, .transferred = written };
    }
    return .{ .status = k_ra8_test_file_ok, .supplied = length, .transferred = written, .published = true };
}

pub const ra8_test_output_status_t = u8;
pub const k_ra8_test_output_ok: ra8_test_output_status_t = 0;
pub const k_ra8_test_output_invalid: ra8_test_output_status_t = 1;
pub const k_ra8_test_output_error: ra8_test_output_status_t = 3;

pub const ra8_test_output_fd_t = extern struct {
    descriptor: c_int = -1,
};

pub const ra8_test_output_t = extern struct {
    state: ?*ra8_test_output_fd_t = null,
    status: ra8_test_output_status_t = k_ra8_test_output_ok,
    os_error: c_int = 0,
};

pub fn internal_test_output_fd_init(output: ?*ra8_test_output_t, state: ?*ra8_test_output_fd_t, descriptor: c_int) bool {
    const out = output orelse return false;
    const st = state orelse return false;
    if (descriptor < 0) return false;
    st.descriptor = descriptor;
    out.state = st;
    out.status = k_ra8_test_output_ok;
    out.os_error = 0;
    return true;
}

pub fn internal_test_output_text(output: ?*ra8_test_output_t, text: [*c]const u8) ra8_test_output_status_t {
    const out = output orelse return k_ra8_test_output_invalid;
    if (text == null) {
        out.status = k_ra8_test_output_invalid;
        return out.status;
    }
    const st = out.state orelse {
        out.status = k_ra8_test_output_invalid;
        return out.status;
    };
    if (out.status != k_ra8_test_output_ok) return out.status;
    const slice = std.mem.sliceTo(text, 0);
    var offset: usize = 0;
    while (offset < slice.len) {
        const rc = std.c.write(st.descriptor, slice.ptr + offset, slice.len - offset);
        if (rc <= 0) {
            out.status = k_ra8_test_output_error;
            return out.status;
        }
        offset += @intCast(rc);
    }
    return k_ra8_test_output_ok;
}

test "storage_api C ABI layout invariants" {
    comptime {
        std.debug.assert(@alignOf(ra8_fs_dir_t) == @alignOf(u64));
        std.debug.assert(@offsetOf(ra8_fs_dir_t, "is_open") == k_ra8_fs_dir_state_bytes);
        std.debug.assert(@sizeOf(ra8_fs_datetime_t) == 10);
        std.debug.assert(@sizeOf(ra8_fs_timestamp_t) == 12);
        std.debug.assert(@sizeOf(ra8_sdcard_cfg_t) == 2);
        std.debug.assert(@sizeOf(fw_ftl_pblock_t) == 8);
        std.debug.assert(@sizeOf(ra8_io_blockdev_t) == 2 * @sizeOf(usize));
        std.debug.assert(@sizeOf(ra8_io_blockdev_caps_t) == 20);
        std.debug.assert(@sizeOf(ra8_io_blockdev_usbmsc_state_t) == 1);
    }
}

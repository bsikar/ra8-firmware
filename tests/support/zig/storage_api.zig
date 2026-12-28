// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig C-ABI compatibility surface for `tests/storage/tests/*.zig`,
//! replacing per-suite `translate_c` header translation without altering test behavior.

const std = @import("std");
const common = @import("host_common_api");
const soc = @import("ra8_regs");
const fw_ftl = @import("fw_ftl");
const ra8_sdmmc_spi = @import("ra8_sdmmc_spi");

// ---- C ABI alignment helpers -----------------------------------------------

pub const MaxAlign = extern struct {
    ll: c_longlong = 0,
    ld: c_longdouble = 0,
};

// ---- Shared host_common_api re-exports ----------------------------------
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
pub const Ra8FakeMmioLimits = common.Ra8FakeMmioLimits;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;

pub const Ra8FakeXspiFlashVals = common.Ra8FakeXspiFlashVals;
pub const k_ra8_fake_xspi_flash_bytes = common.k_ra8_fake_xspi_flash_bytes;
pub const k_ra8_fake_xspi_flash_jedec_id = common.k_ra8_fake_xspi_flash_jedec_id;
pub const k_ra8_fake_xspi_flash_status_idle = common.k_ra8_fake_xspi_flash_status_idle;
pub const k_ra8_fake_xspi_flash_busy_forever = common.k_ra8_fake_xspi_flash_busy_forever;
pub const ra8_fake_xspi_flash_install = common.ra8_fake_xspi_flash_install;
pub const ra8_fake_xspi_flash_set_busy_polls = common.ra8_fake_xspi_flash_set_busy_polls;

pub const Ra8Mstp = common.Ra8Mstp;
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

// Exact C ABI from libs/core/fw_core/inc/ra8_log.h (per-byte sink: (void* ctx, uint8_t byte)).
pub const Ra8LogByteSinkFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(sink: Ra8LogByteSinkFn, ctx: ?*anyopaque) callconv(.c) void;

// ---- SoC registers, constants, and inline accessors (`ra8_regs`) ------------
pub const Ra8Port = soc.common.ra8_port_t;
pub const Ra8Pin = soc.common.ra8_pin_t;
pub const Ra8PortPin = soc.common.ra8_port_pin_t;
pub const k_ra8_port_10 = soc.common.k_ra8_port_10;
pub const k_ra8_pin_3 = soc.common.k_ra8_pin_3;
pub const k_ra8_pin_none = soc.common.k_ra8_pin_none;

pub inline fn RA8_PIN(port: anytype, pin: anytype) Ra8PortPin {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}

pub const Ra8Psel = u8;
pub const k_ra8_psel_bus: Ra8Psel = 0x0B;

pub extern fn ra8_pfs_route_peripheral(pin: Ra8PortPin, psel: Ra8Psel, owner: ?[*]const u8) callconv(.c) Ra8Err;

// Flash / MRAM
pub const k_ra8_flash_code_start = soc.flash.k_ra8_flash_code_start;
pub const k_ra8_flash_extra_start = soc.flash.k_ra8_flash_extra_start;
pub const k_ra8_mram_off_mrcps = soc.flash.k_ra8_mram_off_mrcps;
pub const k_ra8_mrcps_mask_abufemp = soc.flash.k_ra8_mrcps_mask_abufemp;
pub const k_ra8_mrcps_mask_prgbsyc = soc.flash.k_ra8_mrcps_mask_prgbsyc;
pub const ra8_mram_reg8 = soc.flash.ra8_mram_reg8;

// OSPI / xSPI
pub const Ra8XspiLioMode = soc.ospi.ra8_xspi_lio_mode_t;
pub const k_ra8_xspi_lio_1s1s1s = soc.ospi.k_ra8_xspi_lio_1s1s1s;
pub inline fn ra8_xspi(instance: u8) ?*volatile soc.ospi.r_xspi_regs_t {
    return @ptrCast(soc.ospi.ra8_xspi(instance));
}

// SCI
pub const k_ra8_sci_csr_bit_rdrf = soc.sci.k_ra8_sci_csr_bit_rdrf;
pub const k_ra8_sci_csr_bit_tdre = soc.sci.k_ra8_sci_csr_bit_tdre;
pub inline fn ra8_sci(channel: u8) ?*volatile soc.sci.r_sci_regs_t {
    return @ptrCast(soc.sci.ra8_sci(channel));
}

// SDHI
pub const RSdhiRegs = soc.sdhi.r_sdhi_regs_t;
pub const k_ra8_sdhi_option_bus_1bit = soc.sdhi.k_ra8_sdhi_option_bus_1bit;
pub const k_ra8_sdhi_option_bus_4bit = soc.sdhi.k_ra8_sdhi_option_bus_4bit;
pub const k_ra8_sdhi_r1_app_cmd_mask = soc.sdhi.k_ra8_sdhi_r1_app_cmd_mask;
pub inline fn ra8_sdhi(instance: u8) ?*volatile soc.sdhi.r_sdhi_regs_t {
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
pub inline fn ra8_sram_bank_data_ptr(bank: u8) [*]volatile u64 {
    return @ptrCast(soc.sram.ra8_sram_bank_data_ptr(bank));
}
pub const ra8_sram_bank_size_bytes = soc.sram.ra8_sram_bank_size_bytes;

// ---- fw_fs public API (`fw_fs.h`, `ra8_fs_types.h`, `ra8_fs_seams.h`, `ra8_fs_meta.h`, `ra8_fs_check.h`) ----
pub const Ra8FsLimits = u8;
pub const k_ra8_fs_max_files: Ra8FsLimits = 4;
pub const k_ra8_fs_max_mounts: Ra8FsLimits = 2;
pub const k_ra8_fs_short_name_len: Ra8FsLimits = 12;

pub const Ra8FsByteSizes = u16;
pub const k_ra8_fs_sector_min: Ra8FsByteSizes = 512;
pub const k_ra8_fs_sector_max: Ra8FsByteSizes = 4096;
pub const k_ra8_fs_dir_entry_bytes: Ra8FsByteSizes = 32;
pub const k_ra8_fs_dir_name_cap: Ra8FsByteSizes = 742;
pub const k_ra8_fs_dir_state_bytes: Ra8FsByteSizes = 640;

pub const Ra8FsFatLimit = u32;
pub const k_ra8_fs_fat_max_file_bytes: Ra8FsFatLimit = 0xFFFF_FFFF;

pub const Ra8FsMode = u8;
pub const k_ra8_fs_mode_read: Ra8FsMode = 0;
pub const k_ra8_fs_mode_write: Ra8FsMode = 1;
pub const k_ra8_fs_mode_append: Ra8FsMode = 2;

pub const Ra8FsAttr = u8;
pub const k_ra8_fs_attr_read_only: Ra8FsAttr = 0x01;
pub const k_ra8_fs_attr_hidden: Ra8FsAttr = 0x02;
pub const k_ra8_fs_attr_system: Ra8FsAttr = 0x04;
pub const k_ra8_fs_attr_volume_id: Ra8FsAttr = 0x08;
pub const k_ra8_fs_attr_directory: Ra8FsAttr = 0x10;
pub const k_ra8_fs_attr_archive: Ra8FsAttr = 0x20;
pub const k_ra8_fs_attr_lfn: Ra8FsAttr = 0x0F;

pub const Ra8FsType = u8;
pub const k_ra8_fs_type_unknown: Ra8FsType = 0;
pub const k_ra8_fs_type_fat12: Ra8FsType = 12;
pub const k_ra8_fs_type_fat16: Ra8FsType = 16;
pub const k_ra8_fs_type_fat32: Ra8FsType = 32;
pub const k_ra8_fs_type_exfat: Ra8FsType = 64;

pub const Ra8FsPartitionSel = u8;
pub const k_ra8_fs_partition_auto: Ra8FsPartitionSel = 0xFF;

pub const Ra8FsLabelLimit = u8;
pub const k_ra8_fs_label_cap: Ra8FsLabelLimit = 12;

pub const Ra8FsBackend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, ?[*]u8) callconv(.c) Ra8Err = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, ?[*]const u8) callconv(.c) Ra8Err = null,
    get_capacity: ?*const fn (?*anyopaque, ?*u64, ?*u32) callconv(.c) Ra8Err = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FsFormatOpts = extern struct {
    type: Ra8FsType = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const Ra8FsMount = extern struct {
    backend: Ra8FsBackend = .{},
    type: Ra8FsType = 0,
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

pub const Ra8FsDirent = extern struct {
    name: [k_ra8_fs_dir_name_cap]u8 = @splat(0),
    size_bytes: u64 = 0,
    attr: u8 = 0,
};

pub const Ra8FsDir = extern struct {
    state: [k_ra8_fs_dir_state_bytes]u8 align(@alignOf(u64)) = @splat(0),
    is_open: bool = false,
};

pub const Ra8FsFile = extern struct {
    mount: ?*Ra8FsMount = null,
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
    mode: Ra8FsMode = 0,
    in_use: u8 = 0,
    no_fat_chain: u8 = 0,
    dirty: u8 = 0,
};

pub const Ra8FsDatetime = extern struct {
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    centisecond: u8 = 0,
};

pub const Ra8FsTimestamp = extern struct {
    value: Ra8FsDatetime = .{},
    valid: bool = false,
    utc_offset_valid: bool = false,
};

pub const Ra8FsStat = extern struct {
    size_bytes: u64 = 0,
    first_cluster: u32 = 0,
    created: Ra8FsTimestamp = .{},
    modified: Ra8FsTimestamp = .{},
    accessed: Ra8FsTimestamp = .{},
    attr: u8 = 0,
    is_directory: bool = false,
};

pub const Ra8FsListdirCb = ?*const fn (?[*:0]const u8, u8, u64, ?*anyopaque) callconv(.c) void;

pub const Ra8FsLock = extern struct {
    acquire: ?*const fn (?*anyopaque) callconv(.c) void = null,
    release: ?*const fn (?*anyopaque) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FsClock = extern struct {
    now: ?*const fn (?*anyopaque, ?*Ra8FsDatetime) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8FsSpace = extern struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
    bytes_per_cluster: u32 = 0,
    total_clusters: u32 = 0,
    free_clusters: u32 = 0,
    used_clusters: u32 = 0,
};

pub const Ra8FsCheckConst = u32;
pub const k_ra8_fs_check_unknown: Ra8FsCheckConst = 0xFFFF_FFFF;

pub const Ra8FsCheckFaultKind = u8;
pub const k_ra8_fs_check_fault_none: Ra8FsCheckFaultKind = 0;
pub const k_ra8_fs_check_fault_bad_fat_value: Ra8FsCheckFaultKind = 1;
pub const k_ra8_fs_check_fault_crosslink: Ra8FsCheckFaultKind = 2;
pub const k_ra8_fs_check_fault_lost_cluster: Ra8FsCheckFaultKind = 3;
pub const k_ra8_fs_check_fault_bad_chain: Ra8FsCheckFaultKind = 4;
pub const k_ra8_fs_check_fault_bad_dir_entry: Ra8FsCheckFaultKind = 5;
pub const k_ra8_fs_check_fault_bad_set_checksum: Ra8FsCheckFaultKind = 6;
pub const k_ra8_fs_check_fault_bad_name_hash: Ra8FsCheckFaultKind = 7;
pub const k_ra8_fs_check_fault_bitmap_ref_unset: Ra8FsCheckFaultKind = 8;
pub const k_ra8_fs_check_fault_free_count_bad: Ra8FsCheckFaultKind = 9;
pub const k_ra8_fs_check_fault_scan_truncated: Ra8FsCheckFaultKind = 10;

pub const Ra8FsCheckFault = extern struct {
    kind: Ra8FsCheckFaultKind = 0,
    cluster: u32 = 0,
    lba: u64 = 0,
    entry_off: u32 = 0,
};

pub const Ra8FsCheckReport = extern struct {
    type: Ra8FsType = 0,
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
    first_fault: Ra8FsCheckFault = .{},
};

pub extern fn ra8_fs_format(backend: ?*const Ra8FsBackend, opts: ?*const Ra8FsFormatOpts) callconv(.c) Ra8Err;
pub extern fn ra8_fs_probe(backend: ?*const Ra8FsBackend, out_type: ?*Ra8FsType) callconv(.c) Ra8Err;
pub extern fn ra8_fs_mount(backend: ?*const Ra8FsBackend, out_handle: ?*?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_fs_mount_partition(backend: ?*const Ra8FsBackend, index: u8, out_handle: ?*?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_fs_unmount(handle: ?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_fs_open(handle: ?*Ra8FsMount, path: ?[*:0]const u8, mode: Ra8FsMode, out_file: ?*?*Ra8FsFile) callconv(.c) Ra8Err;
pub extern fn ra8_fs_close(file: ?*Ra8FsFile) callconv(.c) Ra8Err;
pub extern fn ra8_fs_read(file: ?*Ra8FsFile, buf: ?[*]u8, max_len: u32, got_len: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_fs_write(file: ?*Ra8FsFile, buf: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_fs_write_file(handle: ?*Ra8FsMount, path: ?[*:0]const u8, data: ?[*]const u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_fs_seek(file: ?*Ra8FsFile, offset_bytes: u64) callconv(.c) Ra8Err;
pub extern fn ra8_fs_tell(file: ?*const Ra8FsFile, out_offset: ?*u64) callconv(.c) Ra8Err;
pub extern fn ra8_fs_size(file: ?*const Ra8FsFile, out_bytes: ?*u64) callconv(.c) Ra8Err;
pub extern fn ra8_fs_stat(handle: ?*const Ra8FsMount, path: ?[*:0]const u8, out: ?*Ra8FsStat) callconv(.c) Ra8Err;
pub extern fn ra8_fs_listdir(handle: ?*const Ra8FsMount, path: ?[*:0]const u8, cb: Ra8FsListdirCb, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_fs_dir_open(handle: ?*Ra8FsMount, path: ?[*:0]const u8, directory: ?*Ra8FsDir) callconv(.c) Ra8Err;
pub extern fn ra8_fs_dir_next(directory: ?*Ra8FsDir, out: ?*Ra8FsDirent, out_entry: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_fs_dir_close(directory: ?*Ra8FsDir) callconv(.c) Ra8Err;
pub extern fn ra8_fs_unlink(handle: ?*const Ra8FsMount, path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_fs_rename(handle: ?*const Ra8FsMount, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_fs_mkdir(handle: ?*const Ra8FsMount, path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_fs_rmdir(handle: ?*const Ra8FsMount, path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_fs_set_lock(lock: ?*const Ra8FsLock) callconv(.c) Ra8Err;
pub extern fn ra8_fs_set_clock(clock: ?*const Ra8FsClock) callconv(.c) Ra8Err;
pub extern fn ra8_fs_free_space(handle: ?*const Ra8FsMount, out: ?*Ra8FsSpace) callconv(.c) Ra8Err;
pub extern fn ra8_fs_get_label(handle: ?*const Ra8FsMount, out: ?[*]u8, out_len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_fs_set_label(handle: ?*const Ra8FsMount, label: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_fs_utime(handle: ?*const Ra8FsMount, path: ?[*:0]const u8, create: ?*const Ra8FsDatetime, modify: ?*const Ra8FsDatetime, access: ?*const Ra8FsDatetime) callconv(.c) Ra8Err;
pub extern fn ra8_fs_truncate(file: ?*Ra8FsFile, new_size: u64) callconv(.c) Ra8Err;
pub extern fn ra8_fs_set_attr(handle: ?*const Ra8FsMount, path: ?[*:0]const u8, set_mask: u8, clear_mask: u8) callconv(.c) Ra8Err;
pub extern fn ra8_fs_check(handle: ?*Ra8FsMount, bitmap: ?[*]u8, bitmap_bytes: u32, report: ?*Ra8FsCheckReport) callconv(.c) Ra8Err;

// ---- fw_fs internal symbols (`ra8_fs_fat_internal.h`) ----------------------
pub const Ra8FsBpbOff = u16;
pub const k_bpb_off_bytes_per_sec: Ra8FsBpbOff = 11;
pub const k_bpb_off_sec_per_clus: Ra8FsBpbOff = 13;
pub const k_bpb_off_rsvd_sec_cnt: Ra8FsBpbOff = 14;
pub const k_bpb_off_num_fats: Ra8FsBpbOff = 16;
pub const k_bpb_off_root_ent_cnt: Ra8FsBpbOff = 17;
pub const k_bpb_off_tot_sec_16: Ra8FsBpbOff = 19;
pub const k_bpb_off_fat_sz_16: Ra8FsBpbOff = 22;
pub const k_bpb_off_tot_sec_32: Ra8FsBpbOff = 32;
pub const k_bpb_off_fat_sz_32: Ra8FsBpbOff = 36;
pub const k_bpb_off_root_clus: Ra8FsBpbOff = 44;
pub const k_bpb_off_signature_lo: Ra8FsBpbOff = 510;
pub const k_bpb_off_signature_hi: Ra8FsBpbOff = 511;

pub const Ra8FsDirOff = u8;
pub const k_dir_off_name: Ra8FsDirOff = 0;
pub const k_dir_off_attr: Ra8FsDirOff = 11;
pub const k_dir_off_ntres: Ra8FsDirOff = 12;
pub const k_dir_off_fst_clus_hi: Ra8FsDirOff = 20;
pub const k_dir_off_fst_clus_lo: Ra8FsDirOff = 26;
pub const k_dir_off_file_size: Ra8FsDirOff = 28;
pub const k_dir_name_field_len: Ra8FsDirOff = 11;

pub const Ra8FsDirMarker = u8;
pub const k_dir_marker_free_perm: Ra8FsDirMarker = 0x00;
pub const k_dir_marker_free_used: Ra8FsDirMarker = 0xE5;
pub const k_dir_marker_kanji_e5: Ra8FsDirMarker = 0x05;
pub const k_dir_marker_dot: Ra8FsDirMarker = 0x2E;

pub const Ra8FsSig = u8;
pub const k_bpb_sig_lo: Ra8FsSig = 0x55;
pub const k_bpb_sig_hi: Ra8FsSig = 0xAA;

pub const Ra8FsExfatOff = u16;
pub const k_exfat_strm_off_clus: Ra8FsExfatOff = 0x14;
pub const k_exfat_strm_off_dlen: Ra8FsExfatOff = 0x18;
pub const k_exfat_name_off: Ra8FsExfatOff = 2;

pub const Ra8FsExfatVal = u32;
pub const k_exfat_entry_bytes: Ra8FsExfatVal = 32;
pub const k_exfat_scan_limit: Ra8FsExfatVal = 65536;

pub const Ra8FsCluster = u32;
pub const k_cluster_first_data: Ra8FsCluster = 2;

pub const Ra8FsMisc = u16;
pub const k_max_8_3_name: Ra8FsMisc = 11;
pub const k_filename_base_len: Ra8FsMisc = 8;

pub const Ra8FsLfn = u32;
pub const k_lfn_off_seq: Ra8FsLfn = 0;
pub const k_lfn_off_type: Ra8FsLfn = 12;
pub const k_lfn_off_checksum: Ra8FsLfn = 13;
pub const k_lfn_off_clus_lo: Ra8FsLfn = 26;
pub const k_lfn_seq_last: Ra8FsLfn = 0x40;
pub const k_lfn_utf8_cap: Ra8FsLfn = 742;
pub const k_sfn_csum_high_bit: Ra8FsLfn = 0x80;
pub const k_lfn_write_max: Ra8FsLfn = 247;

pub const Ra8FsNameKind = u8;
pub const k_name_kind_invalid: Ra8FsNameKind = 0;
pub const k_name_kind_short: Ra8FsNameKind = 1;
pub const k_name_kind_long: Ra8FsNameKind = 2;

pub const DirWalk = extern struct {
    is_root_fixed: u8 = 0,
    fixed_remaining: u32 = 0,
    cluster: u32 = 0,
    sector_in_cluster: u32 = 0,
    cur_lba: u64 = 0,
    entry_idx: u32 = 0,
    cluster_hops: u32 = 0,
};

pub const DirLoc = extern struct {
    is_root: u8 = 0,
    cluster: u32 = 0,
};

pub const DirSlot = extern struct {
    w: DirWalk = .{},
    ent: u32 = 0,
};

pub const LfnState = extern struct {
    units: [k_lfn_write_max]u16 = @splat(0),
    checksum: u8 = 0,
    have: u8 = 0,
};

pub const ExfatCursor = extern struct {
    cluster: u32 = 0,
    entry_in_cluster: u32 = 0,
    scanned: u32 = 0,
    contig_end: u32 = 0,
};

pub const Ra8FsFmtGeom = extern struct {
    type: Ra8FsType = 0,
    total_sectors: u64 = 0,
    bytes_per_sector: u32 = 0,
    sectors_per_cluster: u32 = 0,
    reserved_sectors: u32 = 0,
    fat_size_sectors: u32 = 0,
    root_entries: u32 = 0,
    root_sectors: u32 = 0,
    count_of_clusters: u32 = 0,
};

pub extern var fs_scratch: [k_ra8_fs_sector_max]u8;

pub extern fn priv_rd16(p: ?[*]const u8) callconv(.c) u16;
pub extern fn priv_wr16(p: ?[*]u8, v: u16) callconv(.c) void;
pub extern fn priv_wr32(p: ?[*]u8, v: u32) callconv(.c) void;
pub extern fn priv_wr64(p: ?[*]u8, v: u64) callconv(.c) void;
pub extern fn priv_83_to_str(in11: ?[*]const u8, ntres: u8, out13: ?[*]u8) callconv(.c) void;
pub extern fn priv_ascii_upper(ch: u8) callconv(.c) u8;
pub extern fn priv_to_upper(ch: u8) callconv(.c) u8;
pub extern fn priv_path_to_83(path: ?[*:0]const u8, out11: ?[*]u8) callconv(.c) u8;
pub extern fn priv_parse_bpb_into_mount(m: ?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn priv_dir_find_long(m: ?*const Ra8FsMount, loc: ?*const DirLoc, want: ?[*:0]const u8, out_lba: ?*u64, out_entry_off: ?*u32, out_entry: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn priv_dir_walk_next_sector(m: ?*const Ra8FsMount, w: ?*DirWalk, out_eod: ?*u8) callconv(.c) Ra8Err;
pub extern fn priv_dir_find_free_run(m: ?*const Ra8FsMount, loc: ?*const DirLoc, need: u32, out: ?*DirSlot) callconv(.c) Ra8Err;
pub extern fn priv_fat_get(m: ?*const Ra8FsMount, cluster: u32, out_value: ?*u32) callconv(.c) Ra8Err;
pub extern fn priv_fat_set(m: ?*const Ra8FsMount, cluster: u32, value: u32) callconv(.c) Ra8Err;
pub extern fn priv_free_chain(m: ?*const Ra8FsMount, start: u32) callconv(.c) Ra8Err;
pub extern fn priv_fmt_choose_geometry(g: ?*Ra8FsFmtGeom, spc_hint: u32) callconv(.c) Ra8Err;
pub extern fn priv_fmt_clear_region(backend: ?*const Ra8FsBackend, lba: u64, count: u64, bps: u32) callconv(.c) Ra8Err;
pub extern fn priv_lfn_add(s: ?*LfnState, ent: ?[*]const u8) callconv(.c) void;
pub extern fn priv_lfn_units_for(s: ?*const LfnState, name83: ?[*]const u8, out_units: ?*u32) callconv(.c) ?[*]const u16;
pub extern fn priv_lfn_reset(s: ?*LfnState) callconv(.c) void;
pub extern fn priv_name_classify(leaf: ?[*:0]const u8, out_units: ?[*]u16, out_nunits: ?*u32, out83: ?[*]u8, out_ntres: ?*u8) callconv(.c) Ra8FsNameKind;
pub extern fn priv_lfn_alias_basis(leaf: ?[*]const u16, n: u32, tail: u32, out11: ?[*]u8) callconv(.c) void;
pub extern fn priv_sfn_checksum(name83: ?[*]const u8) callconv(.c) u8;
pub extern fn priv_lfn_fill_slot(ent: ?[*]u8, name: ?[*]const u16, nlen: u32, order: u32, is_last: u8, csum: u8) callconv(.c) void;
pub extern fn priv_alloc_state_bind(m: ?*const Ra8FsMount) callconv(.c) void;
pub extern fn priv_alloc_state_release(m: ?*const Ra8FsMount) callconv(.c) void;
pub extern fn priv_alloc_hint_get(m: ?*const Ra8FsMount) callconv(.c) u32;
pub extern fn priv_alloc_hint_set(m: ?*const Ra8FsMount, cluster: u32) callconv(.c) void;
pub extern fn priv_alloc_hint_lower(m: ?*const Ra8FsMount, cluster: u32) callconv(.c) void;
pub extern fn priv_free_count_took(m: ?*const Ra8FsMount, n: u32) callconv(.c) void;
pub extern fn priv_free_count_gave(m: ?*const Ra8FsMount, n: u32) callconv(.c) void;
pub extern fn priv_fsinfo_seed(m: ?*const Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn priv_fsinfo_flush(m: ?*const Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn priv_exfat_bitmap_lba(m: ?*const Ra8FsMount, out_lba: ?*u64) callconv(.c) Ra8Err;
pub extern fn priv_exfat_bmp_switch(m: ?*const Ra8FsMount, lba: u64, loaded: ?*u64, sec: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn priv_exfat_dir_next(m: ?*const Ra8FsMount, cur: ?*ExfatCursor, out: ?*Ra8FsDirent, out_entry: ?*bool) callconv(.c) Ra8Err;
pub extern fn priv_exfat_free_clusters(m: ?*const Ra8FsMount, strm: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn priv_exfat_name_chunk_eq(entry: ?[*]const u8, name: ?[*]const u16, pos: u32, nlen: u32) callconv(.c) u8;
pub extern fn priv_exfat_next_entry(m: ?*const Ra8FsMount, cur: ?*ExfatCursor, out: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn priv_exfat_upcase_unit(unit: u16) callconv(.c) u16;
pub extern fn priv_exfat_upcase_checksum() callconv(.c) u32;
pub extern fn priv_utf8_to_utf16(in: ?[*:0]const u8, out: ?[*]u16, cap: u32, out_units: ?*u32) callconv(.c) Ra8Err;
pub extern fn priv_utf16_to_utf8(in: ?[*]const u16, units: u32, out: ?[*]u8, cap: u32) callconv(.c) Ra8Err;
pub extern fn priv_utf16_ieq(a: ?[*]const u16, an: u32, b: ?[*]const u16, bn: u32) callconv(.c) u8;
pub extern fn priv_utf16_all_ascii(in: ?[*]const u16, units: u32) callconv(.c) u8;

// ---- ra8_io blockdev / fsfmt / vfs -----------------------------------------
pub const Ra8IoBlockSize = u16;
pub const k_ra8_io_block_size_bytes: Ra8IoBlockSize = 512;

pub const Ra8IoEraseValue = u8;
pub const k_ra8_io_erase_value_zero: Ra8IoEraseValue = 0x00;
pub const k_ra8_io_erase_value_ones: Ra8IoEraseValue = 0xFF;

pub const Ra8IoBlockdevCaps = extern struct {
    block_count: u32 = 0,
    erase_unit_blocks: u32 = 0,
    program_size_bytes: u32 = 0,
    logical_block_bytes: u16 = 0,
    erase_value: u8 = 0,
    must_erase_before_write: bool = false,
    read_only: bool = false,
};

pub const Ra8IoBlockdevIface = opaque {};

pub const Ra8IoBlockdev = extern struct {
    iface: ?*const Ra8IoBlockdevIface = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_blockdev_read(bd: ?*const Ra8IoBlockdev, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_write(bd: ?*const Ra8IoBlockdev, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_erase(bd: ?*const Ra8IoBlockdev, lba: u32, count: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_get_caps(bd: ?*const Ra8IoBlockdev, out: ?*Ra8IoBlockdevCaps) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_sync(bd: ?*const Ra8IoBlockdev) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_as_fs_backend(bd: ?*const Ra8IoBlockdev, out: ?*Ra8FsBackend) callconv(.c) Ra8Err;

pub const Ra8IoBlockdevCacheSlot = extern struct {
    lba: u32 = 0,
    last_use: u32 = 0,
    valid: bool = false,
};

pub const Ra8IoBlockdevCacheState = extern struct {
    under: ?*const Ra8IoBlockdev = null,
    data: ?[*]u8 = null,
    slots: ?*Ra8IoBlockdevCacheSlot = null,
    n_slots: u32 = 0,
    clock: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
};

pub extern fn ra8_io_blockdev_cache_init(bd: ?*Ra8IoBlockdev, state: ?*Ra8IoBlockdevCacheState, under: ?*const Ra8IoBlockdev, data: ?[*]u8, slots: ?[*]Ra8IoBlockdevCacheSlot, n_slots: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_cache_stats(state: ?*const Ra8IoBlockdevCacheState, out_hits: ?*u32, out_misses: ?*u32) callconv(.c) Ra8Err;

pub const Ra8IoBlockdevMramFence = usize;
pub const k_ra8_io_mram_scratch_start: Ra8IoBlockdevMramFence = 0x0208_0000;
pub const k_ra8_io_mram_scratch_size: Ra8IoBlockdevMramFence = 0x0008_0000;

pub const Ra8IoBlockdevMramState = extern struct {
    base: usize = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub extern fn ra8_io_blockdev_mram_init(bd: ?*Ra8IoBlockdev, state: ?*Ra8IoBlockdevMramState, base_addr: usize, block_count: u32, read_only: bool) callconv(.c) Ra8Err;

pub const Ra8IoBlockdevRamState = extern struct {
    storage: ?[*]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub extern fn ra8_io_blockdev_ram_init(bd: ?*Ra8IoBlockdev, state: ?*Ra8IoBlockdevRamState, storage: ?[*]u8, block_count: u32, read_only: bool) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_sdhi_init(bd: ?*Ra8IoBlockdev) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_sdram_init(bd: ?*Ra8IoBlockdev, state: ?*Ra8IoBlockdevRamState, block_count: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_blockdev_sdspi_init(bd: ?*Ra8IoBlockdev) callconv(.c) Ra8Err;

pub const Ra8IoBlockdevUsbmscState = extern struct {
    lun: u8 = 0,
};

pub extern fn ra8_io_blockdev_usbmsc_init(bd: ?*Ra8IoBlockdev, state: ?*Ra8IoBlockdevUsbmscState, lun: u8) callconv(.c) Ra8Err;

pub const Ra8IoBlockdevXspiState = extern struct {
    instance: u8 = 0,
    base_off: u32 = 0,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub extern fn ra8_io_blockdev_xspi_init(bd: ?*Ra8IoBlockdev, state: ?*Ra8IoBlockdevXspiState, instance: u8, base_off: u32, block_count: u32, read_only: bool) callconv(.c) Ra8Err;

pub const Ra8IoFsfmtLimits = u8;
pub const k_ra8_io_fsfmt_max: Ra8IoFsfmtLimits = 8;

pub const Ra8IoFsfmtCaps = extern struct {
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

pub const Ra8IoFsfmtProbeFn = ?*const fn (?*const Ra8FsBackend) callconv(.c) bool;
pub const Ra8IoFsfmtMountFn = ?*const fn (?*const Ra8FsBackend, ?*?*anyopaque) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtUnmountFn = ?*const fn (?*anyopaque) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtOpenFn = ?*const fn (?*anyopaque, ?[*:0]const u8, Ra8FsMode, ?*?*anyopaque) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtCloseFn = ?*const fn (?*anyopaque) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtReadFn = ?*const fn (?*anyopaque, ?*anyopaque, u32, ?*u32) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtWriteFn = ?*const fn (?*anyopaque, ?*const anyopaque, u32) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtSeekFn = ?*const fn (?*anyopaque, u64) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtTellFn = ?*const fn (?*const anyopaque, ?*u64) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtSizeFn = ?*const fn (?*const anyopaque, ?*u64) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtSyncFn = ?*const fn (?*anyopaque) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtStatFn = ?*const fn (?*anyopaque, ?[*:0]const u8, ?*Ra8FsStat) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtListdirFn = ?*const fn (?*anyopaque, ?[*:0]const u8, Ra8FsListdirCb, ?*anyopaque) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtDirOpenFn = ?*const fn (?*anyopaque, ?[*:0]const u8, ?*anyopaque, u32) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtDirNextFn = ?*const fn (?*anyopaque, ?*Ra8FsDirent, ?*bool) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtDirCloseFn = ?*const fn (?*anyopaque) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtPathFn = ?*const fn (?*anyopaque, ?[*:0]const u8) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtRenameFn = ?*const fn (?*anyopaque, ?[*:0]const u8, ?[*:0]const u8) callconv(.c) Ra8Err;
pub const Ra8IoFsfmtSpaceFn = ?*const fn (?*anyopaque, ?*Ra8FsSpace) callconv(.c) Ra8Err;

pub const Ra8IoFsfmtOps = extern struct {
    probe: Ra8IoFsfmtProbeFn = null,
    mount: Ra8IoFsfmtMountFn = null,
    unmount: Ra8IoFsfmtUnmountFn = null,
    open: Ra8IoFsfmtOpenFn = null,
    close: Ra8IoFsfmtCloseFn = null,
    read: Ra8IoFsfmtReadFn = null,
    write: Ra8IoFsfmtWriteFn = null,
    seek: Ra8IoFsfmtSeekFn = null,
    tell: Ra8IoFsfmtTellFn = null,
    size: Ra8IoFsfmtSizeFn = null,
    sync: Ra8IoFsfmtSyncFn = null,
    stat: Ra8IoFsfmtStatFn = null,
    listdir: Ra8IoFsfmtListdirFn = null,
    dir_open: Ra8IoFsfmtDirOpenFn = null,
    dir_next: Ra8IoFsfmtDirNextFn = null,
    dir_close: Ra8IoFsfmtDirCloseFn = null,
    unlink: Ra8IoFsfmtPathFn = null,
    rename: Ra8IoFsfmtRenameFn = null,
    mkdir: Ra8IoFsfmtPathFn = null,
    rmdir: Ra8IoFsfmtPathFn = null,
    free_space: Ra8IoFsfmtSpaceFn = null,
};

pub const Ra8IoFsfmt = extern struct {
    name: ?[*:0]const u8 = null,
    caps: Ra8IoFsfmtCaps = .{},
    ops: ?*const Ra8IoFsfmtOps = null,
};

pub extern fn ra8_io_fsfmt_init() callconv(.c) Ra8Err;
pub extern fn ra8_io_fsfmt_register(fmt: ?*const Ra8IoFsfmt) callconv(.c) Ra8Err;
pub extern fn ra8_io_fsfmt_get_builtin(fs_type: Ra8FsType, out: ?*?*const Ra8IoFsfmt) callconv(.c) Ra8Err;
pub extern fn ra8_io_fsfmt_probe(backend: ?*const Ra8FsBackend, out: ?*?*const Ra8IoFsfmt) callconv(.c) Ra8Err;

pub const Ra8IoVfsLimits = u8;
pub const k_ra8_io_vfs_max_mounts: Ra8IoVfsLimits = 4;
pub const k_ra8_io_vfs_max_files: Ra8IoVfsLimits = 4;
pub const k_ra8_io_vfs_name_max: Ra8IoVfsLimits = 16;

pub const Ra8IoVfsFile = opaque {};

pub const Ra8IoVfsDir = extern struct {
    format: ?*const Ra8IoFsfmt = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

pub const Ra8IoVfsStat = extern struct {
    size_bytes: u64 = 0,
    created: Ra8FsTimestamp = .{},
    modified: Ra8FsTimestamp = .{},
    accessed: Ra8FsTimestamp = .{},
    attr: u8 = 0,
    is_directory: bool = false,
    exists: bool = false,
};

pub const VfsSlot = extern struct {
    name: [k_ra8_io_vfs_name_max]u8 = @splat(0),
    format: ?*const Ra8IoFsfmt = null,
    mount_ctx: ?*anyopaque = null,
    owned: bool = false,
    native: bool = false,
    in_use: bool = false,
};

pub extern fn ra8_io_vfs_init() callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_mount(name: ?[*:0]const u8, mount: ?*Ra8FsMount) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_mount_auto(name: ?[*:0]const u8, backend: ?*const Ra8FsBackend) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_unmount(name: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_open(path: ?[*:0]const u8, mode: Ra8FsMode, out_file: ?*?*Ra8FsFile) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_file_open(path: ?[*:0]const u8, mode: Ra8FsMode, out_file: ?*?*Ra8IoVfsFile) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_file_close(file: ?*Ra8IoVfsFile) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_file_read(file: ?*Ra8IoVfsFile, buf: ?*anyopaque, bytes: u32, out_read: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_file_write(file: ?*Ra8IoVfsFile, buf: ?*const anyopaque, bytes: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_file_seek(file: ?*Ra8IoVfsFile, offset_bytes: u64) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_file_tell(file: ?*const Ra8IoVfsFile, out_offset: ?*u64) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_file_size(file: ?*const Ra8IoVfsFile, out_bytes: ?*u64) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_file_sync(file: ?*Ra8IoVfsFile) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_unlink(path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_rename(old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_stat(path: ?[*:0]const u8, out: ?*Ra8IoVfsStat) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_get_caps(name: ?[*:0]const u8, out: ?*Ra8IoFsfmtCaps) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_free_space(name: ?[*:0]const u8, out: ?*Ra8FsSpace) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_listdir(path: ?[*:0]const u8, cb: Ra8FsListdirCb, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_dir_requirements(path: ?[*:0]const u8, out_bytes: ?*u32, out_align: ?*u8, out_max_open: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_dir_open(path: ?[*:0]const u8, directory: ?*Ra8IoVfsDir, workspace: ?*anyopaque, workspace_bytes: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_dir_next(directory: ?*Ra8IoVfsDir, out: ?*Ra8FsDirent, out_entry: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_dir_close(directory: ?*Ra8IoVfsDir) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_mkdir(path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_rmdir(path: ?[*:0]const u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_vfs_init_slot_test(slot: ?*VfsSlot) callconv(.c) Ra8Err;

// ---- fw_ftl (`fw_ftl.h`) ---------------------------------------------------
pub const FwFtlConst = u16;
pub const k_ra8_ftl_unmapped: FwFtlConst = 0xFFFF;
pub const k_ra8_ftl_max_pblocks: FwFtlConst = 0xFFFE;
pub const k_ra8_ftl_min_spare: FwFtlConst = 1;

pub const FwFtlPstate = u8;
pub const k_ra8_ftl_pstate_free: FwFtlPstate = 0;
pub const k_ra8_ftl_pstate_live: FwFtlPstate = 1;
pub const k_ra8_ftl_pstate_stale: FwFtlPstate = 2;

pub const FwFtlMountState = u8;
pub const k_ra8_ftl_mount_cold: FwFtlMountState = 0;
pub const k_ra8_ftl_mount_resumed: FwFtlMountState = 1;

pub const FwFtlPblock = extern struct {
    erase_count: u32 = 0,
    state: u8 = 0,
};

pub const FwFtl = extern struct {
    raw: ?*const Ra8IoBlockdev = null,
    map: ?[*]u16 = null,
    pblocks: ?[*]FwFtlPblock = null,
    scratch: ?[*]u8 = null,
    checkpoint: ?[*]u8 = null,
    ck_bytes: u32 = 0,
    logical_blocks: u32 = 0,
    physical_blocks: u32 = 0,
    reserved_lba: u32 = 0,
    reserved_blocks: u32 = 0,
    erase_value: u8 = 0,
};

pub const FwFtlCfg = extern struct {
    raw: ?*const Ra8IoBlockdev = null,
    map: ?[*]u16 = null,
    pblocks: ?[*]FwFtlPblock = null,
    scratch: ?[*]u8 = null,
    checkpoint: ?[*]u8 = null,
    checkpoint_bytes: u32 = 0,
    logical_blocks: u32 = 0,
    reserved_tail_blocks: u32 = 0,
};

pub fn fw_ftl_init(bd: ?*FwFtl, raw: ?*const Ra8IoBlockdev, map: ?[*]u16, logical_blocks: u32, pblocks: ?[*]FwFtlPblock, physical_blocks: u32, scratch: ?[*]u8) Ra8Err {
    return fw_ftl.fw_ftl_init(@ptrCast(@alignCast(bd)), @ptrCast(@alignCast(raw)), map, logical_blocks, @ptrCast(@alignCast(pblocks)), physical_blocks, scratch);
}
pub fn fw_ftl_as_blockdev(ftl: ?*FwFtl, out: ?*Ra8IoBlockdev) Ra8Err {
    return fw_ftl.fw_ftl_as_blockdev(@ptrCast(@alignCast(ftl)), @ptrCast(@alignCast(out)));
}
pub fn fw_ftl_phys_of(ftl: ?*const FwFtl, lbn: u32, phys_out: ?*u16) Ra8Err {
    return fw_ftl.fw_ftl_phys_of(@ptrCast(@alignCast(ftl)), lbn, phys_out);
}
pub fn fw_ftl_mount(ftl: ?*FwFtl, cfg: ?*const FwFtlCfg, state_out: ?*FwFtlMountState) Ra8Err {
    return fw_ftl.fw_ftl_mount(@ptrCast(@alignCast(ftl)), @ptrCast(@alignCast(cfg)), state_out);
}
pub fn fw_ftl_sync(ftl: ?*FwFtl) Ra8Err {
    return fw_ftl.fw_ftl_sync(@ptrCast(@alignCast(ftl)));
}
pub fn fw_ftl_unmount(ftl: ?*FwFtl) Ra8Err {
    return fw_ftl.fw_ftl_unmount(@ptrCast(@alignCast(ftl)));
}

// ---- Storage HAL drivers (`ra8_sdcard.h`, `ra8_sdhi.h`, `ra8_sdmmc_spi.h`, `ra8_sdramc.h`, `ra8_sram.h`, `ra8_usb_hmsc.h`, `ra8_xspi.h`) ----
pub const Ra8SdhiBusWidth = u8;
pub const k_ra8_sdhi_bus_width_unset: Ra8SdhiBusWidth = 0;
pub const k_ra8_sdhi_bus_width_1bit: Ra8SdhiBusWidth = 1;
pub const k_ra8_sdhi_bus_width_4bit: Ra8SdhiBusWidth = 4;
pub const k_ra8_sdhi_bus_width_8bit: Ra8SdhiBusWidth = 8;

pub const Ra8SdcardCardType = u8;
pub const k_ra8_sdcard_type_unknown: Ra8SdcardCardType = 0;
pub const k_ra8_sdcard_type_sdsc: Ra8SdcardCardType = 1;
pub const k_ra8_sdcard_type_sdhc: Ra8SdcardCardType = 2;
pub const k_ra8_sdcard_type_sdxc: Ra8SdcardCardType = 3;

pub const Ra8SdcardCfg = extern struct {
    instance: u8 = 0,
    bus_width: Ra8SdhiBusWidth = 0,
};

pub extern fn ra8_sdcard_init(cfg: ?*const Ra8SdcardCfg) callconv(.c) Ra8Err;
pub extern fn ra8_sdcard_read_blocks(lba: u32, buf: ?[*]u8, count: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdcard_write_blocks(lba: u32, buf: ?[*]const u8, count: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdcard_get_capacity(out_blocks: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_sdcard_get_type(out_type: ?*Ra8SdcardCardType) callconv(.c) Ra8Err;
pub extern fn ra8_sdcard_deinit() callconv(.c) Ra8Err;

pub const Ra8SdmmcSpiLimits = u16;
pub const k_ra8_sdmmc_spi_block_size: Ra8SdmmcSpiLimits = 512;
pub const k_ra8_sdmmc_spi_cmd_frame_bytes: Ra8SdmmcSpiLimits = 6;
pub const k_ra8_sdmmc_spi_csd_response_len: Ra8SdmmcSpiLimits = 16;

pub const Ra8SdmmcSpiClock = u32;
pub const k_ra8_sdmmc_spi_clock_init_hz: Ra8SdmmcSpiClock = 400_000;
pub const k_ra8_sdmmc_spi_clock_data_hz: Ra8SdmmcSpiClock = 25_000_000;

pub const Ra8SdmmcSpiCardType = u8;
pub const k_ra8_sdmmc_spi_type_unknown: Ra8SdmmcSpiCardType = 0;
pub const k_ra8_sdmmc_spi_type_sdv1: Ra8SdmmcSpiCardType = 1;
pub const k_ra8_sdmmc_spi_type_sdv2: Ra8SdmmcSpiCardType = 2;
pub const k_ra8_sdmmc_spi_type_sdhc: Ra8SdmmcSpiCardType = 3;

pub const Ra8SdmmcSpiSetClockFn = ?*const fn (?*anyopaque, u32) callconv(.c) Ra8Err;
pub const Ra8SdmmcSpiCsFn = ?*const fn (?*anyopaque, bool) callconv(.c) Ra8Err;
pub const Ra8SdmmcSpiXferFn = ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u32) callconv(.c) Ra8Err;

pub const Ra8SdmmcSpiTransport = extern struct {
    set_clock: Ra8SdmmcSpiSetClockFn = null,
    cs: Ra8SdmmcSpiCsFn = null,
    xfer: Ra8SdmmcSpiXferFn = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8SdmmcSpiSciPins = extern struct {
    sck: Ra8PortPin = 0,
    cipo: Ra8PortPin = 0,
    copi: Ra8PortPin = 0,
    cs: Ra8PortPin = 0,
};

pub fn ra8_sdmmc_spi_transport_sci(sci_channel: u8, pclk_hz: u32, pins: ?*const Ra8SdmmcSpiSciPins, out: ?*Ra8SdmmcSpiTransport) Ra8Err {
    return ra8_sdmmc_spi.transportSci(sci_channel, pclk_hz, @ptrCast(@alignCast(pins)), @ptrCast(@alignCast(out)));
}
pub fn ra8_sdmmc_spi_init(transport: ?*const Ra8SdmmcSpiTransport) Ra8Err {
    return ra8_sdmmc_spi.init(@ptrCast(@alignCast(transport)));
}
pub const ra8_sdmmc_spi_deinit = ra8_sdmmc_spi.deinit;
pub const ra8_sdmmc_spi_read_block = ra8_sdmmc_spi.readBlock;
pub const ra8_sdmmc_spi_read_blocks = ra8_sdmmc_spi.readBlocks;
pub const ra8_sdmmc_spi_write_block = ra8_sdmmc_spi.writeBlock;
pub const ra8_sdmmc_spi_write_blocks = ra8_sdmmc_spi.writeBlocks;
pub const ra8_sdmmc_spi_erase_blocks = ra8_sdmmc_spi.eraseBlocks;
pub const ra8_sdmmc_spi_get_capacity = ra8_sdmmc_spi.getCapacity;
pub const ra8_sdmmc_spi_get_card_type = ra8_sdmmc_spi.getCardType;
pub fn ra8_sdmmc_spi_bind_fs_backend(out_backend: ?*Ra8FsBackend) Ra8Err {
    return ra8_sdmmc_spi.bindFsBackend(@ptrCast(@alignCast(out_backend)));
}
pub const ra8_sdmmc_spi_crc7 = ra8_sdmmc_spi.crc7;
pub const ra8_sdmmc_spi_crc16 = ra8_sdmmc_spi.crc16;

pub extern fn ra8_sdramc_init() callconv(.c) Ra8Err;
pub extern fn ra8_sdramc_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_sdramc_set_refresh_interval(sdrfcr: u16) callconv(.c) Ra8Err;
pub extern fn ra8_sdramc_get_status(out_enabled: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_sdramc_enter_stop() callconv(.c) Ra8Err;
pub extern fn ra8_sdramc_exit_stop() callconv(.c) Ra8Err;
pub extern fn ra8_sdramc_enter_self_refresh() callconv(.c) Ra8Err;
pub extern fn ra8_sdramc_exit_self_refresh() callconv(.c) Ra8Err;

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

pub const Ra8SramBankInfo = extern struct {
    bank: u8 = 0,
    data_base: usize = 0,
    data_size: u32 = 0,
    ecc_base: usize = 0,
    ecc_size: u32 = 0,
};

pub const Ra8SramErrorFn = ?*const fn (?*anyopaque, u8, bool, usize) callconv(.c) void;

pub extern fn ra8_sram_init(cfg: ?*const Ra8SramConfig) callconv(.c) Ra8Err;
pub extern fn ra8_sram_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_sram_enter_stop(bank: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sram_exit_stop(bank: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sram_set_mode(bank: u8, cfg: ?*const Ra8SramBankCfg) callconv(.c) Ra8Err;
pub extern fn ra8_sram_set_eccrgn(bank: u8, region: Ra8SramEccrgnSize) callconv(.c) Ra8Err;
pub extern fn ra8_sram_set_wait_state_for_clock(iclk_hz: u32, iclk_max_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sram_get_status(out: ?*Ra8SramStatus) callconv(.c) Ra8Err;
pub extern fn ra8_sram_clear_status(esr_mask: u16) callconv(.c) Ra8Err;
pub extern fn ra8_sram_clear_address(bank: u8, slot: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sram_zero_init_bank(bank: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sram_self_test(bank: u8, probe_offset: u32, inject_two_bit: bool, out_caught: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_sram_get_bank_info(bank: u8, out: ?*Ra8SramBankInfo) callconv(.c) Ra8Err;
pub extern fn ra8_sram_set_security(sa_mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sram_set_ecc_security(non_secure: bool) callconv(.c) Ra8Err;
pub extern fn ra8_sram_set_boundary(bank: u8, offset: u32) callconv(.c) Ra8Err;
pub extern fn ra8_sram_attach_handler(func: Ra8SramErrorFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_sram_attach_bank_handler(bank: u8, func: Ra8SramErrorFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_sram_dispatch(bank: u8, is_2bit: bool, err_addr: usize) callconv(.c) void;
pub extern fn ra8_sram_dispatch_from_esr(out_status: ?*Ra8SramStatus) callconv(.c) u16;

pub const Ra8UsbSpeed = u8;
pub const k_ra8_usb_speed_fs: Ra8UsbSpeed = 0;
pub const k_ra8_usb_speed_hs: Ra8UsbSpeed = 1;

pub extern fn ra8_usb_hmsc_init(speed: Ra8UsbSpeed) callconv(.c) Ra8Err;
pub extern fn ra8_usb_hmsc_close() callconv(.c) Ra8Err;

pub extern fn ra8_xspi_init(instance: u8, mode: Ra8XspiLioMode) callconv(.c) Ra8Err;

// ---- fw_mem (`ra8_vsource.h`) ----------------------------------------------
pub const ra8_vsource_read_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, u32) callconv(.c) Ra8Err;

pub const Ra8VsourceObj = extern struct {
    read: ra8_vsource_read_fn = null,
    ctx: ?*anyopaque = null,
    xip: ?[*]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

pub const Ra8Vsource = extern struct {
    objs: ?*Ra8VsourceObj = null,
    cap: u32 = 0,
    count: u32 = 0,
};

pub extern fn ra8_vsource_init(vs: ?*Ra8Vsource, objs: ?[*]Ra8VsourceObj, cap: u32) callconv(.c) Ra8Err;
pub extern fn ra8_vsource_add_paged(vs: ?*Ra8Vsource, read: ra8_vsource_read_fn, ctx: ?*anyopaque, base: u64, size: u64, out_id: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, frame: ?[*]u8, frame_bytes: u32) callconv(.c) Ra8Err;

// ---- Test file & output pure-Zig helpers (`ra8_test_file*.h`, `ra8_test_output.h`) ----
pub const Ra8TestFileStatus = u8;
pub const k_ra8_test_file_ok: Ra8TestFileStatus = 0;
pub const k_ra8_test_file_invalid: Ra8TestFileStatus = 1;
pub const k_ra8_test_file_short: Ra8TestFileStatus = 4;
pub const k_ra8_test_file_error: Ra8TestFileStatus = 7;

pub const Ra8TestFileResult = extern struct {
    status: Ra8TestFileStatus = 0,
    required: usize = 0,
    supplied: usize = 0,
    transferred: usize = 0,
    os_error: c_int = 0,
    cleanup_error: c_int = 0,
    published: bool = false,
};

pub fn internal_test_file_replace(path: ?[*:0]const u8, bytes: ?*const anyopaque, length: usize) Ra8TestFileResult {
    const p = path orelse return .{ .status = k_ra8_test_file_invalid };
    if (bytes == null and length != 0) {
        return .{ .status = k_ra8_test_file_invalid };
    }
    const open_rc = std.os.linux.open(p, .{ .ACCMODE = .WRONLY, .CREAT = true, .TRUNC = true, .CLOEXEC = true }, 0o644);
    if (std.os.linux.errno(open_rc) != .SUCCESS) {
        return .{ .status = k_ra8_test_file_error };
    }
    const fd: std.posix.fd_t = @intCast(open_rc);
    defer _ = std.os.linux.close(fd);
    var written: usize = 0;
    if (length > 0) {
        const ptr: [*]const u8 = @ptrCast(bytes.?);
        while (written < length) {
            const rc = std.os.linux.write(fd, ptr + written, length - written);
            if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) {
                return .{ .status = k_ra8_test_file_short, .supplied = length, .transferred = written };
            }
            written += rc;
        }
    }
    return .{ .status = k_ra8_test_file_ok, .supplied = length, .transferred = written, .published = true };
}

pub const Ra8TestOutputStatus = u8;
pub const k_ra8_test_output_ok: Ra8TestOutputStatus = 0;
pub const k_ra8_test_output_invalid: Ra8TestOutputStatus = 1;
pub const k_ra8_test_output_error: Ra8TestOutputStatus = 3;

pub const Ra8TestOutputFd = extern struct {
    descriptor: c_int = -1,
};

pub const Ra8TestOutput = extern struct {
    state: ?*Ra8TestOutputFd = null,
    status: Ra8TestOutputStatus = k_ra8_test_output_ok,
    os_error: c_int = 0,
};

pub fn internal_test_output_fd_init(output: ?*Ra8TestOutput, state: ?*Ra8TestOutputFd, descriptor: c_int) bool {
    const out = output orelse return false;
    const st = state orelse return false;
    if (descriptor < 0) return false;
    st.descriptor = descriptor;
    out.state = st;
    out.status = k_ra8_test_output_ok;
    out.os_error = 0;
    return true;
}

pub fn internal_test_output_text(output: ?*Ra8TestOutput, text: ?[*:0]const u8) Ra8TestOutputStatus {
    const out = output orelse return k_ra8_test_output_invalid;
    const t = text orelse {
        out.status = k_ra8_test_output_invalid;
        return out.status;
    };
    const st = out.state orelse {
        out.status = k_ra8_test_output_invalid;
        return out.status;
    };
    if (out.status != k_ra8_test_output_ok) return out.status;
    const slice = std.mem.sliceTo(t, 0);
    var offset: usize = 0;
    while (offset < slice.len) {
        const rc = std.os.linux.write(st.descriptor, slice.ptr + offset, slice.len - offset);
        if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) {
            out.status = k_ra8_test_output_error;
            return out.status;
        }
        offset += rc;
    }
    return k_ra8_test_output_ok;
}

test "storage_api C ABI layout invariants" {
    comptime {
        std.debug.assert(@alignOf(Ra8FsDir) == @alignOf(u64));
        std.debug.assert(@offsetOf(Ra8FsDir, "is_open") == k_ra8_fs_dir_state_bytes);
        std.debug.assert(@sizeOf(Ra8FsDatetime) == 10);
        std.debug.assert(@sizeOf(Ra8FsTimestamp) == 12);
        std.debug.assert(@sizeOf(Ra8SdcardCfg) == 2);
        std.debug.assert(@sizeOf(FwFtlPblock) == 8);
        std.debug.assert(@sizeOf(Ra8IoBlockdev) == 2 * @sizeOf(usize));
        std.debug.assert(@sizeOf(Ra8IoBlockdevCaps) == 20);
        std.debug.assert(@sizeOf(Ra8IoBlockdevUsbmscState) == 1);
    }
}

// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/core/` (19 files) and
//! `tests/if/` (3 files) wired by `tests/zig_host/core_if_host_tests.zig`.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("hal_mocks_common_compat");
const soc = @import("soc_ra8");

// ---- Re-exports from hal_mocks_common_compat -------------------------------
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

pub extern fn ra8_err_to_str(err: ra8_err_t) callconv(.c) [*c]const u8;
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_time_ms = common.ra8_time_ms;
pub const ra8_time_on_tick = common.ra8_time_on_tick;
pub const ra8_mstp_t = common.ra8_mstp_t;

pub const ra8_log_byte_sink_fn_t = common.ra8_log_byte_sink_fn_t;
pub const ra8_log_init = common.ra8_log_init;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;
pub const ra8_log_emit_error = common.ra8_log_emit_error;
pub const ra8_log_emit_warn = common.ra8_log_emit_warn;
pub const ra8_log_emit_info = common.ra8_log_emit_info;
pub const ra8_log_emit_debug = common.ra8_log_emit_debug;
pub const ra8_log_emit_error_val = common.ra8_log_emit_error_val;
pub const ra8_log_emit_warn_val = common.ra8_log_emit_warn_val;
pub const ra8_log_emit_info_val = common.ra8_log_emit_info_val;
pub const ra8_log_emit_debug_val = common.ra8_log_emit_debug_val;
pub const ra8_log_error = common.ra8_log_error;
pub const ra8_log_warn = common.ra8_log_warn;
pub const ra8_log_info = common.ra8_log_info;
pub const ra8_log_debug = common.ra8_log_debug;
pub const ra8_log_error_val = common.ra8_log_error_val;
pub const ra8_log_warn_val = common.ra8_log_warn_val;
pub const ra8_log_info_val = common.ra8_log_info_val;
pub const ra8_log_debug_val = common.ra8_log_debug_val;

pub const k_ra8_board_itcm_size = common.k_ra8_board_itcm_size;
pub const k_ra8_board_dtcm_size = common.k_ra8_board_dtcm_size;

// ---- ra8_device.h & ra8_board_ra8p1.h --------------------------------------
pub const k_ra8_mem_mram_base: usize = 0x0200_0000;
pub const k_ra8_mem_itcm_base: usize = 0x0000_0000;
pub const k_ra8_mem_dtcm_base: usize = 0x2000_0000;
pub const k_ra8_mem_sram_base: usize = 0x2200_0000;
pub const k_ra8_mem_mram_size: u32 = 0x0010_0000;
pub const k_ra8_mem_sram_size: u32 = 0x001A_0000;
pub const k_ra8_mem_itcm_size: u32 = 0x0001_0000;
pub const k_ra8_mem_dtcm_size: u32 = 0x0001_0000;

pub const k_ra8_cap_mram_bytes: u32 = 0x0010_0000;
pub const k_ra8_cap_user_sram_bytes: u32 = 0x001A_0000;
pub const k_ra8_cap_m85_itcm_bytes: u32 = 0x0002_0000;
pub const k_ra8_cap_m85_dtcm_bytes: u32 = 0x0002_0000;
pub const k_ra8_cap_m85_icache_bytes: u32 = 0x0000_4000;
pub const k_ra8_cap_m85_dcache_bytes: u32 = 0x0000_4000;
pub const k_ra8_cap_m33_ctcm_bytes: u32 = 0x0001_0000;
pub const k_ra8_cap_m33_stcm_bytes: u32 = 0x0001_0000;
pub const k_ra8_cap_m33_ccache_bytes: u32 = 0x0000_4000;
pub const k_ra8_cap_m33_scache_bytes: u32 = 0x0000_4000;
pub const k_ra8_cap_sram_island_bytes: u32 = 0x0020_0000;

pub const k_ra8p1_board_cap_m85_itcm_bytes: u32 = 0x0002_0000;
pub const k_ra8p1_board_cap_m85_dtcm_bytes: u32 = 0x0002_0000;
pub const k_ra8p1_board_cap_m33_ctcm_bytes: u32 = 0x0001_0000;
pub const k_ra8p1_board_cap_m33_stcm_bytes: u32 = 0x0001_0000;

// ---- soc_ra8 vreg ----------------------------------------------------------
pub const k_ra8_vreg_dcdc_step_fast_on = soc.vreg.k_ra8_vreg_dcdc_step_fast_on;
pub const k_ra8_vreg_mask_dcdcon = soc.vreg.k_ra8_vreg_mask_dcdcon;
pub const k_ra8_vreg_mask_fst = soc.vreg.k_ra8_vreg_mask_fst;
pub const k_ra8_vreg_mask_lcboost = soc.vreg.k_ra8_vreg_mask_lcboost;
pub const k_ra8_vreg_mask_lvo0e = soc.vreg.k_ra8_vreg_mask_lvo0e;
pub const k_ra8_vreg_mask_lvo1e = soc.vreg.k_ra8_vreg_mask_lvo1e;
pub const k_ra8_vreg_mask_ocpen = soc.vreg.k_ra8_vreg_mask_ocpen;
pub const k_ra8_vreg_mask_pd = soc.vreg.k_ra8_vreg_mask_pd;
pub const k_ra8_vreg_mask_stopza = soc.vreg.k_ra8_vreg_mask_stopza;
pub const ra8_vreg_vccsel_t = soc.vreg.ra8_vreg_vccsel_t;
pub const k_ra8_vreg_vccsel_2v4_to_2v7 = soc.vreg.k_ra8_vreg_vccsel_2v4_to_2v7;
pub const k_ra8_vreg_vccsel_2v7_to_3v0 = soc.vreg.k_ra8_vreg_vccsel_2v7_to_3v0;
pub const k_ra8_vreg_vccsel_3v0_to_3v6 = soc.vreg.k_ra8_vreg_vccsel_3v0_to_3v6;
pub const ra8_vreg_dcdcctl = soc.vreg.ra8_vreg_dcdcctl;
pub const ra8_vreg_lvocr = soc.vreg.ra8_vreg_lvocr;
pub const ra8_vreg_vccsel = soc.vreg.ra8_vreg_vccsel;

// ---- ra8_io streams & blockdev ---------------------------------------------
pub const k_ra8_io_block_size_bytes: u16 = 512;
pub const k_ra8_io_erase_value_zero: u8 = 0x00;
pub const k_ra8_io_erase_value_ones: u8 = 0xFF;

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

pub const ra8_io_blockdev_ram_state_t = extern struct {
    storage: ?[*]u8 = null,
    block_count: u32 = 0,
    read_only: bool = false,
};

pub const ra8_io_stream_iface_t = extern struct {
    write: ?*const fn (?*anyopaque, [*c]const u8, u32, [*c]u32) callconv(.c) ra8_err_t = null,
    flush: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const ra8_io_stream_t = extern struct {
    iface: ?*const ra8_io_stream_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_io_stream_ram_state_t = extern struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

pub const ra8_io_stream_blockdev_state_t = extern struct {
    bd: ?*const ra8_io_blockdev_t = null,
    lba: u32 = 0,
    fill: u32 = 0,
    sector: [k_ra8_io_block_size_bytes]u8 = @splat(0),
};

pub const ra8_io_stream_uart_state_t = extern struct {
    channel: u8 = 0,
};

pub const ra8_io_stream_usbcdc_state_t = extern struct {
    ep_addr: u8 = 0,
};

pub const ra8_io_stream_posix_state_t = extern struct {
    fd: c_int = 0,
};

pub const ra8_io_stream_posix_write_fn_t = ?*const fn (?*anyopaque, c_int, [*c]const u8, u32, [*c]c_int) callconv(.c) i64;

pub extern fn ra8_io_blockdev_ram_init(
    bd: ?*ra8_io_blockdev_t,
    state: ?*ra8_io_blockdev_ram_state_t,
    storage: ?[*]u8,
    block_count: u32,
    read_only: bool,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_blockdev_read(
    bd: ?*const ra8_io_blockdev_t,
    lba: u32,
    count: u32,
    buf: ?[*]u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_bind(
    stream: ?*ra8_io_stream_t,
    iface: ?*const ra8_io_stream_iface_t,
    context: ?*anyopaque,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_write(
    s: ?*ra8_io_stream_t,
    buf: [*c]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_flush(s: ?*ra8_io_stream_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_putc(s: ?*ra8_io_stream_t, ch: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_puts(s: ?*ra8_io_stream_t, str: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_put_u32(s: ?*ra8_io_stream_t, value: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_put_u64(s: ?*ra8_io_stream_t, value: u64) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_put_hex(s: ?*ra8_io_stream_t, value: u32, min_digits: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_ram_init(
    s: ?*ra8_io_stream_t,
    state: ?*ra8_io_stream_ram_state_t,
    buf: ?[*]u8,
    cap: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_ram_used(state: ?*const ra8_io_stream_ram_state_t, out_used: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_blockdev_init(
    s: ?*ra8_io_stream_t,
    state: ?*ra8_io_stream_blockdev_state_t,
    bd: ?*const ra8_io_blockdev_t,
    start_lba: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_uart_init(
    s: ?*ra8_io_stream_t,
    state: ?*ra8_io_stream_uart_state_t,
    channel: u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_usbcdc_init(
    s: ?*ra8_io_stream_t,
    state: ?*ra8_io_stream_usbcdc_state_t,
    ep_addr: u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_stream_posix_init(
    stream: ?*ra8_io_stream_t,
    state: ?*ra8_io_stream_posix_state_t,
    fd: c_int,
) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_io_stream_posix_write_loop(
    fd: c_int,
    bytes: [*c]const u8,
    length: u32,
    out_written: ?*u32,
    writer: ra8_io_stream_posix_write_fn_t,
    writer_context: ?*anyopaque,
) callconv(.c) ra8_err_t;
pub extern fn ra8_io_log_attach(s: ?*ra8_io_stream_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_log_detach() callconv(.c) void;

// ---- fw_keycache / fw_vmem / ra8_vsource -----------------------------------
pub const fw_keycache_evict_t = u8;
pub const k_ra8_keycache_evict_lru: fw_keycache_evict_t = 0;
pub const k_ra8_keycache_evict_slru: fw_keycache_evict_t = 1;

pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) ra8_err_t;

pub const fw_keycache_cell_t = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const fw_keycache_cfg_t = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]fw_keycache_cell_t = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: fw_keycache_render_fn = null,
    render_ctx: ?*anyopaque = null,
    evict: fw_keycache_evict_t = 0,
    protected_pct: u8 = 0,
    hash: fw_keycache_hash_fn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const fw_keycache_t = extern struct {
    cfg: fw_keycache_cfg_t = .{},
    pb_head: i32 = 0,
    pb_tail: i32 = 0,
    pt_head: i32 = 0,
    pt_tail: i32 = 0,
    protected_count: u32 = 0,
    protected_cap: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
};

pub const fw_vmem_loader_fn = ?*const fn (?*anyopaque, u32, u64, [*c]u8, u32) callconv(.c) ra8_err_t;
pub const fw_vmem_frame_t = fw_keycache_cell_t;

pub const fw_vmem_key_t = extern struct {
    object_id: u32 = 0,
    offset: u64 = 0,
};

pub const fw_vmem_cfg_t = extern struct {
    frame_mem: ?[*]u8 = null,
    frame_bytes: u32 = 0,
    frame_count: u32 = 0,
    meta: ?[*]fw_vmem_frame_t = null,
    keys: ?[*]fw_vmem_key_t = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    loader: fw_vmem_loader_fn = null,
    loader_ctx: ?*anyopaque = null,
    protected_pct: u8 = 0,
};

pub const fw_vmem_t = extern struct {
    cfg: fw_vmem_cfg_t = .{},
    kc: fw_keycache_t = .{},
    protected_cap: u32 = 0,
};

pub extern fn fw_vmem_init(vm: ?*fw_vmem_t, cfg: ?*const fw_vmem_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_get(vm: ?*fw_vmem_t, object_id: u32, offset: u64, out_page: ?*?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_put(vm: ?*fw_vmem_t, page: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_prefetch(vm: ?*fw_vmem_t, object_id: u32, offset: u64) callconv(.c) ra8_err_t;
pub extern fn fw_vmem_stats(vm: ?*const fw_vmem_t, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) callconv(.c) ra8_err_t;

pub const ra8_vsource_read_fn = ?*const fn (?*anyopaque, u64, [*c]u8, u32) callconv(.c) ra8_err_t;

pub const ra8_vsource_obj_t = extern struct {
    read: ra8_vsource_read_fn = null,
    ctx: ?*anyopaque = null,
    xip: ?[*]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

pub const ra8_vsource_t = extern struct {
    objs: ?[*]ra8_vsource_obj_t = null,
    cap: u32 = 0,
    count: u32 = 0,
};

pub extern fn ra8_vsource_init(vs: ?*ra8_vsource_t, objs: ?[*]ra8_vsource_obj_t, cap: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_add_paged(
    vs: ?*ra8_vsource_t,
    read_fn: ra8_vsource_read_fn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_add_xip(
    vs: ?*ra8_vsource_t,
    xip_base: ?[*]const u8,
    size: u64,
    out_id: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_loader(
    ctx: ?*anyopaque,
    object_id: u32,
    offset: u64,
    frame: [*c]u8,
    frame_bytes: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_xip_ptr(
    vs: ?*const ra8_vsource_t,
    object_id: u32,
    offset: u64,
    len: u32,
    out_ptr: ?*?[*]const u8,
) callconv(.c) ra8_err_t;

// ---- fw_if_clock / fw_if_pwm / fw_if_timer ---------------------------------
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
    rate_for: ?*const fn (?*anyopaque, fw_clock_module_t, ?*u32) callconv(.c) ra8_err_t = null,
    set_gate: ?*const fn (?*anyopaque, fw_clock_module_t, bool) callconv(.c) ra8_err_t = null,
    has_module: ?*const fn (?*anyopaque, fw_clock_module_t, ?*bool) callconv(.c) ra8_err_t = null,
};

pub const fw_clock_t = extern struct {
    iface: ?*const fw_clock_iface_t = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

pub const fw_clock_ra8_row_t = extern struct {
    domain: ra8_clock_id_t = 0,
    gate: ra8_mstp_t = 0,
    has_domain: bool = false,
    has_gate: bool = false,
};

pub extern fn fw_clock_rate_for(clk: ?*const fw_clock_t, module: fw_clock_module_t, out_hz: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_clock_require(clk: ?*const fw_clock_t, module: fw_clock_module_t, min_hz: u32, out_hz: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_clock_enable(clk: ?*const fw_clock_t, module: fw_clock_module_t) callconv(.c) ra8_err_t;
pub extern fn fw_clock_disable(clk: ?*const fw_clock_t, module: fw_clock_module_t) callconv(.c) ra8_err_t;
pub extern fn fw_clock_has_module(clk: ?*const fw_clock_t, module: fw_clock_module_t, out_present: ?*bool) callconv(.c) ra8_err_t;
pub extern fn fw_clock_ra8_resolve(module: fw_clock_module_t, out_row: ?*fw_clock_ra8_row_t) callconv(.c) ra8_err_t;
pub extern fn fw_clock_ra8_iface() callconv(.c) [*c]const fw_clock_iface_t;
pub extern fn fw_clock_ra8_bind(clk: ?*fw_clock_t) callconv(.c) ra8_err_t;

pub const fw_pwm_duty_t = u32;
pub const K_FW_PWM_DUTY_FULL: u32 = 65536;
pub const fw_pwm_polarity_t = u8;
pub const k_fw_pwm_pol_none: fw_pwm_polarity_t = 0;
pub const k_fw_pwm_pol_active_high: fw_pwm_polarity_t = 1;
pub const k_fw_pwm_pol_active_low: fw_pwm_polarity_t = 2;

pub const k_fw_pwm_ra8_channel_count: u32 = 10;
pub const k_fw_pwm_ra8_counter_bits: u32 = 32;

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
    get_caps: ?*const fn (?*anyopaque, ?*fw_pwm_caps_t) callconv(.c) ra8_err_t = null,
    open: ?*const fn (?*anyopaque, fw_pwm_ch_t, u32, fw_pwm_polarity_t) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque, fw_pwm_ch_t) callconv(.c) ra8_err_t = null,
    start: ?*const fn (?*anyopaque, fw_pwm_ch_t) callconv(.c) ra8_err_t = null,
    stop: ?*const fn (?*anyopaque, fw_pwm_ch_t) callconv(.c) ra8_err_t = null,
    set_period: ?*const fn (?*anyopaque, fw_pwm_ch_t, u32) callconv(.c) ra8_err_t = null,
    set_duty: ?*const fn (?*anyopaque, fw_pwm_ch_t, fw_pwm_duty_t) callconv(.c) ra8_err_t = null,
};

pub const fw_pwm_t = extern struct {
    iface: ?*const fw_pwm_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_pwm_caps_t = .{},
    bound: bool = false,
};

pub extern fn fw_pwm_get_caps(pwm: ?*const fw_pwm_t, out: ?*fw_pwm_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_open(pwm: ?*const fw_pwm_t, ch: fw_pwm_ch_t, period: u32, pol: fw_pwm_polarity_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_close(pwm: ?*const fw_pwm_t, ch: fw_pwm_ch_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_start(pwm: ?*const fw_pwm_t, ch: fw_pwm_ch_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_stop(pwm: ?*const fw_pwm_t, ch: fw_pwm_ch_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_set_period(pwm: ?*const fw_pwm_t, ch: fw_pwm_ch_t, period: u32) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_set_duty(pwm: ?*const fw_pwm_t, ch: fw_pwm_ch_t, duty: fw_pwm_duty_t) callconv(.c) ra8_err_t;
pub extern fn fw_pwm_ra8_bind(pwm: ?*fw_pwm_t) callconv(.c) ra8_err_t;

pub const fw_timer_mode_t = u8;
pub const k_fw_timer_mode_none: fw_timer_mode_t = 0;
pub const k_fw_timer_mode_free_run: fw_timer_mode_t = 1;
pub const k_fw_timer_mode_one_shot: fw_timer_mode_t = 2;
pub const k_fw_timer_mode_capture: fw_timer_mode_t = 3;

pub const k_fw_timer_ra8_channel_count: u32 = 10;
pub const k_fw_timer_ra8_counter_bits: u32 = 32;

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
    get_caps: ?*const fn (?*anyopaque, ?*fw_timer_caps_t) callconv(.c) ra8_err_t = null,
    open: ?*const fn (?*anyopaque, fw_timer_ch_t, fw_timer_mode_t, u32) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque, fw_timer_ch_t) callconv(.c) ra8_err_t = null,
    start: ?*const fn (?*anyopaque, fw_timer_ch_t) callconv(.c) ra8_err_t = null,
    stop: ?*const fn (?*anyopaque, fw_timer_ch_t) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, fw_timer_ch_t, ?*u32) callconv(.c) ra8_err_t = null,
    set_period: ?*const fn (?*anyopaque, fw_timer_ch_t, u32) callconv(.c) ra8_err_t = null,
    capture_read: ?*const fn (?*anyopaque, fw_timer_ch_t, ?*u32) callconv(.c) ra8_err_t = null,
    take_wrap: ?*const fn (?*anyopaque, fw_timer_ch_t, ?*bool) callconv(.c) ra8_err_t = null,
};

pub const fw_timer_t = extern struct {
    iface: ?*const fw_timer_iface_t = null,
    ctx: ?*anyopaque = null,
    caps: fw_timer_caps_t = .{},
    bound: bool = false,
};

pub extern fn fw_timer_get_caps(tmr: ?*const fw_timer_t, out: ?*fw_timer_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_timer_open(tmr: ?*const fw_timer_t, ch: fw_timer_ch_t, mode: fw_timer_mode_t, period: u32) callconv(.c) ra8_err_t;
pub extern fn fw_timer_close(tmr: ?*const fw_timer_t, ch: fw_timer_ch_t) callconv(.c) ra8_err_t;
pub extern fn fw_timer_start(tmr: ?*const fw_timer_t, ch: fw_timer_ch_t) callconv(.c) ra8_err_t;
pub extern fn fw_timer_stop(tmr: ?*const fw_timer_t, ch: fw_timer_ch_t) callconv(.c) ra8_err_t;
pub extern fn fw_timer_read(tmr: ?*const fw_timer_t, ch: fw_timer_ch_t, out_counts: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_timer_set_period(tmr: ?*const fw_timer_t, ch: fw_timer_ch_t, period: u32) callconv(.c) ra8_err_t;
pub extern fn fw_timer_capture_read(tmr: ?*const fw_timer_t, ch: fw_timer_ch_t, out_counts: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_timer_take_wrap(tmr: ?*const fw_timer_t, ch: fw_timer_ch_t, out_wrapped: ?*bool) callconv(.c) ra8_err_t;
pub extern fn fw_timer_ra8_iface() callconv(.c) [*c]const fw_timer_iface_t;
pub extern fn fw_timer_ra8_bind(tmr: ?*fw_timer_t) callconv(.c) ra8_err_t;
pub extern fn fw_timer_ra8_open_capture(ch: fw_timer_ch_t, period: u32, source_mask: u32) callconv(.c) ra8_err_t;

// ---- POSIX constants & syscalls for host core tests ------------------------
pub const mode_t = u32;
pub const off_t = i64;
pub const pid_t = c_int;

pub const STDERR_FILENO: c_int = 2;
pub const F_OK: c_int = 0;

pub const EPERM: c_int = 1;
pub const ENOENT: c_int = 2;
pub const EINTR: c_int = 4;
pub const EIO: c_int = 5;
pub const EBADF: c_int = 9;
pub const EAGAIN: c_int = 11;
pub const EWOULDBLOCK: c_int = EAGAIN;
pub const EACCES: c_int = 13;
pub const EEXIST: c_int = 17;
pub const EINVAL: c_int = 22;
pub const EFBIG: c_int = 27;
pub const ENOSPC: c_int = 28;
pub const EPIPE: c_int = 32;
pub const EOVERFLOW: c_int = 75;
pub const EDQUOT: c_int = 122;

pub const SIGPIPE: c_int = 13;
pub const SIG_IGN: ?*const fn (c_int) callconv(.c) void = @ptrFromInt(1);

pub const O_RDONLY: c_int = 0;
pub const O_WRONLY: c_int = 1;
pub const O_CREAT: c_int = 0x40;
pub const O_EXCL: c_int = 0x80;
pub const O_NONBLOCK: c_int = 0x800;
pub const O_DIRECTORY: c_int = 0x10000;
pub const O_NOFOLLOW: c_int = 0x20000;
pub const O_CLOEXEC: c_int = 0x80000;
pub const AT_SYMLINK_NOFOLLOW: c_int = 0x100;

pub const S_IFMT: mode_t = 0o170000;
pub const S_IFREG: mode_t = 0o100000;

pub const Timespec = extern struct {
    tv_sec: c_long = 0,
    tv_nsec: c_long = 0,
};

pub const struct_stat = extern struct {
    st_dev: u64 = 0,
    st_ino: u64 = 0,
    st_nlink: u64 = 0,
    st_mode: mode_t = 0,
    st_uid: u32 = 0,
    st_gid: u32 = 0,
    __pad0: c_int = 0,
    st_rdev: u64 = 0,
    st_size: off_t = 0,
    st_blksize: c_long = 0,
    st_blocks: c_long = 0,
    st_atim: Timespec = .{},
    st_mtim: Timespec = .{},
    st_ctim: Timespec = .{},
    __glibc_reserved: [3]c_long = @splat(0),
};

comptime {
    if (builtin.target.os.tag == .linux and builtin.target.cpu.arch == .x86_64) {
        if (@sizeOf(struct_stat) != 144) @compileError("struct_stat size mismatch");
        if (@offsetOf(struct_stat, "st_mode") != 24) @compileError("st_mode offset mismatch");
        if (@offsetOf(struct_stat, "st_size") != 48) @compileError("st_size offset mismatch");
        if (@offsetOf(struct_stat, "st_mtim") != 88) @compileError("st_mtim offset mismatch");
        if (@offsetOf(struct_stat, "st_ctim") != 104) @compileError("st_ctim offset mismatch");
    }
}

pub extern fn __errno_location() callconv(.c) *c_int;
pub extern fn open(path: [*c]const u8, flags: c_int, ...) callconv(.c) c_int;
pub extern fn openat(dirfd: c_int, path: [*c]const u8, flags: c_int, ...) callconv(.c) c_int;
pub extern fn fstat(fd: c_int, buf: *struct_stat) callconv(.c) c_int;
pub extern fn fstatat(dirfd: c_int, path: [*c]const u8, buf: *struct_stat, flags: c_int) callconv(.c) c_int;
pub extern fn pread(fd: c_int, buf: ?*anyopaque, count: usize, offset: off_t) callconv(.c) isize;
pub extern fn pwrite(fd: c_int, buf: ?*const anyopaque, count: usize, offset: off_t) callconv(.c) isize;
pub extern fn fsync(fd: c_int) callconv(.c) c_int;
pub extern fn renameat(olddirfd: c_int, oldpath: [*c]const u8, newdirfd: c_int, newpath: [*c]const u8) callconv(.c) c_int;
pub extern fn unlinkat(dirfd: c_int, path: [*c]const u8, flags: c_int) callconv(.c) c_int;
pub extern fn close(fd: c_int) callconv(.c) c_int;
pub extern fn pipe(fds: *[2]c_int) callconv(.c) c_int;
pub extern fn read(fd: c_int, buf: ?*anyopaque, count: usize) callconv(.c) isize;
pub extern fn write(fd: c_int, buf: ?*const anyopaque, count: usize) callconv(.c) isize;
pub extern fn access(path: [*c]const u8, mode: c_int) callconv(.c) c_int;
pub extern fn mkdir(path: [*c]const u8, mode: mode_t) callconv(.c) c_int;
pub extern fn mkdtemp(template: [*c]u8) callconv(.c) [*c]u8;
pub extern fn mkfifo(path: [*c]const u8, mode: mode_t) callconv(.c) c_int;
pub extern fn rmdir(path: [*c]const u8) callconv(.c) c_int;
pub extern fn symlink(target: [*c]const u8, linkpath: [*c]const u8) callconv(.c) c_int;
pub extern fn unlink(path: [*c]const u8) callconv(.c) c_int;
pub extern fn fork() callconv(.c) pid_t;
pub extern fn dup2(oldfd: c_int, newfd: c_int) callconv(.c) c_int;
pub extern fn waitpid(pid: pid_t, status: ?*c_int, options: c_int) callconv(.c) pid_t;
pub extern fn _exit(status: c_int) callconv(.c) noreturn;
pub extern fn exit(status: c_int) callconv(.c) noreturn;
pub extern fn signal(sig: c_int, handler: ?*const fn (c_int) callconv(.c) void) callconv(.c) ?*const fn (c_int) callconv(.c) void;
pub extern fn snprintf(str: [*c]u8, size: usize, format: [*c]const u8, ...) callconv(.c) c_int;

pub inline fn WIFEXITED(status: c_int) bool {
    return (status & 0x7f) == 0;
}
pub inline fn WEXITSTATUS(status: c_int) c_int {
    return (status >> 8) & 0xff;
}

// ---- Pure-Zig port of ra8_test_output.h ------------------------------------
pub const k_ra8_test_output_text_cap: usize = 65535;
pub const k_ra8_test_output_dec_cap: usize = 20;
pub const k_ra8_test_output_hex_cap: usize = 16;
pub const k_ra8_test_output_dec_base: usize = 10;
pub const k_ra8_test_output_hex_base: usize = 16;
pub const k_ra8_test_output_fixed_scale: usize = 100;

pub const ra8_test_output_status_t = u8;
pub const k_ra8_test_output_ok: ra8_test_output_status_t = 0;
pub const k_ra8_test_output_invalid: ra8_test_output_status_t = 1;
pub const k_ra8_test_output_short: ra8_test_output_status_t = 2;
pub const k_ra8_test_output_error: ra8_test_output_status_t = 3;

pub const ra8_test_output_result_t = extern struct {
    status: ra8_test_output_status_t = k_ra8_test_output_ok,
    accepted: usize = 0,
    os_error: c_int = 0,
};

pub const ra8_test_output_write_fn_t = ?*const fn (?*anyopaque, [*c]const u8, usize) callconv(.c) ra8_test_output_result_t;

pub const ra8_test_output_t = extern struct {
    write: ra8_test_output_write_fn_t = null,
    context: ?*anyopaque = null,
    status: ra8_test_output_status_t = k_ra8_test_output_ok,
    os_error: c_int = 0,
};

pub const ra8_test_output_fd_t = extern struct {
    descriptor: c_int = 0,
};

pub fn internal_test_output_init(
    output: ?*ra8_test_output_t,
    write_fn: ra8_test_output_write_fn_t,
    context: ?*anyopaque,
) bool {
    const out = output orelse return false;
    if (write_fn == null or context == null) return false;
    out.write = write_fn;
    out.context = context;
    out.status = k_ra8_test_output_ok;
    out.os_error = 0;
    return true;
}

fn internalTestOutputFdWrite(
    context: ?*anyopaque,
    bytes: [*c]const u8,
    length: usize,
) callconv(.c) ra8_test_output_result_t {
    var result: ra8_test_output_result_t = .{};
    const ctx = context orelse {
        result.status = k_ra8_test_output_invalid;
        return result;
    };
    if (bytes == null and length != 0) {
        result.status = k_ra8_test_output_invalid;
        return result;
    }
    const state: *const ra8_test_output_fd_t = @ptrCast(@alignCast(ctx));
    if (state.descriptor < 0) {
        result.status = k_ra8_test_output_invalid;
        return result;
    }
    if (length == 0) {
        result.status = k_ra8_test_output_ok;
        return result;
    }
    var accepted: isize = -1;
    while (true) {
        accepted = write(state.descriptor, bytes, length);
        if (!(accepted < 0 and __errno_location().* == EINTR)) break;
    }
    if (accepted < 0) {
        result.status = k_ra8_test_output_error;
        result.os_error = __errno_location().*;
        return result;
    }
    if (accepted == 0) {
        result.status = k_ra8_test_output_short;
        return result;
    }
    result.status = k_ra8_test_output_ok;
    result.accepted = @intCast(accepted);
    return result;
}

pub fn internal_test_output_fd_init(
    output: ?*ra8_test_output_t,
    state: ?*ra8_test_output_fd_t,
    descriptor: c_int,
) bool {
    const st = state orelse return false;
    if (output == null or descriptor < 0) return false;
    st.descriptor = descriptor;
    return internal_test_output_init(output, &internalTestOutputFdWrite, st);
}

fn internalTestOutputLatch(
    output: ?*ra8_test_output_t,
    status: ra8_test_output_status_t,
    os_error: c_int,
) ra8_test_output_status_t {
    const out = output orelse return k_ra8_test_output_invalid;
    if (out.status == k_ra8_test_output_ok and status != k_ra8_test_output_ok) {
        out.status = status;
        out.os_error = os_error;
    }
    return out.status;
}

pub fn internal_test_output_write_all(
    output: ?*ra8_test_output_t,
    bytes: [*c]const u8,
    length: usize,
) ra8_test_output_status_t {
    const out = output orelse return k_ra8_test_output_invalid;
    const write_fn = out.write orelse return internalTestOutputLatch(out, k_ra8_test_output_invalid, 0);
    if (bytes == null and length != 0) {
        return internalTestOutputLatch(out, k_ra8_test_output_invalid, 0);
    }
    if (out.status != k_ra8_test_output_ok) return out.status;
    var offset: usize = 0;
    while (offset < length) {
        const remaining = length - offset;
        const result = write_fn(out.context, bytes + offset, remaining);
        if (result.accepted > remaining) {
            return internalTestOutputLatch(out, k_ra8_test_output_invalid, result.os_error);
        }
        if (result.status != k_ra8_test_output_ok) {
            return internalTestOutputLatch(out, result.status, result.os_error);
        }
        if (result.accepted == 0) {
            return internalTestOutputLatch(out, k_ra8_test_output_short, result.os_error);
        }
        offset += result.accepted;
    }
    return k_ra8_test_output_ok;
}

pub fn internal_test_output_text(output: ?*ra8_test_output_t, text: [*c]const u8) ra8_test_output_status_t {
    if (text == null) return internalTestOutputLatch(output, k_ra8_test_output_invalid, 0);
    var length: usize = 0;
    while (length < k_ra8_test_output_text_cap) : (length += 1) {
        if (text[length] == 0) {
            return internal_test_output_write_all(output, text, length);
        }
    }
    return internalTestOutputLatch(output, k_ra8_test_output_invalid, 0);
}

pub fn internal_test_output_u64(output: ?*ra8_test_output_t, value: u64) ra8_test_output_status_t {
    var reversed: [k_ra8_test_output_dec_cap]u8 = undefined;
    var digits: usize = 0;
    var remaining = value;
    while (true) {
        reversed[digits] = @intCast('0' + (remaining % k_ra8_test_output_dec_base));
        remaining /= k_ra8_test_output_dec_base;
        digits += 1;
        if (remaining == 0) break;
    }
    var rendered: [k_ra8_test_output_dec_cap]u8 = undefined;
    for (0..digits) |i| {
        rendered[i] = reversed[digits - 1 - i];
    }
    return internal_test_output_write_all(output, &rendered, digits);
}

pub fn internal_test_output_i64(output: ?*ra8_test_output_t, value: i64) ra8_test_output_status_t {
    var magnitude: u64 = @bitCast(value);
    if (value < 0) {
        const dash: [1]u8 = .{'-'};
        const st = internal_test_output_write_all(output, &dash, 1);
        if (st != k_ra8_test_output_ok) return st;
        magnitude = @as(u64, @intCast(-(value + 1))) + 1;
    }
    return internal_test_output_u64(output, magnitude);
}

pub fn internal_test_output_hex64(
    output: ?*ra8_test_output_t,
    value: u64,
    min_digits: u8,
    uppercase: bool,
) ra8_test_output_status_t {
    if (min_digits == 0 or min_digits > k_ra8_test_output_hex_cap) {
        return internalTestOutputLatch(output, k_ra8_test_output_invalid, 0);
    }
    const digits_lut = if (uppercase) "0123456789ABCDEF" else "0123456789abcdef";
    var reversed: [k_ra8_test_output_hex_cap]u8 = undefined;
    var count: usize = 0;
    var remaining = value;
    while (true) {
        reversed[count] = digits_lut[@intCast(remaining % k_ra8_test_output_hex_base)];
        remaining /= k_ra8_test_output_hex_base;
        count += 1;
        if (remaining == 0) break;
    }
    while (count < min_digits) : (count += 1) {
        reversed[count] = '0';
    }
    var rendered: [k_ra8_test_output_hex_cap]u8 = undefined;
    for (0..count) |i| {
        rendered[i] = reversed[count - 1 - i];
    }
    return internal_test_output_write_all(output, &rendered, count);
}

pub fn internal_test_output_fixed2(output: ?*ra8_test_output_t, hundredths: u64) ra8_test_output_status_t {
    var status = internal_test_output_u64(output, hundredths / k_ra8_test_output_fixed_scale);
    if (status == k_ra8_test_output_ok) {
        const dot: [1]u8 = .{'.'};
        status = internal_test_output_write_all(output, &dot, 1);
    }
    if (status == k_ra8_test_output_ok) {
        const fraction = [2]u8{
            @intCast('0' + ((hundredths / k_ra8_test_output_dec_base) % k_ra8_test_output_dec_base)),
            @intCast('0' + (hundredths % k_ra8_test_output_dec_base)),
        };
        status = internal_test_output_write_all(output, &fraction, fraction.len);
    }
    return status;
}

// ---- Pure-Zig port of unity_minimal.h --------------------------------------
pub const k_unity_minimal_detail_cap: usize = 256;

pub fn internal_test_mark_truncated(detail: [*c]u8, formatted_length: c_int) void {
    if (formatted_length < @as(c_int, @intCast(k_unity_minimal_detail_cap))) return;
    const marker = "...[truncated]";
    const offset = k_unity_minimal_detail_cap - (marker.len + 1);
    @memcpy(detail[offset .. offset + marker.len], marker);
    detail[offset + marker.len] = 0;
}

pub fn internal_test_fail(file: [*c]const u8, line: c_int, detail: [*c]const u8) void {
    var output: ra8_test_output_t = .{};
    var state: ra8_test_output_fd_t = .{};
    if (internal_test_output_fd_init(&output, &state, STDERR_FILENO)) {
        _ = internal_test_output_text(&output, "[FAIL] ");
        _ = internal_test_output_text(&output, file);
        _ = internal_test_output_text(&output, ":");
        _ = internal_test_output_i64(&output, @intCast(line));
        _ = internal_test_output_text(&output, " ");
        _ = internal_test_output_text(&output, detail);
        _ = internal_test_output_text(&output, "\n");
    }
    exit(1);
}

// ---- Pure-Zig port of ra8_test_file.h + ra8_test_file_posix.h --------------
pub const k_ra8_test_file_path_cap: usize = 4096;
pub const k_ra8_test_file_leaf_cap: usize = 240;
pub const k_ra8_test_file_temp_cap: usize = 256;
pub const k_ra8_test_file_retry_limit: usize = 16;
pub const k_ra8_test_file_temp_attempts: usize = 16;

pub const ra8_test_file_status_t = u8;
pub const k_ra8_test_file_ok: ra8_test_file_status_t = 0;
pub const k_ra8_test_file_invalid: ra8_test_file_status_t = 1;
pub const k_ra8_test_file_capacity: ra8_test_file_status_t = 2;
pub const k_ra8_test_file_nonregular: ra8_test_file_status_t = 3;
pub const k_ra8_test_file_short: ra8_test_file_status_t = 4;
pub const k_ra8_test_file_changed: ra8_test_file_status_t = 5;
pub const k_ra8_test_file_collision: ra8_test_file_status_t = 6;
pub const k_ra8_test_file_error: ra8_test_file_status_t = 7;

pub const ra8_test_file_result_t = extern struct {
    status: ra8_test_file_status_t = k_ra8_test_file_ok,
    required: usize = 0,
    supplied: usize = 0,
    transferred: usize = 0,
    os_error: c_int = 0,
    cleanup_error: c_int = 0,
    published: bool = false,
};

pub const ra8_test_file_ops_t = extern struct {
    context: ?*anyopaque = null,
    open_path: ?*const fn (?*anyopaque, [*c]const u8, c_int, mode_t) callconv(.c) c_int = null,
    open_at: ?*const fn (?*anyopaque, c_int, [*c]const u8, c_int, mode_t) callconv(.c) c_int = null,
    stat_fd: ?*const fn (?*anyopaque, c_int, [*c]struct_stat) callconv(.c) c_int = null,
    stat_at: ?*const fn (?*anyopaque, c_int, [*c]const u8, [*c]struct_stat, c_int) callconv(.c) c_int = null,
    read_at: ?*const fn (?*anyopaque, c_int, ?*anyopaque, usize, off_t) callconv(.c) isize = null,
    write_at: ?*const fn (?*anyopaque, c_int, ?*const anyopaque, usize, off_t) callconv(.c) isize = null,
    sync_fd: ?*const fn (?*anyopaque, c_int) callconv(.c) c_int = null,
    rename_at: ?*const fn (?*anyopaque, c_int, [*c]const u8, c_int, [*c]const u8) callconv(.c) c_int = null,
    unlink_at: ?*const fn (?*anyopaque, c_int, [*c]const u8, c_int) callconv(.c) c_int = null,
    close_fd: ?*const fn (?*anyopaque, c_int) callconv(.c) c_int = null,
};

fn tfPathLength(path: [*c]const u8, length: *usize) bool {
    if (path == null) return false;
    var count: usize = 0;
    while (count < k_ra8_test_file_path_cap and path[count] != 0) : (count += 1) {}
    if (count == 0 or count == k_ra8_test_file_path_cap) return false;
    length.* = count;
    return true;
}

fn tfOpsValid(ops_opt: ?*const ra8_test_file_ops_t) bool {
    const ops = ops_opt orelse return false;
    return ops.open_path != null and ops.open_at != null and ops.stat_fd != null and
        ops.stat_at != null and ops.read_at != null and ops.write_at != null and
        ops.sync_fd != null and ops.rename_at != null and ops.unlink_at != null and
        ops.close_fd != null;
}

fn tfFail(result: *ra8_test_file_result_t, status: ra8_test_file_status_t, os_error: c_int) void {
    if (result.status == k_ra8_test_file_ok) {
        result.status = status;
        result.os_error = os_error;
    }
}

fn tfOpen(ops: *const ra8_test_file_ops_t, path: [*c]const u8, flags: c_int, mode: mode_t) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.open_path.?(ops.context, path, flags, mode);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfOpenAt(ops: *const ra8_test_file_ops_t, dir_fd: c_int, path: [*c]const u8, flags: c_int, mode: mode_t) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.open_at.?(ops.context, dir_fd, path, flags, mode);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfStat(ops: *const ra8_test_file_ops_t, descriptor: c_int, status: *struct_stat) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.stat_fd.?(ops.context, descriptor, status);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfStatAt(ops: *const ra8_test_file_ops_t, dir_fd: c_int, path: [*c]const u8, status: *struct_stat, flags: c_int) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.stat_at.?(ops.context, dir_fd, path, status, flags);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfPread(ops: *const ra8_test_file_ops_t, descriptor: c_int, destination: ?*anyopaque, length: usize, offset: off_t) isize {
    var retries: usize = 0;
    while (true) {
        const r = ops.read_at.?(ops.context, descriptor, destination, length, offset);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfPwrite(ops: *const ra8_test_file_ops_t, descriptor: c_int, source: ?*const anyopaque, length: usize, offset: off_t) isize {
    var retries: usize = 0;
    while (true) {
        const r = ops.write_at.?(ops.context, descriptor, source, length, offset);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfSync(ops: *const ra8_test_file_ops_t, descriptor: c_int) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.sync_fd.?(ops.context, descriptor);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfRename(ops: *const ra8_test_file_ops_t, old_dir_fd: c_int, old_path: [*c]const u8, new_dir_fd: c_int, new_path: [*c]const u8) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.rename_at.?(ops.context, old_dir_fd, old_path, new_dir_fd, new_path);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfUnlink(ops: *const ra8_test_file_ops_t, dir_fd: c_int, path: [*c]const u8, flags: c_int) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.unlink_at.?(ops.context, dir_fd, path, flags);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > k_ra8_test_file_retry_limit) return r;
    }
}

fn tfClose(ops: *const ra8_test_file_ops_t, descriptor: c_int, result: *ra8_test_file_result_t) void {
    if (descriptor >= 0 and ops.close_fd.?(ops.context, descriptor) != 0) {
        if (result.status == k_ra8_test_file_ok) {
            result.status = k_ra8_test_file_error;
            result.os_error = __errno_location().*;
        } else if (result.cleanup_error == 0) {
            result.cleanup_error = __errno_location().*;
        }
    }
}

fn tfSameStat(before: *const struct_stat, after: *const struct_stat) bool {
    const same_times = before.st_mtim.tv_sec == after.st_mtim.tv_sec and
        before.st_mtim.tv_nsec == after.st_mtim.tv_nsec and
        before.st_ctim.tv_sec == after.st_ctim.tv_sec and
        before.st_ctim.tv_nsec == after.st_ctim.tv_nsec;
    return before.st_dev == after.st_dev and before.st_ino == after.st_ino and
        before.st_mode == after.st_mode and before.st_size == after.st_size and same_times;
}

fn tfIsReg(mode: mode_t) bool {
    return (mode & S_IFMT) == S_IFREG;
}

fn tfSpansValid(destination: [*c]const u8, staging: [*c]const u8, length: usize) bool {
    if (length == 0) return true;
    if (destination == null or staging == null) return false;
    const dst = @intFromPtr(destination);
    const tmp = @intFromPtr(staging);
    if (length > (std.math.maxInt(usize) - dst) or length > (std.math.maxInt(usize) - tmp)) {
        return false;
    }
    return (dst + length) <= tmp or (tmp + length) <= dst;
}

pub fn internal_ra8_test_file_temp_name(leaf: [*c]const u8, attempt: usize, temporary: [*c]u8) bool {
    if (leaf == null or temporary == null) return false;
    const suffix = ".ra8tmp.";
    const hex = "0123456789abcdef";
    const leaf_len = std.mem.len(@as([*:0]const u8, @ptrCast(leaf)));
    const total = 1 + leaf_len + suffix.len + 1;
    if (attempt >= k_ra8_test_file_temp_attempts or total >= k_ra8_test_file_temp_cap) {
        return false;
    }
    temporary[0] = '.';
    @memcpy(temporary[1 .. 1 + leaf_len], leaf[0..leaf_len]);
    @memcpy(temporary[1 + leaf_len .. 1 + leaf_len + suffix.len], suffix);
    temporary[1 + leaf_len + suffix.len] = hex[attempt & 0x0F];
    temporary[total] = 0;
    return true;
}

fn tfSplit(path: [*c]const u8, parent: [*]u8, leaf: [*]u8) bool {
    var length: usize = 0;
    if (!tfPathLength(path, &length) or path[length - 1] == '/') return false;
    var slash = length;
    while (slash > 0 and path[slash - 1] != '/') : (slash -= 1) {}
    const leaf_length = length - slash;
    if (leaf_length == 0 or leaf_length >= k_ra8_test_file_leaf_cap) return false;
    @memcpy(leaf[0..leaf_length], path[slash .. slash + leaf_length]);
    leaf[leaf_length] = 0;
    if (std.mem.eql(u8, leaf[0..leaf_length], ".") or std.mem.eql(u8, leaf[0..leaf_length], "..")) {
        return false;
    }
    const parent_length: usize = if (slash <= 1) 1 else slash - 1;
    if (slash == 0) {
        parent[0] = '.';
    } else {
        @memcpy(parent[0..parent_length], path[0..parent_length]);
    }
    parent[parent_length] = 0;
    return true;
}

pub fn internal_test_file_read_with_ops(
    ops_opt: ?*const ra8_test_file_ops_t,
    path: [*c]const u8,
    destination: [*c]u8,
    destination_capacity: usize,
    staging: [*c]u8,
    staging_capacity: usize,
) ra8_test_file_result_t {
    var result: ra8_test_file_result_t = .{
        .status = k_ra8_test_file_invalid,
        .supplied = @min(destination_capacity, staging_capacity),
    };
    var path_length: usize = 0;
    if (!tfOpsValid(ops_opt) or !tfPathLength(path, &path_length)) return result;
    const ops = ops_opt.?;
    result.status = k_ra8_test_file_ok;

    const descriptor = tfOpen(ops, path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0);
    if (descriptor < 0) {
        tfFail(&result, k_ra8_test_file_error, __errno_location().*);
        return result;
    }

    var before: struct_stat = .{};
    if (tfStat(ops, descriptor, &before) != 0) {
        tfFail(&result, k_ra8_test_file_error, __errno_location().*);
    } else if (!tfIsReg(before.st_mode)) {
        tfFail(&result, k_ra8_test_file_nonregular, 0);
    } else if (before.st_size < 0) {
        tfFail(&result, k_ra8_test_file_invalid, 0);
    } else {
        result.required = @intCast(before.st_size);
    }

    if (result.status == k_ra8_test_file_ok and result.required > result.supplied) {
        tfFail(&result, k_ra8_test_file_capacity, 0);
    }
    if (result.status == k_ra8_test_file_ok and !tfSpansValid(destination, staging, result.required)) {
        tfFail(&result, k_ra8_test_file_invalid, 0);
    }
    if (result.status == k_ra8_test_file_ok) {
        var offset: usize = 0;
        while (offset < result.required and result.status == k_ra8_test_file_ok) {
            const remaining = result.required - offset;
            const got = tfPread(ops, descriptor, staging + offset, remaining, @intCast(offset));
            if (got < 0) {
                tfFail(&result, k_ra8_test_file_error, __errno_location().*);
            } else if (got == 0) {
                tfFail(&result, k_ra8_test_file_short, 0);
            } else if (@as(usize, @intCast(got)) > remaining) {
                tfFail(&result, k_ra8_test_file_invalid, 0);
            } else {
                offset += @intCast(got);
            }
        }
    }
    if (result.status == k_ra8_test_file_ok) {
        var extra: u8 = 0;
        const got = tfPread(ops, descriptor, &extra, 1, @intCast(result.required));
        if (got < 0) {
            tfFail(&result, k_ra8_test_file_error, __errno_location().*);
        } else if (got != 0) {
            tfFail(&result, k_ra8_test_file_changed, 0);
        }
    }
    if (result.status == k_ra8_test_file_ok or result.status == k_ra8_test_file_capacity) {
        var after: struct_stat = .{};
        if (tfStat(ops, descriptor, &after) != 0) {
            result.status = k_ra8_test_file_error;
            result.os_error = __errno_location().*;
        } else if (!tfSameStat(&before, &after)) {
            result.status = k_ra8_test_file_changed;
            result.os_error = 0;
        }
    }

    tfClose(ops, descriptor, &result);
    if (result.status == k_ra8_test_file_ok and result.required != 0 and destination == null) {
        tfFail(&result, k_ra8_test_file_invalid, 0);
    }
    if (result.status == k_ra8_test_file_ok) {
        if (result.required != 0) {
            @memcpy(destination[0..result.required], staging[0..result.required]);
        }
        result.transferred = result.required;
    }
    return result;
}

pub fn internal_test_file_replace_with_ops(
    ops_opt: ?*const ra8_test_file_ops_t,
    path: [*c]const u8,
    source: [*c]const u8,
    length: usize,
) ra8_test_file_result_t {
    var result: ra8_test_file_result_t = .{
        .status = k_ra8_test_file_invalid,
        .required = length,
        .supplied = length,
    };
    var parent: [k_ra8_test_file_path_cap]u8 = @splat(0);
    var leaf: [k_ra8_test_file_leaf_cap]u8 = @splat(0);
    if (!tfOpsValid(ops_opt) or (source == null and length != 0) or
        length > @as(usize, @intCast(std.math.maxInt(i64))) or
        !tfSplit(path, &parent, &leaf))
    {
        return result;
    }
    const ops = ops_opt.?;
    result.status = k_ra8_test_file_ok;

    const parent_fd = tfOpen(ops, &parent, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW, 0);
    if (parent_fd < 0) {
        tfFail(&result, k_ra8_test_file_error, __errno_location().*);
        return result;
    }

    var dest: struct_stat = .{};
    if (tfStatAt(ops, parent_fd, &leaf, &dest, AT_SYMLINK_NOFOLLOW) == 0) {
        if (!tfIsReg(dest.st_mode)) {
            tfFail(&result, k_ra8_test_file_nonregular, 0);
        }
    } else if (__errno_location().* != ENOENT) {
        tfFail(&result, k_ra8_test_file_error, __errno_location().*);
    }

    var temporary: [k_ra8_test_file_temp_cap]u8 = @splat(0);
    var staged_fd: c_int = -1;
    if (result.status == k_ra8_test_file_ok) {
        var attempt: usize = 0;
        while (attempt < k_ra8_test_file_temp_attempts) : (attempt += 1) {
            if (!internal_ra8_test_file_temp_name(&leaf, attempt, &temporary)) break;
            const fd = tfOpenAt(
                ops,
                parent_fd,
                &temporary,
                O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK,
                0o600,
            );
            if (fd >= 0) {
                staged_fd = fd;
                break;
            }
            if (__errno_location().* != EEXIST) {
                tfFail(&result, k_ra8_test_file_error, __errno_location().*);
                break;
            }
        }
        if (staged_fd < 0 and result.status == k_ra8_test_file_ok) {
            tfFail(&result, k_ra8_test_file_collision, EEXIST);
        }
    }

    if (staged_fd >= 0) {
        var offset: usize = 0;
        while (offset < length and result.status == k_ra8_test_file_ok) {
            const remaining = length - offset;
            const wrote = tfPwrite(ops, staged_fd, source + offset, remaining, @intCast(offset));
            if (wrote < 0) {
                tfFail(&result, k_ra8_test_file_error, __errno_location().*);
            } else if (wrote == 0) {
                tfFail(&result, k_ra8_test_file_short, 0);
            } else if (@as(usize, @intCast(wrote)) > remaining) {
                tfFail(&result, k_ra8_test_file_invalid, 0);
            } else {
                offset += @intCast(wrote);
            }
        }
        var staged: struct_stat = .{};
        if (result.status == k_ra8_test_file_ok and tfStat(ops, staged_fd, &staged) != 0) {
            tfFail(&result, k_ra8_test_file_error, __errno_location().*);
        } else if (result.status == k_ra8_test_file_ok and
            (!tfIsReg(staged.st_mode) or staged.st_size < 0 or @as(usize, @intCast(staged.st_size)) != length))
        {
            tfFail(&result, k_ra8_test_file_short, 0);
        }
        if (result.status == k_ra8_test_file_ok and tfSync(ops, staged_fd) != 0) {
            tfFail(&result, k_ra8_test_file_error, __errno_location().*);
        }
        tfClose(ops, staged_fd, &result);
    }

    if (result.status == k_ra8_test_file_ok) {
        if (tfRename(ops, parent_fd, &temporary, parent_fd, &leaf) != 0) {
            tfFail(&result, k_ra8_test_file_error, __errno_location().*);
        } else {
            result.published = true;
            result.transferred = length;
        }
    }

    if (!result.published and staged_fd >= 0) {
        if (temporary[0] != 0 and tfUnlink(ops, parent_fd, &temporary, 0) != 0 and result.cleanup_error == 0) {
            result.cleanup_error = __errno_location().*;
        }
    } else if (tfSync(ops, parent_fd) != 0) {
        tfFail(&result, k_ra8_test_file_error, __errno_location().*);
    }

    tfClose(ops, parent_fd, &result);
    return result;
}

fn tfPosixOpen(_: ?*anyopaque, path: [*c]const u8, flags: c_int, mode: mode_t) callconv(.c) c_int {
    return open(path, flags, mode);
}
fn tfPosixOpenAt(_: ?*anyopaque, dir_fd: c_int, path: [*c]const u8, flags: c_int, mode: mode_t) callconv(.c) c_int {
    return openat(dir_fd, path, flags, mode);
}
fn tfPosixStat(_: ?*anyopaque, descriptor: c_int, status: [*c]struct_stat) callconv(.c) c_int {
    return fstat(descriptor, @ptrCast(status));
}
fn tfPosixStatAt(_: ?*anyopaque, dir_fd: c_int, path: [*c]const u8, status: [*c]struct_stat, flags: c_int) callconv(.c) c_int {
    return fstatat(dir_fd, path, @ptrCast(status), flags);
}
fn tfPosixPread(_: ?*anyopaque, descriptor: c_int, destination: ?*anyopaque, length: usize, offset: off_t) callconv(.c) isize {
    return pread(descriptor, destination, length, offset);
}
fn tfPosixPwrite(_: ?*anyopaque, descriptor: c_int, source: ?*const anyopaque, length: usize, offset: off_t) callconv(.c) isize {
    return pwrite(descriptor, source, length, offset);
}
fn tfPosixSync(_: ?*anyopaque, descriptor: c_int) callconv(.c) c_int {
    return fsync(descriptor);
}
fn tfPosixRename(_: ?*anyopaque, old_dir_fd: c_int, old_path: [*c]const u8, new_dir_fd: c_int, new_path: [*c]const u8) callconv(.c) c_int {
    return renameat(old_dir_fd, old_path, new_dir_fd, new_path);
}
fn tfPosixUnlink(_: ?*anyopaque, dir_fd: c_int, path: [*c]const u8, flags: c_int) callconv(.c) c_int {
    return unlinkat(dir_fd, path, flags);
}
fn tfPosixClose(_: ?*anyopaque, descriptor: c_int) callconv(.c) c_int {
    return close(descriptor);
}

fn tfPosixOps() ra8_test_file_ops_t {
    return .{
        .context = null,
        .open_path = &tfPosixOpen,
        .open_at = &tfPosixOpenAt,
        .stat_fd = &tfPosixStat,
        .stat_at = &tfPosixStatAt,
        .read_at = &tfPosixPread,
        .write_at = &tfPosixPwrite,
        .sync_fd = &tfPosixSync,
        .rename_at = &tfPosixRename,
        .unlink_at = &tfPosixUnlink,
        .close_fd = &tfPosixClose,
    };
}

pub fn internal_test_file_read(
    path: [*c]const u8,
    destination: [*c]u8,
    destination_capacity: usize,
    staging: [*c]u8,
    staging_capacity: usize,
) ra8_test_file_result_t {
    const ops = tfPosixOps();
    return internal_test_file_read_with_ops(&ops, path, destination, destination_capacity, staging, staging_capacity);
}

pub fn internal_test_file_replace(
    path: [*c]const u8,
    source: [*c]const u8,
    length: usize,
) ra8_test_file_result_t {
    const ops = tfPosixOps();
    return internal_test_file_replace_with_ops(&ops, path, source, length);
}

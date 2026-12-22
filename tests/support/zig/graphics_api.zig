// FILE-SIZE-OK: pure-Zig test ABI compatibility definitions migrated from deleted C headers
//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/graphics/tests/*.zig`.
//! Replaces per-suite `translate-c` header shims with direct `ra8_regs`,
//! `host_common_api`, `fw_epub`, `fw_reflow`, and C-ABI `extern` declarations
//! verified against the C headers and Zig `export fn` implementations.

const std = @import("std");
const common = @import("host_common_api");
const soc = @import("ra8_regs");
const fw_epub = @import("fw_epub");
const fw_reflow = @import("fw_reflow");

// ---- C standard limits -----------------------------------------------------
pub const INT_MAX: c_int = std.math.maxInt(c_int);
pub const SIZE_MAX: usize = std.math.maxInt(usize);

// ---- fw_core.err (via host_common_api) ------------------------------------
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

// ---- Host fake MMAP / MMIO / MSTP / Log (via host_common_api) -------------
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
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

pub const ra8_log_byte_sink_fn_t = common.ra8_log_byte_sink_fn_t;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;

// ---- Board memmap & panel timing (ra8_board_ek_ra8d2) ----------------------
pub const k_ra8_board_sdram_base: usize = 0x68000000;

pub const ra8_glcdc_timing_t = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const s_ra8_panel_ek_ra8d2_timing: ra8_glcdc_timing_t = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

// ---- SoC DRW registers & HAL (`ra8_regs.drw`, `ra8_drw.h`) ------------------
pub const ra8_drw_off_t = soc.drw.ra8_drw_off_t;
pub const k_ra8_drw_off_color1 = soc.drw.k_ra8_drw_off_color1;
pub const k_ra8_drw_off_lustart = soc.drw.k_ra8_drw_off_lustart;
pub const k_ra8_drw_off_lvstarti = soc.drw.k_ra8_drw_off_lvstarti;
pub const k_ra8_drw_off_lvyaddi = soc.drw.k_ra8_drw_off_lvyaddi;
pub const ra8_drw_writeformat_t = soc.drw.ra8_drw_writeformat_t;
pub const k_ra8_drw_writefmt_rgb565 = soc.drw.k_ra8_drw_writefmt_rgb565;
pub const ra8_drw_reg32 = soc.drw.ra8_drw_reg32;

pub const ra8_drw_config_t = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: ra8_drw_writeformat_t = 0,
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

pub extern fn ra8_drw_init(cfg: [*c]const ra8_drw_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_drw_fill_rect(rect: [*c]const ra8_drw_rect_t) callconv(.c) ra8_err_t;

// ---- SoC SPI registers, HAL, and IO bus (`ra8_regs.spi`, `ra8_spi.h`) -------
pub const r_spi_regs_t = soc.spi.r_spi_regs_t;
pub const k_ra8_spsr_mask_sprf = soc.spi.k_ra8_spsr_mask_sprf;
pub const k_ra8_spsr_mask_sptef = soc.spi.k_ra8_spsr_mask_sptef;

pub inline fn ra8_spi(channel: u8) [*c]volatile r_spi_regs_t {
    return @ptrCast(soc.spi.ra8_spi(channel));
}

pub const ra8_spi_mode_t = u8;
pub const k_ra8_spi_mode_0: ra8_spi_mode_t = 0;
pub const k_ra8_spi_mode_1: ra8_spi_mode_t = 1;
pub const k_ra8_spi_mode_2: ra8_spi_mode_t = 2;
pub const k_ra8_spi_mode_3: ra8_spi_mode_t = 3;

pub const ra8_spi_cfg_t = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: ra8_spi_mode_t = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub extern fn ra8_spi_init(channel: u8, cfg: [*c]const ra8_spi_cfg_t) callconv(.c) ra8_err_t;

pub const ra8_spi_bus_ops_t = extern struct {
    xfer8: ?*const fn (?*anyopaque, u8, [*c]u8) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_io_spi_bus_iface_t = opaque {};
pub const ra8_io_spi_bus_t = extern struct {
    iface: ?*const ra8_io_spi_bus_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_spi_bus_as_ops(bus: [*c]const ra8_io_spi_bus_t, out: [*c]ra8_spi_bus_ops_t) callconv(.c) ra8_err_t;

// ---- SoC I3C-I2C registers, HAL, IO bus, and Touch (`ra8_touch.h`) ---------
pub const r_i3c_i2c_regs_t = soc.i3c_i2c.r_i3c_i2c_regs_t;
pub const k_ra8_i3c_i2c_msk_bcst_bfref = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;
pub const k_ra8_i3c_i2c_msk_ntst_rdbff0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
pub const k_ra8_i3c_i2c_msk_ntst_tdbef0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0;

pub inline fn i3c_i2c_regs(channel: u8) [*c]volatile r_i3c_i2c_regs_t {
    return @ptrCast(soc.i3c_i2c.i3c_i2c_regs(channel));
}

pub const ra8_i3c_mode_t = u8;
pub const k_ra8_i3c_mode_native: ra8_i3c_mode_t = 0;
pub const k_ra8_i3c_mode_i2c: ra8_i3c_mode_t = 1;

pub const ra8_i3c_cfg_t = extern struct {
    mode: ra8_i3c_mode_t = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub extern fn ra8_i3c_init(channel: u8, cfg: [*c]const ra8_i3c_cfg_t) callconv(.c) ra8_err_t;

pub const ra8_i2c_bus_ops_t = extern struct {
    write: ?*const fn (?*anyopaque, u8, [*c]const u8, u32, bool) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, u8, [*c]u8, u32) callconv(.c) ra8_err_t = null,
    transfer: ?*const fn (?*anyopaque, u8, [*c]const u8, u32, [*c]u8, u32) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_io_i2c_bus_iface_t = opaque {};
pub const ra8_io_i2c_bus_t = extern struct {
    iface: ?*const ra8_io_i2c_bus_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_i2c_bus_as_ops(bus: [*c]const ra8_io_i2c_bus_t, out: [*c]ra8_i2c_bus_ops_t) callconv(.c) ra8_err_t;

pub const k_ra8_touch_gt911_addr_high = soc.touch_gt911.k_ra8_touch_gt911_addr_high;
pub const k_ra8_touch_gt911_addr_low = soc.touch_gt911.k_ra8_touch_gt911_addr_low;
pub const k_ra8_touch_gt911_max_points = soc.touch_gt911.k_ra8_touch_gt911_max_points;
pub const k_ra8_touch_gt911_point_bytes = soc.touch_gt911.k_ra8_touch_gt911_point_bytes;
pub const k_ra8_touch_gt911_point_off_reserved = soc.touch_gt911.k_ra8_touch_gt911_point_off_reserved;
pub const k_ra8_touch_gt911_point_off_size_lsb = soc.touch_gt911.k_ra8_touch_gt911_point_off_size_lsb;
pub const k_ra8_touch_gt911_point_off_track = soc.touch_gt911.k_ra8_touch_gt911_point_off_track;
pub const k_ra8_touch_gt911_point_off_x_lsb = soc.touch_gt911.k_ra8_touch_gt911_point_off_x_lsb;
pub const k_ra8_touch_gt911_point_off_y_lsb = soc.touch_gt911.k_ra8_touch_gt911_point_off_y_lsb;
pub const k_ra8_touch_gt911_reg_product = soc.touch_gt911.k_ra8_touch_gt911_reg_product;
pub const k_ra8_touch_gt911_reg_ptr_bytes = soc.touch_gt911.k_ra8_touch_gt911_reg_ptr_bytes;
pub const k_ra8_touch_gt911_reg_status = soc.touch_gt911.k_ra8_touch_gt911_reg_status;

pub const ra8_touch_limits_t = u8;
pub const k_ra8_touch_max_points: ra8_touch_limits_t = 5;
pub const k_ra8_touch_irq_pin_unset: ra8_touch_limits_t = 32;

pub const ra8_touch_point_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

pub const ra8_touch_cfg_t = extern struct {
    bus: ra8_i2c_bus_ops_t = .{},
    target_7b: u8 = 0,
    irq_pin: u8 = 0,
    max_points: u8 = 0,
};

pub const ra8_touch_event_fn_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_touch_open(cfg: [*c]const ra8_touch_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_touch_close() callconv(.c) ra8_err_t;
pub extern fn ra8_touch_attach_handler(fn_cb: ra8_touch_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_touch_dispatch_irq() callconv(.c) void;
pub extern fn ra8_touch_read(out_points: [*c]ra8_touch_point_t, max_count: u8, got_count: [*c]u8) callconv(.c) ra8_err_t;
pub extern fn ra8_touch_calibrate() callconv(.c) ra8_err_t;
pub extern fn ra8_touch_test_decode(
    raw: [*c]const u8,
    n_points: u8,
    out_points: [*c]ra8_touch_point_t,
    max_count: u8,
    got_count: [*c]u8,
) callconv(.c) ra8_err_t;

// ---- SoC VIN registers (`ra8_regs.vin`) -------------------------------------
pub const ra8_vin_reg32 = soc.vin.ra8_vin_reg32;
pub const k_ra8_vin_clp_default = soc.vin.k_ra8_vin_clp_default;
pub const k_ra8_vin_csce1_round = soc.vin.k_ra8_vin_csce1_round;
pub const k_ra8_vin_csce1_ymul2 = soc.vin.k_ra8_vin_csce1_ymul2;
pub const k_ra8_vin_csce2_csub2 = soc.vin.k_ra8_vin_csce2_csub2;
pub const k_ra8_vin_csce2_ysub2 = soc.vin.k_ra8_vin_csce2_ysub2;
pub const k_ra8_vin_csce_mul_hi = soc.vin.k_ra8_vin_csce_mul_hi;
pub const k_ra8_vin_csce_mul_lo = soc.vin.k_ra8_vin_csce_mul_lo;
pub const k_ra8_vin_csi_dt_rgb888 = soc.vin.k_ra8_vin_csi_dt_rgb888;
pub const k_ra8_vin_csi_ifmd_des0 = soc.vin.k_ra8_vin_csi_ifmd_des0;
pub const k_ra8_vin_csi_ifmd_dt = soc.vin.k_ra8_vin_csi_ifmd_dt;
pub const k_ra8_vin_csi_ifmd_vc_sel = soc.vin.k_ra8_vin_csi_ifmd_vc_sel;
pub const k_ra8_vin_csifld_fld_en = soc.vin.k_ra8_vin_csifld_fld_en;
pub const k_ra8_vin_csifld_fld_num = soc.vin.k_ra8_vin_csifld_fld_num;
pub const k_ra8_vin_csifld_fld_sel = soc.vin.k_ra8_vin_csifld_fld_sel;
pub const k_ra8_vin_dc_ordered_2 = soc.vin.k_ra8_vin_dc_ordered_2;
pub const k_ra8_vin_dmr_a8bit = soc.vin.k_ra8_vin_dmr_a8bit;
pub const k_ra8_vin_dmr_abit = soc.vin.k_ra8_vin_dmr_abit;
pub const k_ra8_vin_dmr_bpsm = soc.vin.k_ra8_vin_dmr_bpsm;
pub const k_ra8_vin_dmr_dtmd = soc.vin.k_ra8_vin_dmr_dtmd;
pub const k_ra8_vin_dmr_exrgb = soc.vin.k_ra8_vin_dmr_exrgb;
pub const k_ra8_vin_dmr_yc_thr = soc.vin.k_ra8_vin_dmr_yc_thr;
pub const k_ra8_vin_dmr_ymode = soc.vin.k_ra8_vin_dmr_ymode;
pub const k_ra8_vin_dtmd_yc_separated = soc.vin.k_ra8_vin_dtmd_yc_separated;
pub const k_ra8_vin_fc_cc = soc.vin.k_ra8_vin_fc_cc;
pub const k_ra8_vin_im_even_only = soc.vin.k_ra8_vin_im_even_only;
pub const k_ra8_vin_im_odd_even = soc.vin.k_ra8_vin_im_odd_even;
pub const k_ra8_vin_int_axi_err = soc.vin.k_ra8_vin_int_axi_err;
pub const k_ra8_vin_int_eof = soc.vin.k_ra8_vin_int_eof;
pub const k_ra8_vin_int_fme = soc.vin.k_ra8_vin_int_fme;
pub const k_ra8_vin_int_fos = soc.vin.k_ra8_vin_int_fos;
pub const k_ra8_vin_lutd_ltydt = soc.vin.k_ra8_vin_lutd_ltydt;
pub const k_ra8_vin_lutp_ltypr = soc.vin.k_ra8_vin_lutp_ltypr;
pub const k_ra8_vin_mc_bps = soc.vin.k_ra8_vin_mc_bps;
pub const k_ra8_vin_mc_dc = soc.vin.k_ra8_vin_mc_dc;
pub const k_ra8_vin_mc_dc2 = soc.vin.k_ra8_vin_mc_dc2;
pub const k_ra8_vin_mc_im = soc.vin.k_ra8_vin_mc_im;
pub const k_ra8_vin_mc_inf = soc.vin.k_ra8_vin_mc_inf;
pub const k_ra8_vin_mc_lute = soc.vin.k_ra8_vin_mc_lute;
pub const k_ra8_vin_mc_me = soc.vin.k_ra8_vin_mc_me;
pub const k_ra8_vin_mc_scle = soc.vin.k_ra8_vin_mc_scle;
pub const k_ra8_vin_mc_yuv444 = soc.vin.k_ra8_vin_mc_yuv444;
pub const k_ra8_vin_ms_av = soc.vin.k_ra8_vin_ms_av;
pub const k_ra8_vin_ms_ca = soc.vin.k_ra8_vin_ms_ca;
pub const k_ra8_vin_mtcstop_req = soc.vin.k_ra8_vin_mtcstop_req;
pub const k_ra8_vin_off_cbccr1 = soc.vin.k_ra8_vin_off_cbccr1;
pub const k_ra8_vin_off_crccr1 = soc.vin.k_ra8_vin_off_crccr1;
pub const k_ra8_vin_off_csce1 = soc.vin.k_ra8_vin_off_csce1;
pub const k_ra8_vin_off_csce2 = soc.vin.k_ra8_vin_off_csce2;
pub const k_ra8_vin_off_csce3 = soc.vin.k_ra8_vin_off_csce3;
pub const k_ra8_vin_off_csi_ifmd = soc.vin.k_ra8_vin_off_csi_ifmd;
pub const k_ra8_vin_off_csifld = soc.vin.k_ra8_vin_off_csifld;
pub const k_ra8_vin_off_dmr = soc.vin.k_ra8_vin_off_dmr;
pub const k_ra8_vin_off_elprc = soc.vin.k_ra8_vin_off_elprc;
pub const k_ra8_vin_off_epprc = soc.vin.k_ra8_vin_off_epprc;
pub const k_ra8_vin_off_fc = soc.vin.k_ra8_vin_off_fc;
pub const k_ra8_vin_off_ie = soc.vin.k_ra8_vin_off_ie;
pub const k_ra8_vin_off_ints = soc.vin.k_ra8_vin_off_ints;
pub const k_ra8_vin_off_is = soc.vin.k_ra8_vin_off_is;
pub const k_ra8_vin_off_lc = soc.vin.k_ra8_vin_off_lc;
pub const k_ra8_vin_off_lutd = soc.vin.k_ra8_vin_off_lutd;
pub const k_ra8_vin_off_lutp = soc.vin.k_ra8_vin_off_lutp;
pub const k_ra8_vin_off_mb1 = soc.vin.k_ra8_vin_off_mb1;
pub const k_ra8_vin_off_mb2 = soc.vin.k_ra8_vin_off_mb2;
pub const k_ra8_vin_off_mb3 = soc.vin.k_ra8_vin_off_mb3;
pub const k_ra8_vin_off_mc = soc.vin.k_ra8_vin_off_mc;
pub const k_ra8_vin_off_ms = soc.vin.k_ra8_vin_off_ms;
pub const k_ra8_vin_off_mtcstop = soc.vin.k_ra8_vin_off_mtcstop;
pub const k_ra8_vin_off_si = soc.vin.k_ra8_vin_off_si;
pub const k_ra8_vin_off_slprc = soc.vin.k_ra8_vin_off_slprc;
pub const k_ra8_vin_off_spprc = soc.vin.k_ra8_vin_off_spprc;
pub const k_ra8_vin_off_uds_clip_size = soc.vin.k_ra8_vin_off_uds_clip_size;
pub const k_ra8_vin_off_uds_ctrl = soc.vin.k_ra8_vin_off_uds_ctrl;
pub const k_ra8_vin_off_uds_pass_bwidth = soc.vin.k_ra8_vin_off_uds_pass_bwidth;
pub const k_ra8_vin_off_uds_scale = soc.vin.k_ra8_vin_off_uds_scale;
pub const k_ra8_vin_off_uvaof = soc.vin.k_ra8_vin_off_uvaof;
pub const k_ra8_vin_off_yccr1 = soc.vin.k_ra8_vin_off_yccr1;
pub const k_ra8_vin_off_yccr2 = soc.vin.k_ra8_vin_off_yccr2;
pub const k_ra8_vin_off_yccr3 = soc.vin.k_ra8_vin_off_yccr3;
pub const k_ra8_vin_uds_bwidth_h = soc.vin.k_ra8_vin_uds_bwidth_h;
pub const k_ra8_vin_uds_bwidth_v = soc.vin.k_ra8_vin_uds_bwidth_v;
pub const k_ra8_vin_uds_clip_h = soc.vin.k_ra8_vin_uds_clip_h;
pub const k_ra8_vin_uds_clip_v = soc.vin.k_ra8_vin_uds_clip_v;
pub const k_ra8_vin_uds_ctrl_amd = soc.vin.k_ra8_vin_uds_ctrl_amd;
pub const k_ra8_vin_uds_ctrl_bc = soc.vin.k_ra8_vin_uds_ctrl_bc;
pub const k_ra8_vin_uds_ctrl_bladv = soc.vin.k_ra8_vin_uds_ctrl_bladv;
pub const k_ra8_vin_uds_ctrl_ne_bcb = soc.vin.k_ra8_vin_uds_ctrl_ne_bcb;
pub const k_ra8_vin_uds_ctrl_ne_gy = soc.vin.k_ra8_vin_uds_ctrl_ne_gy;
pub const k_ra8_vin_uds_ctrl_ne_rcr = soc.vin.k_ra8_vin_uds_ctrl_ne_rcr;
pub const k_ra8_vin_uds_scale_hfrac = soc.vin.k_ra8_vin_uds_scale_hfrac;
pub const k_ra8_vin_uds_scale_hmant = soc.vin.k_ra8_vin_uds_scale_hmant;
pub const k_ra8_vin_uds_scale_vfrac = soc.vin.k_ra8_vin_uds_scale_vfrac;
pub const k_ra8_vin_uds_scale_vmant = soc.vin.k_ra8_vin_uds_scale_vmant;
pub const k_ra8_vin_yc1_rp = soc.vin.k_ra8_vin_yc1_rp;
pub const k_ra8_vin_yc2_bp = soc.vin.k_ra8_vin_yc2_bp;
pub const k_ra8_vin_yc2_gp = soc.vin.k_ra8_vin_yc2_gp;
pub const k_ra8_vin_yc3_ap = soc.vin.k_ra8_vin_yc3_ap;
pub const k_ra8_vin_yc3_hen = soc.vin.k_ra8_vin_yc3_hen;
pub const k_ra8_vin_yc3_sft = soc.vin.k_ra8_vin_yc3_sft;
pub const k_ra8_vin_ymode_y10_cbcr = soc.vin.k_ra8_vin_ymode_y10_cbcr;
pub const k_ra8_vin_yuv444_data_extend = soc.vin.k_ra8_vin_yuv444_data_extend;
pub const k_ra8_vin_yuv444_interpolate = soc.vin.k_ra8_vin_yuv444_interpolate;

// ---- Display PAL (`ra8_display_pal*.h`) ------------------------------------
pub const display_pixfmt_t = u8;
pub const k_display_pixfmt_rgb565: display_pixfmt_t = 0;
pub const k_display_pixfmt_rgb888: display_pixfmt_t = 1;
pub const k_display_pixfmt_grey4: display_pixfmt_t = 2;
pub const k_display_pixfmt_grey1: display_pixfmt_t = 3;

pub const display_refresh_hint_t = u8;
pub const k_display_refresh_fast: display_refresh_hint_t = 0;
pub const k_display_refresh_quality: display_refresh_hint_t = 1;
pub const k_display_refresh_init: display_refresh_hint_t = 2;

pub const display_caps_t = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = 0,
    stride_bytes: u32 = 0,
    refresh_latency_us_typ: u32 = 0,
    supports_partial_update: bool = false,
    continuous_refresh: bool = false,
};

pub const display_fb_t = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: display_pixfmt_t = 0,
};

pub const display_rect_t = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

pub const display_backend_iface_t = extern struct {
    init: ?*const fn ([*c]const display_cfg_t, [*c]?*anyopaque) callconv(.c) ra8_err_t = null,
    get_caps: ?*const fn (?*const anyopaque, [*c]display_caps_t) callconv(.c) ra8_err_t = null,
    get_framebuffer: ?*const fn (?*anyopaque, [*c]display_fb_t) callconv(.c) ra8_err_t = null,
    flush: ?*const fn (?*anyopaque, display_rect_t, display_refresh_hint_t) callconv(.c) ra8_err_t = null,
    clear: ?*const fn (?*anyopaque, u32) callconv(.c) ra8_err_t = null,
    deinit: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
};

pub const display_handle_t = extern struct {
    iface: [*c]const display_backend_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const display_cfg_t = extern struct {
    iface: [*c]const display_backend_iface_t = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = 0,
    panel_timing: ?*const anyopaque = null,
};

pub const display_fb_cfg_t = extern struct {
    pixels: ?*anyopaque = null,
    bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: display_pixfmt_t = 0,
};

pub extern const k_display_backend_eink_it8951: display_backend_iface_t;
pub extern const k_display_backend_lcd_ra8_glcdc: display_backend_iface_t;

pub extern fn display_init(cfg: [*c]const display_cfg_t, out_handle: [*c][*c]display_handle_t) callconv(.c) ra8_err_t;
pub extern fn display_get_caps(d: [*c]const display_handle_t, out: [*c]display_caps_t) callconv(.c) ra8_err_t;
pub extern fn display_get_framebuffer(d: [*c]const display_handle_t, out: [*c]display_fb_t) callconv(.c) ra8_err_t;
pub extern fn display_flush(d: [*c]const display_handle_t, rect: display_rect_t, hint: display_refresh_hint_t) callconv(.c) ra8_err_t;
pub extern fn display_clear(d: [*c]const display_handle_t, color: u32) callconv(.c) ra8_err_t;
pub extern fn display_deinit(d: [*c]const display_handle_t) callconv(.c) ra8_err_t;
pub extern fn display_full_rect(d: [*c]const display_handle_t) callconv(.c) display_rect_t;

pub extern fn ra8_display_pal_eink_luma_from_rgb565(px: u16) callconv(.c) u8;
pub extern fn display_pal_bind_glcdc(
    out: [*c][*c]display_handle_t,
    fb: [*c]const display_fb_cfg_t,
    timing: [*c]const ra8_glcdc_timing_t,
) callconv(.c) ra8_err_t;

pub const display_policy_kind_t = u8;
pub const k_display_policy_fast_only: display_policy_kind_t = 0;
pub const k_display_policy_quality: display_policy_kind_t = 1;
pub const k_display_policy_fast_clean: display_policy_kind_t = 2;

pub const display_turn_event_t = u8;
pub const k_display_event_open: display_turn_event_t = 0;
pub const k_display_event_turn: display_turn_event_t = 1;
pub const k_display_event_chapter: display_turn_event_t = 2;

pub const display_policy_t = extern struct {
    kind: u8 = 0,
    clean_every: u16 = 0,
    turns_since_clean: u16 = 0,
};

pub const display_policy_decision_t = extern struct {
    hint: display_refresh_hint_t = 0,
    full_update: bool = false,
};

pub extern fn display_policy_init(p: [*c]display_policy_t, kind: display_policy_kind_t, clean_every: u16) callconv(.c) ra8_err_t;
pub extern fn display_policy_decide(p: [*c]display_policy_t, event: display_turn_event_t, out: [*c]display_policy_decision_t) callconv(.c) ra8_err_t;

// ---- fw_gfx (`fw_gfx.h`, `fw_gfx_tone.h`, `fw_gfx_dither.h`) ---------------
pub const fw_gfx_format_t = u8;
pub const k_ra8_gfx_format_rgb565: fw_gfx_format_t = 2;
pub const k_ra8_gfx_format_rgb888: fw_gfx_format_t = 3;
pub const k_ra8_gfx_format_argb8888: fw_gfx_format_t = 4;

pub const fw_gfx_surface_t = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: fw_gfx_format_t = 0,
};

pub extern fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: fw_gfx_format_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_init_surface(s: [*c]const fw_gfx_surface_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_deinit() callconv(.c) ra8_err_t;
pub extern fn fw_gfx_clear(color: u32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_pixel(x: i32, y: i32, color: u32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) ra8_err_t;

pub inline fn display_bind_gfx(fb: [*c]const display_fb_t) ra8_err_t {
    if (fb == null or fb.*.pixels == null) {
        return k_ra8_err_null_ptr;
    }
    const gfx_fmt: fw_gfx_format_t = switch (fb.*.pixfmt) {
        k_display_pixfmt_rgb565 => k_ra8_gfx_format_rgb565,
        k_display_pixfmt_rgb888 => k_ra8_gfx_format_rgb888,
        k_display_pixfmt_grey4, k_display_pixfmt_grey1 => return k_ra8_err_not_supported,
        else => return k_ra8_err_invalid_arg,
    };
    const surface: fw_gfx_surface_t = .{
        .pixels = fb.*.pixels,
        .w = fb.*.width_px,
        .h = fb.*.height_px,
        .stride_bytes = fb.*.stride_bytes,
        .fmt = gfx_fmt,
    };
    return fw_gfx_init_surface(&surface);
}

pub const k_ra8_gfx_tone_knots: u16 = 16;
pub const k_ra8_gfx_tone_domain: u16 = 256;

pub const fw_gfx_tone_lut_t = extern struct {
    level_gray8: [k_ra8_gfx_tone_knots]u8 = @splat(0),
};

pub const fw_gfx_tone_map_t = extern struct {
    level: [k_ra8_gfx_tone_domain]u8 = @splat(0),
    up_threshold: [k_ra8_gfx_tone_domain]u16 = @splat(0),
};

pub extern const k_ra8_gfx_tone_lut_nominal: fw_gfx_tone_lut_t;
pub extern fn fw_gfx_tone_lut_validate(lut: [*c]const fw_gfx_tone_lut_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_tone_prepare(lut: [*c]const fw_gfx_tone_lut_t, out: [*c]fw_gfx_tone_map_t) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_tone_quantise(map: [*c]const fw_gfx_tone_map_t, gray8: u8, thr: u8) callconv(.c) u8;

pub const fw_gfx_dither_const_t = u8;
pub const k_ra8_gfx_dither_max_level: fw_gfx_dither_const_t = 15;
pub const k_ra8_gfx_dither_nib_shift: fw_gfx_dither_const_t = 4;

pub extern fn fw_gfx_dither_gray4_level(gray8: u8, x: i32, y: i32) callconv(.c) u8;
pub extern fn fw_gfx_dither_gray4_level_tone(map: [*c]const fw_gfx_tone_map_t, gray8: u8, x: i32, y: i32) callconv(.c) u8;
pub extern fn fw_gfx_dither_gray8_to_gray4(
    src: [*c]const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: [*c]u8,
    out_cap: u32,
    out_size: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_dither_gray8_to_gray4_tone(
    map: [*c]const fw_gfx_tone_map_t,
    src: [*c]const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: [*c]u8,
    out_cap: u32,
    out_size: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_blit_gray8_dither(src: [*c]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) callconv(.c) ra8_err_t;
pub extern fn fw_gfx_blit_gray8_dither_tone(
    map: [*c]const fw_gfx_tone_map_t,
    src: [*c]const u8,
    w: i32,
    h: i32,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) ra8_err_t;

// ---- fw_mem (`fw_arena.h`, `fw_keycache.h`, `fw_tile_cache.h`, `fw_glyph_atlas.h`)
pub const fw_arena_t = extern struct {
    base: [*c]u8 = null,
    size: u32 = 0,
    used: u32 = 0,
    high_water: u32 = 0,
};

pub const fw_keycache_evict_t = u8;
pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, [*c]u8, u32, ?*anyopaque) callconv(.c) ra8_err_t;

pub const fw_keycache_cell_t = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const fw_keycache_cfg_t = extern struct {
    cell_mem: [*c]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: [*c]u8 = null,
    key_bytes: u32 = 0,
    user_mem: [*c]u8 = null,
    user_bytes: u32 = 0,
    meta: [*c]fw_keycache_cell_t = null,
    buckets: [*c]i32 = null,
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

pub const ra8_tile_key_t = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const ra8_tile_dims_t = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const ra8_tile_t = extern struct {
    pixels: [*c]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const ra8_tile_decode_fn = ?*const fn (?*anyopaque, [*c]const ra8_tile_key_t, [*c]u8, u32, [*c]u16, [*c]u16) callconv(.c) ra8_err_t;

pub const fw_tile_cache_cfg_t = extern struct {
    cell_mem: [*c]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: [*c]fw_keycache_cell_t = null,
    keys: [*c]ra8_tile_key_t = null,
    dims: [*c]ra8_tile_dims_t = null,
    buckets: [*c]i32 = null,
    bucket_count: u32 = 0,
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const fw_tile_cache_t = extern struct {
    kc: fw_keycache_t = .{},
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const ra8_tile_pan_dir_t = u8;
pub const k_ra8_tile_pan_none: ra8_tile_pan_dir_t = 0;
pub const k_ra8_tile_pan_left: ra8_tile_pan_dir_t = 1;
pub const k_ra8_tile_pan_right: ra8_tile_pan_dir_t = 2;
pub const k_ra8_tile_pan_up: ra8_tile_pan_dir_t = 3;
pub const k_ra8_tile_pan_down: ra8_tile_pan_dir_t = 4;

pub const ra8_tile_rect_t = extern struct {
    tx0: u16 = 0,
    ty0: u16 = 0,
    tx1: u16 = 0,
    ty1: u16 = 0,
};

pub const ra8_tile_prefetch_req_t = extern struct {
    image_id: u32 = 0,
    view: ra8_tile_rect_t = .{},
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    zoom: u16 = 0,
    max_tiles: u16 = 0,
    dir: ra8_tile_pan_dir_t = 0,
};

pub extern fn fw_tile_cache_init(tc: [*c]fw_tile_cache_t, cfg: [*c]const fw_tile_cache_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_get(tc: [*c]fw_tile_cache_t, key: [*c]const ra8_tile_key_t, out_tile: [*c]ra8_tile_t) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_put(tc: [*c]fw_tile_cache_t, pixels: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_capacity(tc: [*c]const fw_tile_cache_t) callconv(.c) u32;
pub extern fn fw_tile_cache_prefetch(tc: [*c]fw_tile_cache_t, key: [*c]const ra8_tile_key_t) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_prefetch_pan(
    tc: [*c]fw_tile_cache_t,
    req: [*c]const ra8_tile_prefetch_req_t,
    out_warmed: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn fw_tile_cache_stats(
    tc: [*c]const fw_tile_cache_t,
    out_hits: [*c]u32,
    out_misses: [*c]u32,
    out_evictions: [*c]u32,
) callconv(.c) ra8_err_t;

pub const ra8_glyph_key_t = extern struct {
    glyph_id: u32 = 0,
    face_id: u16 = 0,
    size_px: u16 = 0,
    mode: u16 = 0,
    reserved: u16 = 0,
};

pub const ra8_glyph_dims_t = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const ra8_glyph_t = extern struct {
    bitmap: [*c]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const ra8_glyph_render_fn = ?*const fn (?*anyopaque, [*c]const ra8_glyph_key_t, [*c]u8, u32, [*c]u16, [*c]u16) callconv(.c) ra8_err_t;

pub const fw_glyph_atlas_cfg_t = extern struct {
    cell_mem: [*c]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: [*c]fw_keycache_cell_t = null,
    keys: [*c]ra8_glyph_key_t = null,
    dims: [*c]ra8_glyph_dims_t = null,
    buckets: [*c]i32 = null,
    bucket_count: u32 = 0,
    render: ra8_glyph_render_fn = null,
    render_ctx: ?*anyopaque = null,
};

pub const fw_glyph_atlas_t = extern struct {
    kc: fw_keycache_t = .{},
    render: ra8_glyph_render_fn = null,
    render_ctx: ?*anyopaque = null,
};

pub extern fn fw_glyph_atlas_init(atlas: [*c]fw_glyph_atlas_t, cfg: [*c]const fw_glyph_atlas_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_glyph_atlas_get(atlas: [*c]fw_glyph_atlas_t, key: [*c]const ra8_glyph_key_t, out_glyph: [*c]ra8_glyph_t) callconv(.c) ra8_err_t;
pub extern fn fw_glyph_atlas_put(atlas: [*c]fw_glyph_atlas_t, bitmap: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_glyph_atlas_stats(
    atlas: [*c]const fw_glyph_atlas_t,
    out_hits: [*c]u32,
    out_misses: [*c]u32,
    out_evictions: [*c]u32,
) callconv(.c) ra8_err_t;

// ---- fw_jof & fw_longstrip (`jof.h`, `longstrip.h`) ------------------------
pub const jof_codec_t = u8;
pub const k_jof_codec_raw: jof_codec_t = 0;
pub const k_jof_codec_deflate: jof_codec_t = 1;

pub const jof_info_t = extern struct {
    width: u16 = 0,
    height: u16 = 0,
    tile_w: u16 = 0,
    tile_h: u16 = 0,
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    bpp: u8 = 0,
    codec: u8 = 0,
    tile_count: u32 = 0,
    index_off: u32 = 0,
    total_size: u32 = 0,
};

pub const jof_pread_fn = ?*const fn (?*anyopaque, u64, [*c]u8, usize, [*c]usize) callconv(.c) ra8_err_t;

pub const jof_memstore_t = extern struct {
    buf: [*c]u8 = null,
    cap: usize = 0,
    len: usize = 0,
};

pub extern fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: usize, got: [*c]usize) callconv(.c) ra8_err_t;
pub extern fn jof_parse(pread: jof_pread_fn, pread_ctx: ?*anyopaque, total_size: u64, out_info: [*c]jof_info_t) callconv(.c) ra8_err_t;

pub const longstrip_blit_fn = ?*const fn (?*anyopaque, [*c]const u8, u16, u16, u8, i32, i32) callconv(.c) ra8_err_t;

pub const longstrip_decode_ctx_t = extern struct {
    pread: jof_pread_fn = null,
    pread_ctx: ?*anyopaque = null,
    info: jof_info_t = .{},
    scratch: [*c]u8 = null,
    scratch_cap: u32 = 0,
};

pub const longstrip_cfg_t = extern struct {
    pread: jof_pread_fn = null,
    pread_ctx: ?*anyopaque = null,
    atlas_size: u64 = 0,
    cache: [*c]fw_tile_cache_t = null,
    image_id: u32 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    blit: longstrip_blit_fn = null,
    blit_ctx: ?*anyopaque = null,
};

pub const longstrip_t = extern struct {
    info: jof_info_t = .{},
    canvas_w: u32 = 0,
    canvas_h: u32 = 0,
    band_h: u16 = 0,
    band_count: u16 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    scroll_y: i32 = 0,
    max_scroll: i32 = 0,
    velocity: i32 = 0,
    cache: [*c]fw_tile_cache_t = null,
    image_id: u32 = 0,
    blit: longstrip_blit_fn = null,
    blit_ctx: ?*anyopaque = null,
};

pub const longstrip_render_stats_t = extern struct {
    bands_drawn: u16 = 0,
    skipped: u16 = 0,
    covered_rows: u32 = 0,
};

pub const longstrip_clip_rect_t = extern struct {
    src_x: u16 = 0,
    src_y: u16 = 0,
    dst_x: i32 = 0,
    dst_y: i32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    visible: bool = false,
};

pub const longstrip_hw_blit_fn = ?*const fn (?*anyopaque, [*c]const u8, u16, u16, u8, i32, i32, u16, u16) callconv(.c) ra8_err_t;
pub const longstrip_hw_fill_fn = ?*const fn (?*anyopaque, i32, i32, u16, u16, u32) callconv(.c) ra8_err_t;

pub const longstrip_hw_ops_t = extern struct {
    blit_band: longstrip_hw_blit_fn = null,
    fill_rect: longstrip_hw_fill_fn = null,
    ctx: ?*anyopaque = null,
};

pub const longstrip_target_t = extern struct {
    fb565: [*c]u16 = null,
    fb_pitch_px: u16 = 0,
    view_w: u16 = 0,
    view_h: u16 = 0,
    x_off: i32 = 0,
    prefer_hw: bool = false,
    hw: longstrip_hw_ops_t = .{},
};

pub extern fn longstrip_tile_decode(
    ctx: ?*anyopaque,
    key: [*c]const ra8_tile_key_t,
    cell: [*c]u8,
    cell_bytes: u32,
    out_w: [*c]u16,
    out_h: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn longstrip_open(wt: [*c]longstrip_t, cfg: [*c]const longstrip_cfg_t) callconv(.c) ra8_err_t;
pub extern fn longstrip_set_viewport(wt: [*c]longstrip_t, viewport_w: u16, viewport_h: u16) callconv(.c) ra8_err_t;
pub extern fn longstrip_clamp_scroll(wt: [*c]const longstrip_t, y: i32) callconv(.c) i32;
pub extern fn longstrip_band_at_y(wt: [*c]const longstrip_t, y: u32, out_band: [*c]u16) callconv(.c) ra8_err_t;
pub extern fn longstrip_visible_bands(
    wt: [*c]const longstrip_t,
    scroll_y: i32,
    out_first: [*c]u16,
    out_last: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn longstrip_scroll_by(wt: [*c]longstrip_t, delta: i32) callconv(.c) ra8_err_t;
pub extern fn longstrip_fling(wt: [*c]longstrip_t, v0: i32) callconv(.c) ra8_err_t;
pub extern fn longstrip_tick(wt: [*c]longstrip_t) callconv(.c) bool;
pub extern fn longstrip_prefetch(wt: [*c]longstrip_t, depth: u16) callconv(.c) ra8_err_t;
pub extern fn longstrip_render(wt: [*c]longstrip_t, stats: [*c]longstrip_render_stats_t) callconv(.c) ra8_err_t;
pub extern fn longstrip_clip_band(
    dst_x: i32,
    dst_y: i32,
    src_w: u16,
    src_h: u16,
    view_w: u16,
    view_h: u16,
    out: [*c]longstrip_clip_rect_t,
) callconv(.c) ra8_err_t;
pub extern fn longstrip_target_blit(
    target_ctx: ?*anyopaque,
    pixels: [*c]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) ra8_err_t;
pub extern fn longstrip_target_fill(
    target: [*c]const longstrip_target_t,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    argb8888: u32,
) callconv(.c) ra8_err_t;

// ---- fw_imgdec (`fw_imgdec.h`, `fw_imgdec_scratch.h`) ----------------------
pub const fw_imgdec_format_t = u32;
pub const k_ra8_imgdec_format_none: fw_imgdec_format_t = 0;
pub const k_ra8_imgdec_format_jpeg: fw_imgdec_format_t = 1 << 0;
pub const k_ra8_imgdec_format_png: fw_imgdec_format_t = 1 << 1;
pub const k_ra8_imgdec_format_webp: fw_imgdec_format_t = 1 << 2;
pub const k_ra8_imgdec_format_gif: fw_imgdec_format_t = 1 << 3;
pub const k_ra8_imgdec_format_bmp: fw_imgdec_format_t = 1 << 4;
pub const k_ra8_imgdec_format_tga: fw_imgdec_format_t = 1 << 5;

pub const fw_imgdec_pixel_t = u32;
pub const k_ra8_imgdec_pixel_none: fw_imgdec_pixel_t = 0;
pub const k_ra8_imgdec_pixel_grey8: fw_imgdec_pixel_t = 1 << 0;
pub const k_ra8_imgdec_pixel_rgb888: fw_imgdec_pixel_t = 1 << 1;
pub const k_ra8_imgdec_pixel_rgba8888: fw_imgdec_pixel_t = 1 << 2;

pub const k_ra8_imgdec_dim_max: u32 = 16384;
pub const k_ra8_imgdec_scratch_align: u32 = 16;

pub const fw_imgdec_caps_t = extern struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    scratch_bytes: u32 = 0,
    scratch_align: u32 = 0,
    dim_max: u32 = 0,
    streams: bool = false,
};

pub const fw_imgdec_req_t = extern struct {
    bytes: [*c]const u8 = null,
    byte_count: u32 = 0,
    arena: [*c]fw_arena_t = null,
    dst: [*c]u8 = null,
    dst_bytes: u32 = 0,
    dst_stride: u32 = 0,
    format: fw_imgdec_format_t = 0,
    want: fw_imgdec_pixel_t = 0,
};

pub const fw_imgdec_image_t = extern struct {
    width_px: u32 = 0,
    height_px: u32 = 0,
    stride: u32 = 0,
    used_bytes: u32 = 0,
    format: fw_imgdec_format_t = 0,
    pixel: fw_imgdec_pixel_t = 0,
    had_alpha: bool = false,
};

pub const fw_imgdec_geom_t = extern struct {
    format: fw_imgdec_format_t = 0,
    width_px: u32 = 0,
    height_px: u32 = 0,
};

pub const fw_imgdec_iface_t = opaque {};
pub const fw_imgdec_t = extern struct {
    iface: ?*const fw_imgdec_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub const fw_imgdec_scratch_t = extern struct {
    base: [*c]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub extern fn fw_imgdec_get_caps(dec: [*c]const fw_imgdec_t, out: [*c]fw_imgdec_caps_t) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_supports(
    dec: [*c]const fw_imgdec_t,
    format: fw_imgdec_format_t,
    pixel: fw_imgdec_pixel_t,
    out_ok: [*c]bool,
) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_decode(
    dec: [*c]const fw_imgdec_t,
    req: [*c]const fw_imgdec_req_t,
    out: [*c]fw_imgdec_image_t,
) callconv(.c) ra8_err_t;
pub extern fn fw_imgdec_probe(
    dec: [*c]const fw_imgdec_t,
    bytes: [*c]const u8,
    byte_count: u32,
    out: [*c]fw_imgdec_geom_t,
) callconv(.c) ra8_err_t;

// ---- fw_jpeg (`fw_jpeg_sw.h`, `fw_jpeg_sw_internal.h`, `fw_jpeg_imgdec.h`) -
pub const fw_jpeg_sw_quality_t = u8;
pub const k_ra8_jpeg_sw_quality_min: fw_jpeg_sw_quality_t = 1;
pub const k_ra8_jpeg_sw_quality_low: fw_jpeg_sw_quality_t = 50;
pub const k_ra8_jpeg_sw_quality_default: fw_jpeg_sw_quality_t = 75;
pub const k_ra8_jpeg_sw_quality_high: fw_jpeg_sw_quality_t = 90;
pub const k_ra8_jpeg_sw_quality_max: fw_jpeg_sw_quality_t = 100;

pub const k_ra8_jpeg_sw_stream_mcu_rows_max: u8 = 16;

pub const fw_jpeg_sw_pull_fn = ?*const fn (?*anyopaque, [*c]u8, usize, [*c]usize) callconv(.c) ra8_err_t;
pub const fw_jpeg_sw_geom_fn = ?*const fn (?*anyopaque, u16, u16, u8, u16, [*c][*c]u8, [*c]u32) callconv(.c) ra8_err_t;
pub const fw_jpeg_sw_rows_fn = ?*const fn (?*anyopaque, [*c]const u8, u16, u16, u16, u8) callconv(.c) ra8_err_t;

pub extern fn fw_jpeg_imgdec_bind(out: [*c]fw_imgdec_t) callconv(.c) ra8_err_t;
pub extern fn fw_jpeg_sw_get_dimensions(
    jpeg_buf: [*c]const u8,
    jpeg_len: u32,
    out_w: [*c]u16,
    out_h: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn fw_jpeg_sw_decode(
    jpeg_buf: [*c]const u8,
    jpeg_len: u32,
    out_buf: [*c]u8,
    out_buf_len: u32,
    out_w: [*c]u16,
    out_h: [*c]u16,
) callconv(.c) ra8_err_t;
pub extern fn fw_jpeg_sw_encode(
    rgb_buf: [*c]const u8,
    width: u16,
    height: u16,
    quality: u8,
    out_buf: [*c]u8,
    out_buf_len: u32,
    out_len: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn fw_jpeg_sw_decode_stripes(
    pull: fw_jpeg_sw_pull_fn,
    pull_ctx: ?*anyopaque,
    window: [*c]u8,
    window_cap: u32,
    on_geom: fw_jpeg_sw_geom_fn,
    on_rows: fw_jpeg_sw_rows_fn,
    cb_ctx: ?*anyopaque,
) callconv(.c) ra8_err_t;

pub const fw_jpeg_bitreader_t = extern struct {
    buf: [*c]const u8 = null,
    len: u32 = 0,
    pos: u32 = 0,
    acc: u32 = 0,
    nbits: u8 = 0,
    had_eoi: u8 = 0,
};

pub const fw_jpeg_htab_t = extern struct {
    bits: [16]u8 = @splat(0),
    vals: [256]u8 = @splat(0),
    huffcode: [256]u16 = @splat(0),
    huffsize: [256]u8 = @splat(0),
    mincode: [16]i32 = @splat(0),
    maxcode: [16]i32 = @splat(0),
    valptr: [16]u16 = @splat(0),
    total: u16 = 0,
};

pub extern fn priv_jpeg_sw_br_get_bits(br: [*c]fw_jpeg_bitreader_t, n: u8) callconv(.c) i32;
pub extern fn priv_jpeg_sw_htab_build(h: [*c]fw_jpeg_htab_t) callconv(.c) void;
pub extern fn priv_jpeg_sw_htab_decode(br: [*c]fw_jpeg_bitreader_t, h: [*c]const fw_jpeg_htab_t) callconv(.c) i32;

// ---- fw_webp (`fw_webp.h`, `ra8_webp_arena.h`, `fw_webp_imgdec.h`) ---------
pub const k_ra8_webp_max_dim: u32 = 8192;
pub const ra8_webp_arena_t = fw_imgdec_scratch_t;

pub extern fn ra8_webp_arena_bind(arena: [*c]ra8_webp_arena_t) callconv(.c) void;
pub extern fn ra8_webp_arena_unbind() callconv(.c) void;
pub extern fn ra8_webp_arena_malloc(n: usize) callconv(.c) ?*anyopaque;
pub extern fn ra8_webp_arena_calloc(nmemb: usize, size: usize) callconv(.c) ?*anyopaque;
pub extern fn ra8_webp_arena_free(p: ?*anyopaque) callconv(.c) void;

pub extern fn fw_webp_get_info(data: [*c]const u8, size: usize, out_w: [*c]u32, out_h: [*c]u32) callconv(.c) ra8_err_t;
pub extern fn fw_webp_decode_rgba(
    data: [*c]const u8,
    size: usize,
    arena: [*c]ra8_webp_arena_t,
    out_rgba: [*c]u8,
    out_stride: usize,
    out_capacity: usize,
    out_w: [*c]u32,
    out_h: [*c]u32,
) callconv(.c) ra8_err_t;
pub extern fn fw_webp_imgdec_bind(out: [*c]fw_imgdec_t, scratch: [*c]ra8_webp_arena_t) callconv(.c) ra8_err_t;

// ---- fw_reflow image arena & imgdec (`ra8_img_arena.h`, `ra8_img_imgdec.h`)
pub const ra8_img_arena_t = fw_imgdec_scratch_t;

pub extern fn ra8_img_arena_bind(arena: [*c]ra8_img_arena_t) callconv(.c) void;
pub extern fn ra8_img_arena_unbind() callconv(.c) void;
pub extern fn ra8_img_arena_malloc(n: usize) callconv(.c) ?*anyopaque;
pub extern fn ra8_img_arena_free(p: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_img_arena_realloc_sized(p: ?*anyopaque, oldsz: usize, newsz: usize) callconv(.c) ?*anyopaque;
pub inline fn ra8_img_imgdec_bind(out: [*c]fw_imgdec_t, scratch: [*c]ra8_img_arena_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_img_imgdec_bind(out: [*c]fw_imgdec_t, scratch: [*c]ra8_img_arena_t) callconv(.c) c_int;
    };
    return @intCast(Abi.ra8_img_imgdec_bind(out, scratch));
}

// ---- stbtt guard, fw_epub, fw_reflow, and Ahem fixture ---------------------
pub extern fn ra8_stbtt_sfnt_dir_in_bounds(data: [*c]const u8, len: usize, fontstart: u32) callconv(.c) bool;

pub const epub_book_t = fw_epub.EpubBook;
pub extern fn epub_set_font(book: [*c]epub_book_t, font_data: [*c]const u8, font_size: usize) callconv(.c) ra8_err_t;
pub extern fn epub_render_glyph(
    book: [*c]const epub_book_t,
    codepoint: i32,
    font_size: f32,
    out_bitmap: [*c]u8,
    max_pixels: usize,
    out_w: [*c]u32,
    out_h: [*c]u32,
) callconv(.c) ra8_err_t;

pub const reflow_t = fw_reflow.ReflowEngine;
pub extern fn reflow_init(
    viewport_w: u16,
    viewport_h: u16,
    font_data: [*c]const u8,
    font_len: usize,
    font_px: u16,
    body_color: u32,
    link_color: u32,
    out_engine: [*c]reflow_t,
) callconv(.c) ra8_err_t;
pub extern fn reflow_close(engine: [*c]reflow_t) callconv(.c) ra8_err_t;
pub extern fn reflow_bind_font(engine: [*c]reflow_t, font_data: [*c]const u8, font_len: usize) callconv(.c) ra8_err_t;
pub extern fn reflow_register_face(
    engine: [*c]reflow_t,
    css_face_idx: u8,
    blob: [*c]const u8,
    len: usize,
) callconv(.c) ra8_err_t;

const FixtureAhemSym = struct {
    extern const k_fixture_ahem: [1]u8;
};
pub const k_fixture_ahem: [*c]const u8 = &FixtureAhemSym.k_fixture_ahem;
pub extern const k_fixture_ahem_len: u32;

comptime {
    std.debug.assert(@sizeOf(display_rect_t) == 8);
    std.debug.assert(@offsetOf(display_rect_t, "w") == 4);
    std.debug.assert(@sizeOf(display_caps_t) == 20);
    std.debug.assert(@offsetOf(display_caps_t, "stride_bytes") == 8);
    std.debug.assert(@offsetOf(display_fb_t, "width_px") == @sizeOf(usize));
    std.debug.assert(@sizeOf(display_policy_t) == 6);
    std.debug.assert(@offsetOf(display_policy_t, "clean_every") == 2);
    std.debug.assert(@offsetOf(display_policy_decision_t, "full_update") == 1);
    std.debug.assert(@sizeOf(display_handle_t) == @sizeOf(usize) * 2);
    std.debug.assert(@sizeOf(ra8_tile_key_t) == 12);
    std.debug.assert(@sizeOf(ra8_glyph_key_t) == 12);
}

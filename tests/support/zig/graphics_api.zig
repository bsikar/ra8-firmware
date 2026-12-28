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
const fw_gfx = @import("fw_gfx");
const fw_imgdec = @import("fw_imgdec");
const fw_webp = @import("fw_webp");

// ---- C standard limits -----------------------------------------------------
pub const INT_MAX: c_int = std.math.maxInt(c_int);
pub const SIZE_MAX: usize = std.math.maxInt(usize);

// ---- fw_core.err (via host_common_api) ------------------------------------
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

// ---- Host fake MMAP / MMIO / MSTP / Log (via host_common_api) -------------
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
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

pub const Ra8LogByteSinkFn = common.Ra8LogByteSinkFn;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;

// ---- Board memmap & panel timing (ra8_board_ek_ra8d2) ----------------------
pub const k_ra8_board_sdram_base: usize = 0x68000000;

pub const Ra8GlcdcTiming = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

pub const s_ra8_panel_ek_ra8d2_timing: Ra8GlcdcTiming = .{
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
pub const Ra8DrwOff = soc.drw.ra8_drw_off_t;
pub const k_ra8_drw_off_color1 = soc.drw.k_ra8_drw_off_color1;
pub const k_ra8_drw_off_lustart = soc.drw.k_ra8_drw_off_lustart;
pub const k_ra8_drw_off_lvstarti = soc.drw.k_ra8_drw_off_lvstarti;
pub const k_ra8_drw_off_lvyaddi = soc.drw.k_ra8_drw_off_lvyaddi;
pub const Ra8DrwWriteformat = soc.drw.ra8_drw_writeformat_t;
pub const k_ra8_drw_writefmt_rgb565 = soc.drw.k_ra8_drw_writefmt_rgb565;
pub const ra8_drw_reg32 = soc.drw.ra8_drw_reg32;

pub const Ra8DrwConfig = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: Ra8DrwWriteformat = 0,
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

pub extern fn ra8_drw_init(cfg: ?*const Ra8DrwConfig) callconv(.c) Ra8Err;
pub extern fn ra8_drw_fill_rect(rect: ?*const Ra8DrwRect) callconv(.c) Ra8Err;

// ---- SoC SPI registers, HAL, and IO bus (`ra8_regs.spi`, `ra8_spi.h`) -------
pub const RSpiRegs = soc.spi.r_spi_regs_t;
pub const k_ra8_spsr_mask_sprf = soc.spi.k_ra8_spsr_mask_sprf;
pub const k_ra8_spsr_mask_sptef = soc.spi.k_ra8_spsr_mask_sptef;

pub inline fn ra8_spi(channel: u8) ?*volatile RSpiRegs {
    return @ptrCast(soc.spi.ra8_spi(channel));
}

pub const Ra8SpiMode = u8;
pub const k_ra8_spi_mode_0: Ra8SpiMode = 0;
pub const k_ra8_spi_mode_1: Ra8SpiMode = 1;
pub const k_ra8_spi_mode_2: Ra8SpiMode = 2;
pub const k_ra8_spi_mode_3: Ra8SpiMode = 3;

pub const Ra8SpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: Ra8SpiMode = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub extern fn ra8_spi_init(channel: u8, cfg: ?*const Ra8SpiCfg) callconv(.c) Ra8Err;

pub const Ra8SpiBusOps = extern struct {
    xfer8: ?*const fn (?*anyopaque, u8, ?[*]u8) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoSpiBusIface = opaque {};
pub const Ra8IoSpiBus = extern struct {
    iface: ?*const Ra8IoSpiBusIface = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_spi_bus_as_ops(bus: ?*const Ra8IoSpiBus, out: ?*Ra8SpiBusOps) callconv(.c) Ra8Err;

// ---- SoC I3C-I2C registers, HAL, IO bus, and Touch (`ra8_touch.h`) ---------
pub const RI3cI2cRegs = soc.i3c_i2c.r_i3c_i2c_regs_t;
pub const k_ra8_i3c_i2c_msk_bcst_bfref = soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref;
pub const k_ra8_i3c_i2c_msk_ntst_rdbff0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
pub const k_ra8_i3c_i2c_msk_ntst_tdbef0 = soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0;

pub inline fn i3c_i2c_regs(channel: u8) ?*volatile RI3cI2cRegs {
    return @ptrCast(soc.i3c_i2c.i3c_i2c_regs(channel));
}

pub const Ra8I3cMode = u8;
pub const k_ra8_i3c_mode_native: Ra8I3cMode = 0;
pub const k_ra8_i3c_mode_i2c: Ra8I3cMode = 1;

pub const Ra8I3cCfg = extern struct {
    mode: Ra8I3cMode = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub extern fn ra8_i3c_init(channel: u8, cfg: ?*const Ra8I3cCfg) callconv(.c) Ra8Err;

pub const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoI2cBusIface = opaque {};
pub const Ra8IoI2cBus = extern struct {
    iface: ?*const Ra8IoI2cBusIface = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_i2c_bus_as_ops(bus: ?*const Ra8IoI2cBus, out: ?*Ra8I2cBusOps) callconv(.c) Ra8Err;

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

pub const Ra8TouchLimits = u8;
pub const k_ra8_touch_max_points: Ra8TouchLimits = 5;
pub const k_ra8_touch_irq_pin_unset: Ra8TouchLimits = 32;

pub const Ra8TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

pub const Ra8TouchCfg = extern struct {
    bus: Ra8I2cBusOps = .{},
    target_7b: u8 = 0,
    irq_pin: u8 = 0,
    max_points: u8 = 0,
};

pub const Ra8TouchEventFn = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_touch_open(cfg: ?*const Ra8TouchCfg) callconv(.c) Ra8Err;
pub extern fn ra8_touch_close() callconv(.c) Ra8Err;
pub extern fn ra8_touch_attach_handler(fn_cb: Ra8TouchEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_touch_dispatch_irq() callconv(.c) void;
pub extern fn ra8_touch_read(out_points: ?[*]Ra8TouchPoint, max_count: u8, got_count: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_touch_calibrate() callconv(.c) Ra8Err;
pub extern fn ra8_touch_test_decode(
    raw: ?[*]const u8,
    n_points: u8,
    out_points: ?[*]Ra8TouchPoint,
    max_count: u8,
    got_count: ?*u8,
) callconv(.c) Ra8Err;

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
pub const DisplayPixfmt = u8;
pub const k_display_pixfmt_rgb565: DisplayPixfmt = 0;
pub const k_display_pixfmt_rgb888: DisplayPixfmt = 1;
pub const k_display_pixfmt_grey4: DisplayPixfmt = 2;
pub const k_display_pixfmt_grey1: DisplayPixfmt = 3;

pub const DisplayRefreshHint = u8;
pub const k_display_refresh_fast: DisplayRefreshHint = 0;
pub const k_display_refresh_quality: DisplayRefreshHint = 1;
pub const k_display_refresh_init: DisplayRefreshHint = 2;

pub const DisplayCaps = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: DisplayPixfmt = 0,
    stride_bytes: u32 = 0,
    refresh_latency_us_typ: u32 = 0,
    supports_partial_update: bool = false,
    continuous_refresh: bool = false,
};

pub const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: DisplayPixfmt = 0,
};

pub const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};

pub const DisplayBackendIface = extern struct {
    init: ?*const fn (?*const DisplayCfg, ?*?*anyopaque) callconv(.c) Ra8Err = null,
    get_caps: ?*const fn (?*const anyopaque, ?*DisplayCaps) callconv(.c) Ra8Err = null,
    get_framebuffer: ?*const fn (?*anyopaque, ?*DisplayFb) callconv(.c) Ra8Err = null,
    flush: ?*const fn (?*anyopaque, DisplayRect, DisplayRefreshHint) callconv(.c) Ra8Err = null,
    clear: ?*const fn (?*anyopaque, u32) callconv(.c) Ra8Err = null,
    deinit: ?*const fn (?*anyopaque) callconv(.c) Ra8Err = null,
};

pub const DisplayHandle = extern struct {
    iface: ?*const DisplayBackendIface = null,
    ctx: ?*anyopaque = null,
};

pub const DisplayCfg = extern struct {
    iface: ?*const DisplayBackendIface = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: DisplayPixfmt = 0,
    panel_timing: ?*const anyopaque = null,
};

pub const DisplayFbCfg = extern struct {
    pixels: ?*anyopaque = null,
    bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: DisplayPixfmt = 0,
};

pub const k_display_backend_eink_it8951 = ra8_display_pal.backend_eink_it8951;
pub const k_display_backend_lcd_ra8_glcdc = ra8_display_pal.backend_lcd_ra8_glcdc;

pub fn display_init(cfg: ?*const DisplayCfg, out_handle: ?*?*DisplayHandle) Ra8Err {
    return ra8_display_pal.display_init(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out_handle)));
}
pub fn display_get_caps(d: ?*const DisplayHandle, out: ?*DisplayCaps) Ra8Err {
    return ra8_display_pal.display_get_caps(@ptrCast(@alignCast(d)), @ptrCast(@alignCast(out)));
}
pub fn display_get_framebuffer(d: ?*const DisplayHandle, out: ?*DisplayFb) Ra8Err {
    return ra8_display_pal.display_get_framebuffer(@ptrCast(@alignCast(d)), @ptrCast(@alignCast(out)));
}
pub fn display_flush(d: ?*const DisplayHandle, rect: DisplayRect, hint: DisplayRefreshHint) Ra8Err {
    return ra8_display_pal.display_flush(@ptrCast(@alignCast(d)), @as(*const ra8_display_pal.Rect, @ptrCast(&rect)).*, hint);
}
pub fn display_clear(d: ?*const DisplayHandle, color: u32) Ra8Err {
    return ra8_display_pal.display_clear(@ptrCast(@alignCast(d)), color);
}
pub fn display_deinit(d: ?*const DisplayHandle) Ra8Err {
    return ra8_display_pal.display_deinit(@ptrCast(@alignCast(d)));
}
pub fn display_full_rect(d: ?*const DisplayHandle) DisplayRect {
    const r = ra8_display_pal.display_full_rect(@ptrCast(@alignCast(d)));
    return @as(*const DisplayRect, @ptrCast(&r)).*;
}
pub const ra8_display_pal_eink_luma_from_rgb565 = ra8_display_pal.ra8_display_pal_eink_luma_from_rgb565;
pub fn display_pal_bind_glcdc(out_handle: ?*?*DisplayHandle, fb: ?*const anyopaque, timing: ?*const anyopaque) Ra8Err {
    return ra8_display_pal.display_pal_bind_glcdc(@ptrCast(@alignCast(out_handle)), fb, timing);
}

pub const DisplayPolicyKind = u8;
pub const k_display_policy_fast_only: DisplayPolicyKind = 0;
pub const k_display_policy_quality: DisplayPolicyKind = 1;
pub const k_display_policy_fast_clean: DisplayPolicyKind = 2;

pub const DisplayTurnEvent = u8;
pub const k_display_event_open: DisplayTurnEvent = 0;
pub const k_display_event_turn: DisplayTurnEvent = 1;
pub const k_display_event_chapter: DisplayTurnEvent = 2;

pub const DisplayPolicy = extern struct {
    kind: u8 = 0,
    clean_every: u16 = 0,
    turns_since_clean: u16 = 0,
};

pub const DisplayPolicyDecision = extern struct {
    hint: DisplayRefreshHint = 0,
    full_update: bool = false,
};

pub fn display_policy_init(p: ?*DisplayPolicy, kind: DisplayPolicyKind, clean_every: u16) Ra8Err {
    return ra8_display_pal.display_policy_init(@ptrCast(@alignCast(p)), kind, clean_every);
}
pub fn display_policy_decide(p: ?*DisplayPolicy, event: DisplayTurnEvent, out: ?*DisplayPolicyDecision) Ra8Err {
    return ra8_display_pal.display_policy_decide(@ptrCast(@alignCast(p)), event, @ptrCast(@alignCast(out)));
}

// ---- fw_gfx (`fw_gfx.h`, `fw_gfx_tone.h`, `fw_gfx_dither.h`) ---------------
pub const FwGfxFormat = u8;
pub const k_ra8_gfx_format_rgb565: FwGfxFormat = 2;
pub const k_ra8_gfx_format_rgb888: FwGfxFormat = 3;
pub const k_ra8_gfx_format_argb8888: FwGfxFormat = 4;

pub const FwGfxSurface = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: FwGfxFormat = 0,
};

pub fn fw_gfx_init(fb: ?*anyopaque, width: u16, height: u16, format: FwGfxFormat) Ra8Err {
    return fw_gfx.abi.fw_gfx_init(fb, width, height, format);
}
pub fn fw_gfx_init_surface(s: ?*const FwGfxSurface) Ra8Err {
    return fw_gfx.abi.fw_gfx_init_surface(if (s) |ptr| @ptrCast(ptr) else null);
}
pub fn fw_gfx_deinit() Ra8Err {
    return fw_gfx.abi.fw_gfx_deinit();
}
pub fn fw_gfx_clear(color: u32) Ra8Err {
    return fw_gfx.abi.fw_gfx_clear(color);
}
pub fn fw_gfx_pixel(x: i32, y: i32, color: u32) Ra8Err {
    return fw_gfx.abi.fw_gfx_pixel(x, y, color);
}
pub fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) Ra8Err {
    return fw_gfx.abi.fw_gfx_rect(x, y, w, h, color, filled);
}

pub inline fn display_bind_gfx(fb: ?*const DisplayFb) Ra8Err {
    if (fb == null or fb.?.pixels == null) {
        return k_ra8_err_null_ptr;
    }
    const gfx_fmt: FwGfxFormat = switch (fb.?.pixfmt) {
        k_display_pixfmt_rgb565 => k_ra8_gfx_format_rgb565,
        k_display_pixfmt_rgb888 => k_ra8_gfx_format_rgb888,
        k_display_pixfmt_grey4, k_display_pixfmt_grey1 => return k_ra8_err_not_supported,
        else => return k_ra8_err_invalid_arg,
    };
    const surface: FwGfxSurface = .{
        .pixels = fb.?.pixels,
        .w = fb.?.width_px,
        .h = fb.?.height_px,
        .stride_bytes = fb.?.stride_bytes,
        .fmt = gfx_fmt,
    };
    return fw_gfx_init_surface(&surface);
}

pub const k_ra8_gfx_tone_knots: u16 = 16;
pub const k_ra8_gfx_tone_domain: u16 = 256;

pub const FwGfxToneLut = extern struct {
    level_gray8: [k_ra8_gfx_tone_knots]u8 = @splat(0),
};

pub const FwGfxToneMap = extern struct {
    level: [k_ra8_gfx_tone_domain]u8 = @splat(0),
    up_threshold: [k_ra8_gfx_tone_domain]u16 = @splat(0),
};

pub extern const k_ra8_gfx_tone_lut_nominal: FwGfxToneLut;
pub extern fn fw_gfx_tone_lut_validate(lut: ?*const FwGfxToneLut) callconv(.c) Ra8Err;
pub fn fw_gfx_tone_prepare(lut: ?*const FwGfxToneLut, out: ?*FwGfxToneMap) Ra8Err {
    return fw_gfx.abi.fw_gfx_tone_prepare(if (lut) |ptr| @ptrCast(ptr) else null, if (out) |ptr| @ptrCast(ptr) else null);
}
pub extern fn fw_gfx_tone_quantise(map: ?*const FwGfxToneMap, gray8: u8, thr: u8) callconv(.c) u8;

pub const FwGfxDitherConst = u8;
pub const k_ra8_gfx_dither_max_level: FwGfxDitherConst = 15;
pub const k_ra8_gfx_dither_nib_shift: FwGfxDitherConst = 4;

pub extern fn fw_gfx_dither_gray4_level(gray8: u8, x: i32, y: i32) callconv(.c) u8;
pub extern fn fw_gfx_dither_gray4_level_tone(map: ?*const FwGfxToneMap, gray8: u8, x: i32, y: i32) callconv(.c) u8;
pub extern fn fw_gfx_dither_gray8_to_gray4(
    src: ?[*]const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: ?[*]u8,
    out_cap: u32,
    out_size: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn fw_gfx_dither_gray8_to_gray4_tone(
    map: ?*const FwGfxToneMap,
    src: ?[*]const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: ?[*]u8,
    out_cap: u32,
    out_size: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn fw_gfx_blit_gray8_dither(src: ?[*]const u8, w: i32, h: i32, dst_x: i32, dst_y: i32) callconv(.c) Ra8Err;
pub fn fw_gfx_blit_gray8_dither_tone(
    map: ?*const FwGfxToneMap,
    src: ?[*]const u8,
    w: i32,
    h: i32,
    dst_x: i32,
    dst_y: i32,
) Ra8Err {
    return fw_gfx.abi.fw_gfx_blit_gray8_dither_tone(if (map) |ptr| @ptrCast(ptr) else null, src, w, h, dst_x, dst_y);
}

// ---- fw_mem (`fw_arena.h`, `fw_keycache.h`, `fw_tile_cache.h`, `fw_glyph_atlas.h`)
pub const FwArena = extern struct {
    base: ?[*]u8 = null,
    size: u32 = 0,
    used: u32 = 0,
    high_water: u32 = 0,
};

pub const FwKeycacheEvict = u8;
pub const fw_keycache_hash_fn = ?*const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const fw_keycache_render_fn = ?*const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) Ra8Err;

pub const FwKeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const FwKeycacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]FwKeycacheCell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: fw_keycache_render_fn = null,
    render_ctx: ?*anyopaque = null,
    evict: FwKeycacheEvict = 0,
    protected_pct: u8 = 0,
    hash: fw_keycache_hash_fn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const FwKeycache = extern struct {
    cfg: FwKeycacheCfg = .{},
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

pub const Ra8TileKey = extern struct {
    image_id: u32 = 0,
    tile_x: u16 = 0,
    tile_y: u16 = 0,
    zoom: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8TileDims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const Ra8Tile = extern struct {
    pixels: ?[*]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const ra8_tile_decode_fn = ?*const fn (?*anyopaque, ?*const Ra8TileKey, ?[*]u8, u32, ?*u16, ?*u16) callconv(.c) Ra8Err;

pub const FwTileCacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: ?[*]FwKeycacheCell = null,
    keys: ?[*]Ra8TileKey = null,
    dims: ?[*]Ra8TileDims = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const FwTileCache = extern struct {
    kc: FwKeycache = .{},
    decode: ra8_tile_decode_fn = null,
    decode_ctx: ?*anyopaque = null,
};

pub const Ra8TilePanDir = u8;
pub const k_ra8_tile_pan_none: Ra8TilePanDir = 0;
pub const k_ra8_tile_pan_left: Ra8TilePanDir = 1;
pub const k_ra8_tile_pan_right: Ra8TilePanDir = 2;
pub const k_ra8_tile_pan_up: Ra8TilePanDir = 3;
pub const k_ra8_tile_pan_down: Ra8TilePanDir = 4;

pub const Ra8TileRect = extern struct {
    tx0: u16 = 0,
    ty0: u16 = 0,
    tx1: u16 = 0,
    ty1: u16 = 0,
};

pub const Ra8TilePrefetchReq = extern struct {
    image_id: u32 = 0,
    view: Ra8TileRect = .{},
    tile_cols: u16 = 0,
    tile_rows: u16 = 0,
    zoom: u16 = 0,
    max_tiles: u16 = 0,
    dir: Ra8TilePanDir = 0,
};

pub extern fn fw_tile_cache_init(tc: ?*FwTileCache, cfg: ?*const FwTileCacheCfg) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_get(tc: ?*FwTileCache, key: ?*const Ra8TileKey, out_tile: ?*Ra8Tile) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_put(tc: ?*FwTileCache, pixels: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_capacity(tc: ?*const FwTileCache) callconv(.c) u32;
pub extern fn fw_tile_cache_prefetch(tc: ?*FwTileCache, key: ?*const Ra8TileKey) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_prefetch_pan(
    tc: ?*FwTileCache,
    req: ?*const Ra8TilePrefetchReq,
    out_warmed: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn fw_tile_cache_stats(
    tc: ?*const FwTileCache,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) callconv(.c) Ra8Err;

pub const Ra8GlyphKey = extern struct {
    glyph_id: u32 = 0,
    face_id: u16 = 0,
    size_px: u16 = 0,
    mode: u16 = 0,
    reserved: u16 = 0,
};

pub const Ra8GlyphDims = extern struct {
    w: u16 = 0,
    h: u16 = 0,
};

pub const Ra8Glyph = extern struct {
    bitmap: ?[*]const u8 = null,
    width: u16 = 0,
    height: u16 = 0,
};

pub const ra8_glyph_render_fn = ?*const fn (?*anyopaque, ?*const Ra8GlyphKey, ?[*]u8, u32, ?*u16, ?*u16) callconv(.c) Ra8Err;

pub const FwGlyphAtlasCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    meta: ?[*]FwKeycacheCell = null,
    keys: ?[*]Ra8GlyphKey = null,
    dims: ?[*]Ra8GlyphDims = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: ra8_glyph_render_fn = null,
    render_ctx: ?*anyopaque = null,
};

pub const FwGlyphAtlas = extern struct {
    kc: FwKeycache = .{},
    render: ra8_glyph_render_fn = null,
    render_ctx: ?*anyopaque = null,
};

pub extern fn fw_glyph_atlas_init(atlas: ?*FwGlyphAtlas, cfg: ?*const FwGlyphAtlasCfg) callconv(.c) Ra8Err;
pub extern fn fw_glyph_atlas_get(atlas: ?*FwGlyphAtlas, key: ?*const Ra8GlyphKey, out_glyph: ?*Ra8Glyph) callconv(.c) Ra8Err;
pub extern fn fw_glyph_atlas_put(atlas: ?*FwGlyphAtlas, bitmap: ?[*]const u8) callconv(.c) Ra8Err;
pub extern fn fw_glyph_atlas_stats(
    atlas: ?*const FwGlyphAtlas,
    out_hits: ?*u32,
    out_misses: ?*u32,
    out_evictions: ?*u32,
) callconv(.c) Ra8Err;

// ---- fw_jof & fw_longstrip (`jof.h`, `longstrip.h`) ------------------------
pub const JofCodec = u8;
pub const k_jof_codec_raw: JofCodec = 0;
pub const k_jof_codec_deflate: JofCodec = 1;

pub const JofInfo = extern struct {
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

pub const jof_pread_fn = ?*const fn (?*anyopaque, u64, ?[*]u8, usize, ?*usize) callconv(.c) Ra8Err;

pub const JofMemstore = extern struct {
    buf: ?[*]u8 = null,
    cap: usize = 0,
    len: usize = 0,
};

pub extern fn jof_memstore_pread(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) Ra8Err;
pub extern fn jof_parse(pread: jof_pread_fn, pread_ctx: ?*anyopaque, total_size: u64, out_info: ?*JofInfo) callconv(.c) Ra8Err;

pub const longstrip_blit_fn = ?*const fn (?*anyopaque, ?[*]const u8, u16, u16, u8, i32, i32) callconv(.c) Ra8Err;

pub const LongstripDecodeCtx = extern struct {
    pread: jof_pread_fn = null,
    pread_ctx: ?*anyopaque = null,
    info: JofInfo = .{},
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
};

pub const LongstripCfg = extern struct {
    pread: jof_pread_fn = null,
    pread_ctx: ?*anyopaque = null,
    atlas_size: u64 = 0,
    cache: ?*FwTileCache = null,
    image_id: u32 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    blit: longstrip_blit_fn = null,
    blit_ctx: ?*anyopaque = null,
};

pub const Longstrip = extern struct {
    info: JofInfo = .{},
    canvas_w: u32 = 0,
    canvas_h: u32 = 0,
    band_h: u16 = 0,
    band_count: u16 = 0,
    viewport_w: u16 = 0,
    viewport_h: u16 = 0,
    scroll_y: i32 = 0,
    max_scroll: i32 = 0,
    velocity: i32 = 0,
    cache: ?*FwTileCache = null,
    image_id: u32 = 0,
    blit: longstrip_blit_fn = null,
    blit_ctx: ?*anyopaque = null,
};

pub const LongstripRenderStats = extern struct {
    bands_drawn: u16 = 0,
    skipped: u16 = 0,
    covered_rows: u32 = 0,
};

pub const LongstripClipRect = extern struct {
    src_x: u16 = 0,
    src_y: u16 = 0,
    dst_x: i32 = 0,
    dst_y: i32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    visible: bool = false,
};

pub const longstrip_hw_blit_fn = ?*const fn (?*anyopaque, ?[*]const u8, u16, u16, u8, i32, i32, u16, u16) callconv(.c) Ra8Err;
pub const longstrip_hw_fill_fn = ?*const fn (?*anyopaque, i32, i32, u16, u16, u32) callconv(.c) Ra8Err;

pub const LongstripHwOps = extern struct {
    blit_band: longstrip_hw_blit_fn = null,
    fill_rect: longstrip_hw_fill_fn = null,
    ctx: ?*anyopaque = null,
};

pub const LongstripTarget = extern struct {
    fb565: ?*u16 = null,
    fb_pitch_px: u16 = 0,
    view_w: u16 = 0,
    view_h: u16 = 0,
    x_off: i32 = 0,
    prefer_hw: bool = false,
    hw: LongstripHwOps = .{},
};

pub extern fn longstrip_tile_decode(
    ctx: ?*anyopaque,
    key: ?*const Ra8TileKey,
    cell: ?[*]u8,
    cell_bytes: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn longstrip_open(wt: ?*Longstrip, cfg: ?*const LongstripCfg) callconv(.c) Ra8Err;
pub extern fn longstrip_set_viewport(wt: ?*Longstrip, viewport_w: u16, viewport_h: u16) callconv(.c) Ra8Err;
pub extern fn longstrip_clamp_scroll(wt: ?*const Longstrip, y: i32) callconv(.c) i32;
pub extern fn longstrip_band_at_y(wt: ?*const Longstrip, y: u32, out_band: ?*u16) callconv(.c) Ra8Err;
pub extern fn longstrip_visible_bands(
    wt: ?*const Longstrip,
    scroll_y: i32,
    out_first: ?*u16,
    out_last: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn longstrip_scroll_by(wt: ?*Longstrip, delta: i32) callconv(.c) Ra8Err;
pub extern fn longstrip_fling(wt: ?*Longstrip, v0: i32) callconv(.c) Ra8Err;
pub extern fn longstrip_tick(wt: ?*Longstrip) callconv(.c) bool;
pub extern fn longstrip_prefetch(wt: ?*Longstrip, depth: u16) callconv(.c) Ra8Err;
pub extern fn longstrip_render(wt: ?*Longstrip, stats: ?*LongstripRenderStats) callconv(.c) Ra8Err;
pub extern fn longstrip_clip_band(
    dst_x: i32,
    dst_y: i32,
    src_w: u16,
    src_h: u16,
    view_w: u16,
    view_h: u16,
    out: ?*LongstripClipRect,
) callconv(.c) Ra8Err;
pub extern fn longstrip_target_blit(
    target_ctx: ?*anyopaque,
    pixels: ?[*]const u8,
    src_w: u16,
    src_h: u16,
    bpp: u8,
    dst_x: i32,
    dst_y: i32,
) callconv(.c) Ra8Err;
pub extern fn longstrip_target_fill(
    target: ?*const LongstripTarget,
    x: i32,
    y: i32,
    w: u16,
    h: u16,
    argb8888: u32,
) callconv(.c) Ra8Err;

// ---- fw_imgdec (`fw_imgdec.h`, `fw_imgdec_scratch.h`) ----------------------
pub const FwImgdecFormat = u32;
pub const k_ra8_imgdec_format_none: FwImgdecFormat = 0;
pub const k_ra8_imgdec_format_jpeg: FwImgdecFormat = 1 << 0;
pub const k_ra8_imgdec_format_png: FwImgdecFormat = 1 << 1;
pub const k_ra8_imgdec_format_webp: FwImgdecFormat = 1 << 2;
pub const k_ra8_imgdec_format_gif: FwImgdecFormat = 1 << 3;
pub const k_ra8_imgdec_format_bmp: FwImgdecFormat = 1 << 4;
pub const k_ra8_imgdec_format_tga: FwImgdecFormat = 1 << 5;

pub const FwImgdecPixel = u32;
pub const k_ra8_imgdec_pixel_none: FwImgdecPixel = 0;
pub const k_ra8_imgdec_pixel_grey8: FwImgdecPixel = 1 << 0;
pub const k_ra8_imgdec_pixel_rgb888: FwImgdecPixel = 1 << 1;
pub const k_ra8_imgdec_pixel_rgba8888: FwImgdecPixel = 1 << 2;

pub const k_ra8_imgdec_dim_max: u32 = 16384;
pub const k_ra8_imgdec_scratch_align: u32 = 16;

pub const FwImgdecCaps = extern struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    scratch_bytes: u32 = 0,
    scratch_align: u32 = 0,
    dim_max: u32 = 0,
    streams: bool = false,
};

pub const FwImgdecReq = extern struct {
    bytes: ?[*]const u8 = null,
    byte_count: u32 = 0,
    arena: ?*FwArena = null,
    dst: ?[*]u8 = null,
    dst_bytes: u32 = 0,
    dst_stride: u32 = 0,
    format: FwImgdecFormat = 0,
    want: FwImgdecPixel = 0,
};

pub const FwImgdecImage = extern struct {
    width_px: u32 = 0,
    height_px: u32 = 0,
    stride: u32 = 0,
    used_bytes: u32 = 0,
    format: FwImgdecFormat = 0,
    pixel: FwImgdecPixel = 0,
    had_alpha: bool = false,
};

pub const FwImgdecGeom = extern struct {
    format: FwImgdecFormat = 0,
    width_px: u32 = 0,
    height_px: u32 = 0,
};

pub const FwImgdecIface = opaque {};
pub const FwImgdec = extern struct {
    iface: ?*const FwImgdecIface = null,
    ctx: ?*anyopaque = null,
};

pub const FwImgdecScratch = extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub fn fw_imgdec_get_caps(dec: ?*const FwImgdec, out: ?*FwImgdecCaps) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    const handle = dec orelse return k_ra8_err_null_ptr;
    return fw_imgdec.fabric.fetchCaps(@ptrCast(handle), @ptrCast(slot));
}
pub fn fw_imgdec_supports(
    dec: ?*const FwImgdec,
    format: FwImgdecFormat,
    pixel: FwImgdecPixel,
    out_ok: ?*bool,
) Ra8Err {
    const slot = out_ok orelse return k_ra8_err_null_ptr;
    const handle = dec orelse {
        slot.* = false;
        return k_ra8_err_null_ptr;
    };
    return fw_imgdec.fabric.supports(@ptrCast(handle), format, pixel, slot);
}
pub fn fw_imgdec_decode(
    dec: ?*const FwImgdec,
    req: ?*const FwImgdecReq,
    out: ?*FwImgdecImage,
) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    const handle = dec orelse return k_ra8_err_null_ptr;
    const request = req orelse {
        slot.* = .{};
        return k_ra8_err_null_ptr;
    };
    return fw_imgdec.fabric.decode(@ptrCast(handle), @ptrCast(request), @ptrCast(slot), fw_imgdec.arena_ops);
}
pub fn fw_imgdec_probe(
    dec: ?*const FwImgdec,
    bytes: ?[*]const u8,
    byte_count: u32,
    out: ?*FwImgdecGeom,
) Ra8Err {
    const slot = out orelse return k_ra8_err_null_ptr;
    const handle = dec orelse return k_ra8_err_null_ptr;
    const raw = bytes orelse return k_ra8_err_null_ptr;
    slot.* = .{};
    return fw_imgdec.fabric.probe(@ptrCast(handle), raw[0..byte_count], @ptrCast(slot));
}

// ---- fw_jpeg (`fw_jpeg_sw.h`, `fw_jpeg_sw_internal.h`, `fw_jpeg_imgdec.h`) -
pub const FwJpegSwQuality = u8;
pub const k_ra8_jpeg_sw_quality_min: FwJpegSwQuality = 1;
pub const k_ra8_jpeg_sw_quality_low: FwJpegSwQuality = 50;
pub const k_ra8_jpeg_sw_quality_default: FwJpegSwQuality = 75;
pub const k_ra8_jpeg_sw_quality_high: FwJpegSwQuality = 90;
pub const k_ra8_jpeg_sw_quality_max: FwJpegSwQuality = 100;

pub const k_ra8_jpeg_sw_stream_mcu_rows_max: u8 = 16;

pub const fw_jpeg_sw_pull_fn = ?*const fn (?*anyopaque, ?[*]u8, usize, ?*usize) callconv(.c) Ra8Err;
pub const fw_jpeg_sw_geom_fn = ?*const fn (?*anyopaque, u16, u16, u8, u16, ?*?[*]u8, ?*u32) callconv(.c) Ra8Err;
pub const fw_jpeg_sw_rows_fn = ?*const fn (?*anyopaque, ?[*]const u8, u16, u16, u16, u8) callconv(.c) Ra8Err;

pub extern fn fw_jpeg_imgdec_bind(out: ?*FwImgdec) callconv(.c) Ra8Err;
pub extern fn fw_jpeg_sw_get_dimensions(
    jpeg_buf: ?[*]const u8,
    jpeg_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn fw_jpeg_sw_decode(
    jpeg_buf: ?[*]const u8,
    jpeg_len: u32,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn fw_jpeg_sw_encode(
    rgb_buf: ?[*]const u8,
    width: u16,
    height: u16,
    quality: u8,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_len: ?*u32,
) callconv(.c) Ra8Err;
pub extern fn fw_jpeg_sw_decode_stripes(
    pull: fw_jpeg_sw_pull_fn,
    pull_ctx: ?*anyopaque,
    window: ?[*]u8,
    window_cap: u32,
    on_geom: fw_jpeg_sw_geom_fn,
    on_rows: fw_jpeg_sw_rows_fn,
    cb_ctx: ?*anyopaque,
) callconv(.c) Ra8Err;

pub const FwJpegBitreader = extern struct {
    buf: ?[*]const u8 = null,
    len: u32 = 0,
    pos: u32 = 0,
    acc: u32 = 0,
    nbits: u8 = 0,
    had_eoi: u8 = 0,
};

pub const FwJpegHtab = extern struct {
    bits: [16]u8 = @splat(0),
    vals: [256]u8 = @splat(0),
    huffcode: [256]u16 = @splat(0),
    huffsize: [256]u8 = @splat(0),
    mincode: [16]i32 = @splat(0),
    maxcode: [16]i32 = @splat(0),
    valptr: [16]u16 = @splat(0),
    total: u16 = 0,
};

pub extern fn priv_jpeg_sw_br_get_bits(br: ?*FwJpegBitreader, n: u8) callconv(.c) i32;
pub extern fn priv_jpeg_sw_htab_build(h: ?*FwJpegHtab) callconv(.c) void;
pub extern fn priv_jpeg_sw_htab_decode(br: ?*FwJpegBitreader, h: ?*const FwJpegHtab) callconv(.c) i32;

// ---- fw_webp (`fw_webp.h`, `ra8_webp_arena.h`, `fw_webp_imgdec.h`) ---------
pub const k_ra8_webp_max_dim: u32 = 8192;
pub const Ra8WebpArena = FwImgdecScratch;

pub fn ra8_webp_arena_bind(arena: ?*Ra8WebpArena) void {
    fw_webp.arenaBind(if (arena) |a| @ptrCast(a) else null);
}
pub fn ra8_webp_arena_unbind() void {
    fw_webp.arenaUnbind();
}
pub fn ra8_webp_arena_malloc(n: usize) ?*anyopaque {
    return fw_webp.arenaMalloc(n);
}
pub fn ra8_webp_arena_calloc(nmemb: usize, size: usize) ?*anyopaque {
    return fw_webp.arenaCalloc(nmemb, size);
}
pub fn ra8_webp_arena_free(p: ?*anyopaque) void {
    fw_webp.arenaFree(p);
}

pub fn fw_webp_get_info(data: ?[*]const u8, size: usize, out_w: ?*u32, out_h: ?*u32) Ra8Err {
    const raw = data orelse return k_ra8_err_null_ptr;
    const w = out_w orelse return k_ra8_err_null_ptr;
    const h = out_h orelse return k_ra8_err_null_ptr;
    return fw_webp.getInfo(raw[0..size], w, h);
}
pub fn fw_webp_decode_rgba(
    data: ?[*]const u8,
    size: usize,
    arena: ?*Ra8WebpArena,
    out_rgba: ?[*]u8,
    out_stride: usize,
    out_capacity: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) Ra8Err {
    const raw = data orelse return k_ra8_err_null_ptr;
    const scratch = arena orelse return k_ra8_err_null_ptr;
    const dst = out_rgba orelse return k_ra8_err_null_ptr;
    var w_tmp: u32 = 0;
    var h_tmp: u32 = 0;
    return fw_webp.decodeRgba(
        raw[0..size],
        @ptrCast(scratch),
        dst[0..out_capacity],
        out_stride,
        out_w orelse &w_tmp,
        out_h orelse &h_tmp,
    );
}
pub fn fw_webp_imgdec_bind(out: ?*FwImgdec, scratch: ?*Ra8WebpArena) Ra8Err {
    const dst = out orelse return k_ra8_err_null_ptr;
    const arena = scratch orelse return k_ra8_err_null_ptr;
    return fw_webp.imgdecBind(@ptrCast(dst), @ptrCast(arena));
}

// ---- fw_reflow image arena & imgdec (`ra8_img_arena.h`, `ra8_img_imgdec.h`)
pub const Ra8ImgArena = FwImgdecScratch;

pub extern fn ra8_img_arena_bind(arena: ?*Ra8ImgArena) callconv(.c) void;
pub extern fn ra8_img_arena_unbind() callconv(.c) void;
pub extern fn ra8_img_arena_malloc(n: usize) callconv(.c) ?*anyopaque;
pub extern fn ra8_img_arena_free(p: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_img_arena_realloc_sized(p: ?*anyopaque, oldsz: usize, newsz: usize) callconv(.c) ?*anyopaque;

// ---- stbtt guard, fw_epub, fw_reflow, and Ahem fixture ---------------------
pub extern fn ra8_stbtt_sfnt_dir_in_bounds(data: ?[*]const u8, len: usize, fontstart: u32) callconv(.c) bool;

const FixtureAhemSym = struct {
    extern const k_fixture_ahem: [1]u8;
};
pub const k_fixture_ahem: ?[*]const u8 = &FixtureAhemSym.k_fixture_ahem;
pub extern const k_fixture_ahem_len: u32;

comptime {
    std.debug.assert(@sizeOf(DisplayRect) == 8);
    std.debug.assert(@offsetOf(DisplayRect, "w") == 4);
    std.debug.assert(@sizeOf(DisplayCaps) == 20);
    std.debug.assert(@offsetOf(DisplayCaps, "stride_bytes") == 8);
    std.debug.assert(@offsetOf(DisplayFb, "width_px") == @sizeOf(usize));
    std.debug.assert(@sizeOf(DisplayPolicy) == 6);
    std.debug.assert(@offsetOf(DisplayPolicy, "clean_every") == 2);
    std.debug.assert(@offsetOf(DisplayPolicyDecision, "full_update") == 1);
    std.debug.assert(@sizeOf(DisplayHandle) == @sizeOf(usize) * 2);
    std.debug.assert(@sizeOf(Ra8TileKey) == 12);
    std.debug.assert(@sizeOf(Ra8GlyphKey) == 12);
}

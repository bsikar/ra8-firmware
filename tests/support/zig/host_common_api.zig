//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig host-test API surface for error codes (`fw_core.err`),
//! host fake MMIO/MMAP/xSPI-flash seams, MSTP clock control, and `fw_core.log`.

const fw_core = @import("fw_core");
const soc = @import("ra8_regs");

// ---- fw_core.err -----------------------------------------------------------
pub const Ra8Err = fw_core.err.Err;
pub const k_ra8_ok = fw_core.err.k_ra8_ok;
pub const k_ra8_fail = fw_core.err.k_ra8_fail;
pub const k_ra8_err_no_mem = fw_core.err.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = fw_core.err.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = fw_core.err.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = fw_core.err.k_ra8_err_timeout;
pub const k_ra8_err_busy = fw_core.err.k_ra8_err_busy;
pub const k_ra8_err_no_data = fw_core.err.k_ra8_err_no_data;
pub const k_ra8_err_would_block = fw_core.err.k_ra8_err_would_block;
pub const k_ra8_err_exists = fw_core.err.k_ra8_err_exists;
pub const k_ra8_err_empty = fw_core.err.k_ra8_err_empty;
pub const k_ra8_err_cancelled = fw_core.err.k_ra8_err_cancelled;
pub const k_ra8_err_not_initialized = fw_core.err.k_ra8_err_not_initialized;
pub const k_ra8_err_estop = fw_core.err.k_ra8_err_estop;
pub const k_ra8_err_not_empty = fw_core.err.k_ra8_err_not_empty;
pub const k_ra8_err_access_denied = fw_core.err.k_ra8_err_access_denied;

pub const k_ra8_err_hw_init_failed = fw_core.err.k_ra8_err_hw_init_failed;
pub const k_ra8_err_hw_not_ready = fw_core.err.k_ra8_err_hw_not_ready;
pub const k_ra8_err_hw_timeout = fw_core.err.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = fw_core.err.k_ra8_err_hw_error;
pub const k_ra8_err_gpio_conflict = fw_core.err.k_ra8_err_gpio_conflict;
pub const k_ra8_err_gpio_invalid_port = fw_core.err.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = fw_core.err.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
pub const k_ra8_err_hw_unmapped = fw_core.err.k_ra8_err_hw_unmapped;

pub const k_ra8_err_rtos_error = fw_core.err.k_ra8_err_rtos_error;
pub const k_ra8_err_rtos_thread_create = fw_core.err.k_ra8_err_rtos_thread_create;
pub const k_ra8_err_rtos_semaphore = fw_core.err.k_ra8_err_rtos_semaphore;
pub const k_ra8_err_rtos_mutex = fw_core.err.k_ra8_err_rtos_mutex;
pub const k_ra8_err_rtos_queue = fw_core.err.k_ra8_err_rtos_queue;
pub const k_ra8_err_rtos_timer = fw_core.err.k_ra8_err_rtos_timer;

pub const k_ra8_err_comm_error = fw_core.err.k_ra8_err_comm_error;
pub const k_ra8_err_spi_error = fw_core.err.k_ra8_err_spi_error;
pub const k_ra8_err_uart_error = fw_core.err.k_ra8_err_uart_error;
pub const k_ra8_err_i2c_error = fw_core.err.k_ra8_err_i2c_error;
pub const k_ra8_err_crc_mismatch = fw_core.err.k_ra8_err_crc_mismatch;
pub const k_ra8_err_protocol_error = fw_core.err.k_ra8_err_protocol_error;
pub const k_ra8_err_nack = fw_core.err.k_ra8_err_nack;
pub const k_ra8_err_conflict = fw_core.err.k_ra8_err_conflict;
pub const k_ra8_err_retry_limit = fw_core.err.k_ra8_err_retry_limit;

pub const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
pub const k_ra8_err_checksum_mismatch = fw_core.err.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_range_check_failed = fw_core.err.k_ra8_err_range_check_failed;
pub const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
pub const k_ra8_err_decomp_output_cap = fw_core.err.k_ra8_err_decomp_output_cap;
pub const k_ra8_err_decomp_ratio = fw_core.err.k_ra8_err_decomp_ratio;
pub const k_ra8_err_decomp_entries = fw_core.err.k_ra8_err_decomp_entries;
pub const k_ra8_err_decomp_depth = fw_core.err.k_ra8_err_decomp_depth;
pub const k_ra8_err_decomp_iterations = fw_core.err.k_ra8_err_decomp_iterations;

// ---- Host fake MMAP / MMIO / xSPI flash seams ------------------------------
pub extern fn ra8_fake_mmap_reset() callconv(.c) void;

pub const Ra8FakeMmioLimits = u8;
pub const k_ra8_fake_mmio_max_faults: Ra8FakeMmioLimits = 8;

pub extern fn ra8_fake_mmio_reset() callconv(.c) void;
pub extern fn ra8_fake_mmio_fail_wait(reg: ?*const volatile anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_fake_mmio_satisfy_after(reg: ?*const volatile anyopaque, n: u32) callconv(.c) Ra8Err;
pub extern fn ra8_fake_mmio_fail_nth_wait(reg: ?*const volatile anyopaque, n: u32) callconv(.c) Ra8Err;
pub extern fn ra8_fake_mmio_set_poll_hook(hook: ?*const fn () callconv(.c) void) callconv(.c) void;
pub extern fn ra8_fake_mmio_set_wait_hook(hook: ?*const fn (?*const volatile anyopaque, u32) callconv(.c) void) callconv(.c) void;

pub const Ra8FakeXspiFlashVals = u32;
pub const k_ra8_fake_xspi_flash_bytes: Ra8FakeXspiFlashVals = 0x1000000;
pub const k_ra8_fake_xspi_flash_jedec_id: Ra8FakeXspiFlashVals = 0x9D5A1A;
pub const k_ra8_fake_xspi_flash_status_idle: Ra8FakeXspiFlashVals = 0x02;
pub const k_ra8_fake_xspi_flash_busy_forever: Ra8FakeXspiFlashVals = 0xFFFFFFFF;

pub extern fn ra8_fake_xspi_flash_install() callconv(.c) void;
pub extern fn ra8_fake_xspi_flash_set_busy_polls(instance: u8, n: u32) callconv(.c) Ra8Err;

// ---- Host fake time / world seams ------------------------------------------
pub extern fn ra8_fake_time_reset() callconv(.c) void;
pub extern fn ra8_fake_time_advance_ms(n: u32) callconv(.c) void;

pub const Ra8FakeWorldLimits = u8;
pub const k_ra8_fake_world_max_regions: Ra8FakeWorldLimits = 16;

pub const Ra8FakeWorldAttr = u8;
pub const k_ra8_fake_world_attr_secure: Ra8FakeWorldAttr = 0;
pub const k_ra8_fake_world_attr_ns: Ra8FakeWorldAttr = 1;

pub extern fn ra8_fake_world_reset() callconv(.c) void;
pub extern fn ra8_fake_world_mark_ns(ptr: ?*const anyopaque, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_fake_world_mark_s(ptr: ?*const anyopaque, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_fake_world_check_ns_range(ptr: ?*const anyopaque, len: u32) callconv(.c) bool;

// ---- MSTP ------------------------------------------------------------------
pub const mstp = soc.mstp;
pub const Ra8Mstp = soc.mstp.ra8_mstp_t;
pub const ra8_mstp = soc.mstp.ra8_mstp;
pub const RMstpRegs = soc.mstp.r_mstp_regs_t;

pub const k_ra8_mstp_sram0 = soc.mstp.k_ra8_mstp_sram0;
pub const k_ra8_mstp_sram1 = soc.mstp.k_ra8_mstp_sram1;
pub const k_ra8_mstp_sram2 = soc.mstp.k_ra8_mstp_sram2;
pub const k_ra8_mstp_sram3 = soc.mstp.k_ra8_mstp_sram3;
pub const k_ra8_mstp_dmac0_dtc0 = soc.mstp.k_ra8_mstp_dmac0_dtc0;
pub const k_ra8_mstp_dmac1_dtc1 = soc.mstp.k_ra8_mstp_dmac1_dtc1;
pub const k_ra8_mstp_i3c = soc.mstp.k_ra8_mstp_i3c;
pub const k_ra8_mstp_iic2 = soc.mstp.k_ra8_mstp_iic2;
pub const k_ra8_mstp_iic1 = soc.mstp.k_ra8_mstp_iic1;
pub const k_ra8_mstp_iic0 = soc.mstp.k_ra8_mstp_iic0;
pub const k_ra8_mstp_usbfs = soc.mstp.k_ra8_mstp_usbfs;
pub const k_ra8_mstp_usbhs = soc.mstp.k_ra8_mstp_usbhs;
pub const k_ra8_mstp_ospi0 = soc.mstp.k_ra8_mstp_ospi0;
pub const k_ra8_mstp_ospi1 = soc.mstp.k_ra8_mstp_ospi1;
pub const k_ra8_mstp_spi1 = soc.mstp.k_ra8_mstp_spi1;
pub const k_ra8_mstp_spi0 = soc.mstp.k_ra8_mstp_spi0;
pub const k_ra8_mstp_sci9 = soc.mstp.k_ra8_mstp_sci9;
pub const k_ra8_mstp_sci8 = soc.mstp.k_ra8_mstp_sci8;
pub const k_ra8_mstp_sci7 = soc.mstp.k_ra8_mstp_sci7;
pub const k_ra8_mstp_sci6 = soc.mstp.k_ra8_mstp_sci6;
pub const k_ra8_mstp_sci5 = soc.mstp.k_ra8_mstp_sci5;
pub const k_ra8_mstp_sci4 = soc.mstp.k_ra8_mstp_sci4;
pub const k_ra8_mstp_sci3 = soc.mstp.k_ra8_mstp_sci3;
pub const k_ra8_mstp_sci2 = soc.mstp.k_ra8_mstp_sci2;
pub const k_ra8_mstp_sci1 = soc.mstp.k_ra8_mstp_sci1;
pub const k_ra8_mstp_sci0 = soc.mstp.k_ra8_mstp_sci0;
pub const k_ra8_mstp_cac = soc.mstp.k_ra8_mstp_cac;
pub const k_ra8_mstp_crc = soc.mstp.k_ra8_mstp_crc;
pub const k_ra8_mstp_glcdc = soc.mstp.k_ra8_mstp_glcdc;
pub const k_ra8_mstp_drw = soc.mstp.k_ra8_mstp_drw;
pub const k_ra8_mstp_ssie1 = soc.mstp.k_ra8_mstp_ssie1;
pub const k_ra8_mstp_ssie0 = soc.mstp.k_ra8_mstp_ssie0;
pub const k_ra8_mstp_mipi_dsi = soc.mstp.k_ra8_mstp_mipi_dsi;
pub const k_ra8_mstp_sdhi1 = soc.mstp.k_ra8_mstp_sdhi1;
pub const k_ra8_mstp_sdhi0 = soc.mstp.k_ra8_mstp_sdhi0;
pub const k_ra8_mstp_doc = soc.mstp.k_ra8_mstp_doc;
pub const k_ra8_mstp_elc = soc.mstp.k_ra8_mstp_elc;
pub const k_ra8_mstp_ceu = soc.mstp.k_ra8_mstp_ceu;
pub const k_ra8_mstp_mipi_csi = soc.mstp.k_ra8_mstp_mipi_csi;
pub const k_ra8_mstp_pdmif = soc.mstp.k_ra8_mstp_pdmif;
pub const k_ra8_mstp_canfd1 = soc.mstp.k_ra8_mstp_canfd1;
pub const k_ra8_mstp_canfd0 = soc.mstp.k_ra8_mstp_canfd0;
pub const k_ra8_mstp_ethphyclk = soc.mstp.k_ra8_mstp_ethphyclk;
pub const k_ra8_mstp_eswm = soc.mstp.k_ra8_mstp_eswm;
pub const k_ra8_mstp_rsip = soc.mstp.k_ra8_mstp_rsip;
pub const k_ra8_mstp_agt1 = soc.mstp.k_ra8_mstp_agt1;
pub const k_ra8_mstp_agt0 = soc.mstp.k_ra8_mstp_agt0;
pub const k_ra8_mstp_pdg = soc.mstp.k_ra8_mstp_pdg;
pub const k_ra8_mstp_poeg_d = soc.mstp.k_ra8_mstp_poeg_d;
pub const k_ra8_mstp_poeg_c = soc.mstp.k_ra8_mstp_poeg_c;
pub const k_ra8_mstp_poeg_b = soc.mstp.k_ra8_mstp_poeg_b;
pub const k_ra8_mstp_poeg_a = soc.mstp.k_ra8_mstp_poeg_a;
pub const k_ra8_mstp_dac12_1 = soc.mstp.k_ra8_mstp_dac12_1;
pub const k_ra8_mstp_dac12_0 = soc.mstp.k_ra8_mstp_dac12_0;
pub const k_ra8_mstp_adc16h = soc.mstp.k_ra8_mstp_adc16h;
pub const k_ra8_mstp_tsn = soc.mstp.k_ra8_mstp_tsn;
pub const k_ra8_mstp_acmphs3 = soc.mstp.k_ra8_mstp_acmphs3;
pub const k_ra8_mstp_acmphs2 = soc.mstp.k_ra8_mstp_acmphs2;
pub const k_ra8_mstp_acmphs1 = soc.mstp.k_ra8_mstp_acmphs1;
pub const k_ra8_mstp_acmphs0 = soc.mstp.k_ra8_mstp_acmphs0;
pub const k_ra8_mstp_ulpt1 = soc.mstp.k_ra8_mstp_ulpt1;
pub const k_ra8_mstp_ulpt0 = soc.mstp.k_ra8_mstp_ulpt0;
pub const k_ra8_mstp_gpt13 = soc.mstp.k_ra8_mstp_gpt13;
pub const k_ra8_mstp_gpt12 = soc.mstp.k_ra8_mstp_gpt12;
pub const k_ra8_mstp_gpt11 = soc.mstp.k_ra8_mstp_gpt11;
pub const k_ra8_mstp_gpt10 = soc.mstp.k_ra8_mstp_gpt10;
pub const k_ra8_mstp_gpt4_9 = soc.mstp.k_ra8_mstp_gpt4_9;
pub const k_ra8_mstp_gpt3 = soc.mstp.k_ra8_mstp_gpt3;
pub const k_ra8_mstp_gpt2 = soc.mstp.k_ra8_mstp_gpt2;
pub const k_ra8_mstp_gpt1 = soc.mstp.k_ra8_mstp_gpt1;
pub const k_ra8_mstp_gpt0 = soc.mstp.k_ra8_mstp_gpt0;

pub extern fn ra8_mstp_init() callconv(.c) Ra8Err;
pub extern fn ra8_mstp_enable(id: Ra8Mstp) callconv(.c) Ra8Err;
pub extern fn ra8_mstp_disable(id: Ra8Mstp) callconv(.c) Ra8Err;
pub extern fn ra8_mstp_get_refcount(id: Ra8Mstp, out_ref: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_mstp_is_stopped(id: Ra8Mstp, out_stopped: ?*bool) callconv(.c) Ra8Err;

// ---- Logging (via fw_core.log) ---------------------------------------------
pub const Ra8LogByteSinkFn = ?fw_core.log.ByteSinkFn;

pub fn ra8_log_emit_error(tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
    fw_core.log.emitError(tag orelse "", message orelse "");
}

pub fn ra8_log_emit_warn(tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
    fw_core.log.emitWarn(tag orelse "", message orelse "");
}

pub fn ra8_log_emit_info(tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
    fw_core.log.emitInfo(tag orelse "", message orelse "");
}

pub fn ra8_log_emit_error_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: u32) void {
    fw_core.log.emitErrorVal(tag orelse "", message orelse "", value);
}

pub fn ra8_log_emit_info_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: u32) void {
    fw_core.log.emitInfoVal(tag orelse "", message orelse "", value);
}

pub fn ra8_log_emit_debug(tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
    fw_core.log.emitDebug(tag orelse "", message orelse "");
}

pub fn ra8_log_set_byte_sink(sink: Ra8LogByteSinkFn, ctx: ?*anyopaque) void {
    fw_core.log.setByteSink(sink, ctx);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig host-test compatibility surface for `tests/hal`, `tests/mocks`,
//! `tests/core`, and `tests/if` (`RA8FW-1851`).
//!
//! Re-exports canonical `fw_core.err` codes, host fake MMAP/MMIO/time/IRQ/world/
//! DMA/xSPI seams, MSTP clock control, `ra8_log`, `ra8_time`, `ra8_isr`,
//! `ra8_dma`, `ra8_hw_err` inline wait helpers, `ra8_port_constants`, and
//! `ra8_board_memmap` / `ra8_target_model` bus constants.

pub const fw_core = @import("fw_core");
pub const soc = @import("soc_ra8");

// ---- fw_core.err -----------------------------------------------------------
pub const ra8_err_t = fw_core.err.ra8_err_t;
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

pub inline fn ra8_err_is_ok(err: ra8_err_t) bool {
    return err == k_ra8_ok;
}
pub inline fn ra8_err_is_err(err: ra8_err_t) bool {
    return err != k_ra8_ok;
}
pub extern fn ra8_err_to_str(err: ra8_err_t) callconv(.c) [*:0]const u8;

// ---- Host fake MMAP / MMIO / Time / IRQ / World / DMA / xSPI seams ---------
pub extern fn ra8_fake_mmap_reset() callconv(.c) void;

pub const ra8_fake_mmio_limits_t = u8;
pub const k_ra8_fake_mmio_max_faults: ra8_fake_mmio_limits_t = 8;

pub extern fn ra8_fake_mmio_reset() callconv(.c) void;
pub extern fn ra8_fake_mmio_fail_wait(reg: ?*const volatile anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_mmio_satisfy_after(reg: ?*const volatile anyopaque, n: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_mmio_fail_nth_wait(reg: ?*const volatile anyopaque, n: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_mmio_set_poll_hook(hook: ?*const fn () callconv(.c) void) callconv(.c) void;
pub extern fn ra8_fake_mmio_set_wait_hook(hook: ?*const fn (?*const volatile anyopaque, u32) callconv(.c) void) callconv(.c) void;
pub extern fn ra8_fake_mmio_wait_eval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) callconv(.c) bool;
pub extern fn ra8_fake_mmio_poll(reg: ?*const volatile anyopaque, iter: u32, flag_set: bool) callconv(.c) bool;
pub extern fn ra8_fake_mmio_read_to_set32(reg: ?*volatile u32, set_mask: u32) callconv(.c) u32;
pub extern fn ra8_fake_mmio_write1_clear32(reg: ?*volatile u32, w1c_mask: u32, value: u32) callconv(.c) void;

pub extern fn ra8_fake_time_reset() callconv(.c) void;
pub extern fn ra8_fake_time_advance_ms(n: u32) callconv(.c) void;

pub const ra8_elc_event_t = soc.elc.ra8_elc_event_t;
pub extern fn ra8_fake_irq_fire(event: ra8_elc_event_t) callconv(.c) ra8_err_t;

pub const ra8_fake_world_limits_t = u8;
pub const k_ra8_fake_world_max_regions: ra8_fake_world_limits_t = 16;

pub const ra8_fake_world_attr_t = u8;
pub const k_ra8_fake_world_attr_secure: ra8_fake_world_attr_t = 0;
pub const k_ra8_fake_world_attr_ns: ra8_fake_world_attr_t = 1;

pub extern fn ra8_fake_world_reset() callconv(.c) void;
pub extern fn ra8_fake_world_mark_ns(ptr: ?*const anyopaque, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_world_mark_s(ptr: ?*const anyopaque, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_world_check_ns_range(ptr: ?*const anyopaque, len: u32) callconv(.c) bool;

pub extern fn ra8_fake_dma_memcpy(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fake_dma_complete(channel: u8) callconv(.c) ra8_err_t;

pub const ra8_fake_xspi_flash_vals_t = u32;
pub const k_ra8_fake_xspi_flash_bytes: ra8_fake_xspi_flash_vals_t = 0x100_0000;
pub const k_ra8_fake_xspi_flash_jedec_id: ra8_fake_xspi_flash_vals_t = 0x9D5A1A;
pub const k_ra8_fake_xspi_flash_status_idle: ra8_fake_xspi_flash_vals_t = 0x02;
pub const k_ra8_fake_xspi_flash_busy_forever: ra8_fake_xspi_flash_vals_t = 0xFFFF_FFFF;

pub extern fn ra8_fake_xspi_flash_install() callconv(.c) void;
pub extern fn ra8_fake_xspi_flash_set_busy_polls(instance: u8, n: u32) callconv(.c) ra8_err_t;

// ---- ra8_hw_err.h ----------------------------------------------------------
pub const ra8_hw_err_budget_t = u32;
pub const k_ra8_hw_budget_short: ra8_hw_err_budget_t = 0x0000_0400;
pub const k_ra8_hw_budget_medium: ra8_hw_err_budget_t = 0x0000_4000;
pub const k_ra8_hw_budget_long: ra8_hw_err_budget_t = 0x0004_0000;
pub const k_ra8_hw_budget_xlong: ra8_hw_err_budget_t = 0x0040_0000;

pub inline fn ra8_hw_wait_flag_set8(reg: ?*const volatile u8, mask: u8, budget: u32) ra8_err_t {
    const ptr = reg orelse return k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) != 0)) {
            return k_ra8_ok;
        }
    }
    return k_ra8_err_hw_timeout;
}

pub inline fn ra8_hw_wait_flag_clear8(reg: ?*const volatile u8, mask: u8, budget: u32) ra8_err_t {
    const ptr = reg orelse return k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) == 0)) {
            return k_ra8_ok;
        }
    }
    return k_ra8_err_hw_timeout;
}

pub inline fn ra8_hw_wait_flag_set32(reg: ?*const volatile u32, mask: u32, budget: u32) ra8_err_t {
    const ptr = reg orelse return k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) != 0)) {
            return k_ra8_ok;
        }
    }
    return k_ra8_err_hw_timeout;
}

pub inline fn ra8_hw_wait_flag_clear32(reg: ?*const volatile u32, mask: u32, budget: u32) ra8_err_t {
    const ptr = reg orelse return k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) == 0)) {
            return k_ra8_ok;
        }
    }
    return k_ra8_err_hw_timeout;
}

// ---- ra8_time.h ------------------------------------------------------------
pub extern fn ra8_time_init(cpu_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_time_ms() callconv(.c) u32;
pub extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
pub extern fn ra8_time_on_tick() callconv(.c) void;
pub extern fn ra8_now_ms() callconv(.c) u32;
pub extern fn ra8_sleep_ms(ms: u32) callconv(.c) void;

// ---- ra8_mstp.h ------------------------------------------------------------
pub const ra8_mstp_t = soc.mstp.ra8_mstp_t;
pub extern fn ra8_mstp_init() callconv(.c) ra8_err_t;
pub extern fn ra8_mstp_enable(id: ra8_mstp_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mstp_disable(id: ra8_mstp_t) callconv(.c) ra8_err_t;
pub extern fn ra8_mstp_get_refcount(id: ra8_mstp_t, out_ref: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_mstp_is_stopped(id: ra8_mstp_t, out_stopped: ?*bool) callconv(.c) ra8_err_t;

// ---- ra8_isr.h -------------------------------------------------------------
pub const ra8_isr_slot_count_t = u16;
pub const k_ra8_isr_slot_count: ra8_isr_slot_count_t = 96;

pub const ra8_isr_prio_t = u8;
pub const k_ra8_isr_prio_max: ra8_isr_prio_t = 15;
pub const k_ra8_isr_prio_default: ra8_isr_prio_t = 8;

pub const ra8_isr_invalid_slot_t = u16;
pub const k_ra8_isr_slot_none: ra8_isr_invalid_slot_t = 0xFFFF;

pub const ra8_isr_handler_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_isr_init() callconv(.c) ra8_err_t;
pub extern fn ra8_isr_register(
    event: ra8_elc_event_t,
    handler: ra8_isr_handler_t,
    ctx: ?*anyopaque,
    priority: u8,
    out_slot: ?*u16,
) callconv(.c) ra8_err_t;
pub extern fn ra8_isr_unregister(event: ra8_elc_event_t) callconv(.c) ra8_err_t;
pub extern fn ra8_isr_dispatch(slot: u16) callconv(.c) void;
pub extern fn ra8_isr_set_priority(event: ra8_elc_event_t, priority: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_isr_lookup_slot(event: ra8_elc_event_t, out_slot: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_isr_set_dtc(slot: u16, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_isr_globals_enable() callconv(.c) void;
pub extern fn ra8_isr_globals_disable() callconv(.c) void;

// ---- ra8_dma.h -------------------------------------------------------------
pub const ra8_dma_channel_count_t = u8;
pub const k_ra8_dma_channel_count: ra8_dma_channel_count_t = 8;

pub const ra8_dma_invalid_channel_t = u8;
pub const k_ra8_dma_channel_none: ra8_dma_invalid_channel_t = 0xFF;

pub const ra8_dmac_width_t = u8;
pub const k_ra8_dmac_width_byte: ra8_dmac_width_t = 0;
pub const k_ra8_dmac_width_half: ra8_dmac_width_t = 1;
pub const k_ra8_dmac_width_word: ra8_dmac_width_t = 2;

pub const ra8_dma_complete_fn_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub const ra8_dma_request_t = extern struct {
    src_addr: usize = 0,
    dst_addr: usize = 0,
    count: u16 = 0,
    width: ra8_dmac_width_t = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    trigger: ra8_elc_event_t = 0,
    on_complete: ra8_dma_complete_fn_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_dma_init() callconv(.c) ra8_err_t;
pub extern fn ra8_dma_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_dma_request(req: ?*const ra8_dma_request_t, out_channel: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dma_release(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_dma_channel_is_busy(channel: u8, out_busy: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_dma_fake_peek_request(channel: u8) callconv(.c) ?*const ra8_dma_request_t;
pub extern fn ra8_dma_dispatch_complete(channel: u8) callconv(.c) void;

// ---- ra8_port_constants.h --------------------------------------------------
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
pub inline fn RA8_PIN_PORT(p: ra8_port_pin_t) ra8_port_t {
    return @truncate((p >> 8) & 0xFF);
}
pub inline fn RA8_PIN_PIN(p: ra8_port_pin_t) ra8_pin_t {
    return @truncate(p & 0xFF);
}

pub const ra8_pin_dir_t = u8;
pub const k_ra8_dir_input: ra8_pin_dir_t = 0;
pub const k_ra8_dir_output: ra8_pin_dir_t = 1;

pub const ra8_level_t = u8;
pub const k_ra8_level_low: ra8_level_t = 0;
pub const k_ra8_level_high: ra8_level_t = 1;

pub const ra8_pin_pull_t = u8;
pub const k_ra8_pull_none: ra8_pin_pull_t = 0;
pub const k_ra8_pull_up: ra8_pin_pull_t = 1;
pub const k_ra8_pull_down: ra8_pin_pull_t = 2;

pub const ra8_pin_drive_t = u8;
pub const k_ra8_drive_low: ra8_pin_drive_t = 0;
pub const k_ra8_drive_medium: ra8_pin_drive_t = 1;
pub const k_ra8_drive_high: ra8_pin_drive_t = 2;
pub const k_ra8_drive_highest: ra8_pin_drive_t = 3;

// ---- ra8_log.h -------------------------------------------------------------
pub const RA8_LOG_LEVEL_NONE: c_int = 0;
pub const RA8_LOG_LEVEL_ERROR: c_int = 1;
pub const RA8_LOG_LEVEL_WARN: c_int = 2;
pub const RA8_LOG_LEVEL_INFO: c_int = 3;
pub const RA8_LOG_LEVEL_DEBUG: c_int = 4;

pub const ra8_log_level_t = u8;
pub const k_ra8_log_level_none: ra8_log_level_t = 0;
pub const k_ra8_log_level_error: ra8_log_level_t = 1;
pub const k_ra8_log_level_warn: ra8_log_level_t = 2;
pub const k_ra8_log_level_info: ra8_log_level_t = 3;
pub const k_ra8_log_level_debug: ra8_log_level_t = 4;

pub const ra8_log_byte_sink_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_log_init() callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(fn_ptr: ra8_log_byte_sink_fn_t, ctx: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_log_emit_error(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_warn(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_info(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_debug(tag: ?[*:0]const u8, message: ?[*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_error_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: u32) callconv(.c) void;
pub extern fn ra8_log_emit_warn_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: u32) callconv(.c) void;
pub extern fn ra8_log_emit_info_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: u32) callconv(.c) void;
pub extern fn ra8_log_emit_debug_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: i32) callconv(.c) void;

pub inline fn ra8_log_error(tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
    ra8_log_emit_error(tag, message);
}
pub inline fn ra8_log_warn(tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
    ra8_log_emit_warn(tag, message);
}
pub inline fn ra8_log_info(tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
    ra8_log_emit_info(tag, message);
}
pub inline fn ra8_log_debug(tag: ?[*:0]const u8, message: ?[*:0]const u8) void {
    ra8_log_emit_debug(tag, message);
}
pub inline fn ra8_log_error_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: u32) void {
    ra8_log_emit_error_val(tag, message, value);
}
pub inline fn ra8_log_warn_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: u32) void {
    ra8_log_emit_warn_val(tag, message, value);
}
pub inline fn ra8_log_info_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: u32) void {
    ra8_log_emit_info_val(tag, message, value);
}
pub inline fn ra8_log_debug_val(tag: ?[*:0]const u8, message: ?[*:0]const u8, value: i32) void {
    ra8_log_emit_debug_val(tag, message, value);
}

// ---- ra8_board_memmap.h & ra8_target_model.h -------------------------------
pub const ra8_board_memmap_base_t = usize;
pub const k_ra8_board_mram_base: ra8_board_memmap_base_t = 0x0200_0000;
pub const k_ra8_board_ofs_cfg_base: ra8_board_memmap_base_t = 0x02C9_F000;
pub const k_ra8_board_ofs_otp_base: ra8_board_memmap_base_t = 0x02E0_7000;
pub const k_ra8_board_itcm_base: ra8_board_memmap_base_t = 0x0000_0000;
pub const k_ra8_board_dtcm_base: ra8_board_memmap_base_t = 0x2000_0000;
pub const k_ra8_board_sram_base: ra8_board_memmap_base_t = 0x2200_0000;
pub const k_ra8_board_noinit_base: ra8_board_memmap_base_t = 0x220F_FF00;
pub const k_ra8_board_sdram_base: ra8_board_memmap_base_t = 0x6800_0000;
pub const k_ra8_board_ns_mram_base: ra8_board_memmap_base_t = 0x1208_0000;
pub const k_ra8_board_ns_sram_base: ra8_board_memmap_base_t = 0x3210_0000;

pub const ra8_board_memmap_size_t = u32;
pub const k_ra8_board_mram_size: ra8_board_memmap_size_t = 0x0010_0000;
pub const k_ra8_board_ofs_cfg_size: ra8_board_memmap_size_t = 0x0000_0800;
pub const k_ra8_board_ofs_otp_size: ra8_board_memmap_size_t = 0x0001_1000;
pub const k_ra8_board_itcm_size: ra8_board_memmap_size_t = 0x0001_0000;
pub const k_ra8_board_dtcm_size: ra8_board_memmap_size_t = 0x0001_0000;
pub const k_ra8_board_sram_size: ra8_board_memmap_size_t = 0x000F_FF00;
pub const k_ra8_board_noinit_size: ra8_board_memmap_size_t = 0x0000_0100;
pub const k_ra8_board_sdram_size: ra8_board_memmap_size_t = 0x0400_0000;
pub const k_ra8_board_ns_mram_size: ra8_board_memmap_size_t = 0x0008_0000;
pub const k_ra8_board_ns_sram_size: ra8_board_memmap_size_t = 0x000A_0000;

pub const ra8_target_model_bus_t = usize;
pub const k_ra8_periph_bus_base_addr: ra8_target_model_bus_t = 0x4000_0000;
pub const k_ra8_idau_ns_alias_offset: ra8_target_model_bus_t = 0x1000_0000;
pub const k_ra8_periph_bus_ns_base_addr: ra8_target_model_bus_t = 0x5000_0000;
pub const k_ra8_cpscu_base_addr: ra8_target_model_bus_t = 0x4000_8000;
pub const k_ra8_pscu_base_addr: ra8_target_model_bus_t = 0x4020_4000;
pub const k_ra8_pscu_psarb_addr: ra8_target_model_bus_t = 0x4020_4004;
pub const k_ra8_pscu_psarc_addr: ra8_target_model_bus_t = 0x4020_4008;
pub const k_ra8_pscu_psard_addr: ra8_target_model_bus_t = 0x4020_400C;
pub const k_ra8_pscu_psare_addr: ra8_target_model_bus_t = 0x4020_4010;
pub const k_ra8_samon_cms_addr: ra8_target_model_bus_t = 0x4020_4030;
pub const k_ra8_samon_sfs_addr: ra8_target_model_bus_t = 0x4020_403C;
pub const k_ra8_core_ppb_base_addr: ra8_target_model_bus_t = 0xE000_0000;
pub const k_ra8_core_itm_base_addr: ra8_target_model_bus_t = 0xE000_0000;
pub const k_ra8_core_dwt_base_addr: ra8_target_model_bus_t = 0xE000_1000;
pub const k_ra8_core_fpb_base_addr: ra8_target_model_bus_t = 0xE000_2000;
pub const k_ra8_core_scs_base_addr: ra8_target_model_bus_t = 0xE000_E000;
pub const k_ra8_core_itns_base_addr: ra8_target_model_bus_t = 0xE000_E380;
pub const k_ra8_core_scb_base_addr: ra8_target_model_bus_t = 0xE000_ED00;
pub const k_ra8_core_dcb_base_addr: ra8_target_model_bus_t = 0xE000_EDF0;
pub const k_ra8_core_scs_ns_base_addr: ra8_target_model_bus_t = 0xE002_E000;
pub const k_ra8_core_scb_ns_base_addr: ra8_target_model_bus_t = 0xE002_ED00;

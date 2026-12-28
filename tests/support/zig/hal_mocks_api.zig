//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig host-test API surface for `tests/hal`, `tests/mocks`,
//! `tests/core`, and `tests/if` (`RA8FW-1851`).
//!
//! Re-exports canonical `fw_core.err` codes, host fake MMAP/MMIO/time/IRQ/world/
//! DMA/xSPI seams, MSTP clock control, `ra8_log`, `ra8_time`, `ra8_isr`,
//! `ra8_dma`, `ra8_hw_err` inline wait helpers, `ra8_port_constants`, and
//! `ra8_board_memmap` / `ra8_target_model` bus constants.

pub const fw_core = @import("fw_core");
pub const soc = @import("ra8_regs");
const common = @import("host_common_api");

// ---- fw_core.err -----------------------------------------------------------
pub const Ra8Err = fw_core.err.ra8_err_t;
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

pub inline fn ra8_err_is_ok(err: Ra8Err) bool {
    return err == k_ra8_ok;
}
pub inline fn ra8_err_is_err(err: Ra8Err) bool {
    return err != k_ra8_ok;
}
pub extern fn ra8_err_to_str(err: Ra8Err) callconv(.c) [*:0]const u8;

// ---- Host fake MMAP / MMIO / Time / IRQ / World / DMA / xSPI seams ---------
pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;

pub const Ra8FakeMmioLimits = common.Ra8FakeMmioLimits;
pub const k_ra8_fake_mmio_max_faults = common.k_ra8_fake_mmio_max_faults;

pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_satisfy_after = common.ra8_fake_mmio_satisfy_after;
pub const ra8_fake_mmio_fail_nth_wait = common.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = common.ra8_fake_mmio_set_poll_hook;
pub const ra8_fake_mmio_set_wait_hook = common.ra8_fake_mmio_set_wait_hook;
pub extern fn ra8_fake_mmio_wait_eval(reg: ?*const volatile anyopaque, iter: u32, real_cond: bool) callconv(.c) bool;
pub extern fn ra8_fake_mmio_poll(reg: ?*const volatile anyopaque, iter: u32, flag_set: bool) callconv(.c) bool;
pub extern fn ra8_fake_mmio_read_to_set32(reg: ?*volatile u32, set_mask: u32) callconv(.c) u32;
pub extern fn ra8_fake_mmio_write1_clear32(reg: ?*volatile u32, w1c_mask: u32, value: u32) callconv(.c) void;

pub const ra8_fake_time_reset = common.ra8_fake_time_reset;
pub const ra8_fake_time_advance_ms = common.ra8_fake_time_advance_ms;

pub const Ra8ElcEvent = soc.elc.ra8_elc_event_t;
pub extern fn ra8_fake_irq_fire(event: Ra8ElcEvent) callconv(.c) Ra8Err;

pub const Ra8FakeWorldLimits = common.Ra8FakeWorldLimits;
pub const k_ra8_fake_world_max_regions = common.k_ra8_fake_world_max_regions;

pub const Ra8FakeWorldAttr = common.Ra8FakeWorldAttr;
pub const k_ra8_fake_world_attr_secure = common.k_ra8_fake_world_attr_secure;
pub const k_ra8_fake_world_attr_ns = common.k_ra8_fake_world_attr_ns;

pub const ra8_fake_world_reset = common.ra8_fake_world_reset;
pub const ra8_fake_world_mark_ns = common.ra8_fake_world_mark_ns;
pub const ra8_fake_world_mark_s = common.ra8_fake_world_mark_s;
pub const ra8_fake_world_check_ns_range = common.ra8_fake_world_check_ns_range;

pub extern fn ra8_fake_dma_memcpy(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_fake_dma_complete(channel: u8) callconv(.c) Ra8Err;

pub const Ra8FakeXspiFlashVals = common.Ra8FakeXspiFlashVals;
pub const k_ra8_fake_xspi_flash_bytes = common.k_ra8_fake_xspi_flash_bytes;
pub const k_ra8_fake_xspi_flash_jedec_id = common.k_ra8_fake_xspi_flash_jedec_id;
pub const k_ra8_fake_xspi_flash_status_idle = common.k_ra8_fake_xspi_flash_status_idle;
pub const k_ra8_fake_xspi_flash_busy_forever = common.k_ra8_fake_xspi_flash_busy_forever;

pub const ra8_fake_xspi_flash_install = common.ra8_fake_xspi_flash_install;
pub const ra8_fake_xspi_flash_set_busy_polls = common.ra8_fake_xspi_flash_set_busy_polls;

// ---- ra8_hw_err.h ----------------------------------------------------------
pub const Ra8HwErrBudget = u32;
pub const k_ra8_hw_budget_short: Ra8HwErrBudget = 0x0000_0400;
pub const k_ra8_hw_budget_medium: Ra8HwErrBudget = 0x0000_4000;
pub const k_ra8_hw_budget_long: Ra8HwErrBudget = 0x0004_0000;
pub const k_ra8_hw_budget_xlong: Ra8HwErrBudget = 0x0040_0000;

pub inline fn ra8_hw_wait_flag_set8(reg: ?*const volatile u8, mask: u8, budget: u32) Ra8Err {
    const ptr = reg orelse return k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) != 0)) {
            return k_ra8_ok;
        }
    }
    return k_ra8_err_hw_timeout;
}

pub inline fn ra8_hw_wait_flag_clear8(reg: ?*const volatile u8, mask: u8, budget: u32) Ra8Err {
    const ptr = reg orelse return k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) == 0)) {
            return k_ra8_ok;
        }
    }
    return k_ra8_err_hw_timeout;
}

pub inline fn ra8_hw_wait_flag_set32(reg: ?*const volatile u32, mask: u32, budget: u32) Ra8Err {
    const ptr = reg orelse return k_ra8_err_null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) != 0)) {
            return k_ra8_ok;
        }
    }
    return k_ra8_err_hw_timeout;
}

pub inline fn ra8_hw_wait_flag_clear32(reg: ?*const volatile u32, mask: u32, budget: u32) Ra8Err {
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
pub extern fn ra8_time_init(cpu_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_time_ms() callconv(.c) u32;
pub extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
pub extern fn ra8_time_on_tick() callconv(.c) void;
pub extern fn ra8_now_ms() callconv(.c) u32;
pub extern fn ra8_sleep_ms(ms: u32) callconv(.c) void;

// ---- ra8_mstp.h ------------------------------------------------------------
pub const Ra8Mstp = soc.mstp.ra8_mstp_t;
pub const ra8_mstp_init = common.ra8_mstp_init;
pub const ra8_mstp_enable = common.ra8_mstp_enable;
pub const ra8_mstp_disable = common.ra8_mstp_disable;
pub const ra8_mstp_get_refcount = common.ra8_mstp_get_refcount;
pub const ra8_mstp_is_stopped = common.ra8_mstp_is_stopped;

// ---- ra8_isr.h -------------------------------------------------------------
pub const Ra8IsrSlotCount = u16;
pub const k_ra8_isr_slot_count: Ra8IsrSlotCount = 96;

pub const Ra8IsrPrio = u8;
pub const k_ra8_isr_prio_max: Ra8IsrPrio = 15;
pub const k_ra8_isr_prio_default: Ra8IsrPrio = 8;

pub const Ra8IsrInvalidSlot = u16;
pub const k_ra8_isr_slot_none: Ra8IsrInvalidSlot = 0xFFFF;

pub const Ra8IsrHandler = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn ra8_isr_init() callconv(.c) Ra8Err;
pub extern fn ra8_isr_register(
    event: Ra8ElcEvent,
    handler: Ra8IsrHandler,
    ctx: ?*anyopaque,
    priority: u8,
    out_slot: ?*u16,
) callconv(.c) Ra8Err;
pub extern fn ra8_isr_unregister(event: Ra8ElcEvent) callconv(.c) Ra8Err;
pub extern fn ra8_isr_dispatch(slot: u16) callconv(.c) void;
pub extern fn ra8_isr_set_priority(event: Ra8ElcEvent, priority: u8) callconv(.c) Ra8Err;
pub extern fn ra8_isr_lookup_slot(event: Ra8ElcEvent, out_slot: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_isr_set_dtc(slot: u16, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_isr_globals_enable() callconv(.c) void;
pub extern fn ra8_isr_globals_disable() callconv(.c) void;

// ---- ra8_dma.h -------------------------------------------------------------
pub const Ra8DmaChannelCount = u8;
pub const k_ra8_dma_channel_count: Ra8DmaChannelCount = 8;

pub const Ra8DmaInvalidChannel = u8;
pub const k_ra8_dma_channel_none: Ra8DmaInvalidChannel = 0xFF;

pub const Ra8DmacWidth = u8;
pub const k_ra8_dmac_width_byte: Ra8DmacWidth = 0;
pub const k_ra8_dmac_width_half: Ra8DmacWidth = 1;
pub const k_ra8_dmac_width_word: Ra8DmacWidth = 2;

pub const Ra8DmaCompleteFn = ?*const fn (?*anyopaque) callconv(.c) void;

pub const Ra8DmaRequest = extern struct {
    src_addr: usize = 0,
    dst_addr: usize = 0,
    count: u16 = 0,
    width: Ra8DmacWidth = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    trigger: Ra8ElcEvent = 0,
    on_complete: Ra8DmaCompleteFn = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_dma_init() callconv(.c) Ra8Err;
pub extern fn ra8_dma_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_dma_request(req: ?*const Ra8DmaRequest, out_channel: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_dma_release(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_dma_channel_is_busy(channel: u8, out_busy: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_dma_fake_peek_request(channel: u8) callconv(.c) ?*const Ra8DmaRequest;
pub extern fn ra8_dma_dispatch_complete(channel: u8) callconv(.c) void;

// ---- ra8_port_constants.h --------------------------------------------------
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
pub inline fn RA8_PIN_PORT(p: Ra8PortPin) Ra8Port {
    return @truncate((p >> 8) & 0xFF);
}
pub inline fn RA8_PIN_PIN(p: Ra8PortPin) Ra8Pin {
    return @truncate(p & 0xFF);
}

pub const Ra8PinDir = u8;
pub const k_ra8_dir_input: Ra8PinDir = 0;
pub const k_ra8_dir_output: Ra8PinDir = 1;

pub const Ra8Level = u8;
pub const k_ra8_level_low: Ra8Level = 0;
pub const k_ra8_level_high: Ra8Level = 1;

pub const Ra8PinPull = u8;
pub const k_ra8_pull_none: Ra8PinPull = 0;
pub const k_ra8_pull_up: Ra8PinPull = 1;
pub const k_ra8_pull_down: Ra8PinPull = 2;

pub const Ra8PinDrive = u8;
pub const k_ra8_drive_low: Ra8PinDrive = 0;
pub const k_ra8_drive_medium: Ra8PinDrive = 1;
pub const k_ra8_drive_high: Ra8PinDrive = 2;
pub const k_ra8_drive_highest: Ra8PinDrive = 3;

// ---- ra8_log.h -------------------------------------------------------------
pub const RA8_LOG_LEVEL_NONE: c_int = 0;
pub const RA8_LOG_LEVEL_ERROR: c_int = 1;
pub const RA8_LOG_LEVEL_WARN: c_int = 2;
pub const RA8_LOG_LEVEL_INFO: c_int = 3;
pub const RA8_LOG_LEVEL_DEBUG: i32 = 4;

pub const Ra8LogLevel = u8;
pub const k_ra8_log_level_none: Ra8LogLevel = 0;
pub const k_ra8_log_level_error: Ra8LogLevel = 1;
pub const k_ra8_log_level_warn: Ra8LogLevel = 2;
pub const k_ra8_log_level_info: Ra8LogLevel = 3;
pub const k_ra8_log_level_debug: Ra8LogLevel = 4;

pub const Ra8LogByteSinkFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_log_init() callconv(.c) void;
pub extern fn ra8_log_set_byte_sink(fn_ptr: Ra8LogByteSinkFn, ctx: ?*anyopaque) callconv(.c) void;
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
pub const Ra8BoardMemmapBase = usize;
pub const k_ra8_board_mram_base: Ra8BoardMemmapBase = 0x0200_0000;
pub const k_ra8_board_ofs_cfg_base: Ra8BoardMemmapBase = 0x02C9_F000;
pub const k_ra8_board_ofs_otp_base: Ra8BoardMemmapBase = 0x02E0_7000;
pub const k_ra8_board_itcm_base: Ra8BoardMemmapBase = 0x0000_0000;
pub const k_ra8_board_dtcm_base: Ra8BoardMemmapBase = 0x2000_0000;
pub const k_ra8_board_sram_base: Ra8BoardMemmapBase = 0x2200_0000;
pub const k_ra8_board_noinit_base: Ra8BoardMemmapBase = 0x220F_FF00;
pub const k_ra8_board_sdram_base: Ra8BoardMemmapBase = 0x6800_0000;
pub const k_ra8_board_ns_mram_base: Ra8BoardMemmapBase = 0x1208_0000;
pub const k_ra8_board_ns_sram_base: Ra8BoardMemmapBase = 0x3210_0000;

pub const Ra8BoardMemmapSize = u32;
pub const k_ra8_board_mram_size: Ra8BoardMemmapSize = 0x0010_0000;
pub const k_ra8_board_ofs_cfg_size: Ra8BoardMemmapSize = 0x0000_0800;
pub const k_ra8_board_ofs_otp_size: Ra8BoardMemmapSize = 0x0001_1000;
pub const k_ra8_board_itcm_size: Ra8BoardMemmapSize = 0x0001_0000;
pub const k_ra8_board_dtcm_size: Ra8BoardMemmapSize = 0x0001_0000;
pub const k_ra8_board_sram_size: Ra8BoardMemmapSize = 0x000F_FF00;
pub const k_ra8_board_noinit_size: Ra8BoardMemmapSize = 0x0000_0100;
pub const k_ra8_board_sdram_size: Ra8BoardMemmapSize = 0x0400_0000;
pub const k_ra8_board_ns_mram_size: Ra8BoardMemmapSize = 0x0008_0000;
pub const k_ra8_board_ns_sram_size: Ra8BoardMemmapSize = 0x000A_0000;

pub const Ra8TargetModelBus = usize;
pub const k_ra8_periph_bus_base_addr: Ra8TargetModelBus = 0x4000_0000;
pub const k_ra8_idau_ns_alias_offset: Ra8TargetModelBus = 0x1000_0000;
pub const k_ra8_periph_bus_ns_base_addr: Ra8TargetModelBus = 0x5000_0000;
pub const k_ra8_cpscu_base_addr: Ra8TargetModelBus = 0x4000_8000;
pub const k_ra8_pscu_base_addr: Ra8TargetModelBus = 0x4020_4000;
pub const k_ra8_pscu_psarb_addr: Ra8TargetModelBus = 0x4020_4004;
pub const k_ra8_pscu_psarc_addr: Ra8TargetModelBus = 0x4020_4008;
pub const k_ra8_pscu_psard_addr: Ra8TargetModelBus = 0x4020_400C;
pub const k_ra8_pscu_psare_addr: Ra8TargetModelBus = 0x4020_4010;
pub const k_ra8_samon_cms_addr: Ra8TargetModelBus = 0x4020_4030;
pub const k_ra8_samon_sfs_addr: Ra8TargetModelBus = 0x4020_403C;
pub const k_ra8_core_ppb_base_addr: Ra8TargetModelBus = 0xE000_0000;
pub const k_ra8_core_itm_base_addr: Ra8TargetModelBus = 0xE000_0000;
pub const k_ra8_core_dwt_base_addr: Ra8TargetModelBus = 0xE000_1000;
pub const k_ra8_core_fpb_base_addr: Ra8TargetModelBus = 0xE000_2000;
pub const k_ra8_core_scs_base_addr: Ra8TargetModelBus = 0xE000_E000;
pub const k_ra8_core_itns_base_addr: Ra8TargetModelBus = 0xE000_E380;
pub const k_ra8_core_scb_base_addr: Ra8TargetModelBus = 0xE000_ED00;
pub const k_ra8_core_dcb_base_addr: Ra8TargetModelBus = 0xE000_EDF0;
pub const k_ra8_core_scs_ns_base_addr: Ra8TargetModelBus = 0xE002_E000;
pub const k_ra8_core_scb_ns_base_addr: Ra8TargetModelBus = 0xE002_ED00;

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/misc/tests/ra8_esp_hosted_*.zig`,
//! replacing C header imports (`translate_c`) with `host_common_api` and exact C-ABI
//! declarations verified against `libs/net/ra8_c6proto`, `libs/net/fw_c6link`, `libs/core/fw_core`,
//! `libs/hal/ra8_hal`, `libs/core/ra8_io`, and `libs/boards/ra8_board_ek_ra8d2`.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("host_common_api");
const ra8_hal = @import("ra8_hal");

// ---- Shared error codes, fake MMAP, and logging (`host_common_api`) -------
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
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_rtos_error = common.k_ra8_err_rtos_error;
pub const k_ra8_err_spi_error = common.k_ra8_err_spi_error;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;

pub const Ra8LogByteSinkFn = common.Ra8LogByteSinkFn;
pub const ra8_log_set_byte_sink = common.ra8_log_set_byte_sink;
pub extern fn ra8_log_init() callconv(.c) void;

pub const RA8_LOG_LEVEL_NONE: u8 = 0;
pub const RA8_LOG_LEVEL_ERROR: u8 = 1;
pub const RA8_LOG_LEVEL_WARN: u8 = 2;
pub const RA8_LOG_LEVEL_INFO: u8 = 3;
pub const RA8_LOG_LEVEL_DEBUG: u8 = 4;
pub const RA8_LOG_LEVEL: u8 = RA8_LOG_LEVEL_WARN;

// ---- HAL init/reset helpers (`ra8_icu.h`, `ra8_isr.h`, `ra8_reset.h`) ------
pub const ra8_isr_init = ra8_hal.abi.ra8_isr_init;
pub extern fn ra8_icu_init() callconv(.c) Ra8Err;
pub extern fn ra8_reset_test_only_reset_state() callconv(.c) void;

// ---- Port / pin constants (`ra8_port_constants.h`, `ra8_pin_interface.h`) --
pub const Ra8Port = u8;
pub const Ra8Pin = u8;
pub const Ra8PortPin = u16;
pub const Ra8Level = u8;
pub const Ra8PinPull = u8;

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

pub const k_ra8_pin_none: Ra8PortPin = 0xFFFF;

pub const k_ra8_level_low: Ra8Level = 0;
pub const k_ra8_level_high: Ra8Level = 1;

pub const k_ra8_pull_none: Ra8PinPull = 0;
pub const k_ra8_pull_up: Ra8PinPull = 1;
pub const k_ra8_pull_down: Ra8PinPull = 2;

pub inline fn RA8_PIN(port: anytype, pin: anytype) Ra8PortPin {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}

pub inline fn RA8_PIN_PORT(p: anytype) Ra8Port {
    return @intCast((@as(u16, @intCast(p)) >> 8) & 0xFF);
}

pub inline fn RA8_PIN_PIN(p: anytype) Ra8Pin {
    return @intCast(@as(u16, @intCast(p)) & 0xFF);
}

pub const Ra8PinInterface = extern struct {
    output_init: ?*const fn (?*anyopaque, Ra8PortPin, Ra8Level) callconv(.c) Ra8Err = null,
    input_init: ?*const fn (?*anyopaque, Ra8PortPin, Ra8PinPull) callconv(.c) Ra8Err = null,
    write: ?*const fn (?*anyopaque, Ra8PortPin, Ra8Level) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, Ra8PortPin, ?*Ra8Level) callconv(.c) Ra8Err = null,
    toggle: ?*const fn (?*anyopaque, Ra8PortPin) callconv(.c) Ra8Err = null,
    release: ?*const fn (?*anyopaque, Ra8PortPin) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

// ---- Board PMOD1 connectors (`ra8_board_ek_ra8d2_connectors.h`) ------------
pub const k_ra8_board_pmod1_spi_cs: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_4);
pub const k_ra8_board_pmod1_spi_copi: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_1);
pub const k_ra8_board_pmod1_spi_cipo: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_2);
pub const k_ra8_board_pmod1_spi_sck: Ra8PortPin = RA8_PIN(k_ra8_port_8, k_ra8_pin_3);
pub const k_ra8_board_pmod1_irq: Ra8PortPin = RA8_PIN(k_ra8_port_0, k_ra8_pin_6);
pub const k_ra8_board_pmod1_reset: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_2);
pub const k_ra8_board_pmod1_gpio_a: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_12);
pub const k_ra8_board_pmod1_gpio_b: Ra8PortPin = RA8_PIN(k_ra8_port_4, k_ra8_pin_13);
pub const k_ra8_board_pmod1_sci_channel: u8 = 2;

// ---- SPI bus interface (`ra8_spi.h`, `ra8_io_spi_bus.h`, internal) ---------
pub const Ra8SpiBitWidth = u8;
pub const k_ra8_spi_width_8: Ra8SpiBitWidth = 7;
pub const k_ra8_spi_width_16: Ra8SpiBitWidth = 15;
pub const k_ra8_spi_width_32: Ra8SpiBitWidth = 31;

pub const Ra8IoSpiBusIface = extern struct {
    xfer8: ?*const fn (?*anyopaque, u8, ?*u8) callconv(.c) Ra8Err = null,
    write_read: ?*const fn (?*anyopaque, ?*const anyopaque, ?*anyopaque, u32, Ra8SpiBitWidth) callconv(.c) Ra8Err = null,
    set_clock: ?*const fn (?*anyopaque, u32, u32) callconv(.c) Ra8Err = null,
};

pub const Ra8IoSpiBus = extern struct {
    iface: ?*const Ra8IoSpiBusIface = null,
    ctx: ?*anyopaque = null,
};

// ---- Cross-ABI va_list (`libs/net/ra8_c6proto/src/esp_hosted_valist.zig`) --------------
const va_pass_by_ptr = (builtin.cpu.arch == .x86_64 and builtin.os.tag != .windows);
pub const CValistParam = if (va_pass_by_ptr) *std.builtin.VaList else std.builtin.VaList;

// ---- ESP-Hosted log levels (`idf_compat/esp_log.h.in`) ---------------------
pub const EspLogLevel = u8;
pub const ESP_LOG_NONE: EspLogLevel = 0;
pub const ESP_LOG_ERROR: EspLogLevel = 1;
pub const ESP_LOG_WARN: EspLogLevel = 2;
pub const ESP_LOG_INFO: EspLogLevel = 3;
pub const ESP_LOG_DEBUG: EspLogLevel = 4;
pub const ESP_LOG_VERBOSE: EspLogLevel = 5;

// ---- ESP-Hosted OS/config constants (`port_esp_hosted_host_*.h.in`) --------
pub const RET_OK: c_int = 0;
pub const RET_FAIL: c_int = -1;
pub const RET_INVALID: c_int = -2;
pub const RET_FAIL_TIMEOUT: c_int = -3;

pub const HOSTED_MEM_ALIGNMENT_64: usize = 64;
pub const DFLT_TASK_PRIO: c_int = 12;
pub const DFLT_TASK_STACK_SIZE: c_int = 4096;

pub const H_TIMER_TYPE_ONESHOT: c_int = 1;
pub const H_TIMER_TYPE_PERIODIC: c_int = 2;

pub const H_GPIO_MODE_DEF_INPUT: c_int = 0;
pub const H_GPIO_MODE_DEF_OUTPUT: c_int = 1;
pub const H_GPIO_PULL_UP: c_int = 0;
pub const H_GPIO_PULL_DOWN: c_int = 1;

pub const H_HS_VAL_ACTIVE: c_int = 1;
pub const H_HS_VAL_INACTIVE: c_int = 0;
pub const H_HS_INTR_EDGE: c_int = 1;
pub const H_DR_VAL_ACTIVE: c_int = 1;
pub const H_DR_VAL_INACTIVE: c_int = 0;
pub const H_DR_INTR_EDGE: c_int = 1;
pub const H_RESET_VAL_ACTIVE: c_int = 0;
pub const H_RESET_VAL_INACTIVE: c_int = 1;
pub const H_ENABLE: c_int = 1;
pub const H_DISABLE: c_int = 0;

pub const HOSTED_WAKEUP_UNDEFINED: c_int = 0;
pub const HOSTED_WAKEUP_NORMAL_REBOOT: c_int = 1;
pub const HOSTED_WAKEUP_DEEP_SLEEP: c_int = 2;

pub inline fn RA8_ESP_HOSTED_GPIO_PORT(pin_code: anytype) ?*anyopaque {
    const port: usize = RA8_PIN_PORT(pin_code);
    return if (port == 0) null else @ptrFromInt(port);
}

pub inline fn RA8_ESP_HOSTED_GPIO_PIN(pin_code: anytype) c_int {
    const code: u16 = @intCast(pin_code);
    return if (code == k_ra8_pin_none) -1 else @as(c_int, RA8_PIN_PIN(code));
}

// ---- ESP-Hosted pins (`ra8_esp_hosted_pins.h.in`) --------------------------
pub const k_ra8_esp_hosted_pin_chip_select: Ra8PortPin = k_ra8_board_pmod1_spi_cs;
pub const k_ra8_esp_hosted_pin_copi: Ra8PortPin = k_ra8_board_pmod1_spi_copi;
pub const k_ra8_esp_hosted_pin_cipo: Ra8PortPin = k_ra8_board_pmod1_spi_cipo;
pub const k_ra8_esp_hosted_pin_sck: Ra8PortPin = k_ra8_board_pmod1_spi_sck;
pub const k_ra8_esp_hosted_pin_handshake: Ra8PortPin = k_ra8_board_pmod1_irq;
pub const k_ra8_esp_hosted_pin_data_ready: Ra8PortPin = k_ra8_board_pmod1_reset;
pub const k_ra8_esp_hosted_pin_reset: Ra8PortPin = k_ra8_pin_none;
pub const k_ra8_esp_hosted_irq_none: u8 = 0xFF;

pub extern fn ra8_esp_hosted_pin_irq_num(pin: Ra8PortPin) callconv(.c) u8;

// ---- ESP-Hosted fmt (`ra8_esp_hosted_fmt_internal.h.in`) -------------------
pub const k_ra8_esp_hosted_fmt_digits_max: u16 = 20;
pub const k_ra8_esp_hosted_fmt_width_max: u16 = 64;
pub const k_ra8_esp_hosted_fmt_spec_max: u16 = 12;

pub const Ra8EspHostedFmtLen = u8;
pub const k_ra8_esp_hosted_fmt_len_int: Ra8EspHostedFmtLen = 0;
pub const k_ra8_esp_hosted_fmt_len_long: Ra8EspHostedFmtLen = 1;
pub const k_ra8_esp_hosted_fmt_len_llong: Ra8EspHostedFmtLen = 2;
pub const k_ra8_esp_hosted_fmt_len_size: Ra8EspHostedFmtLen = 3;

pub const Ra8EspHostedFmtSpec = extern struct {
    width: u16 = 0,
    consumed: u8 = 0,
    conv: u8 = 0,
    len: Ra8EspHostedFmtLen = k_ra8_esp_hosted_fmt_len_int,
    zero_pad: bool = false,
    left_justify: bool = false,
};

pub extern fn priv_ra8_esp_hosted_fmt_parse(
    after_percent: ?[*:0]const u8,
    out: ?*Ra8EspHostedFmtSpec,
) callconv(.c) bool;
pub extern fn priv_ra8_esp_hosted_fmt_utoa(
    buf: ?[*]u8,
    value: u64,
    base: u8,
    upper: bool,
) callconv(.c) u8;
pub extern fn priv_ra8_esp_hosted_fmt_vformat(
    out: ?[*]u8,
    cap: u32,
    fmt: ?[*:0]const u8,
    ap: CValistParam,
) callconv(.c) u32;

// ---- ESP-Hosted log (`ra8_esp_hosted_log_internal.h.in`, `esp_log.h.in`) ---
pub extern fn priv_ra8_esp_hosted_log_accepts(level: c_int) callconv(.c) bool;
pub extern fn priv_ra8_esp_hosted_log_level_get() callconv(.c) c_int;
pub extern fn priv_ra8_esp_hosted_log_vwrite(
    level: c_int,
    tag: ?[*:0]const u8,
    fmt: ?[*:0]const u8,
    ap: CValistParam,
) callconv(.c) void;
pub extern fn ra8_esp_hosted_log_write(
    level: c_int,
    tag: ?[*:0]const u8,
    fmt: ?[*:0]const u8,
    ...,
) callconv(.c) void;
pub extern fn ra8_esp_hosted_log_hexdump(
    level: c_int,
    tag: ?[*:0]const u8,
    buf: ?*const anyopaque,
    len: u32,
) callconv(.c) void;
pub extern fn ra8_esp_hosted_log_level_set(tag: ?[*:0]const u8, level: c_int) callconv(.c) void;
pub extern fn ra8_esp_hosted_mem_dump(label: ?[*:0]const u8) callconv(.c) void;
pub extern fn ra8_esp_hosted_alloc_failed(func: ?[*:0]const u8, bytes: usize) callconv(.c) void;

// ---- ESP-Hosted OSI & transport (`esp_hosted_os_abstraction.h.in`) ---------
pub const EspEventBase = ?[*]const u8;

pub const GpioPin = extern struct {
    port: ?*anyopaque = null,
    pin: c_int = 0,
};

pub const struct_esp_hosted_spi_config = extern struct {
    pin_mosi: GpioPin = .{},
    pin_miso: GpioPin = .{},
    pin_sclk: GpioPin = .{},
    pin_cs: GpioPin = .{},
    pin_handshake: GpioPin = .{},
    pin_data_ready: GpioPin = .{},
    pin_reset: GpioPin = .{},
    tx_queue_size: u16 = 0,
    rx_queue_size: u16 = 0,
    mode: u8 = 0,
    clk_mhz: u32 = 0,
};

pub const StructHostedTransportContext = extern struct {
    tx_buf: ?[*]u8 = null,
    tx_buf_size: u32 = 0,
    rx_buf: ?[*]u8 = null,
};

pub const HostedOsiFuncs = extern struct {
    _h_memcpy: ?*const fn (?*anyopaque, ?*const anyopaque, u32) callconv(.c) ?*anyopaque = null,
    _h_memset: ?*const fn (?*anyopaque, c_int, usize) callconv(.c) ?*anyopaque = null,
    _h_malloc: ?*const fn (usize) callconv(.c) ?*anyopaque = null,
    _h_calloc: ?*const fn (usize, usize) callconv(.c) ?*anyopaque = null,
    _h_free: ?*const fn (?*anyopaque) callconv(.c) void = null,
    _h_realloc: ?*const fn (?*anyopaque, usize) callconv(.c) ?*anyopaque = null,
    _h_malloc_align: ?*const fn (usize, usize) callconv(.c) ?*anyopaque = null,
    _h_free_align: ?*const fn (?*anyopaque) callconv(.c) void = null,
    _h_thread_create: ?*const fn (?[*]const u8, u32, u32, ?*const fn (?*const anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) ?*anyopaque = null,
    _h_thread_cancel: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_thread_yield: ?*const fn () callconv(.c) void = null,
    _h_msleep: ?*const fn (c_uint) callconv(.c) c_uint = null,
    _h_usleep: ?*const fn (c_uint) callconv(.c) c_uint = null,
    _h_sleep: ?*const fn (c_uint) callconv(.c) c_uint = null,
    _h_blocking_delay: ?*const fn (c_uint) callconv(.c) c_uint = null,
    _h_queue_item: ?*const fn (?*anyopaque, ?*anyopaque, c_int) callconv(.c) c_int = null,
    _h_create_queue: ?*const fn (u32, u32) callconv(.c) ?*anyopaque = null,
    _h_dequeue_item: ?*const fn (?*anyopaque, ?*anyopaque, c_int) callconv(.c) c_int = null,
    _h_queue_msg_waiting: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_destroy_queue: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_reset_queue: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_unlock_mutex: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_create_mutex: ?*const fn () callconv(.c) ?*anyopaque = null,
    _h_lock_mutex: ?*const fn (?*anyopaque, c_int) callconv(.c) c_int = null,
    _h_destroy_mutex: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_post_semaphore: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_post_semaphore_from_isr: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_create_semaphore: ?*const fn (c_int) callconv(.c) ?*anyopaque = null,
    _h_get_semaphore: ?*const fn (?*anyopaque, c_int) callconv(.c) c_int = null,
    _h_destroy_semaphore: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_timer_stop: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_timer_start: ?*const fn (?[*]const u8, c_int, c_int, ?*const fn (?*anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) ?*anyopaque = null,
    _h_get_time_ms: ?*const fn () callconv(.c) u64 = null,
    _h_config_gpio: ?*const fn (?*anyopaque, u32, u32) callconv(.c) c_int = null,
    _h_config_gpio_as_interrupt: ?*const fn (?*anyopaque, u32, u32, ?*const fn (?*anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) c_int = null,
    _h_teardown_gpio_interrupt: ?*const fn (?*anyopaque, u32) callconv(.c) c_int = null,
    _h_read_gpio: ?*const fn (?*anyopaque, u32) callconv(.c) c_int = null,
    _h_write_gpio: ?*const fn (?*anyopaque, u32, u32) callconv(.c) c_int = null,
    _h_pull_gpio: ?*const fn (?*anyopaque, u32, u32, u32) callconv(.c) c_int = null,
    _h_hold_gpio: ?*const fn (?*anyopaque, u32, u32) callconv(.c) c_int = null,
    _h_get_host_wakeup_or_reboot_reason: ?*const fn () callconv(.c) c_int = null,
    _h_bus_init: ?*const fn () callconv(.c) ?*anyopaque = null,
    _h_bus_deinit: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_do_bus_transfer: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_event_wifi_post: ?*const fn (i32, ?*anyopaque, usize, u32) callconv(.c) c_int = null,
    _h_printf: ?*const fn (c_int, ?[*]const u8, ?[*]const u8, ...) callconv(.c) void = null,
    _h_hosted_init_hook: ?*const fn () callconv(.c) void = null,
    _h_sdio_card_init: ?*const fn (?*anyopaque, bool) callconv(.c) c_int = null,
    _h_sdio_card_deinit: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_sdio_read_reg: ?*const fn (?*anyopaque, u32, ?[*]u8, u16, bool) callconv(.c) c_int = null,
    _h_sdio_write_reg: ?*const fn (?*anyopaque, u32, ?[*]u8, u16, bool) callconv(.c) c_int = null,
    _h_sdio_read_block: ?*const fn (?*anyopaque, u32, ?[*]u8, u16, bool) callconv(.c) c_int = null,
    _h_sdio_write_block: ?*const fn (?*anyopaque, u32, ?[*]u8, u16, bool) callconv(.c) c_int = null,
    _h_sdio_wait_slave_intr: ?*const fn (?*anyopaque, u32) callconv(.c) c_int = null,
    _h_spi_hd_read_reg: ?*const fn (u32, ?*u32, c_int, bool) callconv(.c) c_int = null,
    _h_spi_hd_write_reg: ?*const fn (u32, ?*u32, bool) callconv(.c) c_int = null,
    _h_spi_hd_read_dma: ?*const fn (?[*]u8, u16, bool) callconv(.c) c_int = null,
    _h_spi_hd_write_dma: ?*const fn (?[*]u8, u16, bool) callconv(.c) c_int = null,
    _h_spi_hd_set_data_lines: ?*const fn (u32) callconv(.c) c_int = null,
    _h_spi_hd_send_cmd9: ?*const fn () callconv(.c) c_int = null,
    _h_uart_read: ?*const fn (?*anyopaque, ?[*]u8, u16) callconv(.c) c_int = null,
    _h_uart_write: ?*const fn (?*anyopaque, ?[*]u8, u16) callconv(.c) c_int = null,
    _h_uart_flush_input: ?*const fn (?*anyopaque) callconv(.c) c_int = null,
    _h_restart_host: ?*const fn () callconv(.c) c_int = null,
    _h_config_host_power_save_hal_impl: ?*const fn (u32, ?*anyopaque, u32, c_int) callconv(.c) c_int = null,
    _h_start_host_power_save_hal_impl: ?*const fn (u32) callconv(.c) c_int = null,
    _h_event_post: ?*const fn (EspEventBase, i32, ?*anyopaque, usize, u32) callconv(.c) c_int = null,
};

pub const StructHostedConfig = extern struct {
    funcs: ?*HostedOsiFuncs = null,
};

pub extern var g_hosted_osi_funcs: HostedOsiFuncs;
pub extern var g_h: StructHostedConfig;

pub const Ra8EspHostedEventCb = ?*const fn (?*anyopaque, ?[*]const u8, i32, ?*const anyopaque, usize) callconv(.c) void;

pub extern fn ra8_esp_hosted_port_set_event_cb(cb: Ra8EspHostedEventCb, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_osi_dispatch_event(
    base: ?[*:0]const u8,
    event_id: i32,
    data: ?*const anyopaque,
    data_len: usize,
) callconv(.c) c_int;
pub extern fn priv_ra8_esp_hosted_osi_is_complete(table: ?*const HostedOsiFuncs) callconv(.c) bool;
pub extern fn priv_ra8_esp_hosted_osi_bind_all(out: ?*HostedOsiFuncs) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_osi_bind_absent(out: ?*HostedOsiFuncs) callconv(.c) void;
pub extern fn esp_hosted_get_default_spi_config() callconv(.c) struct_esp_hosted_spi_config;

// ---- ESP-Hosted port (`ra8_esp_hosted_port*.h.in`) -------------------------
pub const k_ra8_esp_hosted_max_queues: usize = 8;
pub const k_ra8_esp_hosted_max_semaphores: usize = 8;
pub const k_ra8_esp_hosted_max_mutexes: usize = 4;
pub const k_ra8_esp_hosted_max_threads: usize = 4;
pub const k_ra8_esp_hosted_max_timers: usize = 4;
pub const k_ra8_esp_hosted_queue_pool_bytes: usize = 8192;
pub const k_ra8_esp_hosted_pool_bytes: usize = 65536;

pub const Ra8EspHostedPortCfg = extern struct {
    pclk_hz: u32 = 0,
    sck_hz: u32 = 0,
    edge_poll_ms: u16 = 0,
    sci_channel: u8 = 0,
};

pub extern fn priv_ra8_esp_hosted_port_cfg_check(cfg: ?*const Ra8EspHostedPortCfg) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_port_pins_check() callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_port_pins_check_values(
    chip_select: u16,
    handshake: u16,
    data_ready: u16,
) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_port_first_error(first: Ra8Err, next: Ra8Err) callconv(.c) Ra8Err;
pub extern fn ra8_esp_hosted_port_init(cfg: ?*const Ra8EspHostedPortCfg) callconv(.c) Ra8Err;
pub extern fn ra8_esp_hosted_port_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_esp_hosted_port_is_ready() callconv(.c) bool;
pub extern fn ra8_esp_hosted_port_rx_pending() callconv(.c) bool;

// ---- ESP-Hosted GPIO (`ra8_esp_hosted_gpio_internal.h.in`) -----------------
pub const k_ra8_esp_hosted_gpio_row_max: u8 = 4;
pub const k_ra8_esp_hosted_gpio_poll_ms_default: u16 = 2;
pub const k_ra8_esp_hosted_gpio_irq_priority: u8 = 6;

pub extern fn priv_ra8_esp_hosted_gpio_bind(out: ?*HostedOsiFuncs) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_gpio_decode_pin(
    gpio_port: ?*const anyopaque,
    gpio_num: u32,
    out_pin: ?*Ra8PortPin,
) callconv(.c) bool;
pub extern fn priv_ra8_esp_hosted_gpio_set_pin_interface(iface: ?*const Ra8PinInterface) callconv(.c) void;
pub extern fn priv_ra8_esp_hosted_gpio_pin_interface() callconv(.c) *const Ra8PinInterface;
pub extern fn priv_ra8_esp_hosted_gpio_set_edge_poll_ms(period_ms: u16) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_gpio_edge_register(
    pin: Ra8PortPin,
    sense: u8,
    handler: ?*const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_gpio_edge_unregister(pin: Ra8PortPin) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_gpio_edge_count() callconv(.c) u8;
pub extern fn priv_ra8_esp_hosted_gpio_edge_poll_once() callconv(.c) void;
pub extern fn priv_ra8_esp_hosted_gpio_edge_seen(prev_level: u8, now_level: u8, sense: u8) callconv(.c) bool;

// ---- ESP-Hosted SPI (`ra8_esp_hosted_spi_internal.h.in`) -------------------
pub extern fn priv_ra8_esp_hosted_spi_bind(out: ?*HostedOsiFuncs) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_spi_open(sci_channel: u8, pclk_hz: u32, sck_hz: u32) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_spi_close() callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_spi_is_open() callconv(.c) bool;
pub extern fn priv_ra8_esp_hosted_spi_set_bus(bus: ?*const Ra8IoSpiBus) callconv(.c) void;
pub extern fn priv_ra8_esp_hosted_spi_set_pin_interface(iface: ?*const Ra8PinInterface) callconv(.c) void;

// ---- ESP-Hosted RTOS (`ra8_esp_hosted_rtos_internal.h.in`) -----------------
pub extern fn priv_ra8_esp_hosted_rtos_init() callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_rtos_deinit() callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_rtos_is_ready() callconv(.c) bool;
pub extern fn priv_ra8_esp_hosted_rtos_pool_stats(out_available: ?*u32, out_fragments: ?*u32) callconv(.c) void;
pub extern fn priv_ra8_esp_hosted_rtos_bind(out: ?*HostedOsiFuncs) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_rtos_bind_pool(out: ?*HostedOsiFuncs) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_rtos_bind_sync(out: ?*HostedOsiFuncs) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_rtos_slot_take(used: ?[*]bool, count: u32) callconv(.c) u32;
pub extern fn priv_ra8_esp_hosted_rtos_slot_index(
    handle: ?*const anyopaque,
    base: ?*const anyopaque,
    stride: usize,
    count: u32,
    used: ?[*]const bool,
) callconv(.c) u32;
pub extern fn priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout_ms: c_int) callconv(.c) u32;
pub extern fn priv_ra8_esp_hosted_rtos_queue_words(item_bytes: u32) callconv(.c) u32;
pub extern fn priv_ra8_esp_hosted_rtos_us_spin_iters(cpu_hz: u32, usec: u32) callconv(.c) u32;
pub extern fn priv_ra8_esp_hosted_rtos_alloc(size: usize, align_val: usize) callconv(.c) ?*anyopaque;
pub extern fn priv_ra8_esp_hosted_rtos_release(ptr: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn priv_ra8_esp_hosted_rtos_block_size(ptr: ?*const anyopaque, out_size: ?*usize) callconv(.c) Ra8Err;

// ---- Host fw_rtos `_tx_*` shim ABI types -----------------------------------
pub const ULONG = u32;
pub const UINT = c_uint;
pub const CHAR = u8;
pub const UCHAR = u8;

pub const TX_SUCCESS: UINT = 0;
pub const TX_POOL_ERROR: UINT = 0x02;
pub const TX_PTR_ERROR: UINT = 0x03;
pub const TX_SIZE_ERROR: UINT = 0x05;
pub const TX_QUEUE_ERROR: UINT = 0x09;
pub const TX_QUEUE_EMPTY: UINT = 0x0A;
pub const TX_QUEUE_FULL: UINT = 0x0B;
pub const TX_SEMAPHORE_ERROR: UINT = 0x0C;
pub const TX_NO_INSTANCE: UINT = 0x0D;
pub const TX_THREAD_ERROR: UINT = 0x0E;
pub const TX_NO_MEMORY: UINT = 0x10;
pub const TX_TIMER_ERROR: UINT = 0x15;
pub const TX_TICK_ERROR: UINT = 0x16;
pub const TX_MUTEX_ERROR: UINT = 0x1C;
pub const TX_NOT_OWNED: UINT = 0x1E;
pub const TX_NO_WAIT: ULONG = 0;
pub const TX_WAIT_FOREVER: ULONG = 0xFFFF_FFFF;
pub const TX_16_ULONG: UINT = 16;
pub const TX_AUTO_START: UINT = 1;
pub const TX_NO_TIME_SLICE: ULONG = 0;
pub const TX_INHERIT: UINT = 1;
pub const TX_AUTO_ACTIVATE: UINT = 1;
pub const TX_MINIMUM_STACK: u32 = 512;

pub const k_ra8_esp_hosted_tx_shim_family_count: usize = 7;
pub const k_ra8_esp_hosted_tx_shim_magic: u32 = 0x54585348;

pub const Ra8EspHostedTxShimFamily = u8;
pub const k_ra8_esp_hosted_tx_shim_family_pool: Ra8EspHostedTxShimFamily = 0;
pub const k_ra8_esp_hosted_tx_shim_family_queue: Ra8EspHostedTxShimFamily = 1;
pub const k_ra8_esp_hosted_tx_shim_family_semaphore: Ra8EspHostedTxShimFamily = 2;
pub const k_ra8_esp_hosted_tx_shim_family_mutex: Ra8EspHostedTxShimFamily = 3;
pub const k_ra8_esp_hosted_tx_shim_family_thread: Ra8EspHostedTxShimFamily = 4;
pub const k_ra8_esp_hosted_tx_shim_family_timer: Ra8EspHostedTxShimFamily = 5;
pub const k_ra8_esp_hosted_tx_shim_family_time: Ra8EspHostedTxShimFamily = 6;

pub const TX_BYTE_POOL = extern struct {
    magic: u32 = 0,
    start: ?*UCHAR = null,
    size: u32 = 0,
    cursor: u32 = 0,
    live: u32 = 0,
};

pub const TX_QUEUE = extern struct {
    magic: u32 = 0,
    storage: ?[*]ULONG = null,
    words: u32 = 0,
    capacity: u32 = 0,
    count: u32 = 0,
    head: u32 = 0,
    last_wait: ULONG = 0,
};

pub const TX_SEMAPHORE = extern struct {
    magic: u32 = 0,
    count: ULONG = 0,
    last_wait: ULONG = 0,
};

pub const TX_MUTEX = extern struct {
    magic: u32 = 0,
    owned: ULONG = 0,
    inherit: UINT = 0,
};

pub const TX_THREAD = extern struct {
    magic: u32 = 0,
    entry: ?*const fn (ULONG) callconv(.c) void = null,
    input: ULONG = 0,
    priority: UINT = 0,
    stack_size: ULONG = 0,
    terminated: bool = false,
};

pub const TX_TIMER = extern struct {
    magic: u32 = 0,
    expiry: ?*const fn (ULONG) callconv(.c) void = null,
    input: ULONG = 0,
    initial: ULONG = 0,
    reschedule: ULONG = 0,
    active: bool = false,
};

pub const Ra8EspHostedTxShim = extern struct {
    ticks: ULONG = 0,
    status: [k_ra8_esp_hosted_tx_shim_family_count]UINT = @splat(0),
    armed: [k_ra8_esp_hosted_tx_shim_family_count]bool = @splat(false),
    calls: [k_ra8_esp_hosted_tx_shim_family_count]u32 = @splat(0),
    sleeps: u32 = 0,
    last_sleep: ULONG = 0,
    relinquishes: u32 = 0,
};

pub extern var g_ra8_esp_hosted_tx_shim: Ra8EspHostedTxShim;

pub inline fn internal_ra8_esp_hosted_tx_shim_reset() void {
    g_ra8_esp_hosted_tx_shim = .{};
}

pub inline fn internal_ra8_esp_hosted_tx_shim_arm(family: Ra8EspHostedTxShimFamily, status: UINT) void {
    if (family < k_ra8_esp_hosted_tx_shim_family_count) {
        g_ra8_esp_hosted_tx_shim.status[family] = status;
        g_ra8_esp_hosted_tx_shim.armed[family] = true;
    }
}

pub inline fn internal_ra8_esp_hosted_tx_shim_set_ticks(ticks: ULONG) void {
    g_ra8_esp_hosted_tx_shim.ticks = ticks;
}

pub inline fn internal_ra8_esp_hosted_tx_shim_fire_timer(timer_ptr: ?*TX_TIMER) bool {
    const t = timer_ptr orelse return false;
    if (t.magic != k_ra8_esp_hosted_tx_shim_magic) return false;
    if (!t.active) return false;
    const expiry = t.expiry orelse return false;
    if (t.reschedule == 0) {
        t.active = false;
    }
    expiry(t.input);
    return true;
}

comptime {
    std.debug.assert(@sizeOf(HostedOsiFuncs) == 67 * @sizeOf(usize));
    std.debug.assert(@sizeOf(Ra8PinInterface) == 7 * @sizeOf(usize));
    std.debug.assert(@sizeOf(Ra8IoSpiBusIface) == 3 * @sizeOf(usize));
    std.debug.assert(@sizeOf(Ra8IoSpiBus) == 2 * @sizeOf(usize));
    std.debug.assert(@sizeOf(Ra8EspHostedFmtSpec) == 8);
    std.debug.assert(@sizeOf(Ra8EspHostedPortCfg) == 12);
    std.debug.assert(@sizeOf(Ra8EspHostedTxShim) == 80);
}

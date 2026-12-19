//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig ABI types, constants, and external declarations for
//! `libs/ra8_c6proto`'s `ra8_esp_hosted_*` port modules. Contains zero `export`s.

const err_mod = @import("err");
const soc_ra8 = @import("soc_ra8");
pub const va = @import("va_compat.zig");

pub const ra8_err_t = err_mod.ra8_err_t;
pub const k_ra8_ok = err_mod.k_ra8_ok;
pub const k_ra8_err_no_mem = err_mod.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = err_mod.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = err_mod.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = err_mod.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = err_mod.k_ra8_err_not_found;
pub const k_ra8_err_exists = err_mod.k_ra8_err_exists;
pub const k_ra8_err_not_initialized = err_mod.k_ra8_err_not_initialized;
pub const k_ra8_err_gpio_conflict = err_mod.k_ra8_err_gpio_conflict;
pub const k_ra8_err_rtos_error = err_mod.k_ra8_err_rtos_error;
pub const k_ra8_err_spi_error = err_mod.k_ra8_err_spi_error;
pub const k_ra8_err_null_ptr = err_mod.k_ra8_err_null_ptr;

pub const k_ra8_icu_irqmd_falling = soc_ra8.icu.k_ra8_icu_irqmd_falling;
pub const k_ra8_icu_irqmd_rising = soc_ra8.icu.k_ra8_icu_irqmd_rising;
pub const k_ra8_icu_irqmd_both = soc_ra8.icu.k_ra8_icu_irqmd_both;
pub const k_ra8_icu_irqmd_low = soc_ra8.icu.k_ra8_icu_irqmd_low;
pub const k_ra8_icu_fclksel_pclkb = soc_ra8.icu.k_ra8_icu_fclksel_pclkb;

pub const ra8_port_pin_t = u16;
pub const ra8_level_t = u8;
pub const ra8_pin_pull_t = u8;
pub const ra8_reset_cause_t = u8;
pub const esp_event_base_t = ?[*:0]const u8;

pub const k_ra8_port_max: u16 = 14;
pub const k_ra8_pin_max: u16 = 15;
pub const k_ra8_pin_none: u16 = 0xFFFF;
pub const k_ra8_level_low: ra8_level_t = 0;
pub const k_ra8_level_high: ra8_level_t = 1;
pub const k_ra8_pull_none: ra8_pin_pull_t = 0;
pub const k_ra8_pull_up: ra8_pin_pull_t = 1;
pub const k_ra8_psel_sci_async: u8 = 0x04;
pub const k_ra8_spi_mode_3: u8 = 3;
pub const k_ra8_spi_width_8: u8 = 7;

pub const k_ra8_reset_cause_unknown: ra8_reset_cause_t = 0;
pub const k_ra8_reset_cause_deep_sw_standby: ra8_reset_cause_t = 7;

pub const k_ra8_board_pmod1_spi_cs: u16 = 0x0804;
pub const k_ra8_board_pmod1_spi_copi: u16 = 0x0801;
pub const k_ra8_board_pmod1_spi_cipo: u16 = 0x0802;
pub const k_ra8_board_pmod1_spi_sck: u16 = 0x0803;
pub const k_ra8_board_pmod1_irq: u16 = 0x0006;
pub const k_ra8_board_pmod1_reset: u16 = 0x0402;
pub const k_ra8_board_pmod1_gpio_a: u16 = 0x040C;
pub const k_ra8_board_pmod1_gpio_b: u16 = 0x040D;
pub const k_ra8_board_pmod1_sci_channel: u8 = 2;

pub const k_ra8_esp_hosted_pin_chip_select: u16 = k_ra8_board_pmod1_spi_cs;
pub const k_ra8_esp_hosted_pin_copi: u16 = k_ra8_board_pmod1_spi_copi;
pub const k_ra8_esp_hosted_pin_cipo: u16 = k_ra8_board_pmod1_spi_cipo;
pub const k_ra8_esp_hosted_pin_sck: u16 = k_ra8_board_pmod1_spi_sck;
pub const k_ra8_esp_hosted_pin_handshake: u16 = k_ra8_board_pmod1_irq;
pub const k_ra8_esp_hosted_pin_data_ready: u16 = k_ra8_board_pmod1_reset;
pub const k_ra8_esp_hosted_pin_reset: u16 = k_ra8_pin_none;
pub const k_ra8_esp_hosted_irq_none: u8 = 0xFF;

pub const k_ra8_c6link_frame_bytes: usize = 1600;
pub const k_ra8_c6link_dma_align: usize = 64;

pub const k_fw_clock_module_core: u8 = 1;

pub const FwClockModule = extern struct {
    kind: u8,
    index: u8,
};

pub const k_ra8_esp_hosted_fmt_digits_max: usize = 20;
pub const k_ra8_esp_hosted_fmt_width_max: u16 = 64;
pub const k_ra8_esp_hosted_fmt_spec_max: u8 = 12;

pub const FmtLen = enum(u8) {
    int = 0,
    long = 1,
    llong = 2,
    size = 3,
};

pub const FmtSpec = extern struct {
    width: u16 = 0,
    consumed: u8 = 0,
    conv: u8 = 0,
    len: FmtLen = .int,
    zero_pad: bool = false,
    left_justify: bool = false,
};

pub const k_ra8_esp_hosted_log_dump_radix: u8 = 16;
pub const k_ra8_esp_hosted_log_dump_nibbles: u8 = 2;

pub const RA8_LOG_LEVEL_NONE: u8 = 0;
pub const RA8_LOG_LEVEL_ERROR: u8 = 1;
pub const RA8_LOG_LEVEL_WARN: u8 = 2;
pub const RA8_LOG_LEVEL_INFO: u8 = 3;
pub const RA8_LOG_LEVEL_DEBUG: u8 = 4;
pub const RA8_LOG_LEVEL: u8 = RA8_LOG_LEVEL_WARN;

pub const ESP_LOG_NONE: c_int = 0;
pub const ESP_LOG_ERROR: c_int = 1;
pub const ESP_LOG_WARN: c_int = 2;
pub const ESP_LOG_INFO: c_int = 3;
pub const ESP_LOG_DEBUG: c_int = 4;
pub const ESP_LOG_VERBOSE: c_int = 5;

pub const RET_OK: c_int = 0;
pub const RET_FAIL: c_int = -1;
pub const RET_INVALID: c_int = -2;
pub const RET_FAIL_TIMEOUT: c_int = -3;

pub const H_GPIO_MODE_DEF_INPUT: u32 = 0;
pub const H_GPIO_MODE_DEF_OUTPUT: u32 = 1;
pub const H_GPIO_PULL_UP: u32 = 0;
pub const H_GPIO_PULL_DOWN: u32 = 1;
pub const H_HS_VAL_ACTIVE: i32 = 1;
pub const H_HS_INTR_EDGE: u8 = 1;
pub const H_DR_VAL_ACTIVE: c_int = 1;
pub const H_DR_INTR_EDGE: u8 = 1;
pub const H_RESET_VAL_INACTIVE: ra8_level_t = 1;
pub const H_TIMER_TYPE_ONESHOT: c_int = 1;
pub const H_TIMER_TYPE_PERIODIC: c_int = 2;
pub const H_TRANSPORT_QUEUE_SIZE: u16 = 20;
pub const H_SPI_FD_CLK_MHZ: u32 = 5;
pub const H_SPI_HD_CONFIG_1_DATA_LINE: u32 = 1;
pub const H_SPI_HD_CONFIG_2_DATA_LINES: u32 = 2;
pub const H_SPI_HD_CONFIG_4_DATA_LINES: u32 = 4;
pub const MAX_TRANSPORT_BUFFER_SIZE: u32 = 1600;

pub const HOSTED_WAKEUP_UNDEFINED: c_int = 0;
pub const HOSTED_WAKEUP_NORMAL_REBOOT: c_int = 1;
pub const HOSTED_WAKEUP_DEEP_SLEEP: c_int = 2;

pub const k_ra8_esp_hosted_gpio_row_max: usize = 4;
pub const k_ra8_esp_hosted_gpio_poll_ms_default: u16 = 2;
pub const k_ra8_esp_hosted_gpio_irq_priority: u8 = 6;

pub const k_ra8_esp_hosted_max_queues: usize = 8;
pub const k_ra8_esp_hosted_max_semaphores: usize = 8;
pub const k_ra8_esp_hosted_max_mutexes: usize = 4;
pub const k_ra8_esp_hosted_max_threads: usize = 4;
pub const k_ra8_esp_hosted_max_timers: usize = 4;
pub const k_ra8_esp_hosted_queue_pool_bytes: usize = 8192;
pub const k_ra8_esp_hosted_pool_bytes: usize = 65536;
pub const k_ra8_esp_hosted_spi_mode: u8 = 3;

pub const Ra8PinInterface = extern struct {
    output_init: ?*const fn (?*anyopaque, ra8_port_pin_t, ra8_level_t) callconv(.c) ra8_err_t = null,
    input_init: ?*const fn (?*anyopaque, ra8_port_pin_t, ra8_pin_pull_t) callconv(.c) ra8_err_t = null,
    write: ?*const fn (?*anyopaque, ra8_port_pin_t, ra8_level_t) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, ra8_port_pin_t, ?*ra8_level_t) callconv(.c) ra8_err_t = null,
    toggle: ?*const fn (?*anyopaque, ra8_port_pin_t) callconv(.c) ra8_err_t = null,
    release: ?*const fn (?*anyopaque, ra8_port_pin_t) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8GpioIrqCfg = extern struct {
    pull: ra8_pin_pull_t,
    sense: u8,
    filter_div: u8,
    filter_en: bool,
    priority: u8,
};

pub const Ra8SciSpiCfg = extern struct {
    baud_hz: u32,
    pclk_hz: u32,
    mode: u8,
    lsb_first: bool,
};

pub const Ra8IoSpiBus = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

pub const HostedTransportContext = extern struct {
    tx_buf: ?[*]u8 = null,
    tx_buf_size: u32 = 0,
    rx_buf: ?[*]u8 = null,
};

pub const FwC6linkTransport = extern struct {
    transfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u16) callconv(.c) ra8_err_t = null,
    handshake_active: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8EspHostedPortCfg = extern struct {
    pclk_hz: u32,
    sck_hz: u32,
    edge_poll_ms: u16,
    sci_channel: u8,
};

pub const Ra8EspHostedEventCb = ?*const fn (?*anyopaque, ?[*:0]const u8, i32, ?*const anyopaque, usize) callconv(.c) void;

pub const GpioPin = extern struct {
    port: ?*anyopaque = null,
    pin: c_int = 0,
};

pub const EspHostedSpiConfig = extern struct {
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

pub const HostedOsiFuncs = extern struct {
    _h_memcpy: ?*const fn (?*anyopaque, ?*const anyopaque, u32) callconv(.c) ?*anyopaque = null,
    _h_memset: ?*const fn (?*anyopaque, c_int, usize) callconv(.c) ?*anyopaque = null,
    _h_malloc: ?*const fn (usize) callconv(.c) ?*anyopaque = null,
    _h_calloc: ?*const fn (usize, usize) callconv(.c) ?*anyopaque = null,
    _h_free: ?*const fn (?*anyopaque) callconv(.c) void = null,
    _h_realloc: ?*const fn (?*anyopaque, usize) callconv(.c) ?*anyopaque = null,
    _h_malloc_align: ?*const fn (usize, usize) callconv(.c) ?*anyopaque = null,
    _h_free_align: ?*const fn (?*anyopaque) callconv(.c) void = null,
    _h_thread_create: ?*const fn (?[*:0]const u8, u32, u32, ?*const fn (?*const anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) ?*anyopaque = null,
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
    _h_timer_start: ?*const fn (?[*:0]const u8, c_int, c_int, ?*const fn (?*anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) ?*anyopaque = null,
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
    _h_printf: ?*const fn (c_int, ?[*:0]const u8, ?[*:0]const u8, ...) callconv(.c) void = null,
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
    _h_event_post: ?*const fn (esp_event_base_t, i32, ?*anyopaque, usize, u32) callconv(.c) c_int = null,
};

pub const HostedConfig = extern struct {
    funcs: ?*HostedOsiFuncs = null,
};

pub extern var g_hosted_osi_funcs: HostedOsiFuncs;
pub extern var g_h: HostedConfig;
pub extern const g_ra8_gpio_pin_interface: Ra8PinInterface;

pub extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_debug(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;
pub extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) callconv(.c) void;

pub extern fn ra8_gpio_attach_irq(
    pin: ra8_port_pin_t,
    irq_num: u8,
    cfg: *const Ra8GpioIrqCfg,
    handler: *const fn (?*anyopaque) callconv(.c) void,
    ctx: ?*anyopaque,
) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_detach_irq(pin: ra8_port_pin_t, irq_num: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_gpio_release(pin: ra8_port_pin_t) callconv(.c) ra8_err_t;
pub extern fn ra8_pfs_route_peripheral(pin: ra8_port_pin_t, psel: u8, owner: [*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_spi_init(channel: u8, cfg: *const Ra8SciSpiCfg) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_spi_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_spi_bus_bind_sci_spi(bus: *Ra8IoSpiBus, channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_spi_bus_write_read(
    bus: *const Ra8IoSpiBus,
    tx: ?*const anyopaque,
    rx: ?*anyopaque,
    len: u32,
    width: u8,
) callconv(.c) ra8_err_t;
pub extern fn ra8_reset_get_cause(out_cause: *ra8_reset_cause_t) callconv(.c) ra8_err_t;
pub extern fn ra8_board_clock() callconv(.c) ?*const anyopaque;
pub extern fn fw_clock_rate_for(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) callconv(.c) ra8_err_t;

pub extern fn ra8_esp_hosted_port_is_ready() callconv(.c) bool;
pub extern fn ra8_esp_hosted_pin_irq_num(pin: ra8_port_pin_t) callconv(.c) u8;
pub extern fn ra8_esp_hosted_log_write(level: c_int, tag: ?[*:0]const u8, fmt: ?[*:0]const u8, ...) callconv(.c) void;
pub extern fn ra8_esp_hosted_mem_dump(label: ?[*:0]const u8) callconv(.c) void;

pub extern fn priv_ra8_esp_hosted_log_vwrite(level: c_int, tag: ?[*:0]const u8, fmt: ?[*:0]const u8, ap: va.CValistParam) callconv(.c) void;
pub extern fn priv_ra8_esp_hosted_fmt_utoa(buf: ?[*]u8, value: u64, base: u8, upper: bool) callconv(.c) u8;
pub extern fn priv_ra8_esp_hosted_gpio_pin_interface() callconv(.c) *const Ra8PinInterface;
pub extern fn priv_ra8_esp_hosted_gpio_edge_register(
    pin: ra8_port_pin_t,
    sense: u8,
    handler: ?*const fn (?*anyopaque) callconv(.c) void,
    arg: ?*anyopaque,
) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_gpio_edge_unregister(pin: ra8_port_pin_t) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_gpio_set_edge_poll_ms(period_ms: u16) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_gpio_bind(out: ?*HostedOsiFuncs) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_spi_open(sci_channel: u8, pclk_hz: u32, sck_hz: u32) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_spi_close() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_spi_bind(out: ?*HostedOsiFuncs) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_osi_bind_all(out: ?*HostedOsiFuncs) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_osi_bind_absent(out: ?*HostedOsiFuncs) callconv(.c) void;
pub extern fn priv_ra8_esp_hosted_rtos_init() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_deinit() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_bind(out: ?*HostedOsiFuncs) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_bind_pool(out: ?*HostedOsiFuncs) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_bind_sync(out: ?*HostedOsiFuncs) callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_pool_init() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_pool_deinit() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_pool_stats(out_available: ?*u32, out_fragments: ?*u32) callconv(.c) void;
pub extern fn priv_ra8_esp_hosted_rtos_sync_init() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_sync_deinit() callconv(.c) ra8_err_t;
pub extern fn priv_ra8_esp_hosted_rtos_slot_take(used: ?[*]bool, count: u32) callconv(.c) u32;
pub extern fn priv_ra8_esp_hosted_rtos_slot_index(
    handle: ?*const anyopaque,
    base: ?*const anyopaque,
    stride: usize,
    count: u32,
    used: ?[*]const bool,
) callconv(.c) u32;
pub extern fn priv_ra8_esp_hosted_rtos_ms_to_ticks(timeout_ms: c_int) callconv(.c) u32;

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared Zig ABI types, constants, and external declarations for
//! `libs/net/ra8_c6proto`'s `ra8_esp_hosted_*` port modules. Contains zero `export`s.

const err_mod = @import("err");
const ra8_regs = @import("ra8_regs");

pub const Ra8Err = err_mod.Err;
pub const ok = err_mod.ok;
pub const no_mem = err_mod.no_mem;
pub const invalid_arg = err_mod.invalid_arg;
pub const invalid_state = err_mod.invalid_state;
pub const invalid_size = err_mod.invalid_size;
pub const not_found = err_mod.not_found;
pub const exists = err_mod.exists;
pub const not_initialized = err_mod.not_initialized;
pub const gpio_conflict = err_mod.gpio_conflict;
pub const rtos_error = err_mod.rtos_error;
pub const spi_error = err_mod.spi_error;
pub const null_ptr = err_mod.null_ptr;

pub const ra8_icu_irqmd_falling = ra8_regs.icu.ra8_icu_irqmd_falling;
pub const ra8_icu_irqmd_rising = ra8_regs.icu.ra8_icu_irqmd_rising;
pub const ra8_icu_irqmd_both = ra8_regs.icu.ra8_icu_irqmd_both;
pub const ra8_icu_irqmd_low = ra8_regs.icu.ra8_icu_irqmd_low;
pub const ra8_icu_fclksel_pclkb = ra8_regs.icu.ra8_icu_fclksel_pclkb;

pub const PortPin = u16;
pub const Level = u8;
pub const PinPull = u8;
pub const ResetCause = u8;
pub const EspEventBase = ?[*:0]const u8;

pub const ra8_port_max: u16 = 14;
pub const ra8_pin_max: u16 = 15;
pub const ra8_level_low: Level = 0;
pub const ra8_level_high: Level = 1;
pub const ra8_pull_none: PinPull = 0;
pub const ra8_pull_up: PinPull = 1;
pub const ra8_psel_sci_async: u8 = 0x04;
pub const ra8_spi_mode_3: u8 = 3;
pub const ra8_spi_width_8: u8 = 7;

pub const ra8_reset_cause_unknown: ResetCause = 0;
pub const ra8_reset_cause_deep_sw_standby: ResetCause = 7;

pub const ra8_board_pmod1_spi_cs: u16 = 0x0804;
pub const ra8_board_pmod1_spi_copi: u16 = 0x0801;
pub const ra8_board_pmod1_spi_cipo: u16 = 0x0802;
pub const ra8_board_pmod1_spi_sck: u16 = 0x0803;
pub const ra8_board_pmod1_irq: u16 = 0x0006;
pub const ra8_board_pmod1_reset: u16 = 0x0402;
pub const ra8_board_pmod1_gpio_a: u16 = 0x040C;
pub const ra8_board_pmod1_gpio_b: u16 = 0x040D;
pub const ra8_board_pmod1_sci_channel: u8 = 2;

pub const ra8_esp_hosted_pin_chip_select: u16 = ra8_board_pmod1_spi_cs;
pub const ra8_esp_hosted_pin_copi: u16 = ra8_board_pmod1_spi_copi;
pub const ra8_esp_hosted_pin_cipo: u16 = ra8_board_pmod1_spi_cipo;
pub const ra8_esp_hosted_pin_sck: u16 = ra8_board_pmod1_spi_sck;
pub const ra8_esp_hosted_pin_handshake: u16 = ra8_board_pmod1_irq;
pub const ra8_esp_hosted_pin_data_ready: u16 = ra8_board_pmod1_reset;
// RA8FW-2476: wire C6 hardware RESET GPIO to Pmod1 GPIO_A (P412 = 0x040C).
pub const ra8_esp_hosted_pin_reset: ?u16 = ra8_board_pmod1_gpio_a;
pub const ra8_esp_hosted_irq_none: u8 = 0xFF;

pub const ra8_c6link_frame_bytes: usize = 1600;
pub const ra8_c6link_dma_align: usize = 64;

pub const fw_clock_module_core: u8 = 1;

pub const FwClockModule = extern struct {
    kind: u8,
    index: u8,
};

pub const ra8_esp_hosted_fmt_digits_max: usize = 20;
pub const ra8_esp_hosted_fmt_width_max: u16 = 64;
pub const ra8_esp_hosted_fmt_spec_max: u8 = 12;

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

pub const ra8_esp_hosted_log_dump_radix: u8 = 16;
pub const ra8_esp_hosted_log_dump_nibbles: u8 = 2;

pub const RA8_LOG_LEVEL_NONE: u8 = 0;
pub const RA8_LOG_LEVEL_ERROR: u8 = 1;
pub const RA8_LOG_LEVEL_WARN: u8 = 2;
pub const RA8_LOG_LEVEL_INFO: u8 = 3;
pub const RA8_LOG_LEVEL_DEBUG: u8 = 4;
pub const RA8_LOG_LEVEL: u8 = RA8_LOG_LEVEL_WARN;

pub const EspLogLevel = enum(i32) {
    none = 0,
    err = 1,
    warn = 2,
    info = 3,
    debug = 4,
    verbose = 5,

    pub fn fromRaw(raw: i32) EspLogLevel {
        if (raw <= @backingInt(EspLogLevel.none)) return .none;
        if (raw >= @backingInt(EspLogLevel.verbose)) return .verbose;
        return @fromBackingInt(raw);
    }
};

pub const ESP_LOG_NONE: i32 = @backingInt(EspLogLevel.none);
pub const ESP_LOG_ERROR: i32 = @backingInt(EspLogLevel.err);
pub const ESP_LOG_WARN: i32 = @backingInt(EspLogLevel.warn);
pub const ESP_LOG_INFO: i32 = @backingInt(EspLogLevel.info);
pub const ESP_LOG_DEBUG: i32 = @backingInt(EspLogLevel.debug);
pub const ESP_LOG_VERBOSE: i32 = @backingInt(EspLogLevel.verbose);

pub const OsiError = error{
    InvalidArg,
    Failed,
    Timeout,
};

pub const OsiStatus = enum(i32) {
    ok = 0,
    fail = -1,
    invalid = -2,
    timeout = -3,
};

pub const RET_OK: i32 = @backingInt(OsiStatus.ok);
pub const RET_FAIL: i32 = @backingInt(OsiStatus.fail);
pub const RET_INVALID: i32 = @backingInt(OsiStatus.invalid);
pub const RET_FAIL_TIMEOUT: i32 = @backingInt(OsiStatus.timeout);

pub fn osiErrorCode(err: OsiError) i32 {
    return switch (err) {
        error.InvalidArg => RET_INVALID,
        error.Failed => RET_FAIL,
        error.Timeout => RET_FAIL_TIMEOUT,
    };
}

pub fn osiResult(res: OsiError!void) i32 {
    res catch |err| return osiErrorCode(err);
    return RET_OK;
}

pub fn osiValue(res: OsiError!i32) i32 {
    return res catch |err| osiErrorCode(err);
}

pub fn osiFromRa8Err(err: Ra8Err) OsiError!void {
    if (err != ok) return error.Failed;
}

pub const H_GPIO_MODE_DEF_INPUT: u32 = 0;
pub const H_GPIO_MODE_DEF_OUTPUT: u32 = 1;
pub const H_GPIO_PULL_UP: u32 = 0;
pub const H_GPIO_PULL_DOWN: u32 = 1;
pub const H_HS_VAL_ACTIVE: i32 = 1;
pub const H_HS_INTR_EDGE: u8 = 1;
pub const H_DR_VAL_ACTIVE: i32 = 1;
pub const H_DR_INTR_EDGE: u8 = 1;
pub const H_RESET_VAL_INACTIVE: Level = 1;
pub const H_TIMER_TYPE_ONESHOT: i32 = 1;
pub const H_TIMER_TYPE_PERIODIC: i32 = 2;
pub const H_TRANSPORT_QUEUE_SIZE: u16 = 20;
pub const H_SPI_FD_CLK_MHZ: u32 = 5;
pub const H_SPI_HD_CONFIG_1_DATA_LINE: u32 = 1;
pub const H_SPI_HD_CONFIG_2_DATA_LINES: u32 = 2;
pub const H_SPI_HD_CONFIG_4_DATA_LINES: u32 = 4;
pub const MAX_TRANSPORT_BUFFER_SIZE: u32 = 1600;

pub const WakeupReason = enum(i32) {
    undefined = 0,
    normal_reboot = 1,
    deep_sleep = 2,
};

pub const HOSTED_WAKEUP_UNDEFINED: i32 = @backingInt(WakeupReason.undefined);
pub const HOSTED_WAKEUP_NORMAL_REBOOT: i32 = @backingInt(WakeupReason.normal_reboot);
pub const HOSTED_WAKEUP_DEEP_SLEEP: i32 = @backingInt(WakeupReason.deep_sleep);

pub const ra8_esp_hosted_gpio_row_max: usize = 4;
pub const ra8_esp_hosted_gpio_poll_ms_default: u16 = 2;
pub const ra8_esp_hosted_gpio_irq_priority: u8 = 6;

pub const ra8_esp_hosted_max_queues: usize = 8;
pub const ra8_esp_hosted_max_semaphores: usize = 8;
pub const ra8_esp_hosted_max_mutexes: usize = 4;
pub const ra8_esp_hosted_max_threads: usize = 4;
pub const ra8_esp_hosted_max_timers: usize = 4;
pub const ra8_esp_hosted_queue_pool_bytes: usize = 8192;
pub const ra8_esp_hosted_pool_bytes: usize = 65536;
pub const ra8_esp_hosted_spi_mode: u8 = 3;

pub const Ra8PinInterface = extern struct {
    output_init: ?*const fn (?*anyopaque, PortPin, Level) Ra8Err = null,
    input_init: ?*const fn (?*anyopaque, PortPin, PinPull) Ra8Err = null,
    write: ?*const fn (?*anyopaque, PortPin, Level) Ra8Err = null,
    read: ?*const fn (?*anyopaque, PortPin, ?*Level) Ra8Err = null,
    toggle: ?*const fn (?*anyopaque, PortPin) Ra8Err = null,
    release: ?*const fn (?*anyopaque, PortPin) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8GpioIrqCfg = extern struct {
    pull: PinPull,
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
    transfer: ?*const fn (?*anyopaque, ?[*]const u8, ?[*]u8, u16) Ra8Err = null,
    handshake_active: ?*const fn (?*anyopaque) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) void = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8EspHostedPortCfg = extern struct {
    pclk_hz: u32,
    sck_hz: u32,
    edge_poll_ms: u16,
    sci_channel: u8,
};

pub const Ra8EspHostedEventCb = ?*const fn (?*anyopaque, ?[*:0]const u8, i32, ?*const anyopaque, usize) void;

pub const GpioPin = extern struct {
    port: ?*anyopaque = null,
    pin: i32 = 0,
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
    _h_memcpy: ?*const fn (?*anyopaque, ?*const anyopaque, u32) ?*anyopaque = null,
    _h_memset: ?*const fn (?*anyopaque, i32, usize) ?*anyopaque = null,
    _h_malloc: ?*const fn (usize) ?*anyopaque = null,
    _h_calloc: ?*const fn (usize, usize) ?*anyopaque = null,
    _h_free: ?*const fn (?*anyopaque) void = null,
    _h_realloc: ?*const fn (?*anyopaque, usize) ?*anyopaque = null,
    _h_malloc_align: ?*const fn (usize, usize) ?*anyopaque = null,
    _h_free_align: ?*const fn (?*anyopaque) void = null,
    _h_thread_create: ?*const fn (?[*:0]const u8, u32, u32, ?*const fn (?*const anyopaque) void, ?*anyopaque) ?*anyopaque = null,
    _h_thread_cancel: ?*const fn (?*anyopaque) i32 = null,
    _h_thread_yield: ?*const fn () void = null,
    _h_msleep: ?*const fn (u32) u32 = null,
    _h_usleep: ?*const fn (u32) u32 = null,
    _h_sleep: ?*const fn (u32) u32 = null,
    _h_blocking_delay: ?*const fn (u32) u32 = null,
    _h_queue_item: ?*const fn (?*anyopaque, ?*anyopaque, i32) i32 = null,
    _h_create_queue: ?*const fn (u32, u32) ?*anyopaque = null,
    _h_dequeue_item: ?*const fn (?*anyopaque, ?*anyopaque, i32) i32 = null,
    _h_queue_msg_waiting: ?*const fn (?*anyopaque) i32 = null,
    _h_destroy_queue: ?*const fn (?*anyopaque) i32 = null,
    _h_reset_queue: ?*const fn (?*anyopaque) i32 = null,
    _h_unlock_mutex: ?*const fn (?*anyopaque) i32 = null,
    _h_create_mutex: ?*const fn () ?*anyopaque = null,
    _h_lock_mutex: ?*const fn (?*anyopaque, i32) i32 = null,
    _h_destroy_mutex: ?*const fn (?*anyopaque) i32 = null,
    _h_post_semaphore: ?*const fn (?*anyopaque) i32 = null,
    _h_post_semaphore_from_isr: ?*const fn (?*anyopaque) i32 = null,
    _h_create_semaphore: ?*const fn (i32) ?*anyopaque = null,
    _h_get_semaphore: ?*const fn (?*anyopaque, i32) i32 = null,
    _h_destroy_semaphore: ?*const fn (?*anyopaque) i32 = null,
    _h_timer_stop: ?*const fn (?*anyopaque) i32 = null,
    _h_timer_start: ?*const fn (?[*:0]const u8, i32, i32, ?*const fn (?*anyopaque) void, ?*anyopaque) ?*anyopaque = null,
    _h_get_time_ms: ?*const fn () u64 = null,
    _h_config_gpio: ?*const fn (?*anyopaque, u32, u32) i32 = null,
    _h_config_gpio_as_interrupt: ?*const fn (?*anyopaque, u32, u32, ?*const fn (?*anyopaque) void, ?*anyopaque) i32 = null,
    _h_teardown_gpio_interrupt: ?*const fn (?*anyopaque, u32) i32 = null,
    _h_read_gpio: ?*const fn (?*anyopaque, u32) i32 = null,
    _h_write_gpio: ?*const fn (?*anyopaque, u32, u32) i32 = null,
    _h_pull_gpio: ?*const fn (?*anyopaque, u32, u32, u32) i32 = null,
    _h_hold_gpio: ?*const fn (?*anyopaque, u32, u32) i32 = null,
    _h_get_host_wakeup_or_reboot_reason: ?*const fn () i32 = null,
    _h_bus_init: ?*const fn () ?*anyopaque = null,
    _h_bus_deinit: ?*const fn (?*anyopaque) i32 = null,
    _h_do_bus_transfer: ?*const fn (?*anyopaque) i32 = null,
    _h_event_wifi_post: ?*const fn (i32, ?*anyopaque, usize, u32) i32 = null,
    _h_printf: ?*const fn (i32, ?[*:0]const u8, ?[*:0]const u8) void = null,
    _h_hosted_init_hook: ?*const fn () void = null,
    _h_sdio_card_init: ?*const fn (?*anyopaque, bool) i32 = null,
    _h_sdio_card_deinit: ?*const fn (?*anyopaque) i32 = null,
    _h_sdio_read_reg: ?*const fn (?*anyopaque, u32, ?[*]u8, u16, bool) i32 = null,
    _h_sdio_write_reg: ?*const fn (?*anyopaque, u32, ?[*]u8, u16, bool) i32 = null,
    _h_sdio_read_block: ?*const fn (?*anyopaque, u32, ?[*]u8, u16, bool) i32 = null,
    _h_sdio_write_block: ?*const fn (?*anyopaque, u32, ?[*]u8, u16, bool) i32 = null,
    _h_sdio_wait_slave_intr: ?*const fn (?*anyopaque, u32) i32 = null,
    _h_spi_hd_read_reg: ?*const fn (u32, ?*u32, i32, bool) i32 = null,
    _h_spi_hd_write_reg: ?*const fn (u32, ?*u32, bool) i32 = null,
    _h_spi_hd_read_dma: ?*const fn (?[*]u8, u16, bool) i32 = null,
    _h_spi_hd_write_dma: ?*const fn (?[*]u8, u16, bool) i32 = null,
    _h_spi_hd_set_data_lines: ?*const fn (u32) i32 = null,
    _h_spi_hd_send_cmd9: ?*const fn () i32 = null,
    _h_uart_read: ?*const fn (?*anyopaque, ?[*]u8, u16) i32 = null,
    _h_uart_write: ?*const fn (?*anyopaque, ?[*]u8, u16) i32 = null,
    _h_uart_flush_input: ?*const fn (?*anyopaque) i32 = null,
    _h_restart_host: ?*const fn () i32 = null,
    _h_config_host_power_save_hal_impl: ?*const fn (u32, ?*anyopaque, u32, i32) i32 = null,
    _h_start_host_power_save_hal_impl: ?*const fn (u32) i32 = null,
    _h_event_post: ?*const fn (EspEventBase, i32, ?*anyopaque, usize, u32) i32 = null,
};

pub const HostedConfig = extern struct {
    funcs: ?*HostedOsiFuncs = null,
};

pub var g_hosted_osi_funcs: HostedOsiFuncs = .{};
pub var g_h: HostedConfig = .{ .funcs = &g_hosted_osi_funcs };
const c6proto_opts = @import("c6proto_options");

const port_compat = struct {
    const has_plat = c6proto_opts.has_platform;
    const dummy_pin_iface: Ra8PinInterface = .{};

    pub fn defaultPinInterface() *const Ra8PinInterface {
        if (comptime has_plat) return @ptrCast(@alignCast(@import("ra8_hal").gpio.pinInterfaceDefault()));
        return &dummy_pin_iface;
    }
    pub fn logEmitError(tag: [*:0]const u8, message: [*:0]const u8) void {
        if (comptime has_plat) @import("fw_core").log.emitError(tag, message);
    }
    pub fn logEmitWarn(tag: [*:0]const u8, message: [*:0]const u8) void {
        if (comptime has_plat) @import("fw_core").log.emitWarn(tag, message);
    }
    pub fn logEmitInfo(tag: [*:0]const u8, message: [*:0]const u8) void {
        if (comptime has_plat) @import("fw_core").log.emitInfo(tag, message);
    }
    pub fn logEmitDebug(tag: [*:0]const u8, message: [*:0]const u8) void {
        if (comptime has_plat) @import("fw_core").log.emitDebug(tag, message);
    }
    pub fn logEmitErrorVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        if (comptime has_plat) @import("fw_core").log.emitErrorVal(tag, message, value);
    }
    pub fn logEmitInfoVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        if (comptime has_plat) @import("fw_core").log.emitInfoVal(tag, message, value);
    }
    pub fn gpioAttachIrq(pin: PortPin, irq_num: u8, cfg: *const Ra8GpioIrqCfg, handler: *const fn (?*anyopaque) void, ctx: ?*anyopaque) Ra8Err {
        if (comptime has_plat) return @import("ra8_hal").gpio.attachIrq(pin, irq_num, @ptrCast(cfg), handler, ctx);
        return ok;
    }
    pub fn gpioDetachIrq(pin: PortPin, irq_num: u8) Ra8Err {
        if (comptime has_plat) return @import("ra8_hal").gpio.detachIrq(pin, irq_num);
        return ok;
    }
    pub fn gpioRelease(pin: PortPin) Ra8Err {
        if (comptime has_plat) return @import("ra8_hal").gpio.release(pin);
        return ok;
    }
    pub fn pfsRoutePeripheral(pin: PortPin, psel: u8, owner: [*:0]const u8) Ra8Err {
        if (comptime has_plat) return @import("ra8_hal").gpio.pfsRoutePeripheral(pin, psel, owner);
        return ok;
    }
    pub fn sciSpiInit(channel: u8, cfg: *const Ra8SciSpiCfg) Ra8Err {
        if (comptime has_plat) return @import("ra8_hal").sci_spi.initRaw(channel, @ptrCast(@alignCast(cfg)));
        return ok;
    }
    pub fn sciSpiDeinit(channel: u8) Ra8Err {
        if (comptime has_plat) return @import("ra8_hal").sci_spi.deinit(channel);
        return ok;
    }
    pub fn ioSpiBusBindSciSpi(bus: *Ra8IoSpiBus, channel: u8) Ra8Err {
        if (comptime has_plat) {
            const ra8_io = @import("ra8_io");
            var tmp: ra8_io.SpiBus = .{};
            const rc = ra8_io.spi_bus_sci_spi.bind(&tmp, channel);
            if (rc == ok) {
                bus.iface = @ptrCast(tmp.iface);
                bus.ctx = tmp.ctx;
            }
            return rc;
        }
        return ok;
    }
    pub fn ioSpiBusWriteRead(bus: *const Ra8IoSpiBus, tx_buf: ?*const anyopaque, rx_buf: ?*anyopaque, len: u32, width: u8) Ra8Err {
        if (comptime has_plat) {
            const ra8_io = @import("ra8_io");
            const tmp: ra8_io.SpiBus = .{
                .iface = @ptrCast(@alignCast(bus.iface)),
                .ctx = bus.ctx,
            };
            return ra8_io.spi_bus.writeRead(&tmp, tx_buf, rx_buf, len, width);
        }
        return ok;
    }
    pub fn resetGetCause(out_cause: *ResetCause) Ra8Err {
        if (comptime has_plat) return @import("ra8_hal").reset.getCause(@ptrCast(@alignCast(out_cause)));
        return ok;
    }
    pub fn boardClock() ?*const anyopaque {
        if (comptime has_plat) return @import("ra8_board_ek_ra8d2").abi.ra8_board_clock();
        return null;
    }
    pub fn clockRateFor(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) Ra8Err {
        if (comptime has_plat) {
            const fw_if_api = @import("fw_if_api");
            const mod_val: fw_if_api.clock.Module = .{ .kind = module.kind, .index = module.index };
            return fw_if_api.clock.rateFor(@ptrCast(@alignCast(clk)), mod_val, out_hz);
        }
        return ok;
    }
};

/// Zig DI hooks for the ESP-Hosted port substrate (logging, GPIO, SPI,
/// reset, clock). Unset fields fall back to `compat_exports.port` until W5C
/// wires `fw_core`, `ra8_hal`, `ra8_io`, and `ra8_board_ek_ra8d2` directly.
pub const PortHooks = struct {
    gpio_pin_interface: ?*const fn () *const Ra8PinInterface = null,
    log_error: ?*const fn ([*:0]const u8, [*:0]const u8) void = null,
    log_warn: ?*const fn ([*:0]const u8, [*:0]const u8) void = null,
    log_info: ?*const fn ([*:0]const u8, [*:0]const u8) void = null,
    log_debug: ?*const fn ([*:0]const u8, [*:0]const u8) void = null,
    log_error_val: ?*const fn ([*:0]const u8, [*:0]const u8, u32) void = null,
    log_info_val: ?*const fn ([*:0]const u8, [*:0]const u8, u32) void = null,
    gpio_attach_irq: ?*const fn (PortPin, u8, *const Ra8GpioIrqCfg, *const fn (?*anyopaque) void, ?*anyopaque) Ra8Err = null,
    gpio_detach_irq: ?*const fn (PortPin, u8) Ra8Err = null,
    gpio_release: ?*const fn (PortPin) Ra8Err = null,
    pfs_route_peripheral: ?*const fn (PortPin, u8, [*:0]const u8) Ra8Err = null,
    sci_spi_init: ?*const fn (u8, *const Ra8SciSpiCfg) Ra8Err = null,
    sci_spi_deinit: ?*const fn (u8) Ra8Err = null,
    io_spi_bus_bind_sci_spi: ?*const fn (*Ra8IoSpiBus, u8) Ra8Err = null,
    io_spi_bus_write_read: ?*const fn (*const Ra8IoSpiBus, ?*const anyopaque, ?*anyopaque, u32, u8) Ra8Err = null,
    reset_get_cause: ?*const fn (*ResetCause) Ra8Err = null,
    board_clock: ?*const fn () ?*const anyopaque = null,
    clock_rate_for: ?*const fn (?*const anyopaque, FwClockModule, *u32) Ra8Err = null,
};

var active_hooks: PortHooks = .{};

pub fn setHooks(next: PortHooks) void {
    active_hooks = next;
}

pub fn getHooks() PortHooks {
    return active_hooks;
}

pub fn resetHooks() void {
    active_hooks = .{};
}

pub fn defaultPinInterface() *const Ra8PinInterface {
    if (active_hooks.gpio_pin_interface) |f| return f();
    return port_compat.defaultPinInterface();
}

pub fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (active_hooks.log_error) |f| {
        f(tag, message);
        return;
    }
    port_compat.logEmitError(tag, message);
}

pub fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (active_hooks.log_warn) |f| {
        f(tag, message);
        return;
    }
    port_compat.logEmitWarn(tag, message);
}

pub fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (active_hooks.log_info) |f| {
        f(tag, message);
        return;
    }
    port_compat.logEmitInfo(tag, message);
}

pub fn ra8_log_emit_debug(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (active_hooks.log_debug) |f| {
        f(tag, message);
        return;
    }
    port_compat.logEmitDebug(tag, message);
}

pub fn ra8_log_emit_error_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
    if (active_hooks.log_error_val) |f| {
        f(tag, message, value);
        return;
    }
    port_compat.logEmitErrorVal(tag, message, value);
}

pub fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
    if (active_hooks.log_info_val) |f| {
        f(tag, message, value);
        return;
    }
    port_compat.logEmitInfoVal(tag, message, value);
}

pub fn ra8_gpio_attach_irq(
    pin: PortPin,
    irq_num: u8,
    cfg: *const Ra8GpioIrqCfg,
    handler: *const fn (?*anyopaque) void,
    ctx: ?*anyopaque,
) Ra8Err {
    if (active_hooks.gpio_attach_irq) |f| return f(pin, irq_num, cfg, handler, ctx);
    return port_compat.gpioAttachIrq(pin, irq_num, cfg, handler, ctx);
}

pub fn ra8_gpio_detach_irq(pin: PortPin, irq_num: u8) Ra8Err {
    if (active_hooks.gpio_detach_irq) |f| return f(pin, irq_num);
    return port_compat.gpioDetachIrq(pin, irq_num);
}

pub fn ra8_gpio_release(pin: PortPin) Ra8Err {
    if (active_hooks.gpio_release) |f| return f(pin);
    return port_compat.gpioRelease(pin);
}

pub fn ra8_pfs_route_peripheral(pin: PortPin, psel: u8, owner: [*:0]const u8) Ra8Err {
    if (active_hooks.pfs_route_peripheral) |f| return f(pin, psel, owner);
    return port_compat.pfsRoutePeripheral(pin, psel, owner);
}

pub fn ra8_sci_spi_init(channel: u8, cfg: *const Ra8SciSpiCfg) Ra8Err {
    if (active_hooks.sci_spi_init) |f| return f(channel, cfg);
    return port_compat.sciSpiInit(channel, cfg);
}

pub fn ra8_sci_spi_deinit(channel: u8) Ra8Err {
    if (active_hooks.sci_spi_deinit) |f| return f(channel);
    return port_compat.sciSpiDeinit(channel);
}

pub fn ra8_io_spi_bus_bind_sci_spi(bus: *Ra8IoSpiBus, channel: u8) Ra8Err {
    if (active_hooks.io_spi_bus_bind_sci_spi) |f| return f(bus, channel);
    return port_compat.ioSpiBusBindSciSpi(bus, channel);
}

pub fn ra8_io_spi_bus_write_read(
    bus: *const Ra8IoSpiBus,
    tx: ?*const anyopaque,
    rx: ?*anyopaque,
    len: u32,
    width: u8,
) Ra8Err {
    if (active_hooks.io_spi_bus_write_read) |f| return f(bus, tx, rx, len, width);
    return port_compat.ioSpiBusWriteRead(bus, tx, rx, len, width);
}

pub fn ra8_reset_get_cause(out_cause: *ResetCause) Ra8Err {
    if (active_hooks.reset_get_cause) |f| return f(out_cause);
    return port_compat.resetGetCause(out_cause);
}

pub fn ra8_board_clock() ?*const anyopaque {
    if (active_hooks.board_clock) |f| return f();
    return port_compat.boardClock();
}

pub fn fw_clock_rate_for(clk: ?*const anyopaque, module: FwClockModule, out_hz: *u32) Ra8Err {
    if (active_hooks.clock_rate_for) |f| return f(clk, module, out_hz);
    return port_compat.clockRateFor(clk, module, out_hz);
}

pub const ra8_esp_hosted_port_is_ready = @import("ra8_esp_hosted_port.zig").ra8_esp_hosted_port_is_ready;
const irq_kmod_sideband: u8 = 11;
const irq_kmod_cs: u8 = 14;
const irq_map = [_]struct { pin: u16, irq: u8 }{
    .{ .pin = ra8_board_pmod1_irq, .irq = irq_kmod_sideband },
    .{ .pin = ra8_board_pmod1_spi_cs, .irq = irq_kmod_cs },
    .{ .pin = ra8_board_pmod1_reset, .irq = ra8_esp_hosted_irq_none },
    .{ .pin = ra8_board_pmod1_gpio_a, .irq = ra8_esp_hosted_irq_none },
    .{ .pin = ra8_board_pmod1_gpio_b, .irq = ra8_esp_hosted_irq_none },
};

pub fn pinIrqNum(pin: PortPin) u8 {
    for (irq_map) |row| {
        if (row.pin == pin) return row.irq;
    }
    return ra8_esp_hosted_irq_none;
}
pub const ra8_esp_hosted_log_write = @import("ra8_esp_hosted_log.zig").ra8_esp_hosted_log_write;
pub const ra8_esp_hosted_mem_dump = @import("ra8_esp_hosted_log.zig").ra8_esp_hosted_mem_dump;

pub const logWritePlain = @import("ra8_esp_hosted_log.zig").logWritePlain;
pub const gpioPinInterface = @import("ra8_esp_hosted_gpio.zig").gpioPinInterface;
pub const gpioEdgeRegister = @import("ra8_esp_hosted_gpio_edge.zig").gpioEdgeRegister;
pub const gpioEdgeUnregister = @import("ra8_esp_hosted_gpio_edge.zig").gpioEdgeUnregister;
pub const gpioSetEdgePollMs = @import("ra8_esp_hosted_gpio_edge.zig").gpioSetEdgePollMs;
pub const gpioBind = @import("ra8_esp_hosted_gpio.zig").gpioBind;
pub const spiOpen = @import("ra8_esp_hosted_spi.zig").spiOpen;
pub const spiClose = @import("ra8_esp_hosted_spi.zig").spiClose;
pub const spiBind = @import("ra8_esp_hosted_spi.zig").spiBind;
pub const osiBindAll = @import("ra8_esp_hosted_osi.zig").osiBindAll;
pub const osiBindAbsent = @import("ra8_esp_hosted_osi_absent.zig").osiBindAbsent;
pub const rtosInit = @import("ra8_esp_hosted_rtos.zig").rtosInit;
pub const rtosDeinit = @import("ra8_esp_hosted_rtos.zig").rtosDeinit;
pub const rtosBind = @import("ra8_esp_hosted_rtos.zig").rtosBind;
pub const rtosBindPool = @import("ra8_esp_hosted_rtos_pool.zig").rtosBindPool;
pub const rtosBindSync = @import("ra8_esp_hosted_rtos_sync.zig").rtosBindSync;
pub const rtosPoolInit = @import("ra8_esp_hosted_rtos_pool.zig").rtosPoolInit;
pub const rtosPoolDeinit = @import("ra8_esp_hosted_rtos_pool.zig").rtosPoolDeinit;
pub const rtosPoolStats = @import("ra8_esp_hosted_rtos_pool.zig").rtosPoolStats;
pub const rtosSyncInit = @import("ra8_esp_hosted_rtos_sync.zig").rtosSyncInit;
pub const rtosSyncDeinit = @import("ra8_esp_hosted_rtos_sync.zig").rtosSyncDeinit;
const is_thumb = (@import("builtin").cpu.arch == .thumb);
const rtos_no_wait: u32 = 0;
const rtos_wait_forever: u32 = 0xFFFF_FFFF;
pub const rtos_ms_per_tick: u32 = 1;

fn irqSave() u32 {
    if (comptime is_thumb) {
        const primask = asm volatile ("mrs %[out], primask"
            : [out] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return primask;
    }
    return 0;
}

fn irqRestore(primask: u32) void {
    if (comptime is_thumb) {
        if ((primask & 1) == 0) {
            asm volatile ("cpsie i" ::: .{ .memory = true });
        }
    }
}

pub fn rtosSlotTakeOpt(used: []bool) ?usize {
    const saved = irqSave();
    defer irqRestore(saved);
    for (used, 0..) |*slot, i| {
        if (!slot.*) {
            slot.* = true;
            return i;
        }
    }
    return null;
}

pub fn rtosSlotTake(used: []bool) u32 {
    return if (rtosSlotTakeOpt(used)) |i| @intCast(i) else @intCast(used.len);
}

pub fn rtosSlotIndexOpt(
    handle_opt: ?*const anyopaque,
    base: *const anyopaque,
    stride: usize,
    used: []const bool,
) ?usize {
    const handle = handle_opt orelse return null;
    if (stride == 0) return null;
    const target_addr = @intFromPtr(handle);
    const base_addr = @intFromPtr(base);
    for (used, 0..) |is_used, i| {
        const byte_off = @import("std").math.mul(usize, i, stride) catch return null;
        const slot_addr = @import("std").math.add(usize, base_addr, byte_off) catch return null;
        if (slot_addr == target_addr and is_used) return i;
    }
    return null;
}

pub fn rtosSlotIndex(
    handle_opt: ?*const anyopaque,
    base: *const anyopaque,
    stride: usize,
    used: []const bool,
) u32 {
    return if (rtosSlotIndexOpt(handle_opt, base, stride, used)) |i| @intCast(i) else @intCast(used.len);
}

pub fn rtosMsToTicks(timeout_ms: i32) u32 {
    if (timeout_ms < 0) return rtos_wait_forever;
    if (timeout_ms == 0) return rtos_no_wait;
    return @as(u32, @intCast(timeout_ms)) / rtos_ms_per_tick;
}

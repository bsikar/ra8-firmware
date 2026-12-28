//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A compatibility bridge for `ra8_c6proto` (to be deleted in W5C):
//!   - `port`: `@extern` fallbacks for `ra8_log_*`, `ra8_gpio_*`, `ra8_pfs_*`,
//!     `ra8_sci_spi_*`, `ra8_io_spi_*`, `ra8_reset_*`, `ra8_board_clock`,
//!     `fw_clock_rate_for`, and `g_ra8_gpio_pin_interface` until
//!     `build/workspace/ra8_pkgs.zig` wires `fw_core`, `ra8_hal`, `ra8_io`, and
//!     `ra8_board_ek_ra8d2` directly into `ra8_c6proto`.
//!   - `esp_port`: compatibility submodule re-exports preserving the 45
//!     `priv_ra8_esp_hosted_*` names for `tests/support/zig/misc_esp_api.zig`
//!     until W5B retires `tests/support/zig/*_api.zig`.

/// Temporary platform symbol fallback for `esp_hosted_types.zig` (delete in W5C).
pub const port = struct {
    const abi = @import("esp_hosted_types.zig");

    fn sym(comptime Fn: type, comptime name: []const u8) Fn {
        return @extern(Fn, .{ .name = name });
    }

    pub fn defaultPinInterface() *const abi.Ra8PinInterface {
        return @extern(*const abi.Ra8PinInterface, .{ .name = "g_ra8_gpio_pin_interface" });
    }

    pub fn logEmitError(tag: [*:0]const u8, message: [*:0]const u8) void {
        sym(*const fn ([*:0]const u8, [*:0]const u8) callconv(.c) void, "ra8_log_emit_error")(tag, message);
    }

    pub fn logEmitWarn(tag: [*:0]const u8, message: [*:0]const u8) void {
        sym(*const fn ([*:0]const u8, [*:0]const u8) callconv(.c) void, "ra8_log_emit_warn")(tag, message);
    }

    pub fn logEmitInfo(tag: [*:0]const u8, message: [*:0]const u8) void {
        sym(*const fn ([*:0]const u8, [*:0]const u8) callconv(.c) void, "ra8_log_emit_info")(tag, message);
    }

    pub fn logEmitDebug(tag: [*:0]const u8, message: [*:0]const u8) void {
        sym(*const fn ([*:0]const u8, [*:0]const u8) callconv(.c) void, "ra8_log_emit_debug")(tag, message);
    }

    pub fn logEmitErrorVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        sym(*const fn ([*:0]const u8, [*:0]const u8, u32) callconv(.c) void, "ra8_log_emit_error_val")(tag, message, value);
    }

    pub fn logEmitInfoVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        sym(*const fn ([*:0]const u8, [*:0]const u8, u32) callconv(.c) void, "ra8_log_emit_info_val")(tag, message, value);
    }

    pub fn gpioAttachIrq(
        pin: abi.PortPin,
        irq_num: u8,
        cfg: *const abi.Ra8GpioIrqCfg,
        handler: *const fn (?*anyopaque) callconv(.c) void,
        ctx: ?*anyopaque,
    ) abi.Ra8Err {
        const Fn = *const fn (abi.PortPin, u8, *const abi.Ra8GpioIrqCfg, *const fn (?*anyopaque) callconv(.c) void, ?*anyopaque) callconv(.c) abi.Ra8Err;
        return sym(Fn, "ra8_gpio_attach_irq")(pin, irq_num, cfg, handler, ctx);
    }

    pub fn gpioDetachIrq(pin: abi.PortPin, irq_num: u8) abi.Ra8Err {
        return sym(*const fn (abi.PortPin, u8) callconv(.c) abi.Ra8Err, "ra8_gpio_detach_irq")(pin, irq_num);
    }

    pub fn gpioRelease(pin: abi.PortPin) abi.Ra8Err {
        return sym(*const fn (abi.PortPin) callconv(.c) abi.Ra8Err, "ra8_gpio_release")(pin);
    }

    pub fn pfsRoutePeripheral(pin: abi.PortPin, psel: u8, owner: [*:0]const u8) abi.Ra8Err {
        return sym(*const fn (abi.PortPin, u8, [*:0]const u8) callconv(.c) abi.Ra8Err, "ra8_pfs_route_peripheral")(pin, psel, owner);
    }

    pub fn sciSpiInit(channel: u8, cfg: *const abi.Ra8SciSpiCfg) abi.Ra8Err {
        return sym(*const fn (u8, *const abi.Ra8SciSpiCfg) callconv(.c) abi.Ra8Err, "ra8_sci_spi_init")(channel, cfg);
    }

    pub fn sciSpiDeinit(channel: u8) abi.Ra8Err {
        return sym(*const fn (u8) callconv(.c) abi.Ra8Err, "ra8_sci_spi_deinit")(channel);
    }

    pub fn ioSpiBusBindSciSpi(bus: *abi.Ra8IoSpiBus, channel: u8) abi.Ra8Err {
        return sym(*const fn (*abi.Ra8IoSpiBus, u8) callconv(.c) abi.Ra8Err, "ra8_io_spi_bus_bind_sci_spi")(bus, channel);
    }

    pub fn ioSpiBusWriteRead(
        bus: *const abi.Ra8IoSpiBus,
        tx_buf: ?*const anyopaque,
        rx_buf: ?*anyopaque,
        len: u32,
        width: u8,
    ) abi.Ra8Err {
        const Fn = *const fn (*const abi.Ra8IoSpiBus, ?*const anyopaque, ?*anyopaque, u32, u8) callconv(.c) abi.Ra8Err;
        return sym(Fn, "ra8_io_spi_bus_write_read")(bus, tx_buf, rx_buf, len, width);
    }

    pub fn resetGetCause(out_cause: *abi.ResetCause) abi.Ra8Err {
        return sym(*const fn (*abi.ResetCause) callconv(.c) abi.Ra8Err, "ra8_reset_get_cause")(out_cause);
    }

    pub fn boardClock() ?*const anyopaque {
        return sym(*const fn () callconv(.c) ?*const anyopaque, "ra8_board_clock")();
    }

    pub fn clockRateFor(clk: ?*const anyopaque, module: abi.FwClockModule, out_hz: *u32) abi.Ra8Err {
        return sym(*const fn (?*const anyopaque, abi.FwClockModule, *u32) callconv(.c) abi.Ra8Err, "fw_clock_rate_for")(clk, module, out_hz);
    }
};

/// Temporary `priv_ra8_esp_hosted_*` compatibility facades for
/// `tests/support/zig/misc_esp_api.zig` (delete in W5C once W5B retires `*_api.zig`).
pub const esp_port = struct {
    pub const fmt = struct {
        const impl = @import("ra8_esp_hosted_fmt.zig");
        pub const fmtUtoa = impl.fmtUtoa;
        pub const fmtParse = impl.fmtParse;
        pub const fmtVformat = impl.fmtVformat;
        pub const priv_ra8_esp_hosted_fmt_parse = impl.fmtParse;
        pub const priv_ra8_esp_hosted_fmt_utoa = impl.fmtUtoa;
        pub const priv_ra8_esp_hosted_fmt_vformat = impl.fmtVformat;
    };

    pub const log = struct {
        const impl = @import("ra8_esp_hosted_log.zig");
        pub const logAccepts = impl.logAccepts;
        pub const logVwrite = impl.logVwrite;
        pub const ra8_esp_hosted_log_write = impl.ra8_esp_hosted_log_write;
        pub const ra8_esp_hosted_log_hexdump = impl.ra8_esp_hosted_log_hexdump;
        pub const ra8_esp_hosted_log_level_set = impl.ra8_esp_hosted_log_level_set;
        pub const logLevelGet = impl.logLevelGet;
        pub const ra8_esp_hosted_mem_dump = impl.ra8_esp_hosted_mem_dump;
        pub const ra8_esp_hosted_alloc_failed = impl.ra8_esp_hosted_alloc_failed;
        pub const priv_ra8_esp_hosted_log_accepts = impl.logAccepts;
        pub const priv_ra8_esp_hosted_log_level_get = impl.logLevelGet;
        pub const priv_ra8_esp_hosted_log_vwrite = impl.logVwrite;
    };

    pub const osi_absent = struct {
        const impl = @import("ra8_esp_hosted_osi_absent.zig");
        pub const osiBindAbsent = impl.osiBindAbsent;
        pub const priv_ra8_esp_hosted_osi_bind_absent = impl.osiBindAbsent;
    };

    pub const spi = struct {
        const impl = @import("ra8_esp_hosted_spi.zig");
        pub const spiOpen = impl.spiOpen;
        pub const spiClose = impl.spiClose;
        pub const spiIsOpen = impl.spiIsOpen;
        pub const spiSetBus = impl.spiSetBus;
        pub const spiSetPinInterface = impl.spiSetPinInterface;
        pub const spiBind = impl.spiBind;
        pub const priv_ra8_esp_hosted_spi_bind = impl.spiBind;
        pub const priv_ra8_esp_hosted_spi_close = impl.spiClose;
        pub const priv_ra8_esp_hosted_spi_is_open = impl.spiIsOpen;
        pub const priv_ra8_esp_hosted_spi_open = impl.spiOpen;
        pub const priv_ra8_esp_hosted_spi_set_bus = impl.spiSetBus;
        pub const priv_ra8_esp_hosted_spi_set_pin_interface = impl.spiSetPinInterface;
    };

    pub const gpio_edge = struct {
        const impl = @import("ra8_esp_hosted_gpio_edge.zig");
        pub const gpioEdgeSeen = impl.gpioEdgeSeen;
        pub const gpioEdgeCount = impl.gpioEdgeCount;
        pub const gpioSetEdgePollMs = impl.gpioSetEdgePollMs;
        pub const gpioEdgeRegister = impl.gpioEdgeRegister;
        pub const gpioEdgeUnregister = impl.gpioEdgeUnregister;
        pub const gpioEdgePollOnce = impl.gpioEdgePollOnce;
        pub const priv_ra8_esp_hosted_gpio_edge_count = impl.gpioEdgeCount;
        pub const priv_ra8_esp_hosted_gpio_edge_poll_once = impl.gpioEdgePollOnce;
        pub const priv_ra8_esp_hosted_gpio_edge_register = impl.gpioEdgeRegister;
        pub const priv_ra8_esp_hosted_gpio_edge_seen = impl.gpioEdgeSeen;
        pub const priv_ra8_esp_hosted_gpio_edge_unregister = impl.gpioEdgeUnregister;
        pub const priv_ra8_esp_hosted_gpio_set_edge_poll_ms = impl.gpioSetEdgePollMs;
    };

    pub const gpio = struct {
        const impl = @import("ra8_esp_hosted_gpio.zig");
        pub const decodePin = impl.decodePin;
        pub const gpioDecodePin = impl.gpioDecodePin;
        pub const gpioSetPinInterface = impl.gpioSetPinInterface;
        pub const gpioPinInterface = impl.gpioPinInterface;
        pub const gpioBind = impl.gpioBind;
        pub const priv_ra8_esp_hosted_gpio_bind = impl.gpioBind;
        pub const priv_ra8_esp_hosted_gpio_decode_pin = impl.gpioDecodePin;
        pub const priv_ra8_esp_hosted_gpio_pin_interface = impl.gpioPinInterface;
        pub const priv_ra8_esp_hosted_gpio_set_pin_interface = impl.gpioSetPinInterface;
    };

    pub const rtos_pool = struct {
        const impl = @import("ra8_esp_hosted_rtos_pool.zig");
        pub const rtosPoolInit = impl.rtosPoolInit;
        pub const rtosPoolDeinit = impl.rtosPoolDeinit;
        pub const rtosPoolStats = impl.rtosPoolStats;
        pub const rtosAlloc = impl.rtosAlloc;
        pub const rtosRelease = impl.rtosRelease;
        pub const rtosBlockSize = impl.rtosBlockSize;
        pub const rtosQueueWords = impl.rtosQueueWords;
        pub const rtosBindPool = impl.rtosBindPool;
        pub const priv_ra8_esp_hosted_rtos_alloc = impl.rtosAlloc;
        pub const priv_ra8_esp_hosted_rtos_bind_pool = impl.rtosBindPool;
        pub const priv_ra8_esp_hosted_rtos_block_size = impl.rtosBlockSize;
        pub const priv_ra8_esp_hosted_rtos_pool_stats = impl.rtosPoolStats;
        pub const priv_ra8_esp_hosted_rtos_queue_words = impl.rtosQueueWords;
        pub const priv_ra8_esp_hosted_rtos_release = impl.rtosRelease;
    };

    pub const rtos_sync = struct {
        const impl = @import("ra8_esp_hosted_rtos_sync.zig");
        pub const rtosSyncInit = impl.rtosSyncInit;
        pub const rtosSyncDeinit = impl.rtosSyncDeinit;
        pub const rtosBindSync = impl.rtosBindSync;
        pub const priv_ra8_esp_hosted_rtos_bind_sync = impl.rtosBindSync;
    };

    pub const rtos = struct {
        const impl = @import("ra8_esp_hosted_rtos.zig");
        pub const rtosSlotTake = impl.rtosSlotTake;
        pub const rtosSlotIndex = impl.rtosSlotIndex;
        pub const rtosMsToTicks = impl.rtosMsToTicks;
        pub const rtosUsSpinIters = impl.rtosUsSpinIters;
        pub const rtosInit = impl.rtosInit;
        pub const rtosDeinit = impl.rtosDeinit;
        pub const rtosIsReady = impl.rtosIsReady;
        pub const rtosBind = impl.rtosBind;
        pub const priv_ra8_esp_hosted_rtos_bind = impl.rtosBind;
        pub const priv_ra8_esp_hosted_rtos_deinit = impl.rtosDeinit;
        pub const priv_ra8_esp_hosted_rtos_init = impl.rtosInit;
        pub const priv_ra8_esp_hosted_rtos_is_ready = impl.rtosIsReady;
        pub const priv_ra8_esp_hosted_rtos_ms_to_ticks = impl.rtosMsToTicks;
        pub const priv_ra8_esp_hosted_rtos_slot_index = impl.rtosSlotIndex;
        pub const priv_ra8_esp_hosted_rtos_slot_take = impl.rtosSlotTake;
        pub const priv_ra8_esp_hosted_rtos_us_spin_iters = impl.rtosUsSpinIters;
    };

    pub const osi = struct {
        const impl = @import("ra8_esp_hosted_osi.zig");
        pub const ra8_esp_hosted_port_set_event_cb = impl.ra8_esp_hosted_port_set_event_cb;
        pub const osiDispatchEvent = impl.osiDispatchEvent;
        pub const osiIsComplete = impl.osiIsComplete;
        pub const osiBindAll = impl.osiBindAll;
        pub const esp_hosted_get_default_spi_config = impl.esp_hosted_get_default_spi_config;
        pub const priv_ra8_esp_hosted_osi_bind_all = impl.osiBindAll;
        pub const priv_ra8_esp_hosted_osi_dispatch_event = impl.osiDispatchEvent;
        pub const priv_ra8_esp_hosted_osi_is_complete = impl.osiIsComplete;
    };

    pub const port = struct {
        const impl = @import("ra8_esp_hosted_port.zig");
        pub const portCfgCheck = impl.portCfgCheck;
        pub const portPinsCheckValues = impl.portPinsCheckValues;
        pub const portPinsCheck = impl.portPinsCheck;
        pub const portFirstError = impl.portFirstError;
        pub const ra8_esp_hosted_port_init = impl.ra8_esp_hosted_port_init;
        pub const ra8_esp_hosted_port_deinit = impl.ra8_esp_hosted_port_deinit;
        pub const ra8_esp_hosted_port_is_ready = impl.ra8_esp_hosted_port_is_ready;
        pub const ra8_esp_hosted_port_rx_pending = impl.ra8_esp_hosted_port_rx_pending;
        pub const priv_ra8_esp_hosted_port_cfg_check = impl.portCfgCheck;
        pub const priv_ra8_esp_hosted_port_first_error = impl.portFirstError;
        pub const priv_ra8_esp_hosted_port_pins_check = impl.portPinsCheck;
        pub const priv_ra8_esp_hosted_port_pins_check_values = impl.portPinsCheckValues;
    };
};

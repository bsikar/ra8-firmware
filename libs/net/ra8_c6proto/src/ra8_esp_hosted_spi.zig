//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full-duplex SPI transport vtable slots over SCI2 Simple-SPI and `ra8_io_spi_bus`.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");

const spi_tag: [:0]const u8 = "eh_spi";
const cs_setup_us: u32 = 25;

comptime {
    std.debug.assert(abi.k_ra8_esp_hosted_spi_mode == abi.k_ra8_spi_mode_3);
    std.debug.assert(abi.MAX_TRANSPORT_BUFFER_SIZE == 1600);
}

var spi_bus: abi.Ra8IoSpiBus = .{};
var injected_bus: ?*const abi.Ra8IoSpiBus = null;
var pin_if_override: ?*const abi.Ra8PinInterface = null;
var open_channel: u8 = 0;
var is_open: bool = false;

fn activePinIf() *const abi.Ra8PinInterface {
    return pin_if_override orelse &abi.g_ra8_gpio_pin_interface;
}

fn activeBus() ?*const abi.Ra8IoSpiBus {
    if (injected_bus) |bus| return bus;
    return if (is_open) &spi_bus else null;
}

fn routeDataPins() abi.Ra8Err {
    var err = abi.ra8_pfs_route_peripheral(
        abi.k_ra8_board_pmod1_spi_sck,
        abi.k_ra8_psel_sci_async,
        spi_tag,
    );
    if (err != abi.k_ra8_ok) return err;
    err = abi.ra8_pfs_route_peripheral(
        abi.k_ra8_board_pmod1_spi_copi,
        abi.k_ra8_psel_sci_async,
        spi_tag,
    );
    if (err != abi.k_ra8_ok) return err;
    return abi.ra8_pfs_route_peripheral(
        abi.k_ra8_board_pmod1_spi_cipo,
        abi.k_ra8_psel_sci_async,
        spi_tag,
    );
}

fn releasePins() void {
    _ = abi.ra8_gpio_release(abi.k_ra8_board_pmod1_spi_sck);
    _ = abi.ra8_gpio_release(abi.k_ra8_board_pmod1_spi_copi);
    _ = abi.ra8_gpio_release(abi.k_ra8_board_pmod1_spi_cipo);
    const pif = activePinIf();
    if (pif.release) |rel| {
        _ = rel(pif.ctx, abi.k_ra8_esp_hosted_pin_chip_select);
    }
}

pub fn spiOpen(
    sci_channel: u8,
    pclk_hz: u32,
    sck_hz: u32,
) callconv(.c) abi.Ra8Err {
    if (is_open) return abi.k_ra8_err_invalid_state;
    if (pclk_hz == 0 or sck_hz == 0 or sci_channel != abi.k_ra8_board_pmod1_sci_channel) {
        return abi.k_ra8_err_invalid_arg;
    }

    var err = routeDataPins();
    if (err == abi.k_ra8_ok) {
        const pif = activePinIf();
        if (pif.output_init) |init_fn| {
            err = init_fn(pif.ctx, abi.k_ra8_esp_hosted_pin_chip_select, abi.k_ra8_level_high);
        } else {
            err = abi.k_ra8_err_invalid_state;
        }
    }
    if (err != abi.k_ra8_ok) {
        releasePins();
        abi.ra8_log_emit_error_val(spi_tag, "pin setup failed", err);
        return err;
    }

    const cfg: abi.Ra8SciSpiCfg = .{
        .baud_hz = sck_hz,
        .pclk_hz = pclk_hz,
        .mode = abi.k_ra8_esp_hosted_spi_mode,
        .lsb_first = false,
    };
    err = abi.ra8_sci_spi_init(sci_channel, &cfg);
    if (err == abi.k_ra8_ok) {
        err = abi.ra8_io_spi_bus_bind_sci_spi(&spi_bus, sci_channel);
    }
    if (err != abi.k_ra8_ok) {
        _ = abi.ra8_sci_spi_deinit(sci_channel);
        releasePins();
        spi_bus = .{};
        abi.ra8_log_emit_error_val(spi_tag, "sci simple-spi open failed", err);
        return abi.k_ra8_err_spi_error;
    }

    open_channel = sci_channel;
    is_open = true;
    abi.ra8_log_emit_info_val(spi_tag, "bus open on sci channel", sci_channel);
    return abi.k_ra8_ok;
}

pub fn spiClose() callconv(.c) abi.Ra8Err {
    if (!is_open) return abi.k_ra8_err_not_initialized;
    const err = abi.ra8_sci_spi_deinit(open_channel);
    releasePins();
    spi_bus = .{};
    is_open = false;
    return if (err == abi.k_ra8_ok) abi.k_ra8_ok else abi.k_ra8_err_spi_error;
}

pub fn spiIsOpen() callconv(.c) bool {
    return is_open;
}

pub fn spiSetBus(bus: ?*const abi.Ra8IoSpiBus) callconv(.c) void {
    injected_bus = bus;
}

pub fn spiSetPinInterface(iface: ?*const abi.Ra8PinInterface) callconv(.c) void {
    pin_if_override = iface;
}

fn busInit() callconv(.c) ?*anyopaque {
    if (activeBus() == null) {
        abi.ra8_log_emit_warn(spi_tag, "bus init before the port opened the channel");
        return null;
    }
    return &spi_bus;
}

fn busDeinit(bus_handle: ?*anyopaque) callconv(.c) i32 {
    if (bus_handle == null or bus_handle != @as(?*anyopaque, @ptrCast(&spi_bus))) {
        return abi.RET_INVALID;
    }
    return if (spiClose() == abi.k_ra8_ok) abi.RET_OK else abi.RET_FAIL;
}

fn csSetupDelay() void {
    const funcs = abi.g_h.funcs orelse return;
    const usleep_fn = funcs._h_usleep orelse return;
    _ = usleep_fn(cs_setup_us);
}

fn doBusTransfer(transfer_context: ?*anyopaque) callconv(.c) i32 {
    const ctx_ptr = transfer_context orelse return abi.RET_INVALID;
    if (!std.mem.isAligned(@intFromPtr(ctx_ptr), @alignOf(abi.HostedTransportContext))) {
        return abi.RET_INVALID;
    }
    const ctx: *abi.HostedTransportContext = @ptrCast(@alignCast(ctx_ptr));
    if (ctx.tx_buf == null or ctx.rx_buf == null) return abi.RET_INVALID;
    if (ctx.tx_buf_size == 0 or ctx.tx_buf_size > abi.MAX_TRANSPORT_BUFFER_SIZE) {
        return abi.RET_INVALID;
    }
    const bus = activeBus() orelse return abi.RET_FAIL;

    const pif = activePinIf();
    const write_fn = pif.write orelse return abi.RET_FAIL;
    if (write_fn(pif.ctx, abi.k_ra8_esp_hosted_pin_chip_select, abi.k_ra8_level_low) != abi.k_ra8_ok) {
        return abi.RET_FAIL;
    }
    csSetupDelay();
    const err = abi.ra8_io_spi_bus_write_read(bus, ctx.tx_buf, ctx.rx_buf, ctx.tx_buf_size, abi.k_ra8_spi_width_8);
    const cs_err = write_fn(pif.ctx, abi.k_ra8_esp_hosted_pin_chip_select, abi.k_ra8_level_high);
    if (err != abi.k_ra8_ok) {
        abi.ra8_log_emit_error_val(spi_tag, "frame transfer failed", err);
        return abi.RET_FAIL;
    }
    return if (cs_err == abi.k_ra8_ok) abi.RET_OK else abi.RET_FAIL;
}

pub fn spiBind(out_opt: ?*abi.HostedOsiFuncs) callconv(.c) abi.Ra8Err {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(spi_tag, "vtable must not be nullptr");
        return abi.k_ra8_err_null_ptr;
    };
    out._h_bus_init = busInit;
    out._h_bus_deinit = busDeinit;
    out._h_do_bus_transfer = doBusTransfer;
    return if (out._h_do_bus_transfer != null) abi.k_ra8_ok else abi.k_ra8_err_invalid_state;
}

// Compatibility aliases for untouched `tests/support/zig/misc_esp_api.zig`:
pub const priv_ra8_esp_hosted_spi_bind = spiBind;
pub const priv_ra8_esp_hosted_spi_close = spiClose;
pub const priv_ra8_esp_hosted_spi_is_open = spiIsOpen;
pub const priv_ra8_esp_hosted_spi_open = spiOpen;
pub const priv_ra8_esp_hosted_spi_set_bus = spiSetBus;
pub const priv_ra8_esp_hosted_spi_set_pin_interface = spiSetPinInterface;

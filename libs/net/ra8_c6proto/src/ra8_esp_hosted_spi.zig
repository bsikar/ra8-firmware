//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full-duplex SPI transport vtable slots over SCI2 Simple-SPI and `ra8_io_spi_bus`.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");

const spi_tag: [:0]const u8 = "eh_spi";
const cs_setup_us: u32 = 25;

comptime {
    std.debug.assert(abi.ra8_esp_hosted_spi_mode == abi.ra8_spi_mode_3);
    std.debug.assert(abi.MAX_TRANSPORT_BUFFER_SIZE == 1600);
}

var spi_bus: abi.Ra8IoSpiBus = .{};
var injected_bus: ?*const abi.Ra8IoSpiBus = null;
var pin_if_override: ?*const abi.Ra8PinInterface = null;
var open_channel: u8 = 0;
var is_open: bool = false;

fn activePinIf() *const abi.Ra8PinInterface {
    return pin_if_override orelse abi.defaultPinInterface();
}

fn activeBus() ?*const abi.Ra8IoSpiBus {
    if (injected_bus) |bus| return bus;
    return if (is_open) &spi_bus else null;
}

fn routeDataPins() abi.Ra8Err {
    var err = abi.ra8_pfs_route_peripheral(
        abi.ra8_board_pmod1_spi_sck,
        abi.ra8_psel_sci_async,
        spi_tag,
    );
    if (err != abi.ok) return err;
    err = abi.ra8_pfs_route_peripheral(
        abi.ra8_board_pmod1_spi_copi,
        abi.ra8_psel_sci_async,
        spi_tag,
    );
    if (err != abi.ok) return err;
    return abi.ra8_pfs_route_peripheral(
        abi.ra8_board_pmod1_spi_cipo,
        abi.ra8_psel_sci_async,
        spi_tag,
    );
}

fn releasePins() void {
    _ = abi.ra8_gpio_release(abi.ra8_board_pmod1_spi_sck);
    _ = abi.ra8_gpio_release(abi.ra8_board_pmod1_spi_copi);
    _ = abi.ra8_gpio_release(abi.ra8_board_pmod1_spi_cipo);
    const pif = activePinIf();
    if (pif.release) |rel| {
        _ = rel(pif.ctx, abi.ra8_esp_hosted_pin_chip_select);
    }
}

pub fn spiOpen(
    sci_channel: u8,
    pclk_hz: u32,
    sck_hz: u32,
) abi.Ra8Err {
    if (is_open) return abi.invalid_state;
    if (pclk_hz == 0 or sck_hz == 0 or sci_channel != abi.ra8_board_pmod1_sci_channel) {
        return abi.invalid_arg;
    }

    var err = routeDataPins();
    if (err == abi.ok) {
        const pif = activePinIf();
        if (pif.output_init) |init_fn| {
            err = init_fn(pif.ctx, abi.ra8_esp_hosted_pin_chip_select, abi.ra8_level_high);
        } else {
            err = abi.invalid_state;
        }
    }
    if (err != abi.ok) {
        releasePins();
        abi.ra8_log_emit_error_val(spi_tag, "pin setup failed", err);
        return err;
    }

    const cfg: abi.Ra8SciSpiCfg = .{
        .baud_hz = sck_hz,
        .pclk_hz = pclk_hz,
        .mode = abi.ra8_esp_hosted_spi_mode,
        .lsb_first = false,
    };
    err = abi.ra8_sci_spi_init(sci_channel, &cfg);
    if (err == abi.ok) {
        err = abi.ra8_io_spi_bus_bind_sci_spi(&spi_bus, sci_channel);
    }
    if (err != abi.ok) {
        _ = abi.ra8_sci_spi_deinit(sci_channel);
        releasePins();
        spi_bus = .{};
        abi.ra8_log_emit_error_val(spi_tag, "sci simple-spi open failed", err);
        return abi.spi_error;
    }

    open_channel = sci_channel;
    is_open = true;
    abi.ra8_log_emit_info_val(spi_tag, "bus open on sci channel", sci_channel);
    return abi.ok;
}

pub fn spiClose() abi.Ra8Err {
    if (!is_open) return abi.not_initialized;
    const err = abi.ra8_sci_spi_deinit(open_channel);
    releasePins();
    spi_bus = .{};
    is_open = false;
    return if (err == abi.ok) abi.ok else abi.spi_error;
}

pub fn spiIsOpen() bool {
    return is_open;
}

pub fn spiSetBus(bus: ?*const abi.Ra8IoSpiBus) void {
    injected_bus = bus;
}

pub fn spiSetPinInterface(iface: ?*const abi.Ra8PinInterface) void {
    pin_if_override = iface;
}

fn busInit() ?*anyopaque {
    if (activeBus() == null) {
        abi.ra8_log_emit_warn(spi_tag, "bus init before the port opened the channel");
        return null;
    }
    return &spi_bus;
}

fn busDeinitImpl(bus_handle: ?*anyopaque) abi.OsiError!void {
    if (bus_handle == null or bus_handle != @as(?*anyopaque, @ptrCast(&spi_bus))) {
        return error.InvalidArg;
    }
    try abi.osiFromRa8Err(spiClose());
}

fn busDeinit(bus_handle: ?*anyopaque) i32 {
    return abi.osiResult(busDeinitImpl(bus_handle));
}

fn csSetupDelay() void {
    const funcs = abi.g_h.funcs orelse return;
    const usleep_fn = funcs._h_usleep orelse return;
    _ = usleep_fn(cs_setup_us);
}

fn doBusTransferImpl(transfer_context: ?*anyopaque) abi.OsiError!void {
    const ctx_ptr = transfer_context orelse return error.InvalidArg;
    if (!std.mem.isAligned(@intFromPtr(ctx_ptr), @alignOf(abi.HostedTransportContext))) {
        return error.InvalidArg;
    }
    const ctx: *abi.HostedTransportContext = @ptrCast(@alignCast(ctx_ptr));
    if (ctx.tx_buf == null or ctx.rx_buf == null) return error.InvalidArg;
    if (ctx.tx_buf_size == 0 or ctx.tx_buf_size > abi.MAX_TRANSPORT_BUFFER_SIZE) {
        return error.InvalidArg;
    }
    const bus = activeBus() orelse return error.Failed;

    const pif = activePinIf();
    const write_fn = pif.write orelse return error.Failed;
    try abi.osiFromRa8Err(write_fn(pif.ctx, abi.ra8_esp_hosted_pin_chip_select, abi.ra8_level_low));
    csSetupDelay();
    const err = abi.ra8_io_spi_bus_write_read(bus, ctx.tx_buf, ctx.rx_buf, ctx.tx_buf_size, abi.ra8_spi_width_8);
    const cs_err = write_fn(pif.ctx, abi.ra8_esp_hosted_pin_chip_select, abi.ra8_level_high);
    if (err != abi.ok) {
        abi.ra8_log_emit_error_val(spi_tag, "frame transfer failed", err);
        return error.Failed;
    }
    try abi.osiFromRa8Err(cs_err);
}

fn doBusTransfer(transfer_context: ?*anyopaque) i32 {
    return abi.osiResult(doBusTransferImpl(transfer_context));
}

pub fn spiBind(out_opt: ?*abi.HostedOsiFuncs) abi.Ra8Err {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(spi_tag, "vtable must not be nullptr");
        return abi.null_ptr;
    };
    out._h_bus_init = busInit;
    out._h_bus_deinit = busDeinit;
    out._h_do_bus_transfer = doBusTransfer;
    return if (out._h_do_bus_transfer != null) abi.ok else abi.invalid_state;
}

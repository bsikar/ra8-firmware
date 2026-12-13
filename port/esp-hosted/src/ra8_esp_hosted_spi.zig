//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full-duplex SPI bus lifecycle and frame-transfer vtable slots for esp-hosted.

const std = @import("std");
const c = @import("c");

const spi_tag: [*:0]const u8 = "eh_spi";
const cs_setup_us: c_uint = 25;

comptime {
    std.debug.assert(@as(u8, @intCast(c.k_ra8_esp_hosted_spi_mode)) == @as(u8, @intCast(c.k_ra8_spi_mode_3)));
    std.debug.assert(@as(u32, c.MAX_TRANSPORT_BUFFER_SIZE) == @as(u32, c.MAX_SPI_BUFFER_SIZE));
}

extern const g_ra8_gpio_pin_interface: c.ra8_pin_interface_t;

var spi_bus: c.ra8_io_spi_bus_t = std.mem.zeroes(c.ra8_io_spi_bus_t);
var injected_bus: ?*const c.ra8_io_spi_bus_t = null;
var pin_if_override: ?*const c.ra8_pin_interface_t = null;
var open_channel: u8 = 0;
var is_open: bool = false;

fn activePinIf() *const c.ra8_pin_interface_t {
    return pin_if_override orelse &g_ra8_gpio_pin_interface;
}

fn activeBus() ?*const c.ra8_io_spi_bus_t {
    if (injected_bus) |bus| return bus;
    return if (spi_bus.iface != null) &spi_bus else null;
}

fn routeDataPins() c.ra8_err_t {
    var err = c.ra8_pfs_route_peripheral(
        @intCast(c.k_ra8_board_pmod1_spi_sck),
        c.k_ra8_psel_sci_async,
        "esp_hosted.sck",
    );
    if (err != c.k_ra8_ok) return err;
    err = c.ra8_pfs_route_peripheral(
        @intCast(c.k_ra8_board_pmod1_spi_copi),
        c.k_ra8_psel_sci_async,
        "esp_hosted.copi",
    );
    if (err != c.k_ra8_ok) return err;
    return c.ra8_pfs_route_peripheral(
        @intCast(c.k_ra8_board_pmod1_spi_cipo),
        c.k_ra8_psel_sci_async,
        "esp_hosted.cipo",
    );
}

fn releasePins() void {
    _ = c.ra8_gpio_release(@intCast(c.k_ra8_board_pmod1_spi_sck));
    _ = c.ra8_gpio_release(@intCast(c.k_ra8_board_pmod1_spi_copi));
    _ = c.ra8_gpio_release(@intCast(c.k_ra8_board_pmod1_spi_cipo));
    const pif = activePinIf();
    if (pif.release) |rel| {
        _ = rel(pif.ctx, @intCast(c.k_ra8_esp_hosted_pin_chip_select));
    }
}

pub export fn priv_ra8_esp_hosted_spi_open(
    sci_channel: u8,
    pclk_hz: u32,
    sck_hz: u32,
) callconv(.c) c.ra8_err_t {
    if (is_open) return c.k_ra8_err_invalid_state;
    if (pclk_hz == 0 or sck_hz == 0 or sci_channel != @as(u8, @intCast(c.k_ra8_board_pmod1_sci_channel))) {
        return c.k_ra8_err_invalid_arg;
    }

    var err = routeDataPins();
    if (err == c.k_ra8_ok) {
        const pif = activePinIf();
        if (pif.output_init) |init_fn| {
            err = init_fn(pif.ctx, @intCast(c.k_ra8_esp_hosted_pin_chip_select), c.k_ra8_level_high);
        } else {
            err = c.k_ra8_err_invalid_state;
        }
    }
    if (err != c.k_ra8_ok) {
        releasePins();
        c.ra8_log_emit_error_val(spi_tag, "pin setup failed", @as(u32, err));
        return err;
    }

    const cfg: c.ra8_sci_spi_cfg_t = .{
        .baud_hz = sck_hz,
        .pclk_hz = pclk_hz,
        .mode = @intCast(c.k_ra8_esp_hosted_spi_mode),
        .lsb_first = false,
    };
    err = c.ra8_sci_spi_init(sci_channel, &cfg);
    if (err == c.k_ra8_ok) {
        err = c.ra8_io_spi_bus_bind_sci_spi(&spi_bus, sci_channel);
    }
    if (err != c.k_ra8_ok) {
        _ = c.ra8_sci_spi_deinit(sci_channel);
        releasePins();
        spi_bus = std.mem.zeroes(c.ra8_io_spi_bus_t);
        c.ra8_log_emit_error_val(spi_tag, "sci simple-spi open failed", @intCast(err));
        return c.k_ra8_err_spi_error;
    }

    open_channel = sci_channel;
    is_open = true;
    c.ra8_log_emit_info_val(spi_tag, "bus open on sci channel", sci_channel);
    return c.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_spi_close() callconv(.c) c.ra8_err_t {
    if (!is_open) return c.k_ra8_err_not_initialized;
    const err = c.ra8_sci_spi_deinit(open_channel);
    releasePins();
    spi_bus = std.mem.zeroes(c.ra8_io_spi_bus_t);
    is_open = false;
    return if (err == c.k_ra8_ok) c.k_ra8_ok else c.k_ra8_err_spi_error;
}

pub export fn priv_ra8_esp_hosted_spi_is_open() callconv(.c) bool {
    return is_open;
}

pub export fn priv_ra8_esp_hosted_spi_set_bus(bus: ?*const c.ra8_io_spi_bus_t) callconv(.c) void {
    injected_bus = bus;
}

pub export fn priv_ra8_esp_hosted_spi_set_pin_interface(iface: ?*const c.ra8_pin_interface_t) callconv(.c) void {
    pin_if_override = iface;
}

fn busInit() callconv(.c) ?*anyopaque {
    if (activeBus() == null) {
        c.ra8_log_emit_warn(spi_tag, "bus init before the port opened the channel");
        return null;
    }
    return &spi_bus;
}

fn busDeinit(bus_handle: ?*anyopaque) callconv(.c) c_int {
    if (bus_handle == null or bus_handle != @as(?*anyopaque, @ptrCast(&spi_bus))) {
        return @intCast(c.RET_INVALID);
    }
    return if (priv_ra8_esp_hosted_spi_close() == c.k_ra8_ok) @intCast(c.RET_OK) else @intCast(c.RET_FAIL);
}

fn csSetupDelay() void {
    const funcs = c.g_h.funcs orelse return;
    const usleep_fn = funcs[0]._h_usleep orelse return;
    _ = usleep_fn(cs_setup_us);
}

fn doBusTransfer(transfer_context: ?*anyopaque) callconv(.c) c_int {
    const ctx_ptr = transfer_context orelse return @intCast(c.RET_INVALID);
    const ctx: *c.struct_hosted_transport_context_t = @ptrCast(@alignCast(ctx_ptr));
    if (ctx.tx_buf == null or ctx.rx_buf == null) return @intCast(c.RET_INVALID);
    if (ctx.tx_buf_size == 0 or ctx.tx_buf_size > @as(u32, @intCast(c.MAX_TRANSPORT_BUFFER_SIZE))) {
        return @intCast(c.RET_INVALID);
    }
    const bus = activeBus() orelse return @intCast(c.RET_FAIL);

    const pif = activePinIf();
    const write_fn = pif.write orelse return @intCast(c.RET_FAIL);
    const cs: c.ra8_port_pin_t = @intCast(c.k_ra8_esp_hosted_pin_chip_select);
    if (write_fn(pif.ctx, cs, c.k_ra8_level_low) != c.k_ra8_ok) {
        return @intCast(c.RET_FAIL);
    }
    csSetupDelay();
    const err = c.ra8_io_spi_bus_write_read(bus, ctx.tx_buf, ctx.rx_buf, ctx.tx_buf_size, c.k_ra8_spi_width_8);
    const cs_err = write_fn(pif.ctx, cs, c.k_ra8_level_high);
    if (err != c.k_ra8_ok) {
        c.ra8_log_emit_error_val(spi_tag, "frame transfer failed", @as(u32, err));
        return @intCast(c.RET_FAIL);
    }
    return if (cs_err == c.k_ra8_ok) @intCast(c.RET_OK) else @intCast(c.RET_FAIL);
}

pub export fn priv_ra8_esp_hosted_spi_bind(out_opt: ?*c.hosted_osi_funcs_t) callconv(.c) c.ra8_err_t {
    const out = out_opt orelse {
        c.ra8_log_emit_error(spi_tag, "vtable must not be nullptr");
        return c.k_ra8_err_null_ptr;
    };
    out._h_bus_init = busInit;
    out._h_bus_deinit = busDeinit;
    out._h_do_bus_transfer = doBusTransfer;
    return if (out._h_do_bus_transfer != null) c.k_ra8_ok else c.k_ra8_err_invalid_state;
}

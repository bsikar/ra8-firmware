//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_c6link` transport binding onto the esp-hosted `g_h.funcs` vtable.

const abi = @import("esp_hosted_types");

var c6link_tx: [abi.k_ra8_c6link_frame_bytes]u8 align(abi.k_ra8_c6link_dma_align) =
    @splat(0);

fn c6linkTransfer(
    ctx: ?*anyopaque,
    tx_opt: ?[*]const u8,
    rx_opt: ?[*]u8,
    len: u16,
) callconv(.c) abi.ra8_err_t {
    _ = ctx;
    if (!abi.ra8_esp_hosted_port_is_ready()) return abi.k_ra8_err_not_initialized;
    if (len > @as(u16, @intCast(abi.k_ra8_c6link_frame_bytes))) return abi.k_ra8_err_invalid_size;
    const tx = tx_opt orelse return abi.k_ra8_err_null_ptr;
    const rx = rx_opt orelse return abi.k_ra8_err_null_ptr;
    const funcs = abi.g_h.funcs orelse return abi.k_ra8_err_not_initialized;
    const xfer_fn = funcs._h_do_bus_transfer orelse return abi.k_ra8_err_not_initialized;

    @memcpy(c6link_tx[0..len], tx[0..len]);

    var xfer = abi.HostedTransportContext{
        .tx_buf = &c6link_tx,
        .tx_buf_size = len,
        .rx_buf = rx,
    };

    const moved: i32 = @intCast(xfer_fn(&xfer));
    return if (moved == abi.RET_OK) abi.k_ra8_ok else abi.k_ra8_err_spi_error;
}

fn c6linkHandshake(ctx: ?*anyopaque) callconv(.c) bool {
    _ = ctx;
    if (!abi.ra8_esp_hosted_port_is_ready()) return false;
    const funcs = abi.g_h.funcs orelse return false;
    const read_gpio = funcs._h_read_gpio orelse return false;
    const hs_pin = abi.k_ra8_esp_hosted_pin_handshake;
    const hs_port: ?*anyopaque = @ptrFromInt((hs_pin >> 8) & 0xFF);
    const level: i32 = @intCast(read_gpio(hs_port, hs_pin & 0xFF));
    return level == abi.H_HS_VAL_ACTIVE;
}

fn c6linkDelay(ctx: ?*anyopaque, ms: u16) callconv(.c) void {
    _ = ctx;
    if (!abi.ra8_esp_hosted_port_is_ready()) return;
    const funcs = abi.g_h.funcs orelse return;
    const msleep = funcs._h_msleep orelse return;
    _ = msleep(ms);
}

pub export fn ra8_esp_hosted_c6link_bind(out_opt: ?*abi.FwC6linkTransport) callconv(.c) abi.ra8_err_t {
    const out = out_opt orelse return abi.k_ra8_err_null_ptr;
    out.* = .{};
    if (!abi.ra8_esp_hosted_port_is_ready()) return abi.k_ra8_err_not_initialized;

    out.transfer = c6linkTransfer;
    out.handshake_active = c6linkHandshake;
    out.delay_ms = c6linkDelay;
    out.ctx = null;
    return abi.k_ra8_ok;
}

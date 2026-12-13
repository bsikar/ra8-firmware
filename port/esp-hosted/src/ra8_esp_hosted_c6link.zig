//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_c6link` transport binding onto the esp-hosted `g_h.funcs` vtable.

const std = @import("std");
const c = @import("c");

var c6link_tx: [c.k_ra8_c6link_frame_bytes]u8 align(c.k_ra8_c6link_dma_align) =
    @splat(0);

fn c6linkTransfer(
    ctx: ?*anyopaque,
    tx_opt: ?[*]const u8,
    rx_opt: ?[*]u8,
    len: u16,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (!c.ra8_esp_hosted_port_is_ready()) return c.k_ra8_err_not_initialized;
    if (len > @as(u16, @intCast(c.k_ra8_c6link_frame_bytes))) return c.k_ra8_err_invalid_size;
    const tx = tx_opt orelse return c.k_ra8_err_null_ptr;
    const rx = rx_opt orelse return c.k_ra8_err_null_ptr;
    const funcs = c.g_h.funcs orelse return c.k_ra8_err_not_initialized;
    const xfer_fn = funcs[0]._h_do_bus_transfer orelse return c.k_ra8_err_not_initialized;

    @memcpy(c6link_tx[0..len], tx[0..len]);

    var xfer = std.mem.zeroes(c.struct_hosted_transport_context_t);
    xfer.tx_buf = &c6link_tx;
    xfer.tx_buf_size = len;
    xfer.rx_buf = rx;

    const moved: i32 = @intCast(xfer_fn(&xfer));
    return if (moved == @as(i32, @intCast(c.RET_OK))) c.k_ra8_ok else c.k_ra8_err_spi_error;
}

fn c6linkHandshake(ctx: ?*anyopaque) callconv(.c) bool {
    _ = ctx;
    if (!c.ra8_esp_hosted_port_is_ready()) return false;
    const funcs = c.g_h.funcs orelse return false;
    const read_gpio = funcs[0]._h_read_gpio orelse return false;
    const hs_pin: u16 = @intCast(c.k_ra8_esp_hosted_pin_handshake);
    const hs_port: ?*anyopaque = @ptrFromInt((hs_pin >> 8) & 0xFF);
    const level: i32 = @intCast(read_gpio(hs_port, hs_pin & 0xFF));
    return level == @as(i32, @intCast(c.H_HS_VAL_ACTIVE));
}

fn c6linkDelay(ctx: ?*anyopaque, ms: u16) callconv(.c) void {
    _ = ctx;
    if (!c.ra8_esp_hosted_port_is_ready()) return;
    const funcs = c.g_h.funcs orelse return;
    const msleep = funcs[0]._h_msleep orelse return;
    _ = msleep(ms);
}

pub export fn ra8_esp_hosted_c6link_bind(out_opt: ?*c.ra8_c6link_transport_t) callconv(.c) c.ra8_err_t {
    const out = out_opt orelse return c.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(c.ra8_c6link_transport_t);
    if (!c.ra8_esp_hosted_port_is_ready()) return c.k_ra8_err_not_initialized;

    out.transfer = c6linkTransfer;
    out.handshake_active = c6linkHandshake;
    out.delay_ms = c6linkDelay;
    out.ctx = null;
    return c.k_ra8_ok;
}

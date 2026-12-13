//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ownership of `g_hosted_osi_funcs` and `g_h`, non-slice vtable slots, and SPI config.

const std = @import("std");
const c = @import("c");
const va = @import("va_compat.zig");

const osi_tag: [*:0]const u8 = "C6OSI";
const esp_hosted_tag: [*:0]const u8 = "H_osi";
const event_base_wifi: [*:0]const u8 = "WIFI_EVENT";
const queue_depth: u16 = @intCast(c.H_TRANSPORT_QUEUE_SIZE);
extern fn priv_ra8_esp_hosted_log_vwrite(level: c_int, tag: ?[*:0]const u8, fmt: ?[*:0]const u8, ap: va.CValistParam) callconv(.c) void;
const spi_mode_val: u8 = 3;

var event_cb: c.ra8_esp_hosted_event_cb_t = null;
var event_ctx: ?*anyopaque = null;

pub export var g_hosted_osi_funcs: c.hosted_osi_funcs_t = std.mem.zeroes(c.hosted_osi_funcs_t);
pub export var g_h: c.struct_hosted_config_t = .{ .funcs = &g_hosted_osi_funcs };

comptime {
    std.debug.assert(@sizeOf(c.hosted_osi_funcs_t) % @sizeOf(*const fn () callconv(.c) void) == 0);
}

pub export fn ra8_esp_hosted_port_set_event_cb(
    cb: c.ra8_esp_hosted_event_cb_t,
    ctx: ?*anyopaque,
) callconv(.c) c.ra8_err_t {
    if (cb == null and ctx != null) return c.k_ra8_err_invalid_arg;
    event_cb = cb;
    event_ctx = ctx;
    return c.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_osi_dispatch_event(
    base_opt: ?[*:0]const u8,
    event_id: i32,
    data: ?*const anyopaque,
    data_len: usize,
) callconv(.c) c_int {
    const cb = event_cb orelse return @intCast(c.RET_FAIL);
    if (data == null and data_len != 0) return @intCast(c.RET_INVALID);
    cb(event_ctx, base_opt orelse "", event_id, data, data_len);
    return @intCast(c.RET_OK);
}

fn eventPost(
    event_base: c.esp_event_base_t,
    event_id: i32,
    event_data: ?*anyopaque,
    event_data_size: usize,
    ticks_to_wait: u32,
) callconv(.c) c_int {
    _ = ticks_to_wait;
    return priv_ra8_esp_hosted_osi_dispatch_event(event_base, event_id, event_data, event_data_size);
}

fn eventWifiPost(
    event_id: i32,
    event_data: ?*anyopaque,
    event_data_size: usize,
    ticks_to_wait: u32,
) callconv(.c) c_int {
    _ = ticks_to_wait;
    return priv_ra8_esp_hosted_osi_dispatch_event(event_base_wifi, event_id, event_data, event_data_size);
}

fn hPrintf(level: c_int, tag: ?[*:0]const u8, format: ?[*:0]const u8, ...) callconv(.c) void {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    priv_ra8_esp_hosted_log_vwrite(level, tag, format, va.fromLocal(&ap));
}

fn hInitHook() callconv(.c) void {
    if (!c.ra8_esp_hosted_port_is_ready()) {
        c.ra8_esp_hosted_log_write(
            @intCast(c.ESP_LOG_ERROR),
            esp_hosted_tag,
            "core started before ra8_esp_hosted_port_init",
        );
        return;
    }
    c.ra8_esp_hosted_mem_dump("hosted_init_hook");
}

fn hRestartHost() callconv(.c) c_int {
    c.ra8_esp_hosted_log_write(
        @intCast(c.ESP_LOG_ERROR),
        esp_hosted_tag,
        "core asked for a host restart; declined by policy",
    );
    return @intCast(c.RET_FAIL);
}

fn hConfigHostPowerSave(
    power_save_type: u32,
    gpio_port: ?*anyopaque,
    gpio_num: u32,
    level: c_int,
) callconv(.c) c_int {
    _ = gpio_port;
    c.ra8_esp_hosted_log_write(
        @intCast(c.ESP_LOG_WARN),
        esp_hosted_tag,
        "host power save %u not enabled (pin %u level %d)",
        @as(c_uint, power_save_type),
        @as(c_uint, gpio_num),
        level,
    );
    return @intCast(c.RET_FAIL);
}

fn hStartHostPowerSave(power_save_type: u32) callconv(.c) c_int {
    c.ra8_esp_hosted_log_write(
        @intCast(c.ESP_LOG_WARN),
        esp_hosted_tag,
        "host power save %u not enabled",
        @as(c_uint, power_save_type),
    );
    return @intCast(c.RET_FAIL);
}

pub export fn priv_ra8_esp_hosted_osi_is_complete(table_opt: ?*const c.hosted_osi_funcs_t) callconv(.c) bool {
    const table = table_opt orelse return false;
    inline for (@typeInfo(c.hosted_osi_funcs_t).@"struct".field_names) |fname| {
        if (@field(table.*, fname) == null) return false;
    }
    return true;
}

pub export fn priv_ra8_esp_hosted_osi_bind_all(out_opt: ?*c.hosted_osi_funcs_t) callconv(.c) c.ra8_err_t {
    const out = out_opt orelse {
        c.ra8_log_emit_error(osi_tag, "vtable");
        return c.k_ra8_err_null_ptr;
    };
    out.* = std.mem.zeroes(c.hosted_osi_funcs_t);

    var err = c.priv_ra8_esp_hosted_rtos_bind(out);
    if (err == c.k_ra8_ok) err = c.priv_ra8_esp_hosted_rtos_bind_pool(out);
    if (err == c.k_ra8_ok) err = c.priv_ra8_esp_hosted_rtos_bind_sync(out);
    if (err == c.k_ra8_ok) err = c.priv_ra8_esp_hosted_gpio_bind(out);
    if (err == c.k_ra8_ok) err = c.priv_ra8_esp_hosted_spi_bind(out);
    if (err != c.k_ra8_ok) return err;

    c.priv_ra8_esp_hosted_osi_bind_absent(out);

    out._h_event_post = eventPost;
    out._h_event_wifi_post = eventWifiPost;
    out._h_printf = hPrintf;
    out._h_hosted_init_hook = hInitHook;
    out._h_restart_host = hRestartHost;
    out._h_config_host_power_save_hal_impl = hConfigHostPowerSave;
    out._h_start_host_power_save_hal_impl = hStartHostPowerSave;

    if (!priv_ra8_esp_hosted_osi_is_complete(out)) return c.k_ra8_err_invalid_state;
    return c.k_ra8_ok;
}

fn gpioPinFromCode(pin_code: u16) c.gpio_pin_t {
    if (pin_code == @as(u16, @intCast(c.k_ra8_pin_none))) {
        return .{ .port = @ptrFromInt(0xFF), .pin = -1 };
    }
    return .{
        .port = @ptrFromInt((pin_code >> 8) & 0xFF),
        .pin = @intCast(pin_code & 0xFF),
    };
}

pub export fn esp_hosted_get_default_spi_config() callconv(.c) c.struct_esp_hosted_spi_config {
    var cfg = std.mem.zeroes(c.struct_esp_hosted_spi_config);
    cfg.pin_mosi = gpioPinFromCode(@intCast(c.k_ra8_esp_hosted_pin_copi));
    cfg.pin_miso = gpioPinFromCode(@intCast(c.k_ra8_esp_hosted_pin_cipo));
    cfg.pin_sclk = gpioPinFromCode(@intCast(c.k_ra8_esp_hosted_pin_sck));
    cfg.pin_cs = gpioPinFromCode(@intCast(c.k_ra8_esp_hosted_pin_chip_select));
    cfg.pin_handshake = gpioPinFromCode(@intCast(c.k_ra8_esp_hosted_pin_handshake));
    cfg.pin_data_ready = gpioPinFromCode(@intCast(c.k_ra8_esp_hosted_pin_data_ready));
    cfg.pin_reset = gpioPinFromCode(@intCast(c.k_ra8_esp_hosted_pin_reset));

    cfg.tx_queue_size = queue_depth;
    cfg.rx_queue_size = queue_depth;
    cfg.mode = spi_mode_val;
    cfg.clk_mhz = @intCast(c.H_SPI_FD_CLK_MHZ);
    return cfg;
}

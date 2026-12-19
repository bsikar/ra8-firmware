//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ownership of `g_hosted_osi_funcs` and `g_h`, non-slice vtable slots, and SPI config.

const std = @import("std");
const abi = @import("esp_hosted_types");

const osi_tag: [*:0]const u8 = "C6OSI";
const esp_hosted_tag: [*:0]const u8 = "H_osi";
const event_base_wifi: [*:0]const u8 = "WIFI_EVENT";
const queue_depth: u16 = abi.H_TRANSPORT_QUEUE_SIZE;
const spi_mode_val: u8 = 3;

var event_cb: abi.Ra8EspHostedEventCb = null;
var event_ctx: ?*anyopaque = null;

pub export var g_hosted_osi_funcs: abi.HostedOsiFuncs = .{};
pub export var g_h: abi.HostedConfig = .{ .funcs = &g_hosted_osi_funcs };

comptime {
    std.debug.assert(@sizeOf(abi.HostedOsiFuncs) % @sizeOf(*const fn () callconv(.c) void) == 0);
}

pub export fn ra8_esp_hosted_port_set_event_cb(
    cb: abi.Ra8EspHostedEventCb,
    ctx: ?*anyopaque,
) callconv(.c) abi.ra8_err_t {
    if (cb == null and ctx != null) return abi.k_ra8_err_invalid_arg;
    event_cb = cb;
    event_ctx = ctx;
    return abi.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_osi_dispatch_event(
    base_opt: ?[*:0]const u8,
    event_id: i32,
    data: ?*const anyopaque,
    data_len: usize,
) callconv(.c) c_int {
    const cb = event_cb orelse return abi.RET_FAIL;
    if (data == null and data_len != 0) return abi.RET_INVALID;
    cb(event_ctx, base_opt orelse "", event_id, data, data_len);
    return abi.RET_OK;
}

fn eventPost(
    event_base: abi.esp_event_base_t,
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
    abi.priv_ra8_esp_hosted_log_vwrite(level, tag, format, abi.va.fromLocal(&ap));
}

fn hInitHook() callconv(.c) void {
    if (!abi.ra8_esp_hosted_port_is_ready()) {
        abi.ra8_esp_hosted_log_write(
            abi.ESP_LOG_ERROR,
            esp_hosted_tag,
            "core started before ra8_esp_hosted_port_init",
        );
        return;
    }
    abi.ra8_esp_hosted_mem_dump("hosted_init_hook");
}

fn hRestartHost() callconv(.c) c_int {
    abi.ra8_esp_hosted_log_write(
        abi.ESP_LOG_ERROR,
        esp_hosted_tag,
        "core asked for a host restart; declined by policy",
    );
    return abi.RET_FAIL;
}

fn hConfigHostPowerSave(
    power_save_type: u32,
    gpio_port: ?*anyopaque,
    gpio_num: u32,
    level: c_int,
) callconv(.c) c_int {
    _ = gpio_port;
    abi.ra8_esp_hosted_log_write(
        abi.ESP_LOG_WARN,
        esp_hosted_tag,
        "host power save %u not enabled (pin %u level %d)",
        @as(c_uint, power_save_type),
        @as(c_uint, gpio_num),
        level,
    );
    return abi.RET_FAIL;
}

fn hStartHostPowerSave(power_save_type: u32) callconv(.c) c_int {
    abi.ra8_esp_hosted_log_write(
        abi.ESP_LOG_WARN,
        esp_hosted_tag,
        "host power save %u not enabled",
        @as(c_uint, power_save_type),
    );
    return abi.RET_FAIL;
}

pub export fn priv_ra8_esp_hosted_osi_is_complete(table_opt: ?*const abi.HostedOsiFuncs) callconv(.c) bool {
    const table = table_opt orelse return false;
    inline for (@typeInfo(abi.HostedOsiFuncs).@"struct".field_names) |fname| {
        if (@field(table.*, fname) == null) return false;
    }
    return true;
}

pub export fn priv_ra8_esp_hosted_osi_bind_all(out_opt: ?*abi.HostedOsiFuncs) callconv(.c) abi.ra8_err_t {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(osi_tag, "vtable");
        return abi.k_ra8_err_null_ptr;
    };
    out.* = .{};

    var err = abi.priv_ra8_esp_hosted_rtos_bind(out);
    if (err == abi.k_ra8_ok) err = abi.priv_ra8_esp_hosted_rtos_bind_pool(out);
    if (err == abi.k_ra8_ok) err = abi.priv_ra8_esp_hosted_rtos_bind_sync(out);
    if (err == abi.k_ra8_ok) err = abi.priv_ra8_esp_hosted_gpio_bind(out);
    if (err == abi.k_ra8_ok) err = abi.priv_ra8_esp_hosted_spi_bind(out);
    if (err != abi.k_ra8_ok) return err;

    abi.priv_ra8_esp_hosted_osi_bind_absent(out);

    out._h_event_post = eventPost;
    out._h_event_wifi_post = eventWifiPost;
    out._h_printf = hPrintf;
    out._h_hosted_init_hook = hInitHook;
    out._h_restart_host = hRestartHost;
    out._h_config_host_power_save_hal_impl = hConfigHostPowerSave;
    out._h_start_host_power_save_hal_impl = hStartHostPowerSave;

    if (!priv_ra8_esp_hosted_osi_is_complete(out)) return abi.k_ra8_err_invalid_state;
    return abi.k_ra8_ok;
}

fn gpioPinFromCode(pin_code: u16) abi.GpioPin {
    if (pin_code == abi.k_ra8_pin_none) {
        return .{ .port = @ptrFromInt(0xFF), .pin = -1 };
    }
    return .{
        .port = @ptrFromInt((pin_code >> 8) & 0xFF),
        .pin = @intCast(pin_code & 0xFF),
    };
}

pub export fn esp_hosted_get_default_spi_config() callconv(.c) abi.EspHostedSpiConfig {
    var cfg = abi.EspHostedSpiConfig{};
    cfg.pin_mosi = gpioPinFromCode(abi.k_ra8_esp_hosted_pin_copi);
    cfg.pin_miso = gpioPinFromCode(abi.k_ra8_esp_hosted_pin_cipo);
    cfg.pin_sclk = gpioPinFromCode(abi.k_ra8_esp_hosted_pin_sck);
    cfg.pin_cs = gpioPinFromCode(abi.k_ra8_esp_hosted_pin_chip_select);
    cfg.pin_handshake = gpioPinFromCode(abi.k_ra8_esp_hosted_pin_handshake);
    cfg.pin_data_ready = gpioPinFromCode(abi.k_ra8_esp_hosted_pin_data_ready);
    cfg.pin_reset = gpioPinFromCode(abi.k_ra8_esp_hosted_pin_reset);

    cfg.tx_queue_size = queue_depth;
    cfg.rx_queue_size = queue_depth;
    cfg.mode = spi_mode_val;
    cfg.clk_mhz = abi.H_SPI_FD_CLK_MHZ;
    return cfg;
}

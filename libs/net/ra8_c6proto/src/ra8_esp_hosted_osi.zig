//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ownership of `abi.g_hosted_osi_funcs` and `abi.g_h`, non-slice vtable slots, and SPI config.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");

const osi_tag: [:0]const u8 = "C6OSI";
const esp_hosted_tag: [:0]const u8 = "H_osi";
const event_base_wifi: [:0]const u8 = "WIFI_EVENT";
const queue_depth: u16 = abi.H_TRANSPORT_QUEUE_SIZE;
const spi_mode_val: u8 = 3;
const unwired_pin_num: i32 = -1;

var event_cb: abi.Ra8EspHostedEventCb = null;
var event_ctx: ?*anyopaque = null;

comptime {
    std.debug.assert(@sizeOf(abi.HostedOsiFuncs) % @sizeOf(*const fn () void) == 0);
}

pub fn ra8_esp_hosted_port_set_event_cb(
    cb: abi.Ra8EspHostedEventCb,
    ctx: ?*anyopaque,
) abi.Ra8Err {
    if (cb == null and ctx != null) return abi.invalid_arg;
    event_cb = cb;
    event_ctx = ctx;
    return abi.ok;
}

fn dispatchEventImpl(
    base_opt: ?[*:0]const u8,
    event_id: i32,
    data: ?*const anyopaque,
    data_len: usize,
) abi.OsiError!void {
    const cb = event_cb orelse return error.Failed;
    if (data == null and data_len != 0) return error.InvalidArg;
    cb(event_ctx, base_opt orelse "", event_id, data, data_len);
}

pub fn osiDispatchEvent(
    base_opt: ?[*:0]const u8,
    event_id: i32,
    data: ?*const anyopaque,
    data_len: usize,
) i32 {
    return abi.osiResult(dispatchEventImpl(base_opt, event_id, data, data_len));
}

fn eventPost(
    event_base: abi.EspEventBase,
    event_id: i32,
    event_data: ?*anyopaque,
    event_data_size: usize,
    ticks_to_wait: u32,
) i32 {
    _ = ticks_to_wait;
    return abi.osiResult(dispatchEventImpl(event_base, event_id, event_data, event_data_size));
}

fn eventWifiPost(
    event_id: i32,
    event_data: ?*anyopaque,
    event_data_size: usize,
    ticks_to_wait: u32,
) i32 {
    _ = ticks_to_wait;
    return abi.osiResult(dispatchEventImpl(event_base_wifi, event_id, event_data, event_data_size));
}

fn hPrintf(level: i32, tag: ?[*:0]const u8, msg: ?[*:0]const u8) void {
    abi.logWritePlain(level, tag, msg);
}

fn hInitHook() void {
    if (!abi.ra8_esp_hosted_port_is_ready()) {
        abi.ra8_esp_hosted_log_write(
            abi.ESP_LOG_ERROR,
            esp_hosted_tag,
            "core started before ra8_esp_hosted_port_init",
            .{},
        );
        return;
    }
    abi.ra8_esp_hosted_mem_dump("hosted_init_hook");
}

fn restartHostImpl() abi.OsiError!void {
    abi.ra8_esp_hosted_log_write(
        abi.ESP_LOG_ERROR,
        esp_hosted_tag,
        "core asked for a host restart; declined by policy",
        .{},
    );
    return error.Failed;
}

fn hRestartHost() i32 {
    return abi.osiResult(restartHostImpl());
}

fn configHostPowerSaveImpl(
    power_save_type: u32,
    gpio_port: ?*anyopaque,
    gpio_num: u32,
    level: i32,
) abi.OsiError!void {
    _ = gpio_port;
    abi.ra8_esp_hosted_log_write(
        abi.ESP_LOG_WARN,
        esp_hosted_tag,
        "host power save {d} not enabled (pin {d} level {d})",
        .{ power_save_type, gpio_num, level },
    );
    return error.Failed;
}

fn hConfigHostPowerSave(
    power_save_type: u32,
    gpio_port: ?*anyopaque,
    gpio_num: u32,
    level: i32,
) i32 {
    return abi.osiResult(configHostPowerSaveImpl(power_save_type, gpio_port, gpio_num, level));
}

fn startHostPowerSaveImpl(power_save_type: u32) abi.OsiError!void {
    abi.ra8_esp_hosted_log_write(
        abi.ESP_LOG_WARN,
        esp_hosted_tag,
        "host power save {d} not enabled",
        .{power_save_type},
    );
    return error.Failed;
}

fn hStartHostPowerSave(power_save_type: u32) i32 {
    return abi.osiResult(startHostPowerSaveImpl(power_save_type));
}

pub fn osiIsComplete(table_opt: ?*const abi.HostedOsiFuncs) bool {
    const table = table_opt orelse return false;
    inline for (@typeInfo(abi.HostedOsiFuncs).@"struct".field_names) |fname| {
        if (@field(table.*, fname) == null) return false;
    }
    return true;
}

pub fn osiBindAll(out_opt: ?*abi.HostedOsiFuncs) abi.Ra8Err {
    const out = out_opt orelse {
        abi.ra8_log_emit_error(osi_tag, "vtable");
        return abi.null_ptr;
    };
    out.* = .{};

    var err = abi.rtosBind(out);
    if (err == abi.ok) err = abi.rtosBindPool(out);
    if (err == abi.ok) err = abi.rtosBindSync(out);
    if (err == abi.ok) err = abi.gpioBind(out);
    if (err == abi.ok) err = abi.spiBind(out);
    if (err != abi.ok) return err;

    abi.osiBindAbsent(out);

    out._h_event_post = eventPost;
    out._h_event_wifi_post = eventWifiPost;
    out._h_printf = hPrintf;
    out._h_hosted_init_hook = hInitHook;
    out._h_restart_host = hRestartHost;
    out._h_config_host_power_save_hal_impl = hConfigHostPowerSave;
    out._h_start_host_power_save_hal_impl = hStartHostPowerSave;

    if (!osiIsComplete(out)) return abi.invalid_state;
    return abi.ok;
}

fn gpioPinFromCode(pin_opt: ?u16) abi.GpioPin {
    const pin_code = pin_opt orelse return .{ .port = @ptrFromInt(0xFF), .pin = unwired_pin_num };
    return .{
        .port = @ptrFromInt((pin_code >> 8) & 0xFF),
        .pin = @intCast(pin_code & 0xFF),
    };
}

pub fn esp_hosted_get_default_spi_config() abi.EspHostedSpiConfig {
    var cfg = abi.EspHostedSpiConfig{};
    cfg.pin_mosi = gpioPinFromCode(abi.ra8_esp_hosted_pin_copi);
    cfg.pin_miso = gpioPinFromCode(abi.ra8_esp_hosted_pin_cipo);
    cfg.pin_sclk = gpioPinFromCode(abi.ra8_esp_hosted_pin_sck);
    cfg.pin_cs = gpioPinFromCode(abi.ra8_esp_hosted_pin_chip_select);
    cfg.pin_handshake = gpioPinFromCode(abi.ra8_esp_hosted_pin_handshake);
    cfg.pin_data_ready = gpioPinFromCode(abi.ra8_esp_hosted_pin_data_ready);
    cfg.pin_reset = gpioPinFromCode(abi.ra8_esp_hosted_pin_reset);

    cfg.tx_queue_size = queue_depth;
    cfg.rx_queue_size = queue_depth;
    cfg.mode = spi_mode_val;
    cfg.clk_mhz = abi.H_SPI_FD_CLK_MHZ;
    return cfg;
}

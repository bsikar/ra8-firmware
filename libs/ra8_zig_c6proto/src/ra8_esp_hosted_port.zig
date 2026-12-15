//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bring-up and teardown orchestrator of the esp-hosted RA8D2 + ThreadX port.

const std = @import("std");
const c = @import("c");

const esp_hosted_tag: [*:0]const u8 = "H_port";
const sci_channels_limit: u8 = 10;

var port_ready: bool = false;

pub export fn priv_ra8_esp_hosted_port_cfg_check(
    cfg_opt: ?*const c.ra8_esp_hosted_port_cfg_t,
) callconv(.c) c.ra8_err_t {
    const cfg = cfg_opt orelse {
        c.ra8_log_emit_error(esp_hosted_tag, "cfg");
        return c.k_ra8_err_null_ptr;
    };
    if (cfg.pclk_hz == 0 or cfg.sck_hz == 0 or cfg.edge_poll_ms == 0) {
        return c.k_ra8_err_invalid_arg;
    }
    if (cfg.sci_channel >= sci_channels_limit) return c.k_ra8_err_invalid_arg;
    return c.k_ra8_ok;
}

fn pinInRange(pin: u16) bool {
    const port_idx = (pin >> 8) & 0xFF;
    const pin_idx = pin & 0xFF;
    return port_idx <= @as(u16, @intCast(c.k_ra8_port_max)) and
        pin_idx <= @as(u16, @intCast(c.k_ra8_pin_max));
}

pub export fn priv_ra8_esp_hosted_port_pins_check_values(
    chip_select: u16,
    handshake: u16,
    data_ready: u16,
) callconv(.c) c.ra8_err_t {
    if (chip_select == handshake or chip_select == data_ready or handshake == data_ready) {
        return c.k_ra8_err_invalid_arg;
    }
    if (!pinInRange(chip_select) or !pinInRange(handshake) or !pinInRange(data_ready)) {
        return c.k_ra8_err_invalid_arg;
    }
    return c.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_port_pins_check() callconv(.c) c.ra8_err_t {
    return priv_ra8_esp_hosted_port_pins_check_values(
        @intCast(c.k_ra8_esp_hosted_pin_chip_select),
        @intCast(c.k_ra8_esp_hosted_pin_handshake),
        @intCast(c.k_ra8_esp_hosted_pin_data_ready),
    );
}

fn sidebandPort(pin_code: u16) ?*anyopaque {
    return @ptrFromInt((pin_code >> 8) & 0xFF);
}

fn sidebandPin(pin_code: u16) u32 {
    return if (pin_code == @as(u16, @intCast(c.k_ra8_pin_none))) 0xFFFFFFFF else (pin_code & 0xFF);
}

fn configureSideband() c.ra8_err_t {
    const funcs = c.g_h.funcs orelse return c.k_ra8_err_gpio_conflict;
    const cfg_gpio = funcs[0]._h_config_gpio orelse return c.k_ra8_err_gpio_conflict;
    const hs: u16 = @intCast(c.k_ra8_esp_hosted_pin_handshake);
    const dr: u16 = @intCast(c.k_ra8_esp_hosted_pin_data_ready);

    if (cfg_gpio(sidebandPort(hs), sidebandPin(hs), @intCast(c.H_GPIO_MODE_DEF_INPUT)) != @as(c_int, @intCast(c.RET_OK))) {
        c.ra8_esp_hosted_log_write(@intCast(c.ESP_LOG_ERROR), esp_hosted_tag, "handshake pin would not configure as an input");
        return c.k_ra8_err_gpio_conflict;
    }
    if (cfg_gpio(sidebandPort(dr), sidebandPin(dr), @intCast(c.H_GPIO_MODE_DEF_INPUT)) != @as(c_int, @intCast(c.RET_OK))) {
        c.ra8_esp_hosted_log_write(@intCast(c.ESP_LOG_ERROR), esp_hosted_tag, "data-ready pin would not configure as an input");
        return c.k_ra8_err_gpio_conflict;
    }
    return c.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_port_first_error(
    first: c.ra8_err_t,
    next: c.ra8_err_t,
) callconv(.c) c.ra8_err_t {
    return if (first == c.k_ra8_ok and next != c.k_ra8_ok) next else first;
}

fn unwind() c.ra8_err_t {
    const spi_err = c.priv_ra8_esp_hosted_spi_close();
    var first = priv_ra8_esp_hosted_port_first_error(c.k_ra8_ok, spi_err);
    const rtos_err = c.priv_ra8_esp_hosted_rtos_deinit();
    first = priv_ra8_esp_hosted_port_first_error(first, rtos_err);
    c.g_hosted_osi_funcs = std.mem.zeroes(c.hosted_osi_funcs_t);
    port_ready = false;
    return first;
}

fn bringUp(cfg: *const c.ra8_esp_hosted_port_cfg_t) c.ra8_err_t {
    var err = c.priv_ra8_esp_hosted_rtos_init();
    if (err != c.k_ra8_ok) return err;

    err = c.priv_ra8_esp_hosted_osi_bind_all(&c.g_hosted_osi_funcs);
    if (err == c.k_ra8_ok) err = c.priv_ra8_esp_hosted_gpio_set_edge_poll_ms(cfg.edge_poll_ms);
    if (err == c.k_ra8_ok) err = c.priv_ra8_esp_hosted_spi_open(cfg.sci_channel, cfg.pclk_hz, cfg.sck_hz);
    if (err == c.k_ra8_ok) err = configureSideband();
    return err;
}

pub export fn ra8_esp_hosted_port_init(cfg_opt: ?*const c.ra8_esp_hosted_port_cfg_t) callconv(.c) c.ra8_err_t {
    const cfg_err = priv_ra8_esp_hosted_port_cfg_check(cfg_opt);
    if (cfg_err != c.k_ra8_ok) return cfg_err;
    const cfg = cfg_opt.?;
    if (port_ready) return c.k_ra8_err_invalid_state;

    const pin_err = priv_ra8_esp_hosted_port_pins_check();
    if (pin_err != c.k_ra8_ok) {
        c.ra8_esp_hosted_log_write(@intCast(c.ESP_LOG_ERROR), esp_hosted_tag, "pin map is not self-consistent");
        return pin_err;
    }

    const err = bringUp(cfg);
    if (err != c.k_ra8_ok) {
        _ = unwind();
        return err;
    }

    port_ready = true;
    c.ra8_esp_hosted_log_write(
        @intCast(c.ESP_LOG_INFO),
        esp_hosted_tag,
        "esp-hosted port up on SCI%u at %u Hz",
        @as(c_uint, cfg.sci_channel),
        @as(c_uint, cfg.sck_hz),
    );
    return c.k_ra8_ok;
}

pub export fn ra8_esp_hosted_port_deinit() callconv(.c) c.ra8_err_t {
    if (!port_ready) return c.k_ra8_err_not_initialized;
    return unwind();
}

pub export fn ra8_esp_hosted_port_is_ready() callconv(.c) bool {
    return port_ready;
}

pub export fn ra8_esp_hosted_port_rx_pending() callconv(.c) bool {
    if (!port_ready) return false;
    const funcs = c.g_h.funcs orelse return false;
    const read_gpio = funcs[0]._h_read_gpio orelse return false;
    const dr: u16 = @intCast(c.k_ra8_esp_hosted_pin_data_ready);
    const level: c_int = read_gpio(sidebandPort(dr), sidebandPin(dr));
    return level == @as(c_int, @intCast(c.H_DR_VAL_ACTIVE));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bring-up and teardown orchestrator of the esp-hosted RA8D2 + ThreadX port.

const abi = @import("esp_hosted_types");

const esp_hosted_tag: [*:0]const u8 = "H_port";
const sci_channels_limit: u8 = 10;

var port_ready: bool = false;

pub export fn priv_ra8_esp_hosted_port_cfg_check(
    cfg_opt: ?*const abi.Ra8EspHostedPortCfg,
) callconv(.c) abi.ra8_err_t {
    const cfg = cfg_opt orelse {
        abi.ra8_log_emit_error(esp_hosted_tag, "cfg");
        return abi.k_ra8_err_null_ptr;
    };
    if (cfg.pclk_hz == 0 or cfg.sck_hz == 0 or cfg.edge_poll_ms == 0) {
        return abi.k_ra8_err_invalid_arg;
    }
    if (cfg.sci_channel >= sci_channels_limit) return abi.k_ra8_err_invalid_arg;
    return abi.k_ra8_ok;
}

fn pinInRange(pin: u16) bool {
    const port_idx = (pin >> 8) & 0xFF;
    const pin_idx = pin & 0xFF;
    return port_idx <= abi.k_ra8_port_max and pin_idx <= abi.k_ra8_pin_max;
}

pub export fn priv_ra8_esp_hosted_port_pins_check_values(
    chip_select: u16,
    handshake: u16,
    data_ready: u16,
) callconv(.c) abi.ra8_err_t {
    if (chip_select == handshake or chip_select == data_ready or handshake == data_ready) {
        return abi.k_ra8_err_invalid_arg;
    }
    if (!pinInRange(chip_select) or !pinInRange(handshake) or !pinInRange(data_ready)) {
        return abi.k_ra8_err_invalid_arg;
    }
    return abi.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_port_pins_check() callconv(.c) abi.ra8_err_t {
    return priv_ra8_esp_hosted_port_pins_check_values(
        abi.k_ra8_esp_hosted_pin_chip_select,
        abi.k_ra8_esp_hosted_pin_handshake,
        abi.k_ra8_esp_hosted_pin_data_ready,
    );
}

fn sidebandPort(pin_code: u16) ?*anyopaque {
    return @ptrFromInt((pin_code >> 8) & 0xFF);
}

fn sidebandPin(pin_code: u16) u32 {
    return if (pin_code == abi.k_ra8_pin_none) 0xFFFFFFFF else (pin_code & 0xFF);
}

fn configureSideband() abi.ra8_err_t {
    const funcs = abi.g_h.funcs orelse return abi.k_ra8_err_gpio_conflict;
    const cfg_gpio = funcs._h_config_gpio orelse return abi.k_ra8_err_gpio_conflict;
    const hs = abi.k_ra8_esp_hosted_pin_handshake;
    const dr = abi.k_ra8_esp_hosted_pin_data_ready;

    if (cfg_gpio(sidebandPort(hs), sidebandPin(hs), abi.H_GPIO_MODE_DEF_INPUT) != abi.RET_OK) {
        abi.ra8_esp_hosted_log_write(abi.ESP_LOG_ERROR, esp_hosted_tag, "handshake pin would not configure as an input");
        return abi.k_ra8_err_gpio_conflict;
    }
    if (cfg_gpio(sidebandPort(dr), sidebandPin(dr), abi.H_GPIO_MODE_DEF_INPUT) != abi.RET_OK) {
        abi.ra8_esp_hosted_log_write(abi.ESP_LOG_ERROR, esp_hosted_tag, "data-ready pin would not configure as an input");
        return abi.k_ra8_err_gpio_conflict;
    }
    return abi.k_ra8_ok;
}

pub export fn priv_ra8_esp_hosted_port_first_error(
    first: abi.ra8_err_t,
    next: abi.ra8_err_t,
) callconv(.c) abi.ra8_err_t {
    return if (first == abi.k_ra8_ok and next != abi.k_ra8_ok) next else first;
}

fn unwind() abi.ra8_err_t {
    const spi_err = abi.priv_ra8_esp_hosted_spi_close();
    var first = priv_ra8_esp_hosted_port_first_error(abi.k_ra8_ok, spi_err);
    const rtos_err = abi.priv_ra8_esp_hosted_rtos_deinit();
    first = priv_ra8_esp_hosted_port_first_error(first, rtos_err);
    abi.g_hosted_osi_funcs = .{};
    port_ready = false;
    return first;
}

fn bringUp(cfg: *const abi.Ra8EspHostedPortCfg) abi.ra8_err_t {
    var err = abi.priv_ra8_esp_hosted_rtos_init();
    if (err != abi.k_ra8_ok) return err;

    err = abi.priv_ra8_esp_hosted_osi_bind_all(&abi.g_hosted_osi_funcs);
    if (err == abi.k_ra8_ok) err = abi.priv_ra8_esp_hosted_gpio_set_edge_poll_ms(cfg.edge_poll_ms);
    if (err == abi.k_ra8_ok) err = abi.priv_ra8_esp_hosted_spi_open(cfg.sci_channel, cfg.pclk_hz, cfg.sck_hz);
    if (err == abi.k_ra8_ok) err = configureSideband();
    return err;
}

pub export fn ra8_esp_hosted_port_init(cfg_opt: ?*const abi.Ra8EspHostedPortCfg) callconv(.c) abi.ra8_err_t {
    const cfg_err = priv_ra8_esp_hosted_port_cfg_check(cfg_opt);
    if (cfg_err != abi.k_ra8_ok) return cfg_err;
    const cfg = cfg_opt.?;
    if (port_ready) return abi.k_ra8_err_invalid_state;

    const pin_err = priv_ra8_esp_hosted_port_pins_check();
    if (pin_err != abi.k_ra8_ok) {
        abi.ra8_esp_hosted_log_write(abi.ESP_LOG_ERROR, esp_hosted_tag, "pin map is not self-consistent");
        return pin_err;
    }

    const err = bringUp(cfg);
    if (err != abi.k_ra8_ok) {
        _ = unwind();
        return err;
    }

    port_ready = true;
    abi.ra8_esp_hosted_log_write(
        abi.ESP_LOG_INFO,
        esp_hosted_tag,
        "esp-hosted port up on SCI%u at %u Hz",
        @as(c_uint, cfg.sci_channel),
        @as(c_uint, cfg.sck_hz),
    );
    return abi.k_ra8_ok;
}

pub export fn ra8_esp_hosted_port_deinit() callconv(.c) abi.ra8_err_t {
    if (!port_ready) return abi.k_ra8_err_not_initialized;
    return unwind();
}

pub export fn ra8_esp_hosted_port_is_ready() callconv(.c) bool {
    return port_ready;
}

pub export fn ra8_esp_hosted_port_rx_pending() callconv(.c) bool {
    if (!port_ready) return false;
    const funcs = abi.g_h.funcs orelse return false;
    const read_gpio = funcs._h_read_gpio orelse return false;
    const dr = abi.k_ra8_esp_hosted_pin_data_ready;
    const level: c_int = read_gpio(sidebandPort(dr), sidebandPin(dr));
    return level == abi.H_DR_VAL_ACTIVE;
}

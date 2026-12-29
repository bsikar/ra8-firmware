//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The seam between this board layer and the HAL, chip clock binding, and
//! optional `ra8_io` services (routed through `BoardHooks` with thin weak
//! compat fallbacks).

const builtin = @import("builtin");
const hooks = @import("hooks.zig");
const stream = @import("stream.zig");
const clock = @import("clock_types.zig");
const fw_core = @import("fw_core");
const hal_abi = @import("ra8_hal").abi;
const fw_if_abi = @import("fw_if_api").abi;
const if_cgc_abi = @import("if_ra8_cgc").abi;

/// `ra8_err_t`, which is `enum : uint16_t`, so every C return of it is 16 bits.
///
/// Declaring these returns `u32` reads bits the callee never wrote: the SysV
/// x86-64 ABI leaves the upper half of a 16-bit return undefined, so a host
/// build saw a successful `ra8_cgc_get_clock_hz` as 0xFFFF0000 and forwarded
/// it as a failure. Reading `u16` and widening on the Zig side is defined on
/// every target.
pub const ErrCode = u16;

/// `ra8_board_clock_rates_t`.
pub const ClockRates = hooks.ClockRates;

/// `ra8_sci_cfg_t`. The three mode fields are `enum : uint8_t` in the header.
pub const SciCfg = extern struct {
    baud: u32,
    data_bits: u8,
    parity: u8,
    stop_bits: u8,
    pclk_hz: u32,
};

/// `ra8_sci_cfg_t` field values this layer asks for.
pub const Sci = struct {
    pub const data_8: u8 = 8;
    pub const parity_none: u8 = 0;
    pub const stop_1: u8 = 0;
};

/// `ra8_glcdc_timing_t`. Describes the panel, not the controller: active
/// size plus the porches and sync widths the driver turns into line and
/// frame totals.
pub const GlcdcTiming = extern struct {
    h_active: u16,
    h_front: u16,
    h_back: u16,
    h_sync: u16,
    v_active: u16,
    v_front: u16,
    v_back: u16,
    v_sync: u16,
};

/// `ra8_glcdc_config_t`. `format` is an `enum : uint8_t` in the header.
pub const GlcdcCfg = extern struct {
    framebuffer_addr: u32,
    width_px: u16,
    height_px: u16,
    format: u8,
    timing: GlcdcTiming,
};

pub const ra8_mstp_init = hal_abi.ra8_mstp_init;
pub const ra8_time_init = fw_core.time.init;
pub const ra8_cgc_init = hal_abi.ra8_cgc_init;
pub fn ra8_cgc_get_clock_hz(id: u32, out_hz: *u32) ErrCode {
    return hal_abi.ra8_cgc_get_clock_hz(@intCast(id), out_hz);
}
pub const ra8_isr_globals_enable = hal_abi.ra8_isr_globals_enable;
pub fn ra8_glcdc_init(cfg: *const GlcdcCfg) ErrCode {
    return hal_abi.ra8_glcdc_init(cfg);
}
pub fn ra8_glcdc_set_background_color(argb: u32) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u32) callconv(.c) ErrCode, .{ .name = "ra8_glcdc_set_background_color" })(argb);
    }
    return hal_abi.ra8_glcdc_set_background_color(argb);
}
pub const ra8_glcdc_start = hal_abi.ra8_glcdc_start;

// `clocks`, `uart_console`, and `leds` are imported directly by `bringup.zig` (or overridden via `BoardHooks`).

pub fn ra8_pfs_route_peripheral(pin: u16, psel: u32, owner: [:0]const u8) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u16, u8, [*:0]const u8) callconv(.c) ErrCode, .{ .name = "ra8_pfs_route_peripheral" })(pin, @intCast(psel), owner.ptr);
    }
    return hal_abi.ra8_pfs_route_peripheral(pin, @intCast(psel), owner.ptr);
}
pub fn ra8_pfs_set_drive_strength(pin: u16, dscr: u8) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u16, u8) callconv(.c) ErrCode, .{ .name = "ra8_pfs_set_drive_strength" })(pin, dscr);
    }
    return hal_abi.ra8_pfs_set_drive_strength(pin, dscr);
}
pub fn ra8_gpio_output_init(pin: u16, init_level: u32) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u16, u8) callconv(.c) ErrCode, .{ .name = "ra8_gpio_output_init" })(pin, @intCast(init_level));
    }
    return hal_abi.ra8_gpio_output_init(pin, @intCast(init_level));
}
pub fn ra8_gpio_write(pin: u16, level: u32) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u16, u8) callconv(.c) ErrCode, .{ .name = "ra8_gpio_write" })(pin, @intCast(level));
    }
    return hal_abi.ra8_gpio_write(pin, @intCast(level));
}
pub fn ra8_sci_init(channel: u8, cfg: *const SciCfg) ErrCode {
    return hal_abi.ra8_sci_init(channel, @ptrCast(cfg));
}
pub const ra8_sci_write_polling = hal_abi.ra8_sci_write_polling;
pub fn ra8_sci_getc_polling(channel: u8, out_byte: *u8) ErrCode {
    return hal_abi.ra8_sci_getc_polling(channel, out_byte);
}
pub const ra8_sci_flush = hal_abi.ra8_sci_flush;

/// `ra8_etha_config_t`. `initial_mode` is `enum : uint8_t` in the header.
pub const EthaConfig = extern struct {
    initial_mode: u8,
    eaeie0_mask: u32,
    eaeie1_mask: u32,
    eaeie2_mask: u32,
};

/// `ra8_rmac_config_t`. `rx_filter` is `enum : uint32_t`; the three interface
/// fields are `enum : uint8_t`.
pub const RmacConfig = extern struct {
    rx_filter: u32,
    err_irq_enable: u32,
    mon0_irq_enable: u32,
    mon1_irq_enable: u32,
    mon2_irq_enable: u32,
    phy_interface: u8,
    link_speed: u8,
    duplex: u8,
    eswclk_hz: u32,
    mdc_hz: u32,
};

pub const ra8_mstp_enable = hal_abi.ra8_mstp_enable;
pub const ra8_cgc_eswclk_init = hal_abi.ra8_cgc_eswclk_init;
pub fn ra8_cgc_eswclk_hz(out_hz: *u32) ErrCode {
    return hal_abi.ra8_cgc_eswclk_hz(out_hz);
}
pub fn ra8_eth_coma_bringup() ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn () callconv(.c) ErrCode, .{ .name = "ra8_eth_coma_bringup" })();
    }
    return hal_abi.ra8_eth_coma_bringup();
}
pub const ra8_eth_rgmii_select = hal_abi.ra8_eth_rgmii_select;
pub fn ra8_etha_init(port: u8, cfg: *const EthaConfig) ErrCode {
    return hal_abi.ra8_etha_init(port, @ptrCast(cfg));
}
pub fn ra8_etha_set_mode(port: u8, mode: u8) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u8, u8) callconv(.c) ErrCode, .{ .name = "ra8_etha_set_mode" })(port, mode);
    }
    return hal_abi.ra8_etha_set_mode(port, mode);
}
pub fn ra8_rmac_init(port: u8, cfg: *const RmacConfig) ErrCode {
    return hal_abi.ra8_rmac_init(port, @ptrCast(cfg));
}
pub const ra8_rmac_mdio_c22_read = hal_abi.ra8_rmac_mdio_c22_read;
pub const ra8_rmac_mdio_c22_write = hal_abi.ra8_rmac_mdio_c22_write;

/// `ra8_io_stream_uart_init` signature, resolved via `BoardHooks` with a thin
/// weak compat fallback when `ra8_io` is linked by an external caller.
pub const UartStreamInit = hooks.UartStreamInit;

pub fn resolveUartStreamInit() ?*const UartStreamInit {
    return hooks.resolveUartStreamInit();
}

pub fn fw_clock_bind(clk: *clock.FwClock, iface: *const clock.FwClockIface, ctx: ?*anyopaque) ErrCode {
    return fw_if_abi.fw_clock_bind(clk, iface, ctx);
}
pub fn fw_clock_ra8_iface() *const clock.FwClockIface {
    return @ptrCast(@alignCast(if_cgc_abi.fw_clock_ra8_iface()));
}

/// `ra8_gpt_cfg_t`. `mode` and `prescaler` are each `enum : uint8_t`.
pub const GptCfg = extern struct {
    mode: u8,
    prescaler: u8,
    period: u32,
    duty_a: u32,
    duty_b: u32,
    auto_start: bool,
};

/// `ra8_gpt_pwm_pin_cfg_t`. The three encodings are each `enum : uint8_t`.
pub const GptPwmPinCfg = extern struct {
    output_enable: bool,
    polarity: u8,
    stop_level: u8,
    disable_on_fault: u8,
};

pub fn ra8_gpt_init(channel: u8, cfg: *const GptCfg) ErrCode {
    return hal_abi.ra8_gpt_init(channel, @ptrCast(cfg));
}
pub fn ra8_gpt_pwm_pin_configure(channel: u8, pin: u8, cfg: *const GptPwmPinCfg) ErrCode {
    return hal_abi.ra8_gpt_pwm_pin_configure(channel, pin, @ptrCast(cfg));
}
pub const ra8_delay_ms = fw_core.time.delayMs;

/// Ring-3 I2C bus facade and handle types shared with `BoardHooks`.
pub const I2cBusOps = hooks.I2cBusOps;
pub const IoI2cBus = hooks.IoI2cBus;
pub const IoI2cBindRiic = hooks.IoI2cBindRiic;
pub const IoI2cAsOps = hooks.IoI2cAsOps;

pub fn resolveI2cBindRiic() ?*const IoI2cBindRiic {
    return hooks.resolveI2cBindRiic();
}

pub fn resolveI2cAsOps() ?*const IoI2cAsOps {
    return hooks.resolveI2cAsOps();
}

/// `ra8_i3c_cfg_t`. The bit-rate divider is solved inside `ra8_i3c` against
/// the `pclka_hz` handed in, which is why this side reads the live clock.
pub const I3cCfg = extern struct {
    mode: u8,
    bus_hz: u32,
    pclka_hz: u32,
};

/// `ra8_touch_cfg_t`, the GT911 driver's open config.
pub const TouchCfg = extern struct {
    bus: I2cBusOps,
    target_7b: u8,
    irq_pin: u8,
    max_points: u8,
};

pub fn ra8_i3c_init(channel: u8, cfg: *const I3cCfg) ErrCode {
    return hal_abi.ra8_i3c_init(channel, cfg);
}
pub fn ra8_touch_open(cfg: *const TouchCfg) ErrCode {
    return hal_abi.ra8_touch_open(cfg);
}

/// I3C-compat I2C bus binder resolved via `BoardHooks` (with weak `ra8_io` fallback).
pub const IoI2cBindI3cCompat = hooks.IoI2cBindI3cCompat;

pub fn resolveI2cBindI3c() ?*const IoI2cBindI3cCompat {
    return hooks.resolveI2cBindI3c();
}

/// `ra8_pdm_channel_cfg_t`. Mirrored field for field because the board's host
/// suite reads the coefficients back off the config it is handed.
pub const PdmChannelCfg = extern struct {
    pub const hpf_h_count = 2;
    pub const comp_h_count = 11;
    pub const lpf_h1_count = 20;

    sinc_order: u8,
    clock_div: u8,
    sinc_dec: u8,
    sinc_range: u8,
    data_shift: u8,
    edge: u8,
    hpf_shift: u8,
    cf_shift: u8,
    lpf_shift: u8,
    rx_threshold: u8,
    hpf_s0: u16,
    hpf_k1: u16,
    hpf_h: [hpf_h_count]u16,
    comp_h: [comp_h_count]u16,
    lpf_h0: u16,
    lpf_h1: [lpf_h1_count]u16,
};

/// `ra8_board_pdm_mic_config_t`, the whole microphone story in one struct.
pub const PdmMicConfig = extern struct {
    pdm: PdmChannelCfg,
    sample_rate_hz: u32,
    channel: u8,
    valid_bits: u8,
};

/// `ra8_ssie_cfg_t`. Mirrored because the board builds one and hands it over;
/// the SSIE driver reads every field.
pub const SsieCfg = extern struct {
    role: u32,
    format: u32,
    data_word: u32,
    system_word: u32,
    bclk_div: u32,
    use_gpt_clk: bool,
    long_frame: bool,
    bckp_rising: bool,
    lrckp_low: bool,
    spdp_high: bool,
    byte_swap: bool,
    lr_continue: bool,
    bck_idle_stop: bool,
    enable_aucke: bool,
    tx_threshold: u8,
    rx_threshold: u8,
};

/// `ra8_i2c_cfg_t`.
pub const I2cCfg = extern struct {
    bus_hz: u32,
    pclkb_hz: u32,
};

pub fn ra8_ssie_init(channel: u8, cfg: *const SsieCfg) ErrCode {
    return hal_abi.ra8_ssie_init(channel, cfg);
}
pub fn ra8_ssie_write_buffer(channel: u8, data: [*]const u32, len: u16, out_written: *u16) ErrCode {
    return hal_abi.ra8_ssie_write_buffer(channel, data, len, out_written);
}
pub fn ra8_i2c_init(channel: u8, cfg: *const I2cCfg) ErrCode {
    return hal_abi.ra8_i2c_init(channel, @ptrCast(cfg));
}
pub fn ra8_i2c_write(channel: u8, addr_7b: u8, data: [*]const u8, len: usize, send_stop: bool) ErrCode {
    return hal_abi.ra8_i2c_write(channel, addr_7b, data, @intCast(len), send_stop);
}
pub fn ra8_gpio_input_init(pin: u16, pull: u32) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u16, u8) callconv(.c) ErrCode, .{ .name = "ra8_gpio_input_init" })(pin, @intCast(pull));
    }
    return hal_abi.ra8_gpio_input_init(pin, @intCast(pull));
}
pub fn ra8_gpio_read(pin: u16, out_level: *u32) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        var lvl: u8 = 0;
        const rc = @extern(*const fn (u16, *u8) callconv(.c) ErrCode, .{ .name = "ra8_gpio_read" })(pin, &lvl);
        out_level.* = lvl;
        return rc;
    }
    var lvl: u8 = 0;
    const rc = hal_abi.ra8_gpio_read(pin, &lvl);
    out_level.* = lvl;
    return rc;
}
pub fn ra8_gpio_release(pin: u16) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u16) callconv(.c) ErrCode, .{ .name = "ra8_gpio_release" })(pin);
    }
    return hal_abi.ra8_gpio_release(pin);
}
pub fn ra8_mpc_set_open_drain(port: u8, pin_index: u8, enable: bool) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u8, u8, bool) callconv(.c) ErrCode, .{ .name = "ra8_mpc_set_open_drain" })(port, pin_index, enable);
    }
    return hal_abi.ra8_mpc_set_open_drain(port, pin_index, enable);
}
pub const ra8_cgc_usbhs_pll_enable = hal_abi.ra8_cgc_usbhs_pll_enable;
pub fn ra8_usb_device_init(speed: u32) ErrCode {
    return hal_abi.ra8_usb_device_init(@intCast(speed));
}
pub fn ra8_usb_host_init(speed: u32) ErrCode {
    return hal_abi.ra8_usb_host_init(@intCast(speed));
}

/// `ra8_board_info_t` from the board's connectors header: three borrowed
/// string pointers, never owned by the caller.
pub const BoardInfo = extern struct {
    name: [*:0]const u8,
    doc_rev: [*:0]const u8,
    mcu: [*:0]const u8,
};

/// `ra8_icu_irq_cfg_t`. Fields map straight onto IRQCRi, HUM 14.2.12 p 535.
pub const IcuIrqCfg = extern struct {
    sense: u8,
    filter_div: u8,
    filter_en: bool,
};

pub const IsrHandler = *const fn (?*anyopaque) callconv(.c) void;

pub fn ra8_gpio_toggle(pin: u16) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u16) callconv(.c) ErrCode, .{ .name = "ra8_gpio_toggle" })(pin);
    }
    return hal_abi.ra8_gpio_toggle(pin);
}
pub fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: *const IcuIrqCfg) ErrCode {
    if (comptime builtin.is_test and !@import("build_config").has_ra8_io) {
        return @extern(*const fn (u8, *const IcuIrqCfg) callconv(.c) ErrCode, .{ .name = "ra8_icu_configure_irq_pin" })(irq_num, cfg);
    }
    return hal_abi.ra8_icu_configure_irq_pin(irq_num, cfg);
}
pub fn ra8_isr_register(event: u16, handler: IsrHandler, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) ErrCode {
    return hal_abi.ra8_isr_register(event, handler, ctx, priority, out_slot);
}

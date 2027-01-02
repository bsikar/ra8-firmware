//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The seam between this board layer and the HAL, chip clock binding, and
//! optional `ra8_io` services. Every entry point checks `BoardHooks` first
//! and falls back directly to `ra8_hal` / `fw_core` / `fw_if_api` / `if_ra8_cgc`.

const hooks = @import("hooks.zig");
const clock = @import("clock_types.zig");
const fw_core = @import("fw_core");
const hal_abi = @import("ra8_hal").abi;
const ext_abi = @import("ra8_ext_ic").abi;
const fw_if_abi = @import("fw_if_api").abi;
const if_cgc_abi = @import("if_ra8_cgc").abi;

pub const ErrCode = hooks.ErrCode;
pub const ClockRates = hooks.ClockRates;
pub const SciCfg = hooks.SciCfg;
pub const GlcdcTiming = hooks.GlcdcTiming;
pub const GlcdcCfg = hooks.GlcdcCfg;
pub const EthaConfig = hooks.EthaConfig;
pub const RmacConfig = hooks.RmacConfig;
pub const GptCfg = hooks.GptCfg;
pub const GptPwmPinCfg = hooks.GptPwmPinCfg;
pub const I2cBusOps = hooks.I2cBusOps;
pub const IoI2cBus = hooks.IoI2cBus;
pub const I3cCfg = hooks.I3cCfg;
pub const TouchCfg = hooks.TouchCfg;
pub const SsieCfg = hooks.SsieCfg;
pub const I2cCfg = hooks.I2cCfg;
pub const IcuIrqCfg = hooks.IcuIrqCfg;
pub const IsrHandler = hooks.IsrHandler;
pub const UartStreamInit = hooks.UartStreamInit;
pub const IoI2cBindRiic = hooks.IoI2cBindRiic;
pub const IoI2cBindI3cCompat = hooks.IoI2cBindI3cCompat;
pub const IoI2cAsOps = hooks.IoI2cAsOps;

/// `ra8_sci_cfg_t` field values this layer asks for.
pub const Sci = struct {
    pub const data_8: u8 = 8;
    pub const parity_none: u8 = 0;
    pub const stop_1: u8 = 0;
};

pub fn ra8_mstp_init() ErrCode {
    if (hooks.get().mstp_init) |cb| return cb();
    return hal_abi.ra8_mstp_init();
}
pub fn ra8_time_init(cpuclk0_hz: u32) ErrCode {
    if (hooks.get().time_init) |cb| return cb(cpuclk0_hz);
    return fw_core.time.init(cpuclk0_hz);
}
pub fn ra8_cgc_init() ErrCode {
    if (hooks.get().cgc_init) |cb| return cb();
    return hal_abi.ra8_cgc_init();
}
pub fn ra8_cgc_get_clock_hz(id: u32, out_hz: *u32) ErrCode {
    if (hooks.get().cgc_get_clock_hz) |cb| return cb(@intCast(id), out_hz);
    return hal_abi.ra8_cgc_get_clock_hz(@intCast(id), out_hz);
}
pub fn ra8_isr_globals_enable() void {
    if (hooks.get().isr_globals_enable) |cb| {
        cb();
        return;
    }
    hal_abi.ra8_isr_globals_enable();
}
pub fn ra8_glcdc_init(cfg: *const GlcdcCfg) ErrCode {
    if (hooks.get().glcdc_init) |cb| return cb(cfg);
    return hal_abi.ra8_glcdc_init(cfg);
}
pub fn ra8_glcdc_set_background_color(argb: u32) ErrCode {
    if (hooks.get().glcdc_set_background_color) |cb| return cb(argb);
    return hal_abi.ra8_glcdc_set_background_color(argb);
}
pub fn ra8_glcdc_start(enable: bool) ErrCode {
    if (hooks.get().glcdc_start) |cb| return cb(enable);
    return hal_abi.ra8_glcdc_start(enable);
}

// `clocks`, `uart_console`, and `leds` are imported directly by `bringup.zig` (or overridden via `BoardHooks`).

pub fn ra8_pfs_route_peripheral(pin: u16, psel: u32, owner: [:0]const u8) ErrCode {
    if (hooks.get().pfs_route_peripheral) |cb| return cb(pin, @intCast(psel), owner.ptr);
    return hal_abi.ra8_pfs_route_peripheral(pin, @intCast(psel), owner.ptr);
}
pub fn ra8_pfs_set_drive_strength(pin: u16, dscr: u8) ErrCode {
    if (hooks.get().pfs_set_drive_strength) |cb| return cb(pin, dscr);
    return hal_abi.ra8_pfs_set_drive_strength(pin, dscr);
}
pub fn ra8_gpio_output_init(pin: u16, init_level: u32) ErrCode {
    if (hooks.get().gpio_output_init) |cb| return cb(pin, @intCast(init_level));
    return hal_abi.ra8_gpio_output_init(pin, @intCast(init_level));
}
pub fn ra8_gpio_write(pin: u16, level: u32) ErrCode {
    if (hooks.get().gpio_write) |cb| return cb(pin, @intCast(level));
    return hal_abi.ra8_gpio_write(pin, @intCast(level));
}
pub fn ra8_sci_init(channel: u8, cfg: *const SciCfg) ErrCode {
    if (hooks.get().sci_init) |cb| return cb(channel, cfg);
    return hal_abi.ra8_sci_init(channel, @ptrCast(cfg));
}
pub fn ra8_sci_write_polling(channel: u8, data: [*]const u8, len: u32) ErrCode {
    if (hooks.get().sci_write_polling) |cb| return cb(channel, data, len);
    return hal_abi.ra8_sci_write_polling(channel, data, len);
}
pub fn ra8_sci_getc_polling(channel: u8, out_byte: *u8) ErrCode {
    if (hooks.get().sci_getc_polling) |cb| return cb(channel, out_byte);
    return hal_abi.ra8_sci_getc_polling(channel, out_byte);
}
pub fn ra8_sci_flush(channel: u8) ErrCode {
    if (hooks.get().sci_flush) |cb| return cb(channel);
    return hal_abi.ra8_sci_flush(channel);
}

pub fn ra8_mstp_enable(id: u16) ErrCode {
    if (hooks.get().mstp_enable) |cb| return cb(id);
    return hal_abi.ra8_mstp_enable(id);
}
pub fn ra8_cgc_eswclk_init() ErrCode {
    if (hooks.get().cgc_eswclk_init) |cb| return cb();
    return hal_abi.ra8_cgc_eswclk_init();
}
pub fn ra8_cgc_eswclk_hz(out_hz: *u32) ErrCode {
    if (hooks.get().cgc_eswclk_hz) |cb| return cb(out_hz);
    return hal_abi.ra8_cgc_eswclk_hz(out_hz);
}
pub fn ra8_eth_coma_bringup() ErrCode {
    if (hooks.get().eth_coma_bringup) |cb| return cb();
    return hal_abi.ra8_eth_coma_bringup();
}
pub fn ra8_eth_rgmii_select(port: u8) ErrCode {
    if (hooks.get().eth_rgmii_select) |cb| return cb(port);
    return hal_abi.ra8_eth_rgmii_select(port);
}
pub fn ra8_etha_init(port: u8, cfg: *const EthaConfig) ErrCode {
    if (hooks.get().etha_init) |cb| return cb(port, cfg);
    return hal_abi.ra8_etha_init(port, @ptrCast(cfg));
}
pub fn ra8_etha_set_mode(port: u8, mode: u8) ErrCode {
    if (hooks.get().etha_set_mode) |cb| return cb(port, mode);
    return hal_abi.ra8_etha_set_mode(port, mode);
}
pub fn ra8_rmac_init(port: u8, cfg: *const RmacConfig) ErrCode {
    if (hooks.get().rmac_init) |cb| return cb(port, cfg);
    return hal_abi.ra8_rmac_init(port, @ptrCast(cfg));
}
pub fn ra8_rmac_mdio_c22_read(port: u8, phy_addr: u8, reg_addr: u8, out_value: *u16) ErrCode {
    if (hooks.get().rmac_mdio_c22_read) |cb| return cb(port, phy_addr, reg_addr, out_value);
    return hal_abi.ra8_rmac_mdio_c22_read(port, phy_addr, reg_addr, out_value);
}
pub fn ra8_rmac_mdio_c22_write(port: u8, phy_addr: u8, reg_addr: u8, value: u16) ErrCode {
    if (hooks.get().rmac_mdio_c22_write) |cb| return cb(port, phy_addr, reg_addr, value);
    return hal_abi.ra8_rmac_mdio_c22_write(port, phy_addr, reg_addr, value);
}

pub fn resolveUartStreamInit() ?*const UartStreamInit {
    return hooks.resolveUartStreamInit();
}

pub fn fw_clock_bind(clk: *clock.FwClock, iface: *const clock.FwClockIface, ctx: ?*anyopaque) ErrCode {
    if (hooks.get().fw_clock_bind) |cb| return cb(clk, iface, ctx);
    return fw_if_abi.fw_clock_bind(clk, iface, ctx);
}
pub fn fw_clock_ra8_iface() *const clock.FwClockIface {
    if (hooks.get().fw_clock_ra8_iface) |cb| return cb();
    return @ptrCast(@alignCast(if_cgc_abi.fw_clock_ra8_iface()));
}

pub fn ra8_gpt_init(channel: u8, cfg: *const GptCfg) ErrCode {
    if (hooks.get().gpt_init) |cb| return cb(channel, cfg);
    return hal_abi.ra8_gpt_init(channel, @ptrCast(cfg));
}
pub fn ra8_gpt_pwm_pin_configure(channel: u8, pin: u8, cfg: *const GptPwmPinCfg) ErrCode {
    if (hooks.get().gpt_pwm_pin_configure) |cb| return cb(channel, pin, cfg);
    return hal_abi.ra8_gpt_pwm_pin_configure(channel, pin, @ptrCast(cfg));
}
pub fn ra8_delay_ms(milliseconds: u32) void {
    if (hooks.get().delay_ms) |cb| {
        cb(milliseconds);
        return;
    }
    fw_core.time.delayMs(milliseconds);
}

pub fn resolveI2cBindRiic() ?*const IoI2cBindRiic {
    return hooks.resolveI2cBindRiic();
}

pub fn resolveI2cAsOps() ?*const IoI2cAsOps {
    return hooks.resolveI2cAsOps();
}

pub fn ra8_i3c_init(channel: u8, cfg: *const I3cCfg) ErrCode {
    if (hooks.get().i3c_init) |cb| return cb(channel, cfg);
    return hal_abi.ra8_i3c_init(channel, cfg);
}
pub fn ra8_touch_open(cfg: *const TouchCfg) ErrCode {
    if (hooks.get().touch_open) |cb| return cb(cfg);
    return ext_abi.ra8_touch_open(cfg);
}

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

pub fn ra8_ssie_init(channel: u8, cfg: *const SsieCfg) ErrCode {
    if (hooks.get().ssie_init) |cb| return cb(channel, cfg);
    return hal_abi.ra8_ssie_init(channel, cfg);
}
pub fn ra8_ssie_write_buffer(channel: u8, data: [*]const u32, len: u16, out_written: *u16) ErrCode {
    if (hooks.get().ssie_write_buffer) |cb| return cb(channel, data, len, out_written);
    return hal_abi.ra8_ssie_write_buffer(channel, data, len, out_written);
}
pub fn ra8_i2c_init(channel: u8, cfg: *const I2cCfg) ErrCode {
    if (hooks.get().i2c_init) |cb| return cb(channel, cfg);
    return hal_abi.ra8_i2c_init(channel, @ptrCast(cfg));
}
pub fn ra8_i2c_write(channel: u8, addr_7b: u8, data: [*]const u8, len: usize, send_stop: bool) ErrCode {
    if (hooks.get().i2c_write) |cb| return cb(channel, addr_7b, data, len, send_stop);
    return hal_abi.ra8_i2c_write(channel, addr_7b, data, @intCast(len), send_stop);
}
pub fn ra8_gpio_input_init(pin: u16, pull: u32) ErrCode {
    if (hooks.get().gpio_input_init) |cb| return cb(pin, @intCast(pull));
    return hal_abi.ra8_gpio_input_init(pin, @intCast(pull));
}
pub fn ra8_gpio_read(pin: u16, out_level: *u32) ErrCode {
    var lvl: u8 = 0;
    const rc = if (hooks.get().gpio_read) |cb|
        cb(pin, &lvl)
    else
        hal_abi.ra8_gpio_read(pin, &lvl);
    out_level.* = lvl;
    return rc;
}
pub fn ra8_gpio_release(pin: u16) ErrCode {
    if (hooks.get().gpio_release) |cb| return cb(pin);
    return hal_abi.ra8_gpio_release(pin);
}
pub fn ra8_mpc_set_open_drain(port: u8, pin_index: u8, enable: bool) ErrCode {
    if (hooks.get().mpc_set_open_drain) |cb| return cb(port, pin_index, enable);
    return hal_abi.ra8_mpc_set_open_drain(port, pin_index, enable);
}
pub fn ra8_cgc_usbhs_pll_enable() ErrCode {
    if (hooks.get().cgc_usbhs_pll_enable) |cb| return cb();
    return hal_abi.ra8_cgc_usbhs_pll_enable();
}
pub fn ra8_usb_device_init(speed: u32) ErrCode {
    if (hooks.get().usb_device_init) |cb| return cb(@intCast(speed));
    return hal_abi.ra8_usb_device_init(@intCast(speed));
}
pub fn ra8_usb_host_init(speed: u32) ErrCode {
    if (hooks.get().usb_host_init) |cb| return cb(@intCast(speed));
    return hal_abi.ra8_usb_host_init(@intCast(speed));
}

/// `ra8_board_info_t` from the board's connectors header: three borrowed
/// string pointers, never owned by the caller.
pub const BoardInfo = extern struct {
    name: [*:0]const u8,
    doc_rev: [*:0]const u8,
    mcu: [*:0]const u8,
};

pub fn ra8_gpio_toggle(pin: u16) ErrCode {
    if (hooks.get().gpio_toggle) |cb| return cb(pin);
    return hal_abi.ra8_gpio_toggle(pin);
}
pub fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: *const IcuIrqCfg) ErrCode {
    if (hooks.get().icu_configure_irq_pin) |cb| return cb(irq_num, cfg);
    return hal_abi.ra8_icu_configure_irq_pin(irq_num, cfg);
}
pub fn ra8_isr_register(event: u16, handler: IsrHandler, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) ErrCode {
    if (hooks.get().isr_register) |cb| return cb(event, handler, ctx, priority, out_slot);
    return hal_abi.ra8_isr_register(event, @ptrCast(handler), ctx, priority, out_slot);
}

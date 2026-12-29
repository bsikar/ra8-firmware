//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dependency-injection hooks seam (`BoardHooks`) for `ra8_board_ek_ra8d2`.
//!
//! Allows host unit tests and board adapters to override HAL, core, interface,
//! and optional `ra8_io` operations without link-time symbol interposition.
//! Any `null` field falls back directly to the real `ra8_hal` / `fw_core` /
//! `fw_if_api` / `if_ra8_*` / `ra8_io` Zig modules.

const std = @import("std");
const clock = @import("clock_types.zig");
const gpt = @import("gpt_types.zig");
const stream = @import("stream.zig");

const has_ra8_io = blk: {
    const bc = @import("build_config");
    break :blk @hasDecl(bc, "has_ra8_io") and bc.has_ra8_io;
};

fn defaultUartStreamInit(s: *stream.IoStream, state: *stream.UartState, channel: u8) ErrCode {
    return @import("ra8_io").abi.ra8_io_stream_uart_init(@ptrCast(s), @ptrCast(state), channel);
}
fn defaultI2cBindRiic(bus: *IoI2cBus, channel: u8) ErrCode {
    return @import("ra8_io").abi.ra8_io_i2c_bus_bind_riic(@ptrCast(bus), channel);
}
fn defaultI2cBindI3c(bus: *IoI2cBus, channel: u8) ErrCode {
    return @import("ra8_io").abi.ra8_io_i2c_bus_bind_i3c(@ptrCast(bus), channel);
}
fn defaultI2cAsOps(bus: *const IoI2cBus, out: *I2cBusOps) ErrCode {
    return @import("ra8_io").abi.ra8_io_i2c_bus_as_ops(@ptrCast(bus), @ptrCast(out));
}

/// 16-bit board/HAL status code (`ra8_err_t`).
pub const ErrCode = u16;

/// Board clock rates populated by `clocks.init` / `bringup.run`.
pub const ClockRates = extern struct {
    cpuclk0_hz: u32,
    pclka_hz: u32,
};

/// `ra8_sci_cfg_t`. The three mode fields are `enum : uint8_t` in the header.
pub const SciCfg = extern struct {
    baud: u32,
    data_bits: u8,
    parity: u8,
    stop_bits: u8,
    pclk_hz: u32,
};

/// `ra8_glcdc_timing_t`.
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

/// `ra8_glcdc_config_t`.
pub const GlcdcCfg = extern struct {
    framebuffer_addr: u32,
    width_px: u16,
    height_px: u16,
    format: u8,
    timing: GlcdcTiming,
};

/// `ra8_etha_config_t`.
pub const EthaConfig = extern struct {
    initial_mode: u8,
    eaeie0_mask: u32,
    eaeie1_mask: u32,
    eaeie2_mask: u32,
};

/// `ra8_rmac_config_t`.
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

/// `ra8_gpt_cfg_t`.
pub const GptCfg = extern struct {
    mode: u8,
    prescaler: u8,
    period: u32,
    duty_a: u32,
    duty_b: u32,
    auto_start: bool,
};

/// `ra8_gpt_pwm_pin_cfg_t`.
pub const GptPwmPinCfg = extern struct {
    output_enable: bool,
    polarity: u8,
    stop_level: u8,
    disable_on_fault: u8,
};

/// Generic Ring-3 I2C bus operations vtable handed to sensor drivers.
pub const I2cBusOps = extern struct {
    write: ?*const fn (
        ctx: ?*anyopaque,
        addr: u8,
        data: [*]const u8,
        len: u32,
        send_stop: bool,
    ) ErrCode,
    read: ?*const fn (ctx: ?*anyopaque, addr: u8, data: [*]u8, len: u32) ErrCode,
    transfer: ?*const fn (
        ctx: ?*anyopaque,
        addr: u8,
        wr: [*]const u8,
        wr_len: u32,
        rd: [*]u8,
        rd_len: u32,
    ) ErrCode,
    ctx: ?*anyopaque,
};

/// Opaque `ra8_io` I2C bus handle owned by the board adapter.
pub const IoI2cBus = extern struct {
    iface: ?*const anyopaque,
    ctx: ?*anyopaque,
};

/// `ra8_i3c_cfg_t`.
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

/// `ra8_ssie_cfg_t`.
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

/// `ra8_icu_irq_cfg_t`.
pub const IcuIrqCfg = extern struct {
    sense: u8,
    filter_div: u8,
    filter_en: bool,
};

/// Mirrors `ra8_mipi_phy_pll_t`.
pub const MipiPhyPll = extern struct {
    idiv: u8,
    pmul: u8,
    nfmul: u8,
    nmul_int: u16,
};

/// Mirrors `ra8_mipi_phy_timing_t`.
pub const MipiPhyTiming = extern struct {
    tinit: u32,
    tclkprep: u8 = 0,
    tclksett: u8 = 0,
    tclkmiss: u8 = 0,
    thsprep: u8 = 0,
    thssett: u8 = 0,
    tclkzero: u8 = 0,
    tclkpre: u8 = 0,
    tclkpost: u8 = 0,
    tclktrl: u8 = 0,
    thszero: u8 = 0,
    thstrl: u8 = 0,
    thsexit: u8 = 0,
    tlpx: u8 = 0,
};

/// Mirrors `ra8_mipi_phy_config_t`.
pub const MipiPhyConfig = extern struct {
    mode: u8,
    pclka_mhz: u8,
    line_rate_mbps: u16,
    lane_count: u8,
    clk_mode: u8,
    eotp: u8,
    pll: MipiPhyPll,
    escdiv: u8,
    p_timing: *const MipiPhyTiming,
};

/// Mirrors `ra8_mipi_dsi_timing_t`.
pub const MipiDsiTiming = extern struct {
    clock_stop_time: u16 = 0,
    clock_beforehand_time: u8 = 0,
    clock_keep_time: u8 = 0,
    go_lp_and_back: u16 = 0,
};

/// Mirrors `ra8_mipi_dsi_timeouts_t`.
pub const MipiDsiTimeouts = extern struct {
    hs_tx_timeout: u32 = 0,
    lp_rx_host_timeout: u32 = 0,
    turnaround_timeout: u32 = 0,
    bta_timeout: u32 = 0,
    lp_rw_timeout: u32 = 0,
    hs_rw_timeout: u32 = 0,
};

/// Mirrors `ra8_mipi_dsi_config_t`.
pub const MipiDsiConfig = extern struct {
    lane_count: u8,
    clock_mode: u8,
    max_return_packet_size: u16,
    ulps_wakeup_period: u8,
    ecc_check_enable: bool,
    eotp_enable: bool,
    scramble_enable: bool,
    tearing_detect_enable: bool,
    crc_check_vc_mask: u8,
    timing: MipiDsiTiming,
    timeouts: MipiDsiTimeouts,
};

pub const IsrHandler = *const fn (?*anyopaque) void;

pub const UartStreamInit = fn (
    s: *stream.IoStream,
    state: *stream.UartState,
    channel: u8,
) ErrCode;
pub const IoI2cBindRiic = fn (bus: *IoI2cBus, channel: u8) ErrCode;
pub const IoI2cBindI3cCompat = fn (bus: *IoI2cBus, channel: u8) ErrCode;
pub const IoI2cAsOps = fn (bus: *const IoI2cBus, out: *I2cBusOps) ErrCode;

/// Injectable board hooks for optional `ra8_io` sinks, console status,
/// bringup prologue steps, and HAL/interface seams.
pub const BoardHooks = struct {
    uart_stream_init: ?*const UartStreamInit = null,
    i2c_bus_bind_riic: ?*const IoI2cBindRiic = null,
    i2c_bus_bind_i3c: ?*const IoI2cBindI3cCompat = null,
    i2c_bus_as_ops: ?*const IoI2cAsOps = null,
    uart_console_is_up: ?*const fn () bool = null,
    bringup_clocks_init: ?*const fn (*ClockRates) ErrCode = null,
    bringup_uart_console_init: ?*const fn (u32) ErrCode = null,
    bringup_led_init: ?*const fn (u8) ErrCode = null,
    bringup_mstp_init: ?*const fn () ErrCode = null,
    bringup_get_clock_hz: ?*const fn (u32, *u32) ErrCode = null,
    bringup_time_init: ?*const fn (u32) ErrCode = null,
    bringup_isr_globals_enable: ?*const fn () void = null,

    // Core / CGC / MSTP / Time
    mstp_init: ?*const fn () ErrCode = null,
    mstp_enable: ?*const fn (u16) ErrCode = null,
    time_init: ?*const fn (u32) ErrCode = null,
    delay_ms: ?*const fn (u32) void = null,
    cgc_init: ?*const fn () ErrCode = null,
    cgc_get_clock_hz: ?*const fn (u8, *u32) ErrCode = null,
    cgc_eswclk_init: ?*const fn () ErrCode = null,
    cgc_eswclk_hz: ?*const fn (*u32) ErrCode = null,
    cgc_usbhs_pll_enable: ?*const fn () ErrCode = null,

    // Interrupts / ICU / PFS / GPIO / MPC
    isr_globals_enable: ?*const fn () void = null,
    isr_register: ?*const fn (u16, IsrHandler, ?*anyopaque, u8, ?*u16) ErrCode = null,
    icu_configure_irq_pin: ?*const fn (u8, *const IcuIrqCfg) ErrCode = null,
    pfs_route_peripheral: ?*const fn (u16, u8, [*:0]const u8) ErrCode = null,
    pfs_set_drive_strength: ?*const fn (u16, u8) ErrCode = null,
    pin_validator_release: ?*const fn (u16) ErrCode = null,
    gpio_output_init: ?*const fn (u16, u8) ErrCode = null,
    gpio_input_init: ?*const fn (u16, u8) ErrCode = null,
    gpio_write: ?*const fn (u16, u8) ErrCode = null,
    gpio_read: ?*const fn (u16, *u8) ErrCode = null,
    gpio_release: ?*const fn (u16) ErrCode = null,
    gpio_toggle: ?*const fn (u16) ErrCode = null,
    mpc_set_open_drain: ?*const fn (u8, u8, bool) ErrCode = null,

    // GLCDC
    glcdc_init: ?*const fn (*const GlcdcCfg) ErrCode = null,
    glcdc_set_background_color: ?*const fn (u32) ErrCode = null,
    glcdc_start: ?*const fn (bool) ErrCode = null,

    // SCI UART
    sci_init: ?*const fn (u8, *const SciCfg) ErrCode = null,
    sci_write_polling: ?*const fn (u8, [*]const u8, u32) ErrCode = null,
    sci_getc_polling: ?*const fn (u8, *u8) ErrCode = null,
    sci_flush: ?*const fn (u8) ErrCode = null,

    // Ethernet (COMA / ETHA / RMAC)
    eth_coma_bringup: ?*const fn () ErrCode = null,
    eth_rgmii_select: ?*const fn (u8) ErrCode = null,
    etha_init: ?*const fn (u8, *const EthaConfig) ErrCode = null,
    etha_set_mode: ?*const fn (u8, u8) ErrCode = null,
    rmac_init: ?*const fn (u8, *const RmacConfig) ErrCode = null,
    rmac_mdio_c22_read: ?*const fn (u8, u8, u8, *u16) ErrCode = null,
    rmac_mdio_c22_write: ?*const fn (u8, u8, u8, u16) ErrCode = null,

    // Clock / Timer / PWM interface facades & GPT
    fw_clock_bind: ?*const fn (*clock.FwClock, *const clock.FwClockIface, ?*anyopaque) ErrCode = null,
    fw_clock_ra8_iface: ?*const fn () *const clock.FwClockIface = null,
    fw_timer_bind: ?*const fn (*gpt.FwTimer, *const gpt.TimerIface, ?*anyopaque) ErrCode = null,
    fw_timer_ra8_iface: ?*const fn () *const gpt.TimerIface = null,
    fw_pwm_bind: ?*const fn (*gpt.FwPwm, *const gpt.PwmIface, ?*anyopaque) ErrCode = null,
    fw_pwm_ra8_iface: ?*const fn () *const gpt.PwmIface = null,
    gpt_init: ?*const fn (u8, *const GptCfg) ErrCode = null,
    gpt_pwm_pin_configure: ?*const fn (u8, u8, *const GptPwmPinCfg) ErrCode = null,

    // I2C / I3C / Touch / SSIE / USB / MIPI
    i2c_init: ?*const fn (u8, *const I2cCfg) ErrCode = null,
    i2c_write: ?*const fn (u8, u8, [*]const u8, usize, bool) ErrCode = null,
    i3c_init: ?*const fn (u8, *const I3cCfg) ErrCode = null,
    touch_open: ?*const fn (*const TouchCfg) ErrCode = null,
    ssie_init: ?*const fn (u8, *const SsieCfg) ErrCode = null,
    ssie_write_buffer: ?*const fn (u8, [*]const u32, u16, *u16) ErrCode = null,
    usb_device_init: ?*const fn (u8) ErrCode = null,
    usb_host_init: ?*const fn (u8) ErrCode = null,
    mipi_phy_init: ?*const fn (*const MipiPhyConfig) ErrCode = null,
    mipi_dsi_init: ?*const fn (*const MipiDsiConfig) ErrCode = null,
    mipi_dsi_hs_clock_start: ?*const fn () ErrCode = null,
};

var active_hooks: BoardHooks = .{};

/// Install a complete `BoardHooks` table.
pub fn set(next: BoardHooks) void {
    active_hooks = next;
}

/// Return a snapshot of the currently installed `BoardHooks`.
pub fn get() BoardHooks {
    return active_hooks;
}

/// Reset all board hooks back to default (`null`) resolution.
pub fn reset() void {
    active_hooks = .{};
}

/// Resolve the UART stream sink (injected hook first, `ra8_io` fallback).
pub fn resolveUartStreamInit() ?*const UartStreamInit {
    if (active_hooks.uart_stream_init) |cb| return cb;
    if (comptime has_ra8_io) return &defaultUartStreamInit;
    return null;
}

/// Resolve the RIIC I2C bus binder (injected hook first, `ra8_io` fallback).
pub fn resolveI2cBindRiic() ?*const IoI2cBindRiic {
    if (active_hooks.i2c_bus_bind_riic) |cb| return cb;
    if (comptime has_ra8_io) return &defaultI2cBindRiic;
    return null;
}

/// Resolve the I3C I2C-compat bus binder (injected hook first, `ra8_io` fallback).
pub fn resolveI2cBindI3c() ?*const IoI2cBindI3cCompat {
    if (active_hooks.i2c_bus_bind_i3c) |cb| return cb;
    if (comptime has_ra8_io) return &defaultI2cBindI3c;
    return null;
}

/// Resolve the I2C bus-to-ops adapter (injected hook first, `ra8_io` fallback).
pub fn resolveI2cAsOps() ?*const IoI2cAsOps {
    if (active_hooks.i2c_bus_as_ops) |cb| return cb;
    if (comptime has_ra8_io) return &defaultI2cAsOps;
    return null;
}

test "BoardHooks stores, resolves, and resets cleanly" {
    const Fake = struct {
        fn uartInit(_: *stream.IoStream, _: *stream.UartState, _: u8) ErrCode {
            return 0;
        }
        fn consoleUp() bool {
            return true;
        }
    };

    reset();
    defer reset();

    try std.testing.expectEqual(@as(?*const fn () bool, null), get().uart_console_is_up);
    set(.{
        .uart_stream_init = &Fake.uartInit,
        .uart_console_is_up = &Fake.consoleUp,
    });
    try std.testing.expectEqual(@as(?*const UartStreamInit, &Fake.uartInit), resolveUartStreamInit());
    try std.testing.expect(get().uart_console_is_up.?());

    reset();
    try std.testing.expectEqual(@as(?*const fn () bool, null), get().uart_console_is_up);
}

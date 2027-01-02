//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dependency-injection hooks seam (`BoardHooks`) for `ra8_board_ra8p1`.
//!
//! Allows host unit tests and board adapters to override GPIO, ICU/ISR, CGC,
//! MSTP, PFS, SCI, SDRAMC, xSPI, I2C, GLCDC, MIPI-DSI, SSIE, USB, and bring-up
//! operations without link-time symbol interposition. Any `null` field falls
//! back to the real `ra8_hal` ABI (or safe `off_target` stubs on host targets).

const std = @import("std");
const vocab = @import("vocab.zig");

pub const ErrCode = vocab.ErrCode;

/// ICU pin interrupt configuration matching `ra8_icu_irq_cfg_t`.
pub const IcuIrqCfg = extern struct {
    sense: u8,
    filter_div: u8,
    filter_en: bool,
};

/// SCI UART configuration matching `ra8_sci_cfg_t`.
pub const SciCfg = extern struct {
    baud: u32,
    data_bits: u8,
    parity: u8,
    stop_bits: u8,
    pclk_hz: u32,
};

/// I2C configuration matching `ra8_i2c_cfg_t`.
pub const I2cCfg = extern struct {
    bus_hz: u32,
    pclkb_hz: u32,
};

/// Clock rates reported by board bring-up / clock init.
pub const ClockRates = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const IsrHandler = ?*const fn (?*anyopaque) void;

/// Injectable HAL/board hooks for RA8P1 board services.
pub const BoardHooks = struct {
    gpio_output_init: ?*const fn (u16, u8) ErrCode = null,
    gpio_input_init: ?*const fn (u16, u8) ErrCode = null,
    gpio_write: ?*const fn (u16, u8) ErrCode = null,
    gpio_read: ?*const fn (u16, *u8) ErrCode = null,
    gpio_toggle: ?*const fn (u16) ErrCode = null,
    icu_configure_irq_pin: ?*const fn (u8, *const IcuIrqCfg) ErrCode = null,
    isr_register: ?*const fn (u16, IsrHandler, ?*anyopaque, u8, ?*u16) ErrCode = null,
    isr_globals_enable: ?*const fn () void = null,
    cgc_init: ?*const fn () ErrCode = null,
    cgc_get_clock_hz: ?*const fn (u8, *u32) ErrCode = null,
    cgc_usbfs_clock_enable: ?*const fn () ErrCode = null,
    cgc_usbhs_pll_enable: ?*const fn () ErrCode = null,
    mstp_init: ?*const fn () ErrCode = null,
    mstp_enable: ?*const fn (u32) ErrCode = null,
    pfs_route_peripheral: ?*const fn (u16, u8, [*:0]const u8) ErrCode = null,
    sci_init: ?*const fn (u8, *const SciCfg) ErrCode = null,
    sci_write_polling: ?*const fn (u8, [*]const u8, u32) ErrCode = null,
    sci_getc_polling: ?*const fn (u8, *u8) ErrCode = null,
    sci_flush: ?*const fn (u8) ErrCode = null,
    sdramc_init: ?*const fn () ErrCode = null,
    xspi_init: ?*const fn (u8, u32) ErrCode = null,
    i2c_init: ?*const fn (u8, *const I2cCfg) ErrCode = null,
    i2c_write: ?*const fn (u8, u8, [*]const u8, u32, bool) ErrCode = null,
    glcdc_init: ?*const fn (*const anyopaque) ErrCode = null,
    glcdc_start: ?*const fn (bool) ErrCode = null,
    mipi_dsi_init: ?*const fn (*const anyopaque) ErrCode = null,
    ssie_init: ?*const fn (u8, *const anyopaque) ErrCode = null,
    ssie_start: ?*const fn (u8, u8) ErrCode = null,
    ssie_write_sample: ?*const fn (u8, u32) ErrCode = null,
    usb_device_init: ?*const fn (u8) ErrCode = null,
    usb_host_init: ?*const fn (u8) ErrCode = null,
    delay_ms: ?*const fn (u32) void = null,
    bringup_clocks_init: ?*const fn (*ClockRates) ErrCode = null,
    bringup_mstp_init: ?*const fn () ErrCode = null,
    bringup_get_clock_hz: ?*const fn (u8, *u32) ErrCode = null,
    bringup_uart_console_init: ?*const fn (u32) ErrCode = null,
    bringup_led_init: ?*const fn (u8) ErrCode = null,
    bringup_isr_globals_enable: ?*const fn () void = null,
};

var active_hooks: BoardHooks = .{};

pub fn set(next: BoardHooks) void {
    active_hooks = next;
}

pub fn get() BoardHooks {
    return active_hooks;
}

pub fn reset() void {
    active_hooks = .{};
}

test "ra8_board_ra8p1 BoardHooks set/get/reset round-trip" {
    const Fake = struct {
        var last_pin: u16 = 0;
        fn toggle(pin: u16) ErrCode {
            last_pin = pin;
            return vocab.Err.ok;
        }
    };

    reset();
    defer reset();
    try std.testing.expectEqual(@as(?*const fn (u16) ErrCode, null), get().gpio_toggle);

    set(.{ .gpio_toggle = &Fake.toggle });
    try std.testing.expectEqual(vocab.Err.ok, get().gpio_toggle.?(0x0404));
    try std.testing.expectEqual(@as(u16, 0x0404), Fake.last_pin);

    reset();
    try std.testing.expectEqual(@as(?*const fn (u16) ErrCode, null), get().gpio_toggle);
}

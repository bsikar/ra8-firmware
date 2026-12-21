//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig facade over the `ra8_board_ek_ra8d2` static archive. Exposes types,
//! constants, and ABI extern bindings for board surfaces whose C headers have
//! been retired.

const gpt_types = @import("internal/gpt_types.zig");
const pdm_mic = @import("internal/pdm_mic.zig");
const stream = @import("internal/stream.zig");

pub const backdrop = struct {
    extern fn ra8_board_panel_backdrop_begin(rgb888: u32) callconv(.c) u32;
    extern fn ra8_board_panel_backdrop_set(rgb888: u32) callconv(.c) u32;

    pub fn begin(rgb888: u32) u16 {
        return @truncate(ra8_board_panel_backdrop_begin(rgb888));
    }

    pub fn set(rgb888: u32) u16 {
        return @truncate(ra8_board_panel_backdrop_set(rgb888));
    }
};

pub const pdm = struct {
    pub const MicConfig = pdm_mic.Config;
    pub const ChannelCfg = pdm_mic.ChannelCfg;

    pub const mic1: u8 = 0;
    pub const mic2: u8 = 1;
    pub const mic_count: u8 = 2;

    extern fn ra8_board_pdm_mic_route() callconv(.c) u32;
    extern fn ra8_board_pdm_mic_get_config(microphone: u8, out_config: ?*MicConfig) callconv(.c) u32;

    pub fn micRoute() u16 {
        return @truncate(ra8_board_pdm_mic_route());
    }

    pub fn micGetConfig(microphone: u8, out_config: ?*MicConfig) u16 {
        return @truncate(ra8_board_pdm_mic_get_config(microphone, out_config));
    }
};

pub const console_stream = struct {
    pub const IoStream = stream.IoStream;

    extern fn ra8_board_console_stream(out: ?*IoStream) callconv(.c) u32;

    pub fn open(out: ?*IoStream) u16 {
        return @truncate(ra8_board_console_stream(out));
    }
};

pub const gpt_profile = struct {
    pub const FwTimer = gpt_types.FwTimer;
    pub const FwPwm = gpt_types.FwPwm;
    pub const TimerCh = gpt_types.TimerCh;
    pub const PwmCh = gpt_types.PwmCh;
    pub const TimerCaps = gpt_types.TimerCaps;
    pub const PwmCaps = gpt_types.PwmCaps;

    pub const pwm_arduino_d6: u8 = 0;
    pub const pwm_arduino_d10: u8 = 1;
    pub const pwm_arduino_d11: u8 = 2;

    pub const pwm_count: u8 = 3;
    pub const timer_count: u8 = 7;

    extern fn ra8_board_timer_to_chip(index: u8, out_chip: ?*u8) callconv(.c) u16;
    extern fn ra8_board_pwm_to_chip(index: u8, out_chip: ?*u8) callconv(.c) u16;
    extern fn ra8_board_timer_profile_bind(handle: ?*FwTimer) callconv(.c) u16;
    extern fn ra8_board_pwm_profile_bind(handle: ?*FwPwm) callconv(.c) u16;
    extern fn ra8_board_timer() callconv(.c) *const FwTimer;
    extern fn ra8_board_pwm() callconv(.c) *const FwPwm;

    pub fn timerToChip(index: u8, out_chip: ?*u8) u16 {
        return ra8_board_timer_to_chip(index, out_chip);
    }

    pub fn pwmToChip(index: u8, out_chip: ?*u8) u16 {
        return ra8_board_pwm_to_chip(index, out_chip);
    }

    pub fn timerProfileBind(handle: ?*FwTimer) u16 {
        return ra8_board_timer_profile_bind(handle);
    }

    pub fn pwmProfileBind(handle: ?*FwPwm) u16 {
        return ra8_board_pwm_profile_bind(handle);
    }

    pub fn timer() *const FwTimer {
        return ra8_board_timer();
    }

    pub fn pwm() *const FwPwm {
        return ra8_board_pwm();
    }
};

pub const internal = struct {
    pub const k_panel_pclka_mhz: u16 = 60;
    pub const k_panel_pll_nmul: u16 = 48;

    extern fn priv_ra8_board_uart_console_is_up() callconv(.c) bool;
    extern fn priv_ra8_board_eth_eswm_bring_up(out_eswclk_hz: ?*u32) callconv(.c) u32;
    extern fn priv_ra8_board_eth_etha_to_config() callconv(.c) u32;

    pub fn uartConsoleIsUp() bool {
        return priv_ra8_board_uart_console_is_up();
    }

    pub fn ethEswmBringUp(out_eswclk_hz: ?*u32) u16 {
        return @truncate(priv_ra8_board_eth_eswm_bring_up(out_eswclk_hz));
    }

    pub fn ethEthaToConfig() u16 {
        return @truncate(priv_ra8_board_eth_etha_to_config());
    }
};

pub const leds = struct {
    extern fn ra8_board_led_pin(led: u8, out_pin: ?*u16) callconv(.c) u32;
    extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    extern fn ra8_board_led_off(led: u8) callconv(.c) u32;
    extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;

    pub fn pin(led: u8, out_pin: *u16) u16 {
        return @truncate(ra8_board_led_pin(led, out_pin));
    }

    pub fn init(led: u8) u16 {
        return @truncate(ra8_board_led_init(led));
    }

    pub fn on(led: u8) u16 {
        return @truncate(ra8_board_led_on(led));
    }

    pub fn off(led: u8) u16 {
        return @truncate(ra8_board_led_off(led));
    }

    pub fn toggle(led: u8) u16 {
        return @truncate(ra8_board_led_toggle(led));
    }
};

pub const switches = struct {
    extern fn ra8_board_sw_pin(sw: u8, out_pin: ?*u16) callconv(.c) u32;
    extern fn ra8_board_sw_init(sw: u8) callconv(.c) u32;
    extern fn ra8_board_sw_read(sw: u8, out_pressed: ?*u8) callconv(.c) u32;

    pub fn pin(sw: u8, out_pin: *u16) u16 {
        return @truncate(ra8_board_sw_pin(sw, out_pin));
    }

    pub fn init(sw: u8) u16 {
        return @truncate(ra8_board_sw_init(sw));
    }

    pub fn read(sw: u8, out_pressed: *u8) u16 {
        return @truncate(ra8_board_sw_read(sw, out_pressed));
    }
};

pub const panel = struct {
    extern fn ra8_board_glcdc_init(fmt: u8) callconv(.c) u32;
    extern fn ra8_board_lcd_panel_power_on() callconv(.c) u32;
    extern fn ra8_board_backlight_init(initial_on: bool) callconv(.c) u16;
    extern fn ra8_board_backlight_set(on: bool) callconv(.c) u32;
    extern fn ra8_board_backlight_set_brightness(percent: u8) callconv(.c) u16;
    extern fn ra8_board_mipi_dsi_init() callconv(.c) u32;

    pub fn glcdcInit(fmt: u8) u16 {
        return @truncate(ra8_board_glcdc_init(fmt));
    }

    pub fn powerOn() u16 {
        return @truncate(ra8_board_lcd_panel_power_on());
    }

    pub fn backlightInit(initial_on: bool) u16 {
        return ra8_board_backlight_init(initial_on);
    }

    pub fn backlightSet(on: bool) u16 {
        return @truncate(ra8_board_backlight_set(on));
    }

    pub fn backlightBrightness(percent: u8) u16 {
        return ra8_board_backlight_set_brightness(percent);
    }

    pub fn mipiDsiInit() u16 {
        return @truncate(ra8_board_mipi_dsi_init());
    }
};

pub const console = struct {
    extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    extern fn ra8_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) callconv(.c) u32;
    extern fn ra8_board_uart_console_flush() callconv(.c) u32;

    pub fn init(baud: u32) u16 {
        return @truncate(ra8_board_uart_console_init(baud));
    }

    pub fn write(data: []const u8) u16 {
        return @truncate(ra8_board_uart_console_write(data.ptr, data.len));
    }

    pub fn read(out: []u8, out_len: *usize) u16 {
        return @truncate(ra8_board_uart_console_read(out.ptr, out.len, out_len));
    }

    pub fn flush() u16 {
        return @truncate(ra8_board_uart_console_flush());
    }
};

pub const io_expander = struct {
    extern fn ra8_board_io_expander_set_usbhs_device_mode() callconv(.c) u32;
    extern fn ra8_board_io_expander_set_usbhs_host_mode() callconv(.c) u32;
    extern fn ra8_board_io_expander_apply_project_sw4_defaults() callconv(.c) u32;
    extern fn ra8_board_io_expander_apply_sw4(output_byte: u8) callconv(.c) u32;
    extern fn ra8_board_io_expander_apply_sw4_mask(output_byte: u8, output_mask: u8) callconv(.c) u32;
    extern fn ra8_board_io_expander_set_octospi_active() callconv(.c) u32;

    pub fn setUsbhsDeviceMode() u16 {
        return @truncate(ra8_board_io_expander_set_usbhs_device_mode());
    }

    pub fn setUsbhsHostMode() u16 {
        return @truncate(ra8_board_io_expander_set_usbhs_host_mode());
    }

    pub fn applyProjectSw4Defaults() u16 {
        return @truncate(ra8_board_io_expander_apply_project_sw4_defaults());
    }

    pub fn applySw4(output_byte: u8) u16 {
        return @truncate(ra8_board_io_expander_apply_sw4(output_byte));
    }

    pub fn applySw4Mask(output_byte: u8, output_mask: u8) u16 {
        return @truncate(ra8_board_io_expander_apply_sw4_mask(output_byte, output_mask));
    }

    pub fn setOctospiActive() u16 {
        return @truncate(ra8_board_io_expander_set_octospi_active());
    }
};

pub const usb = struct {
    extern fn ra8_board_usb_port_init(port: u32, role: u32) callconv(.c) u32;
    extern fn ra8_board_usbhs_pwr_set(on: bool) callconv(.c) u32;
    extern fn ra8_board_usbhs_device_init() callconv(.c) u32;
    extern fn ra8_board_usbhs_host_init() callconv(.c) u32;

    pub fn portInit(port: u32, role: u32) u16 {
        return @truncate(ra8_board_usb_port_init(port, role));
    }

    pub fn hsPowerSet(on: bool) u16 {
        return @truncate(ra8_board_usbhs_pwr_set(on));
    }

    pub fn hsDeviceInit() u16 {
        return @truncate(ra8_board_usbhs_device_init());
    }

    pub fn hsHostInit() u16 {
        return @truncate(ra8_board_usbhs_host_init());
    }
};

pub const audio = struct {
    extern fn ra8_board_audio_init(sample_rate_hz: u32, bit_depth: u8, channels: u8) callconv(.c) u32;
    extern fn ra8_board_audio_play_sample_block(buf: ?[*]const i16, len: u32) callconv(.c) u32;

    pub fn init(sample_rate_hz: u32, bit_depth: u8, channels: u8) u16 {
        return @truncate(ra8_board_audio_init(sample_rate_hz, bit_depth, channels));
    }

    pub fn playSampleBlock(buf: []const i16) u16 {
        return @truncate(ra8_board_audio_play_sample_block(buf.ptr, @intCast(buf.len)));
    }
};

pub const ethernet = struct {
    extern fn ra8_board_ethernet_init() callconv(.c) u32;

    pub fn init() u16 {
        return @truncate(ra8_board_ethernet_init());
    }
};

pub const pins = struct {
    extern fn ra8_board_xspi_pins_init() callconv(.c) u32;
    extern fn ra8_board_pmod2_spi_bus_init() callconv(.c) u32;
    extern fn ra8_board_pmod2_spi_cs_set(asserted: bool) callconv(.c) u32;
    extern fn ra8_board_sdhi_pins_init() callconv(.c) u32;
    extern fn ra8_board_arduino_pin_init(pin: u16, mode: u8) callconv(.c) u32;
    extern fn ra8_board_arduino_gpio_write(pin: u16, level: u32) callconv(.c) u32;
    extern fn ra8_board_arduino_gpio_read(pin: u16, out_level: ?*u8) callconv(.c) u32;

    pub fn xspiInit() u16 {
        return @truncate(ra8_board_xspi_pins_init());
    }

    pub fn pmod2SpiInit() u16 {
        return @truncate(ra8_board_pmod2_spi_bus_init());
    }

    pub fn pmod2SpiCsSet(asserted: bool) u16 {
        return @truncate(ra8_board_pmod2_spi_cs_set(asserted));
    }

    pub fn sdhiInit() u16 {
        return @truncate(ra8_board_sdhi_pins_init());
    }

    pub fn arduinoPinInit(pin: u16, mode: u8) u16 {
        return @truncate(ra8_board_arduino_pin_init(pin, mode));
    }

    pub fn arduinoGpioWrite(pin: u16, level: u32) u16 {
        return @truncate(ra8_board_arduino_gpio_write(pin, level));
    }

    pub fn arduinoGpioRead(pin: u16, out_level: *u8) u16 {
        return @truncate(ra8_board_arduino_gpio_read(pin, out_level));
    }
};

test "ra8_board_ek_ra8d2 zig_api exposes board namespaces" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(leds, "init"));
    try std.testing.expect(@hasDecl(switches, "read"));
    try std.testing.expect(@hasDecl(panel, "backlightSet"));
    try std.testing.expect(@hasDecl(console, "write"));
    try std.testing.expect(@hasDecl(io_expander, "applySw4"));
    try std.testing.expect(@hasDecl(usb, "hsDeviceInit"));
    try std.testing.expect(@hasDecl(audio, "playSampleBlock"));
    try std.testing.expect(@hasDecl(ethernet, "init"));
    try std.testing.expect(@hasDecl(pins, "xspiInit"));
}

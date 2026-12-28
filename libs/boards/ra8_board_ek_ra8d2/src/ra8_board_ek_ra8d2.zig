//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module surface for `ra8_board_ek_ra8d2` (zero `export fn`, zero
//! `extern fn`). Exposes types, constants, `BoardHooks` DI seam, and calls
//! routed through `compat_exports.bridge` while `build/workspace/ra8_pkgs.zig`
//! keeps `&.{}` imports until W5C wires direct imports to `board_api.zig`.

const bridge = @import("compat_exports.zig").bridge;
const clock_types = @import("internal/clock_types.zig");
const glcdc_pins = @import("internal/glcdc_pins.zig");
const hooks_mod = @import("internal/hooks.zig");
const gpt_types = @import("internal/gpt_types.zig");
const pdm_mic = @import("internal/pdm_mic.zig");
const stream = @import("internal/stream.zig");

pub const abi = struct {
    pub const ra8_board_lcd_panel_power_on = bridge.ra8_board_lcd_panel_power_on;
    pub const ra8_board_glcdc_init = bridge.ra8_board_glcdc_init;
    pub const ra8_board_backlight_init = bridge.ra8_board_backlight_init;
    pub const ra8_board_backlight_set = bridge.ra8_board_backlight_set;
    pub const ra8_board_backlight_set_brightness = bridge.ra8_board_backlight_set_brightness;
    pub const ra8_board_backlight_caps = bridge.ra8_board_backlight_caps;
    pub const ra8_board_sw_init = bridge.ra8_board_sw_init;
    pub const ra8_board_sw_read = bridge.ra8_board_sw_read;
    pub const ra8_board_touch_open = bridge.ra8_board_touch_open;
    pub const ra8_board_uart_console_init = bridge.ra8_board_uart_console_init;
    pub const ra8_board_uart_console_write = bridge.ra8_board_uart_console_write;
    pub const ra8_board_uart_console_flush = bridge.ra8_board_uart_console_flush;
    pub const ra8_board_io_expander_set_usbhs_host_mode = bridge.ra8_board_io_expander_set_usbhs_host_mode;
    pub const ra8_board_clocks_init = bridge.ra8_board_clocks_init;
    pub const ra8_board_clock = bridge.ra8_board_clock;
    pub const ra8_board_bringup = bridge.ra8_board_bringup;
    pub const ra8_board_uart_console_read = bridge.ra8_board_uart_console_read;
    pub const ra8_board_led_init = bridge.ra8_board_led_init;
    pub const ra8_board_led_on = bridge.ra8_board_led_on;
    pub const ra8_board_led_off = bridge.ra8_board_led_off;
    pub const ra8_board_led_toggle = bridge.ra8_board_led_toggle;
    pub const ra8_board_sw_attach_irq = bridge.ra8_board_sw_attach_irq;
    pub const ra8_board_get_info = bridge.ra8_board_get_info;
    pub const ra8_board_shared_ram = bridge.ra8_board_shared_ram;
    pub const ra8_board_set_hooks = bridge.ra8_board_set_hooks;
    pub const ra8_board_get_hooks = bridge.ra8_board_get_hooks;
    pub const ra8_board_ethernet_init = bridge.ra8_board_ethernet_init;
};

pub const BoardHooks = hooks_mod.BoardHooks;

pub const hooks = struct {
    pub fn set(next: BoardHooks) void {
        abi.ra8_board_set_hooks(&next);
    }

    pub fn get() BoardHooks {
        var out: BoardHooks = .{};
        abi.ra8_board_get_hooks(&out);
        return out;
    }

    pub fn reset() void {
        abi.ra8_board_set_hooks(null);
    }
};

pub const pmod1_sci_channel: u8 = 2;

pub const bringup = struct {
    pub const Leds = struct {
        pub const none: u32 = 0x0;
        pub const led1: u32 = 0x1;
        pub const led2: u32 = 0x2;
        pub const led3: u32 = 0x4;
        pub const all: u32 = 0x7;
        pub const count: u32 = 3;
    };

    pub const Cfg = extern struct {
        console_baud: u32 = 0,
        leds_mask: u32 = 0,
        enable_interrupts: bool = false,
    };

    pub const Rates = extern struct {
        cpuclk0_hz: u32 = 0,
        pclka_hz: u32 = 0,
    };

    pub fn run(cfg: ?*const Cfg, out: ?*Rates) u16 {
        return abi.ra8_board_bringup(cfg, out);
    }
};

pub const clock = struct {
    pub const FwClock = clock_types.FwClock;
    pub const Module = clock_types.Module;
    pub const Kind = clock_types.Kind;
    pub const Rates = extern struct {
        cpuclk0_hz: u32 = 0,
        pclka_hz: u32 = 0,
    };

    pub fn handle() *const FwClock {
        return @ptrCast(@alignCast(abi.ra8_board_clock()));
    }

    pub fn init(out_rates: ?*Rates) u16 {
        return abi.ra8_board_clocks_init(out_rates);
    }

    pub fn profileToChip(module: Module, out_chip: ?*Module) clock_types.ErrCode {
        return bridge.ra8_board_clock_profile_to_chip(module, out_chip);
    }

    pub fn profileCount(kind: u8) u8 {
        return bridge.ra8_board_clock_profile_count(kind);
    }

    pub fn profileBind(clk: ?*FwClock) u16 {
        return bridge.ra8_board_clock_profile_bind(clk);
    }
};

pub const info = struct {
    pub const BoardInfo = extern struct {
        name: [*:0]const u8,
        doc_rev: [*:0]const u8,
        mcu: [*:0]const u8,
    };

    pub fn get(out: *BoardInfo) u16 {
        return abi.ra8_board_get_info(out);
    }
};

pub const shared_ram = struct {
    pub const SharedRam = extern struct {
        base: ?*anyopaque = null,
        size_bytes: u32 = 0,
        non_cacheable: bool = false,
    };

    pub fn get(out: *SharedRam) u16 {
        return abi.ra8_board_shared_ram(out);
    }
};

pub const camera = struct {
    pub fn xclkStart(frequency_hz: u32) u16 {
        return bridge.ra8_board_camera_xclk_start(frequency_hz);
    }
    pub fn selectParallel() u16 {
        return bridge.ra8_board_camera_select_parallel();
    }
    pub fn routeParallelPins() u16 {
        return bridge.ra8_board_camera_route_parallel_pins();
    }
    pub fn reset() u16 {
        return bridge.ra8_board_camera_reset();
    }
    pub fn delayMs(ctx: ?*anyopaque, milliseconds: u32) void {
        bridge.ra8_board_camera_delay_ms(ctx, milliseconds);
    }
    pub fn i2cOps(out: ?*anyopaque) u16 {
        return bridge.ra8_board_camera_i2c_ops(out);
    }
    pub fn getCeuConfig(mode: u8, frame_bytes_max: u32, out_config: ?*anyopaque) u16 {
        return bridge.ra8_board_camera_get_ceu_config(mode, frame_bytes_max, out_config);
    }
};

pub const backdrop = struct {
    pub fn begin(rgb888: u32) u16 {
        return bridge.ra8_board_panel_backdrop_begin(rgb888);
    }

    pub fn set(rgb888: u32) u16 {
        return bridge.ra8_board_panel_backdrop_set(rgb888);
    }
};

pub const pdm = struct {
    pub const MicConfig = pdm_mic.Config;
    pub const ChannelCfg = pdm_mic.ChannelCfg;

    pub const mic1: u8 = 0;
    pub const mic2: u8 = 1;
    pub const mic_count: u8 = 2;

    pub fn micRoute() u16 {
        return bridge.ra8_board_pdm_mic_route();
    }

    pub fn micGetConfig(microphone: u8, out_config: ?*MicConfig) u16 {
        return bridge.ra8_board_pdm_mic_get_config(microphone, out_config);
    }
};

pub const console_stream = struct {
    pub const IoStream = stream.IoStream;

    pub fn open(out: ?*IoStream) u16 {
        return bridge.ra8_board_console_stream(out);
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

    pub fn timerToChip(index: u8, out_chip: ?*u8) u16 {
        return bridge.ra8_board_timer_to_chip(index, out_chip);
    }

    pub fn pwmToChip(index: u8, out_chip: ?*u8) u16 {
        return bridge.ra8_board_pwm_to_chip(index, out_chip);
    }

    pub fn timerProfileBind(handle: ?*FwTimer) u16 {
        return bridge.ra8_board_timer_profile_bind(handle);
    }

    pub fn pwmProfileBind(handle: ?*FwPwm) u16 {
        return bridge.ra8_board_pwm_profile_bind(handle);
    }

    pub fn timer() *const FwTimer {
        return bridge.ra8_board_timer();
    }

    pub fn pwm() *const FwPwm {
        return bridge.ra8_board_pwm();
    }
};

pub const internal = struct {
    pub const panel_pclka_mhz: u16 = 60;
    pub const panel_pll_nmul: u16 = 48;

    pub fn ethEswmBringUp(out_eswclk_hz: ?*u32) u16 {
        return bridge.ra8_board_eth_eswm_bring_up(out_eswclk_hz);
    }

    pub fn ethEthaToConfig() u16 {
        return bridge.ra8_board_eth_etha_to_config();
    }
};

pub const leds = struct {
    pub const led1: u8 = 0;
    pub const led2: u8 = 1;
    pub const led3: u8 = 2;
    pub const count: u8 = 3;

    pub fn pin(led: u8, out_pin: *u16) u16 {
        return bridge.ra8_board_led_pin(led, out_pin);
    }

    pub fn init(led: u8) u16 {
        return abi.ra8_board_led_init(led);
    }

    pub fn on(led: u8) u16 {
        return abi.ra8_board_led_on(led);
    }

    pub fn off(led: u8) u16 {
        return abi.ra8_board_led_off(led);
    }

    pub fn toggle(led: u8) u16 {
        return abi.ra8_board_led_toggle(led);
    }
};

pub const switches = struct {
    pub const sw1: u8 = 0;
    pub const sw2: u8 = 1;
    pub const count: u8 = 2;

    pub fn attachIrq(sw: u8, cb: ?*const fn (?*anyopaque) callconv(.c) void, ctx: ?*anyopaque) u16 {
        return abi.ra8_board_sw_attach_irq(sw, cb, ctx);
    }

    pub fn pin(sw: u8, out_pin: *u16) u16 {
        return bridge.ra8_board_sw_pin(sw, out_pin);
    }

    pub fn init(sw: u8) u16 {
        return abi.ra8_board_sw_init(sw);
    }

    pub fn read(sw: u8, out_pressed: *u8) u16 {
        return abi.ra8_board_sw_read(sw, out_pressed);
    }
};

pub const panel = struct {
    pub const GlcdcPinEntry = glcdc_pins.Entry;
    pub const glcdc_rgb565_pins: []const glcdc_pins.Entry = &glcdc_pins.rgb565;
    pub const glcdc_rgb666_pins: []const glcdc_pins.Entry = &glcdc_pins.rgb666;
    pub const glcdc_rgb888_pins: []const glcdc_pins.Entry = &glcdc_pins.rgb888;

    pub fn glcdcInit(fmt: u8) u16 {
        return abi.ra8_board_glcdc_init(fmt);
    }

    pub fn powerOn() u16 {
        return abi.ra8_board_lcd_panel_power_on();
    }

    pub fn backlightInit(initial_on: bool) u16 {
        return abi.ra8_board_backlight_init(initial_on);
    }

    pub fn backlightSet(on: bool) u16 {
        return abi.ra8_board_backlight_set(on);
    }

    pub fn backlightBrightness(percent: u8) u16 {
        return abi.ra8_board_backlight_set_brightness(percent);
    }

    pub fn mipiDsiInit() u16 {
        return bridge.ra8_board_mipi_dsi_init();
    }
};

pub const console = struct {
    pub fn init(baud: u32) u16 {
        return abi.ra8_board_uart_console_init(baud);
    }

    pub fn write(data: []const u8) u16 {
        return abi.ra8_board_uart_console_write(data.ptr, data.len);
    }

    pub fn read(out: []u8, out_len: *usize) u16 {
        return abi.ra8_board_uart_console_read(out.ptr, out.len, out_len);
    }

    pub fn flush() u16 {
        return abi.ra8_board_uart_console_flush();
    }
};

pub const io_expander = struct {
    pub fn setUsbhsDeviceMode() u16 {
        return bridge.ra8_board_io_expander_set_usbhs_device_mode();
    }

    pub fn setUsbhsHostMode() u16 {
        return abi.ra8_board_io_expander_set_usbhs_host_mode();
    }

    pub fn applyProjectSw4Defaults() u16 {
        return bridge.ra8_board_io_expander_apply_project_sw4_defaults();
    }

    pub fn applySw4(output_byte: u8) u16 {
        return bridge.ra8_board_io_expander_apply_sw4(output_byte);
    }

    pub fn setOctospiActive() u16 {
        return bridge.ra8_board_io_expander_set_octospi_active();
    }
};

pub const usb = struct {
    pub fn portInit(port: u32, role: u32) u16 {
        return bridge.ra8_board_usb_port_init(port, role);
    }

    pub fn hsPowerSet(on: bool) u16 {
        return bridge.ra8_board_usbhs_pwr_set(on);
    }

    pub fn hsDeviceInit() u16 {
        return bridge.ra8_board_usbhs_device_init();
    }

    pub fn hsHostInit() u16 {
        return bridge.ra8_board_usbhs_host_init();
    }
};

pub const audio = struct {
    pub fn init(sample_rate_hz: u32, bit_depth: u8, channels: u8) u16 {
        return bridge.ra8_board_audio_init(sample_rate_hz, bit_depth, channels);
    }

    pub fn playSampleBlock(buf: []const i16) u16 {
        return bridge.ra8_board_audio_play_sample_block(buf.ptr, @intCast(buf.len));
    }
};

pub const ethernet = struct {
    pub fn init() u16 {
        return bridge.ra8_board_ethernet_init();
    }
};

pub const pins = struct {
    pub fn xspiInit() u16 {
        return bridge.ra8_board_xspi_pins_init();
    }

    pub fn pmod2SpiInit() u16 {
        return bridge.ra8_board_pmod2_spi_bus_init();
    }

    pub fn pmod2SpiCsSet(asserted: bool) u16 {
        return bridge.ra8_board_pmod2_spi_cs_set(asserted);
    }

    pub fn sdhiInit() u16 {
        return bridge.ra8_board_sdhi_pins_init();
    }

    pub fn arduinoPinInit(pin: u16, mode: u8) u16 {
        return bridge.ra8_board_arduino_pin_init(pin, mode);
    }

    pub fn arduinoGpioWrite(pin: u16, level: u32) u16 {
        return bridge.ra8_board_arduino_gpio_write(pin, level);
    }

    pub fn arduinoGpioRead(pin: u16, out_level: *u8) u16 {
        return bridge.ra8_board_arduino_gpio_read(pin, out_level);
    }
};

test "ra8_board_ek_ra8d2 exposes board namespaces and BoardHooks" {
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

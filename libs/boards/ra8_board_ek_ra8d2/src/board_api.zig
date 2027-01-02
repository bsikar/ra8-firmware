//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig direct implementation surface for `ra8_board_ek_ra8d2` (used by
//! `root.zig` and ready to become the `ra8_board_ek_ra8d2` module root in W5C
//! once `build/workspace/ra8_pkgs.zig` wires board_imports + build_config). (zero `export fn`,
//! zero `extern fn`). Exposes types, constants, `BoardHooks` DI seam, and
//! direct Zig calls into `internal/*` board services.

const arduino_impl = @import("internal/arduino.zig");
const audio_impl = @import("internal/audio.zig");
const backdrop_impl = @import("internal/backdrop.zig");
const board_info_impl = @import("internal/board_info.zig");
const bringup_impl = @import("internal/bringup.zig");
const busy_wait = @import("internal/busy_wait.zig");
const camera_impl = @import("internal/camera.zig");
const camera_mode_impl = @import("internal/camera_mode.zig");
const camera_xclk_impl = @import("internal/camera_xclk.zig");
const clock_profile_impl = @import("internal/clock_profile.zig");
const clock_types = @import("internal/clock_types.zig");
const clocks_impl = @import("internal/clocks.zig");
const console_stream_impl = @import("internal/console_stream.zig");
const dualcore_impl = @import("internal/dualcore.zig");
const ethernet_impl = @import("internal/ethernet.zig");
const glcdc_impl = @import("internal/glcdc.zig");
const gpt_profile_impl = @import("internal/gpt_profile.zig");
const gpt_types = @import("internal/gpt_types.zig");
const hal = @import("internal/hal.zig");
const glcdc_pins = @import("internal/glcdc_pins.zig");
const hooks_mod = @import("internal/hooks.zig");
const io_expander_impl = @import("internal/io_expander.zig");
const leds_impl = @import("internal/leds.zig");
const mipi_panel_impl = @import("internal/mipi_panel.zig");
const panel_impl = @import("internal/panel.zig");
const pdm_mic = @import("internal/pdm_mic.zig");
const pdm_pins_impl = @import("internal/pdm_pins.zig");
const pmod_pins_impl = @import("internal/pmod_pins.zig");
const sdhi_pins_impl = @import("internal/sdhi_pins.zig");
const stream = @import("internal/stream.zig");
const switches_impl = @import("internal/switches.zig");
const touch_impl = @import("internal/touch.zig");
const uart_console_impl = @import("internal/uart_console.zig");
const usb_port_impl = @import("internal/usb_port.zig");
const usbhs_impl = @import("internal/usbhs.zig");
const vocab = @import("internal/vocab.zig");
const xspi_pins_impl = @import("internal/xspi_pins.zig");

pub const abi = struct {
    pub const ra8_board_ethernet_init = ethernet_impl.init;
    pub const ra8_board_io_expander_set_octospi_active = io_expander_impl.setOctospiActive;
    pub const ra8_board_xspi_pins_init = xspi_pins_impl.init;
    pub fn ra8_board_lcd_panel_power_on() u16 {
        return panel_impl.powerOn();
    }
    pub fn ra8_board_glcdc_init(fmt: u8) u16 {
        return glcdc_impl.init(fmt);
    }
    pub fn ra8_board_backlight_init(initial_on: bool) u16 {
        return panel_impl.backlightInit(initial_on);
    }
    pub fn ra8_board_backlight_set(on: bool) u16 {
        return panel_impl.backlight(on);
    }
    pub fn ra8_board_backlight_set_brightness(percent: u8) u16 {
        return panel_impl.backlightBrightness(percent);
    }
    pub fn ra8_board_backlight_caps(out_caps: ?*anyopaque) u16 {
        return panel_impl.backlightCaps(@ptrCast(@alignCast(out_caps)));
    }
    pub fn ra8_board_sw_init(sw_id: u8) u16 {
        return switches_impl.init(sw_id);
    }
    pub fn ra8_board_sw_read(sw_id: u8, out_pressed: ?*u8) u16 {
        const dst = out_pressed orelse return vocab.Err.invalid_arg;
        return switches_impl.read(sw_id, dst);
    }
    pub fn ra8_board_touch_open(cfg: ?*const anyopaque) u16 {
        const src: *const touch_impl.Cfg = @ptrCast(@alignCast(cfg orelse return vocab.Err.null_ptr));
        return touch_impl.open(src);
    }
    pub fn ra8_board_uart_console_init(baud: u32) u16 {
        return uart_console_impl.init(baud);
    }
    pub fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
        if (len == 0) return vocab.Err.ok;
        const bytes = data orelse return vocab.Err.invalid_arg;
        return uart_console_impl.write(bytes[0..len]);
    }
    pub fn ra8_board_uart_console_flush() u16 {
        return uart_console_impl.flush();
    }
    pub fn ra8_board_io_expander_set_usbhs_host_mode() u16 {
        return io_expander_impl.setUsbhsHostMode();
    }
    pub fn ra8_board_clocks_init(out_rates: ?*anyopaque) u16 {
        return clocks_impl.init(@ptrCast(@alignCast(out_rates)));
    }
    pub fn ra8_board_clock() *const anyopaque {
        return @ptrCast(clock_profile_impl.handle());
    }
    pub fn ra8_board_bringup(cfg: ?*const anyopaque, out: ?*anyopaque) u16 {
        return bringup_impl.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
    }
    pub fn ra8_board_uart_console_read(out: ?[*]u8, cap: usize, out_len: ?*usize) u16 {
        const filled = out_len orelse return vocab.Err.invalid_arg;
        filled.* = 0;
        if (cap == 0) return vocab.Err.ok;
        const buf = out orelse return vocab.Err.invalid_arg;
        const result = uart_console_impl.read(buf[0..cap]);
        filled.* = result.filled;
        return result.err;
    }
    pub fn ra8_board_led_init(led: u8) u16 {
        return leds_impl.init(led);
    }
    pub fn ra8_board_led_on(led: u8) u16 {
        return leds_impl.on(led);
    }
    pub fn ra8_board_led_off(led: u8) u16 {
        return leds_impl.off(led);
    }
    pub fn ra8_board_led_toggle(led: u8) u16 {
        return leds_impl.toggle(led);
    }
    pub fn ra8_board_sw_attach_irq(sw: u8, cb: ?*const fn (?*anyopaque) void, ctx: ?*anyopaque) u16 {
        return switches_impl.attachIrq(sw, cb, ctx);
    }
    pub fn ra8_board_get_info(out: ?*anyopaque) u16 {
        const dst: *hal.BoardInfo = @ptrCast(@alignCast(out orelse return vocab.Err.invalid_arg));
        return board_info_impl.fill(dst);
    }
    pub fn ra8_board_shared_ram(out: ?*anyopaque) u16 {
        return dualcore_impl.describe(@ptrCast(@alignCast(out)));
    }
    pub fn ra8_board_set_hooks(next: ?*const hooks_mod.BoardHooks) void {
        if (next) |ptr| {
            hooks_mod.set(ptr.*);
        } else {
            hooks_mod.reset();
        }
    }
    pub fn ra8_board_get_hooks(out: ?*hooks_mod.BoardHooks) void {
        const dst = out orelse return;
        dst.* = hooks_mod.get();
    }
};

pub const BoardHooks = hooks_mod.BoardHooks;

pub const hooks = struct {
    pub fn set(next: BoardHooks) void {
        hooks_mod.set(next);
    }

    pub fn get() BoardHooks {
        return hooks_mod.get();
    }

    pub fn reset() void {
        hooks_mod.reset();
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
        return clock_profile_impl.handle();
    }

    pub fn init(out_rates: ?*Rates) u16 {
        return clocks_impl.init(@ptrCast(@alignCast(out_rates)));
    }

    pub fn profileCount(kind: u8) u8 {
        return clock_profile_impl.count(kind);
    }

    pub fn profileBind(clk: ?*FwClock) u16 {
        return clock_profile_impl.bind(clk);
    }

    pub fn profileToChip(module: Module, out_chip: ?*Module) u16 {
        return clock_profile_impl.toChip(module, out_chip);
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
    pub const pins = @import("internal/camera_pins.zig");
    pub fn xclkStart(frequency_hz: u32) u16 {
        return camera_xclk_impl.start(frequency_hz);
    }
    pub fn selectParallel() u16 {
        return camera_impl.selectParallel();
    }
    pub fn routeParallelPins() u16 {
        return camera_impl.routeParallelPins();
    }
    pub fn reset() u16 {
        return camera_impl.reset();
    }
    pub fn delayMs(ctx: ?*anyopaque, milliseconds: u32) void {
        camera_impl.delayMs(ctx, milliseconds);
    }
    pub fn i2cOps(out: ?*anyopaque) u16 {
        const dst: *camera_impl.I2cBusOps = @ptrCast(@alignCast(out orelse return vocab.Err.null_ptr));
        return camera_impl.i2cOps(dst);
    }
    pub fn getCeuConfig(mode: u8, frame_bytes_max: u32, out_config: ?*anyopaque) u16 {
        const out: *camera_mode_impl.BoardConfig = @ptrCast(@alignCast(out_config orelse return vocab.Err.null_ptr));
        return camera_mode_impl.get(mode, frame_bytes_max, out);
    }
};

pub const backdrop = struct {
    pub fn begin(rgb888: u32) u16 {
        return backdrop_impl.begin(rgb888);
    }

    pub fn set(rgb888: u32) u16 {
        return backdrop_impl.set(rgb888);
    }
};

pub const pdm = struct {
    pub const MicConfig = pdm_mic.Config;
    pub const ChannelCfg = pdm_mic.ChannelCfg;

    pub const mic1: u8 = 0;
    pub const mic2: u8 = 1;
    pub const mic_count: u8 = 2;

    pub fn micRoute() u16 {
        return pdm_pins_impl.routeAll();
    }

    pub fn micGetConfig(microphone: u8, out_config: ?*MicConfig) u16 {
        const out = out_config orelse return vocab.Err.null_ptr;
        return pdm_mic.get(microphone, out);
    }
};

pub const console_stream = struct {
    pub const IoStream = stream.IoStream;

    pub fn open(out: ?*IoStream) u16 {
        return console_stream_impl.bind(out);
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
        return gpt_profile_impl.timerToChip(index, out_chip);
    }

    pub fn pwmToChip(index: u8, out_chip: ?*u8) u16 {
        return gpt_profile_impl.pwmToChip(index, out_chip);
    }

    pub fn timerProfileBind(handle: ?*FwTimer) u16 {
        return gpt_profile_impl.bindTimer(handle);
    }

    pub fn pwmProfileBind(handle: ?*FwPwm) u16 {
        return gpt_profile_impl.bindPwm(handle);
    }

    pub fn timer() *const FwTimer {
        return gpt_profile_impl.timerHandle();
    }

    pub fn pwm() *const FwPwm {
        return gpt_profile_impl.pwmHandle();
    }
};

pub const internal = struct {
    pub const panel_pclka_mhz: u16 = 60;
    pub const panel_pll_nmul: u16 = 48;

    pub fn ethEswmBringUp(out_eswclk_hz: ?*u32) u16 {
        const out = out_eswclk_hz orelse return vocab.Err.null_ptr;
        return ethernet_impl.eswmBringUp(out);
    }

    pub fn ethEthaToConfig() u16 {
        return ethernet_impl.ethaToConfig();
    }
};

pub const leds = struct {
    pub const led1: u8 = 0;
    pub const led2: u8 = 1;
    pub const led3: u8 = 2;
    pub const count: u8 = 3;

    pub fn pin(led: u8, out_pin: *u16) u16 {
        return leds_impl.readPin(led, out_pin);
    }

    pub fn init(led: u8) u16 {
        return leds_impl.init(led);
    }

    pub fn on(led: u8) u16 {
        return leds_impl.on(led);
    }

    pub fn off(led: u8) u16 {
        return leds_impl.off(led);
    }

    pub fn set(led: u8, on_state: bool) u16 {
        return if (on_state) leds_impl.on(led) else leds_impl.off(led);
    }

    pub fn toggle(led: u8) u16 {
        return leds_impl.toggle(led);
    }
};

pub const switches = struct {
    pub const sw1: u8 = 0;
    pub const sw2: u8 = 1;
    pub const count: u8 = 2;

    pub fn attachIrq(sw: u8, cb: ?*const fn (?*anyopaque) void, ctx: ?*anyopaque) u16 {
        return switches_impl.attachIrq(sw, cb, ctx);
    }

    pub fn pin(sw: u8, out_pin: *u16) u16 {
        return switches_impl.readPin(sw, out_pin);
    }

    pub fn init(sw: u8) u16 {
        return switches_impl.init(sw);
    }

    pub fn read(sw: u8, out_pressed: *u8) u16 {
        return switches_impl.read(sw, out_pressed);
    }
};

pub const panel = struct {
    pub const glcdc_rgb888_pins: []const glcdc_pins.Entry = &glcdc_pins.rgb888;
    pub const glcdc_rgb666_pins: []const glcdc_pins.Entry = &glcdc_pins.rgb666;
    pub const glcdc_rgb565_pins: []const glcdc_pins.Entry = &glcdc_pins.rgb565;
    pub fn glcdcInit(fmt: u8) u16 {
        return glcdc_impl.init(fmt);
    }

    pub fn powerOn() u16 {
        return panel_impl.powerOn();
    }

    pub fn backlightInit(initial_on: bool) u16 {
        return panel_impl.backlightInit(initial_on);
    }

    pub fn backlightSet(on: bool) u16 {
        return panel_impl.backlight(on);
    }

    pub fn backlightBrightness(percent: u8) u16 {
        return panel_impl.backlightBrightness(percent);
    }

    pub fn mipiDsiInit() u16 {
        return mipi_panel_impl.init();
    }
};

pub const console = struct {
    pub fn init(baud: u32) u16 {
        return uart_console_impl.init(baud);
    }

    pub fn write(data: []const u8) u16 {
        return uart_console_impl.write(data);
    }

    pub fn read(out: []u8, out_len: *usize) u16 {
        return abi.ra8_board_uart_console_read(out.ptr, out.len, out_len);
    }

    pub fn flush() u16 {
        return uart_console_impl.flush();
    }
};

pub const io_expander = struct {
    pub fn setUsbhsDeviceMode() u16 {
        return io_expander_impl.setUsbhsDeviceMode();
    }

    pub fn setUsbhsHostMode() u16 {
        return io_expander_impl.setUsbhsHostMode();
    }

    pub fn applyProjectSw4Defaults() u16 {
        return io_expander_impl.applyProjectSw4Defaults();
    }

    pub fn applySw4(output_byte: u8) u16 {
        return io_expander_impl.applySw4(output_byte);
    }

    pub fn setOctospiActive() u16 {
        return io_expander_impl.setOctospiActive();
    }
};

pub const usb = struct {
    pub fn portInit(port: u32, role: u32) u16 {
        return usb_port_impl.init(port, role);
    }

    pub fn hsPowerSet(on: bool) u16 {
        return usbhs_impl.pwrSet(on);
    }

    pub fn hsDeviceInit() u16 {
        return usbhs_impl.deviceInit();
    }

    pub fn hsHostInit() u16 {
        return usbhs_impl.hostInit();
    }
};

pub const audio = struct {
    pub fn init(sample_rate_hz: u32, bit_depth: u8, channels: u8) u16 {
        return audio_impl.init(sample_rate_hz, bit_depth, channels);
    }

    pub fn playSampleBlock(buf: []const i16) u16 {
        return audio_impl.playSampleBlock(buf.ptr, @intCast(buf.len));
    }
};

pub const ethernet = struct {
    pub fn init() u16 {
        return ethernet_impl.init();
    }
};

pub const pins = struct {
    pub fn xspiInit() u16 {
        return xspi_pins_impl.init();
    }

    pub fn pmod2SpiInit() u16 {
        return pmod_pins_impl.init();
    }

    pub fn pmod2SpiCsSet(asserted: bool) u16 {
        return pmod_pins_impl.csSet(asserted);
    }

    pub fn sdhiInit() u16 {
        return sdhi_pins_impl.init();
    }

    pub fn arduinoPinInit(pin: u16, mode: u8) u16 {
        return arduino_impl.pinInit(pin, mode);
    }

    pub fn arduinoGpioWrite(pin: u16, level: u32) u16 {
        return arduino_impl.write(pin, level);
    }

    pub fn arduinoGpioRead(pin: u16, out_level: *u8) u16 {
        var level: u32 = 0;
        const err = arduino_impl.read(pin, &level);
        if (err != vocab.Err.ok) return err;
        out_level.* = @truncate(level);
        return vocab.Err.ok;
    }
};

/// Unified board bring-up (`RA8FW-2482`): initializes clocks, MSTP, LED1..3,
/// and 115200-baud UART console with interrupts left disabled.
pub fn tryInit() u16 {
    const cfg = bringup.Cfg{
        .console_baud = 115_200,
        .leds_mask = bringup.Leds.all,
        .enable_interrupts = false,
    };
    var rates: bringup.Rates = .{};
    return bringup.run(&cfg, &rates);
}

/// Infallible unified board initializer matching FPB-RA8E1/FPB-RA4T1/RA8P1.
pub fn init() void {
    _ = tryInit();
}

/// Unified timing helpers across all `ra8_board` packages (`RA8FW-2482`).
pub const time = struct {
    pub fn delayMs(milliseconds: u32) void {
        hal.ra8_delay_ms(milliseconds);
    }

    pub fn delayUs(microseconds: u32) void {
        // Approximate 1 us = 250 spin iterations at 1 GHz CM85 (4 cycles/iter).
        const iters = @as(u64, microseconds) * 250;
        const clamped: u32 = @intCast(@min(iters, @as(u64, 0xFFFF_FFFF)));
        busy_wait.spin(clamped);
    }

    pub fn delayCycles(cycles: u32) void {
        busy_wait.spin(cycles);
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
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "tryInit"));
    try std.testing.expect(@hasDecl(leds, "set"));
    try std.testing.expect(@hasDecl(time, "delayMs"));
    try std.testing.expect(@hasDecl(time, "delayUs"));
    try std.testing.expect(@hasDecl(time, "delayCycles"));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_board_ra8p1` (zero `export fn`, zero
//! `extern fn`). Mirrors the board namespaces exposed by `ra8_board_ek_ra8d2`
//! (`bringup`, `clock`, `shared_ram`, `info`, `leds`, `switches`, `console`,
//! `panel`, `audio`, `camera`, `usb`, `pins`, `time`, `hooks`, `rev1`) so
//! firmware applications importing `@import("ra8_board")` stay board-portable.

const bringup_mod = @import("internal/bringup.zig");
const hooks_mod = @import("internal/hooks.zig");
const impl = @import("ra8_board_ra8p1.zig");
const pins_mod = @import("internal/pins.zig");

pub const BoardHooks = hooks_mod.BoardHooks;
pub const identity = @import("internal/identity.zig");
pub const vocab = @import("internal/vocab.zig");
pub const workloads = @import("internal/workloads.zig");
pub const peripherals = @import("internal/rev1_peripherals.zig");

pub const BoardInfo = impl.BoardInfo;
pub const pmod1_sci_channel: u8 = pins_mod.Pmod.pmod1_sci_channel;

pub const abi = struct {
    pub const ra8_board_get_info = impl.getInfo;
    pub const ra8_board_bringup = impl.bringupRun;
    pub const ra8_board_clocks_init = impl.clocksInit;
    pub const ra8_board_shared_ram = impl.sharedRamGet;
    pub const ra8_board_led_pin = impl.ledPin;
    pub const ra8_board_led_init = impl.ledInit;
    pub const ra8_board_led_on = impl.ledOn;
    pub const ra8_board_led_off = impl.ledOff;
    pub const ra8_board_led_toggle = impl.ledToggle;
    pub const ra8_board_sw_pin = impl.swPin;
    pub const ra8_board_sw_init = impl.swInit;
    pub const ra8_board_sw_read = impl.swRead;
    pub const ra8_board_sw_attach_irq = impl.swAttachIrq;
    pub const ra8_board_uart_console_init = impl.consoleInit;
    pub const ra8_board_uart_console_write = impl.consoleWrite;
    pub const ra8_board_uart_console_read = impl.consoleRead;
    pub const ra8_board_uart_console_flush = impl.consoleFlush;
    pub const ra8_board_xspi_pins_init = impl.pinsXspiInit;
    pub const ra8_board_sdhi_pins_init = impl.pinsSdhiInit;
    pub const ra8_board_lcd_panel_power_on = impl.panelPowerOn;
    pub const ra8_board_backlight_init = impl.panelBacklightInit;
    pub const ra8_board_backlight_set = impl.panelBacklightSet;
    pub const ra8_board_glcdc_init = impl.panelGlcdcInit;
    pub const ra8_board_usb_port_init = impl.usbPortInit;
    pub const ra8_board_usbhs_device_init = impl.usbHsDeviceInit;
    pub const ra8_board_usbhs_host_init = impl.usbHsHostInit;
    pub fn ra8_board_set_hooks(next: ?*const BoardHooks) void {
        if (next) |ptr| hooks_mod.set(ptr.*) else hooks_mod.reset();
    }
    pub fn ra8_board_get_hooks(out: ?*BoardHooks) void {
        if (out) |ptr| ptr.* = hooks_mod.get();
    }
};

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

pub const bringup = struct {
    pub const Leds = bringup_mod.Leds;
    pub const Cfg = bringup_mod.Cfg;
    pub const Rates = bringup_mod.Rates;

    pub fn run(cfg: ?*const Cfg, out: ?*Rates) u16 {
        return impl.bringupRun(cfg, out);
    }
};

pub const clock = struct {
    pub const Rates = hooks_mod.ClockRates;
    pub const StandardRates = bringup_mod.StandardRates;

    pub fn init(out_rates: ?*Rates) u16 {
        return impl.clocksInit(out_rates);
    }

    pub fn getHz(clock_id: u8, out_hz: *u32) u16 {
        return impl.clockGetHz(clock_id, out_hz);
    }
};

pub const shared_ram = struct {
    pub const SharedRam = bringup_mod.SharedRam;
    pub const Window = bringup_mod.SharedRamWindow;

    pub fn get(out: *SharedRam) u16 {
        return impl.sharedRamGet(out);
    }
};

pub const info = struct {
    pub const Info = impl.BoardInfo;
    pub const BoardInfo = impl.BoardInfo;
    pub fn get(out: *impl.BoardInfo) u16 {
        return abi.ra8_board_get_info(out);
    }
};

pub const leds = struct {
    pub const led1: u8 = 0;
    pub const led2: u8 = 1;
    pub const led3: u8 = 2;
    pub const count: u8 = 3;

    pub fn pin(led: u8, out_pin: *u16) u16 {
        return abi.ra8_board_led_pin(led, out_pin);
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
    pub fn set(led: u8, on_state: bool) u16 {
        return if (on_state) abi.ra8_board_led_on(led) else abi.ra8_board_led_off(led);
    }
    pub fn toggle(led: u8) u16 {
        return abi.ra8_board_led_toggle(led);
    }
};

pub const switches = struct {
    pub const sw1: u8 = 0;
    pub const sw2: u8 = 1;
    pub const count: u8 = 2;

    pub fn pin(sw: u8, out_pin: *u16) u16 {
        return abi.ra8_board_sw_pin(sw, out_pin);
    }
    pub fn init(sw: u8) u16 {
        return abi.ra8_board_sw_init(sw);
    }
    pub fn read(sw: u8, out_pressed: *u8) u16 {
        return abi.ra8_board_sw_read(sw, out_pressed);
    }
    pub fn attachIrq(sw: u8, cb: hooks_mod.IsrHandler, ctx: ?*anyopaque) u16 {
        return abi.ra8_board_sw_attach_irq(sw, cb, ctx);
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

pub const panel = struct {
    pub fn glcdcInit(fmt: u8) u16 {
        return impl.panelGlcdcInit(fmt);
    }
    pub fn powerOn() u16 {
        return impl.panelPowerOn();
    }
    pub fn backlightInit(initial_on: bool) u16 {
        return impl.panelBacklightInit(initial_on);
    }
    pub fn backlightSet(on: bool) u16 {
        return impl.panelBacklightSet(on);
    }
    pub fn mipiDsiInit() u16 {
        return impl.panelMipiDsiInit();
    }
};

pub const audio = struct {
    pub fn init(sample_rate_hz: u32, bit_depth: u8, channels: u8) u16 {
        return impl.audioInit(sample_rate_hz, bit_depth, channels);
    }
    pub fn playSampleBlock(buf: []const i16) u16 {
        return impl.audioPlaySampleBlock(buf);
    }
    pub fn pdmRoute() u16 {
        return impl.audioPdmRoute();
    }
};

pub const camera = struct {
    pub const pins = pins_mod.Camera;

    pub fn routePins() u16 {
        return impl.cameraRoutePins();
    }
    pub fn reset() u16 {
        return impl.cameraReset();
    }
    pub fn init(out_status: ?*peripherals.Status) u16 {
        return impl.cameraInit(out_status);
    }
    pub fn delayMs(ctx: ?*anyopaque, milliseconds: u32) void {
        _ = ctx;
        impl.delayMs(milliseconds);
    }
};

pub const usb = struct {
    pub const Port = struct {
        pub const fs: u32 = 0;
        pub const hs: u32 = 1;
    };
    pub const Role = struct {
        pub const device: u32 = 0;
        pub const host: u32 = 1;
    };

    pub fn portInit(port: u32, role: u32) u16 {
        return impl.usbPortInit(port, role);
    }
    pub fn hsPowerSet(on: bool) u16 {
        return impl.usbHsPowerSet(on);
    }
    pub fn hsDeviceInit() u16 {
        return impl.usbHsDeviceInit();
    }
    pub fn hsHostInit() u16 {
        return impl.usbHsHostInit();
    }
};

/// Board pinmux tables and peripheral pin-routing helpers matching `ra8_board_ek_ra8d2`.
pub const pins = struct {
    pub const vocab = pins_mod.vocab;
    pub const Psel = pins_mod.Psel;
    pub const PinRoute = pins_mod.PinRoute;
    pub const Led = pins_mod.Led;
    pub const Sw = pins_mod.Sw;
    pub const SwIrq = pins_mod.SwIrq;
    pub const SwEvent = pins_mod.SwEvent;
    pub const VcomUart = pins_mod.VcomUart;
    pub const I2c = pins_mod.I2c;
    pub const Spi = pins_mod.Spi;
    pub const Sdhi = pins_mod.Sdhi;
    pub const Ospi = pins_mod.Ospi;
    pub const Sdram = pins_mod.Sdram;
    pub const Usb = pins_mod.Usb;
    pub const Canfd = pins_mod.Canfd;
    pub const Display = pins_mod.Display;
    pub const Audio = pins_mod.Audio;
    pub const Camera = pins_mod.Camera;
    pub const Arduino = pins_mod.Arduino;
    pub const Pmod = pins_mod.Pmod;

    pub const ledPin = pins_mod.ledPin;
    pub const swPin = pins_mod.swPin;
    pub const swIrqNum = pins_mod.swIrqNum;
    pub const swEvent = pins_mod.swEvent;
    pub const pressed = pins_mod.pressed;

    pub fn xspiInit() u16 {
        return impl.pinsXspiInit();
    }
    pub fn sdramInit() u16 {
        return impl.pinsSdramInit();
    }
    pub fn sdhiInit() u16 {
        return impl.pinsSdhiInit();
    }
    pub fn i2cInit() u16 {
        return impl.pinsI2cInit();
    }
    pub fn spiInit() u16 {
        return impl.pinsSpiInit();
    }
    pub fn canfdInit() u16 {
        return impl.pinsCanfdInit();
    }
    pub fn pmod2SpiInit() u16 {
        return impl.pinsPmod2SpiInit();
    }
    pub fn pmod2SpiCsSet(asserted: bool) u16 {
        return impl.pinsPmod2SpiCsSet(asserted);
    }
    pub fn arduinoPinInit(pin: u16, mode: u8) u16 {
        return impl.pinsArduinoPinInit(pin, mode);
    }
    pub fn arduinoGpioWrite(pin: u16, level: u32) u16 {
        return impl.pinsArduinoWrite(pin, level);
    }
    pub fn arduinoGpioRead(pin: u16, out_level: *u8) u16 {
        return impl.pinsArduinoRead(pin, out_level);
    }
};

/// Unified board bring-up (`RA8FW-2482`, `RA8FW-2700`): initializes clocks,
/// MSTP, LED1..3, and 115200-baud UART console with interrupts disabled.
pub fn tryInit() u16 {
    const cfg = bringup.Cfg{
        .console_baud = 115_200,
        .leds_mask = bringup.Leds.all,
        .enable_interrupts = false,
    };
    var rates: bringup.Rates = .{};
    return bringup.run(&cfg, &rates);
}

/// Infallible unified board initializer matching EK-RA8D2/FPB-RA8E1/FPB-RA4T1.
pub fn init() void {
    _ = tryInit();
}

/// Unified timing helpers across all `ra8_board` packages (`RA8FW-2482`).
pub const time = struct {
    pub fn delayCycles(cycles: u32) void {
        impl.delayCycles(cycles);
    }
    pub fn delayUs(microseconds: u32) void {
        impl.delayUs(microseconds);
    }
    pub fn delayMs(milliseconds: u32) void {
        impl.delayMs(milliseconds);
    }
};

/// Rev 1.1 board peripheral initializers backed by concrete `ra8_hal` ops.
pub const rev1 = struct {
    pub const Mask = peripherals.Mask;
    pub const Status = peripherals.Status;
    pub fn initAll(out_status: *Status) u16 {
        return peripherals.initMask(impl.rev1Ops(), Mask.all, out_status);
    }
    pub fn initMask(mask: u32, out_status: *Status) u16 {
        return peripherals.initMask(impl.rev1Ops(), mask, out_status);
    }
    pub fn initSdram(out_status: *Status) u16 {
        return peripherals.initSdram(impl.rev1Ops(), out_status);
    }
    pub fn initOspi(out_status: *Status) u16 {
        return peripherals.initOspi(impl.rev1Ops(), out_status);
    }
    pub fn initDisplay(out_status: *Status, backlight_on: bool) u16 {
        return peripherals.initDisplay(impl.rev1Ops(), out_status, backlight_on);
    }
    pub fn initAudio(out_status: *Status) u16 {
        return peripherals.initAudio(impl.rev1Ops(), out_status);
    }
    pub fn initCamera(out_status: *Status) u16 {
        return peripherals.initCamera(impl.rev1Ops(), out_status);
    }
    pub fn initPmic(out_status: *Status) u16 {
        return peripherals.initPmic(impl.rev1Ops(), out_status);
    }
};

test "ra8_board_ra8p1 exposes unified board namespaces matching ra8_board_ek_ra8d2" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "abi"));
    try std.testing.expect(@hasDecl(@This(), "BoardHooks"));
    try std.testing.expect(@hasDecl(@This(), "hooks"));
    try std.testing.expect(@hasDecl(@This(), "bringup"));
    try std.testing.expect(@hasDecl(@This(), "clock"));
    try std.testing.expect(@hasDecl(@This(), "shared_ram"));
    try std.testing.expect(@hasDecl(@This(), "info"));
    try std.testing.expect(@hasDecl(@This(), "leds"));
    try std.testing.expect(@hasDecl(@This(), "switches"));
    try std.testing.expect(@hasDecl(@This(), "console"));
    try std.testing.expect(@hasDecl(@This(), "panel"));
    try std.testing.expect(@hasDecl(@This(), "audio"));
    try std.testing.expect(@hasDecl(@This(), "camera"));
    try std.testing.expect(@hasDecl(@This(), "usb"));
    try std.testing.expect(@hasDecl(@This(), "pins"));
    try std.testing.expect(@hasDecl(@This(), "time"));
    try std.testing.expect(@hasDecl(@This(), "rev1"));
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "tryInit"));

    try std.testing.expect(@hasDecl(bringup, "run"));
    try std.testing.expect(@hasDecl(clock, "init"));
    try std.testing.expect(@hasDecl(shared_ram, "get"));
    try std.testing.expect(@hasDecl(leds, "init"));
    try std.testing.expect(@hasDecl(leds, "set"));
    try std.testing.expect(@hasDecl(switches, "read"));
    try std.testing.expect(@hasDecl(console, "write"));
    try std.testing.expect(@hasDecl(panel, "glcdcInit"));
    try std.testing.expect(@hasDecl(panel, "powerOn"));
    try std.testing.expect(@hasDecl(panel, "backlightInit"));
    try std.testing.expect(@hasDecl(panel, "backlightSet"));
    try std.testing.expect(@hasDecl(panel, "mipiDsiInit"));
    try std.testing.expect(@hasDecl(audio, "init"));
    try std.testing.expect(@hasDecl(audio, "playSampleBlock"));
    try std.testing.expect(@hasDecl(camera, "routePins"));
    try std.testing.expect(@hasDecl(camera, "reset"));
    try std.testing.expect(@hasDecl(usb, "portInit"));
    try std.testing.expect(@hasDecl(usb, "hsPowerSet"));
    try std.testing.expect(@hasDecl(usb, "hsDeviceInit"));
    try std.testing.expect(@hasDecl(usb, "hsHostInit"));
    try std.testing.expect(@hasDecl(pins, "xspiInit"));
    try std.testing.expect(@hasDecl(pins, "sdhiInit"));
    try std.testing.expect(@hasDecl(pins, "pmod2SpiInit"));
    try std.testing.expect(@hasDecl(pins, "pmod2SpiCsSet"));
    try std.testing.expect(@hasDecl(pins, "arduinoPinInit"));
    try std.testing.expect(@hasDecl(pins, "arduinoGpioWrite"));
    try std.testing.expect(@hasDecl(pins, "arduinoGpioRead"));
    try std.testing.expect(@hasDecl(time, "delayMs"));
    try std.testing.expect(@hasDecl(time, "delayUs"));
    try std.testing.expect(@hasDecl(time, "delayCycles"));
    try std.testing.expect(@hasDecl(rev1, "initAll"));
}

test "ra8_board_ra8p1 high-level namespaces exercise bringup, rev1, panel, audio, camera, usb, and pins on host" {
    const std = @import("std");
    hooks.reset();
    defer hooks.reset();

    var rates = bringup.Rates{};
    const cfg = bringup.Cfg{
        .console_baud = 0,
        .leds_mask = bringup.Leds.all,
        .enable_interrupts = false,
    };
    try std.testing.expectEqual(vocab.Err.ok, bringup.run(&cfg, &rates));
    try std.testing.expectEqual(clock.StandardRates.cpuclk0_hz, rates.cpuclk0_hz);
    try std.testing.expectEqual(clock.StandardRates.pclka_hz, rates.pclka_hz);

    var sram = shared_ram.SharedRam{};
    try std.testing.expectEqual(vocab.Err.ok, shared_ram.get(&sram));
    try std.testing.expectEqual(shared_ram.Window.base, @intFromPtr(sram.base.?));
    try std.testing.expectEqual(shared_ram.Window.size_bytes, sram.size_bytes);

    var st = rev1.Status{};
    try std.testing.expectEqual(vocab.Err.ok, rev1.initAll(&st));
    try std.testing.expectEqual(rev1.Mask.all, st.initialized_mask);

    try std.testing.expectEqual(vocab.Err.ok, panel.powerOn());
    try std.testing.expectEqual(vocab.Err.ok, panel.backlightInit(true));
    try std.testing.expectEqual(vocab.Err.ok, panel.backlightSet(false));
    try std.testing.expectEqual(vocab.Err.ok, panel.glcdcInit(0));
    try std.testing.expectEqual(vocab.Err.ok, panel.mipiDsiInit());

    try std.testing.expectEqual(vocab.Err.invalid_arg, audio.init(0, 16, 2));
    try std.testing.expectEqual(vocab.Err.ok, audio.init(48_000, 16, 2));
    const samples = [_]i16{ 0, 1024, -1024, 0 };
    try std.testing.expectEqual(vocab.Err.ok, audio.playSampleBlock(&samples));
    try std.testing.expectEqual(vocab.Err.ok, audio.pdmRoute());

    try std.testing.expectEqual(vocab.Err.ok, camera.routePins());
    try std.testing.expectEqual(vocab.Err.ok, camera.reset());
    try std.testing.expectEqual(vocab.Err.ok, camera.init(null));

    try std.testing.expectEqual(vocab.Err.invalid_arg, usb.portInit(2, usb.Role.device));
    try std.testing.expectEqual(vocab.Err.invalid_arg, usb.portInit(usb.Port.fs, 2));
    try std.testing.expectEqual(vocab.Err.ok, usb.portInit(usb.Port.fs, usb.Role.device));
    try std.testing.expectEqual(vocab.Err.ok, usb.portInit(usb.Port.hs, usb.Role.device));
    try std.testing.expectEqual(vocab.Err.ok, usb.hsHostInit());

    try std.testing.expectEqual(vocab.Err.ok, pins.xspiInit());
    try std.testing.expectEqual(vocab.Err.ok, pins.sdramInit());
    try std.testing.expectEqual(vocab.Err.ok, pins.sdhiInit());
    try std.testing.expectEqual(vocab.Err.ok, pins.i2cInit());
    try std.testing.expectEqual(vocab.Err.ok, pins.spiInit());
    try std.testing.expectEqual(vocab.Err.ok, pins.canfdInit());
    try std.testing.expectEqual(vocab.Err.ok, pins.pmod2SpiInit());
    try std.testing.expectEqual(vocab.Err.ok, pins.pmod2SpiCsSet(true));
    try std.testing.expectEqual(vocab.Err.ok, pins.arduinoPinInit(pins.Arduino.d6, vocab.Arduino.mode_output));
    try std.testing.expectEqual(vocab.Err.invalid_arg, pins.arduinoPinInit(pins.Arduino.d6, 99));
    try std.testing.expectEqual(vocab.Err.ok, pins.arduinoGpioWrite(pins.Arduino.d6, 1));
    var lvl: u8 = 0;
    try std.testing.expectEqual(vocab.Err.ok, pins.arduinoGpioRead(pins.Arduino.d6, &lvl));
}

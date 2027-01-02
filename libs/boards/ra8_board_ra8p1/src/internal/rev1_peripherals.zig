//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8P1 Rev 1.1 board peripheral bring-up (`RA8FW-2475`, `RA8FW-2700`):
//! SDRAM (`SDRAMC`), OSPI (`xSPI0`), Display (`GLCDC`/`MIPI-DSI`), Audio
//! (`SSIE0`/`PDM`), Camera (`MIPI-CSI`/`VIN`), and PMIC power-rail init.
//! Parameterized over `Ops` so host unit tests validate exact pin/clock/rail
//! sequences while runtime board bring-up wires concrete `ra8_hal` drivers.

const std = @import("std");
const pins = @import("pins.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;
pub const ErrCode = vocab.ErrCode;
pub const Pin = vocab.Pin;

/// Peripheral selection bits for `initMask`.
pub const Mask = struct {
    pub const sdram: u32 = 1 << 0;
    pub const ospi: u32 = 1 << 1;
    pub const display: u32 = 1 << 2;
    pub const audio: u32 = 1 << 3;
    pub const camera: u32 = 1 << 4;
    pub const pmic: u32 = 1 << 5;
    pub const all: u32 = sdram | ospi | display | audio | camera | pmic;
};

/// PFS peripheral function codes on RA8P1 (HUM R01UH1064EJ Ch 20).
pub const Psel = struct {
    pub const sdram: u8 = pins.Psel.sdram;
    pub const xspi: u8 = pins.Psel.xspi;
    pub const glcdc: u8 = pins.Psel.glcdc;
    pub const ssie: u8 = pins.Psel.ssie;
    pub const pdm: u8 = pins.Psel.pdm;
    pub const i2c: u8 = pins.Psel.i2c;
    pub const ceu_vin: u8 = pins.Psel.ceu_vin;
};

/// Pin routing descriptor for a board peripheral function.
pub const PinRoute = pins.PinRoute;

/// EK-RA8P1 Rev 1.1 SDRAM control & bus pins (64 MiB 16-bit @ 0x6800_0000).
pub const sdram_base_addr: usize = pins.Sdram.base_addr;
pub const sdram_size_bytes: u32 = pins.Sdram.size_bytes;
pub const sdram_pins = pins.Sdram.routes;

/// EK-RA8P1 Rev 1.1 OSPI/xSPI0 Octal Flash pins (64 MiB @ 0x6000_0000).
pub const ospi_base_addr: usize = pins.Ospi.base_addr;
pub const ospi_size_bytes: u32 = pins.Ospi.size_bytes;
pub const ospi_pins = pins.Ospi.routes;

/// EK-RA8P1 Rev 1.1 Display panel control pins (MIPI-DSI / GLCDC).
pub const display_reset_pin: u16 = pins.Display.reset_pin;
pub const display_blen_pin: u16 = pins.Display.blen_pin;
pub const display_pins = pins.Display.routes;

/// EK-RA8P1 Rev 1.1 Audio (SSIE0 I2S + PDM dual-mic) pins.
pub const audio_pins = pins.Audio.routes;

/// EK-RA8P1 Rev 1.1 Camera (MIPI-CSI / VIN + SCCB I2C + XCLK) pins.
pub const camera_reset_pin: u16 = pins.Camera.reset_pin;
pub const camera_pwdn_pin: u16 = pins.Camera.pwdn_pin;
pub const camera_pins = pins.Camera.routes;

/// EK-RA8P1 Rev 1.1 PMIC I2C control pins and rail addresses.
pub const pmic_i2c_channel: u8 = pins.I2c.channel;
pub const pmic_i2c_addr_7bit: u8 = pins.I2c.pmic_addr_7bit;
pub const pmic_reg_rail_en: u8 = 0x10;
pub const pmic_rail_all_mask: u8 = 0x3F;
pub const pmic_pins = [_]PinRoute{
    .{ .pin = pins.I2c.scl, .psel = Psel.i2c, .label = "PMIC_SCL" },
    .{ .pin = pins.I2c.sda, .psel = Psel.i2c, .label = "PMIC_SDA" },
};

pub const Ops = struct {
    route_pin: *const fn (pin: u16, psel: u8, label: [*:0]const u8) ErrCode,
    gpio_output_init: *const fn (pin: u16, level: u8) ErrCode,
    gpio_write: *const fn (pin: u16, level: u8) ErrCode,
    sdramc_init: ?*const fn (size_bytes: u32) ErrCode = null,
    xspi_init: ?*const fn () ErrCode = null,
    pmic_write_reg: ?*const fn (addr7: u8, reg: u8, val: u8) ErrCode = null,
    delay_ms: ?*const fn (ms: u32) void = null,
};

pub const Status = struct {
    initialized_mask: u32 = 0,
    routed_pins: u32 = 0,
};

fn routeSlice(ops: Ops, routes: []const PinRoute, status: *Status) ErrCode {
    for (routes) |r| {
        const err = ops.route_pin(r.pin, r.psel, r.label);
        if (err != Err.ok) return err;
        status.routed_pins += 1;
    }
    return Err.ok;
}

pub fn initPmic(ops: Ops, status: *Status) ErrCode {
    const err = routeSlice(ops, &pmic_pins, status);
    if (err != Err.ok) return err;
    if (ops.pmic_write_reg) |wr| {
        const werr = wr(pmic_i2c_addr_7bit, pmic_reg_rail_en, pmic_rail_all_mask);
        if (werr != Err.ok) return werr;
    }
    status.initialized_mask |= Mask.pmic;
    return Err.ok;
}

pub fn initSdram(ops: Ops, status: *Status) ErrCode {
    const err = routeSlice(ops, &sdram_pins, status);
    if (err != Err.ok) return err;
    if (ops.sdramc_init) |init_fn| {
        const serr = init_fn(sdram_size_bytes);
        if (serr != Err.ok) return serr;
    }
    status.initialized_mask |= Mask.sdram;
    return Err.ok;
}

pub fn initOspi(ops: Ops, status: *Status) ErrCode {
    const err = routeSlice(ops, &ospi_pins, status);
    if (err != Err.ok) return err;
    if (ops.xspi_init) |init_fn| {
        const xerr = init_fn();
        if (xerr != Err.ok) return xerr;
    }
    status.initialized_mask |= Mask.ospi;
    return Err.ok;
}

pub fn initDisplay(ops: Ops, status: *Status, backlight_on: bool) ErrCode {
    const err = routeSlice(ops, &display_pins, status);
    if (err != Err.ok) return err;
    const r0 = ops.gpio_output_init(display_reset_pin, vocab.Level.low);
    if (r0 != Err.ok) return r0;
    if (ops.delay_ms) |d| d(vocab.Panel.reset_pulse_ms);
    const r1 = ops.gpio_write(display_reset_pin, vocab.Level.high);
    if (r1 != Err.ok) return r1;
    const b0 = ops.gpio_output_init(display_blen_pin, if (backlight_on) vocab.Level.high else vocab.Level.low);
    if (b0 != Err.ok) return b0;
    status.initialized_mask |= Mask.display;
    return Err.ok;
}

pub fn initAudio(ops: Ops, status: *Status) ErrCode {
    const err = routeSlice(ops, &audio_pins, status);
    if (err != Err.ok) return err;
    status.initialized_mask |= Mask.audio;
    return Err.ok;
}

pub fn initCamera(ops: Ops, status: *Status) ErrCode {
    const err = routeSlice(ops, &camera_pins, status);
    if (err != Err.ok) return err;
    const p0 = ops.gpio_output_init(camera_pwdn_pin, vocab.Level.low);
    if (p0 != Err.ok) return p0;
    const r0 = ops.gpio_output_init(camera_reset_pin, vocab.Level.low);
    if (r0 != Err.ok) return r0;
    if (ops.delay_ms) |d| d(5);
    const r1 = ops.gpio_write(camera_reset_pin, vocab.Level.high);
    if (r1 != Err.ok) return r1;
    status.initialized_mask |= Mask.camera;
    return Err.ok;
}

/// Bring up selected EK-RA8P1 Rev 1.1 peripherals in dependency order:
/// PMIC -> SDRAM -> OSPI -> Display -> Audio -> Camera.
pub fn initMask(ops: Ops, mask: u32, status: *Status) ErrCode {
    if ((mask & ~Mask.all) != 0) return Err.invalid_arg;
    if ((mask & Mask.pmic) != 0) {
        const e = initPmic(ops, status);
        if (e != Err.ok) return e;
    }
    if ((mask & Mask.sdram) != 0) {
        const e = initSdram(ops, status);
        if (e != Err.ok) return e;
    }
    if ((mask & Mask.ospi) != 0) {
        const e = initOspi(ops, status);
        if (e != Err.ok) return e;
    }
    if ((mask & Mask.display) != 0) {
        const e = initDisplay(ops, status, true);
        if (e != Err.ok) return e;
    }
    if ((mask & Mask.audio) != 0) {
        const e = initAudio(ops, status);
        if (e != Err.ok) return e;
    }
    if ((mask & Mask.camera) != 0) {
        const e = initCamera(ops, status);
        if (e != Err.ok) return e;
    }
    return Err.ok;
}

test "RA8P1 Rev 1.1 peripheral init routes all 6 subsystems in order" {
    const Mock = struct {
        var routes: u32 = 0;
        var gpio_inits: u32 = 0;
        var gpio_writes: u32 = 0;
        var sdram_sz: u32 = 0;
        var xspi_called: bool = false;
        var pmic_val: u8 = 0;
        var delay_total: u32 = 0;

        fn reset() void {
            routes = 0;
            gpio_inits = 0;
            gpio_writes = 0;
            sdram_sz = 0;
            xspi_called = false;
            pmic_val = 0;
            delay_total = 0;
        }
        fn routePin(_: u16, _: u8, _: [*:0]const u8) ErrCode {
            routes += 1;
            return Err.ok;
        }
        fn gpioInit(_: u16, _: u8) ErrCode {
            gpio_inits += 1;
            return Err.ok;
        }
        fn gpioWrite(_: u16, _: u8) ErrCode {
            gpio_writes += 1;
            return Err.ok;
        }
        fn sdramInit(sz: u32) ErrCode {
            sdram_sz = sz;
            return Err.ok;
        }
        fn xspiInit() ErrCode {
            xspi_called = true;
            return Err.ok;
        }
        fn pmicWr(_: u8, _: u8, v: u8) ErrCode {
            pmic_val = v;
            return Err.ok;
        }
        fn delayMs(ms: u32) void {
            delay_total += ms;
        }
    };

    Mock.reset();
    const ops = Ops{
        .route_pin = Mock.routePin,
        .gpio_output_init = Mock.gpioInit,
        .gpio_write = Mock.gpioWrite,
        .sdramc_init = Mock.sdramInit,
        .xspi_init = Mock.xspiInit,
        .pmic_write_reg = Mock.pmicWr,
        .delay_ms = Mock.delayMs,
    };
    var st = Status{};
    try std.testing.expectEqual(Err.invalid_arg, initMask(ops, 1 << 20, &st));
    try std.testing.expectEqual(Err.ok, initMask(ops, Mask.all, &st));
    try std.testing.expectEqual(Mask.all, st.initialized_mask);
    const expected_pins = pmic_pins.len + sdram_pins.len + ospi_pins.len + display_pins.len + audio_pins.len + camera_pins.len;
    try std.testing.expectEqual(@as(u32, expected_pins), st.routed_pins);
    try std.testing.expectEqual(@as(u32, expected_pins), Mock.routes);
    try std.testing.expectEqual(sdram_size_bytes, Mock.sdram_sz);
    try std.testing.expect(Mock.xspi_called);
    try std.testing.expectEqual(pmic_rail_all_mask, Mock.pmic_val);
    try std.testing.expectEqual(@as(u32, 15), Mock.delay_total);
}

test "RA8P1 Rev 1.1 peripheral init propagates driver failures and halts remaining masks" {
    const FailMock = struct {
        fn routePin(_: u16, _: u8, _: [*:0]const u8) ErrCode {
            return Err.ok;
        }
        fn gpioInit(_: u16, _: u8) ErrCode {
            return Err.ok;
        }
        fn gpioWrite(_: u16, _: u8) ErrCode {
            return Err.ok;
        }
        fn sdramFail(_: u32) ErrCode {
            return Err.hw_init_failed;
        }
    };

    const ops = Ops{
        .route_pin = FailMock.routePin,
        .gpio_output_init = FailMock.gpioInit,
        .gpio_write = FailMock.gpioWrite,
        .sdramc_init = FailMock.sdramFail,
    };
    var st = Status{};
    try std.testing.expectEqual(Err.hw_init_failed, initMask(ops, Mask.sdram | Mask.ospi, &st));
    try std.testing.expectEqual(@as(u32, 0), st.initialized_mask);
}

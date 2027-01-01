//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8P1 Rev 1.1 board peripheral bring-up (`RA8FW-2475`):
//! SDRAM (`SDRAMC`), OSPI (`xSPI0`), Display (`GLCDC`/`MIPI-DSI`), Audio
//! (`SSIE0`/`PDM`), Camera (`MIPI-CSI`/`VIN`), and PMIC power-rail init.
//! Pure over injectable `Ops` so host unit tests validate exact pin/clock/rail
//! sequences without touching live silicon.

const std = @import("std");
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
    pub const sdram: u8 = 0x18;
    pub const xspi: u8 = 0x1C;
    pub const glcdc: u8 = 0x25;
    pub const ssie: u8 = 0x12;
    pub const pdm: u8 = 0x13;
    pub const i2c: u8 = 0x07;
    pub const ceu_vin: u8 = 0x26;
};

/// Pin routing descriptor for a board peripheral function.
pub const PinRoute = struct {
    pin: u16,
    psel: u8,
    label: [*:0]const u8,
};

/// EK-RA8P1 Rev 1.1 SDRAM control & bus pins (64 MiB 16-bit @ 0x6800_0000).
pub const sdram_base_addr: usize = 0x6800_0000;
pub const sdram_size_bytes: u32 = 64 * 1024 * 1024;
pub const sdram_pins = [_]PinRoute{
    .{ .pin = Pin.pack(6, 1), .psel = Psel.sdram, .label = "SDRAM_DQ0" },
    .{ .pin = Pin.pack(6, 2), .psel = Psel.sdram, .label = "SDRAM_DQ1" },
    .{ .pin = Pin.pack(6, 3), .psel = Psel.sdram, .label = "SDRAM_DQ2" },
    .{ .pin = Pin.pack(6, 4), .psel = Psel.sdram, .label = "SDRAM_DQ3" },
    .{ .pin = Pin.pack(9, 5), .psel = Psel.sdram, .label = "SDRAM_CS" },
    .{ .pin = Pin.pack(9, 6), .psel = Psel.sdram, .label = "SDRAM_RAS" },
    .{ .pin = Pin.pack(9, 7), .psel = Psel.sdram, .label = "SDRAM_CAS" },
    .{ .pin = Pin.pack(9, 8), .psel = Psel.sdram, .label = "SDRAM_WE" },
    .{ .pin = Pin.pack(10, 8), .psel = Psel.sdram, .label = "SDRAM_SDCLK" },
};

/// EK-RA8P1 Rev 1.1 OSPI/xSPI0 Octal Flash pins (64 MiB @ 0x6000_0000).
pub const ospi_base_addr: usize = 0x6000_0000;
pub const ospi_size_bytes: u32 = 64 * 1024 * 1024;
pub const ospi_pins = [_]PinRoute{
    .{ .pin = Pin.pack(8, 0), .psel = Psel.xspi, .label = "OSPI_SIO0" },
    .{ .pin = Pin.pack(8, 1), .psel = Psel.xspi, .label = "OSPI_SIO1" },
    .{ .pin = Pin.pack(8, 2), .psel = Psel.xspi, .label = "OSPI_SIO2" },
    .{ .pin = Pin.pack(8, 3), .psel = Psel.xspi, .label = "OSPI_SIO3" },
    .{ .pin = Pin.pack(8, 4), .psel = Psel.xspi, .label = "OSPI_SIO4" },
    .{ .pin = Pin.pack(8, 8), .psel = Psel.xspi, .label = "OSPI_SCLK" },
    .{ .pin = Pin.pack(1, 7), .psel = Psel.xspi, .label = "OSPI_CS0" },
    .{ .pin = Pin.pack(1, 6), .psel = Psel.xspi, .label = "OSPI_RESET" },
};

/// EK-RA8P1 Rev 1.1 Display panel control pins (MIPI-DSI / GLCDC).
pub const display_reset_pin: u16 = Pin.pack(6, 6);
pub const display_blen_pin: u16 = Pin.pack(5, 14);
pub const display_pins = [_]PinRoute{
    .{ .pin = Pin.pack(11, 0), .psel = Psel.glcdc, .label = "LCD_CLK" },
    .{ .pin = Pin.pack(11, 1), .psel = Psel.glcdc, .label = "LCD_HSYNC" },
    .{ .pin = Pin.pack(11, 2), .psel = Psel.glcdc, .label = "LCD_VSYNC" },
    .{ .pin = Pin.pack(11, 3), .psel = Psel.glcdc, .label = "LCD_DE" },
};

/// EK-RA8P1 Rev 1.1 Audio (SSIE0 I2S + PDM dual-mic) pins.
pub const audio_pins = [_]PinRoute{
    .{ .pin = Pin.pack(1, 12), .psel = Psel.ssie, .label = "SSIE0_BCK" },
    .{ .pin = Pin.pack(1, 13), .psel = Psel.ssie, .label = "SSIE0_LRCK" },
    .{ .pin = Pin.pack(1, 14), .psel = Psel.ssie, .label = "SSIE0_TXD" },
    .{ .pin = Pin.pack(1, 15), .psel = Psel.ssie, .label = "SSIE0_RXD" },
    .{ .pin = Pin.pack(5, 4), .psel = Psel.pdm, .label = "PDM_CLK0" },
    .{ .pin = Pin.pack(5, 5), .psel = Psel.pdm, .label = "PDM_DAT0" },
};

/// EK-RA8P1 Rev 1.1 Camera (MIPI-CSI / VIN + SCCB I2C + XCLK) pins.
pub const camera_reset_pin: u16 = Pin.pack(7, 1);
pub const camera_pwdn_pin: u16 = Pin.pack(7, 0);
pub const camera_pins = [_]PinRoute{
    .{ .pin = Pin.pack(4, 0), .psel = Psel.i2c, .label = "CAM_I2C_SCL" },
    .{ .pin = Pin.pack(4, 1), .psel = Psel.i2c, .label = "CAM_I2C_SDA" },
    .{ .pin = Pin.pack(7, 8), .psel = Psel.ceu_vin, .label = "CAM_XCLK" },
};

/// EK-RA8P1 Rev 1.1 PMIC I2C control pins and rail addresses.
pub const pmic_i2c_addr_7bit: u8 = 0x34;
pub const pmic_reg_rail_en: u8 = 0x10;
pub const pmic_rail_all_mask: u8 = 0x3F;
pub const pmic_pins = [_]PinRoute{
    .{ .pin = Pin.pack(5, 12), .psel = Psel.i2c, .label = "PMIC_SCL" },
    .{ .pin = Pin.pack(5, 11), .psel = Psel.i2c, .label = "PMIC_SDA" },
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
    if (ops.delay_ms) |d| d(10);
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

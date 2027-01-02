//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8P1 board-coordinate pinmux alias tables (R7KA8P1KFLCAC, chip HUM
//! R01UH1064EJ Ch 20 "I/O Ports"): LEDs, user switches, VCOM UART, I2C, SPI,
//! SDHI, OSPI/xSPI0, SDRAM, USBFS/USBHS, CANFD, GLCDC/MIPI-DSI, SSIE/PDM,
//! MIPI-CSI/VIN, Arduino header, and Pmod1/Pmod2 connectors.

const std = @import("std");

/// Re-exported so a test rooted at this file reaches the shared vocabulary
/// without pulling `vocab.zig` into a second module of the same binary.
pub const vocab = @import("vocab.zig");

const Pin = vocab.Pin;

/// PFS peripheral function select (PSEL) codes on RA8P1 (HUM R01UH1064EJ Ch 20).
pub const Psel = struct {
    pub const gpt: u8 = 0x03;
    pub const sci_async: u8 = 0x04;
    pub const spi: u8 = 0x06;
    pub const i2c: u8 = 0x07;
    pub const canfd: u8 = 0x10;
    pub const ssie: u8 = 0x12;
    pub const pdm: u8 = 0x13;
    pub const usb_fs: u8 = 0x13;
    pub const usb_hs: u8 = 0x13;
    pub const sdhi: u8 = 0x15;
    pub const sdram: u8 = 0x18;
    pub const xspi: u8 = 0x1C;
    pub const glcdc: u8 = 0x25;
    pub const ceu_vin: u8 = 0x26;
};

/// Single pinmux route entry pairing a packed `(port, pin)` with its PSEL code
/// and owner label.
pub const PinRoute = struct {
    pin: u16,
    psel: u8,
    label: [*:0]const u8,
};

/// `ra8_board_led_id_t` ordinals.
pub const Led = struct {
    pub const led1: u8 = 0;
    pub const led2: u8 = 1;
    pub const led3: u8 = 2;
    pub const count: u8 = 3;

    pub const pin_led1: u16 = Pin.pack(6, 0);
    pub const pin_led2: u16 = Pin.pack(3, 3);
    pub const pin_led3: u16 = Pin.pack(10, 7);
};

/// `ra8_board_sw_id_t` ordinals.
pub const Sw = struct {
    pub const sw1: u8 = 0;
    pub const sw2: u8 = 1;
    pub const count: u8 = 2;

    pub const pin_sw1: u16 = Pin.pack(0, 9);
    pub const pin_sw2: u16 = Pin.pack(0, 8);
};

/// ICU IRQ channels behind the switches (`ra8_board_sw_irq_t`).
pub const SwIrq = struct {
    pub const sw1: u8 = 13;
    pub const sw2: u8 = 12;
};

/// ELC event IDs for the switch IRQ channels (HUM R01UH1064EJ Ch 13/14).
pub const SwEvent = struct {
    pub const irq12: u16 = 0x00D;
    pub const irq13: u16 = 0x00E;
};

/// J-Link OB VCOM debug UART (SCI8 on PD02..PD05).
pub const VcomUart = struct {
    pub const sci_channel: u8 = 8;
    pub const txd: u16 = Pin.pack(13, 2);
    pub const rxd: u16 = Pin.pack(13, 3);
    pub const rts: u16 = Pin.pack(13, 4);
    pub const cts: u16 = Pin.pack(13, 5);
    pub const routes = [_]PinRoute{
        .{ .pin = txd, .psel = Psel.sci_async, .label = "VCOM_TXD8" },
        .{ .pin = rxd, .psel = Psel.sci_async, .label = "VCOM_RXD8" },
    };
};

/// On-board I2C buses: IIC1 (PMIC / Arduino / Qwiic) and IIC0 (Camera SCCB).
pub const I2c = struct {
    pub const channel: u8 = 1;
    pub const scl: u16 = Pin.pack(5, 12);
    pub const sda: u16 = Pin.pack(5, 11);
    pub const pmic_addr_7bit: u8 = 0x34;
    pub const routes = [_]PinRoute{
        .{ .pin = scl, .psel = Psel.i2c, .label = "IIC1_SCL" },
        .{ .pin = sda, .psel = Psel.i2c, .label = "IIC1_SDA" },
    };

    pub const aux_channel: u8 = 0;
    pub const aux_scl: u16 = Pin.pack(4, 0);
    pub const aux_sda: u16 = Pin.pack(4, 1);
    pub const aux_routes = [_]PinRoute{
        .{ .pin = aux_scl, .psel = Psel.i2c, .label = "IIC0_SCL" },
        .{ .pin = aux_sda, .psel = Psel.i2c, .label = "IIC0_SDA" },
    };
};

/// SPI_B0 main expansion bus (Arduino / MikroBUS / SPI loopback).
pub const Spi = struct {
    pub const channel: u8 = 0;
    pub const sck: u16 = Pin.pack(6, 10);
    pub const miso: u16 = Pin.pack(6, 11);
    pub const mosi: u16 = Pin.pack(6, 9);
    pub const ssl0: u16 = Pin.pack(6, 12);
    pub const routes = [_]PinRoute{
        .{ .pin = sck, .psel = Psel.spi, .label = "SPI0_RSPCK" },
        .{ .pin = miso, .psel = Psel.spi, .label = "SPI0_MISO" },
        .{ .pin = mosi, .psel = Psel.spi, .label = "SPI0_MOSI" },
        .{ .pin = ssl0, .psel = Psel.spi, .label = "SPI0_SSL0" },
    };
};

/// SDHI1 4-bit microSD interface (P400..P405 bus + P406 CD / P407 WP GPIOs).
pub const Sdhi = struct {
    pub const instance: u8 = 1;
    pub const clk: u16 = Pin.pack(4, 0);
    pub const cmd: u16 = Pin.pack(4, 1);
    pub const dat0: u16 = Pin.pack(4, 2);
    pub const dat1: u16 = Pin.pack(4, 3);
    pub const dat2: u16 = Pin.pack(4, 4);
    pub const dat3: u16 = Pin.pack(4, 5);
    pub const cd: u16 = Pin.pack(4, 6);
    pub const wp: u16 = Pin.pack(4, 7);
    pub const routes = [_]PinRoute{
        .{ .pin = clk, .psel = Psel.sdhi, .label = "SDHI1_CLK" },
        .{ .pin = cmd, .psel = Psel.sdhi, .label = "SDHI1_CMD" },
        .{ .pin = dat0, .psel = Psel.sdhi, .label = "SDHI1_DAT0" },
        .{ .pin = dat1, .psel = Psel.sdhi, .label = "SDHI1_DAT1" },
        .{ .pin = dat2, .psel = Psel.sdhi, .label = "SDHI1_DAT2" },
        .{ .pin = dat3, .psel = Psel.sdhi, .label = "SDHI1_DAT3" },
    };
};

/// OSPI / xSPI0 Octal Flash interface (64 MiB @ 0x6000_0000).
pub const Ospi = struct {
    pub const instance: u8 = 0;
    pub const base_addr: usize = 0x6000_0000;
    pub const size_bytes: u32 = 64 * 1024 * 1024;
    pub const reset_pin: u16 = Pin.pack(1, 6);
    pub const cs0: u16 = Pin.pack(1, 7);
    pub const sclk: u16 = Pin.pack(8, 8);
    pub const sio0: u16 = Pin.pack(8, 0);
    pub const sio1: u16 = Pin.pack(8, 1);
    pub const sio2: u16 = Pin.pack(8, 2);
    pub const sio3: u16 = Pin.pack(8, 3);
    pub const sio4: u16 = Pin.pack(8, 4);
    pub const routes = [_]PinRoute{
        .{ .pin = sio0, .psel = Psel.xspi, .label = "OSPI_SIO0" },
        .{ .pin = sio1, .psel = Psel.xspi, .label = "OSPI_SIO1" },
        .{ .pin = sio2, .psel = Psel.xspi, .label = "OSPI_SIO2" },
        .{ .pin = sio3, .psel = Psel.xspi, .label = "OSPI_SIO3" },
        .{ .pin = sio4, .psel = Psel.xspi, .label = "OSPI_SIO4" },
        .{ .pin = sclk, .psel = Psel.xspi, .label = "OSPI_SCLK" },
        .{ .pin = cs0, .psel = Psel.xspi, .label = "OSPI_CS0" },
        .{ .pin = reset_pin, .psel = Psel.xspi, .label = "OSPI_RESET" },
    };
};

/// External SDRAM bus (64 MiB 16-bit SDRAMC @ 0x6800_0000).
pub const Sdram = struct {
    pub const base_addr: usize = 0x6800_0000;
    pub const size_bytes: u32 = 64 * 1024 * 1024;
    pub const routes = [_]PinRoute{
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
};

/// USBFS and USBHS connector pins.
pub const Usb = struct {
    pub const fs_dp: u16 = Pin.pack(8, 14);
    pub const fs_dm: u16 = Pin.pack(8, 15);
    pub const fs_vbus: u16 = Pin.pack(4, 7);
    pub const fs_vbusen: u16 = Pin.pack(5, 0);
    pub const fs_routes = [_]PinRoute{
        .{ .pin = fs_vbus, .psel = Psel.usb_fs, .label = "USBFS_VBUS" },
        .{ .pin = fs_dp, .psel = Psel.usb_fs, .label = "USBFS_DP" },
        .{ .pin = fs_dm, .psel = Psel.usb_fs, .label = "USBFS_DM" },
    };

    /// PD07 selects USBHS host VBUS power (LOW=Device, HIGH=Host).
    pub const hs_vbusen: u16 = Pin.pack(13, 7);
    pub const hs_ovrcura: u16 = Pin.pack(11, 0);
    pub const hs_routes = [_]PinRoute{
        .{ .pin = hs_ovrcura, .psel = Psel.usb_hs, .label = "USBHS_OVRCURA" },
    };
};

/// CANFD0 transceiver pins.
pub const Canfd = struct {
    pub const channel: u8 = 0;
    pub const ctx0: u16 = Pin.pack(4, 1);
    pub const crx0: u16 = Pin.pack(4, 2);
    pub const routes = [_]PinRoute{
        .{ .pin = ctx0, .psel = Psel.canfd, .label = "CANFD0_CTX" },
        .{ .pin = crx0, .psel = Psel.canfd, .label = "CANFD0_CRX" },
    };
};

/// Display panel control and GLCDC / MIPI-DSI timing pins.
pub const Display = struct {
    pub const reset_pin: u16 = Pin.pack(6, 6);
    pub const blen_pin: u16 = Pin.pack(5, 14);
    pub const clk: u16 = Pin.pack(11, 0);
    pub const hsync: u16 = Pin.pack(11, 1);
    pub const vsync: u16 = Pin.pack(11, 2);
    pub const de: u16 = Pin.pack(11, 3);
    pub const routes = [_]PinRoute{
        .{ .pin = clk, .psel = Psel.glcdc, .label = "LCD_CLK" },
        .{ .pin = hsync, .psel = Psel.glcdc, .label = "LCD_HSYNC" },
        .{ .pin = vsync, .psel = Psel.glcdc, .label = "LCD_VSYNC" },
        .{ .pin = de, .psel = Psel.glcdc, .label = "LCD_DE" },
    };
};

/// Audio subsystem: SSIE0 I2S bus and PDM-IF dual-microphone interface.
pub const Audio = struct {
    pub const ssie_channel: u8 = 0;
    pub const ssie_bck: u16 = Pin.pack(1, 12);
    pub const ssie_lrck: u16 = Pin.pack(1, 13);
    pub const ssie_txd: u16 = Pin.pack(1, 14);
    pub const ssie_rxd: u16 = Pin.pack(1, 15);
    pub const pdm_channel: u8 = 0;
    pub const pdm_clk0: u16 = Pin.pack(5, 4);
    pub const pdm_dat0: u16 = Pin.pack(5, 5);
    pub const ssie_routes = [_]PinRoute{
        .{ .pin = ssie_bck, .psel = Psel.ssie, .label = "SSIE0_BCK" },
        .{ .pin = ssie_lrck, .psel = Psel.ssie, .label = "SSIE0_LRCK" },
        .{ .pin = ssie_txd, .psel = Psel.ssie, .label = "SSIE0_TXD" },
        .{ .pin = ssie_rxd, .psel = Psel.ssie, .label = "SSIE0_RXD" },
    };
    pub const pdm_routes = [_]PinRoute{
        .{ .pin = pdm_clk0, .psel = Psel.pdm, .label = "PDM_CLK0" },
        .{ .pin = pdm_dat0, .psel = Psel.pdm, .label = "PDM_DAT0" },
    };
    pub const routes = ssie_routes ++ pdm_routes;
};

/// Camera interface: MIPI-CSI / VIN + SCCB I2C + XCLK + PWDN/RESET straps.
pub const Camera = struct {
    pub const reset_pin: u16 = Pin.pack(7, 1);
    pub const pwdn_pin: u16 = Pin.pack(7, 0);
    pub const i2c_scl: u16 = Pin.pack(4, 0);
    pub const i2c_sda: u16 = Pin.pack(4, 1);
    pub const xclk: u16 = Pin.pack(7, 8);
    pub const routes = [_]PinRoute{
        .{ .pin = i2c_scl, .psel = Psel.i2c, .label = "CAM_I2C_SCL" },
        .{ .pin = i2c_sda, .psel = Psel.i2c, .label = "CAM_I2C_SDA" },
        .{ .pin = xclk, .psel = Psel.ceu_vin, .label = "CAM_XCLK" },
    };
};

/// Arduino UNO R3 compatible header pin aliases.
pub const Arduino = struct {
    pub const d0: u16 = Pin.pack(2, 13);
    pub const d1: u16 = Pin.pack(2, 12);
    pub const d2: u16 = Pin.pack(0, 10);
    pub const d3: u16 = Pin.pack(4, 8);
    pub const d4: u16 = Pin.pack(4, 9);
    pub const d5: u16 = Pin.pack(4, 10);
    pub const d6: u16 = Pin.pack(4, 11);
    pub const d7: u16 = Pin.pack(4, 12);
    pub const d8: u16 = Pin.pack(4, 13);
    pub const d9: u16 = Pin.pack(4, 14);
    pub const d10: u16 = Pin.pack(6, 12);
    pub const d11: u16 = Pin.pack(6, 9);
    pub const d12: u16 = Pin.pack(6, 11);
    pub const d13: u16 = Pin.pack(6, 10);

    pub const a0: u16 = Pin.pack(0, 0);
    pub const a1: u16 = Pin.pack(0, 1);
    pub const a2: u16 = Pin.pack(0, 2);
    pub const a3: u16 = Pin.pack(0, 4);
    pub const a4: u16 = Pin.pack(0, 5);
    pub const a5: u16 = Pin.pack(0, 6);

    pub const digital = [_]u16{ d0, d1, d2, d3, d4, d5, d6, d7, d8, d9, d10, d11, d12, d13 };
    pub const analog = [_]u16{ a0, a1, a2, a3, a4, a5 };
};

/// Pmod1 (UART/SPI on SCI2) and Pmod2 (Simple-SPI on SCI0) connector aliases.
pub const Pmod = struct {
    pub const pmod1_sci_channel: u8 = 2;
    pub const pmod1_txd: u16 = Pin.pack(3, 2);
    pub const pmod1_rxd: u16 = Pin.pack(3, 1);
    pub const pmod1_rts: u16 = Pin.pack(3, 3);
    pub const pmod1_cts: u16 = Pin.pack(3, 0);
    pub const pmod1_routes = [_]PinRoute{
        .{ .pin = pmod1_txd, .psel = Psel.sci_async, .label = "PMOD1_TXD2" },
        .{ .pin = pmod1_rxd, .psel = Psel.sci_async, .label = "PMOD1_RXD2" },
    };

    pub const pmod2_sci_channel: u8 = 0;
    pub const pmod2_sck: u16 = Pin.pack(6, 1);
    pub const pmod2_cipo: u16 = Pin.pack(6, 2);
    pub const pmod2_copi: u16 = Pin.pack(6, 3);
    pub const pmod2_cs: u16 = Pin.pack(6, 4);
    pub const pmod2_spi_routes = [_]PinRoute{
        .{ .pin = pmod2_sck, .psel = Psel.sci_async, .label = "PMOD2_SCK0" },
        .{ .pin = pmod2_cipo, .psel = Psel.sci_async, .label = "PMOD2_CIPO0" },
        .{ .pin = pmod2_copi, .psel = Psel.sci_async, .label = "PMOD2_COPI0" },
    };
};

/// LED id -> pin (P600, P303, PA07).
const led_pins = [Led.count]u16{
    Led.pin_led1,
    Led.pin_led2,
    Led.pin_led3,
};

/// Switch id -> pin (P009, P008).
const sw_pins = [Sw.count]u16{
    Sw.pin_sw1,
    Sw.pin_sw2,
};

/// Switch id -> ICU IRQ channel.
const sw_irq_nums = [Sw.count]u8{ SwIrq.sw1, SwIrq.sw2 };

pub fn ledPin(led: u8) ?u16 {
    if (led >= Led.count) return null;
    return led_pins[led];
}

pub fn swPin(sw: u8) ?u16 {
    if (sw >= Sw.count) return null;
    return sw_pins[sw];
}

pub fn swIrqNum(sw: u8) ?u8 {
    if (sw >= Sw.count) return null;
    return sw_irq_nums[sw];
}

/// ELC event the switch's IRQ channel raises. SW1 -> IRQ13, SW2 -> IRQ12.
pub fn swEvent(sw: u8) ?u16 {
    if (sw >= Sw.count) return null;
    return if (sw == Sw.sw1) SwEvent.irq13 else SwEvent.irq12;
}

/// A button is active-low: a low level means held.
pub fn pressed(level: u8) bool {
    return level == vocab.Level.low;
}

const pins = @This();

test "ledPin, swPin, swIrqNum, swEvent, and pressed validate RA8P1 board mapping" {
    try std.testing.expectEqual(@as(?u16, Pin.pack(6, 0)), ledPin(Led.led1));
    try std.testing.expectEqual(@as(?u16, Pin.pack(3, 3)), ledPin(Led.led2));
    try std.testing.expectEqual(@as(?u16, Pin.pack(10, 7)), ledPin(Led.led3));
    try std.testing.expectEqual(@as(?u16, null), ledPin(Led.count));

    try std.testing.expectEqual(@as(?u16, Pin.pack(0, 9)), swPin(Sw.sw1));
    try std.testing.expectEqual(@as(?u16, Pin.pack(0, 8)), swPin(Sw.sw2));
    try std.testing.expectEqual(@as(?u16, null), swPin(Sw.count));

    try std.testing.expectEqual(@as(?u8, SwIrq.sw1), swIrqNum(Sw.sw1));
    try std.testing.expectEqual(@as(?u8, SwIrq.sw2), swIrqNum(Sw.sw2));
    try std.testing.expectEqual(@as(?u8, null), swIrqNum(Sw.count));

    try std.testing.expectEqual(@as(?u16, SwEvent.irq13), swEvent(Sw.sw1));
    try std.testing.expectEqual(@as(?u16, SwEvent.irq12), swEvent(Sw.sw2));
    try std.testing.expectEqual(@as(?u16, null), swEvent(Sw.count));

    try std.testing.expect(pressed(vocab.Level.low));
    try std.testing.expect(!pressed(vocab.Level.high));
}

test "led and switch ids past count are rejected" {
    try std.testing.expectEqual(@as(?u16, null), pins.ledPin(pins.Led.count));
    try std.testing.expectEqual(@as(?u16, null), pins.ledPin(0xFF));
    try std.testing.expectEqual(@as(?u16, null), pins.swPin(pins.Sw.count));
    try std.testing.expectEqual(@as(?u8, null), pins.swIrqNum(pins.Sw.count));
    try std.testing.expectEqual(@as(?u16, null), pins.swEvent(pins.Sw.count));
}

test "pin packing round-trips port and index" {
    const packed_pin = Pin.pack(13, 2);
    try std.testing.expectEqual(@as(u8, 13), Pin.port(packed_pin));
    try std.testing.expectEqual(@as(u8, 2), Pin.index(packed_pin));
}

test "EK-RA8P1 peripheral pinmux alias tables are populated with valid port/pin ranges" {
    const checkRoutes = struct {
        fn run(routes: []const PinRoute) !void {
            try std.testing.expect(routes.len > 0);
            for (routes) |r| {
                try std.testing.expect(Pin.port(r.pin) <= 14);
                try std.testing.expect(Pin.index(r.pin) <= 15);
                try std.testing.expect(r.psel != 0);
            }
        }
    }.run;

    try checkRoutes(&VcomUart.routes);
    try checkRoutes(&I2c.routes);
    try checkRoutes(&I2c.aux_routes);
    try checkRoutes(&Spi.routes);
    try checkRoutes(&Sdhi.routes);
    try checkRoutes(&Ospi.routes);
    try checkRoutes(&Sdram.routes);
    try checkRoutes(&Usb.fs_routes);
    try checkRoutes(&Usb.hs_routes);
    try checkRoutes(&Canfd.routes);
    try checkRoutes(&Display.routes);
    try checkRoutes(&Audio.routes);
    try checkRoutes(&Camera.routes);
    try checkRoutes(&Pmod.pmod1_routes);
    try checkRoutes(&Pmod.pmod2_spi_routes);

    try std.testing.expectEqual(@as(usize, 14), Arduino.digital.len);
    try std.testing.expectEqual(@as(usize, 6), Arduino.analog.len);
    try std.testing.expectEqual(@as(usize, 6), Sdhi.routes.len);
    try std.testing.expectEqual(@as(u16, Pin.pack(13, 7)), Usb.hs_vbusen);
}

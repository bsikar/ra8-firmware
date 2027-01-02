//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pinmux alias tables for FPB-RA8E1 (`R7FA8E1AFDCFB`, R20UT5474EG0100 Rev.1.00):
//! user LEDs/switches, VCOM UART, Arduino Uno R3, Pmod 1/2, I2C, SPI, UART,
//! ADC, GPT, and CANFD.

const std = @import("std");
const vocab = @import("vocab.zig");

const Pin = vocab.Pin;

pub const leds = struct {
    pub const led1: u16 = Pin.pack(4, 4); // P404 (GTIOC3B)
    pub const led2: u16 = Pin.pack(4, 8); // P408 (GTIOC10A)
    pub const all = [_]u16{ led1, led2 };
};

pub const switches = struct {
    pub const sw1: u16 = Pin.pack(0, 9); // P009 (IRQ13-DS, active low)
    pub const sw1_irq: u8 = 13;
    pub const all = [_]u16{sw1};
};

pub const vcom = struct {
    pub const channel: u8 = 9;
    pub const tx: u16 = Pin.pack(1, 2); // P102 (TXD9_B)
    pub const rx: u16 = Pin.pack(1, 1); // P101 (RXD9_B)
    pub const psel: u8 = vocab.Psel.sci_odd;
};

/// Arduino Uno R3 header mapping (R20UT5474EG0100 / J12, J13, J14).
pub const arduino = struct {
    pub const a0: u16 = Pin.pack(0, 4); // P004 / AN000
    pub const a1: u16 = Pin.pack(0, 3); // P003 / AN104
    pub const a2: u16 = Pin.pack(0, 7); // P007 / AN004
    pub const a3: u16 = Pin.pack(0, 1); // P001 / AN101
    pub const a4: u16 = Pin.pack(0, 14); // P014 / AN007
    pub const a5: u16 = Pin.pack(1, 15); // P115 (GPIO) / P015 (AN105)

    pub const d0: u16 = Pin.pack(3, 9); // P309 / RXD3
    pub const d1: u16 = Pin.pack(3, 10); // P310 / TXD3
    pub const d2: u16 = Pin.pack(3, 0); // P300 / GTIOC3A
    pub const d3: u16 = Pin.pack(4, 5); // P405
    pub const d4: u16 = Pin.pack(9, 5); // P905
    pub const d5: u16 = Pin.pack(1, 14); // P114 / GTIOC2B
    pub const d6: u16 = Pin.pack(1, 13); // P113 / GTIOC2A
    pub const d7: u16 = Pin.pack(3, 2); // P302 / GTIOC4A
    pub const d8: u16 = Pin.pack(3, 3); // P303
    pub const d9: u16 = Pin.pack(1, 12); // P112 / GTIOC3B
    pub const d10: u16 = Pin.pack(2, 4); // P204 / SSL0 / GTIOC4B
    pub const d11: u16 = Pin.pack(2, 2); // P202 / MOSI0/MISO0 / GTIOC5B
    pub const d12: u16 = Pin.pack(3, 13); // P313 / MISO0
    pub const d13: u16 = Pin.pack(2, 3); // P203 / RSPCK0 / GTIOC5A
    pub const d14: u16 = Pin.pack(5, 11); // P511 / SDA1
    pub const d15: u16 = Pin.pack(5, 12); // P512 / SCL1

    pub const analog = [_]u16{ a0, a1, a2, a3, a4, a5 };
    pub const digital = [_]u16{
        d0, d1, d2,  d3,  d4,  d5,  d6,  d7,
        d8, d9, d10, d11, d12, d13, d14, d15,
    };
};

/// Pmod 1 (12-pin Type 2A / 3A / 6A).
pub const pmod1 = struct {
    pub const io1: u16 = Pin.pack(6, 12); // P612 (CS / CTS)
    pub const io2: u16 = Pin.pack(6, 9); // P609 (MOSI / TXD)
    pub const io3: u16 = Pin.pack(6, 10); // P610 (MISO / RXD)
    pub const io4: u16 = Pin.pack(6, 11); // P611 (SCK / RTS)
    pub const io5: u16 = Pin.pack(0, 6); // P006 (INT)
    pub const io6: u16 = Pin.pack(6, 4); // P604 (RESET)
    pub const io7: u16 = Pin.pack(6, 5); // P605 (GPIO)
    pub const io8: u16 = Pin.pack(6, 14); // P614 (GPIO)
    pub const all = [_]u16{ io1, io2, io3, io4, io5, io6, io7, io8 };
};

/// Pmod 2 (12-pin Type 2A / 3A).
pub const pmod2 = struct {
    pub const io1: u16 = Pin.pack(8, 4); // P804 (CS / CTS2)
    pub const io2: u16 = Pin.pack(8, 1); // P801 (MOSI / TXD2)
    pub const io3: u16 = Pin.pack(8, 2); // P802 (MISO / RXD2)
    pub const io4: u16 = Pin.pack(8, 3); // P803 (SCK / RTS2)
    pub const io5: u16 = Pin.pack(0, 10); // P010 (INT)
    pub const io6: u16 = Pin.pack(1, 6); // P106 (RESET)
    pub const io7: u16 = Pin.pack(1, 7); // P107 (GPIO)
    pub const io8: u16 = Pin.pack(8, 9); // P809 (GPIO)
    pub const all = [_]u16{ io1, io2, io3, io4, io5, io6, io7, io8 };
};

pub const i2c = struct {
    pub const iic0_channel: u8 = 0;
    pub const iic0_scl: u16 = Pin.pack(4, 10); // P410
    pub const iic0_sda: u16 = Pin.pack(4, 9); // P409
    pub const iic1_channel: u8 = 1;
    pub const iic1_scl: u16 = Pin.pack(5, 12); // P512 (Arduino D15 / SCL)
    pub const iic1_sda: u16 = Pin.pack(5, 11); // P511 (Arduino D14 / SDA)
    pub const psel: u8 = vocab.Psel.iic;
};

pub const spi = struct {
    pub const spi0_channel: u8 = 0;
    pub const spi0_miso: u16 = Pin.pack(2, 2); // P202
    pub const spi0_mosi: u16 = Pin.pack(2, 3); // P203
    pub const spi0_rspck: u16 = Pin.pack(2, 4); // P204
    pub const spi0_ssl0: u16 = Pin.pack(3, 13); // P313
    pub const spi1_channel: u8 = 1;
    pub const spi1_miso: u16 = Pin.pack(4, 10); // P410
    pub const spi1_mosi: u16 = Pin.pack(4, 11); // P411
    pub const spi1_rspck: u16 = Pin.pack(4, 12); // P412
    pub const spi1_ssl0: u16 = Pin.pack(4, 13); // P413
    pub const psel: u8 = vocab.Psel.spi;
};

pub const uart = struct {
    pub const vcom_channel: u8 = vcom.channel;
    pub const vcom_tx: u16 = vcom.tx;
    pub const vcom_rx: u16 = vcom.rx;
    pub const arduino_channel: u8 = 3;
    pub const arduino_tx: u16 = arduino.d1; // P310 (TXD3)
    pub const arduino_rx: u16 = arduino.d0; // P309 (RXD3)
    pub const pmod2_channel: u8 = 2;
    pub const pmod2_tx: u16 = pmod2.io2; // P801 (TXD2)
    pub const pmod2_rx: u16 = pmod2.io3; // P802 (RXD2)
    pub const sci0_tx: u16 = Pin.pack(6, 3); // P603
    pub const sci0_rx: u16 = Pin.pack(6, 2); // P602
};

pub const adc = struct {
    pub const a0_an000: u16 = Pin.pack(0, 4); // P004
    pub const a1_an104: u16 = Pin.pack(0, 3); // P003
    pub const a2_an004: u16 = Pin.pack(0, 7); // P007
    pub const a3_an101: u16 = Pin.pack(0, 1); // P001
    pub const a4_an007: u16 = Pin.pack(0, 14); // P014
    pub const a5_an105: u16 = Pin.pack(0, 15); // P015
    pub const channels = [_]u16{ a0_an000, a1_an104, a2_an004, a3_an101, a4_an007, a5_an105 };
};

pub const gpt = struct {
    pub const gtioc1a: u16 = Pin.pack(1, 5); // P105
    pub const gtioc1b: u16 = Pin.pack(1, 4); // P104
    pub const gtioc2a: u16 = arduino.d6; // P113
    pub const gtioc2b: u16 = arduino.d5; // P114
    pub const gtioc3a: u16 = arduino.d2; // P300
    pub const gtioc3b: u16 = arduino.d9; // P112
    pub const gtioc4a: u16 = arduino.d7; // P302
    pub const gtioc4b: u16 = arduino.d10; // P204
    pub const gtioc5a: u16 = arduino.d13; // P203
    pub const gtioc5b: u16 = arduino.d11; // P202
    pub const led1_gtioc3b: u16 = leds.led1; // P404
    pub const led2_gtioc10a: u16 = leds.led2; // P408
    pub const psel: u8 = vocab.Psel.gpt_a;
};

pub const canfd = struct {
    pub const channel: u8 = 0;
    pub const ctx0: u16 = Pin.pack(4, 1); // P401 (CTX0)
    pub const crx0: u16 = Pin.pack(4, 2); // P402 (CRX0)
    pub const ctx0_alt: u16 = Pin.pack(1, 3); // P103 (CTX0)
    pub const crx0_alt: u16 = Pin.pack(1, 2); // P102 (CRX0)
    pub const psel: u8 = vocab.Psel.canfd;
};

test "FPB-RA8E1 pinmux tables have valid port/pin ranges and distinct board pins" {
    try std.testing.expectEqual(@as(u16, 0x0404), leds.led1);
    try std.testing.expectEqual(@as(u16, 0x0408), leds.led2);
    try std.testing.expectEqual(@as(u16, 0x0009), switches.sw1);
    try std.testing.expectEqual(@as(u8, 13), switches.sw1_irq);
    try std.testing.expectEqual(@as(u16, 0x0102), vcom.tx);
    try std.testing.expectEqual(@as(u16, 0x0101), vcom.rx);
    try std.testing.expectEqual(@as(u16, 0x050B), i2c.iic1_sda);
    try std.testing.expectEqual(@as(u16, 0x050C), i2c.iic1_scl);
    try std.testing.expectEqual(@as(usize, 6), arduino.analog.len);
    try std.testing.expectEqual(@as(usize, 16), arduino.digital.len);
    try std.testing.expectEqual(@as(usize, 8), pmod1.all.len);
    try std.testing.expectEqual(@as(usize, 8), pmod2.all.len);
    try std.testing.expectEqual(@as(usize, 6), adc.channels.len);

    for (arduino.digital) |p| {
        try std.testing.expect(Pin.portOf(p) <= 9);
        try std.testing.expect(Pin.bitOf(p) <= 15);
    }
    for (pmod1.all) |p| {
        try std.testing.expect(Pin.portOf(p) <= 9);
        try std.testing.expect(Pin.bitOf(p) <= 15);
    }
    for (pmod2.all) |p| {
        try std.testing.expect(Pin.portOf(p) <= 9);
        try std.testing.expect(Pin.bitOf(p) <= 15);
    }
    try std.testing.expect(canfd.ctx0 != canfd.crx0);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pinmux alias tables for FPB-RA4T1 (`R7FA4T1BB3CFM`, R20UT5524EG0100 Rev.1.00):
//! user LEDs/switches, VCOM UART, Arduino Uno R3, Pmod 1/2, I2C/I3C, SPI, UART,
//! ADC, GPT, and CANFD.

const std = @import("std");
const vocab = @import("vocab.zig");

const Pin = vocab.Pin;

/// On-board user LEDs (R20UT5524EG0100 Table 2).
pub const leds = struct {
    pub const led1: u16 = Pin.pack(2, 7); // P207 (E8)
    pub const led2: u16 = Pin.pack(2, 6); // P206 (E7)
    pub const all = [_]u16{ led1, led2 };
};

/// On-board user push switch (R20UT5524EG0100 Table 2).
pub const switches = struct {
    pub const sw1: u16 = Pin.pack(3, 4); // P304 (IRQ9, active low, E24)
    pub const sw1_irq: u8 = 9;
    pub const all = [_]u16{sw1};
};

/// On-board J-Link OB VCOM UART (classic SCI9).
pub const vcom = struct {
    pub const channel: u8 = 9;
    pub const tx: u16 = Pin.pack(1, 9); // P109 (TXD9)
    pub const rx: u16 = Pin.pack(1, 10); // P110 (RXD9)
    pub const psel: u8 = vocab.Psel.sci_odd;
};

/// Arduino Uno R3 header mapping (R20UT5524EG0100).
pub const arduino = struct {
    pub const a0: u16 = Pin.pack(0, 0); // P000 / AN000
    pub const a1: u16 = Pin.pack(0, 1); // P001 / AN001
    pub const a2: u16 = Pin.pack(0, 2); // P002 / AN002
    pub const a3: u16 = Pin.pack(0, 4); // P004 / AN004
    pub const a4: u16 = Pin.pack(0, 3); // P003 / AN007
    pub const a5: u16 = Pin.pack(0, 13); // P013 / AN011

    pub const d0: u16 = Pin.pack(4, 10); // P410 / RXD0
    pub const d1: u16 = Pin.pack(4, 11); // P411 / TXD0
    pub const d2: u16 = Pin.pack(1, 5); // P105 / GTIOC1A
    pub const d3: u16 = Pin.pack(4, 8); // P408 / GTIOC5B
    pub const d4: u16 = Pin.pack(5, 0); // P500 / GTIOC2A
    pub const d5: u16 = Pin.pack(4, 9); // P409 / GTIOC5A
    pub const d6: u16 = Pin.pack(1, 13); // P113 / GTIOC2A
    pub const d7: u16 = Pin.pack(0, 8); // P008
    pub const d8: u16 = Pin.pack(0, 6); // P006
    pub const d9: u16 = Pin.pack(4, 3); // P403 / GTIOC3A
    pub const d10: u16 = Pin.pack(3, 1); // P301 / SSLA0 / GTIOC4B
    pub const d11: u16 = Pin.pack(1, 9); // P109 / MOSIA / GTIOC1A
    pub const d12: u16 = Pin.pack(1, 10); // P110 / MISOA / GTIOC1B
    pub const d13: u16 = Pin.pack(1, 11); // P111 / RSPCKA / GTIOC3A
    pub const d14: u16 = Pin.pack(1, 1); // P101 / SDA0
    pub const d15: u16 = Pin.pack(1, 0); // P100 / SCL0

    pub const analog = [_]u16{ a0, a1, a2, a3, a4, a5 };
    pub const digital = [_]u16{
        d0, d1, d2,  d3,  d4,  d5,  d6,  d7,
        d8, d9, d10, d11, d12, d13, d14, d15,
    };
};

/// Pmod 1 (12-pin Type 6A I3C/I2C default, configurable to Type 2A/3A).
pub const pmod1 = struct {
    pub const io1: u16 = Pin.pack(1, 3); // P103 (INT / SSLA0)
    pub const io2: u16 = Pin.pack(1, 2); // P102 (RESET / RSPCKA)
    pub const io3: u16 = Pin.pack(1, 0); // P100 (SCL0 / MISOA)
    pub const io4: u16 = Pin.pack(1, 1); // P101 (SDA0 / MOSIA)
    pub const io5: u16 = Pin.pack(4, 2); // P402 (IRQ4 / GPIO)
    pub const io6: u16 = Pin.pack(4, 0); // P400 (GPIO)
    pub const io7: u16 = Pin.pack(4, 1); // P401 (GPIO)
    pub const io8: u16 = Pin.pack(2, 0); // P200 (GPIO)
    pub const all = [_]u16{ io1, io2, io3, io4, io5, io6, io7, io8 };
};

/// Pmod 2 (12-pin Type 2A SPI default, configurable to Type 3A UART).
pub const pmod2 = struct {
    pub const io1: u16 = Pin.pack(1, 3); // P103 (SS0 / CTS)
    pub const io2: u16 = Pin.pack(1, 9); // P109 (MOSI / TXD9)
    pub const io3: u16 = Pin.pack(1, 10); // P110 (MISO / RXD9)
    pub const io4: u16 = Pin.pack(1, 2); // P102 (SCK0 / RTS)
    pub const io5: u16 = Pin.pack(2, 5); // P205 (INT / GPIO)
    pub const io6: u16 = Pin.pack(4, 7); // P407 (RESET / GPIO)
    pub const io7: u16 = Pin.pack(3, 2); // P302 (GPIO)
    pub const io8: u16 = Pin.pack(3, 3); // P303 (GPIO)
    pub const all = [_]u16{ io1, io2, io3, io4, io5, io6, io7, io8 };
};

/// I3C / I2C bus pins (RA4T1 exposes I3C0 in I2C-compatible mode).
pub const i2c = struct {
    pub const i3c0_channel: u8 = 0;
    pub const i3c0_scl: u16 = Pin.pack(1, 0); // P100 (Arduino D15 / Pmod1-3)
    pub const i3c0_sda: u16 = Pin.pack(1, 1); // P101 (Arduino D14 / Pmod1-4)
    pub const i3c0_scl_alt: u16 = Pin.pack(4, 0); // P400
    pub const i3c0_sda_alt: u16 = Pin.pack(4, 1); // P401
    pub const psel: u8 = vocab.Psel.i3c;
};

/// SPI bus pins (SPI0 / SPI1).
pub const spi = struct {
    pub const spi0_channel: u8 = 0;
    pub const spi0_mosi: u16 = Pin.pack(1, 9); // P109 (Arduino D11)
    pub const spi0_miso: u16 = Pin.pack(1, 10); // P110 (Arduino D12)
    pub const spi0_rspck: u16 = Pin.pack(1, 11); // P111 (Arduino D13)
    pub const spi0_ssl0: u16 = Pin.pack(3, 1); // P301 (Arduino D10)
    pub const spi1_channel: u8 = 1;
    pub const spi1_mosi: u16 = Pin.pack(1, 1); // P101
    pub const spi1_miso: u16 = Pin.pack(1, 0); // P100
    pub const spi1_rspck: u16 = Pin.pack(1, 2); // P102
    pub const spi1_ssl0: u16 = Pin.pack(1, 3); // P103
    pub const psel: u8 = vocab.Psel.spi;
};

/// Classic SCI UART pins (SCI0 and VCOM SCI9).
pub const uart = struct {
    pub const vcom_channel: u8 = vcom.channel;
    pub const vcom_tx: u16 = vcom.tx; // P109 (TXD9)
    pub const vcom_rx: u16 = vcom.rx; // P110 (RXD9)
    pub const arduino_channel: u8 = 0;
    pub const arduino_tx: u16 = arduino.d1; // P411 (TXD0)
    pub const arduino_rx: u16 = arduino.d0; // P410 (RXD0)
    pub const psel_even: u8 = vocab.Psel.sci_even;
    pub const psel_odd: u8 = vocab.Psel.sci_odd;
};

/// 12-bit ADC0 analog input pins on Arduino header J6.
pub const adc = struct {
    pub const a0_an000: u16 = arduino.a0; // P000
    pub const a1_an001: u16 = arduino.a1; // P001
    pub const a2_an002: u16 = arduino.a2; // P002
    pub const a3_an004: u16 = arduino.a3; // P004
    pub const a4_an007: u16 = arduino.a4; // P003
    pub const a5_an011: u16 = arduino.a5; // P013
    pub const channels = [_]u16{ a0_an000, a1_an001, a2_an002, a3_an004, a4_an007, a5_an011 };
};

/// GPT PWM output pins (motor control / general PWM channels).
pub const gpt = struct {
    pub const gtioc1a: u16 = arduino.d2; // P105
    pub const gtioc1b: u16 = arduino.d12; // P110
    pub const gtioc2a: u16 = arduino.d6; // P113
    pub const gtioc3a: u16 = arduino.d9; // P403
    pub const gtioc4b: u16 = arduino.d10; // P301
    pub const gtioc5a: u16 = arduino.d5; // P409
    pub const gtioc5b: u16 = arduino.d3; // P408
    pub const psel: u8 = vocab.Psel.gpt_a;
};

/// CANFD0 pins (R01UH0999EJ0140).
pub const canfd = struct {
    pub const channel: u8 = 0;
    pub const ctx0: u16 = Pin.pack(4, 1); // P401 (CTX0)
    pub const crx0: u16 = Pin.pack(4, 2); // P402 (CRX0)
    pub const ctx0_alt: u16 = Pin.pack(1, 3); // P103 (CTX0)
    pub const crx0_alt: u16 = Pin.pack(1, 2); // P102 (CRX0)
    pub const psel: u8 = vocab.Psel.canfd;
};

test "FPB-RA4T1 pinmux tables match R20UT5524EG0100 and stay within valid RA4T1 ports" {
    try std.testing.expectEqual(@as(u16, 0x0207), leds.led1);
    try std.testing.expectEqual(@as(u16, 0x0206), leds.led2);
    try std.testing.expectEqual(@as(u16, 0x0304), switches.sw1);
    try std.testing.expectEqual(@as(u8, 9), switches.sw1_irq);
    try std.testing.expectEqual(@as(u16, 0x0109), vcom.tx);
    try std.testing.expectEqual(@as(u16, 0x010A), vcom.rx);
    try std.testing.expectEqual(@as(u16, 0x0100), i2c.i3c0_scl);
    try std.testing.expectEqual(@as(u16, 0x0101), i2c.i3c0_sda);
    try std.testing.expectEqual(@as(usize, 6), arduino.analog.len);
    try std.testing.expectEqual(@as(usize, 16), arduino.digital.len);
    try std.testing.expectEqual(@as(usize, 8), pmod1.all.len);
    try std.testing.expectEqual(@as(usize, 8), pmod2.all.len);
    try std.testing.expectEqual(@as(usize, 6), adc.channels.len);

    for (arduino.analog) |p| try std.testing.expect(Pin.isValid(p));
    for (arduino.digital) |p| try std.testing.expect(Pin.isValid(p));
    for (pmod1.all) |p| try std.testing.expect(Pin.isValid(p));
    for (pmod2.all) |p| try std.testing.expect(Pin.isValid(p));
    try std.testing.expect(leds.led1 != leds.led2);
    try std.testing.expect(switches.sw1 != leds.led1 and switches.sw1 != leds.led2);
    try std.testing.expect(canfd.ctx0 != canfd.crx0);
}

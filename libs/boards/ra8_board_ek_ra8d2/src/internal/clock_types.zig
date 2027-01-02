//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed aliases of the `fw_if_clock` vocabulary the board clock profile
//! implements.

const fw_clock = @import("fw_if_api").clock;

pub const Kind = struct {
    pub const none: u8 = 0;
    pub const core: u8 = 1;
    pub const uart: u8 = 2;
    pub const spi: u8 = 3;
    pub const i2c: u8 = 4;
    pub const can: u8 = 5;
    pub const timer: u8 = 6;
    pub const pwm: u8 = 7;
    pub const adc: u8 = 8;
    pub const dac: u8 = 9;
    pub const dma: u8 = 10;
    pub const display: u8 = 11;
    pub const camera: u8 = 12;
    pub const usb: u8 = 13;
    pub const ethernet: u8 = 14;
    pub const sdhost: u8 = 15;
    pub const crypto: u8 = 16;
    pub const rtc: u8 = 17;
    pub const watchdog: u8 = 18;
    pub const memory: u8 = 19;
    pub const count: usize = 20;
};

pub const ErrCode = u16;
pub const Module = fw_clock.Module;
pub const FwClockIface = fw_clock.Iface;
pub const FwClock = fw_clock.Clock;

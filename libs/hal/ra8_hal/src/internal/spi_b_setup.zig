//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SPI_B init-time register packing (RA8FW-898, was part of ra8_spi_b).
//! HUM Ch 43.2.3 "SPCR" p 2884, 43.2.4 "SPCR2" p 2889, 43.2.6 "SPCMDm" p 2893.
//! Exports live in src/spi_b_setup.zig.

/// Mirrors `ra8_spi_cfg_t` in ra8_spi field for field.
pub const Cfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: u8 = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const default_cfg = Cfg{
    .baud_hz = 1_900_000,
    .pclka_hz = 125_000_000,
    .mode = 0,
    .lsb_first = false,
    .loopback = false,
};

pub const spcmd_cpha: u32 = 0x0000_0001;
pub const spcmd_cpol: u32 = 0x0000_0002;
pub const spcmd_lsbf: u32 = 0x0000_1000;
pub const spcmd_spb_mask: u32 = 0x001F_0000;
pub const spcmd_spb_shift = 16;
pub const spb_8bit: u32 = 0x07;

pub const spcr_spe: u32 = 0x0000_0001;
pub const spcr_sckase: u32 = 0x0000_1000;
pub const spcr_mstr: u32 = 0x4000_0000;
pub const spcr2_splp2: u32 = 0x0002_0000;
pub const spfcr_spfrst: u32 = 0x0000_0001;
pub const spsrc_all: u32 = 0xFD80_0000;

/// SPCMD0: CPHA for modes 1/3, CPOL for modes 2/3, LSBF, 8-bit frame.
pub fn spcmd(cfg: Cfg) u32 {
    var v: u32 = 0;
    if (cfg.mode == 1 or cfg.mode == 3) v |= spcmd_cpha;
    if (cfg.mode == 2 or cfg.mode == 3) v |= spcmd_cpol;
    if (cfg.lsb_first) v |= spcmd_lsbf;
    return v | ((spb_8bit << spcmd_spb_shift) & spcmd_spb_mask);
}

/// SPCR for an enabled controller with auto-stopped SCK.
pub fn spcrController() u32 {
    return spcr_mstr | spcr_sckase | spcr_spe;
}

/// SPCR2: SPLP2 is the non-inverting internal loopback (rx = tx).
pub fn spcr2(cfg: Cfg) u32 {
    return if (cfg.loopback) spcr2_splp2 else 0;
}

const std = @import("std");
const setup = @This();

fn cfgFor(mode: u8, lsb_first: bool, loopback: bool) setup.Cfg {
    var c = setup.default_cfg;
    c.mode = mode;
    c.lsb_first = lsb_first;
    c.loopback = loopback;
    return c;
}

test "cfg mirrors ra8_spi_cfg_t" {
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(setup.Cfg, "mode"));
    try std.testing.expectEqual(@as(usize, 10), @offsetOf(setup.Cfg, "loopback"));
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(setup.Cfg));
}

test "SPCMD0 follows the SPI mode, bit order and 8-bit frame" {
    try std.testing.expectEqual(@as(u32, 0x0007_0000), setup.spcmd(cfgFor(0, false, false)));
    try std.testing.expectEqual(@as(u32, 0x0007_0001), setup.spcmd(cfgFor(1, false, false)));
    try std.testing.expectEqual(@as(u32, 0x0007_0002), setup.spcmd(cfgFor(2, false, false)));
    try std.testing.expectEqual(@as(u32, 0x0007_1003), setup.spcmd(cfgFor(3, true, false)));
}

test "SPCR enables the controller and SPCR2 follows loopback" {
    try std.testing.expectEqual(@as(u32, 0x4000_1001), setup.spcrController());
    try std.testing.expectEqual(@as(u32, 0), setup.spcr2(cfgFor(0, false, false)));
    try std.testing.expectEqual(@as(u32, 0x0002_0000), setup.spcr2(cfgFor(0, false, true)));
}

test "defaults are 1.9 MHz at PCLKA 125 MHz, mode 0, MSB first" {
    try std.testing.expectEqual(@as(u32, 1_900_000), setup.default_cfg.baud_hz);
    try std.testing.expectEqual(@as(u32, 125_000_000), setup.default_cfg.pclka_hz);
    try std.testing.expectEqual(@as(u8, 0), setup.default_cfg.mode);
}

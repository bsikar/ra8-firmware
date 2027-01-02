//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI D-PHY HUM Tables 64.2 (DSI) / 64.3 (CSI) timing lookup and PLL
//! frequency computation (HUM Ch 64.2.2, 64.2.8-64.2.13).

pub const mode_csi_device: u8 = 0;
pub const mode_dsi_host: u8 = 1;

pub const line_rate_min_mbps: u16 = 80;
pub const line_rate_max_mbps: u16 = 720;

const pll_percent_scale: u32 = 100;
const nf_x100_table = [4]u16{ 0, 33, 66, 50 };
const idiv_div_table = [4]u8{ 1, 2, 3, 4 };
const pmul_div_table = [4]u8{ 1, 2, 4, 8 };

/// `ra8_mipi_phy_pll_t`: D-PHY PLL coefficients.
pub const Pll = extern struct {
    idiv: u8 = 0,
    pmul: u8 = 0,
    nfmul: u8 = 0,
    nmul_int: u16 = 0,
};

/// `ra8_mipi_phy_timing_t`: DPHYTIM1..6 values.
pub const Timing = extern struct {
    tinit: u32 = 0,
    tclkprep: u8 = 0,
    tclksett: u8 = 0,
    tclkmiss: u8 = 0,
    thsprep: u8 = 0,
    thssett: u8 = 0,
    tclkzero: u8 = 0,
    tclkpre: u8 = 0,
    tclkpost: u8 = 0,
    tclktrl: u8 = 0,
    thszero: u8 = 0,
    thstrl: u8 = 0,
    thsexit: u8 = 0,
    tlpx: u8 = 0,
};

pub const TableRow = struct {
    mode: u8,
    pclka: u8,
    rate_max: u16,
    t: Timing,
};

comptime {
    if (@sizeOf(Pll) != 6) @compileError("Pll size mismatch with ra8_mipi_phy_pll_t");
    if (@sizeOf(Timing) != 20) @compileError("Timing size mismatch with ra8_mipi_phy_timing_t");
}

const dsi_table = [_]TableRow{
    .{ .mode = 1, .pclka = 125, .rate_max = 100, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0F, .thssett = 0x00, .tclkzero = 0x21, .tclkpre = 0x0D, .tclkpost = 0x58, .tclktrl = 0x0A, .thszero = 0x0F, .thstrl = 0x16, .thsexit = 0x0E, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 125, .rate_max = 150, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0D, .thssett = 0x00, .tclkzero = 0x21, .tclkpre = 0x0D, .tclkpost = 0x58, .tclktrl = 0x0A, .thszero = 0x0F, .thstrl = 0x11, .thsexit = 0x0E, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 125, .rate_max = 250, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0B, .thssett = 0x00, .tclkzero = 0x21, .tclkpre = 0x0D, .tclkpost = 0x3A, .tclktrl = 0x08, .thszero = 0x0F, .thstrl = 0x0C, .thsexit = 0x0E, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 125, .rate_max = 400, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0A, .thssett = 0x00, .tclkzero = 0x21, .tclkpre = 0x04, .tclkpost = 0x3A, .tclktrl = 0x08, .thszero = 0x0F, .thstrl = 0x09, .thsexit = 0x0E, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 125, .rate_max = 600, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x09, .thssett = 0x00, .tclkzero = 0x21, .tclkpre = 0x04, .tclkpost = 0x23, .tclktrl = 0x06, .thszero = 0x0F, .thstrl = 0x08, .thsexit = 0x0E, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 125, .rate_max = 720, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x08, .thssett = 0x00, .tclkzero = 0x21, .tclkpre = 0x04, .tclkpost = 0x23, .tclktrl = 0x05, .thszero = 0x0F, .thstrl = 0x07, .thsexit = 0x0E, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 120, .rate_max = 100, .t = .{ .tinit = 0x00011941, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0E, .thssett = 0x00, .tclkzero = 0x20, .tclkpre = 0x0D, .tclkpost = 0x58, .tclktrl = 0x0A, .thszero = 0x0F, .thstrl = 0x15, .thsexit = 0x0D, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 120, .rate_max = 150, .t = .{ .tinit = 0x00011941, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0C, .thssett = 0x00, .tclkzero = 0x20, .tclkpre = 0x0D, .tclkpost = 0x58, .tclktrl = 0x0A, .thszero = 0x0F, .thstrl = 0x10, .thsexit = 0x0D, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 120, .rate_max = 250, .t = .{ .tinit = 0x00011941, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0A, .thssett = 0x00, .tclkzero = 0x20, .tclkpre = 0x0D, .tclkpost = 0x3A, .tclktrl = 0x08, .thszero = 0x0F, .thstrl = 0x0B, .thsexit = 0x0D, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 120, .rate_max = 400, .t = .{ .tinit = 0x00011941, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x09, .thssett = 0x00, .tclkzero = 0x20, .tclkpre = 0x04, .tclkpost = 0x3A, .tclktrl = 0x07, .thszero = 0x0F, .thstrl = 0x08, .thsexit = 0x0D, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 120, .rate_max = 600, .t = .{ .tinit = 0x00011941, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x09, .thssett = 0x00, .tclkzero = 0x20, .tclkpre = 0x04, .tclkpost = 0x23, .tclktrl = 0x06, .thszero = 0x0F, .thstrl = 0x07, .thsexit = 0x0D, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 120, .rate_max = 720, .t = .{ .tinit = 0x00011941, .tclkprep = 0x08, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x08, .thssett = 0x00, .tclkzero = 0x20, .tclkpre = 0x04, .tclkpost = 0x23, .tclktrl = 0x05, .thszero = 0x0F, .thstrl = 0x06, .thsexit = 0x0D, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 100, .rate_max = 100, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x06, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0C, .thssett = 0x00, .tclkzero = 0x1C, .tclkpre = 0x0C, .tclkpost = 0x46, .tclktrl = 0x0A, .thszero = 0x0C, .thstrl = 0x10, .thsexit = 0x0C, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 100, .rate_max = 150, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x06, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x0A, .thssett = 0x00, .tclkzero = 0x1C, .tclkpre = 0x0C, .tclkpost = 0x46, .tclktrl = 0x07, .thszero = 0x0C, .thstrl = 0x0B, .thsexit = 0x0C, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 100, .rate_max = 250, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x06, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x08, .thssett = 0x00, .tclkzero = 0x1C, .tclkpre = 0x0C, .tclkpost = 0x32, .tclktrl = 0x06, .thszero = 0x0C, .thstrl = 0x08, .thsexit = 0x0C, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 100, .rate_max = 400, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x06, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x07, .thssett = 0x00, .tclkzero = 0x1C, .tclkpre = 0x04, .tclkpost = 0x22, .tclktrl = 0x04, .thszero = 0x0C, .thstrl = 0x06, .thsexit = 0x0C, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 100, .rate_max = 600, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x06, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x07, .thssett = 0x00, .tclkzero = 0x1C, .tclkpre = 0x04, .tclkpost = 0x22, .tclktrl = 0x04, .thszero = 0x0C, .thstrl = 0x05, .thsexit = 0x0C, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 100, .rate_max = 720, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x06, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x07, .thssett = 0x00, .tclkzero = 0x1C, .tclkpre = 0x04, .tclkpost = 0x22, .tclktrl = 0x03, .thszero = 0x0C, .thstrl = 0x05, .thsexit = 0x0C, .tlpx = 0x08 } },
    .{ .mode = 1, .pclka = 80, .rate_max = 100, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x09, .thssett = 0x00, .tclkzero = 0x17, .tclkpre = 0x0A, .tclkpost = 0x3A, .tclktrl = 0x07, .thszero = 0x0A, .thstrl = 0x0C, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 80, .rate_max = 150, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x08, .thssett = 0x00, .tclkzero = 0x17, .tclkpre = 0x0A, .tclkpost = 0x2E, .tclktrl = 0x05, .thszero = 0x0A, .thstrl = 0x08, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 80, .rate_max = 250, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x07, .thssett = 0x00, .tclkzero = 0x17, .tclkpre = 0x04, .tclkpost = 0x2E, .tclktrl = 0x04, .thszero = 0x0A, .thstrl = 0x06, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 80, .rate_max = 400, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x06, .thssett = 0x00, .tclkzero = 0x17, .tclkpre = 0x04, .tclkpost = 0x1C, .tclktrl = 0x03, .thszero = 0x0A, .thstrl = 0x04, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 80, .rate_max = 600, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x05, .thssett = 0x00, .tclkzero = 0x17, .tclkpre = 0x04, .tclkpost = 0x1C, .tclktrl = 0x02, .thszero = 0x0A, .thstrl = 0x04, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 80, .rate_max = 720, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x05, .thssett = 0x00, .tclkzero = 0x17, .tclkpre = 0x04, .tclkpost = 0x1C, .tclktrl = 0x02, .thszero = 0x0A, .thstrl = 0x04, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 75, .rate_max = 100, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x08, .thssett = 0x00, .tclkzero = 0x14, .tclkpre = 0x08, .tclkpost = 0x37, .tclktrl = 0x06, .thszero = 0x0A, .thstrl = 0x0B, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 75, .rate_max = 150, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x07, .thssett = 0x00, .tclkzero = 0x14, .tclkpre = 0x08, .tclkpost = 0x2B, .tclktrl = 0x04, .thszero = 0x0A, .thstrl = 0x08, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 75, .rate_max = 250, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x06, .thssett = 0x00, .tclkzero = 0x14, .tclkpre = 0x03, .tclkpost = 0x2B, .tclktrl = 0x03, .thszero = 0x0A, .thstrl = 0x05, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 75, .rate_max = 400, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x05, .thssett = 0x00, .tclkzero = 0x14, .tclkpre = 0x03, .tclkpost = 0x19, .tclktrl = 0x02, .thszero = 0x0A, .thstrl = 0x04, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 75, .rate_max = 600, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x05, .thssett = 0x00, .tclkzero = 0x14, .tclkpre = 0x03, .tclkpost = 0x19, .tclktrl = 0x02, .thszero = 0x0A, .thstrl = 0x04, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 75, .rate_max = 720, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x05, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x05, .thssett = 0x00, .tclkzero = 0x14, .tclkpre = 0x03, .tclkpost = 0x19, .tclktrl = 0x01, .thszero = 0x0A, .thstrl = 0x04, .thsexit = 0x0A, .tlpx = 0x07 } },
    .{ .mode = 1, .pclka = 40, .rate_max = 100, .t = .{ .tinit = 0x00005DC1, .tclkprep = 0x02, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x04, .thssett = 0x00, .tclkzero = 0x0C, .tclkpre = 0x02, .tclkpost = 0x20, .tclktrl = 0x01, .thszero = 0x05, .thstrl = 0x03, .thsexit = 0x05, .tlpx = 0x05 } },
    .{ .mode = 1, .pclka = 40, .rate_max = 150, .t = .{ .tinit = 0x00005DC1, .tclkprep = 0x02, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x03, .thssett = 0x00, .tclkzero = 0x0C, .tclkpre = 0x02, .tclkpost = 0x1A, .tclktrl = 0x01, .thszero = 0x05, .thstrl = 0x02, .thsexit = 0x05, .tlpx = 0x05 } },
    .{ .mode = 1, .pclka = 40, .rate_max = 250, .t = .{ .tinit = 0x00005DC1, .tclkprep = 0x02, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x03, .thssett = 0x00, .tclkzero = 0x0C, .tclkpre = 0x00, .tclkpost = 0x1A, .tclktrl = 0x00, .thszero = 0x05, .thstrl = 0x02, .thsexit = 0x05, .tlpx = 0x05 } },
    .{ .mode = 1, .pclka = 40, .rate_max = 400, .t = .{ .tinit = 0x00005DC1, .tclkprep = 0x02, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x02, .thssett = 0x00, .tclkzero = 0x0C, .tclkpre = 0x00, .tclkpost = 0x0C, .tclktrl = 0x00, .thszero = 0x05, .thstrl = 0x02, .thsexit = 0x05, .tlpx = 0x05 } },
    .{ .mode = 1, .pclka = 40, .rate_max = 600, .t = .{ .tinit = 0x00005DC1, .tclkprep = 0x02, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x02, .thssett = 0x00, .tclkzero = 0x0C, .tclkpre = 0x00, .tclkpost = 0x0C, .tclktrl = 0x00, .thszero = 0x05, .thstrl = 0x02, .thsexit = 0x05, .tlpx = 0x05 } },
    .{ .mode = 1, .pclka = 40, .rate_max = 720, .t = .{ .tinit = 0x00005DC1, .tclkprep = 0x02, .tclksett = 0x00, .tclkmiss = 0x00, .thsprep = 0x02, .thssett = 0x00, .tclkzero = 0x0C, .tclkpre = 0x00, .tclkpost = 0x0C, .tclktrl = 0x00, .thszero = 0x05, .thstrl = 0x02, .thsexit = 0x05, .tlpx = 0x05 } },
};

const csi_table = [_]TableRow{
    .{ .mode = 0, .pclka = 125, .rate_max = 90, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x11, .tclksett = 0x19, .tclkmiss = 0x03, .thsprep = 0x12, .thssett = 0x12, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 125, .rate_max = 100, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x11, .tclksett = 0x19, .tclkmiss = 0x03, .thsprep = 0x11, .thssett = 0x11, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 125, .rate_max = 130, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x11, .tclksett = 0x19, .tclkmiss = 0x03, .thsprep = 0x10, .thssett = 0x10, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 125, .rate_max = 200, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x11, .tclksett = 0x19, .tclkmiss = 0x03, .thsprep = 0x0F, .thssett = 0x0F, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 125, .rate_max = 300, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x11, .tclksett = 0x19, .tclkmiss = 0x03, .thsprep = 0x0D, .thssett = 0x0E, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 125, .rate_max = 400, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x11, .tclksett = 0x19, .tclkmiss = 0x03, .thsprep = 0x0C, .thssett = 0x0D, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 125, .rate_max = 700, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x11, .tclksett = 0x19, .tclkmiss = 0x03, .thsprep = 0x0B, .thssett = 0x0C, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 125, .rate_max = 720, .t = .{ .tinit = 0x000124F9, .tclkprep = 0x11, .tclksett = 0x19, .tclkmiss = 0x03, .thsprep = 0x0A, .thssett = 0x0B, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 120, .rate_max = 90, .t = .{ .tinit = 0x00011941, .tclkprep = 0x10, .tclksett = 0x18, .tclkmiss = 0x03, .thsprep = 0x11, .thssett = 0x11, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 120, .rate_max = 100, .t = .{ .tinit = 0x00011941, .tclkprep = 0x10, .tclksett = 0x18, .tclkmiss = 0x03, .thsprep = 0x10, .thssett = 0x10, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 120, .rate_max = 130, .t = .{ .tinit = 0x00011941, .tclkprep = 0x10, .tclksett = 0x18, .tclkmiss = 0x03, .thsprep = 0x0F, .thssett = 0x0F, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 120, .rate_max = 200, .t = .{ .tinit = 0x00011941, .tclkprep = 0x10, .tclksett = 0x18, .tclkmiss = 0x03, .thsprep = 0x0E, .thssett = 0x0E, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 120, .rate_max = 300, .t = .{ .tinit = 0x00011941, .tclkprep = 0x10, .tclksett = 0x18, .tclkmiss = 0x03, .thsprep = 0x0C, .thssett = 0x0D, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 120, .rate_max = 400, .t = .{ .tinit = 0x00011941, .tclkprep = 0x10, .tclksett = 0x18, .tclkmiss = 0x03, .thsprep = 0x0B, .thssett = 0x0C, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 120, .rate_max = 700, .t = .{ .tinit = 0x00011941, .tclkprep = 0x10, .tclksett = 0x18, .tclkmiss = 0x03, .thsprep = 0x0A, .thssett = 0x0B, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 120, .rate_max = 720, .t = .{ .tinit = 0x00011941, .tclkprep = 0x10, .tclksett = 0x18, .tclkmiss = 0x03, .thsprep = 0x09, .thssett = 0x0A, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 100, .rate_max = 90, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x0D, .tclksett = 0x13, .tclkmiss = 0x02, .thsprep = 0x0E, .thssett = 0x0E, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 100, .rate_max = 100, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x0D, .tclksett = 0x13, .tclkmiss = 0x02, .thsprep = 0x0D, .thssett = 0x0D, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 100, .rate_max = 130, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x0D, .tclksett = 0x13, .tclkmiss = 0x02, .thsprep = 0x0C, .thssett = 0x0C, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 100, .rate_max = 200, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x0D, .tclksett = 0x13, .tclkmiss = 0x02, .thsprep = 0x0B, .thssett = 0x0B, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 100, .rate_max = 300, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x0D, .tclksett = 0x13, .tclkmiss = 0x02, .thsprep = 0x0A, .thssett = 0x0A, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 100, .rate_max = 400, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x0D, .tclksett = 0x13, .tclkmiss = 0x02, .thsprep = 0x09, .thssett = 0x09, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 100, .rate_max = 700, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x0D, .tclksett = 0x13, .tclkmiss = 0x02, .thsprep = 0x08, .thssett = 0x08, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 100, .rate_max = 720, .t = .{ .tinit = 0x0000EA61, .tclkprep = 0x0D, .tclksett = 0x13, .tclkmiss = 0x02, .thsprep = 0x08, .thssett = 0x07, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 80, .rate_max = 90, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x0A, .tclksett = 0x0F, .tclkmiss = 0x01, .thsprep = 0x0A, .thssett = 0x0A, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 80, .rate_max = 100, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x0A, .tclksett = 0x0F, .tclkmiss = 0x01, .thsprep = 0x0A, .thssett = 0x0A, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 80, .rate_max = 130, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x0A, .tclksett = 0x0F, .tclkmiss = 0x01, .thsprep = 0x09, .thssett = 0x09, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 80, .rate_max = 200, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x0A, .tclksett = 0x0F, .tclkmiss = 0x01, .thsprep = 0x08, .thssett = 0x08, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 80, .rate_max = 300, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x0A, .tclksett = 0x0F, .tclkmiss = 0x01, .thsprep = 0x07, .thssett = 0x07, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 80, .rate_max = 400, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x0A, .tclksett = 0x0F, .tclkmiss = 0x01, .thsprep = 0x07, .thssett = 0x07, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 80, .rate_max = 700, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x0A, .tclksett = 0x0F, .tclkmiss = 0x01, .thsprep = 0x06, .thssett = 0x06, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 80, .rate_max = 720, .t = .{ .tinit = 0x0000BB81, .tclkprep = 0x0A, .tclksett = 0x0F, .tclkmiss = 0x01, .thsprep = 0x06, .thssett = 0x05, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 75, .rate_max = 90, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x0A, .tclksett = 0x0E, .tclkmiss = 0x01, .thsprep = 0x09, .thssett = 0x09, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 75, .rate_max = 100, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x0A, .tclksett = 0x0E, .tclkmiss = 0x01, .thsprep = 0x09, .thssett = 0x09, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 75, .rate_max = 130, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x0A, .tclksett = 0x0E, .tclkmiss = 0x01, .thsprep = 0x08, .thssett = 0x08, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 75, .rate_max = 200, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x0A, .tclksett = 0x0E, .tclkmiss = 0x01, .thsprep = 0x07, .thssett = 0x07, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 75, .rate_max = 300, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x0A, .tclksett = 0x0E, .tclkmiss = 0x01, .thsprep = 0x06, .thssett = 0x06, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 75, .rate_max = 400, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x0A, .tclksett = 0x0E, .tclkmiss = 0x01, .thsprep = 0x06, .thssett = 0x06, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 75, .rate_max = 700, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x0A, .tclksett = 0x0E, .tclkmiss = 0x01, .thsprep = 0x06, .thssett = 0x05, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 75, .rate_max = 720, .t = .{ .tinit = 0x0000AFC9, .tclkprep = 0x0A, .tclksett = 0x0E, .tclkmiss = 0x01, .thsprep = 0x06, .thssett = 0x05, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 50, .rate_max = 90, .t = .{ .tinit = 0x00007531, .tclkprep = 0x06, .tclksett = 0x08, .tclkmiss = 0x01, .thsprep = 0x05, .thssett = 0x05, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 50, .rate_max = 100, .t = .{ .tinit = 0x00007531, .tclkprep = 0x06, .tclksett = 0x08, .tclkmiss = 0x01, .thsprep = 0x05, .thssett = 0x05, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 50, .rate_max = 130, .t = .{ .tinit = 0x00007531, .tclkprep = 0x06, .tclksett = 0x08, .tclkmiss = 0x01, .thsprep = 0x04, .thssett = 0x04, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 50, .rate_max = 200, .t = .{ .tinit = 0x00007531, .tclkprep = 0x06, .tclksett = 0x08, .tclkmiss = 0x01, .thsprep = 0x04, .thssett = 0x04, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 50, .rate_max = 300, .t = .{ .tinit = 0x00007531, .tclkprep = 0x06, .tclksett = 0x08, .tclkmiss = 0x01, .thsprep = 0x03, .thssett = 0x03, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 50, .rate_max = 400, .t = .{ .tinit = 0x00007531, .tclkprep = 0x06, .tclksett = 0x08, .tclkmiss = 0x01, .thsprep = 0x03, .thssett = 0x03, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 50, .rate_max = 700, .t = .{ .tinit = 0x00007531, .tclkprep = 0x06, .tclksett = 0x08, .tclkmiss = 0x01, .thsprep = 0x03, .thssett = 0x03, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
    .{ .mode = 0, .pclka = 50, .rate_max = 720, .t = .{ .tinit = 0x00007531, .tclkprep = 0x06, .tclksett = 0x08, .tclkmiss = 0x01, .thsprep = 0x02, .thssett = 0x02, .tclkzero = 0, .tclkpre = 0, .tclkpost = 0, .tclktrl = 0, .thszero = 0, .thstrl = 0, .thsexit = 0, .tlpx = 0 } },
};

pub const FindError = error{ InvalidArg, NotSupported };

/// Compute PLL output frequency in MHz: `f = fMAIN * (N + NF) / (IDIV * PMUL)`.
pub fn computeFreq(pll: *const Pll, mosc_mhz: u8) u32 {
    const idiv: u32 = idiv_div_table[pll.idiv & 0x3];
    const pmul: u32 = pmul_div_table[pll.pmul & 0x3];
    const nf_x100: u32 = nf_x100_table[pll.nfmul & 0x3];
    const n_x100: u32 = @as(u32, pll.nmul_int) * pll_percent_scale + nf_x100;
    const numerator: u32 = @as(u32, mosc_mhz) * n_x100;
    const denom: u32 = idiv * pmul * pll_percent_scale;
    return if (denom == 0) 0 else numerator / denom;
}

fn lookupTiming(tbl: []const TableRow, pclka: u8, rate_mbps: u16, mode_flag: u8) ?Timing {
    for (tbl) |row| {
        if (row.mode == mode_flag and row.pclka == pclka and row.rate_max >= rate_mbps) {
            return row.t;
        }
    }
    return null;
}

pub fn findTiming(mode: u8, pclka_mhz: u8, rate_mbps: u16) FindError!Timing {
    if (mode != mode_dsi_host and mode != mode_csi_device) return error.InvalidArg;
    if (rate_mbps < line_rate_min_mbps or rate_mbps > line_rate_max_mbps) return error.InvalidArg;
    const tbl: []const TableRow = if (mode == mode_dsi_host) &dsi_table else &csi_table;
    return lookupTiming(tbl, pclka_mhz, rate_mbps, mode) orelse error.NotSupported;
}

const std = @import("std");
const mt = @This();

test "computeFreq matches HUM 64.2.2 formula" {
    const pll: mt.Pll = .{ .idiv = 0, .pmul = 1, .nfmul = 3, .nmul_int = 100 };
    try std.testing.expectEqual(@as(u32, 1206), mt.computeFreq(&pll, 24));
    const pll_third: mt.Pll = .{ .idiv = 1, .pmul = 2, .nfmul = 1, .nmul_int = 150 };
    try std.testing.expectEqual(@as(u32, 450), mt.computeFreq(&pll_third, 24));
}

test "findTiming resolves DSI and CSI buckets and rejects bad inputs" {
    try std.testing.expectEqual(@as(usize, 36), mt.dsi_table.len);
    try std.testing.expectEqual(@as(usize, 48), mt.csi_table.len);
    const t_dsi = try mt.findTiming(mt.mode_dsi_host, 125, 95);
    try std.testing.expectEqual(@as(u32, 0x000124F9), t_dsi.tinit);
    try std.testing.expectEqual(@as(u8, 0x58), t_dsi.tclkpost);
    const t_csi = try mt.findTiming(mt.mode_csi_device, 50, 720);
    try std.testing.expectEqual(@as(u32, 0x00007531), t_csi.tinit);
    try std.testing.expectError(error.InvalidArg, mt.findTiming(2, 125, 100));
    try std.testing.expectError(error.InvalidArg, mt.findTiming(mt.mode_dsi_host, 125, 79));
    try std.testing.expectError(error.InvalidArg, mt.findTiming(mt.mode_dsi_host, 125, 721));
    try std.testing.expectError(error.NotSupported, mt.findTiming(mt.mode_dsi_host, 99, 100));
}

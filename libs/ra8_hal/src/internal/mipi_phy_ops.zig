//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MIPI D-PHY status decode and dual-mode arbitration (HUM Ch 64). Pure
//! functions over register snapshots; the HAL export and the register reads
//! live in mipi_phy_ops.zig (RA8FW-575).

pub const base_addr: usize = 0x40346C00;
pub const off_sfr: usize = 0x01C;
pub const off_ocr: usize = 0x020;
pub const off_mdc: usize = 0x048;

pub const sfr_pwrsf: u32 = 0x001;
pub const sfr_pllsf: u32 = 0x100;
pub const sfr_ready_mask: u32 = sfr_pwrsf | sfr_pllsf;
pub const ocr_dphyen: u32 = 0x1;
pub const mdc_hosten: u32 = 0x1;

/// DPHYPLFCR MOSC input window, MHz (HUM 64.2.2 p 3823).
pub const mosc_min_mhz: u8 = 8;
pub const mosc_max_mhz: u8 = 48;
/// Line rate per lane = PLL output / 2 (HUM 64.2.2 p 3824).
pub const lane_rate_div: u32 = 2;
pub const hz_per_mhz: u32 = 1_000_000;

/// MSTPCRC bit 10 (MIPI DSI, HUM 11.2.8 Table 11.13 p 446 / Ch 64.4.2 p 3838),
/// as ra8_mstp_t (k_ra8_mstp_reg_c = 2).
pub const mstp_id: u16 = (2 << 8) | 10;

pub const mode_csi_device: u8 = 0;
pub const mode_dsi_host: u8 = 1;

pub const State = enum(u8) { off = 0, idle = 1, ldo_up = 2, pll_run = 3, run = 4 };
pub const Dual = enum(u8) { off = 0, alternate = 1, dsi_priority = 2, csi_priority = 3 };

/// Mirror of ra8_mipi_phy_status_decoded_t.
pub const Status = extern struct {
    ldo_ready: bool,
    pll_locked: bool,
    phy_ready: bool,
    raw: u32,
};

pub fn moscOk(mosc_mhz: u8) bool {
    return mosc_mhz >= mosc_min_mhz and mosc_mhz <= mosc_max_mhz;
}

pub fn decodeStatus(sfr: u32) Status {
    return .{
        .ldo_ready = (sfr & sfr_pwrsf) != 0,
        .pll_locked = (sfr & sfr_pllsf) != 0,
        .phy_ready = (sfr & sfr_ready_mask) == sfr_ready_mask,
        .raw = sfr,
    };
}

/// HUM 64.3.1 start-up order: PWRSF, then PLLSF, then DPHYEN.
pub fn state(stopped: bool, sfr: u32, ocr: u32) State {
    if (stopped) return .off;
    if ((sfr & sfr_pwrsf) == 0) return .idle;
    if ((sfr & sfr_pllsf) == 0) return .ldo_up;
    if ((ocr & ocr_dphyen) != 0) return .run;
    return .pll_run;
}

/// DPHYMDC resets to 0 (CSI device), which is also the stopped answer.
pub fn activeMode(stopped: bool, mdc: u32) u8 {
    if (stopped) return mode_csi_device;
    return if ((mdc & mdc_hosten) != 0) mode_dsi_host else mode_csi_device;
}

pub fn dualFromInt(raw: u8) ?Dual {
    return switch (raw) {
        0...3 => @fromBackingInt(@intCast(raw)),
        else => null,
    };
}

pub fn canAcquire(dual: Dual, requestor: u8) bool {
    return switch (requestor) {
        mode_dsi_host => dual != .csi_priority,
        mode_csi_device => dual != .dsi_priority,
        else => false,
    };
}

/// Hz -> whole MHz for RFREQ; null when it overflows the 8-bit field.
pub fn pclkaMhz(hz: u32) ?u8 {
    const mhz = hz / hz_per_mhz;
    return if (mhz > 255) null else @intCast(mhz);
}

// --- tests ---

const std = @import("std");
const ops = @This();

test "Status mirrors ra8_mipi_phy_status_decoded_t" {
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(ops.Status));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(ops.Status, "phy_ready"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(ops.Status, "raw"));
}

test "decodeStatus splits PWRSF and PLLSF and keeps the raw word" {
    const s = ops.decodeStatus(0xDEAD_0101);
    try std.testing.expect(s.ldo_ready and s.pll_locked and s.phy_ready);
    try std.testing.expectEqual(@as(u32, 0xDEAD_0101), s.raw);
    const half = ops.decodeStatus(0x001);
    try std.testing.expect(half.ldo_ready and !half.pll_locked and !half.phy_ready);
}

test "state follows the start-up order" {
    try std.testing.expectEqual(ops.State.off, ops.state(true, 0x101, 1));
    try std.testing.expectEqual(ops.State.idle, ops.state(false, 0x100, 1));
    try std.testing.expectEqual(ops.State.ldo_up, ops.state(false, 0x001, 1));
    try std.testing.expectEqual(ops.State.pll_run, ops.state(false, 0x101, 0));
    try std.testing.expectEqual(ops.State.run, ops.state(false, 0x101, 1));
}

test "activeMode reads HOSTEN and reports CSI while stopped" {
    try std.testing.expectEqual(ops.mode_csi_device, ops.activeMode(true, 1));
    try std.testing.expectEqual(ops.mode_dsi_host, ops.activeMode(false, 1));
    try std.testing.expectEqual(ops.mode_csi_device, ops.activeMode(false, 0xFFFF_FFFE));
}

test "dual-mode values and arbitration" {
    try std.testing.expectEqual(ops.Dual.csi_priority, ops.dualFromInt(3).?);
    try std.testing.expect(ops.dualFromInt(4) == null);
    try std.testing.expect(!ops.canAcquire(.csi_priority, ops.mode_dsi_host));
    try std.testing.expect(ops.canAcquire(.dsi_priority, ops.mode_dsi_host));
    try std.testing.expect(!ops.canAcquire(.dsi_priority, ops.mode_csi_device));
    try std.testing.expect(ops.canAcquire(.alternate, ops.mode_csi_device));
    try std.testing.expect(!ops.canAcquire(.off, 2));
}

test "MOSC window and PCLKA MHz conversion" {
    try std.testing.expect(!ops.moscOk(7));
    try std.testing.expect(ops.moscOk(8) and ops.moscOk(48));
    try std.testing.expect(!ops.moscOk(49));
    try std.testing.expectEqual(@as(u8, 120), ops.pclkaMhz(120_999_999).?);
    try std.testing.expectEqual(@as(u8, 255), ops.pclkaMhz(255_999_999).?);
    try std.testing.expect(ops.pclkaMhz(256_000_000) == null);
}

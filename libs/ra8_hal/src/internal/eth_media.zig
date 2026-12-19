//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESWM media mux: select a port's RGMII mode and release its block.
//!
//! [Ring 2 / HAL] {World: S}
//!
//! The media half of the Ethernet HAL, kept apart from the frame-level NIC
//! API in ra8_eth.c. Choosing how a port talks to its PHY, and taking that
//! port's interface block out of reset, happens once during bring-up and has
//! nothing in common with opening a NIC or moving frames.
//!
//! The register window is a parameter, so the write order can be tested on
//! ordinary memory; `hardware()` is the one place the ESWM addresses live,
//! matching `ra8_ether` registers.

/// ESWM register block base (`ra8_ether` registers `k_ra8_eswm_base_addr`).
pub const eswm_base: usize = 0x403C_8000;
/// MIIRR, MIICR0 and MIICR1 offsets from the ESWM base.
pub const off_miirr: usize = 0x1_9400;
pub const off_miicr0: usize = 0x1_9404;
pub const off_miicr1: usize = 0x1_9408;

/// MIICR.MIISEL = RGMII (bits 1:0).
const miicr_miisel_rgmii: u32 = 1;
/// MIICR.TXCIDE: TXC internal delay.
const miicr_txcide: u32 = 1 << 12;
/// MIIRR.RGRSTm: 0 = reset, 1 = enable.
const miirr_rgrst0: u32 = 1 << 0;
const miirr_rgrst1: u32 = 1 << 1;

/// Highest valid `ra8_eth_mii_port_t` (`k_ra8_eth_mii_port_1`).
pub const port_max: u8 = 1;

pub const Error = error{InvalidPort};

/// The three media-interface registers one select touches.
pub const Window = struct {
    miirr: *volatile u32,
    miicr0: *volatile u32,
    miicr1: *volatile u32,
};

/// The real ESWM registers.
pub fn hardware() Window {
    return .{
        .miirr = @ptrFromInt(eswm_base + off_miirr),
        .miicr0 = @ptrFromInt(eswm_base + off_miicr0),
        .miicr1 = @ptrFromInt(eswm_base + off_miicr1),
    };
}

/// Route `port`'s pins to RGMII, then bring its RGMII block out of reset.
///
/// Per HUM Ch 29.2.1.1, RGRSTm must be set to 0 (reset) while changing MIICRm,
/// then set to 1 (release). Clearing RGRSTm first ensures deterministic recovery
/// across warm resets where RGRSTm was already asserted by a previous run.
/// HUM Ch 29 "Layer 3 Ethernet Switch Module (ESWM)" p 1287;
/// HUM Ch 29.2.1.1 "MIIRR : Media-independent Interface Reset Register" p 1289.
pub fn rgmiiSelect(window: Window, port: u8) Error!void {
    if (port > port_max) return error.InvalidPort;
    const miicr = if (port == 0) window.miicr0 else window.miicr1;
    const rgrst = if (port == 0) miirr_rgrst0 else miirr_rgrst1;
    window.miirr.* = window.miirr.* & ~rgrst;
    miicr.* = miicr_txcide | miicr_miisel_rgmii;
    window.miirr.* = window.miirr.* | rgrst;
}

// --- tests ---

const std = @import("std");
const eth_media = @This();

const Regs = struct {
    miirr: u32 = 0,
    miicr0: u32 = 0,
    miicr1: u32 = 0,

    fn window(self: *Regs) eth_media.Window {
        return .{ .miirr = &self.miirr, .miicr0 = &self.miicr0, .miicr1 = &self.miicr1 };
    }
};

const rgmii_mode = eth_media.miicr_txcide | eth_media.miicr_miisel_rgmii;

test "port 1 selects RGMII on MIICR1 and enables RGRST1 only" {
    var regs = Regs{};
    try eth_media.rgmiiSelect(regs.window(), 1);
    try std.testing.expectEqual(rgmii_mode, regs.miicr1);
    try std.testing.expectEqual(@as(u32, 0), regs.miicr0);
    try std.testing.expectEqual(eth_media.miirr_rgrst1, regs.miirr);
}

test "port 0 selects RGMII on MIICR0 and enables RGRST0 only" {
    var regs = Regs{};
    try eth_media.rgmiiSelect(regs.window(), 0);
    try std.testing.expectEqual(rgmii_mode, regs.miicr0);
    try std.testing.expectEqual(@as(u32, 0), regs.miicr1);
    try std.testing.expectEqual(eth_media.miirr_rgrst0, regs.miirr);
}

test "MIIRR keeps the other port's enable bits" {
    var regs = Regs{ .miirr = eth_media.miirr_rgrst0 | (1 << 8) };
    try eth_media.rgmiiSelect(regs.window(), 1);
    const want = eth_media.miirr_rgrst0 | eth_media.miirr_rgrst1 | (1 << 8);
    try std.testing.expectEqual(want, regs.miirr);
}

test "port 1 clears and releases RGRST1 when already set across warm reset" {
    var regs = Regs{ .miirr = eth_media.miirr_rgrst1 };
    try eth_media.rgmiiSelect(regs.window(), 1);
    try std.testing.expectEqual(rgmii_mode, regs.miicr1);
    try std.testing.expectEqual(eth_media.miirr_rgrst1, regs.miirr);
}

test "an out-of-range port is refused and touches nothing" {
    var regs = Regs{};
    try std.testing.expectError(error.InvalidPort, eth_media.rgmiiSelect(regs.window(), 2));
    try std.testing.expectEqual(Regs{}, regs);
}

test "hardware window matches the ESWM map in ra8_ether_regs.h" {
    const window = eth_media.hardware();
    try std.testing.expectEqual(@as(usize, 0x403E_1400), @intFromPtr(window.miirr));
    try std.testing.expectEqual(@as(usize, 0x403E_1404), @intFromPtr(window.miicr0));
    try std.testing.expectEqual(@as(usize, 0x403E_1408), @intFromPtr(window.miicr1));
}

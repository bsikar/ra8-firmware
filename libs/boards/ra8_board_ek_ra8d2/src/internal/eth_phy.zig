//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The off-board Ethernet PHY on the EK-RA8D2: a MaxLinear GPY111 (PEF7071).
//! Two unrelated-looking jobs, both of them "get this chip into a usable
//! state": the hardware reset line, which is GPIO and must run before any
//! clock exists, and the chip-init over MDIO, which needs the RMAC up first.

const busy_wait = @import("busy_wait.zig");
const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const pins = @import("eth_pins.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;

/// Reset-pulse lengths, in nop iterations. Both are minimums from the GPY111
/// datasheet (Section 4.1 "Power-on and Reset Sequence"), held before any timer
/// this board owns is running. At 1 GHz Cortex-M85 clock frequency (1-2 cycles
/// per loop iteration), 25M / 80M iterations provide deterministic >= 25 ms /
/// >= 80 ms timings across repeated warm-reset cycles.
pub const Reset = struct {
    /// >= 15 ms with RSTN low (datasheet specifies >= 15 ms; 25,000,000 nop
    /// iterations guarantees >= 25 ms on Cortex-M85).
    pub const low_iters: u32 = 25_000_000;
    /// >= 60 ms after RSTN releases, before the first MDIO access (datasheet
    /// specifies >= 60 ms; 80,000,000 nop iterations guarantees >= 80 ms).
    pub const post_iters: u32 = 80_000_000;
    /// Cap on polling BMCR.RESET for its self-clear.
    pub const soft_spin: u32 = 4096;
    /// Cap on polling BMSR for auto-negotiation complete and link up.
    /// At 1 MHz MDC, 25,000 reads provide a ~2.0 s bounded wait.
    pub const an_spin: u32 = 25_000;
};

/// Clause-22 register numbers and the bit fields this board writes.
pub const Reg = struct {
    pub const bmcr: u8 = 0;
    pub const bmsr: u8 = 1;
    pub const anar: u8 = 4;
    pub const gbcr: u8 = 9;
    /// GPY111 vendor register carrying the RGMII skew fields.
    pub const miictrl: u8 = 0x17;
};

pub const Bits = struct {
    /// BMCR.RESET, self-clearing.
    pub const bmcr_reset: u16 = 0x8000;
    pub const bmcr_an_enable: u16 = 0x1000;
    pub const bmcr_an_restart: u16 = 0x0200;
    /// BMSR bits (IEEE 802.3 Clause 22 / GPY111 register 1).
    pub const bmsr_link_up: u16 = 0x0004;
    pub const bmsr_an_complete: u16 = 0x0020;
    /// All-ones Clause-22 MDIO read indicating no PHY drove the turnaround/data window
    /// (floating MDIO pull-up while the PHY is in reset or not responding).
    pub const mdio_invalid: u16 = 0xFFFF;
    /// MIICTRL RXSKEW field [14:12].
    pub const rxskew_mask: u16 = 0x7000;
    /// RXSKEW = 0b010, i.e. 1.0 ns.
    pub const rxskew_1p0ns: u16 = 0x2000;
    /// Advertise 100F / 100H / 10F / 10H.
    pub const anar_value: u16 = 0x01E1;
    /// 1000BASE-T deliberately not advertised, so the link settles at 100 Mbit
    /// full duplex and the RMAC's MII-mode internal interface stays valid.
    pub const gbcr_value: u16 = 0x0000;
};

/// MDIO address of the on-board PHY, strapped to 0.
pub const addr: u8 = 0;

/// Pulse RSTN low then high, with the datasheet dwells either side.
///
/// Runs before the pin routing, because a PHY still in reset must not see
/// RGMII traffic, and before any clock, which is why the dwells are nops.
pub fn hardwareReset() u16 {
    const init_err = hal.ra8_gpio_output_init(pins.rstn, vocab.Level.low);
    if (init_err != Err.ok) return init_err;

    busy_wait.spin(Reset.low_iters);

    // Off target this cannot fail: output_init already accepted this fixed
    // mapped P708 pin. Forwarded rather than ignored all the same.
    const write_err = hal.ra8_gpio_write(pins.rstn, vocab.Level.high);
    if (write_err != Err.ok) return write_err;

    busy_wait.spin(Reset.post_iters);
    return Err.ok;
}

fn read(reg: u8, out: *u16) u16 {
    return hal.ra8_rmac_mdio_c22_read(vocab.Eth.rmac_port, addr, reg, out);
}

fn write(reg: u8, value: u16) u16 {
    return hal.ra8_rmac_mdio_c22_write(vocab.Eth.rmac_port, addr, reg, value);
}

/// Assert BMCR.RESET and wait for the PHY to clear it.
fn softReset() u16 {
    const err = write(Reg.bmcr, Bits.bmcr_reset);
    if (err != Err.ok) return err;

    var spins: u32 = 0;
    while (spins < Reset.soft_spin) : (spins += 1) {
        var bmcr: u16 = 0;
        const read_err = read(Reg.bmcr, &bmcr);
        if (read_err != Err.ok) return read_err;
        if ((bmcr & Bits.bmcr_reset) == 0) return Err.ok;
    }
    return Err.hw_timeout;
}

/// Set the receive clock skew to 1.0 ns, leaving the rest of MIICTRL alone.
fn setRgmiiSkew() u16 {
    var miictrl: u16 = 0;
    const read_err = read(Reg.miictrl, &miictrl);
    if (read_err != Err.ok) return read_err;
    if (miictrl == Bits.mdio_invalid) return Err.hw_timeout;

    miictrl = (miictrl & ~Bits.rxskew_mask) | Bits.rxskew_1p0ns;
    return write(Reg.miictrl, miictrl);
}

/// Advertise 10/100 only, then restart auto-negotiation.
fn startAutoneg() u16 {
    const anar_err = write(Reg.anar, Bits.anar_value);
    if (anar_err != Err.ok) return anar_err;

    const gbcr_err = write(Reg.gbcr, Bits.gbcr_value);
    if (gbcr_err != Err.ok) return gbcr_err;

    return write(Reg.bmcr, Bits.bmcr_an_enable | Bits.bmcr_an_restart);
}

/// Poll BMSR for auto-negotiation complete and link up (HUM Ch 33.4.1.2).
/// Bounded poll: returns ok when link and autoneg are complete, or ok on timeout
/// if no link partner is connected so headless and bare-metal boots do not hang.
pub fn waitForAutoneg() u16 {
    var spins: u32 = 0;
    while (spins < Reset.an_spin) : (spins += 1) {
        var bmsr: u16 = 0;
        const read_err = read(Reg.bmsr, &bmsr);
        if (read_err != Err.ok) return read_err;
        // Reject all-ones floating-bus reads (no PHY driving MDIO); otherwise every
        // BMSR bit reads 1 and falsely reports auto-negotiation complete + link up.
        if (bmsr != Bits.mdio_invalid and (bmsr & (Bits.bmsr_an_complete | Bits.bmsr_link_up)) == (Bits.bmsr_an_complete | Bits.bmsr_link_up)) {
            return Err.ok;
        }
    }
    return Err.ok;
}

/// Soft-reset the PHY, fix the RGMII receive skew, restart negotiating, and
/// wait for auto-negotiation to complete. Needs the RMAC up, since every step
/// rides MDIO.
pub fn chipInit() u16 {
    const reset_err = softReset();
    if (reset_err != Err.ok) return reset_err;

    const skew_err = setRgmiiSkew();
    if (skew_err != Err.ok) return skew_err;

    const an_err = startAutoneg();
    if (an_err != Err.ok) return an_err;

    return waitForAutoneg();
}

test "the hardware reset drives RSTN low then releases it" {
    reset();
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.hardwareReset());
    try std.testing.expectEqual(@as(u32, 0), gpio_level);
    try std.testing.expectEqual(@as(u32, 1), gpio_write_level);
}

const std = @import("std");
const eth_phy = @This();

const Access = struct { reg: u8, value: u16 };

var writes: [16]Access = undefined;
var writes_len: usize = 0;
var reads_len: usize = 0;
var test_write_err: u16 = 0;
var test_read_err: u16 = 0;
var bmcr_clears_after: u32 = 0;
var miictrl_value: u16 = 0;
var bmsr_value: u16 = eth_phy.Bits.bmsr_an_complete | eth_phy.Bits.bmsr_link_up;
var gpio_pin: u16 = 0;
var gpio_level: u32 = 0xFFFF;
var gpio_init_err: u16 = 0;
var gpio_write_err: u16 = 0;
var gpio_write_level: u32 = 0xFFFF;
var last_port: u8 = 0xFF;
var last_addr: u8 = 0xFF;

fn reset() void {
    eth_phy.setHooks(.{
        .rmac_mdio_c22_write = &mockMdioWrite,
        .rmac_mdio_c22_read = &mockMdioRead,
        .gpio_output_init = &mockGpioOutputInit,
        .gpio_write = &mockGpioWrite,
    });
    writes_len = 0;
    reads_len = 0;
    test_write_err = 0;
    test_read_err = 0;
    bmcr_clears_after = 0;
    miictrl_value = 0;
    bmsr_value = eth_phy.Bits.bmsr_an_complete | eth_phy.Bits.bmsr_link_up;
    gpio_pin = 0;
    gpio_level = 0xFFFF;
    gpio_init_err = 0;
    gpio_write_err = 0;
    gpio_write_level = 0xFFFF;
    last_port = 0xFF;
    last_addr = 0xFF;
}

fn mockMdioWrite(port: u8, phy_addr: u8, reg_addr: u8, value: u16) u16 {
    last_port = port;
    last_addr = phy_addr;
    if (test_write_err != 0) return test_write_err;
    writes[writes_len] = .{ .reg = reg_addr, .value = value };
    writes_len += 1;
    return 0;
}

fn mockMdioRead(port: u8, phy_addr: u8, reg_addr: u8, out_value: *u16) u16 {
    last_port = port;
    last_addr = phy_addr;
    if (test_read_err != 0) return test_read_err;
    reads_len += 1;
    if (reg_addr == eth_phy.Reg.miictrl) {
        out_value.* = miictrl_value;
        return 0;
    }
    if (reg_addr == eth_phy.Reg.bmsr) {
        out_value.* = bmsr_value;
        return 0;
    }
    const cleared = reads_len > bmcr_clears_after;
    out_value.* = if (cleared) 0 else eth_phy.Bits.bmcr_reset;
    return 0;
}

fn mockGpioOutputInit(pin: u16, init_level: u8) u16 {
    if (gpio_init_err != 0) return gpio_init_err;
    gpio_pin = pin;
    gpio_level = init_level;
    return 0;
}

fn mockGpioWrite(pin: u16, level: u8) u16 {
    if (gpio_write_err != 0) return gpio_write_err;
    gpio_pin = pin;
    gpio_write_level = level;
    return 0;
}

fn find(reg: u8) ?u16 {
    for (writes[0..writes_len]) |w| {
        if (w.reg == reg) return w.value;
    }
    return null;
}

test "a refused reset pin stops the sequence there" {
    reset();
    gpio_init_err = eth_phy.Err.invalid_arg;
    try std.testing.expectEqual(eth_phy.Err.invalid_arg, eth_phy.hardwareReset());
    try std.testing.expectEqual(@as(u32, 0xFFFF), gpio_write_level);
}

test "a failed release is forwarded rather than swallowed" {
    reset();
    gpio_write_err = eth_phy.Err.invalid_arg;
    try std.testing.expectEqual(eth_phy.Err.invalid_arg, eth_phy.hardwareReset());
}

test "chip init resets, skews and negotiates in that order" {
    reset();
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.chipInit());
    try std.testing.expectEqual(@as(u8, eth_phy.Reg.bmcr), writes[0].reg);
    try std.testing.expectEqual(eth_phy.Bits.bmcr_reset, writes[0].value);
    try std.testing.expectEqual(@as(u8, eth_phy.Reg.miictrl), writes[1].reg);
    try std.testing.expectEqual(@as(u8, eth_phy.Reg.anar), writes[2].reg);
    try std.testing.expectEqual(@as(u8, eth_phy.Reg.gbcr), writes[3].reg);
    try std.testing.expectEqual(@as(u8, eth_phy.Reg.bmcr), writes[4].reg);
}

test "the skew write preserves every bit outside RXSKEW" {
    reset();
    miictrl_value = 0x8FFF;
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.chipInit());
    const written = find(eth_phy.Reg.miictrl).?;
    try std.testing.expectEqual(eth_phy.Bits.rxskew_1p0ns, written & eth_phy.Bits.rxskew_mask);
    try std.testing.expectEqual(
        @as(u16, 0x8FFF) & ~eth_phy.Bits.rxskew_mask,
        written & ~eth_phy.Bits.rxskew_mask,
    );
}

test "1000BASE-T is never advertised" {
    reset();
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.chipInit());
    try std.testing.expectEqual(@as(u16, 0), find(eth_phy.Reg.gbcr).?);
    try std.testing.expectEqual(eth_phy.Bits.anar_value, find(eth_phy.Reg.anar).?);
}

test "auto-negotiation is enabled and restarted in the closing BMCR write" {
    reset();
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.chipInit());
    const last = writes[writes_len - 1];
    try std.testing.expectEqual(@as(u8, eth_phy.Reg.bmcr), last.reg);
    try std.testing.expectEqual(
        eth_phy.Bits.bmcr_an_enable | eth_phy.Bits.bmcr_an_restart,
        last.value,
    );
}

test "a BMCR.RESET that never self-clears times out instead of hanging" {
    reset();
    bmcr_clears_after = eth_phy.Reset.soft_spin + 1;
    try std.testing.expectEqual(eth_phy.Err.hw_timeout, eth_phy.chipInit());
    try std.testing.expectEqual(eth_phy.Reset.soft_spin, @as(u32, @intCast(reads_len)));
}

test "a late self-clear inside the cap still succeeds" {
    reset();
    bmcr_clears_after = eth_phy.Reset.soft_spin - 1;
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.chipInit());
}

test "an MDIO read failure during the reset poll is forwarded" {
    reset();
    test_read_err = eth_phy.Err.hw_timeout;
    try std.testing.expectEqual(eth_phy.Err.hw_timeout, eth_phy.chipInit());
}

test "an MDIO write failure stops chip init at the first write" {
    reset();
    test_write_err = eth_phy.Err.invalid_arg;
    try std.testing.expectEqual(eth_phy.Err.invalid_arg, eth_phy.chipInit());
    try std.testing.expectEqual(@as(usize, 0), writes_len);
}

test "every MDIO access targets RMAC1 and the strapped PHY address" {
    reset();
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.chipInit());
    try std.testing.expectEqual(@as(u8, 1), last_port);
    try std.testing.expectEqual(eth_phy.addr, last_addr);
}

test "autoneg wait exits when link up and an complete assert" {
    reset();
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.waitForAutoneg());
}

test "autoneg wait returns ok on timeout when disconnected" {
    reset();
    bmsr_value = 0;
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.waitForAutoneg());
}

test "autoneg wait forwards mdio read error" {
    reset();
    test_read_err = eth_phy.Err.hw_timeout;
    try std.testing.expectEqual(eth_phy.Err.hw_timeout, eth_phy.waitForAutoneg());
}

test "autoneg wait rejects all-ones floating MDIO reads" {
    reset();
    bmsr_value = eth_phy.Bits.mdio_invalid;
    try std.testing.expectEqual(eth_phy.Err.ok, eth_phy.waitForAutoneg());
    try std.testing.expectEqual(eth_phy.Reset.an_spin, @as(u32, @intCast(reads_len)));
}

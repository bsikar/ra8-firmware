//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPIO pin-level ops (RA8FW-763), moved out of gpio: pin decode, the
//! PORTn PCNTR window, the PmnPFS address and the PWPR/PWPRS sequence.
//! HUM Ch 19 (I/O ports) and Ch 20.2 (PmnPFS, PWPR, PWPRS).

pub const port_max: u8 = 14;
pub const pin_max: u8 = 15;
pub const pin_count: usize = 16;

pub const port0_base: usize = 0x4040_0000;
pub const port_stride: usize = 0x20;
pub const off_pcntr1: usize = 0x00;
pub const off_pcntr2: usize = 0x04;
pub const off_pcntr3: usize = 0x08;
pub const high_half: u5 = 16;

pub const pfs_base: usize = 0x4040_0800;
pub const pwpr_addr: usize = 0x4040_0D0C;
pub const pwprs_addr: usize = 0x4040_0D14;
pub const pwpr_pfswe: u8 = 1 << 6;
pub const pwpr_b0wi: u8 = 1 << 7;
pub const dscr_shift: u5 = 10;
pub const dscr_mask: u32 = 0x0000_0C00;

pub const Status = enum { ok, invalid_port, invalid_pin };

pub const Pin = struct { port: u8, bit: u8 };

/// RA8_PIN_PORT / RA8_PIN_PIN with the range checks every op starts with.
pub fn decode(pin: u16) union(enum) { pin: Pin, err: Status } {
    const port: u8 = @truncate(pin >> 8);
    const bit: u8 = @truncate(pin);
    if (port > port_max) return .{ .err = .invalid_port };
    if (bit > pin_max) return .{ .err = .invalid_pin };
    return .{ .pin = .{ .port = port, .bit = bit } };
}

pub fn portReg(port: u8, off: usize) usize {
    return port0_base + @as(usize, port) * port_stride + off;
}

pub fn pfsAddr(p: Pin) usize {
    return pfs_base + (@as(usize, p.port) * pin_count + p.bit) * 4;
}

pub fn mask(p: Pin) u32 {
    return @as(u32, 1) << @intCast(p.bit);
}

/// Pack `(port, pin)` into the 16-bit `Ra8Pin` identifier `(port << 8) | pin`.
pub fn encodePin(port: u8, pin: u8) u16 {
    return (@as(u16, port) << 8) | @as(u16, pin);
}

/// PCNTR3 value: POSR (low half) sets the pin, PORR (high half) clears it.
pub fn writeValue(p: Pin, high: bool) u32 {
    return if (high) mask(p) else mask(p) << high_half;
}

/// Atomic port-wide PCNTR3 value: low 16 bits = POSR (`set_mask`), high 16 bits = PORR (`clear_mask`).
pub fn portWriteMaskedValue(set_mask: u16, clear_mask: u16) u32 {
    return @as(u32, set_mask) | (@as(u32, clear_mask) << high_half);
}

/// Toggle from the current PCNTR1 (PODR is bits 31:16).
pub fn toggleValue(p: Pin, pcntr1: u32) u32 {
    return writeValue(p, ((pcntr1 >> high_half) & mask(p)) == 0);
}

pub fn levelOf(p: Pin, pcntr2: u32) bool {
    return (pcntr2 & mask(p)) != 0;
}

pub fn withDscr(pfs: u32, dscr: u8) u32 {
    return (pfs & ~dscr_mask) | ((@as(u32, dscr) << dscr_shift) & dscr_mask);
}

/// HUM 20.2.5/20.2.6: B0WI cleared before PFSWE, both NS and Secure paths.
pub fn unlock(hw: anytype) void {
    hw.write8(pwpr_addr, 0);
    hw.write8(pwpr_addr, pwpr_pfswe);
    hw.write8(pwprs_addr, 0);
    hw.write8(pwprs_addr, pwpr_pfswe);
}

pub fn lock(hw: anytype) void {
    hw.write8(pwpr_addr, 0);
    hw.write8(pwpr_addr, pwpr_b0wi);
    hw.write8(pwprs_addr, 0);
    hw.write8(pwprs_addr, pwpr_b0wi);
}

// ---- Init, routing and IRQ helpers (RA8FW-767) ------------------------

pub const pfs_podr: u32 = 0x0000_0001;
pub const pfs_pdr: u32 = 0x0000_0004;
pub const pfs_pcr: u32 = 0x0000_0010;
pub const pfs_ncodr: u32 = 0x0000_0040;
pub const pfs_isel: u32 = 0x0000_4000;
pub const pfs_asel: u32 = 0x0000_8000;
pub const pfs_pmr: u32 = 0x0001_0000;
pub const psel_shift: u5 = 24;
pub const psel_mask: u32 = 0x1F00_0000;
pub const pull_up: u8 = 1;
pub const irq_num_max: u8 = 15;
pub const irq_event_base: u16 = 1;

/// Extended peripheral pin configuration flags for PmnPFS (HUM Ch 20.2.4).
pub const PeripheralOpts = struct {
    /// NMOS open-drain output (`NCODR`, bit 6) — e.g. I2C SDA/SCL.
    open_drain: bool = false,
    /// Internal pull-up resistor (`PCR`, bit 4).
    pull_up: bool = false,
    /// Drive capacity control (`DSCR`, bits 11:10; 0=low, 1=middle, 2=high-speed/mid, 3=high).
    drive_strength: u2 = 0,
};

/// Output: PDR, plus PODR when the initial level is high.
pub fn outputValue(high: bool) u32 {
    return pfs_pdr | (if (high) pfs_podr else 0);
}

/// Input: PDR clear; PCR only for pull-up (pull-down has no PFS bit).
pub fn inputValue(pull: u8) u32 {
    return if (pull == pull_up) pfs_pcr else 0;
}

/// Analog pin configuration: ASEL=1, PMR=0, PDR=0, PCR=0 (HUM Ch 20.2.4).
pub fn analogValue() u32 {
    return pfs_asel;
}

/// HUM 20.2.4: clear PMR, write PSEL with PMR = 0, then set PMR.
pub fn routeSteps(psel: u8) [3]u32 {
    const sel = (@as(u32, psel) << psel_shift) & psel_mask;
    return .{ 0, sel, pfs_pmr | sel };
}

/// HUM 20.2.4 safe peripheral transition with optional NCODR / PCR / DSCR flags.
pub fn routeStepsEx(psel: u8, opts: PeripheralOpts) [3]u32 {
    var cfg: u32 = (@as(u32, psel) << psel_shift) & psel_mask;
    if (opts.pull_up) cfg |= pfs_pcr;
    if (opts.open_drain) cfg |= pfs_ncodr;
    cfg |= @as(u32, opts.drive_strength) << dscr_shift;
    return .{ 0, cfg, pfs_pmr | cfg };
}

/// ELC event for external IRQn (IRQ0 is event 1).
pub fn irqEvent(irq_num: u8) u16 {
    return irq_event_base + irq_num;
}

/// Unlock PWPR/PWPRS, write each value to the PmnPFS register, re-lock.
pub fn program(hw: anytype, addr: usize, values: []const u32) void {
    unlock(hw);
    for (values) |v| hw.write32(addr, v);
    lock(hw);
}

const std = @import("std");
const gp = @This();

const Rec = struct {
    addrs: [8]usize = undefined,
    vals: [8]u8 = undefined,
    n: usize = 0,
    pub fn write8(self: *Rec, addr: usize, value: u8) void {
        self.addrs[self.n] = addr;
        self.vals[self.n] = value;
        self.n += 1;
    }
};

fn pinOf(v: u16) gp.Pin {
    return switch (gp.decode(v)) {
        .pin => |p| p,
        .err => unreachable,
    };
}

test "decode splits port and pin and checks both ranges" {
    const p = pinOf(0x0E0F);
    try std.testing.expectEqual(@as(u8, 14), p.port);
    try std.testing.expectEqual(@as(u8, 15), p.bit);
    try std.testing.expectEqual(gp.Status.invalid_port, gp.decode(0x0F00).err);
    try std.testing.expectEqual(gp.Status.invalid_pin, gp.decode(0x0010).err);
}

test "port and PFS addresses" {
    try std.testing.expectEqual(@as(usize, 0x4040_00A8), gp.portReg(5, gp.off_pcntr3));
    try std.testing.expectEqual(@as(usize, 0x4040_0800), gp.pfsAddr(pinOf(0x0000)));
    try std.testing.expectEqual(@as(usize, 0x4040_0B38), gp.pfsAddr(pinOf(0x0C0E)));
}

test "write uses POSR to set and PORR to clear" {
    const p = pinOf(0x0103);
    try std.testing.expectEqual(@as(u32, 0x0000_0008), gp.writeValue(p, true));
    try std.testing.expectEqual(@as(u32, 0x0008_0000), gp.writeValue(p, false));
}

test "toggle flips from PODR and read takes PIDR" {
    const p = pinOf(0x0002);
    try std.testing.expectEqual(@as(u32, 0x0004_0000), gp.toggleValue(p, 0x0004_0000));
    try std.testing.expectEqual(@as(u32, 0x0000_0004), gp.toggleValue(p, 0x0000_0004));
    try std.testing.expect(gp.levelOf(p, 0x0000_0004));
    try std.testing.expect(!gp.levelOf(p, 0x0004_0000));
}

test "drive strength only changes bits 11:10" {
    try std.testing.expectEqual(@as(u32, 0x0001_0C05), gp.withDscr(0x0001_0005, 3));
    try std.testing.expectEqual(@as(u32, 0x0001_0405), gp.withDscr(0x0001_0805, 1));
    try std.testing.expectEqual(@as(u32, 0x0000_0000), gp.withDscr(0x0000_0C00, 4));
}

test "unlock then lock write PWPR and PWPRS in order" {
    var r = Rec{};
    gp.unlock(&r);
    gp.lock(&r);
    const want_a = [_]usize{
        0x4040_0D0C, 0x4040_0D0C, 0x4040_0D14, 0x4040_0D14,
        0x4040_0D0C, 0x4040_0D0C, 0x4040_0D14, 0x4040_0D14,
    };
    const want_v = [_]u8{ 0, 0x40, 0, 0x40, 0, 0x80, 0, 0x80 };
    try std.testing.expectEqualSlices(usize, &want_a, r.addrs[0..r.n]);
    try std.testing.expectEqualSlices(u8, &want_v, r.vals[0..r.n]);
}

const Pfs = struct {
    w8: usize = 0,
    vals: [4]u32 = undefined,
    n32: usize = 0,
    order: [16]u8 = undefined,
    n: usize = 0,
    pub fn write8(self: *Pfs, _: usize, _: u8) void {
        self.w8 += 1;
        self.order[self.n] = 8;
        self.n += 1;
    }
    pub fn write32(self: *Pfs, addr: usize, value: u32) void {
        std.debug.assert(addr == 0x4040_0804);
        self.vals[self.n32] = value;
        self.n32 += 1;
        self.order[self.n] = 32;
        self.n += 1;
    }
};

test "init values: PDR and PODR for output, PCR only for pull-up input" {
    try std.testing.expectEqual(@as(u32, 0x5), gp.outputValue(true));
    try std.testing.expectEqual(@as(u32, 0x4), gp.outputValue(false));
    try std.testing.expectEqual(@as(u32, 0x10), gp.inputValue(1));
    try std.testing.expectEqual(@as(u32, 0), gp.inputValue(0));
    try std.testing.expectEqual(@as(u32, 0), gp.inputValue(2));
}

test "peripheral route clears PMR, writes PSEL, then sets PMR" {
    const s = gp.routeSteps(0x04);
    try std.testing.expectEqualSlices(u32, &.{ 0, 0x0400_0000, 0x0401_0000 }, &s);
    try std.testing.expectEqual(@as(u32, 0x1F01_0000), gp.routeSteps(0x1F)[2]);
}

test "IRQn maps to ELC event n + 1" {
    try std.testing.expectEqual(@as(u16, 1), gp.irqEvent(0));
    try std.testing.expectEqual(@as(u16, 16), gp.irqEvent(gp.irq_num_max));
}

test "program writes between unlock and lock" {
    var f = Pfs{};
    gp.program(&f, 0x4040_0804, &gp.routeSteps(0x04));
    try std.testing.expectEqualSlices(u8, &.{ 8, 8, 8, 8, 32, 32, 32, 8, 8, 8, 8 }, f.order[0..f.n]);
    try std.testing.expectEqualSlices(u32, &.{ 0, 0x0400_0000, 0x0401_0000 }, f.vals[0..f.n32]);
}

test "portWriteMaskedValue packs POSR (low 16) and PORR (high 16) for atomic PCNTR3" {
    // Port 9 parallel EPD bus: set bits 0x01A5 (D0,D2,D5,D7,SPH) while clearing 0x005A
    try std.testing.expectEqual(@as(u32, 0x005A_01A5), gp.portWriteMaskedValue(0x01A5, 0x005A));
    try std.testing.expectEqual(@as(usize, 0x4040_0128), gp.portReg(9, gp.off_pcntr3));
    try std.testing.expectEqual(@as(u16, 0x0905), gp.encodePin(9, 5));
}

test "analogValue and routeStepsEx encode ASEL, NCODR, PCR, and DSCR safely" {
    try std.testing.expectEqual(@as(u32, 0x0000_8000), gp.analogValue());

    // Default options match classic routeSteps
    try std.testing.expectEqualSlices(u32, &gp.routeSteps(0x07), &gp.routeStepsEx(0x07, .{}));

    // I2C pin: PSEL=0x07, open-drain (NCODR=0x40), pull-up (PCR=0x10), mid drive (DSCR=1 -> 0x400)
    const i2c_steps = gp.routeStepsEx(0x07, .{ .open_drain = true, .pull_up = true, .drive_strength = 1 });
    try std.testing.expectEqualSlices(u32, &.{ 0, 0x0700_0450, 0x0701_0450 }, &i2c_steps);

    // High-speed SPI/SDHI pin: PSEL=0x15, high drive (DSCR=3 -> 0xC00)
    const spi_steps = gp.routeStepsEx(0x15, .{ .drive_strength = 3 });
    try std.testing.expectEqualSlices(u32, &.{ 0, 0x1500_0C00, 0x1501_0C00 }, &spi_steps);

    var f = Pfs{};
    gp.program(&f, 0x4040_0804, &i2c_steps);
    try std.testing.expectEqualSlices(u32, &i2c_steps, f.vals[0..f.n32]);
}

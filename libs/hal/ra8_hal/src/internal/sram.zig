//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SRAM0..3 ECC control logic (RA8FW-798). Offsets
//! are from ra8_sram_regs (HUM Ch 58). The attribution setters and ECC
//! error handlers live in sram_security.zig.

const sec = @import("sram_security.zig");

pub const bank_count = 4;
const Status = sec.Status;

pub const codes = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const null_ptr: u16 = 0x504;
};

pub const reg = struct {
    pub const base: usize = 0x4000_2000;
    pub const prcr_s: usize = base + 0x00;
    pub const wtsc: usize = base + 0x08;
    pub const esr: usize = base + 0x40;
    pub const esclr: usize = base + 0x48;
    pub const cpscu: usize = 0x4000_8000;
    pub const sar: usize = cpscu + 0x010;
    pub const sabar: usize = cpscu + 0x400;
    pub const esar: usize = cpscu + 0x510;
    pub const sys_prcr: usize = 0x4001_E3FA;
    pub const data_base: usize = 0x2200_0000;

    pub fn cr(bank: u8) usize {
        return base + 0x10 + @as(usize, bank) * 4;
    }
    pub fn eccrgn(bank: u8) usize {
        return base + 0x30 + @as(usize, bank) * 4;
    }
    pub fn ear(bank: u8, slot: u8) usize {
        return base + 0x50 + @as(usize, bank) * 8 + @as(usize, slot) * 4;
    }
};

pub const prcr_unlock: u16 = 0xA501;
pub const prcr_lock: u16 = 0xA500;
pub const sys_unlock_sar: u16 = 0xA510;
pub const sys_lock_all: u16 = 0xA500;

pub const cr = struct {
    pub const oad: u8 = 0x01;
    pub const e1stsen: u8 = 0x10;
    pub const eccmod_disabled: u8 = 0x00;
    pub const eccmod_no_check: u8 = 0x08;
    pub const eccmod_with_chk: u8 = 0x0C;
    pub const test_write: u8 = 0x08;
    pub const test_bypass: u8 = 0x80;
    pub const test_verify: u8 = 0x1C;
};

pub const err_all: u16 = 0x00FF;

pub const BankCfg = extern struct {
    ecc_mode: u8 = 0,
    on_error: u8 = 0,
    enable_1bit_latch: bool = false,
    eccrgn: u8 = 0,
    zero_init: bool = false,
};

pub const SecurityCfg = extern struct {
    bank_ns: [bank_count]bool = @splat(false),
    wtsc_ns: bool = false,
    ecc_region_ns: bool = false,
    boundary_offset: [bank_count]u32 = @splat(0),
};

pub const Config = extern struct {
    banks: [bank_count]BankCfg = @splat(.{}),
    security: SecurityCfg = .{},
    apply_security: bool = false,
};

pub const BankInfo = extern struct {
    bank: u8 = 0,
    data_base: usize = 0,
    data_size: u32 = 0,
    ecc_base: usize = 0,
    ecc_size: u32 = 0,
};

comptime {
    if (@sizeOf(BankCfg) != 5) @compileError("BankCfg");
    if (@offsetOf(SecurityCfg, "boundary_offset") != 8 or @sizeOf(SecurityCfg) != 24) @compileError("SecurityCfg");
    if (@offsetOf(Config, "security") != 20 or @offsetOf(Config, "apply_security") != 44 or @sizeOf(Config) != 48)
        @compileError("Config");
}

pub fn bankOk(bank: u8) bool {
    return bank < bank_count;
}

pub fn maxRgn(bank: u8) u8 {
    return if (bank == 3) 1 else 4;
}

pub fn bankSize(bank: u8) u32 {
    return if (bank == 3) 0x0002_0000 else 0x0008_0000;
}

pub fn eccSize(bank: u8) u32 {
    return if (bank == 3) 0x0000_4000 else 0x0001_0000;
}

pub fn bankInfo(bank: u8) BankInfo {
    const ecc_off = [bank_count]u32{ 0x001A_0000, 0x001B_0000, 0x001C_0000, 0x001D_0000 };
    return .{
        .bank = bank,
        .data_base = reg.data_base + @as(usize, bank) * 0x0008_0000,
        .data_size = bankSize(bank),
        .ecc_base = reg.data_base + ecc_off[bank],
        .ecc_size = eccSize(bank),
    };
}

pub fn bankCfgOk(c: BankCfg, bank: u8) bool {
    return c.ecc_mode <= 2 and c.on_error <= 1 and c.eccrgn <= maxRgn(bank);
}

pub fn encodeCr(c: BankCfg) u8 {
    var v: u8 = switch (c.ecc_mode) {
        1 => cr.eccmod_no_check,
        2 => cr.eccmod_with_chk,
        else => cr.eccmod_disabled,
    };
    if (c.on_error == 1) v |= cr.oad;
    if (c.enable_1bit_latch) v |= cr.e1stsen;
    return v;
}

pub const Masks = struct { one: u8, two: u8 };

fn decodeEsr(raw: u16) Masks {
    var m = Masks{ .one = 0, .two = 0 };
    for (0..bank_count) |i| {
        const b: u3 = @intCast(i);
        const pos: u4 = @intCast(i * 2);
        if (raw & (@as(u16, 1) << pos) != 0) m.one |= @as(u8, 1) << b;
        if (raw & (@as(u16, 1) << (pos + 1)) != 0) m.two |= @as(u8, 1) << b;
    }
    return m;
}

fn earToAbs(ear: u32) usize {
    return if (ear == 0) 0 else reg.data_base + ear;
}

/// ESR/ESCLR bit for bank n, slot 0 (1-bit) or 1 (2-bit).
pub fn errBit(bank: u8, slot: u8) u16 {
    return @as(u16, 1) << @intCast(@as(u8, 2) * bank + slot);
}

pub fn wtscFor(iclk_hz: u32, iclk_max_hz: u32) u8 {
    return if (iclk_hz > iclk_max_hz >> 1) 0x01 else 0x00;
}

pub fn sarOf(s: SecurityCfg) u32 {
    var v: u32 = 0;
    for (s.bank_ns, 0..) |ns, i| {
        if (ns) v |= @as(u32, 1) << @intCast(i);
    }
    if (s.wtsc_ns) v |= 0x100;
    return v;
}

pub fn writeCr(hw: anytype, bank: u8, v: u8) void {
    // HUM Ch 58.3.4 Fig 58.2 p 3539: DMB before and after SRAMCRn mode changes,
    // plus read-back to drain the peripheral bus bridge before touching SRAM.
    hw.dmb();
    hw.write16(reg.prcr_s, prcr_unlock);
    hw.write8(reg.cr(bank), v);
    _ = hw.read8(reg.cr(bank));
    hw.write16(reg.prcr_s, prcr_lock);
    hw.dmb();
}

pub fn writeEccrgn(hw: anytype, bank: u8, v: u8) void {
    hw.dmb();
    hw.write16(reg.prcr_s, prcr_unlock);
    hw.write8(reg.eccrgn(bank), v & 0x07);
    _ = hw.read8(reg.eccrgn(bank));
    hw.write16(reg.prcr_s, prcr_lock);
    hw.dmb();
}

pub fn writeWtsc(hw: anytype, v: u8) void {
    hw.dmb();
    hw.write16(reg.prcr_s, prcr_unlock);
    hw.write8(reg.wtsc, v & 0x01);
    _ = hw.read8(reg.wtsc);
    hw.write16(reg.prcr_s, prcr_lock);
    hw.dmb();
}

pub fn applySecurity(hw: anytype, s: SecurityCfg) void {
    hw.write16(reg.sys_prcr, sys_unlock_sar);
    hw.write32(reg.sar, sarOf(s));
    hw.write32(reg.esar, if (s.ecc_region_ns) 1 else 0);
    for (s.boundary_offset, 0..) |off, i| {
        hw.write32(reg.sabar + i * 4, off & ~@as(u32, 0x1FFF));
    }
    hw.write16(reg.sys_prcr, sys_lock_all);
}

/// ECC encode on, 64-bit zero fill of the data window, ECC off.
pub fn zeroInit(hw: anytype, bank: u8) void {
    writeCr(hw, bank, cr.eccmod_no_check);
    const start = bankInfo(bank).data_base;
    const words = bankSize(bank) >> 3;
    var i: usize = 0;
    while (i < words) : (i += 1) hw.write64(start + i * 8, 0);
    writeCr(hw, bank, cr.eccmod_disabled);
}

pub fn applyBanks(hw: anytype, c: Config) void {
    for (c.banks, 0..) |b, i| {
        if (b.zero_init) zeroInit(hw, @intCast(i));
    }
    for (c.banks, 0..) |b, i| {
        writeEccrgn(hw, @intCast(i), b.eccrgn);
        writeCr(hw, @intCast(i), encodeCr(b));
    }
}

pub fn deinitRegs(hw: anytype) void {
    for (0..bank_count) |i| {
        writeCr(hw, @intCast(i), 0);
        writeEccrgn(hw, @intCast(i), 0);
    }
}

pub fn readStatus(hw: anytype) Status {
    const raw = hw.read16(reg.esr);
    const m = decodeEsr(raw);
    var s = Status{ .raw_esr = raw, .one_bit_mask = m.one, .two_bit_mask = m.two };
    for (0..bank_count) |i| {
        const b: u8 = @intCast(i);
        s.addr_1bit[i] = earToAbs(hw.read32(reg.ear(b, 0)));
        s.addr_2bit[i] = earToAbs(hw.read32(reg.ear(b, 1)));
    }
    return s;
}

/// HUM Ch 58.3.4 Fig 58.2 p 3539: seed 8 bytes under encode-only, read/flip
/// the 8-bit ECC code in bypass mode with a single 32-bit access (HUM Ch
/// 58.2.7 p 3533: lower 8 bits hold the ECC code, upper bits ignored/invalid),
/// arm verify, read the 64-bit line, barrier, then check SRAMESR.
pub fn selfTest(hw: anytype, bank: u8, offset: u32, two_bit: bool) bool {
    const addr = bankInfo(bank).data_base + offset;
    writeCr(hw, bank, cr.test_write);
    hw.write64(addr, 0);
    hw.flushLine(addr);
    writeCr(hw, bank, cr.test_bypass);
    hw.flushLine(addr);
    const syndrome = hw.read32(addr) & 0xFF;
    hw.write32(addr, syndrome ^ @as(u32, if (two_bit) 0x03 else 0x01));
    hw.flushLine(addr);
    writeCr(hw, bank, cr.test_verify);
    hw.flushLine(addr);
    _ = hw.read64(addr);
    hw.dmb();
    return hw.read16(reg.esr) & errBit(bank, @intFromBool(two_bit)) != 0;
}

const std = @import("std");
const sram = @This();

const Write = struct { a: usize, v: u64 };

const Fake = struct {
    log: [64]Write = undefined,
    n: usize = 0,
    fills: usize = 0,
    dmbs: usize = 0,
    flushes: usize = 0,
    esr: u16 = 0,
    mem: u64 = 0x5A,
    ear: u32 = 0,
    syndrome: u32 = 0xDEAD_BE00,

    pub fn read8(_: *Fake, _: usize) u8 {
        return 0;
    }
    pub fn read16(self: *Fake, _: usize) u16 {
        return self.esr;
    }
    pub fn read32(self: *Fake, a: usize) u32 {
        if (a >= sram.reg.data_base and a < sram.reg.base) return self.syndrome;
        return self.ear;
    }
    pub fn read64(self: *Fake, _: usize) u64 {
        return self.mem;
    }
    pub fn dmb(self: *Fake) void {
        self.dmbs += 1;
    }
    pub fn flushLine(self: *Fake, _: usize) void {
        self.flushes += 1;
    }
    fn rec(self: *Fake, a: usize, v: u64) void {
        if (self.n < self.log.len) self.log[self.n] = .{ .a = a, .v = v };
        self.n += 1;
    }
    pub fn write8(self: *Fake, a: usize, v: u8) void {
        self.rec(a, v);
    }
    pub fn write16(self: *Fake, a: usize, v: u16) void {
        self.rec(a, v);
    }
    pub fn write32(self: *Fake, a: usize, v: u32) void {
        self.rec(a, v);
    }
    pub fn write64(self: *Fake, a: usize, v: u64) void {
        if (v == 0 and a != sram.bankInfo(0).data_base + 0x40) {
            self.fills += 1;
            return;
        }
        self.mem = v;
        self.rec(a, v);
    }
};

test "bank geometry and info" {
    const info = sram.bankInfo(3);
    try std.testing.expectEqual(@as(usize, 0x2218_0000), info.data_base);
    try std.testing.expectEqual(@as(u32, 0x2_0000), info.data_size);
    try std.testing.expectEqual(@as(usize, 0x221D_0000), info.ecc_base);
    try std.testing.expectEqual(@as(u32, 0x4000), info.ecc_size);
    try std.testing.expectEqual(@as(usize, 0x4000_2014), sram.reg.cr(1));
    try std.testing.expectEqual(@as(usize, 0x4000_203C), sram.reg.eccrgn(3));
    try std.testing.expectEqual(@as(usize, 0x4000_206C), sram.reg.ear(3, 1));
}

test "bank cfg validation and CR encoding" {
    var c = sram.BankCfg{ .ecc_mode = 2, .on_error = 1, .enable_1bit_latch = true, .eccrgn = 4, .zero_init = false };
    try std.testing.expect(sram.bankCfgOk(c, 0));
    try std.testing.expect(!sram.bankCfgOk(c, 3));
    try std.testing.expectEqual(@as(u8, 0x1D), sram.encodeCr(c));
    c.ecc_mode = 1;
    c.on_error = 0;
    c.enable_1bit_latch = false;
    try std.testing.expectEqual(@as(u8, 0x08), sram.encodeCr(c));
    c.ecc_mode = 3;
    try std.testing.expect(!sram.bankCfgOk(c, 0));
    c.ecc_mode = 0;
    c.on_error = 2;
    try std.testing.expect(!sram.bankCfgOk(c, 0));
}

test "ESR decode, error bits and EAR mapping" {
    const m = sram.decodeEsr(0x00A5);
    try std.testing.expectEqual(@as(u8, 0b0011), m.one);
    try std.testing.expectEqual(@as(u8, 0b1100), m.two);
    try std.testing.expectEqual(@as(u16, 0x0080), sram.errBit(3, 1));
    try std.testing.expectEqual(@as(u16, 0x0004), sram.errBit(1, 0));
    try std.testing.expectEqual(@as(usize, 0), sram.earToAbs(0));
    try std.testing.expectEqual(@as(usize, 0x2200_1000), sram.earToAbs(0x1000));
}

test "wait state threshold is half of max" {
    try std.testing.expectEqual(@as(u8, 0), sram.wtscFor(125_000_000, 250_000_000));
    try std.testing.expectEqual(@as(u8, 1), sram.wtscFor(125_000_001, 250_000_000));
}

test "locked CR write and security scope order" {
    var f = Fake{};
    sram.writeCr(&f, 2, 0x0C);
    try std.testing.expectEqual(Write{ .a = 0x4000_2000, .v = 0xA501 }, f.log[0]);
    try std.testing.expectEqual(Write{ .a = 0x4000_2018, .v = 0x0C }, f.log[1]);
    try std.testing.expectEqual(Write{ .a = 0x4000_2000, .v = 0xA500 }, f.log[2]);
    f.n = 0;
    const s = sram.SecurityCfg{ .bank_ns = .{ true, false, true, false }, .wtsc_ns = true, .ecc_region_ns = true, .boundary_offset = .{ 0x2345, 0, 0, 0x1A_0000 } };
    sram.applySecurity(&f, s);
    try std.testing.expectEqual(@as(usize, 8), f.n);
    try std.testing.expectEqual(Write{ .a = 0x4001_E3FA, .v = 0xA510 }, f.log[0]);
    try std.testing.expectEqual(Write{ .a = 0x4000_8010, .v = 0x105 }, f.log[1]);
    try std.testing.expectEqual(Write{ .a = 0x4000_8510, .v = 1 }, f.log[2]);
    try std.testing.expectEqual(Write{ .a = 0x4000_8400, .v = 0x2000 }, f.log[3]);
    try std.testing.expectEqual(Write{ .a = 0x4001_E3FA, .v = 0xA500 }, f.log[7]);
}

test "zero init fills the bank in 64-bit words between ECC on and off" {
    var f = Fake{};
    sram.zeroInit(&f, 3);
    try std.testing.expectEqual(@as(usize, 0x2_0000 / 8), f.fills);
    try std.testing.expectEqual(@as(u64, 0x08), f.log[1].v);
    try std.testing.expectEqual(@as(u64, 0x00), f.log[4].v);
}

test "self test flips the syndrome with barriers and checks the slot bit" {
    var f = Fake{ .esr = 0x0002, .syndrome = 0xDEAD_BE54 };
    try std.testing.expect(sram.selfTest(&f, 0, 0x40, true));
    try std.testing.expectEqual(@as(u64, 0x08), f.log[1].v);
    try std.testing.expectEqual(@as(u64, 0x80), f.log[5].v);
    try std.testing.expectEqual(@as(u64, 0x54 ^ 0x03), f.log[7].v);
    try std.testing.expectEqual(@as(u64, 0x1C), f.log[9].v);
    try std.testing.expect(f.dmbs >= 7);
    try std.testing.expectEqual(@as(usize, 4), f.flushes);
    var g = Fake{ .esr = 0x0002 };
    try std.testing.expect(!sram.selfTest(&g, 0, 0x40, false));
}

test "status reads ESR and maps both EAR slots" {
    var f = Fake{ .esr = 0x0041, .ear = 0x80 };
    const s = sram.readStatus(&f);
    try std.testing.expectEqual(@as(u8, 0b1001), s.one_bit_mask);
    try std.testing.expectEqual(@as(usize, 0x2200_0080), s.addr_2bit[3]);
}

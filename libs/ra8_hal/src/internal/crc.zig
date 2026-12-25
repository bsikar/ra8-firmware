//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8 CRC calculator register file (HUM Ch 48). The block is a base
//! address so host tests can point it at a fake register array.

pub const base_addr: usize = 0x40310000;
const off_crccr0: usize = 0x00;
pub const off_crccr1: usize = 0x01;
const off_crcdir: usize = 0x04;
const off_crcdor: usize = 0x08;
pub const block_size: usize = 0x10;

/// CRCCR0.DORCLR, write-only: clears CRCDOR (HUM 48.2.1 p 3181).
pub const dorclr: u8 = 1 << 7;
/// CRCCR0.GPS[2:0] polynomial select.
pub const gps_mask: u8 = 0x07;
/// CRC-32 / CRC-32C init and xor-out; the hardware applies neither.
const seed32: u32 = 0xFFFF_FFFF;

const poly_32_ieee802_3: u8 = 4;
const poly_32c_rev: u8 = 5;

fn is32Bit(poly: u8) bool {
    return poly == poly_32_ieee802_3 or poly == poly_32c_rev;
}

pub const Block = struct {
    base: usize = base_addr,

    fn reg8(b: Block, off: usize) *volatile u8 {
        return @ptrFromInt(b.base + off);
    }

    fn reg32(b: Block, off: usize) *volatile u32 {
        return @ptrFromInt(b.base + off);
    }

    pub fn crccr0(b: Block) u8 {
        return b.reg8(off_crccr0).*;
    }

    /// GPS plus DORCLR in one store, as FSP R_CRC_Open does.
    pub fn select(b: Block, poly: u8) void {
        b.reg8(off_crccr0).* = poly | dorclr;
    }

    /// Snoop off (CRCCR1 = 0).
    pub fn snoopOff(b: Block) void {
        b.reg8(off_crccr1).* = 0;
    }

    /// Read-modify-write so GPS/LMS survive the DORCLR pulse.
    pub fn reset(b: Block) void {
        const p = b.reg8(off_crccr0);
        p.* = p.* | dorclr;
    }

    pub fn clear(b: Block) void {
        b.reg8(off_crccr0).* = 0;
        b.reg8(off_crccr1).* = 0;
    }

    pub fn stop(b: Block) void {
        b.reg8(off_crccr0).* = 0;
    }

    /// Runs data through the selected polynomial and returns the result.
    /// CRC-32/32C feed whole little-endian words; a trailing partial word
    /// is not fed, matching the C driver.
    pub fn compute(b: Block, data: []const u8) u32 {
        if (is32Bit(b.crccr0() & gps_mask)) {
            b.reg32(off_crcdor).* = seed32;
            b.feedWords(data);
            return b.reg32(off_crcdor).* ^ seed32;
        }
        b.feedBytes(data);
        return b.reg32(off_crcdor).*;
    }

    fn feedWords(b: Block, data: []const u8) void {
        const dir = b.reg32(off_crcdir);
        var i: usize = 0;
        while (data.len - i >= 4) : (i += 4) {
            dir.* = @as(u32, data[i]) | (@as(u32, data[i + 1]) << 8) |
                (@as(u32, data[i + 2]) << 16) | (@as(u32, data[i + 3]) << 24);
        }
    }

    fn feedBytes(b: Block, data: []const u8) void {
        const dir = b.reg8(off_crcdir);
        for (data) |byte| dir.* = byte;
    }
};

const std = @import("std");
const crc = @This();

const Fake = struct {
    regs: [crc.block_size / 4]u32 align(4) = @splat(0),

    fn block(f: *Fake) crc.Block {
        return .{ .base = @intFromPtr(&f.regs) };
    }

    fn bytes(f: *Fake) *[crc.block_size]u8 {
        return @ptrCast(&f.regs);
    }
};

test "select writes GPS with DORCLR in one store and snoopOff clears CRCCR1" {
    var f = Fake{};
    f.bytes()[crc.off_crccr1] = 0xC0;
    const b = f.block();
    b.select(crc.poly_32c_rev);
    b.snoopOff();
    try std.testing.expectEqual(@as(u8, 0x85), f.bytes()[crc.off_crccr0]);
    try std.testing.expectEqual(@as(u8, 0), f.bytes()[crc.off_crccr1]);
}

test "reset keeps GPS and LMS and sets DORCLR" {
    var f = Fake{};
    f.bytes()[crc.off_crccr0] = 0x42;
    f.block().reset();
    try std.testing.expectEqual(@as(u8, 0xC2), f.bytes()[crc.off_crccr0]);
}

test "clear and stop zero the control registers" {
    var f = Fake{};
    f.bytes()[crc.off_crccr0] = 0x83;
    f.bytes()[crc.off_crccr1] = 0x40;
    f.block().stop();
    try std.testing.expectEqual(@as(u8, 0), f.bytes()[crc.off_crccr0]);
    try std.testing.expectEqual(@as(u8, 0x40), f.bytes()[crc.off_crccr1]);
    f.block().clear();
    try std.testing.expectEqual(@as(u8, 0), f.bytes()[crc.off_crccr1]);
}

test "32-bit polynomials seed CRCDOR, feed whole LE words and xor the result" {
    var f = Fake{};
    f.bytes()[crc.off_crccr0] = crc.poly_32_ieee802_3;
    const data = [_]u8{ 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0xAA };
    const out = f.block().compute(&data);
    // The fake has no CRC engine: CRCDOR keeps the seed, so out is 0 and
    // CRCDIR holds the last whole word; the trailing 0xAA is not fed.
    try std.testing.expectEqual(@as(u32, 0), out);
    try std.testing.expectEqual(@as(u32, 0x0807_0605), f.regs[crc.off_crcdir / 4]);
    try std.testing.expectEqual(crc.seed32, f.regs[crc.off_crcdor / 4]);
}

test "8 and 16-bit polynomials feed bytes and read CRCDOR unmodified" {
    var f = Fake{};
    f.bytes()[crc.off_crccr0] = 0x80 | 2;
    f.regs[crc.off_crcdor / 4] = 0x1234;
    f.regs[crc.off_crcdir / 4] = 0xFFFF_FF00;
    const out = f.block().compute(&[_]u8{ 0x11, 0x22, 0x33 });
    try std.testing.expectEqual(@as(u32, 0x1234), out);
    try std.testing.expectEqual(@as(u32, 0xFFFF_FF33), f.regs[crc.off_crcdir / 4]);
}

test "is32Bit picks only CRC-32 and CRC-32C" {
    try std.testing.expect(crc.is32Bit(4));
    try std.testing.expect(crc.is32Bit(5));
    for ([_]u8{ 0, 1, 2, 3, 6, 7 }) |p| try std.testing.expect(!crc.is32Bit(p));
}

test "32-bit compute handles empty and sub-word spans without feeding CRCDIR" {
    var f = Fake{};
    f.bytes()[crc.off_crccr0] = crc.poly_32_ieee802_3;
    f.regs[crc.off_crcdir / 4] = 0xDEAD_BEEF;
    _ = f.block().compute(&.{});
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), f.regs[crc.off_crcdir / 4]);
    _ = f.block().compute(&[_]u8{ 0x11, 0x22, 0x33 });
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), f.regs[crc.off_crcdir / 4]);
}

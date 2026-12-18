//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Data Operation Circuit (DOC_B, HUM Ch 57). Port of ra8_doc.c
//! (RA8FW-561). Access widths match the C: init zeroes the data
//! registers with 32-bit stores, every other data access is 16-bit.

pub const base_addr: usize = 0x40311000;
const off_docr: usize = 0x00;
const off_dosr: usize = 0x04;
const off_doscr: usize = 0x08;
const off_dodir: usize = 0x0C;
const off_dodsr0: usize = 0x10;
const off_dodsr1: usize = 0x14;

pub const mode_compare: u8 = 0;
const mode_add: u8 = 1;
const mode_subtract: u8 = 2;
pub const mask_oms: u8 = 0x03;
pub const mask_dcsel: u8 = 0x70;
pub const bit_dcsel: u3 = 4;
pub const dcsel_inside: u8 = 4;
pub const dcsel_outside: u8 = 5;
pub const mask_dopcf: u8 = 0x01;
const mask_dopcfcl: u8 = 0x01;

/// `ra8_doc_window_polarity_t`.
pub const window_inside: u8 = 0;
pub const window_outside: u8 = 1;

pub const WindowError = error{ BadRange, BadPolarity };
pub const CompareError = error{NotCompareMode};

pub const Block = struct {
    base: usize = base_addr,

    fn r8(b: Block, off: usize) *volatile u8 {
        return @ptrFromInt(b.base + off);
    }

    fn r16(b: Block, off: usize) *volatile u16 {
        return @ptrFromInt(b.base + off);
    }

    fn r32(b: Block, off: usize) *volatile u32 {
        return @ptrFromInt(b.base + off);
    }

    /// The register half of `ra8_doc_init`: compare/16-bit, flag
    /// cleared, data registers zeroed.
    pub fn reset(b: Block) void {
        b.r8(off_docr).* = 0;
        b.r8(off_doscr).* = mask_dopcfcl;
        b.r32(off_dodir).* = 0;
        b.r32(off_dodsr0).* = 0;
        b.r32(off_dodsr1).* = 0;
    }

    /// Seed DODSR0, write DODIR to trigger, read the accumulator back.
    fn run16(b: Block, mode: u8, seed: u16, operand: u16) u16 {
        b.r8(off_docr).* = mode;
        b.r16(off_dodsr0).* = seed;
        b.r16(off_dodir).* = operand;
        return b.r16(off_dodsr0).*;
    }

    pub fn add16(b: Block, a: u16, c: u16) u16 {
        return b.run16(mode_add, a, c);
    }

    pub fn sub16(b: Block, a: u16, c: u16) u16 {
        return b.run16(mode_subtract, a, c);
    }

    /// OMS=00, DOBW=0, DCSEL inside (4) or outside (5); thresholds; clear.
    pub fn setWindow(b: Block, lower: u16, upper: u16, polarity: u8) WindowError!void {
        if (lower >= upper) return error.BadRange;
        if (polarity > window_outside) return error.BadPolarity;
        const dcsel = if (polarity == window_outside) dcsel_outside else dcsel_inside;
        b.r8(off_docr).* = (dcsel << bit_dcsel) & mask_dcsel;
        b.r16(off_dodsr0).* = lower;
        b.r16(off_dodsr1).* = upper;
        b.r8(off_doscr).* = mask_dopcfcl;
    }

    /// Clear, write DODIR to compare, read DOPCF, clear again.
    pub fn windowCompare(b: Block, value: u16) CompareError!bool {
        if ((b.r8(off_docr).* & mask_oms) != 0) return error.NotCompareMode;
        b.r8(off_doscr).* = mask_dopcfcl;
        b.r16(off_dodir).* = value;
        const flag = (b.r8(off_dosr).* & mask_dopcf) != 0;
        b.r8(off_doscr).* = mask_dopcfcl;
        return flag;
    }
};

// --- tests ---

const std = @import("std");
const doc = @This();

/// Host RAM standing in for the DOC_B register file (no arithmetic engine).
const Fake = struct {
    words: [6]u32 align(4) = @splat(0),

    fn block(f: *Fake) doc.Block {
        return .{ .base = @intFromPtr(&f.words) };
    }

    fn at(f: *Fake, off: usize) u32 {
        return f.words[off / 4];
    }
};

test "reset selects compare/16-bit, clears DOPCF and zeroes the data registers" {
    var f = Fake{ .words = .{ 0xFF, 0, 0, 0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF } };
    f.block().reset();
    try std.testing.expectEqual(@as(u32, 0), f.at(doc.off_docr));
    try std.testing.expectEqual(@as(u32, doc.mask_dopcfcl), f.at(doc.off_doscr));
    try std.testing.expectEqual(@as(u32, 0), f.at(doc.off_dodir));
    try std.testing.expectEqual(@as(u32, 0), f.at(doc.off_dodsr0));
    try std.testing.expectEqual(@as(u32, 0), f.at(doc.off_dodsr1));
}

test "add16 and sub16 select the mode, seed DODSR0 and trigger with DODIR" {
    var f = Fake{};
    const b = f.block();
    try std.testing.expectEqual(@as(u16, 0x1234), b.add16(0x1234, 0x0F0F));
    try std.testing.expectEqual(@as(u32, doc.mode_add), f.at(doc.off_docr));
    try std.testing.expectEqual(@as(u32, 0x0F0F), f.at(doc.off_dodir));
    _ = b.sub16(7, 3);
    try std.testing.expectEqual(@as(u32, doc.mode_subtract), f.at(doc.off_docr));
    try std.testing.expectEqual(@as(u32, 7), f.at(doc.off_dodsr0));
}

test "setWindow programs DCSEL and thresholds and rejects bad input" {
    var f = Fake{};
    const b = f.block();
    try b.setWindow(10, 20, doc.window_inside);
    try std.testing.expectEqual(@as(u32, 0x40), f.at(doc.off_docr));
    try std.testing.expectEqual(@as(u32, 10), f.at(doc.off_dodsr0));
    try std.testing.expectEqual(@as(u32, 20), f.at(doc.off_dodsr1));
    try std.testing.expectEqual(@as(u32, 1), f.at(doc.off_doscr));
    try b.setWindow(1, 2, doc.window_outside);
    try std.testing.expectEqual(@as(u32, 0x50), f.at(doc.off_docr));
    try std.testing.expectError(error.BadRange, b.setWindow(5, 5, 0));
    try std.testing.expectError(error.BadPolarity, b.setWindow(1, 2, 2));
}

test "windowCompare needs compare mode and reports the staged DOPCF" {
    var f = Fake{};
    const b = f.block();
    f.words[0] = doc.mode_add;
    try std.testing.expectError(error.NotCompareMode, b.windowCompare(1));
    try b.setWindow(10, 20, doc.window_inside);
    f.words[doc.off_dosr / 4] = 1;
    try std.testing.expect(try b.windowCompare(15));
    try std.testing.expectEqual(@as(u32, 15), f.at(doc.off_dodir));
    f.words[doc.off_dosr / 4] = 0;
    try std.testing.expect(!try b.windowCompare(25));
}

test "16-bit data writes leave the upper halfword alone" {
    var f = Fake{ .words = .{ 0, 0, 0, 0xABCD_0000, 0, 0 } };
    _ = f.block().add16(1, 2);
    try std.testing.expectEqual(@as(u32, 0xABCD_0002), f.at(doc.off_dodir));
}

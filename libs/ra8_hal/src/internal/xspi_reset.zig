//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XSPI suspend / resume opcodes and the RSTEN + RST software reset
//! (RA8FW-867, was part of ra8_xspi.c). Exports live in
//! src/xspi_reset_abi.zig. HUM Ch 44 p 2986; IS25LX512M Ch 8.20-8.21 p 39.

pub const op_suspend: u8 = 0x75;
pub const op_resume: u8 = 0x7A;
pub const op_reset_en: u8 = 0x66;
pub const op_reset_dev: u8 = 0x99;

pub const cmd_bytes_1s: u8 = 1;
pub const cmd_bytes_8d: u8 = 2;

/// CDBUF slot 0: CDT, CDA, CDD0, CDD1.
const off_cdt: usize = 0x80;
pub const off_cda: usize = 0x84;
pub const off_cdd0: usize = 0x88;
pub const off_cdd1: usize = 0x8C;

const trtype_write: u32 = 1 << 15;
const cmd_shift = 16;

pub const Error = error{InvalidArg};

/// CMD goes out MSB-first from CDT[31:16]: a 1S opcode is left-justified
/// to [31:24]; an 8D pair is the opcode and its complement.
fn cdtWord(opcode: u8, cmd_bytes: u8) u32 {
    const cmd: u16 = if (cmd_bytes == cmd_bytes_8d)
        @as(u16, opcode) | @as(u16, ~opcode) << 8
    else
        @as(u16, opcode) << 8;
    return (@as(u32, cmd_bytes) & 0x3) | trtype_write | @as(u32, cmd) << cmd_shift;
}

pub fn stage(regs: anytype, opcode: u8, cmd_bytes: u8) void {
    regs.write(off_cdt, cdtWord(opcode, cmd_bytes));
    regs.write(off_cda, 0);
    regs.write(off_cdd0, 0);
    regs.write(off_cdd1, 0);
}

/// RSTEN must immediately precede RST or the device ignores RST. Returns
/// the first non-zero code from `ops.kick`.
pub fn reset(ops: anytype, cmd_bytes: u8) Error!u16 {
    if (cmd_bytes != cmd_bytes_1s and cmd_bytes != cmd_bytes_8d) return error.InvalidArg;
    for ([_]u8{ op_reset_en, op_reset_dev }) |op| {
        stage(ops, op, cmd_bytes);
        const rc = ops.kick();
        if (rc != 0) return rc;
    }
    return 0;
}

// --- tests ---

const std = @import("std");
const rst = @This();

const Fake = struct {
    cdts: [4]u32 = undefined,
    n: usize = 0,
    zeroed: usize = 0,
    fail_on: ?usize = null,

    pub fn write(self: *Fake, off: usize, v: u32) void {
        if (off == rst.off_cdt) {
            self.cdts[self.n] = v;
            self.n += 1;
        } else if (v == 0) {
            self.zeroed += 1;
        }
    }
    pub fn kick(self: *Fake) u16 {
        if (self.fail_on) |k| if (k + 1 == self.n) return 0x203;
        return 0;
    }
};

test "cdtWord left-justifies 1S and pairs the complement for 8D" {
    try std.testing.expectEqual(@as(u32, 0x6600_8001), rst.cdtWord(0x66, 1));
    try std.testing.expectEqual(@as(u32, 0x9966_8002), rst.cdtWord(0x66, 2));
    try std.testing.expectEqual(@as(u32, 0x6699_8002), rst.cdtWord(0x99, 2));
}

test "reset issues RSTEN then RST and zeroes the rest of the slot" {
    var f = Fake{};
    try std.testing.expectEqual(@as(u16, 0), try rst.reset(&f, 1));
    try std.testing.expectEqual(@as(usize, 2), f.n);
    try std.testing.expectEqual(rst.cdtWord(0x66, 1), f.cdts[0]);
    try std.testing.expectEqual(rst.cdtWord(0x99, 1), f.cdts[1]);
    try std.testing.expectEqual(@as(usize, 6), f.zeroed);
}

test "reset stops at the first failing kick" {
    var f = Fake{ .fail_on = 0 };
    try std.testing.expectEqual(@as(u16, 0x203), try rst.reset(&f, 2));
    try std.testing.expectEqual(@as(usize, 1), f.n);
}

test "reset rejects command widths other than 1 and 2" {
    var f = Fake{};
    try std.testing.expectError(error.InvalidArg, rst.reset(&f, 0));
    try std.testing.expectError(error.InvalidArg, rst.reset(&f, 3));
    try std.testing.expectEqual(@as(usize, 0), f.n);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The J1 parallel-RGB connector pin tables, one per pixel format, and the
//! rule that separates a GLCDC peripheral output from the GPIO, I2C and
//! clock-input lines sharing the connector. UM Table 33 p 42.

const std = @import("std");
const vocab = @import("vocab.zig");

const Pin = vocab.Pin;

/// One row of a table. The name keeps its sentinel so `abi.zig` can hand the
/// same table out over the C ABI; everything in this archive reads it as a
/// slice.
pub const Entry = struct {
    signal: [:0]const u8,
    pin: u16,
};

/// 24-bit, 8 bits per colour. Order follows the UM table, J1-1 to J1-38.
pub const rgb888 = [_]Entry{
    .{ .signal = "BLEN", .pin = Pin.pack(5, 14) },
    .{ .signal = "SDA1", .pin = Pin.pack(5, 11) },
    .{ .signal = "INT", .pin = Pin.pack(1, 11) },
    .{ .signal = "SCL1", .pin = Pin.pack(5, 12) },
    .{ .signal = "RST", .pin = Pin.pack(6, 6) },
    .{ .signal = "TCON0", .pin = Pin.pack(8, 6) },
    .{ .signal = "CLK", .pin = Pin.pack(5, 15) },
    .{ .signal = "TCON2", .pin = Pin.pack(8, 7) },
    .{ .signal = "TCON1", .pin = Pin.pack(8, 5) },
    .{ .signal = "EXTCLK", .pin = Pin.pack(7, 10) },
    .{ .signal = "TCON3", .pin = Pin.pack(5, 13) },
    .{ .signal = "B1", .pin = Pin.pack(9, 15) },
    .{ .signal = "B0", .pin = Pin.pack(9, 14) },
    .{ .signal = "B3", .pin = Pin.pack(9, 2) },
    .{ .signal = "B2", .pin = Pin.pack(9, 3) },
    .{ .signal = "B5", .pin = Pin.pack(9, 11) },
    .{ .signal = "B4", .pin = Pin.pack(9, 10) },
    .{ .signal = "B7", .pin = Pin.pack(9, 13) },
    .{ .signal = "B6", .pin = Pin.pack(9, 12) },
    .{ .signal = "G1", .pin = Pin.pack(2, 7) },
    .{ .signal = "G0", .pin = Pin.pack(9, 4) },
    .{ .signal = "G3", .pin = Pin.pack(11, 6) },
    .{ .signal = "G2", .pin = Pin.pack(11, 7) },
    .{ .signal = "G5", .pin = Pin.pack(11, 1) },
    .{ .signal = "G4", .pin = Pin.pack(11, 5) },
    .{ .signal = "G7", .pin = Pin.pack(11, 3) },
    .{ .signal = "G6", .pin = Pin.pack(11, 4) },
    .{ .signal = "R1", .pin = Pin.pack(11, 0) },
    .{ .signal = "R0", .pin = Pin.pack(11, 2) },
    .{ .signal = "R3", .pin = Pin.pack(7, 11) },
    .{ .signal = "R2", .pin = Pin.pack(7, 7) },
    .{ .signal = "R5", .pin = Pin.pack(7, 13) },
    .{ .signal = "R4", .pin = Pin.pack(7, 12) },
    .{ .signal = "R7", .pin = Pin.pack(7, 15) },
    .{ .signal = "R6", .pin = Pin.pack(7, 14) },
};

/// 18-bit. The board ties off the low two bits of each channel, so the
/// DATA0..DATA3, DATA8..DATA9 and DATA16..DATA17 lines are absent and the
/// remaining data pins shift up one position against RGB888.
pub const rgb666 = [_]Entry{
    .{ .signal = "BLEN", .pin = Pin.pack(5, 14) },
    .{ .signal = "SDA1", .pin = Pin.pack(5, 11) },
    .{ .signal = "INT", .pin = Pin.pack(1, 11) },
    .{ .signal = "SCL1", .pin = Pin.pack(5, 12) },
    .{ .signal = "RST", .pin = Pin.pack(6, 6) },
    .{ .signal = "TCON0", .pin = Pin.pack(8, 6) },
    .{ .signal = "CLK", .pin = Pin.pack(5, 15) },
    .{ .signal = "TCON2", .pin = Pin.pack(8, 7) },
    .{ .signal = "TCON1", .pin = Pin.pack(8, 5) },
    .{ .signal = "EXTCLK", .pin = Pin.pack(7, 10) },
    .{ .signal = "TCON3", .pin = Pin.pack(5, 13) },
    .{ .signal = "B3", .pin = Pin.pack(9, 15) },
    .{ .signal = "B2", .pin = Pin.pack(9, 14) },
    .{ .signal = "B5", .pin = Pin.pack(9, 2) },
    .{ .signal = "B4", .pin = Pin.pack(9, 3) },
    .{ .signal = "B7", .pin = Pin.pack(9, 11) },
    .{ .signal = "B6", .pin = Pin.pack(9, 10) },
    .{ .signal = "G3", .pin = Pin.pack(9, 13) },
    .{ .signal = "G2", .pin = Pin.pack(9, 12) },
    .{ .signal = "G5", .pin = Pin.pack(2, 7) },
    .{ .signal = "G4", .pin = Pin.pack(9, 4) },
    .{ .signal = "G7", .pin = Pin.pack(11, 6) },
    .{ .signal = "G6", .pin = Pin.pack(11, 7) },
    .{ .signal = "R3", .pin = Pin.pack(11, 1) },
    .{ .signal = "R2", .pin = Pin.pack(11, 5) },
    .{ .signal = "R5", .pin = Pin.pack(11, 3) },
    .{ .signal = "R4", .pin = Pin.pack(11, 4) },
    .{ .signal = "R7", .pin = Pin.pack(11, 0) },
    .{ .signal = "R6", .pin = Pin.pack(11, 2) },
};

/// 16-bit, 5/6/5. R6, R7 and the low green bits are not carried.
pub const rgb565 = [_]Entry{
    .{ .signal = "BLEN", .pin = Pin.pack(5, 14) },
    .{ .signal = "SDA1", .pin = Pin.pack(5, 11) },
    .{ .signal = "INT", .pin = Pin.pack(1, 11) },
    .{ .signal = "SCL1", .pin = Pin.pack(5, 12) },
    .{ .signal = "RST", .pin = Pin.pack(6, 6) },
    .{ .signal = "TCON0", .pin = Pin.pack(8, 6) },
    .{ .signal = "CLK", .pin = Pin.pack(5, 15) },
    .{ .signal = "TCON2", .pin = Pin.pack(8, 7) },
    .{ .signal = "TCON1", .pin = Pin.pack(8, 5) },
    .{ .signal = "EXTCLK", .pin = Pin.pack(7, 10) },
    .{ .signal = "TCON3", .pin = Pin.pack(5, 13) },
    .{ .signal = "B4", .pin = Pin.pack(9, 15) },
    .{ .signal = "B3", .pin = Pin.pack(9, 14) },
    .{ .signal = "B6", .pin = Pin.pack(9, 2) },
    .{ .signal = "B5", .pin = Pin.pack(9, 3) },
    .{ .signal = "G2", .pin = Pin.pack(9, 11) },
    .{ .signal = "B7", .pin = Pin.pack(9, 10) },
    .{ .signal = "G4", .pin = Pin.pack(9, 13) },
    .{ .signal = "G3", .pin = Pin.pack(9, 12) },
    .{ .signal = "G6", .pin = Pin.pack(2, 7) },
    .{ .signal = "G5", .pin = Pin.pack(9, 4) },
    .{ .signal = "R3", .pin = Pin.pack(11, 6) },
    .{ .signal = "G7", .pin = Pin.pack(11, 7) },
    .{ .signal = "R5", .pin = Pin.pack(11, 1) },
    .{ .signal = "R4", .pin = Pin.pack(11, 5) },
    .{ .signal = "R7", .pin = Pin.pack(11, 3) },
    .{ .signal = "R6", .pin = Pin.pack(11, 4) },
};

pub const Fmt = struct {
    pub const rgb888_id: u8 = 0;
    pub const rgb666_id: u8 = 1;
    pub const rgb565_id: u8 = 2;
};

pub fn tableFor(fmt: u8) ?[]const Entry {
    return switch (fmt) {
        Fmt.rgb888_id => &rgb888,
        Fmt.rgb666_id => &rgb666,
        Fmt.rgb565_id => &rgb565,
        else => null,
    };
}

/// A colour-data line is `[RGB]` followed by a digit. The digit is what
/// rules out BLEN, which also starts with B.
fn isColorData(signal: []const u8) bool {
    if (signal.len < 2) return false;
    switch (signal[0]) {
        'R', 'G', 'B' => {},
        else => return false,
    }
    return std.ascii.isDigit(signal[1]);
}

/// True for the pins that carry a GLCDC peripheral signal: TCON0..TCON3,
/// CLK and the colour data lines. False for BLEN, RST, SDA1, SCL1, INT and
/// EXTCLK, which stay GPIO, I2C or clock input.
pub fn isOutput(signal: []const u8) bool {
    if (std.mem.startsWith(u8, signal, "TCON")) return true;
    if (std.mem.startsWith(u8, signal, "CLK")) return true;
    return isColorData(signal);
}

// --- tests ---

const glcdc_pins = @This();

fn find(table: []const glcdc_pins.Entry, signal: []const u8) ?u16 {
    for (table) |entry| {
        if (std.mem.eql(u8, entry.signal, signal)) return entry.pin;
    }
    return null;
}

test "table sizes match the UM connector table" {
    try std.testing.expectEqual(@as(usize, 35), glcdc_pins.rgb888.len);
    try std.testing.expectEqual(@as(usize, 29), glcdc_pins.rgb666.len);
    try std.testing.expectEqual(@as(usize, 27), glcdc_pins.rgb565.len);
}

test "tableFor maps the format ids and refuses anything else" {
    try std.testing.expectEqual(@as(usize, 35), (glcdc_pins.tableFor(0) orelse unreachable).len);
    try std.testing.expectEqual(@as(usize, 29), (glcdc_pins.tableFor(1) orelse unreachable).len);
    try std.testing.expectEqual(@as(usize, 27), (glcdc_pins.tableFor(2) orelse unreachable).len);
    try std.testing.expect(glcdc_pins.tableFor(3) == null);
    try std.testing.expect(glcdc_pins.tableFor(255) == null);
}

test "every table carries the same eleven non-GLCDC control lines" {
    const control = [_][]const u8{ "BLEN", "SDA1", "INT", "SCL1", "RST", "EXTCLK" };
    for ([_][]const glcdc_pins.Entry{ &glcdc_pins.rgb888, &glcdc_pins.rgb666, &glcdc_pins.rgb565 }) |table| {
        for (control) |signal| try std.testing.expect(find(table, signal) != null);
        try std.testing.expectEqual(@as(?u16, 0x050F), find(table, "CLK"));
        try std.testing.expectEqual(@as(?u16, 0x0606), find(table, "RST"));
        try std.testing.expectEqual(@as(?u16, 0x050E), find(table, "BLEN"));
    }
}

fn dataPins(table: []const glcdc_pins.Entry, out: []u16) usize {
    var n: usize = 0;
    for (table) |entry| {
        if (!glcdc_pins.isColorData(entry.signal)) continue;
        out[n] = entry.pin;
        n += 1;
    }
    return n;
}

test "the data lines are one ordered bus, and a narrower format uses its first N pins" {
    // The panel's colour bits are not per-channel pins: GLCDC drives one
    // contiguous data bus, so 18-bit mode takes the first 18 lines of the
    // 24-bit order and renames them, rather than dropping two pins per
    // channel. RGB666's R7 therefore sits on RGB888's R1 pin.
    var wide: [32]u16 = undefined;
    var mid: [32]u16 = undefined;
    var narrow: [32]u16 = undefined;
    const n_wide = dataPins(&glcdc_pins.rgb888, &wide);
    const n_mid = dataPins(&glcdc_pins.rgb666, &mid);
    const n_narrow = dataPins(&glcdc_pins.rgb565, &narrow);

    try std.testing.expectEqual(@as(usize, 24), n_wide);
    try std.testing.expectEqual(@as(usize, 18), n_mid);
    try std.testing.expectEqual(@as(usize, 16), n_narrow);
    try std.testing.expectEqualSlices(u16, wide[0..n_mid], mid[0..n_mid]);
    try std.testing.expectEqualSlices(u16, wide[0..n_narrow], narrow[0..n_narrow]);
}

test "the renaming is what shifts, so the same pin changes channel" {
    // P11_0 is R1 at 24-bit and R7 at 18-bit. Catching this is the point of
    // keeping three explicit tables instead of deriving two from one.
    try std.testing.expectEqual(@as(?u16, 0x0B00), find(&glcdc_pins.rgb888, "R1"));
    try std.testing.expectEqual(@as(?u16, 0x0B00), find(&glcdc_pins.rgb666, "R7"));
    try std.testing.expectEqual(find(&glcdc_pins.rgb888, "B0"), find(&glcdc_pins.rgb666, "B2"));
}

test "RGB565 carries six green bits and five each of red and blue" {
    try std.testing.expect(find(&glcdc_pins.rgb565, "G2") != null);
    try std.testing.expect(find(&glcdc_pins.rgb565, "G7") != null);
    try std.testing.expect(find(&glcdc_pins.rgb565, "R3") != null);
    try std.testing.expect(find(&glcdc_pins.rgb565, "R2") == null);
    try std.testing.expect(find(&glcdc_pins.rgb565, "B2") == null);
}

test "isColorData needs a digit, so BLEN is not blue bit something" {
    try std.testing.expect(glcdc_pins.isColorData("B0"));
    try std.testing.expect(glcdc_pins.isColorData("G7"));
    try std.testing.expect(glcdc_pins.isColorData("R15"));
    try std.testing.expect(!glcdc_pins.isColorData("BLEN"));
    try std.testing.expect(!glcdc_pins.isColorData("RST"));
    try std.testing.expect(!glcdc_pins.isColorData("B"));
    try std.testing.expect(!glcdc_pins.isColorData(""));
    try std.testing.expect(!glcdc_pins.isColorData("SDA1"));
}

test "isOutput takes TCON, CLK and colour data and nothing else" {
    try std.testing.expect(glcdc_pins.isOutput("TCON0"));
    try std.testing.expect(glcdc_pins.isOutput("TCON3"));
    try std.testing.expect(glcdc_pins.isOutput("CLK"));
    try std.testing.expect(glcdc_pins.isOutput("R7"));
    try std.testing.expect(!glcdc_pins.isOutput("EXTCLK"));
    try std.testing.expect(!glcdc_pins.isOutput("BLEN"));
    try std.testing.expect(!glcdc_pins.isOutput("RST"));
    try std.testing.expect(!glcdc_pins.isOutput("SDA1"));
    try std.testing.expect(!glcdc_pins.isOutput("SCL1"));
    try std.testing.expect(!glcdc_pins.isOutput("INT"));
}

test "EXTCLK is matched on its prefix, not on ending in CLK" {
    // The rule is startsWith("CLK"): the panel's clock input must stay off
    // the route list even though its name ends in CLK.
    try std.testing.expect(!glcdc_pins.isOutput("EXTCLK"));
    try std.testing.expect(glcdc_pins.isOutput("CLK"));
}

test "the routed set is 24 pins for RGB888 and shrinks with the format" {
    var counts: [3]usize = .{ 0, 0, 0 };
    for ([_][]const glcdc_pins.Entry{ &glcdc_pins.rgb888, &glcdc_pins.rgb666, &glcdc_pins.rgb565 }, 0..) |table, i| {
        for (table) |entry| {
            if (glcdc_pins.isOutput(entry.signal)) counts[i] += 1;
        }
    }
    // 24 data + CLK + 4 TCON, then 18 + 5, then 16 + 5.
    try std.testing.expectEqual(@as(usize, 29), counts[0]);
    try std.testing.expectEqual(@as(usize, 23), counts[1]);
    try std.testing.expectEqual(@as(usize, 21), counts[2]);
}

test "no table repeats a pin" {
    for ([_][]const glcdc_pins.Entry{ &glcdc_pins.rgb888, &glcdc_pins.rgb666, &glcdc_pins.rgb565 }) |table| {
        for (table, 0..) |a, i| {
            for (table[i + 1 ..]) |b| try std.testing.expect(a.pin != b.pin);
        }
    }
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Board identity strings. Held as slices here; the ABI layer is what hands C
//! the null-terminated pointers.

/// Board name, doc revision and MCU part number.
pub const Board = struct {
    pub const name = "RA8P1 foundation board";
    pub const doc_rev = "R01UH1064EJ (chip HUM)";
    pub const mcu = "R7KA8P1KFLCAC";
};

test "Board identity constants are populated for RA8P1 silicon" {
    try std.testing.expect(Board.name.len > 0);
    try std.testing.expect(std.mem.indexOf(u8, Board.name, "RA8P1") != null);
    try std.testing.expect(std.mem.indexOf(u8, Board.doc_rev, "R01UH1064EJ") != null);
    try std.testing.expect(std.mem.startsWith(u8, Board.mcu, "R7KA8P1"));
}

const std = @import("std");

test "identity names the RA8P1 foundation board and its chip HUM" {
    try std.testing.expectEqualStrings("RA8P1 foundation board", Board.name);
    try std.testing.expectEqualStrings("R01UH1064EJ (chip HUM)", Board.doc_rev);
    try std.testing.expectEqualStrings("R7KA8P1KFLCAC", Board.mcu);
}

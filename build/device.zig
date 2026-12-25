//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Per-device CPU and compile/link flags keyed by board directory.

const std = @import("std");
const arm_flags = @import("arm_flags.zig");

pub const Device = struct {
    name: []const u8,
    board: []const u8,
    cpu_select_flags: []const []const u8 = &arm_flags.cpu_select_flags,
    cpu_flags: []const []const u8 = &arm_flags.cpu_flags,
    compile_flags: []const []const u8 = &.{},
    link_flags: []const []const u8 = &.{},
};

pub const devices = [_]Device{
    .{ .name = "ek_ra8d2", .board = "libs/boards/ra8_board_ek_ra8d2" },
    .{ .name = "ra8p1", .board = "libs/boards/ra8_board_ra8p1", .compile_flags = &.{"-DRA8_DEVICE_RA8P1"} },
    .{ .name = "fpb_ra8e1", .board = "libs/boards/ra8_board_fpb_ra8e1", .compile_flags = &.{"-DRA8_DEVICE_RA8E1"} },
    .{
        .name = "fpb_ra4t1",
        .board = "libs/boards/ra8_board_fpb_ra4t1",
        .cpu_select_flags = &arm_flags.m33_cpu_select_flags,
        .cpu_flags = &arm_flags.m33_cpu_flags,
        .compile_flags = &.{"-DRA8_DEVICE_RA4T1"},
    },
};

pub fn forBoard(board: []const u8) Device {
    for (devices) |dev| {
        if (std.mem.eql(u8, dev.board, board)) return dev;
    }
    std.debug.panic("ra8: board '{s}' has no device entry in device.zig", .{board});
}

pub fn compileFlags(board: []const u8) []const []const u8 {
    return forBoard(board).compile_flags;
}

pub fn linkFlags(board: []const u8) []const []const u8 {
    return forBoard(board).link_flags;
}

pub fn cpuFlags(board: []const u8) []const []const u8 {
    return forBoard(board).cpu_flags;
}

test "the RA8D2 is the base and adds nothing" {
    const d2 = forBoard("libs/boards/ra8_board_ek_ra8d2");
    try std.testing.expectEqual(@as(usize, 0), d2.compile_flags.len);
    try std.testing.expectEqual(@as(usize, 0), d2.link_flags.len);
}

test "the RA8P1 adds only the device define, never a DP -mfpu" {
    const p1 = forBoard("libs/boards/ra8_board_ra8p1");
    try std.testing.expectEqual(@as(usize, 1), p1.compile_flags.len);
    try std.testing.expectEqualStrings("-DRA8_DEVICE_RA8P1", p1.compile_flags[0]);
    for (devices) |dev| {
        for (dev.compile_flags) |flag| {
            try std.testing.expect(!std.mem.eql(u8, flag, "-mfpu=fpv5-d16"));
        }
    }
}

test "the device define does not reach the link line" {
    const p1 = forBoard("libs/boards/ra8_board_ra8p1");
    try std.testing.expectEqual(@as(usize, 0), p1.link_flags.len);
}

test "every device in the table names a board layer and consistent link flags" {
    for (devices) |dev| {
        try std.testing.expect(std.mem.startsWith(u8, dev.board, "libs/boards/ra8_board_"));
        for (dev.link_flags) |link_flag| {
            var found = false;
            for (dev.compile_flags) |compile_flag| {
                if (std.mem.eql(u8, link_flag, compile_flag)) found = true;
            }
            try std.testing.expect(found);
        }
    }
}

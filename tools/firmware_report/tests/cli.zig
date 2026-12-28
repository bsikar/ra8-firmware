//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `firmware_report` CLI argument validation.

const std = @import("std");
const cli = @import("cli");

test "firmware_report cli valid path borrows pointer and invalid args keep sentinel" {
    var path: ?[]const u8 = "sentinel";
    const app: []const u8 = "firmware_report";
    const image: []const u8 = "image.bin";
    const empty: []const u8 = "";
    const valid = [_]?[]const u8{ app, image };
    const missing = [_]?[]const u8{ app, null };
    const blank = [_]?[]const u8{ app, empty };
    const extra = [_]?[]const u8{ app, image, image };

    try std.testing.expectEqual(
        cli.CliStatus.ok,
        cli.parseArgs(&valid, &path),
    );
    const chosen = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(image.ptr, chosen.ptr);
    try std.testing.expectEqualStrings(image, chosen);

    path = "sentinel";
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(missing[0..1], &path),
    );
    const kept1 = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 's'), kept1[0]);
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(&blank, &path),
    );
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(&extra, &path),
    );
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(null, &path),
    );
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(&valid, null),
    );
    const kept2 = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 's'), kept2[0]);
}

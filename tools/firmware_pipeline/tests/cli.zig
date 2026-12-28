//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `firmware_pipeline` CLI argument validation.

const std = @import("std");
const cli = @import("cli");

test "firmware_pipeline cli argument policy borrows valid path and rejects invalid" {
    var path: ?[]const u8 = "sentinel";
    const app: []const u8 = "firmware_pipeline";
    const image: []const u8 = "image.bin";
    const empty: []const u8 = "";
    const valid = [_]?[]const u8{ app, image };
    const missing = [_]?[]const u8{ app, null };
    const blank = [_]?[]const u8{ app, empty };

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
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(&missing, &path),
    );
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(&blank, &path),
    );
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(null, &path),
    );
    try std.testing.expectEqual(
        cli.CliStatus.usage,
        cli.parseArgs(&valid, null),
    );
    const preserved = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 's'), preserved[0]);
}

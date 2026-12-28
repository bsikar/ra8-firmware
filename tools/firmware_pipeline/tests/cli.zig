// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tools/firmware_pipeline/tests/src/test_cli.c`.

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
        cli.k_firmware_pipeline_cli_ok,
        cli.priv_firmware_pipeline_parse_args(&valid, &path),
    );
    const chosen = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(image.ptr, chosen.ptr);
    try std.testing.expectEqualStrings(image, chosen);

    path = "sentinel";
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(missing[0..1], &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(&missing, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(&blank, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(null, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(&valid, null),
    );
    const preserved = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 's'), preserved[0]);
}

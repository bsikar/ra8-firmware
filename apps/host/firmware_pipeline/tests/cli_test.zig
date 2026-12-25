// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/host/firmware_pipeline/tests/src/test_cli.c`.

const std = @import("std");
const cli = @import("cli");

test "firmware_pipeline cli argument policy borrows valid path and rejects invalid" {
    var path: ?[*:0]const u8 = "sentinel";
    var app = "firmware_pipeline".*;
    var image = "image.bin".*;
    var empty = "".*;
    var valid = [_]?[*:0]u8{ &app, &image, null };
    var missing = [_]?[*:0]u8{ &app, null };
    var blank = [_]?[*:0]u8{ &app, &empty, null };

    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_ok,
        cli.priv_firmware_pipeline_parse_args(2, &valid, &path),
    );
    try std.testing.expectEqual(@as(?[*]const u8, &image), @as(?[*]const u8, path));

    path = "sentinel";
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(1, &missing, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(2, &missing, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(2, &blank, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(2, null, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_pipeline_cli_usage,
        cli.priv_firmware_pipeline_parse_args(2, &valid, null),
    );
    const preserved = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 's'), preserved[0]);
}

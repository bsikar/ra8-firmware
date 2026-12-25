// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/host/firmware_report/tests/src/test_cli.c`.

const std = @import("std");
const cli = @import("cli");

test "firmware_report cli valid path borrows pointer and invalid args keep sentinel" {
    var path: ?[*:0]const u8 = "sentinel";
    var app = "firmware_report".*;
    var image = "image.bin".*;
    var empty = "".*;
    var valid = [_]?[*:0]u8{ &app, &image, null };
    var missing = [_]?[*:0]u8{ &app, null };
    var blank = [_]?[*:0]u8{ &app, &empty, null };

    try std.testing.expectEqual(
        cli.k_firmware_report_cli_ok,
        cli.priv_firmware_report_parse_args(2, &valid, &path),
    );
    try std.testing.expectEqual(@as(?[*]const u8, &image), @as(?[*]const u8, path));

    path = "sentinel";
    try std.testing.expectEqual(
        cli.k_firmware_report_cli_usage,
        cli.priv_firmware_report_parse_args(1, &missing, &path),
    );
    const kept1 = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 's'), kept1[0]);
    try std.testing.expectEqual(
        cli.k_firmware_report_cli_usage,
        cli.priv_firmware_report_parse_args(2, &blank, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_report_cli_usage,
        cli.priv_firmware_report_parse_args(3, &valid, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_report_cli_usage,
        cli.priv_firmware_report_parse_args(2, null, &path),
    );
    try std.testing.expectEqual(
        cli.k_firmware_report_cli_usage,
        cli.priv_firmware_report_parse_args(2, &valid, null),
    );
    const kept2 = path orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u8, 's'), kept2[0]);
}

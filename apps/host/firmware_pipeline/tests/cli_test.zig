// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/host/firmware_pipeline/tests/src/test_cli.c`.

const std = @import("std");
const c = @import("c");

test "firmware_pipeline cli argument policy borrows valid path and rejects invalid" {
    var path: [*c]const u8 = "sentinel";
    var app = "firmware_pipeline".*;
    var image = "image.bin".*;
    var empty = "".*;
    var valid = [_][*c]u8{ &app, &image, null };
    var missing = [_][*c]u8{ &app, null };
    var blank = [_][*c]u8{ &app, &empty, null };

    try std.testing.expectEqual(
        c.k_firmware_pipeline_cli_ok,
        c.priv_firmware_pipeline_parse_args(2, &valid, &path),
    );
    try std.testing.expectEqual(@as(?[*]const u8, &image), @as(?[*]const u8, path));

    path = "sentinel";
    try std.testing.expectEqual(
        c.k_firmware_pipeline_cli_usage,
        c.priv_firmware_pipeline_parse_args(1, &missing, &path),
    );
    try std.testing.expectEqual(
        c.k_firmware_pipeline_cli_usage,
        c.priv_firmware_pipeline_parse_args(2, &missing, &path),
    );
    try std.testing.expectEqual(
        c.k_firmware_pipeline_cli_usage,
        c.priv_firmware_pipeline_parse_args(2, &blank, &path),
    );
    try std.testing.expectEqual(
        c.k_firmware_pipeline_cli_usage,
        c.priv_firmware_pipeline_parse_args(2, null, &path),
    );
    try std.testing.expectEqual(
        c.k_firmware_pipeline_cli_usage,
        c.priv_firmware_pipeline_parse_args(2, &valid, null),
    );
    try std.testing.expectEqual(@as(u8, 's'), path[0]);
}

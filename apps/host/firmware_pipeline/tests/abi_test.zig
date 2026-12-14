// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/host/firmware_pipeline/tests/src/test_abi.c`.

const std = @import("std");
const adapter = @import("adapter");
const c = adapter.c;

test "firmware_pipeline_analyze ABI contract and unchanged outputs on error" {
    const input = [_]u8{ 0, 0xff, 7 };
    var config: c.firmware_pipeline_config_t = .{
        .abi_version = c.k_firmware_pipeline_abi_version,
        .reserved0 = 0,
    };
    var result: c.firmware_pipeline_result_t = undefined;
    @memset(std.mem.asBytes(&result), 0xa5);

    try std.testing.expectEqual(
        c.k_firmware_pipeline_ok,
        adapter.firmware_pipeline_analyze(&config, &input, input.len, &result),
    );
    try std.testing.expectEqual(@as(u64, 3), result.byte_count);
    try std.testing.expectEqual(@as(u64, 1), result.zero_count);
    try std.testing.expectEqual(@as(u64, 1), result.erased_count);
    try std.testing.expectEqual(@as(u8, 0xf8), result.zig_xor8);
    try std.testing.expectEqual(@as(u8, 0x5a), result.zig_stage_marker);

    const saved = result;
    config.abi_version = 0;
    try std.testing.expectEqual(
        c.k_firmware_pipeline_invalid_argument,
        adapter.firmware_pipeline_analyze(&config, &input, input.len, &result),
    );
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&result));
    config.abi_version = c.k_firmware_pipeline_abi_version;

    config.reserved0 = 1;
    try std.testing.expectEqual(
        c.k_firmware_pipeline_invalid_argument,
        adapter.firmware_pipeline_analyze(&config, &input, input.len, &result),
    );
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&result));
    config.reserved0 = 0;

    try std.testing.expectEqual(
        c.k_firmware_pipeline_invalid_argument,
        adapter.firmware_pipeline_analyze(null, &input, input.len, &result),
    );
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&result));

    try std.testing.expectEqual(
        c.k_firmware_pipeline_invalid_argument,
        adapter.firmware_pipeline_analyze(&config, null, input.len, &result),
    );
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&result));

    try std.testing.expectEqual(
        c.k_firmware_pipeline_invalid_argument,
        adapter.firmware_pipeline_analyze(&config, &input, input.len, null),
    );

    try std.testing.expectEqual(
        c.k_firmware_pipeline_invalid_size,
        adapter.firmware_pipeline_analyze(&config, &input, (16 * 1024 * 1024) + 1, &result),
    );
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&result));

    try std.testing.expectEqual(
        c.k_firmware_pipeline_empty_image,
        adapter.firmware_pipeline_analyze(&config, &input, 0, &result),
    );
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&result));
}

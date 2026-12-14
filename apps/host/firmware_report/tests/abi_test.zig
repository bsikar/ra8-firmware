// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/host/firmware_report/tests/src/test_abi.c`.

const std = @import("std");
const abi = @import("abi");

test "firmware_report ABI lifecycle and invalid query isolation" {
    const input = [_]u8{ 0, 0xff, 7 };
    var handle: ?*abi.ReportHandle = null;
    var output: abi.ReportSummary = .{
        .byte_count = std.math.maxInt(u64),
        .zero_count = std.math.maxInt(u64),
        .erased_count = std.math.maxInt(u64),
        .fnv1a64 = std.math.maxInt(u64),
    };

    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_create(&input, input.len, &handle));
    try std.testing.expect(handle != null);
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_query(handle, &output));
    try std.testing.expectEqual(@as(u64, 3), output.byte_count);
    try std.testing.expectEqual(@as(u64, 1), output.zero_count);
    try std.testing.expectEqual(@as(u64, 1), output.erased_count);

    const saved = output;
    const foreign: *const abi.ReportHandle = @ptrCast(&saved);
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_query(null, &output));
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&output));
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_query(foreign, &output));
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&output));
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_release(&handle));
    try std.testing.expect(handle == null);
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_release(&handle));
}

test "firmware_report ABI rejects stale generation handle and invalid create" {
    const input = [_]u8{ 0, 0xff, 7 };
    var handle: ?*abi.ReportHandle = null;
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_create(&input, input.len, &handle));
    var stale = handle;
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_release(&handle));
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_create(&input, input.len, &handle));

    const saved: abi.ReportSummary = .{
        .byte_count = std.math.maxInt(u64),
        .zero_count = std.math.maxInt(u64),
        .erased_count = std.math.maxInt(u64),
        .fnv1a64 = std.math.maxInt(u64),
    };
    var output = saved;
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_query(stale, &output));
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&output));
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_release(&stale));
    try std.testing.expect(stale != null);
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_release(&handle));

    var bad_handle: ?*abi.ReportHandle = null;
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_create(null, 1, &bad_handle));
    try std.testing.expect(bad_handle == null);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig provider and C23 ABI lifecycle tests for firmware_report.

const std = @import("std");
const abi = @import("abi");
const provider = abi.provider;

test "summarizes empty image" {
    const summary = provider.summarize(&.{});
    try std.testing.expectEqual(@as(u64, 0), summary.byte_count);
    try std.testing.expectEqual(@as(u64, 0), summary.zero_count);
    try std.testing.expectEqual(@as(u64, 0), summary.erased_count);
    try std.testing.expectEqual(@as(u64, 0xcbf2_9ce4_8422_2325), summary.fnv1a64);
}

test "summarizes boundary byte values" {
    const summary = provider.summarize(&[_]u8{ 0, 1, 0xff, 0, 0xff });
    try std.testing.expectEqual(@as(u64, 5), summary.byte_count);
    try std.testing.expectEqual(@as(u64, 2), summary.zero_count);
    try std.testing.expectEqual(@as(u64, 2), summary.erased_count);
    try std.testing.expectEqual(@as(u64, 0xf8c7_51d3_78ed_45b6), summary.fnv1a64);
}

test "summarizes known text" {
    try std.testing.expectEqual(@as(u64, 0xa430_d846_80aa_bd0b), provider.summarize("hello").fnv1a64);
}

test "ABI lifecycle and unchanged outputs on failure" {
    const input = [_]u8{ 0, 0xff, 7 };
    var handle: ?*abi.ReportHandle = null;
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_create(&input, input.len, &handle));
    try std.testing.expect(handle != null);

    var output = abi.ReportSummary{
        .byte_count = std.math.maxInt(u64),
        .zero_count = std.math.maxInt(u64),
        .erased_count = std.math.maxInt(u64),
        .fnv1a64 = std.math.maxInt(u64),
    };
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_query(handle, &output));
    try std.testing.expectEqual(@as(u64, 3), output.byte_count);

    const saved = output;
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_query(null, &output));
    try std.testing.expectEqual(saved, output);

    const foreign: *const abi.ReportHandle = @ptrFromInt(std.math.maxInt(usize));
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_query(foreign, &output));
    try std.testing.expectEqual(saved, output);

    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_release(&handle));
    try std.testing.expectEqual(@as(?*abi.ReportHandle, null), handle);
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_release(&handle));
}

test "create rejects invalid inputs without output" {
    var handle: ?*abi.ReportHandle = null;
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_create(null, 1, &handle));
    try std.testing.expectEqual(@as(?*abi.ReportHandle, null), handle);

    const placeholder = [_]u8{0};
    try std.testing.expectEqual(
        abi.ReportStatus.invalid_size,
        abi.firmware_report_create(&placeholder, abi.max_image_size + 1, &handle),
    );
    try std.testing.expectEqual(@as(?*abi.ReportHandle, null), handle);
}

test "create enforces single live owner" {
    var first: ?*abi.ReportHandle = null;
    var second: ?*abi.ReportHandle = null;
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_create(null, 0, &first));
    try std.testing.expectEqual(abi.ReportStatus.capacity_unavailable, abi.firmware_report_create(null, 0, &second));
    try std.testing.expectEqual(@as(?*abi.ReportHandle, null), second);
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_release(&first));
}

test "query rejects null output and leaves handle live" {
    var handle: ?*abi.ReportHandle = null;
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_create(null, 0, &handle));
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_query(handle, null));
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_release(&handle));
}

test "create rejects occupied output slot" {
    const sentinel: *abi.ReportHandle = @ptrFromInt(0x1234);
    var handle: ?*abi.ReportHandle = sentinel;
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_create(null, 0, &handle));
    try std.testing.expectEqual(@as(?*abi.ReportHandle, sentinel), handle);
}

test "release rejects null slot" {
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_release(null));
}

test "stale alias cannot access later generation" {
    var first: ?*abi.ReportHandle = null;
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_create(null, 0, &first));
    var stale = first;
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_release(&first));

    var second: ?*abi.ReportHandle = null;
    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_create(null, 0, &second));

    var output = abi.ReportSummary{
        .byte_count = std.math.maxInt(u64),
        .zero_count = std.math.maxInt(u64),
        .erased_count = std.math.maxInt(u64),
        .fnv1a64 = std.math.maxInt(u64),
    };
    const saved = output;
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_query(stale, &output));
    try std.testing.expectEqual(saved, output);
    try std.testing.expectEqual(abi.ReportStatus.invalid_argument, abi.firmware_report_release(&stale));
    try std.testing.expect(stale != null);

    try std.testing.expectEqual(abi.ReportStatus.ok, abi.firmware_report_release(&second));
}

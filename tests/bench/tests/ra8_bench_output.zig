//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic golden for the descriptor-backed benchmark CSV writer.

const std = @import("std");
const bench = @import("bench_output");

const bench_golden_capacity: usize = 256;

const BenchGoldenSink = struct {
    bytes: [bench_golden_capacity]u8 = @splat(0),
    length: usize = 0,
};

fn benchGoldenWrite(context: ?*anyopaque, bytes: ?[*]const u8, length: usize) bench.Result {
    const sink: *BenchGoldenSink = @ptrCast(@alignCast(context.?));
    const available = sink.bytes.len - sink.length;
    var result: bench.Result = .{};
    if (length > available) {
        result.status = bench.status_short;
        return result;
    }
    if (length > 0) {
        @memcpy(sink.bytes[sink.length..][0..length], bytes.?[0..length]);
        sink.length += length;
    }
    result.status = bench.status_ok;
    result.accepted = length;
    return result;
}

test "benchmark CSV header and row golden matches byte-for-byte" {
    const expected =
        "# ra8_bench: bench_fixture\n" ++
        "name,iterations,ns_per_op,MB_per_s\n" ++
        "fixture,4,250.00,1000.00\n";

    var sink: BenchGoldenSink = .{};
    var output: bench.Output = .{};
    try std.testing.expect(bench.init(&output, benchGoldenWrite, &sink));
    try std.testing.expectEqual(bench.status_ok, bench.printHeader(&output, "bench_fixture"));
    try std.testing.expectEqual(bench.status_ok, bench.report(&output, "fixture", 4, 1000, 250));
    try std.testing.expectEqual(expected.len, sink.length);
    try std.testing.expectEqualStrings(expected, sink.bytes[0..sink.length]);
}

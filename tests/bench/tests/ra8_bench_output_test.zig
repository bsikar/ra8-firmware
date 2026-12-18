//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic golden for the descriptor-backed benchmark CSV writer.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");

const k_bench_golden_capacity: usize = 256;

const BenchGoldenSink = struct {
    bytes: [k_bench_golden_capacity]u8 = @splat(0),
    length: usize = 0,
};

fn benchGoldenWrite(context: ?*anyopaque, bytes: [*c]const u8, length: usize) callconv(.c) c.ra8_test_output_result_t {
    const sink: *BenchGoldenSink = @ptrCast(@alignCast(context.?));
    const available = sink.bytes.len - sink.length;
    var result: c.ra8_test_output_result_t = std.mem.zeroes(c.ra8_test_output_result_t);
    if (length > available) {
        result.status = c.k_ra8_test_output_short;
        return result;
    }
    if (length > 0) {
        @memcpy(sink.bytes[sink.length..][0..length], bytes[0..length]);
        sink.length += length;
    }
    result.status = c.k_ra8_test_output_ok;
    result.accepted = length;
    return result;
}

test "benchmark CSV header and row golden matches byte-for-byte" {
    const k_expected =
        "# ra8_bench: bench_fixture\n" ++
        "name,iterations,ns_per_op,MB_per_s\n" ++
        "fixture,4,250.00,1000.00\n";

    var sink: BenchGoldenSink = .{};
    var output: c.ra8_test_output_t = std.mem.zeroes(c.ra8_test_output_t);
    try std.testing.expect(c.internal_test_output_init(&output, benchGoldenWrite, &sink));
    try std.testing.expectEqual(c.k_ra8_test_output_ok, c.internal_bench_print_header(&output, "bench_fixture"));
    try std.testing.expectEqual(c.k_ra8_test_output_ok, c.internal_bench_report(&output, "fixture", 4, 1000, 250));
    try std.testing.expectEqual(k_expected.len, sink.length);
    try std.testing.expectEqualStrings(k_expected, sink.bytes[0..sink.length]);
}

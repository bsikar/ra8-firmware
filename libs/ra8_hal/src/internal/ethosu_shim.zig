//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Arm ethos-u-core-driver adapter logic over ra8_npu (RA8FW-573): the
//! ethosu_invoke_v3 argument checks and the ra8_npu_job_t it submits.
//! The C exports live in ethosu_shim_abi.zig.

/// `k_ra8_npu_region_count`: BASEPn region pairs in one job.
pub const max_regions: usize = 8;

/// Mirror of `ra8_npu_job_t` (ra8_npu.h).
pub const Job = extern struct {
    cmd_stream: ?*const anyopaque = null,
    cmd_stream_bytes: u32 = 0,
    region_count: u8 = 0,
    region_base: [max_regions]u64 = @splat(0),
};

/// `struct ethosu_driver`, opaque to C callers.
pub const Driver = extern struct {
    reserved: bool = false,
};

/// The ethosu_invoke_v3 arguments the adapter looks at.
pub const Invoke = struct {
    drv: ?*const Driver,
    cmd: ?*const anyopaque,
    size: c_int,
    bases: ?[*]const u64,
    count: c_int,
};

pub const ArgError = error{
    NullDriver,
    NullStream,
    EmptyStream,
    NegativeCount,
    TooManyRegions,
    NullBases,
};

/// Rejects what the C adapter rejected, in the same order. The region
/// bound comes before any copy so a large count never overruns the job.
pub fn check(a: Invoke) ArgError!void {
    if (a.drv == null) return error.NullDriver;
    if (a.cmd == null) return error.NullStream;
    if (a.size <= 0) return error.EmptyStream;
    if (a.count < 0) return error.NegativeCount;
    if (@as(u32, @intCast(a.count)) > max_regions) return error.TooManyRegions;
    if (a.count > 0 and a.bases == null) return error.NullBases;
}

/// The log line the C adapter wrote for each rejection.
pub fn message(err: ArgError) [*:0]const u8 {
    return switch (err) {
        error.NullDriver => "invoke: null driver",
        error.NullStream => "invoke: null command stream",
        error.EmptyStream => "invoke: empty command stream",
        error.NegativeCount => "invoke: negative region count",
        error.TooManyRegions => "invoke: too many regions",
        error.NullBases => "invoke: null base_addr array",
    };
}

/// Builds the job for arguments that passed `check`.
pub fn buildJob(a: Invoke) Job {
    var job = Job{
        .cmd_stream = a.cmd,
        .cmd_stream_bytes = @intCast(a.size),
        .region_count = @intCast(a.count),
    };
    if (a.bases) |bases| {
        for (job.region_base[0..job.region_count], 0..) |*slot, i| slot.* = bases[i];
    }
    return job;
}

// --- tests ---

const std = @import("std");
const shim = @This();

const stream = [_]u32{ 0x0000_0001, 0x0000_0000 };
const test_bases = [_]u64{ 0x2200_0000, 0x2201_0000, 0x6A00_0000 };
const drv = shim.Driver{};

fn ok() shim.Invoke {
    return .{ .drv = &drv, .cmd = &stream, .size = 8, .bases = &test_bases, .count = 3 };
}

test "Job matches the ra8_npu_job_t C layout" {
    try std.testing.expectEqual(@as(usize, 16), @offsetOf(shim.Job, "region_base"));
    try std.testing.expectEqual(@as(usize, 16 + 8 * 8), @sizeOf(shim.Job));
    try std.testing.expectEqual(@as(usize, 1), @sizeOf(shim.Driver));
}

test "valid arguments pass and build the job" {
    const a = ok();
    try shim.check(a);
    const job = shim.buildJob(a);
    try std.testing.expectEqual(@as(?*const anyopaque, &stream), job.cmd_stream);
    try std.testing.expectEqual(@as(u32, 8), job.cmd_stream_bytes);
    try std.testing.expectEqual(@as(u8, 3), job.region_count);
    try std.testing.expectEqualSlices(u64, &test_bases, job.region_base[0..3]);
    try std.testing.expectEqual(@as(u64, 0), job.region_base[3]);
}

test "zero regions need no base array" {
    var a = ok();
    a.count = 0;
    a.bases = null;
    try shim.check(a);
    try std.testing.expectEqual(@as(u8, 0), shim.buildJob(a).region_count);
}

test "rejections follow the C order" {
    var a = ok();
    a.drv = null;
    a.cmd = null;
    try std.testing.expectError(error.NullDriver, shim.check(a));
    a = ok();
    a.cmd = null;
    a.size = 0;
    try std.testing.expectError(error.NullStream, shim.check(a));
    a = ok();
    a.size = 0;
    try std.testing.expectError(error.EmptyStream, shim.check(a));
    a = ok();
    a.size = -4;
    try std.testing.expectError(error.EmptyStream, shim.check(a));
}

test "region count is bounded before any copy" {
    var a = ok();
    a.count = -1;
    try std.testing.expectError(error.NegativeCount, shim.check(a));
    a.count = 9;
    a.bases = null;
    try std.testing.expectError(error.TooManyRegions, shim.check(a));
    a.count = 8;
    try std.testing.expectError(error.NullBases, shim.check(a));
}

test "every rejection has the C log line" {
    try std.testing.expectEqualStrings("invoke: null driver", std.mem.span(shim.message(error.NullDriver)));
    try std.testing.expectEqualStrings("invoke: too many regions", std.mem.span(shim.message(error.TooManyRegions)));
    try std.testing.expectEqualStrings("invoke: null base_addr array", std.mem.span(shim.message(error.NullBases)));
}

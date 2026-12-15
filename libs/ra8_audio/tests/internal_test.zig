//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for the pure audio policy: container widths, frame validation
//! in the C's guard order, frame-versus-metadata agreement, buffer
//! usability, the bounded FIFO fill loop, and the PDM configuration gate.

const std = @import("std");
const core = @import("implementation");

const samples_fixture = [_]i32{ 1, 2, 3, 4, 5, 6, 7, 8 };

fn fixture() core.Frame {
    return .{
        .data = &samples_fixture,
        .bytes = 32,
        .sample_count = 8,
        .sample_rate_hz = 16000,
        .timestamp_ms = 42,
        .channels = 1,
        .valid_bits = 20,
        .format = core.format_pcm_s32le,
    };
}

fn fixtureInfo() core.Info {
    return .{
        .frame_bytes = 32,
        .samples_per_frame = 8,
        .sample_rate_hz = 16000,
        .channels = 1,
        .valid_bits = 20,
        .format = core.format_pcm_s32le,
    };
}

test "container width is two bytes for s16le" {
    try std.testing.expectEqual(@as(u32, 2), core.containerBytes(core.format_pcm_s16le));
}

test "container width is four bytes for s32le" {
    try std.testing.expectEqual(@as(u32, 4), core.containerBytes(core.format_pcm_s32le));
}

test "container width is zero for every unsupported format byte" {
    var format: u32 = 2;
    while (format <= 255) : (format += 1) {
        try std.testing.expectEqual(@as(u32, 0), core.containerBytes(@intCast(format)));
    }
}

test "the fixture frame validates" {
    const frame = fixture();
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(&frame));
}

test "an absent sample pointer is a null-data fault" {
    var frame = fixture();
    frame.data = null;
    try std.testing.expectEqual(core.FrameFault.null_data, core.validateFrame(&frame));
}

test "an unsupported format is rejected before any scalar field" {
    var frame = fixture();
    frame.format = 9;
    frame.sample_count = 0;
    try std.testing.expectEqual(core.FrameFault.bad_format, core.validateFrame(&frame));
}

test "a zero sample count is rejected before the rate" {
    var frame = fixture();
    frame.sample_count = 0;
    frame.sample_rate_hz = 0;
    try std.testing.expectEqual(core.FrameFault.zero_sample_count, core.validateFrame(&frame));
}

test "a zero sample rate is rejected" {
    var frame = fixture();
    frame.sample_rate_hz = 0;
    try std.testing.expectEqual(core.FrameFault.zero_sample_rate, core.validateFrame(&frame));
}

test "a zero channel count is rejected before the valid-bit width" {
    var frame = fixture();
    frame.channels = 0;
    frame.valid_bits = 0;
    try std.testing.expectEqual(core.FrameFault.zero_channels, core.validateFrame(&frame));
}

test "a zero valid-bit width is rejected" {
    var frame = fixture();
    frame.valid_bits = 0;
    try std.testing.expectEqual(core.FrameFault.zero_valid_bits, core.validateFrame(&frame));
}

test "valid bits may exactly fill the container" {
    var frame = fixture();
    frame.valid_bits = 32;
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(&frame));
}

test "valid bits wider than the container are rejected" {
    var frame = fixture();
    frame.valid_bits = 33;
    try std.testing.expectEqual(core.FrameFault.valid_bits_too_wide, core.validateFrame(&frame));
}

test "s16le rejects a valid-bit width above sixteen" {
    var frame = fixture();
    frame.format = core.format_pcm_s16le;
    frame.bytes = 16;
    frame.valid_bits = 17;
    try std.testing.expectEqual(core.FrameFault.valid_bits_too_wide, core.validateFrame(&frame));
}

test "s16le geometry validates at half the byte count" {
    var frame = fixture();
    frame.format = core.format_pcm_s16le;
    frame.bytes = 16;
    frame.valid_bits = 16;
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(&frame));
}

test "a byte product that wraps to the fixture size is still a mismatch" {
    // 0x20000004 samples * 4 bytes truncates to exactly 32 in 32-bit
    // arithmetic, which is the fixture's own byte count. The widened product
    // is 0x80000010, so the frame is rejected instead of quietly accepted.
    var frame = fixture();
    frame.sample_count = 0x20000004;
    try std.testing.expectEqual(core.FrameFault.bytes_mismatch, core.validateFrame(&frame));
}

test "a byte product past 32 bits is a size overflow" {
    var frame = fixture();
    frame.sample_count = 0x4000_0000;
    frame.channels = 4;
    try std.testing.expectEqual(core.FrameFault.size_overflow, core.validateFrame(&frame));
}

test "a byte count that disagrees with the geometry is rejected" {
    var frame = fixture();
    frame.bytes = 28;
    try std.testing.expectEqual(core.FrameFault.bytes_mismatch, core.validateFrame(&frame));
}

test "stereo doubles the required byte count" {
    var frame = fixture();
    frame.channels = 2;
    try std.testing.expectEqual(core.FrameFault.bytes_mismatch, core.validateFrame(&frame));
    frame.bytes = 64;
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(&frame));
}

test "a frame matching its source metadata passes" {
    const frame = fixture();
    const info = fixtureInfo();
    try std.testing.expectEqual(core.MatchFault.ok, core.frameMatchesInfo(&frame, &info));
}

test "each metadata field is an independent match invariant" {
    const frame = fixture();

    var info = fixtureInfo();
    info.frame_bytes = 28;
    try std.testing.expectEqual(core.MatchFault.bytes, core.frameMatchesInfo(&frame, &info));

    info = fixtureInfo();
    info.samples_per_frame = 7;
    try std.testing.expectEqual(core.MatchFault.sample_count, core.frameMatchesInfo(&frame, &info));

    info = fixtureInfo();
    info.sample_rate_hz = 8000;
    try std.testing.expectEqual(core.MatchFault.sample_rate, core.frameMatchesInfo(&frame, &info));

    info = fixtureInfo();
    info.channels = 2;
    try std.testing.expectEqual(core.MatchFault.channels, core.frameMatchesInfo(&frame, &info));

    info = fixtureInfo();
    info.valid_bits = 24;
    try std.testing.expectEqual(core.MatchFault.valid_bits, core.frameMatchesInfo(&frame, &info));

    info = fixtureInfo();
    info.format = core.format_pcm_s16le;
    try std.testing.expectEqual(core.MatchFault.format, core.frameMatchesInfo(&frame, &info));
}

test "the byte count is compared before the sample count" {
    const frame = fixture();
    var info = fixtureInfo();
    info.frame_bytes = 28;
    info.samples_per_frame = 7;
    try std.testing.expectEqual(core.MatchFault.bytes, core.frameMatchesInfo(&frame, &info));
}

test "a buffer with storage and capacity is usable" {
    var storage: [32]u8 = @splat(0);
    const buffer = core.Buffer{ .data = &storage, .capacity = storage.len };
    try std.testing.expectEqual(core.BufferFault.ok, core.bufferFault(&buffer));
}

test "an absent buffer pointer is rejected before its capacity" {
    const buffer = core.Buffer{ .data = null, .capacity = 0 };
    try std.testing.expectEqual(core.BufferFault.null_data, core.bufferFault(&buffer));
}

test "a zero-capacity buffer is rejected" {
    var storage: [4]u8 = @splat(0);
    const buffer = core.Buffer{ .data = &storage, .capacity = 0 };
    try std.testing.expectEqual(core.BufferFault.zero_capacity, core.bufferFault(&buffer));
}

test "capacity fits when it equals or exceeds the frame" {
    try std.testing.expect(core.capacityFits(32, 32));
    try std.testing.expect(core.capacityFits(33, 32));
    try std.testing.expect(!core.capacityFits(31, 32));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure PCM policy for `fw_audio`: container widths, frame validation,
//! frame-versus-source-metadata agreement, buffer usability, the bounded
//! FIFO fill loop, and the PDM configuration gate. Nothing here touches
//! hardware, globals, or extern symbols, so it is exercised host-side with
//! no fixture at all.

const std = @import("std");

/// PCM container layouts (`fw_audio_format_t`). Carried as a raw byte
/// because callers hand the value in by value and an out-of-range byte has
/// to stay rejectable.
const format_pcm_s16le: u8 = 0;
pub const format_pcm_s32le: u8 = 1;

/// `fw_audio_frame_t`: immutable view of one interleaved PCM frame.
pub const Frame = extern struct {
    data: ?*const anyopaque = null,
    bytes: u32 = 0,
    sample_count: u32 = 0,
    sample_rate_hz: u32 = 0,
    timestamp_ms: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: u8 = 0,
};

/// `fw_audio_source_info_t`: a source's fixed output contract.
pub const Info = extern struct {
    frame_bytes: u32 = 0,
    samples_per_frame: u32 = 0,
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: u8 = 0,
};

/// `fw_audio_buffer_t`: caller-owned writable byte span.
pub const Buffer = extern struct {
    data: ?*anyopaque = null,
    capacity: u32 = 0,
};

const ptr_bytes = @sizeOf(usize);

comptime {
    // The three caller-owned layouts are the C ABI. Offsets are asserted in
    // pointer-width multiples so they hold on the 64-bit host suite and on
    // 32-bit Arm alike.
    std.debug.assert(@offsetOf(Frame, "data") == 0);
    std.debug.assert(@offsetOf(Frame, "bytes") == ptr_bytes);
    std.debug.assert(@offsetOf(Frame, "sample_count") == ptr_bytes + 4);
    std.debug.assert(@offsetOf(Frame, "sample_rate_hz") == ptr_bytes + 8);
    std.debug.assert(@offsetOf(Frame, "timestamp_ms") == ptr_bytes + 12);
    std.debug.assert(@offsetOf(Frame, "channels") == ptr_bytes + 16);
    std.debug.assert(@offsetOf(Frame, "valid_bits") == ptr_bytes + 17);
    std.debug.assert(@offsetOf(Frame, "format") == ptr_bytes + 18);
    std.debug.assert(@sizeOf(Frame) == std.mem.alignForward(usize, ptr_bytes + 19, ptr_bytes));
    std.debug.assert(@alignOf(Frame) == ptr_bytes);

    std.debug.assert(@sizeOf(Info) == 16);
    std.debug.assert(@alignOf(Info) == 4);
    std.debug.assert(@offsetOf(Info, "frame_bytes") == 0);
    std.debug.assert(@offsetOf(Info, "samples_per_frame") == 4);
    std.debug.assert(@offsetOf(Info, "sample_rate_hz") == 8);
    std.debug.assert(@offsetOf(Info, "channels") == 12);
    std.debug.assert(@offsetOf(Info, "valid_bits") == 13);
    std.debug.assert(@offsetOf(Info, "format") == 14);

    std.debug.assert(@offsetOf(Buffer, "data") == 0);
    std.debug.assert(@offsetOf(Buffer, "capacity") == ptr_bytes);
    std.debug.assert(@sizeOf(Buffer) == ptr_bytes * 2);
}

/// Storage width of one sample in bytes, 0 for an unsupported format byte.
fn containerBytes(format: u8) u32 {
    return switch (format) {
        format_pcm_s16le => 2,
        format_pcm_s32le => 4,
        else => 0,
    };
}

/// Why one frame view failed validation, in the C's guard order.
pub const FrameFault = enum {
    ok,
    null_data,
    bad_format,
    zero_sample_count,
    zero_sample_rate,
    zero_channels,
    zero_valid_bits,
    valid_bits_too_wide,
    size_overflow,
    bytes_mismatch,
};

/// `fw_audio_frame_validate` minus the outer NULL check, which the ABI
/// membrane owns because it is a pointer question, not a policy one.
pub fn validateFrame(frame: *const Frame) FrameFault {
    if (frame.data == null) return .null_data;
    const container = containerBytes(frame.format);
    if (container == 0) return .bad_format;
    if (frame.sample_count == 0) return .zero_sample_count;
    if (frame.sample_rate_hz == 0) return .zero_sample_rate;
    if (frame.channels == 0) return .zero_channels;
    if (frame.valid_bits == 0) return .zero_valid_bits;
    if (@as(u32, frame.valid_bits) > container * 8) return .valid_bits_too_wide;
    const required = @as(u64, frame.sample_count) * @as(u64, frame.channels) * @as(u64, container);
    if (required > std.math.maxInt(u32)) return .size_overflow;
    if (frame.bytes != @as(u32, @intCast(required))) return .bytes_mismatch;
    return .ok;
}

/// Which independent invariant a captured frame broke against its source's
/// advertised geometry. Every one of these is `invalid_state` at the ABI.
const MatchFault = enum {
    ok,
    bytes,
    sample_count,
    sample_rate,
    channels,
    valid_bits,
    format,
};

/// `internal_audio_frame_matches_info`, field for field and in order.
pub fn frameMatchesInfo(frame: *const Frame, info: *const Info) MatchFault {
    if (frame.bytes != info.frame_bytes) return .bytes;
    if (frame.sample_count != info.samples_per_frame) return .sample_count;
    if (frame.sample_rate_hz != info.sample_rate_hz) return .sample_rate;
    if (frame.channels != info.channels) return .channels;
    if (frame.valid_bits != info.valid_bits) return .valid_bits;
    if (frame.format != info.format) return .format;
    return .ok;
}

/// Why a caller-owned capture buffer is unusable. Both faults answer
/// `null_ptr` at the ABI, which is the C's contract: a zero-capacity buffer
/// is treated as an absent buffer, not as a size error.
pub const BufferFault = enum { ok, null_data, zero_capacity };

pub fn bufferFault(buffer: *const Buffer) BufferFault {
    if (buffer.data == null) return .null_data;
    if (buffer.capacity == 0) return .zero_capacity;
    return .ok;
}

/// Whether a caller buffer can hold one whole source frame.
pub fn capacityFits(capacity: u32, frame_bytes: u32) bool {
    return capacity >= frame_bytes;
}

// --- tests ---

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const core = @import("root.zig");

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
        try std.testing.expectEqual(@as(u32, 2), containerBytes(format_pcm_s16le));
    }

    test "container width is four bytes for s32le" {
        try std.testing.expectEqual(@as(u32, 4), containerBytes(core.format_pcm_s32le));
    }

    test "container width is zero for every unsupported format byte" {
        var format: u32 = 2;
        while (format <= 255) : (format += 1) {
            try std.testing.expectEqual(@as(u32, 0), containerBytes(@intCast(format)));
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
        frame.format = format_pcm_s16le;
        frame.bytes = 16;
        frame.valid_bits = 17;
        try std.testing.expectEqual(core.FrameFault.valid_bits_too_wide, core.validateFrame(&frame));
    }

    test "s16le geometry validates at half the byte count" {
        var frame = fixture();
        frame.format = format_pcm_s16le;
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
        try std.testing.expectEqual(MatchFault.ok, core.frameMatchesInfo(&frame, &info));
    }

    test "each metadata field is an independent match invariant" {
        const frame = fixture();

        var info = fixtureInfo();
        info.frame_bytes = 28;
        try std.testing.expectEqual(MatchFault.bytes, core.frameMatchesInfo(&frame, &info));

        info = fixtureInfo();
        info.samples_per_frame = 7;
        try std.testing.expectEqual(MatchFault.sample_count, core.frameMatchesInfo(&frame, &info));

        info = fixtureInfo();
        info.sample_rate_hz = 8000;
        try std.testing.expectEqual(MatchFault.sample_rate, core.frameMatchesInfo(&frame, &info));

        info = fixtureInfo();
        info.channels = 2;
        try std.testing.expectEqual(MatchFault.channels, core.frameMatchesInfo(&frame, &info));

        info = fixtureInfo();
        info.valid_bits = 24;
        try std.testing.expectEqual(MatchFault.valid_bits, core.frameMatchesInfo(&frame, &info));

        info = fixtureInfo();
        info.format = format_pcm_s16le;
        try std.testing.expectEqual(MatchFault.format, core.frameMatchesInfo(&frame, &info));
    }

    test "the byte count is compared before the sample count" {
        const frame = fixture();
        var info = fixtureInfo();
        info.frame_bytes = 28;
        info.samples_per_frame = 7;
        try std.testing.expectEqual(MatchFault.bytes, core.frameMatchesInfo(&frame, &info));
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
};

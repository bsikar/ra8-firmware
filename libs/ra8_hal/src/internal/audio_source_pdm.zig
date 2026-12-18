//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure PDM backend configuration validation and bounded FIFO fill policy.

const std = @import("std");

// ---------------------------------------------------------------------------
// PDM backend policy
// ---------------------------------------------------------------------------

/// `k_ra8_pdm_ch_count`: the channel selector is a bound, not an enum here,
/// because it arrives as a byte inside a caller-built configuration.
pub const pdm_channel_count: u8 = 3;

/// `k_pdm_source_alignment_mask`: PCM-S32LE buffers are 4-byte aligned.
pub const pdm_alignment_mask: usize = 3;

pub fn pdmBufferAligned(address: usize) bool {
    return (address & pdm_alignment_mask) == 0;
}

/// Why a PDM source configuration was rejected, in the C's guard order.
pub const PdmCfgFault = enum {
    ok,
    bad_channel,
    zero_sample_rate,
    zero_samples_per_frame,
    zero_poll_attempts,
    zero_valid_bits,
    valid_bits_too_wide,
    frame_bytes_overflow,
};

/// `internal_pdm_validate_cfg`. The frame size is returned separately so the
/// caller keeps the C's "compute once, store once" shape.
pub fn validatePdmCfg(
    channel: u8,
    sample_rate_hz: u32,
    samples_per_frame: u32,
    poll_attempts: u32,
    valid_bits: u8,
) PdmCfgFault {
    if (channel >= pdm_channel_count) return .bad_channel;
    if (sample_rate_hz == 0) return .zero_sample_rate;
    if (samples_per_frame == 0) return .zero_samples_per_frame;
    if (poll_attempts == 0) return .zero_poll_attempts;
    if (valid_bits == 0) return .zero_valid_bits;
    if (valid_bits > 32) return .valid_bits_too_wide;
    if (pdmFrameBytes(samples_per_frame) > std.math.maxInt(u32)) return .frame_bytes_overflow;
    return .ok;
}

/// PCM-S32LE frame size in bytes, widened so the product cannot wrap.
pub fn pdmFrameBytes(samples_per_frame: u32) u64 {
    return @as(u64, samples_per_frame) * @sizeOf(i32);
}

/// How many samples one interrupt span contributes to the frame in flight.
pub fn chunkLen(available: u32, remaining: u32) u32 {
    return if (available < remaining) available else remaining;
}

/// One bounded FIFO read: the HAL's status plus how many samples landed.
pub const ReadOutcome = struct { status: u16 = 0, got: u32 = 0 };

/// How the bounded fill loop ended.
pub const FillStatus = union(enum) { complete, timeout, failed: u16 };

/// `internal_pdm_fill`: read until the span is full or the attempt budget is
/// spent. `reader` is anything with `read(self, []i32) ReadOutcome`, so the
/// host tests drive it with no HAL at all.
///
/// One hardening: a reader claiming more samples than were asked for is
/// clamped to the remaining span. The C added `got` unchecked and would have
/// walked past the caller's buffer.
pub fn fillSamples(reader: anytype, samples: []i32, attempts: u32) FillStatus {
    const count: u32 = @intCast(samples.len);
    var filled: u32 = 0;
    var attempt: u32 = 0;
    while (attempt < attempts) : (attempt += 1) {
        if (filled == count) return .complete;
        const remaining = count - filled;
        const outcome = reader.read(samples[filled..]);
        if (outcome.status != 0) return .{ .failed = outcome.status };
        filled += if (outcome.got > remaining) remaining else outcome.got;
    }
    return .timeout;
}

// --- tests ---

const core = @This();

test "the PDM alignment mask accepts only four-byte addresses" {
    try std.testing.expect(core.pdmBufferAligned(0x2000_0000));
    try std.testing.expect(!core.pdmBufferAligned(0x2000_0001));
    try std.testing.expect(!core.pdmBufferAligned(0x2000_0002));
    try std.testing.expect(!core.pdmBufferAligned(0x2000_0003));
    try std.testing.expect(core.pdmBufferAligned(0x2000_0004));
}

test "a well-formed PDM configuration is accepted" {
    try std.testing.expectEqual(core.PdmCfgFault.ok, core.validatePdmCfg(2, 16000, 8, 4, 24));
}

test "a channel at or past the bound is rejected first" {
    try std.testing.expectEqual(core.PdmCfgFault.bad_channel, core.validatePdmCfg(3, 0, 0, 0, 0));
    try std.testing.expectEqual(core.PdmCfgFault.bad_channel, core.validatePdmCfg(255, 16000, 8, 4, 24));
    try std.testing.expectEqual(core.PdmCfgFault.ok, core.validatePdmCfg(0, 16000, 8, 4, 24));
}

test "PDM scalar gates fire in the C's order" {
    try std.testing.expectEqual(core.PdmCfgFault.zero_sample_rate, core.validatePdmCfg(2, 0, 0, 0, 0));
    try std.testing.expectEqual(core.PdmCfgFault.zero_samples_per_frame, core.validatePdmCfg(2, 16000, 0, 0, 0));
    try std.testing.expectEqual(core.PdmCfgFault.zero_poll_attempts, core.validatePdmCfg(2, 16000, 8, 0, 0));
    try std.testing.expectEqual(core.PdmCfgFault.zero_valid_bits, core.validatePdmCfg(2, 16000, 8, 4, 0));
}

test "PDM valid bits may reach but not exceed 32" {
    try std.testing.expectEqual(core.PdmCfgFault.ok, core.validatePdmCfg(2, 16000, 8, 4, 32));
    try std.testing.expectEqual(core.PdmCfgFault.valid_bits_too_wide, core.validatePdmCfg(2, 16000, 8, 4, 33));
}

test "a PDM frame past four gigabytes is a size fault" {
    const too_many: u32 = 0x4000_0000;
    try std.testing.expectEqual(
        core.PdmCfgFault.frame_bytes_overflow,
        core.validatePdmCfg(2, 16000, too_many, 4, 24),
    );
    try std.testing.expectEqual(core.PdmCfgFault.ok, core.validatePdmCfg(2, 16000, too_many - 1, 4, 24));
}

test "PDM frame bytes are four per sample and cannot wrap" {
    try std.testing.expectEqual(@as(u64, 32), core.pdmFrameBytes(8));
    try std.testing.expectEqual(@as(u64, 0x4_0000_0000), core.pdmFrameBytes(0xFFFF_FFFF) + 4);
}

test "a chunk is the smaller of what arrived and what the frame still needs" {
    try std.testing.expectEqual(@as(u32, 3), core.chunkLen(3, 8));
    try std.testing.expectEqual(@as(u32, 8), core.chunkLen(9, 8));
    try std.testing.expectEqual(@as(u32, 5), core.chunkLen(5, 5));
    try std.testing.expectEqual(@as(u32, 0), core.chunkLen(0, 5));
}

/// Bounded reader that hands back a fixed number of samples per attempt.
const StepReader = struct {
    per_call: u32,
    calls: u32 = 0,
    status: u16 = 0,
    fail_after: u32 = std.math.maxInt(u32),
    value: i32 = 7,

    pub fn read(self: *StepReader, out: []i32) core.ReadOutcome {
        self.calls += 1;
        if (self.calls > self.fail_after) return .{ .status = self.status, .got = 0 };
        const give = @min(self.per_call, @as(u32, @intCast(out.len)));
        for (out[0..give]) |*slot| slot.* = self.value;
        return .{ .got = give };
    }
};

test "the fill loop completes in one attempt when the FIFO is full" {
    var storage: [8]i32 = @splat(0);
    var reader = StepReader{ .per_call = 8 };
    try std.testing.expectEqual(core.FillStatus.complete, core.fillSamples(&reader, &storage, 4));
    try std.testing.expectEqual(@as(u32, 1), reader.calls);
    try std.testing.expectEqual(@as(i32, 7), storage[7]);
}

test "the fill loop accumulates across attempts" {
    var storage: [8]i32 = @splat(0);
    var reader = StepReader{ .per_call = 3 };
    try std.testing.expectEqual(core.FillStatus.complete, core.fillSamples(&reader, &storage, 8));
    // Three reads fill it, and a fourth pass observes the span is complete.
    try std.testing.expectEqual(@as(u32, 3), reader.calls);
}

test "an empty FIFO spends the attempt budget and times out" {
    var storage: [8]i32 = @splat(0);
    var reader = StepReader{ .per_call = 0 };
    try std.testing.expectEqual(core.FillStatus.timeout, core.fillSamples(&reader, &storage, 5));
    try std.testing.expectEqual(@as(u32, 5), reader.calls);
}

test "a zero attempt budget times out without reading" {
    var storage: [8]i32 = @splat(0);
    var reader = StepReader{ .per_call = 8 };
    try std.testing.expectEqual(core.FillStatus.timeout, core.fillSamples(&reader, &storage, 0));
    try std.testing.expectEqual(@as(u32, 0), reader.calls);
}

test "a transport error stops the fill and is forwarded verbatim" {
    var storage: [8]i32 = @splat(0);
    var reader = StepReader{ .per_call = 2, .status = 0x407, .fail_after = 1 };
    const status = core.fillSamples(&reader, &storage, 8);
    try std.testing.expectEqual(@as(u16, 0x407), status.failed);
    try std.testing.expectEqual(@as(u32, 2), reader.calls);
}

test "an over-reporting reader cannot walk past the caller's span" {
    var storage: [4]i32 = @splat(0);
    var reader = StepReader{ .per_call = 64 };
    try std.testing.expectEqual(core.FillStatus.complete, core.fillSamples(&reader, &storage, 4));
}

test "an empty span completes on the first attempt" {
    var storage = [_]i32{};
    var reader = StepReader{ .per_call = 1 };
    try std.testing.expectEqual(core.FillStatus.complete, core.fillSamples(&reader, &storage, 1));
    try std.testing.expectEqual(@as(u32, 0), reader.calls);
}

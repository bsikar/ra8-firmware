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

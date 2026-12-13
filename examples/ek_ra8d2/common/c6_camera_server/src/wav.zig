//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure WAV header serialization, PCM-S16LE conversion, and rolling ring math
//! for `c6_camera_server`.

const std = @import("std");

pub const rate_hz: u32 = 16000;
pub const frame_samples: u32 = 256;
pub const ring_samples: u32 = 16000;
pub const settle_ms: u32 = 300;
pub const discard_samples: u32 = 1024;
pub const poll_attempts: u32 = 500000;
pub const irq_priority: u8 = 5;
pub const bank_count: usize = 2;
pub const gain: i64 = 16;
pub const header_bytes: usize = 44;
pub const sample_bytes: usize = 2;
pub const wav_capacity: usize = header_bytes + (ring_samples * sample_bytes);
pub const ms_per_second: u32 = 1000;
pub const riff_overhead: u32 = 36;

pub const AudioBank = struct {
    write_index: u32 = 0,
    sample_count: u32 = 0,
    oldest_timestamp_ms: u32 = 0,
};

pub fn putU16(out: []u8, value: u16) void {
    out[0] = @intCast(value & 0xFF);
    out[1] = @intCast(value >> 8);
}

pub fn putU32(out: []u8, value: u32) void {
    out[0] = @intCast(value & 0xFF);
    out[1] = @intCast((value >> 8) & 0xFF);
    out[2] = @intCast((value >> 16) & 0xFF);
    out[3] = @intCast(value >> 24);
}

pub fn pcmS16(sample: i32) i16 {
    const amplified: i64 = @as(i64, sample) * gain;
    const scaled: i32 = @intCast(@divTrunc(amplified, 16));
    if (scaled > std.math.maxInt(i16)) return std.math.maxInt(i16);
    if (scaled < std.math.minInt(i16)) return std.math.minInt(i16);
    return @intCast(scaled);
}

pub fn writeHeader(wav: []u8, samples: u32) void {
    const data_bytes: u32 = samples * @as(u32, sample_bytes);
    @memcpy(wav[0..4], "RIFF");
    putU32(wav[4..8], riff_overhead + data_bytes);
    @memcpy(wav[8..16], "WAVEfmt ");
    putU32(wav[16..20], 16);
    putU16(wav[20..22], 1);
    putU16(wav[22..24], 1);
    putU32(wav[24..28], rate_hz);
    putU32(wav[28..32], rate_hz * @as(u32, sample_bytes));
    putU16(wav[32..34], sample_bytes);
    putU16(wav[34..36], 16);
    @memcpy(wav[36..40], "data");
    putU32(wav[40..44], data_bytes);
}

pub fn appendFrame(ring: []i32, meta: *AudioBank, samples: []const i32, timestamp_ms: u32) void {
    for (samples) |s| {
        ring[meta.write_index] = s;
        meta.write_index += 1;
        if (meta.write_index == ring_samples) {
            meta.write_index = 0;
        }
    }
    if (meta.sample_count < ring_samples) {
        const room = ring_samples - meta.sample_count;
        const count_u32: u32 = @intCast(samples.len);
        meta.sample_count += @min(count_u32, room);
    }
    const retained_ms: u32 = (meta.sample_count * ms_per_second) / rate_hz;
    const frame_ms: u32 = (@as(u32, @intCast(samples.len)) * ms_per_second) / rate_hz;
    const frame_end_ms: u32 = timestamp_ms +% frame_ms;
    meta.oldest_timestamp_ms = frame_end_ms -% retained_ms;
}

pub fn encodeSnapshot(ring: []const i32, samples: u32, write_index: u32, wav: []u8) u32 {
    const oldest: u32 = if (samples == ring_samples) write_index else 0;
    writeHeader(wav, samples);
    for (0..samples) |i| {
        var ring_index = oldest + @as(u32, @intCast(i));
        if (ring_index >= ring_samples) {
            ring_index -= ring_samples;
        }
        const pcm: u16 = @bitCast(pcmS16(ring[ring_index]));
        const off = header_bytes + (i * sample_bytes);
        putU16(wav[off .. off + 2], pcm);
    }
    return @as(u32, header_bytes) + (samples * @as(u32, sample_bytes));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-neutral audio sink interface (`AudioSink` / `ra8_audio_sink_ops`)
//! plus zero-storage `NullSink` and streaming CRC-32/FNV-1a helpers (`RA8FW-1703`).
//!
//! Concrete deterministic PCM, RIFF/WAVE, and `ra8-emulator` SSIE/I2S tap
//! adapters live in `sink_adapters.zig`.

const std = @import("std");

/// `ra8_err_t`-compatible status codes matching `libs/fw_audio/src/abi_types.zig`.
pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const invalid_size: u16 = 0x105;
    pub const not_supported: u16 = 0x107;
    pub const not_initialized: u16 = 0x10F;
    pub const buffer_full: u16 = 0x110;
    pub const hw_timeout: u16 = 0x203;
    pub const null_ptr: u16 = 0x504;
};

/// Interleaved PCM sample container formats accepted by `AudioSink`.
pub const SampleFormat = enum(u8) {
    pcm_s16le = 0,
    pcm_s24le = 1,
    pcm_s32le = 2,
    pcm_f32le = 3,

    /// Container byte width for one channel sample.
    pub fn bytesPerSample(self: SampleFormat) u8 {
        return switch (self) {
            .pcm_s16le => 2,
            .pcm_s24le => 3,
            .pcm_s32le, .pcm_f32le => 4,
        };
    }

    /// Maximum valid bits per sample for this container.
    pub fn maxValidBits(self: SampleFormat) u8 {
        return @as(u8, self.bytesPerSample()) * 8;
    }

    /// Bitmask entry used in `SinkCapabilities.supported_format_mask`.
    pub fn bitMask(self: SampleFormat) u8 {
        return @as(u8, 1) << @intCast(@backingInt(self));
    }

    /// Decode a raw ABI byte into a validated `SampleFormat`.
    pub fn fromByte(raw: u8) ?SampleFormat {
        return switch (raw) {
            0 => .pcm_s16le,
            1 => .pcm_s24le,
            2 => .pcm_s32le,
            3 => .pcm_f32le,
            else => null,
        };
    }
};

/// Bitmask advertising support for all four PCM container formats.
pub const all_formats_mask: u8 =
    SampleFormat.pcm_s16le.bitMask() |
    SampleFormat.pcm_s24le.bitMask() |
    SampleFormat.pcm_s32le.bitMask() |
    SampleFormat.pcm_f32le.bitMask();

/// Maximum channels supported by the embedded audio pipeline (stereo + multichannel).
pub const max_supported_channels: u8 = 8;
/// Minimum valid sample rate (8 kHz telephony / SILK floor).
pub const min_sample_rate_hz: u32 = 8_000;
/// Maximum valid sample rate (384 kHz high-res PCM / DSD256 decimated ceiling).
pub const max_sample_rate_hz: u32 = 384_000;

/// Stream geometry contract passed to `AudioSink.configure`.
pub const StreamSpec = extern struct {
    sample_rate_hz: u32 = 48_000,
    channels: u8 = 2,
    bit_depth: u8 = 16,
    format: u8 = @backingInt(SampleFormat.pcm_s16le),
    reserved: u8 = 0,
    max_frame_samples: u32 = 1024,

    /// Validate geometry fields and return `err.ok` or an explicit `err.*` code.
    pub fn validate(self: *const StreamSpec) u16 {
        if (self.sample_rate_hz < min_sample_rate_hz or self.sample_rate_hz > max_sample_rate_hz) {
            return err.invalid_arg;
        }
        if (self.channels == 0 or self.channels > max_supported_channels) {
            return err.invalid_arg;
        }
        const fmt = SampleFormat.fromByte(self.format) orelse return err.invalid_arg;
        if (self.bit_depth == 0 or self.bit_depth > fmt.maxValidBits()) {
            return err.invalid_arg;
        }
        if (self.max_frame_samples == 0) {
            return err.invalid_arg;
        }
        const frame_bytes_u64 = @as(u64, self.channels) * @as(u64, fmt.bytesPerSample());
        const max_block_bytes = frame_bytes_u64 * @as(u64, self.max_frame_samples);
        if (max_block_bytes > std.math.maxInt(u32)) {
            return err.invalid_size;
        }
        return err.ok;
    }

    /// Bytes occupied by one multi-channel sample frame (0 if invalid).
    pub fn bytesPerFrame(self: *const StreamSpec) u32 {
        const fmt = SampleFormat.fromByte(self.format) orelse return 0;
        return @as(u32, self.channels) * @as(u32, fmt.bytesPerSample());
    }

    /// Checked total byte count for `frame_count` interleaved frames.
    pub fn bytesForFrames(self: *const StreamSpec, frame_count: u32) ?usize {
        const bpf = self.bytesPerFrame();
        if (bpf == 0) return null;
        const total = @as(u64, bpf) * @as(u64, frame_count);
        if (total > std.math.maxInt(usize)) return null;
        return @intCast(total);
    }
};

/// Static capability advertisement returned by `AudioSink.getCaps`.
pub const SinkCapabilities = extern struct {
    min_sample_rate_hz: u32 = 8_000,
    max_sample_rate_hz: u32 = 192_000,
    max_channels: u8 = 2,
    supported_format_mask: u8 = all_formats_mask,
    supports_drain: u8 = 1,
    supports_pause: u8 = 1,
    supports_rate_switch: u8 = 1,
    reserved: [3]u8 = .{ 0, 0, 0 },
    fifo_frames: u32 = 0,
    dma_burst_frames: u32 = 0,

    /// True if `spec` fits within these advertised sink capabilities.
    pub fn accepts(self: *const SinkCapabilities, spec: *const StreamSpec) bool {
        if (spec.validate() != err.ok) return false;
        if (spec.sample_rate_hz < self.min_sample_rate_hz or spec.sample_rate_hz > self.max_sample_rate_hz) {
            return false;
        }
        if (spec.channels > self.max_channels) return false;
        const fmt = SampleFormat.fromByte(spec.format) orelse return false;
        return (self.supported_format_mask & fmt.bitMask()) != 0;
    }
};

/// Live sink telemetry counters returned by `AudioSink.getStats`.
pub const SinkStats = extern struct {
    frames_written: u64 = 0,
    bytes_written: u64 = 0,
    write_calls: u64 = 0,
    underrun_count: u32 = 0,
    overrun_count: u32 = 0,
    rate_switches: u32 = 0,
    pause_count: u32 = 0,
};

pub const ConfigureFn = *const fn (?*anyopaque, ?*const StreamSpec) callconv(.c) u16;
pub const WriteFramesFn = *const fn (?*anyopaque, ?*const anyopaque, u32, ?*u32) callconv(.c) u16;
pub const DrainFn = *const fn (?*anyopaque) callconv(.c) u16;
pub const PauseFn = *const fn (?*anyopaque, bool) callconv(.c) u16;
pub const StopFn = *const fn (?*anyopaque) callconv(.c) u16;
pub const GetCapsFn = *const fn (?*anyopaque, ?*SinkCapabilities) callconv(.c) u16;
pub const GetStatsFn = *const fn (?*anyopaque, ?*SinkStats) callconv(.c) u16;

/// `ra8_audio_sink_ops`: hardware-neutral C-ABI playback backend vtable.
pub const ra8_audio_sink_ops = extern struct {
    configure: ?ConfigureFn = null,
    write_frames: ?WriteFramesFn = null,
    drain: ?DrainFn = null,
    pause: ?PauseFn = null,
    stop: ?StopFn = null,
    get_caps: ?GetCapsFn = null,
    get_stats: ?GetStatsFn = null,
};

/// `AudioSink`: caller-owned handle binding a playback backend to its context.
pub const AudioSink = extern struct {
    ops: ?*const ra8_audio_sink_ops = null,
    ctx: ?*anyopaque = null,

    /// Configure stream format and sample rate on the underlying backend.
    pub fn configure(self: *AudioSink, spec: *const StreamSpec) u16 {
        const table = self.ops orelse return err.not_initialized;
        const configure_fn = table.configure orelse return err.not_initialized;
        const rc = spec.validate();
        if (rc != err.ok) return rc;
        return configure_fn(self.ctx, spec);
    }

    /// Submit up to `frame_count` interleaved frames; returns frames accepted in `out_written`.
    pub fn writeFrames(
        self: *AudioSink,
        data: ?*const anyopaque,
        frame_count: u32,
        out_written: *u32,
    ) u16 {
        out_written.* = 0;
        const table = self.ops orelse return err.not_initialized;
        const write_fn = table.write_frames orelse return err.not_initialized;
        if (frame_count == 0) return err.ok;
        if (data == null) return err.null_ptr;
        return write_fn(self.ctx, data, frame_count, out_written);
    }

    /// Write all `frame_count` frames across bounded partial writes (returns `err.hw_timeout`
    /// if a backend makes zero progress for `max_zero_progress_retries` consecutive calls).
    pub fn writeAllFrames(
        self: *AudioSink,
        raw_bytes: []const u8,
        spec: *const StreamSpec,
        frame_count: u32,
        max_zero_progress_retries: u32,
    ) u16 {
        if (frame_count == 0) return err.ok;
        const bpf = spec.bytesPerFrame();
        if (bpf == 0) return err.invalid_arg;
        const needed = spec.bytesForFrames(frame_count) orelse return err.invalid_size;
        if (raw_bytes.len < needed) return err.invalid_size;

        var offset_frames: u32 = 0;
        var zero_streak: u32 = 0;
        while (offset_frames < frame_count) {
            const byte_off: usize = @as(usize, offset_frames) * @as(usize, bpf);
            const remaining: u32 = frame_count - offset_frames;
            var written: u32 = 0;
            const rc = self.writeFrames(@ptrCast(raw_bytes.ptr + byte_off), remaining, &written);
            if (rc != err.ok) return rc;
            if (written > remaining) return err.invalid_state;
            if (written == 0) {
                zero_streak += 1;
                if (zero_streak > max_zero_progress_retries) return err.hw_timeout;
            } else {
                zero_streak = 0;
                offset_frames += written;
            }
        }
        return err.ok;
    }

    /// Drain queued audio frames cleanly (optional if backend omits `drain`).
    pub fn drain(self: *AudioSink) u16 {
        const table = self.ops orelse return err.not_initialized;
        const drain_fn = table.drain orelse return err.not_supported;
        return drain_fn(self.ctx);
    }

    /// Pause or resume playback (optional if backend omits `pause`).
    pub fn pause(self: *AudioSink, paused: bool) u16 {
        const table = self.ops orelse return err.not_initialized;
        const pause_fn = table.pause orelse return err.not_supported;
        return pause_fn(self.ctx, paused);
    }

    /// Stop playback and flush backend state.
    pub fn stop(self: *AudioSink) u16 {
        const table = self.ops orelse return err.not_initialized;
        const stop_fn = table.stop orelse return err.not_initialized;
        return stop_fn(self.ctx);
    }

    /// Query static capabilities advertised by the backend.
    pub fn getCaps(self: *const AudioSink, out_caps: *SinkCapabilities) u16 {
        out_caps.* = .{};
        const table = self.ops orelse return err.not_initialized;
        const caps_fn = table.get_caps orelse return err.not_supported;
        return caps_fn(self.ctx, out_caps);
    }

    /// Query runtime frame/byte/underrun statistics.
    pub fn getStats(self: *const AudioSink, out_stats: *SinkStats) u16 {
        out_stats.* = .{};
        const table = self.ops orelse return err.not_initialized;
        const stats_fn = table.get_stats orelse return err.not_supported;
        return stats_fn(self.ctx, out_stats);
    }
};

const ptr_bytes = @sizeOf(usize);

comptime {
    std.debug.assert(@sizeOf(StreamSpec) == 12);
    std.debug.assert(@alignOf(StreamSpec) == 4);
    std.debug.assert(@offsetOf(StreamSpec, "sample_rate_hz") == 0);
    std.debug.assert(@offsetOf(StreamSpec, "channels") == 4);
    std.debug.assert(@offsetOf(StreamSpec, "bit_depth") == 5);
    std.debug.assert(@offsetOf(StreamSpec, "format") == 6);
    std.debug.assert(@offsetOf(StreamSpec, "max_frame_samples") == 8);

    std.debug.assert(@sizeOf(SinkCapabilities) == 24);
    std.debug.assert(@offsetOf(SinkCapabilities, "fifo_frames") == 16);
    std.debug.assert(@offsetOf(SinkCapabilities, "dma_burst_frames") == 20);

    std.debug.assert(@sizeOf(SinkStats) == 40);
    std.debug.assert(@offsetOf(SinkStats, "frames_written") == 0);
    std.debug.assert(@offsetOf(SinkStats, "bytes_written") == 8);
    std.debug.assert(@offsetOf(SinkStats, "write_calls") == 16);
    std.debug.assert(@offsetOf(SinkStats, "underrun_count") == 24);
    std.debug.assert(@offsetOf(SinkStats, "overrun_count") == 28);
    std.debug.assert(@offsetOf(SinkStats, "rate_switches") == 32);
    std.debug.assert(@offsetOf(SinkStats, "pause_count") == 36);

    std.debug.assert(@sizeOf(ra8_audio_sink_ops) == ptr_bytes * 7);
    std.debug.assert(@sizeOf(AudioSink) == ptr_bytes * 2);
}

// ============================================================================
// Streaming CRC-32 (IEEE 802.3) & FNV-1a 64-bit helpers (zero-heap, pure Zig)
// ============================================================================

/// Update a running IEEE 802.3 CRC-32 state (initialized to `0xFFFF_FFFF`).
pub fn crc32Update(state: u32, bytes: []const u8) u32 {
    var crc = state;
    for (bytes) |b| {
        crc ^= @as(u32, b);
        var bit: u4 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = 0 -% (crc & 1);
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    return crc;
}

/// Finalize a running IEEE 802.3 CRC-32 state.
pub fn crc32Final(state: u32) u32 {
    return ~state;
}

/// Update a running 64-bit FNV-1a digest (initialized to `fnv1a64_offset_basis`).
pub fn fnv1a64Update(state: u64, bytes: []const u8) u64 {
    var h = state;
    for (bytes) |b| {
        h ^= @as(u64, b);
        h *%= 0x0000_0100_0000_01B3;
    }
    return h;
}

pub const fnv1a64_offset_basis: u64 = 0xcbf2_9ce4_8422_2325;

// ============================================================================
// Zero-Storage Null Timing Sink
// ============================================================================

/// Zero-storage sink for real-time throughput and cycle-budget benchmarks.
pub const NullSink = struct {
    spec: StreamSpec = .{},
    configured: bool = false,
    paused: bool = false,
    stats: SinkStats = .{},

    pub fn asSink(self: *NullSink) AudioSink {
        return .{ .ops = &null_ops, .ctx = @ptrCast(self) };
    }
};

fn nullCast(ctx: ?*anyopaque) ?*NullSink {
    const raw = ctx orelse return null;
    return @ptrCast(@alignCast(raw));
}

fn nullConfigure(ctx: ?*anyopaque, spec_ptr: ?*const StreamSpec) callconv(.c) u16 {
    const self = nullCast(ctx) orelse return err.null_ptr;
    const spec = spec_ptr orelse return err.null_ptr;
    const rc = spec.validate();
    if (rc != err.ok) return rc;
    if (self.configured and self.spec.sample_rate_hz != spec.sample_rate_hz) {
        self.stats.rate_switches += 1;
    }
    self.spec = spec.*;
    self.configured = true;
    self.paused = false;
    return err.ok;
}

fn nullWriteFrames(
    ctx: ?*anyopaque,
    data: ?*const anyopaque,
    frame_count: u32,
    out_written: ?*u32,
) callconv(.c) u16 {
    const self = nullCast(ctx) orelse return err.null_ptr;
    const written_ptr = out_written orelse return err.null_ptr;
    written_ptr.* = 0;
    if (!self.configured) return err.not_initialized;
    if (self.paused) return err.invalid_state;
    if (frame_count == 0) return err.ok;
    if (data == null) return err.null_ptr;

    self.stats.write_calls += 1;
    self.stats.frames_written += frame_count;
    self.stats.bytes_written += @as(u64, frame_count) * @as(u64, self.spec.bytesPerFrame());
    written_ptr.* = frame_count;
    return err.ok;
}

fn nullDrain(ctx: ?*anyopaque) callconv(.c) u16 {
    const self = nullCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;
    return err.ok;
}

fn nullPause(ctx: ?*anyopaque, paused: bool) callconv(.c) u16 {
    const self = nullCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;
    if (paused and !self.paused) self.stats.pause_count += 1;
    self.paused = paused;
    return err.ok;
}

fn nullStop(ctx: ?*anyopaque) callconv(.c) u16 {
    const self = nullCast(ctx) orelse return err.null_ptr;
    self.configured = false;
    self.paused = false;
    return err.ok;
}

fn nullGetCaps(ctx: ?*anyopaque, out_caps: ?*SinkCapabilities) callconv(.c) u16 {
    _ = nullCast(ctx) orelse return err.null_ptr;
    const caps = out_caps orelse return err.null_ptr;
    caps.* = .{
        .min_sample_rate_hz = min_sample_rate_hz,
        .max_sample_rate_hz = max_sample_rate_hz,
        .max_channels = max_supported_channels,
        .supported_format_mask = all_formats_mask,
        .supports_drain = 1,
        .supports_pause = 1,
        .supports_rate_switch = 1,
        .fifo_frames = 0,
        .dma_burst_frames = 0,
    };
    return err.ok;
}

fn nullGetStats(ctx: ?*anyopaque, out_stats: ?*SinkStats) callconv(.c) u16 {
    const self = nullCast(ctx) orelse return err.null_ptr;
    const out = out_stats orelse return err.null_ptr;
    out.* = self.stats;
    return err.ok;
}

const null_ops: ra8_audio_sink_ops = .{
    .configure = nullConfigure,
    .write_frames = nullWriteFrames,
    .drain = nullDrain,
    .pause = nullPause,
    .stop = nullStop,
    .get_caps = nullGetCaps,
    .get_stats = nullGetStats,
};

// --- tests ---

test "StreamSpec validation rejects out-of-range parameters" {
    var spec = StreamSpec{};
    try std.testing.expectEqual(err.ok, spec.validate());
    try std.testing.expectEqual(@as(u32, 4), spec.bytesPerFrame());

    spec.sample_rate_hz = 1000;
    try std.testing.expectEqual(err.invalid_arg, spec.validate());

    spec = .{ .channels = 0 };
    try std.testing.expectEqual(err.invalid_arg, spec.validate());

    spec = .{ .format = 99 };
    try std.testing.expectEqual(err.invalid_arg, spec.validate());

    spec = .{ .format = @backingInt(SampleFormat.pcm_s16le), .bit_depth = 24 };
    try std.testing.expectEqual(err.invalid_arg, spec.validate());
}

test "uninitialized AudioSink returns not_initialized cleanly" {
    var sink = AudioSink{};
    const spec = StreamSpec{};
    var written: u32 = 99;
    var caps: SinkCapabilities = .{};
    var stats: SinkStats = .{};

    try std.testing.expectEqual(err.not_initialized, sink.configure(&spec));
    try std.testing.expectEqual(err.not_initialized, sink.writeFrames(null, 4, &written));
    try std.testing.expectEqual(@as(u32, 0), written);
    try std.testing.expectEqual(err.not_initialized, sink.drain());
    try std.testing.expectEqual(err.not_initialized, sink.stop());
    try std.testing.expectEqual(err.not_initialized, sink.getCaps(&caps));
    try std.testing.expectEqual(err.not_initialized, sink.getStats(&stats));
}

test "NullSink tracks frames, bytes, and rate switches" {
    var null_sink = NullSink{};
    var sink = null_sink.asSink();
    const spec48 = StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 16, .format = 0 };
    const spec96 = StreamSpec{ .sample_rate_hz = 96_000, .channels = 2, .bit_depth = 16, .format = 0 };
    try std.testing.expectEqual(err.ok, sink.configure(&spec48));

    var samples = [_]i16{ 1, 2, 3, 4 };
    var written: u32 = 0;
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&samples), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expectEqual(err.ok, sink.configure(&spec96));

    var stats: SinkStats = .{};
    try std.testing.expectEqual(err.ok, sink.getStats(&stats));
    try std.testing.expectEqual(@as(u64, 2), stats.frames_written);
    try std.testing.expectEqual(@as(u64, 8), stats.bytes_written);
    try std.testing.expectEqual(@as(u32, 1), stats.rate_switches);
}

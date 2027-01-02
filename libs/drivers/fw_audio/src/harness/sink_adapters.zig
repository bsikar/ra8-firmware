//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic zero-heap `AudioSink` adapters (`RA8FW-1703`):
//! - `PcmCaptureSink`: raw PCM capture with CRC-32, FNV-1a, peak, and fault injection.
//! - `WavSink`: freestanding RIFF/WAVE binary serializer into caller-owned RAM.
//! - `EmulatorTapSink`: EK-RA8D2 SSIE0/I2S 32-bit word tap adapter for `ra8-emulator` EIL.

const std = @import("std");
const sink_mod = @import("sink.zig");

const err = sink_mod.err;
const AudioSink = sink_mod.AudioSink;
const ra8_audio_sink_ops = sink_mod.ra8_audio_sink_ops;
const SampleFormat = sink_mod.SampleFormat;
const StreamSpec = sink_mod.StreamSpec;
const SinkCapabilities = sink_mod.SinkCapabilities;
const SinkStats = sink_mod.SinkStats;

// Backend 1: Deterministic Zero-Heap PCM Capture Sink

/// Captures raw interleaved PCM into a caller-owned byte slice with streaming
/// CRC-32 / FNV-1a digests, peak amplitude tracking, and optional backpressure
/// / underrun fault injection for deterministic harness tests.
pub const PcmCaptureSink = struct {
    storage: []u8,
    write_pos: usize = 0,
    spec: StreamSpec = .{},
    configured: bool = false,
    paused: bool = false,
    drained: bool = false,
    stats: SinkStats = .{},
    crc_state: u32 = 0xFFFF_FFFF,
    fnv_hash: u64 = sink_mod.fnv1a64_offset_basis,
    peak_abs_i32: u32 = 0,
    /// Optional cap on frames accepted per `write_frames` call (0 = unlimited).
    max_frames_per_write: u32 = 0,
    /// If non-zero, increments `underrun_count` every Nth write call.
    inject_underrun_every: u32 = 0,

    pub fn init(storage: []u8) PcmCaptureSink {
        return .{ .storage = storage };
    }

    pub fn asSink(self: *PcmCaptureSink) AudioSink {
        return .{ .ops = &pcm_capture_ops, .ctx = @ptrCast(self) };
    }

    pub fn capturedBytes(self: *const PcmCaptureSink) []const u8 {
        return self.storage[0..self.write_pos];
    }

    pub fn crc32(self: *const PcmCaptureSink) u32 {
        return sink_mod.crc32Final(self.crc_state);
    }

    fn updatePeak(self: *PcmCaptureSink, bytes: []const u8) void {
        const fmt = SampleFormat.fromByte(self.spec.format) orelse return;
        switch (fmt) {
            .pcm_s16le => {
                var i: usize = 0;
                while (i + 2 <= bytes.len) : (i += 2) {
                    const s = std.mem.readInt(i16, bytes[i..][0..2], .little);
                    const mag: u32 = @intCast(@abs(s));
                    if (mag > self.peak_abs_i32) self.peak_abs_i32 = mag;
                }
            },
            .pcm_s32le => {
                var i: usize = 0;
                while (i + 4 <= bytes.len) : (i += 4) {
                    const s = std.mem.readInt(i32, bytes[i..][0..4], .little);
                    const mag: u32 = @abs(s);
                    if (mag > self.peak_abs_i32) self.peak_abs_i32 = mag;
                }
            },
            .pcm_s24le => {
                var i: usize = 0;
                while (i + 3 <= bytes.len) : (i += 3) {
                    const raw: u32 = @as(u32, bytes[i]) |
                        (@as(u32, bytes[i + 1]) << 8) |
                        (@as(u32, bytes[i + 2]) << 16);
                    const signed: i32 = @as(i32, @bitCast(raw << 8)) >> 8;
                    const mag: u32 = @abs(signed);
                    if (mag > self.peak_abs_i32) self.peak_abs_i32 = mag;
                }
            },
            .pcm_f32le => {},
        }
    }
};

fn pcmCast(ctx: ?*anyopaque) ?*PcmCaptureSink {
    const raw = ctx orelse return null;
    if (@intFromPtr(raw) % @alignOf(PcmCaptureSink) != 0) return null;
    return @ptrCast(@alignCast(raw));
}

fn pcmConfigure(ctx: ?*anyopaque, spec_ptr: ?*const StreamSpec) u16 {
    const self = pcmCast(ctx) orelse return err.null_ptr;
    const spec = spec_ptr orelse return err.null_ptr;
    const rc = spec.validate();
    if (rc != err.ok) return rc;
    if (self.configured and self.spec.sample_rate_hz != spec.sample_rate_hz) {
        self.stats.rate_switches += 1;
    }
    self.spec = spec.*;
    self.configured = true;
    self.paused = false;
    self.drained = false;
    return err.ok;
}

fn pcmWriteFrames(
    ctx: ?*anyopaque,
    data: ?*const anyopaque,
    frame_count: u32,
    out_written: ?*u32,
) u16 {
    const self = pcmCast(ctx) orelse return err.null_ptr;
    const written_ptr = out_written orelse return err.null_ptr;
    written_ptr.* = 0;
    if (!self.configured) return err.not_initialized;
    if (self.paused) return err.invalid_state;
    if (frame_count == 0) return err.ok;
    const src_ptr: [*]const u8 = @ptrCast(data orelse return err.null_ptr);

    self.stats.write_calls += 1;
    if (self.inject_underrun_every != 0 and
        (self.stats.write_calls % self.inject_underrun_every) == 0)
    {
        self.stats.underrun_count += 1;
    }

    const bpf = self.spec.bytesPerFrame();
    if (bpf == 0) return err.invalid_state;
    const capped = if (self.max_frames_per_write != 0)
        @min(frame_count, self.max_frames_per_write)
    else
        frame_count;
    const avail_bytes = self.storage.len - self.write_pos;
    const avail_frames: u32 = @intCast(@min(@as(usize, capped), avail_bytes / bpf));
    if (avail_frames == 0) {
        self.stats.overrun_count += 1;
        return err.buffer_full;
    }

    const copy_bytes: usize = @as(usize, avail_frames) * @as(usize, bpf);
    const slice = src_ptr[0..copy_bytes];
    @memcpy(self.storage[self.write_pos .. self.write_pos + copy_bytes], slice);
    self.write_pos += copy_bytes;
    self.crc_state = sink_mod.crc32Update(self.crc_state, slice);
    self.fnv_hash = sink_mod.fnv1a64Update(self.fnv_hash, slice);
    self.updatePeak(slice);
    self.stats.frames_written += avail_frames;
    self.stats.bytes_written += copy_bytes;
    self.drained = false;
    written_ptr.* = avail_frames;
    return err.ok;
}

fn pcmDrain(ctx: ?*anyopaque) u16 {
    const self = pcmCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;
    self.drained = true;
    return err.ok;
}

fn pcmPause(ctx: ?*anyopaque, paused: bool) u16 {
    const self = pcmCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;
    if (paused and !self.paused) self.stats.pause_count += 1;
    self.paused = paused;
    return err.ok;
}

fn pcmStop(ctx: ?*anyopaque) u16 {
    const self = pcmCast(ctx) orelse return err.null_ptr;
    self.configured = false;
    self.paused = false;
    self.drained = true;
    return err.ok;
}

fn pcmGetCaps(ctx: ?*anyopaque, out_caps: ?*SinkCapabilities) u16 {
    const self = pcmCast(ctx) orelse return err.null_ptr;
    const caps = out_caps orelse return err.null_ptr;
    caps.* = .{
        .min_sample_rate_hz = sink_mod.min_sample_rate_hz,
        .max_sample_rate_hz = sink_mod.max_sample_rate_hz,
        .max_channels = sink_mod.max_supported_channels,
        .supported_format_mask = sink_mod.all_formats_mask,
        .supports_drain = 1,
        .supports_pause = 1,
        .supports_rate_switch = 1,
        .fifo_frames = @intCast(@min(self.storage.len / 4, std.math.maxInt(u32))),
        .dma_burst_frames = 0,
    };
    return err.ok;
}

fn pcmGetStats(ctx: ?*anyopaque, out_stats: ?*SinkStats) u16 {
    const self = pcmCast(ctx) orelse return err.null_ptr;
    const out = out_stats orelse return err.null_ptr;
    out.* = self.stats;
    return err.ok;
}

const pcm_capture_ops: ra8_audio_sink_ops = .{
    .configure = pcmConfigure,
    .write_frames = pcmWriteFrames,
    .drain = pcmDrain,
    .pause = pcmPause,
    .stop = pcmStop,
    .get_caps = pcmGetCaps,
    .get_stats = pcmGetStats,
};

// Backend 2: Deterministic Freestanding RIFF/WAVE Sink

/// Standard canonical 44-byte RIFF/WAVE header length.
pub const wav_header_bytes: usize = 44;

/// Zero-heap RIFF/WAVE serializer writing directly into a caller-owned byte buffer.
/// Emits a conformant 44-byte RIFF/WAVE header (format code 1 for integer PCM,
/// 3 for IEEE-754 float32) followed by interleaved sample bytes, updating RIFF
/// and `data` chunk sizes on every `drain`, `stop`, or `finalizeHeader` call.
pub const WavSink = struct {
    storage: []u8,
    data_bytes_written: usize = 0,
    spec: StreamSpec = .{},
    configured: bool = false,
    paused: bool = false,
    stats: SinkStats = .{},
    crc_state: u32 = 0xFFFF_FFFF,

    pub fn init(storage: []u8) WavSink {
        return .{ .storage = storage };
    }

    pub fn asSink(self: *WavSink) AudioSink {
        return .{ .ops = &wav_ops, .ctx = @ptrCast(self) };
    }

    /// Write/update the 44-byte RIFF/WAVE header in-place.
    pub fn finalizeHeader(self: *WavSink) u16 {
        if (!self.configured) return err.not_initialized;
        if (self.storage.len < wav_header_bytes) return err.invalid_size;
        if (self.data_bytes_written > std.math.maxInt(u32) - 36) return err.invalid_size;

        const fmt = SampleFormat.fromByte(self.spec.format) orelse return err.invalid_arg;
        const audio_format: u16 = if (fmt == .pcm_f32le) 3 else 1;
        const block_align: u16 = @intCast(self.spec.bytesPerFrame());
        const byte_rate: u32 = self.spec.sample_rate_hz * @as(u32, block_align);
        const bits_per_sample: u16 = @as(u16, fmt.bytesPerSample()) * 8;
        const data_size_u32: u32 = @intCast(self.data_bytes_written);
        const riff_size_u32: u32 = 36 + data_size_u32;

        const hdr = self.storage[0..wav_header_bytes];
        @memcpy(hdr[0..4], "RIFF");
        std.mem.writeInt(u32, hdr[4..8], riff_size_u32, .little);
        @memcpy(hdr[8..12], "WAVE");
        @memcpy(hdr[12..16], "fmt ");
        std.mem.writeInt(u32, hdr[16..20], 16, .little);
        std.mem.writeInt(u16, hdr[20..22], audio_format, .little);
        std.mem.writeInt(u16, hdr[22..24], self.spec.channels, .little);
        std.mem.writeInt(u32, hdr[24..28], self.spec.sample_rate_hz, .little);
        std.mem.writeInt(u32, hdr[28..32], byte_rate, .little);
        std.mem.writeInt(u16, hdr[32..34], block_align, .little);
        std.mem.writeInt(u16, hdr[34..36], bits_per_sample, .little);
        @memcpy(hdr[36..40], "data");
        std.mem.writeInt(u32, hdr[40..44], data_size_u32, .little);
        return err.ok;
    }

    /// Complete serialized `.wav` image (header + payload).
    pub fn wavImage(self: *const WavSink) []const u8 {
        const total = @min(self.storage.len, wav_header_bytes + self.data_bytes_written);
        return self.storage[0..total];
    }

    /// Raw PCM payload portion (after the 44-byte RIFF/WAVE header).
    pub fn pcmPayload(self: *const WavSink) []const u8 {
        if (self.storage.len < wav_header_bytes) return &.{};
        const end = @min(self.storage.len, wav_header_bytes + self.data_bytes_written);
        return self.storage[wav_header_bytes..end];
    }

    pub fn payloadCrc32(self: *const WavSink) u32 {
        return sink_mod.crc32Final(self.crc_state);
    }
};

fn wavCast(ctx: ?*anyopaque) ?*WavSink {
    const raw = ctx orelse return null;
    if (@intFromPtr(raw) % @alignOf(WavSink) != 0) return null;
    return @ptrCast(@alignCast(raw));
}

fn wavConfigure(ctx: ?*anyopaque, spec_ptr: ?*const StreamSpec) u16 {
    const self = wavCast(ctx) orelse return err.null_ptr;
    const spec = spec_ptr orelse return err.null_ptr;
    const rc = spec.validate();
    if (rc != err.ok) return rc;
    if (self.storage.len < wav_header_bytes) return err.invalid_size;
    if (self.configured and self.data_bytes_written > 0 and
        (self.spec.sample_rate_hz != spec.sample_rate_hz or
            self.spec.channels != spec.channels or
            self.spec.format != spec.format))
    {
        return err.not_supported;
    }
    self.spec = spec.*;
    self.configured = true;
    self.paused = false;
    return self.finalizeHeader();
}

fn wavWriteFrames(
    ctx: ?*anyopaque,
    data: ?*const anyopaque,
    frame_count: u32,
    out_written: ?*u32,
) u16 {
    const self = wavCast(ctx) orelse return err.null_ptr;
    const written_ptr = out_written orelse return err.null_ptr;
    written_ptr.* = 0;
    if (!self.configured) return err.not_initialized;
    if (self.paused) return err.invalid_state;
    if (frame_count == 0) return err.ok;
    const src_ptr: [*]const u8 = @ptrCast(data orelse return err.null_ptr);

    self.stats.write_calls += 1;
    const bpf = self.spec.bytesPerFrame();
    if (bpf == 0) return err.invalid_state;
    const write_off = wav_header_bytes + self.data_bytes_written;
    if (write_off >= self.storage.len) {
        self.stats.overrun_count += 1;
        return err.buffer_full;
    }
    const avail_frames: u32 = @intCast(@min(@as(usize, frame_count), (self.storage.len - write_off) / bpf));
    if (avail_frames == 0) {
        self.stats.overrun_count += 1;
        return err.buffer_full;
    }
    const copy_bytes: usize = @as(usize, avail_frames) * @as(usize, bpf);
    const slice = src_ptr[0..copy_bytes];
    @memcpy(self.storage[write_off .. write_off + copy_bytes], slice);
    self.data_bytes_written += copy_bytes;
    self.crc_state = sink_mod.crc32Update(self.crc_state, slice);
    self.stats.frames_written += avail_frames;
    self.stats.bytes_written += copy_bytes;
    written_ptr.* = avail_frames;
    return err.ok;
}

fn wavDrain(ctx: ?*anyopaque) u16 {
    const self = wavCast(ctx) orelse return err.null_ptr;
    return self.finalizeHeader();
}

fn wavPause(ctx: ?*anyopaque, paused: bool) u16 {
    const self = wavCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;
    if (paused and !self.paused) self.stats.pause_count += 1;
    self.paused = paused;
    return err.ok;
}

fn wavStop(ctx: ?*anyopaque) u16 {
    const self = wavCast(ctx) orelse return err.null_ptr;
    if (self.configured) {
        const rc = self.finalizeHeader();
        if (rc != err.ok) return rc;
    }
    self.configured = false;
    self.paused = false;
    return err.ok;
}

fn wavGetCaps(ctx: ?*anyopaque, out_caps: ?*SinkCapabilities) u16 {
    const self = wavCast(ctx) orelse return err.null_ptr;
    const caps = out_caps orelse return err.null_ptr;
    const cap_bytes = if (self.storage.len > wav_header_bytes) self.storage.len - wav_header_bytes else 0;
    caps.* = .{
        .min_sample_rate_hz = sink_mod.min_sample_rate_hz,
        .max_sample_rate_hz = sink_mod.max_sample_rate_hz,
        .max_channels = sink_mod.max_supported_channels,
        .supported_format_mask = sink_mod.all_formats_mask,
        .supports_drain = 1,
        .supports_pause = 1,
        .supports_rate_switch = 0,
        .fifo_frames = @intCast(@min(cap_bytes / 4, std.math.maxInt(u32))),
        .dma_burst_frames = 0,
    };
    return err.ok;
}

fn wavGetStats(ctx: ?*anyopaque, out_stats: ?*SinkStats) u16 {
    const self = wavCast(ctx) orelse return err.null_ptr;
    const out = out_stats orelse return err.null_ptr;
    out.* = self.stats;
    return err.ok;
}

const wav_ops: ra8_audio_sink_ops = .{
    .configure = wavConfigure,
    .write_frames = wavWriteFrames,
    .drain = wavDrain,
    .pause = wavPause,
    .stop = wavStop,
    .get_caps = wavGetCaps,
    .get_stats = wavGetStats,
};

// Backend 3: Emulator SSIE/I2S Tap Adapter (`ra8-emulator` EIL Tap)

/// EK-RA8D2 SSIE0 TX FIFO hardware depth in 32-bit words (`libs/hal/ra8_hal/src/internal/ssie_stream.zig`).
pub const ssie_tx_fifo_words: u32 = 32;

/// Magic header (`"RTAP"`) for deterministic emulator audio tap packets.
pub const emulator_tap_magic: u32 = 0x5041_5452;

/// Metadata packet emitted per SSIE/I2S tap burst to an emulator listener.
pub const EmulatorTapHeader = extern struct {
    magic: u32 = emulator_tap_magic,
    seq: u32 = 0,
    sample_rate_hz: u32 = 48_000,
    channels: u8 = 2,
    format: u8 = @backingInt(SampleFormat.pcm_s16le),
    ssie_channel: u8 = 0,
    reserved: u8 = 0,
    word_count: u32 = 0,
    payload_crc32: u32 = 0,
};

/// Optional listener invoked on each packed 32-bit SSIE word burst.
pub const EmulatorTapCallback = *const fn (?*anyopaque, *const EmulatorTapHeader, []const u32) void;

/// Deterministic emulator tap adapter modeling the EK-RA8D2 SSIE0 TX FIFO
/// (`SSIFTDR`, 32-word hardware FIFO) and packing PCM frames into 32-bit I2S
/// words (matching `ra8_board_ek_ra8d2/src/internal/audio.zig` packing for
/// stereo s16le = 1 word per stereo frame, and s32le = 1 word per channel).
pub const EmulatorTapSink = struct {
    word_ring: []u32,
    words_captured: usize = 0,
    ssie_channel: u8 = 0,
    spec: StreamSpec = .{},
    configured: bool = false,
    paused: bool = false,
    packet_seq: u32 = 0,
    fifo_high_water_words: u32 = 0,
    total_words_emitted: u64 = 0,
    crc_state: u32 = 0xFFFF_FFFF,
    stats: SinkStats = .{},
    tap_cb: ?EmulatorTapCallback = null,
    tap_ctx: ?*anyopaque = null,

    pub fn init(word_ring: []u32, ssie_channel: u8) EmulatorTapSink {
        return .{
            .word_ring = word_ring,
            .ssie_channel = ssie_channel,
        };
    }

    pub fn setCallback(self: *EmulatorTapSink, cb: ?EmulatorTapCallback, ctx: ?*anyopaque) void {
        self.tap_cb = cb;
        self.tap_ctx = ctx;
    }

    pub fn asSink(self: *EmulatorTapSink) AudioSink {
        return .{ .ops = &emu_tap_ops, .ctx = @ptrCast(self) };
    }

    pub fn capturedWords(self: *const EmulatorTapSink) []const u32 {
        return self.word_ring[0..self.words_captured];
    }

    pub fn streamCrc32(self: *const EmulatorTapSink) u32 {
        return sink_mod.crc32Final(self.crc_state);
    }
};

fn emuCast(ctx: ?*anyopaque) ?*EmulatorTapSink {
    const raw = ctx orelse return null;
    if (@intFromPtr(raw) % @alignOf(EmulatorTapSink) != 0) return null;
    return @ptrCast(@alignCast(raw));
}

fn emuConfigure(ctx: ?*anyopaque, spec_ptr: ?*const StreamSpec) u16 {
    const self = emuCast(ctx) orelse return err.null_ptr;
    const spec = spec_ptr orelse return err.null_ptr;
    const rc = spec.validate();
    if (rc != err.ok) return rc;
    const fmt = SampleFormat.fromByte(spec.format) orelse return err.invalid_arg;
    if (spec.channels > sink_mod.max_supported_channels) return err.not_supported;
    if (fmt != .pcm_s16le and fmt != .pcm_s24le and fmt != .pcm_s32le) return err.not_supported;
    if (self.configured and self.spec.sample_rate_hz != spec.sample_rate_hz) {
        self.stats.rate_switches += 1;
    }
    self.spec = spec.*;
    self.configured = true;
    self.paused = false;
    return err.ok;
}

fn emuWordsPerFrame(spec: *const StreamSpec) u32 {
    const fmt = SampleFormat.fromByte(spec.format) orelse return 0;
    return switch (fmt) {
        .pcm_s16le => (@as(u32, spec.channels) + 1) / 2,
        .pcm_s24le, .pcm_s32le => spec.channels,
        else => 0,
    };
}

fn emuWriteFrames(
    ctx: ?*anyopaque,
    data: ?*const anyopaque,
    frame_count: u32,
    out_written: ?*u32,
) u16 {
    const self = emuCast(ctx) orelse return err.null_ptr;
    const written_ptr = out_written orelse return err.null_ptr;
    written_ptr.* = 0;
    if (!self.configured) return err.not_initialized;
    if (self.paused) return err.invalid_state;
    if (frame_count == 0) return err.ok;
    const src: [*]const u8 = @ptrCast(data orelse return err.null_ptr);

    self.stats.write_calls += 1;
    const fmt = SampleFormat.fromByte(self.spec.format) orelse return err.invalid_state;
    const wpf = emuWordsPerFrame(&self.spec);
    const bpf = self.spec.bytesPerFrame();
    if (wpf == 0 or bpf == 0) return err.invalid_state;
    const avail_words = self.word_ring.len - self.words_captured;
    const avail_frames: u32 = @intCast(@min(@as(usize, frame_count), avail_words / wpf));
    if (avail_frames == 0) {
        self.stats.overrun_count += 1;
        return err.buffer_full;
    }

    const start_word = self.words_captured;
    var burst_crc: u32 = 0xFFFF_FFFF;
    var f: u32 = 0;
    while (f < avail_frames) : (f += 1) {
        const off: usize = @as(usize, f) * @as(usize, bpf);
        switch (fmt) {
            .pcm_s16le => {
                var ch: u8 = 0;
                while (ch < self.spec.channels) : (ch += 2) {
                    const lo_off = off + @as(usize, ch) * 2;
                    const lo: u16 = std.mem.readInt(u16, src[lo_off..][0..2], .little);
                    const hi: u16 = if (ch + 1 < self.spec.channels)
                        std.mem.readInt(u16, src[lo_off + 2 ..][0..2], .little)
                    else
                        0;
                    const word: u32 = @as(u32, lo) | (@as(u32, hi) << 16);
                    self.word_ring[self.words_captured] = word;
                    self.words_captured += 1;
                    var wb: [4]u8 = undefined;
                    std.mem.writeInt(u32, &wb, word, .little);
                    burst_crc = sink_mod.crc32Update(burst_crc, &wb);
                    self.crc_state = sink_mod.crc32Update(self.crc_state, &wb);
                }
            },
            .pcm_s24le => {
                var ch: u8 = 0;
                while (ch < self.spec.channels) : (ch += 1) {
                    const ch_off = off + @as(usize, ch) * 3;
                    const raw24: u32 = @as(u32, src[ch_off]) |
                        (@as(u32, src[ch_off + 1]) << 8) |
                        (@as(u32, src[ch_off + 2]) << 16);
                    const signed: i32 = @as(i32, @bitCast(raw24 << 8)) >> 8;
                    const word: u32 = @bitCast(signed);
                    self.word_ring[self.words_captured] = word;
                    self.words_captured += 1;
                    var wb: [4]u8 = undefined;
                    std.mem.writeInt(u32, &wb, word, .little);
                    burst_crc = sink_mod.crc32Update(burst_crc, &wb);
                    self.crc_state = sink_mod.crc32Update(self.crc_state, &wb);
                }
            },
            .pcm_s32le => {
                var ch: u8 = 0;
                while (ch < self.spec.channels) : (ch += 1) {
                    const ch_off = off + @as(usize, ch) * 4;
                    const word: u32 = std.mem.readInt(u32, src[ch_off..][0..4], .little);
                    self.word_ring[self.words_captured] = word;
                    self.words_captured += 1;
                    var wb: [4]u8 = undefined;
                    std.mem.writeInt(u32, &wb, word, .little);
                    burst_crc = sink_mod.crc32Update(burst_crc, &wb);
                    self.crc_state = sink_mod.crc32Update(self.crc_state, &wb);
                }
            },
            else => return err.not_supported,
        }
    }

    const words_added = self.words_captured - start_word;
    const fifo_level: u32 = @intCast(@min(words_added, ssie_tx_fifo_words));
    if (fifo_level > self.fifo_high_water_words) {
        self.fifo_high_water_words = fifo_level;
    }

    self.total_words_emitted += words_added;
    self.stats.frames_written += avail_frames;
    self.stats.bytes_written += @as(u64, avail_frames) * @as(u64, bpf);
    self.packet_seq += 1;

    if (self.tap_cb) |cb| {
        const hdr = EmulatorTapHeader{
            .seq = self.packet_seq,
            .sample_rate_hz = self.spec.sample_rate_hz,
            .channels = self.spec.channels,
            .format = self.spec.format,
            .ssie_channel = self.ssie_channel,
            .word_count = @intCast(words_added),
            .payload_crc32 = sink_mod.crc32Final(burst_crc),
        };
        cb(self.tap_ctx, &hdr, self.word_ring[start_word..self.words_captured]);
    }

    written_ptr.* = avail_frames;
    return err.ok;
}

fn emuDrain(ctx: ?*anyopaque) u16 {
    const self = emuCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;
    return err.ok;
}

fn emuPause(ctx: ?*anyopaque, paused: bool) u16 {
    const self = emuCast(ctx) orelse return err.null_ptr;
    if (!self.configured) return err.not_initialized;
    if (paused and !self.paused) self.stats.pause_count += 1;
    self.paused = paused;
    return err.ok;
}

fn emuStop(ctx: ?*anyopaque) u16 {
    const self = emuCast(ctx) orelse return err.null_ptr;
    self.configured = false;
    self.paused = false;
    return err.ok;
}

fn emuGetCaps(ctx: ?*anyopaque, out_caps: ?*SinkCapabilities) u16 {
    _ = emuCast(ctx) orelse return err.null_ptr;
    const caps = out_caps orelse return err.null_ptr;
    caps.* = .{
        .min_sample_rate_hz = sink_mod.min_sample_rate_hz,
        .max_sample_rate_hz = sink_mod.max_sample_rate_hz,
        .max_channels = sink_mod.max_supported_channels,
        .supported_format_mask = SampleFormat.pcm_s16le.bitMask() |
            SampleFormat.pcm_s24le.bitMask() |
            SampleFormat.pcm_s32le.bitMask(),
        .supports_drain = 1,
        .supports_pause = 1,
        .supports_rate_switch = 1,
        .fifo_frames = ssie_tx_fifo_words,
        .dma_burst_frames = 16,
    };
    return err.ok;
}

fn emuGetStats(ctx: ?*anyopaque, out_stats: ?*SinkStats) u16 {
    const self = emuCast(ctx) orelse return err.null_ptr;
    const out = out_stats orelse return err.null_ptr;
    out.* = self.stats;
    return err.ok;
}

const emu_tap_ops: ra8_audio_sink_ops = .{
    .configure = emuConfigure,
    .write_frames = emuWriteFrames,
    .drain = emuDrain,
    .pause = emuPause,
    .stop = emuStop,
    .get_caps = emuGetCaps,
    .get_stats = emuGetStats,
};

test "PcmCaptureSink deterministic digest and partial write pacing" {
    var buf: [64]u8 = undefined;
    var pcm = PcmCaptureSink.init(&buf);
    pcm.max_frames_per_write = 2;
    var sink = pcm.asSink();

    const spec = StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 16, .format = 0 };
    try std.testing.expectEqual(err.ok, sink.configure(&spec));

    var samples = [_]i16{ 1000, -1000, 2000, -2500, 3000, -3000, 4000, -4000 };
    const raw = std.mem.sliceAsBytes(&samples);
    try std.testing.expectEqual(err.ok, sink.writeAllFrames(raw, &spec, 4, 4));
    try std.testing.expectEqual(err.ok, sink.drain());

    try std.testing.expectEqual(@as(usize, 16), pcm.capturedBytes().len);
    try std.testing.expectEqual(@as(u32, 4000), pcm.peak_abs_i32);
    try std.testing.expectEqual(@as(u64, 2), pcm.stats.write_calls);
    try std.testing.expectEqual(@as(u64, 4), pcm.stats.frames_written);

    const expected_crc = sink_mod.crc32Final(sink_mod.crc32Update(0xFFFF_FFFF, raw));
    try std.testing.expectEqual(expected_crc, pcm.crc32());
}

test "WavSink emits valid canonical RIFF/WAVE header" {
    var buf: [128]u8 = undefined;
    var wav = WavSink.init(&buf);
    var sink = wav.asSink();

    const spec = StreamSpec{ .sample_rate_hz = 44_100, .channels = 2, .bit_depth = 16, .format = 0 };
    try std.testing.expectEqual(err.ok, sink.configure(&spec));

    var samples = [_]i16{ 0x1234, -0x1234, 0x2000, -0x2000 };
    var written: u32 = 0;
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&samples), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expectEqual(err.ok, sink.drain());

    const img = wav.wavImage();
    try std.testing.expectEqual(@as(usize, 44 + 8), img.len);
    try std.testing.expectEqualStrings("RIFF", img[0..4]);
    try std.testing.expectEqual(@as(u32, 36 + 8), std.mem.readInt(u32, img[4..8], .little));
    try std.testing.expectEqualStrings("WAVE", img[8..12]);
    try std.testing.expectEqualStrings("fmt ", img[12..16]);
    try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, img[20..22], .little));
    try std.testing.expectEqual(@as(u32, 44_100), std.mem.readInt(u32, img[24..28], .little));
    try std.testing.expectEqualStrings("data", img[36..40]);
    try std.testing.expectEqual(@as(u32, 8), std.mem.readInt(u32, img[40..44], .little));
}

test "EmulatorTapSink packs stereo s16le into 32-bit SSIE words" {
    var ring: [16]u32 = undefined;
    var tap = EmulatorTapSink.init(&ring, 0);
    var sink = tap.asSink();

    const spec = StreamSpec{ .sample_rate_hz = 48_000, .channels = 2, .bit_depth = 16, .format = 0 };
    try std.testing.expectEqual(err.ok, sink.configure(&spec));

    var samples = [_]i16{ 0x0001, 0x0002, -1, 0x7FFF };
    var written: u32 = 0;
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&samples), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expectEqual(@as(usize, 2), tap.capturedWords().len);
    try std.testing.expectEqual(@as(u32, 0x0002_0001), tap.capturedWords()[0]);
    try std.testing.expectEqual(@as(u32, 0x7FFF_FFFF), tap.capturedWords()[1]);
}

test "EmulatorTapSink supports pcm_s24le and bounded multi-channel TDM" {
    var ring: [32]u32 = undefined;
    var tap = EmulatorTapSink.init(&ring, 0);
    var sink = tap.asSink();

    // 24-bit packed stereo PCM (signed positive and negative values).
    const spec24 = StreamSpec{
        .sample_rate_hz = 192_000,
        .channels = 2,
        .bit_depth = 24,
        .format = @backingInt(SampleFormat.pcm_s24le),
    };
    try std.testing.expectEqual(err.ok, sink.configure(&spec24));

    const pcm24 = [_]u8{
        0x56, 0x34, 0x12, // +0x123456
        0x00, 0x00, 0x80, // -0x800000 (sign-extended to 0xFF80_0000)
        0xFF, 0xFF, 0x7F, // +0x7FFFFF
        0xFF, 0xFF, 0xFF, // -1 (sign-extended to 0xFFFF_FFFF)
    };
    var written: u32 = 0;
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&pcm24), 2, &written));
    try std.testing.expectEqual(@as(u32, 2), written);
    try std.testing.expectEqual(@as(usize, 4), tap.capturedWords().len);
    try std.testing.expectEqual(@as(u32, 0x0012_3456), tap.capturedWords()[0]);
    try std.testing.expectEqual(@as(u32, 0xFF80_0000), tap.capturedWords()[1]);
    try std.testing.expectEqual(@as(u32, 0x007F_FFFF), tap.capturedWords()[2]);
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), tap.capturedWords()[3]);

    // 4-channel TDM 16-bit packs 2 words per frame cleanly.
    const spec_tdm4 = StreamSpec{
        .sample_rate_hz = 48_000,
        .channels = 4,
        .bit_depth = 16,
        .format = @backingInt(SampleFormat.pcm_s16le),
    };
    try std.testing.expectEqual(err.ok, sink.configure(&spec_tdm4));
    var tdm_samples = [_]i16{ 0x0001, 0x0002, 0x0003, 0x0004 };
    try std.testing.expectEqual(err.ok, sink.writeFrames(@ptrCast(&tdm_samples), 1, &written));
    try std.testing.expectEqual(@as(u32, 1), written);
    try std.testing.expectEqual(@as(usize, 6), tap.capturedWords().len);
    try std.testing.expectEqual(@as(u32, 0x0002_0001), tap.capturedWords()[4]);
    try std.testing.expectEqual(@as(u32, 0x0004_0003), tap.capturedWords()[5]);
}

test "PcmCaptureSink and WavSink handle pcm_s24le multi-channel streams" {
    var cap_buf: [64]u8 = undefined;
    var cap = PcmCaptureSink.init(&cap_buf);
    var cap_sink = cap.asSink();

    var wav_buf: [128]u8 = undefined;
    var wav = WavSink.init(&wav_buf);
    var wav_sink = wav.asSink();

    const spec = StreamSpec{
        .sample_rate_hz = 96_000,
        .channels = 4,
        .bit_depth = 24,
        .format = @backingInt(SampleFormat.pcm_s24le),
    };
    try std.testing.expectEqual(err.ok, cap_sink.configure(&spec));
    try std.testing.expectEqual(err.ok, wav_sink.configure(&spec));

    // 1 frame of 4-channel 24-bit PCM = 12 bytes.
    const frame24 = [_]u8{
        0x00, 0x00, 0x40, // +0x400000
        0x00, 0x00, 0xC0, // -0x400000
        0x01, 0x02, 0x03,
        0xFF, 0xFF, 0x7F, // +0x7FFFFF (peak)
    };
    var written: u32 = 0;
    try std.testing.expectEqual(err.ok, cap_sink.writeFrames(@ptrCast(&frame24), 1, &written));
    try std.testing.expectEqual(@as(u32, 1), written);
    try std.testing.expectEqual(@as(u32, 0x007F_FFFF), cap.peak_abs_i32);

    try std.testing.expectEqual(err.ok, wav_sink.writeFrames(@ptrCast(&frame24), 1, &written));
    try std.testing.expectEqual(@as(u32, 1), written);
    try std.testing.expectEqual(err.ok, wav_sink.drain());
    const img = wav.wavImage();
    try std.testing.expectEqual(@as(usize, 44 + 12), img.len);
    try std.testing.expectEqual(@as(u16, 4), std.mem.readInt(u16, img[22..24], .little));
    try std.testing.expectEqual(@as(u16, 12), std.mem.readInt(u16, img[32..34], .little));
    try std.testing.expectEqual(@as(u16, 24), std.mem.readInt(u16, img[34..36], .little));
}

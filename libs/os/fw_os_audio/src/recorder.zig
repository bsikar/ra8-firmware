//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap `TLV320ADC5120` audio capture ring buffer, real-time peak/RMS/clip
//! metering, and streaming RIFF/WAVE writer with safe header patching on stop.

const std = @import("std");

pub const RecorderError = error{
    AlreadyRecording,
    NotRecording,
    InvalidConfig,
    WriteFailed,
};

/// Zero-heap random-access byte writer (backed by SD/VFS file or RAM buffer).
pub const ByteWriter = struct {
    ptr: *anyopaque,
    writeAt: *const fn (ctx: *anyopaque, offset: u64, data: []const u8) usize,

    pub fn writeAll(self: ByteWriter, offset: u64, data: []const u8) RecorderError!void {
        const n = self.writeAt(self.ptr, offset, data);
        if (n < data.len) return error.WriteFailed;
    }
};

/// In-memory `ByteWriter` over a caller-owned slice for host tests & RAM capture.
pub const SliceByteWriter = struct {
    buf: []u8,
    high_water: usize = 0,

    pub fn init(buf: []u8) SliceByteWriter {
        return .{ .buf = buf };
    }

    pub fn written(self: *const SliceByteWriter) []const u8 {
        return self.buf[0..self.high_water];
    }

    pub fn writer(self: *SliceByteWriter) ByteWriter {
        return .{
            .ptr = @ptrCast(self),
            .writeAt = writeAtImpl,
        };
    }

    fn writeAtImpl(ctx: *anyopaque, offset: u64, data: []const u8) usize {
        const self: *SliceByteWriter = @ptrCast(@alignCast(ctx));
        if (offset >= self.buf.len) return 0;
        const off: usize = @intCast(offset);
        const n = @min(self.buf.len - off, data.len);
        @memcpy(self.buf[off..][0..n], data[0..n]);
        if (off + n > self.high_water) self.high_water = off + n;
        return n;
    }
};

/// Recording format configuration for `AudioRecorder`.
pub const RecordConfig = struct {
    sample_rate_hz: u32 = 48_000,
    channels: u8 = 2,
    /// `16` or `24` bits per sample (signed little-endian PCM).
    bit_depth: u8 = 24,

    pub fn validate(self: RecordConfig) RecorderError!void {
        if (self.sample_rate_hz < 8_000 or self.sample_rate_hz > 192_000) return error.InvalidConfig;
        if (self.channels != 1 and self.channels != 2) return error.InvalidConfig;
        if (self.bit_depth != 16 and self.bit_depth != 24) return error.InvalidConfig;
    }

    pub fn blockAlign(self: RecordConfig) u16 {
        return @as(u16, self.channels) * (@as(u16, self.bit_depth) / 8);
    }
};

/// Lock-free single-producer (`TLV320ADC5120` DMA/ISR) / single-consumer (`cpu1`
/// flush) ring buffer for 24-bit sign-extended stereo ADC frames.
pub fn CaptureRing(comptime capacity_frames: usize) type {
    comptime {
        std.debug.assert(capacity_frames >= 64);
    }
    return struct {
        const Self = @This();
        pub const capacity = capacity_frames;

        buf: [capacity_frames][2]i32 = @splat(.{ 0, 0 }),
        head: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        tail: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
        dropped_frames: u64 = 0,

        pub fn reset(self: *Self) void {
            self.head.store(0, .release);
            self.tail.store(0, .release);
            self.dropped_frames = 0;
        }

        pub fn len(self: *const Self) usize {
            const h = self.head.load(.acquire);
            const t = self.tail.load(.acquire);
            return @intCast(h -% t);
        }

        pub fn freeSpace(self: *const Self) usize {
            return capacity_frames - self.len();
        }

        /// Pushes stereo 24-bit signed frames (`[-8388608, 8388607]`) from ADC DMA.
        /// Frames that do not fit are counted in `dropped_frames`.
        pub fn pushFrames(self: *Self, frames: []const [2]i32) usize {
            const t = self.tail.load(.acquire);
            var h = self.head.load(.monotonic);
            const avail = capacity_frames - @as(usize, @intCast(h -% t));
            const to_write = @min(avail, frames.len);

            for (0..to_write) |i| {
                self.buf[@as(usize, h) % capacity_frames] = frames[i];
                h +%= 1;
            }
            self.head.store(h, .release);

            if (frames.len > to_write) {
                self.dropped_frames += (frames.len - to_write);
            }
            return to_write;
        }

        /// Pops up to `dst.len` stereo frames for WAV encoding.
        pub fn popFrames(self: *Self, dst: [][2]i32) usize {
            const h = self.head.load(.acquire);
            var t = self.tail.load(.monotonic);
            const avail: usize = @intCast(h -% t);
            const to_read = @min(avail, dst.len);

            for (0..to_read) |i| {
                dst[i] = self.buf[@as(usize, t) % capacity_frames];
                t +%= 1;
            }
            self.tail.store(t, .release);
            return to_read;
        }
    };
}

/// Real-time peak, RMS, and clip telemetry for the active recording.
pub const MeterSnapshot = struct {
    peak_left: f64 = 0.0,
    peak_right: f64 = 0.0,
    rms_left: f64 = 0.0,
    rms_right: f64 = 0.0,
    peak_dbfs_x10: i16 = -960,
    rms_dbfs_x10: i16 = -960,
    clip_count: u32 = 0,
    clipped_latched: bool = false,
    frames_recorded: u64 = 0,
    dropped_frames: u64 = 0,
};

/// Zero-heap `TLV320ADC5120` audio recorder with streaming RIFF/WAVE output.
pub const AudioRecorder = struct {
    pub const wav_header_bytes: usize = 44;
    pub const Ring = CaptureRing(1024);
    const full_scale_24: f64 = 8_388_607.0;
    const clip_threshold_24: i32 = 8_380_000;

    ring: Ring = .{},
    cfg: RecordConfig = .{},
    writer: ?ByteWriter = null,
    recording: bool = false,

    data_bytes_written: u32 = 0,
    frames_recorded: u64 = 0,

    // Metering accumulators (updated during flush).
    peak_l: f64 = 0.0,
    peak_r: f64 = 0.0,
    sum_sq_l: f64 = 0.0,
    sum_sq_r: f64 = 0.0,
    meter_frames: u64 = 0,
    clip_count: u32 = 0,
    clipped_latched: bool = false,

    pub fn isRecording(self: *const AudioRecorder) bool {
        return self.recording;
    }

    /// Starts recording by writing a 44-byte RIFF/WAVE header placeholder at offset 0.
    pub fn start(self: *AudioRecorder, writer: ByteWriter, cfg: RecordConfig) RecorderError!void {
        if (self.recording) return error.AlreadyRecording;
        try cfg.validate();

        self.ring.reset();
        self.cfg = cfg;
        self.writer = writer;
        self.data_bytes_written = 0;
        self.frames_recorded = 0;
        self.resetMeters();

        var hdr: [wav_header_bytes]u8 = undefined;
        encodeWavHeader(&hdr, cfg, 0);
        try writer.writeAll(0, &hdr);
        self.recording = true;
    }

    /// Pushes stereo 24-bit signed frames (`[-8388608, 8388607]`) captured from
    /// `TLV320ADC5120` into the capture ring buffer.
    pub fn pushAdcFrames(self: *AudioRecorder, frames: []const [2]i32) usize {
        if (!self.recording) return 0;
        return self.ring.pushFrames(frames);
    }

    /// Drains buffered ADC frames, updates peak/RMS/clip meters, and streams
    /// packed 16-bit or 24-bit LE PCM bytes into the RIFF/WAVE writer.
    pub fn flush(self: *AudioRecorder) RecorderError!usize {
        if (!self.recording) return 0;
        const w = self.writer orelse return error.NotRecording;

        var frame_chunk: [64][2]i32 = undefined;
        var byte_chunk: [64 * 6]u8 = undefined;
        var total_flushed: usize = 0;

        while (true) {
            const n = self.ring.popFrames(&frame_chunk);
            if (n == 0) break;

            var out_pos: usize = 0;
            for (0..n) |i| {
                const l = std.math.clamp(frame_chunk[i][0], -8_388_608, 8_388_607);
                const r = std.math.clamp(frame_chunk[i][1], -8_388_608, 8_388_607);
                self.updateMeters(l, r);

                if (self.cfg.bit_depth == 16) {
                    const l16: i16 = @intCast(l >> 8);
                    std.mem.writeInt(i16, byte_chunk[out_pos..][0..2], l16, .little);
                    out_pos += 2;
                    if (self.cfg.channels == 2) {
                        const r16: i16 = @intCast(r >> 8);
                        std.mem.writeInt(i16, byte_chunk[out_pos..][0..2], r16, .little);
                        out_pos += 2;
                    }
                } else {
                    packS24Le(l, byte_chunk[out_pos..][0..3]);
                    out_pos += 3;
                    if (self.cfg.channels == 2) {
                        packS24Le(r, byte_chunk[out_pos..][0..3]);
                        out_pos += 3;
                    }
                }
            }

            const file_off: u64 = wav_header_bytes + @as(u64, self.data_bytes_written);
            try w.writeAll(file_off, byte_chunk[0..out_pos]);
            self.data_bytes_written +|= @intCast(out_pos);
            self.frames_recorded += n;
            total_flushed += n;
        }

        return total_flushed;
    }

    /// Flushes remaining buffered frames and safely patches the 44-byte RIFF/WAVE
    /// header at offset 0 with exact final chunk and data byte sizes.
    pub fn stop(self: *AudioRecorder) RecorderError!u32 {
        if (!self.recording) return error.NotRecording;
        _ = try self.flush();

        const w = self.writer orelse return error.NotRecording;
        var hdr: [wav_header_bytes]u8 = undefined;
        encodeWavHeader(&hdr, self.cfg, self.data_bytes_written);
        try w.writeAll(0, &hdr);

        self.recording = false;
        self.writer = null;
        return @as(u32, wav_header_bytes) +| self.data_bytes_written;
    }

    pub fn resetMeters(self: *AudioRecorder) void {
        self.peak_l = 0.0;
        self.peak_r = 0.0;
        self.sum_sq_l = 0.0;
        self.sum_sq_r = 0.0;
        self.meter_frames = 0;
        self.clip_count = 0;
        self.clipped_latched = false;
    }

    pub fn meterSnapshot(self: *const AudioRecorder) MeterSnapshot {
        const rms_l = if (self.meter_frames > 0)
            @sqrt(self.sum_sq_l / @as(f64, @floatFromInt(self.meter_frames)))
        else
            0.0;
        const rms_r = if (self.meter_frames > 0)
            @sqrt(self.sum_sq_r / @as(f64, @floatFromInt(self.meter_frames)))
        else
            0.0;
        const peak_max = @max(self.peak_l, self.peak_r);
        const rms_max = @max(rms_l, rms_r);

        return .{
            .peak_left = self.peak_l,
            .peak_right = self.peak_r,
            .rms_left = rms_l,
            .rms_right = rms_r,
            .peak_dbfs_x10 = linearToDbfsX10(peak_max),
            .rms_dbfs_x10 = linearToDbfsX10(rms_max),
            .clip_count = self.clip_count,
            .clipped_latched = self.clipped_latched,
            .frames_recorded = self.frames_recorded,
            .dropped_frames = self.ring.dropped_frames,
        };
    }

    fn updateMeters(self: *AudioRecorder, l: i32, r: i32) void {
        const al: u32 = @abs(l);
        const ar: u32 = @abs(r);
        if (al >= @as(u32, clip_threshold_24) or (self.cfg.channels == 2 and ar >= @as(u32, clip_threshold_24))) {
            self.clip_count +|= 1;
            self.clipped_latched = true;
        }
        const fl = @as(f64, @floatFromInt(al)) / full_scale_24;
        const fr = if (self.cfg.channels == 2) @as(f64, @floatFromInt(ar)) / full_scale_24 else fl;
        if (fl > self.peak_l) self.peak_l = fl;
        if (fr > self.peak_r) self.peak_r = fr;
        self.sum_sq_l += fl * fl;
        self.sum_sq_r += fr * fr;
        self.meter_frames += 1;
    }
};

fn encodeWavHeader(out: *[AudioRecorder.wav_header_bytes]u8, cfg: RecordConfig, data_bytes: u32) void {
    const block_align = cfg.blockAlign();
    const byte_rate = cfg.sample_rate_hz *| @as(u32, block_align);
    @memcpy(out[0..4], "RIFF");
    std.mem.writeInt(u32, out[4..8], 36 +| data_bytes, .little);
    @memcpy(out[8..12], "WAVE");
    @memcpy(out[12..16], "fmt ");
    std.mem.writeInt(u32, out[16..20], 16, .little);
    std.mem.writeInt(u16, out[20..22], 1, .little); // PCM
    std.mem.writeInt(u16, out[22..24], cfg.channels, .little);
    std.mem.writeInt(u32, out[24..28], cfg.sample_rate_hz, .little);
    std.mem.writeInt(u32, out[28..32], byte_rate, .little);
    std.mem.writeInt(u16, out[32..34], block_align, .little);
    std.mem.writeInt(u16, out[34..36], cfg.bit_depth, .little);
    @memcpy(out[36..40], "data");
    std.mem.writeInt(u32, out[40..44], data_bytes, .little);
}

fn packS24Le(sample_s24: i32, dst: *[3]u8) void {
    const bits: u32 = @bitCast(sample_s24);
    dst[0] = @truncate(bits);
    dst[1] = @truncate(bits >> 8);
    dst[2] = @truncate(bits >> 16);
}

fn linearToDbfsX10(lin: f64) i16 {
    if (!std.math.isFinite(lin) or lin <= 0.0000158) return -960;
    const db = 20.0 * std.math.log10(lin);
    if (!std.math.isFinite(db)) return -960;
    const x10 = std.math.clamp(db * 10.0, -960.0, 0.0);
    return @intFromFloat(x10);
}

test "recorder linearToDbfsX10 guards non-finite floats and updateMeters handles minInt(i32)" {
    try std.testing.expectEqual(@as(i16, -960), linearToDbfsX10(std.math.nan(f64)));
    try std.testing.expectEqual(@as(i16, -960), linearToDbfsX10(std.math.inf(f64)));
    try std.testing.expectEqual(@as(i16, -960), linearToDbfsX10(-std.math.inf(f64)));
    try std.testing.expectEqual(@as(i16, 0), linearToDbfsX10(1.0));
    var rec = AudioRecorder{};
    rec.updateMeters(std.math.minInt(i32), std.math.minInt(i32));
    try std.testing.expect(rec.clipped_latched);
}

const audio = @import("root.zig");
const dec = audio.decoder;
const rec_mod = @This();

test "AudioRecorder capture -> RIFF/WAVE header patch -> WavDecoder sample-exact round-trip" {
    var wav_storage: [4096]u8 = @splat(0);
    var sw = rec_mod.SliceByteWriter.init(&wav_storage);
    var recorder_inst: rec_mod.AudioRecorder = .{};

    try recorder_inst.start(sw.writer(), .{
        .sample_rate_hz = 48_000,
        .channels = 2,
        .bit_depth = 24,
    });

    // Push 128 stereo 24-bit ADC frames including one clipped peak sample
    var adc_frames: [128][2]i32 = undefined;
    for (&adc_frames, 0..) |*f, i| {
        const l: i32 = if (i == 64) 8_388_607 else @intCast(@as(i64, @intCast(i)) * 40_000 - 2_500_000);
        const r: i32 = -l;
        f.* = .{ l, r };
    }
    try std.testing.expectEqual(@as(usize, 128), recorder_inst.pushAdcFrames(&adc_frames));
    try std.testing.expectEqual(@as(usize, 128), try recorder_inst.flush());

    const meters = recorder_inst.meterSnapshot();
    try std.testing.expect(meters.clipped_latched);
    try std.testing.expectEqual(@as(u32, 1), meters.clip_count);
    try std.testing.expectEqual(@as(u64, 128), meters.frames_recorded);
    try std.testing.expect(meters.rms_left > 0.1);
    try std.testing.expect(meters.peak_dbfs_x10 >= -1);

    const total_bytes = try recorder_inst.stop();
    try std.testing.expectEqual(@as(u32, 44 + 128 * 6), total_bytes);
    try std.testing.expect(!recorder_inst.isRecording());

    // Read the written RIFF/WAVE file right back with WavDecoder and verify every sample!
    var sr = dec.SliceByteReader.init(sw.written());
    var wd = try dec.WavDecoder.open(sr.reader());
    try std.testing.expectEqual(@as(u32, 48_000), wd.info().sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 24), wd.info().bit_depth);
    try std.testing.expectEqual(@as(u8, 2), wd.info().channels);
    try std.testing.expectEqual(@as(u64, 128), wd.info().total_frames);

    var decoded: [128][2]f64 = undefined;
    const read_res = wd.readFrames(&decoded);
    try std.testing.expectEqual(@as(usize, 128), read_res.frames_read);
    try std.testing.expect(read_res.end_of_track);
    for (0..128) |i| {
        const exp_l = @as(f64, @floatFromInt(adc_frames[i][0])) / 8_388_608.0;
        const exp_r = @as(f64, @floatFromInt(adc_frames[i][1])) / 8_388_608.0;
        try std.testing.expectApproxEqAbs(exp_l, decoded[i][0], 1e-6);
        try std.testing.expectApproxEqAbs(exp_r, decoded[i][1], 1e-6);
    }

    // Verify CaptureRing overflow drop telemetry & 16-bit mono WAV recording
    var small_buf: [256]u8 = @splat(0);
    var sw16 = rec_mod.SliceByteWriter.init(&small_buf);
    try recorder_inst.start(sw16.writer(), .{ .sample_rate_hz = 44_100, .channels = 1, .bit_depth = 16 });
    var burst: [1200][2]i32 = @splat(.{ 1_000_000, 1_000_000 });
    const pushed = recorder_inst.pushAdcFrames(&burst);
    try std.testing.expectEqual(rec_mod.AudioRecorder.Ring.capacity, pushed);
    try std.testing.expectEqual(@as(u64, 1200 - rec_mod.AudioRecorder.Ring.capacity), recorder_inst.meterSnapshot().dropped_frames);
}

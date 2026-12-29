//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap streaming `AudioDecoder` trait, real WAV/PCM decoder (16/24/32-bit
//! integer + 32-bit IEEE float, sample-accurate seek), DSF/DFF DSD64..512
//! header parser & DoP v1.1 framer, and compressed-codec gapless adapters
//! feeding `DspAudioPipeline`.

const std = @import("std");
const protocol = @import("protocol.zig");
const queue_mod = @import("queue.zig");
const dsp_pipeline = @import("dsp_pipeline.zig");

pub const DecoderError = error{
    InvalidHeader,
    UnsupportedFormat,
    TruncatedStream,
    SeekOutOfRange,
    NotOpen,
};

/// Zero-heap random-access byte stream trait (backed by SD/VFS or RAM buffer).
pub const ByteReader = struct {
    ptr: *anyopaque,
    readAt: *const fn (ctx: *anyopaque, offset: u64, dst: []u8) usize,
    size: *const fn (ctx: *anyopaque) u64,

    pub fn readExact(self: ByteReader, offset: u64, dst: []u8) DecoderError!void {
        const n = self.readAt(self.ptr, offset, dst);
        if (n < dst.len) return error.TruncatedStream;
    }
};

/// Zero-heap in-memory `ByteReader` over a caller-owned byte slice.
pub const SliceByteReader = struct {
    data: []const u8,

    pub fn init(data: []const u8) SliceByteReader {
        return .{ .data = data };
    }

    pub fn reader(self: *SliceByteReader) ByteReader {
        return .{
            .ptr = @ptrCast(self),
            .readAt = readAtImpl,
            .size = sizeImpl,
        };
    }

    fn readAtImpl(ctx: *anyopaque, offset: u64, dst: []u8) usize {
        const self: *const SliceByteReader = @ptrCast(@alignCast(ctx));
        if (offset >= self.data.len) return 0;
        const off: usize = @intCast(offset);
        const avail = self.data.len - off;
        const n = @min(avail, dst.len);
        @memcpy(dst[0..n], self.data[off..][0..n]);
        return n;
    }

    fn sizeImpl(ctx: *anyopaque) u64 {
        const self: *const SliceByteReader = @ptrCast(@alignCast(ctx));
        return self.data.len;
    }
};

/// Stream format and gapless trim metadata reported by an open `AudioDecoder`.
pub const StreamInfo = struct {
    codec: protocol.AudioCodec = .unknown,
    sample_rate_hz: u32 = 44_100,
    bit_depth: u8 = 16,
    channels: u8 = 2,
    total_frames: u64 = 0,
    encoder_delay_samples: u16 = 0,
    encoder_padding_samples: u16 = 0,
    is_dsd: bool = false,
    dop_carrier_rate_hz: u32 = 0,

    pub fn durationMs(self: StreamInfo) u32 {
        if (self.sample_rate_hz == 0) return 0;
        const ms = (@as(u128, self.total_frames) * 1000) / @as(u128, self.sample_rate_hz);
        return @intCast(@min(ms, std.math.maxInt(u32)));
    }
};

/// Zero-heap streaming audio decoder vtable.
pub const AudioDecoder = struct {
    ptr: *anyopaque,
    info: *const fn (ctx: *const anyopaque) StreamInfo,
    readFrames: *const fn (ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead,
    seekFrame: *const fn (ctx: *anyopaque, frame_index: u64) bool,
    reset: *const fn (ctx: *anyopaque) void,
};

/// Bridges an `AudioDecoder` directly to `DspAudioPipeline`'s `PcmSource` vtable.
pub const DecoderPcmSource = struct {
    active: AudioDecoder,
    next: ?AudioDecoder = null,

    pub fn init(active: AudioDecoder) DecoderPcmSource {
        return .{ .active = active };
    }

    pub fn stageNext(self: *DecoderPcmSource, next_decoder: AudioDecoder) void {
        self.next = next_decoder;
    }

    pub fn pcmSource(self: *DecoderPcmSource) dsp_pipeline.PcmSource {
        return .{
            .ptr = @ptrCast(self),
            .openTrack = openTrackImpl,
            .prepareNext = prepareNextImpl,
            .commitNext = commitNextImpl,
            .readFrames = readFramesImpl,
            .seekMs = seekMsImpl,
        };
    }

    fn openTrackImpl(ctx: *anyopaque, _: *const queue_mod.QueueTrack, start_ms: u32) bool {
        const self: *DecoderPcmSource = @ptrCast(@alignCast(ctx));
        self.active.reset(self.active.ptr);
        if (start_ms > 0) {
            const st = self.active.info(self.active.ptr);
            const target = (@as(u64, start_ms) * @as(u64, st.sample_rate_hz)) / 1000;
            return self.active.seekFrame(self.active.ptr, target);
        }
        return true;
    }

    fn prepareNextImpl(ctx: *anyopaque, _: *const queue_mod.QueueTrack) bool {
        const self: *DecoderPcmSource = @ptrCast(@alignCast(ctx));
        return self.next != null;
    }

    fn commitNextImpl(ctx: *anyopaque, _: *const queue_mod.QueueTrack) bool {
        const self: *DecoderPcmSource = @ptrCast(@alignCast(ctx));
        const nxt = self.next orelse return false;
        self.active = nxt;
        self.next = null;
        return true;
    }

    fn readFramesImpl(ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
        const self: *DecoderPcmSource = @ptrCast(@alignCast(ctx));
        return self.active.readFrames(self.active.ptr, out);
    }

    fn seekMsImpl(ctx: *anyopaque, pos_ms: u32) bool {
        const self: *DecoderPcmSource = @ptrCast(@alignCast(ctx));
        const st = self.active.info(self.active.ptr);
        const target = (@as(u64, pos_ms) * @as(u64, st.sample_rate_hz)) / 1000;
        return self.active.seekFrame(self.active.ptr, target);
    }
};

/// WAV sample encoding format.
pub const WavSampleFormat = enum(u8) {
    pcm_i16 = 0,
    pcm_i24 = 1,
    pcm_i32 = 2,
    ieee_f32 = 3,
};

/// Zero-heap streaming RIFF/WAVE PCM decoder supporting 16/24/32-bit int and
/// 32-bit IEEE float (mono or stereo) with sample-accurate seeking.
pub const WavDecoder = struct {
    const pcm_format_tag: u16 = 1;
    const ieee_float_tag: u16 = 3;
    const extensible_tag: u16 = 0xFFFE;
    const pcm_guid_tail: [14]u8 = .{ 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71, 0, 0 };

    reader: ByteReader,
    sample_format: WavSampleFormat = .pcm_i16,
    stream_info: StreamInfo = .{},
    data_offset: u64 = 0,
    data_size: u64 = 0,
    block_align: u16 = 4,
    cursor_frame: u64 = 0,

    pub fn open(reader: ByteReader) DecoderError!WavDecoder {
        var riff: [12]u8 = undefined;
        try reader.readExact(0, &riff);
        if (!std.mem.eql(u8, riff[0..4], "RIFF") or !std.mem.eql(u8, riff[8..12], "WAVE")) {
            return error.InvalidHeader;
        }

        const total_size = reader.size(reader.ptr);
        var pos: u64 = 12;
        var found_fmt = false;
        var found_data = false;

        var self: WavDecoder = .{ .reader = reader };

        while (pos + 8 <= total_size) {
            var chdr: [8]u8 = undefined;
            try reader.readExact(pos, &chdr);
            const chunk_id = chdr[0..4];
            const chunk_size: u64 = std.mem.readInt(u32, chdr[4..8], .little);
            const payload_off = pos + 8;

            if (payload_off + chunk_size > total_size) return error.TruncatedStream;

            if (std.mem.eql(u8, chunk_id, "fmt ")) {
                if (chunk_size < 16) return error.InvalidHeader;
                var fmt_buf: [40]u8 = @splat(0);
                const read_len: usize = @intCast(@min(chunk_size, fmt_buf.len));
                try reader.readExact(payload_off, fmt_buf[0..read_len]);

                var tag = std.mem.readInt(u16, fmt_buf[0..2], .little);
                const channels = std.mem.readInt(u16, fmt_buf[2..4], .little);
                const sample_rate = std.mem.readInt(u32, fmt_buf[4..8], .little);
                const block_align = std.mem.readInt(u16, fmt_buf[12..14], .little);
                const bits_per_sample = std.mem.readInt(u16, fmt_buf[14..16], .little);

                if (tag == extensible_tag) {
                    if (read_len < 40) return error.UnsupportedFormat;
                    const sub_tag = std.mem.readInt(u16, fmt_buf[24..26], .little);
                    if (!std.mem.eql(u8, fmt_buf[26..38], pcm_guid_tail[0..12])) {
                        return error.UnsupportedFormat;
                    }
                    tag = sub_tag;
                }

                if (channels != 1 and channels != 2) return error.UnsupportedFormat;
                if (sample_rate == 0 or block_align == 0) return error.InvalidHeader;

                const sfmt: WavSampleFormat = switch (tag) {
                    pcm_format_tag => switch (bits_per_sample) {
                        16 => .pcm_i16,
                        24 => .pcm_i24,
                        32 => .pcm_i32,
                        else => return error.UnsupportedFormat,
                    },
                    ieee_float_tag => if (bits_per_sample == 32) .ieee_f32 else return error.UnsupportedFormat,
                    else => return error.UnsupportedFormat,
                };

                const bytes_per_sample: u16 = bits_per_sample / 8;
                if (block_align != channels * bytes_per_sample) return error.InvalidHeader;

                self.sample_format = sfmt;
                self.block_align = block_align;
                self.stream_info = .{
                    .codec = .pcm,
                    .sample_rate_hz = sample_rate,
                    .bit_depth = @intCast(bits_per_sample),
                    .channels = @intCast(channels),
                };
                found_fmt = true;
            } else if (std.mem.eql(u8, chunk_id, "data")) {
                self.data_offset = payload_off;
                self.data_size = chunk_size;
                found_data = true;
            }

            if (found_fmt and found_data) break;

            // RIFF chunks are padded to even byte boundaries.
            pos = payload_off + chunk_size + (chunk_size & 1);
        }

        if (!found_fmt or !found_data) return error.InvalidHeader;
        self.stream_info.total_frames = self.data_size / self.block_align;
        return self;
    }

    pub fn info(self: *const WavDecoder) StreamInfo {
        return self.stream_info;
    }

    pub fn seekFrame(self: *WavDecoder, frame_index: u64) bool {
        if (frame_index > self.stream_info.total_frames) return false;
        self.cursor_frame = frame_index;
        return true;
    }

    pub fn reset(self: *WavDecoder) void {
        self.cursor_frame = 0;
    }

    pub fn readFrames(self: *WavDecoder, out: [][2]f64) dsp_pipeline.SourceRead {
        if (self.cursor_frame >= self.stream_info.total_frames) {
            return .{ .frames_read = 0, .end_of_track = true };
        }
        const remaining_frames = self.stream_info.total_frames - self.cursor_frame;
        const max_chunk = @min(out.len, @as(usize, @intCast(@min(remaining_frames, 128))));
        if (max_chunk == 0) return .{ .frames_read = 0, .end_of_track = true };

        var raw: [128 * 8]u8 = undefined;
        const byte_len = max_chunk * self.block_align;
        const file_off = self.data_offset + self.cursor_frame * self.block_align;
        const got_bytes = self.reader.readAt(self.reader.ptr, file_off, raw[0..byte_len]);
        const got_frames = got_bytes / self.block_align;

        const channels = self.stream_info.channels;
        for (0..got_frames) |i| {
            const base = i * self.block_align;
            const l = decodeSample(self.sample_format, raw[base..]);
            const r = if (channels == 2)
                decodeSample(self.sample_format, raw[base + self.block_align / 2 ..])
            else
                l;
            out[i] = .{ l, r };
        }

        self.cursor_frame += got_frames;
        return .{
            .frames_read = got_frames,
            .end_of_track = self.cursor_frame >= self.stream_info.total_frames or got_frames < max_chunk,
        };
    }

    pub fn decoder(self: *WavDecoder) AudioDecoder {
        return .{
            .ptr = @ptrCast(self),
            .info = vtableInfo,
            .readFrames = vtableRead,
            .seekFrame = vtableSeek,
            .reset = vtableReset,
        };
    }

    fn vtableInfo(ctx: *const anyopaque) StreamInfo {
        const self: *const WavDecoder = @ptrCast(@alignCast(ctx));
        return self.info();
    }
    fn vtableRead(ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
        const self: *WavDecoder = @ptrCast(@alignCast(ctx));
        return self.readFrames(out);
    }
    fn vtableSeek(ctx: *anyopaque, frame_idx: u64) bool {
        const self: *WavDecoder = @ptrCast(@alignCast(ctx));
        return self.seekFrame(frame_idx);
    }
    fn vtableReset(ctx: *anyopaque) void {
        const self: *WavDecoder = @ptrCast(@alignCast(ctx));
        self.reset();
    }
};

fn decodeSample(fmt: WavSampleFormat, bytes: []const u8) f64 {
    return switch (fmt) {
        .pcm_i16 => blk: {
            const v = std.mem.readInt(i16, bytes[0..2], .little);
            break :blk @as(f64, @floatFromInt(v)) / 32768.0;
        },
        .pcm_i24 => blk: {
            const raw: u32 = @as(u32, bytes[0]) | (@as(u32, bytes[1]) << 8) | (@as(u32, bytes[2]) << 16);
            const sign_ext: u32 = if ((raw & 0x0080_0000) != 0) raw | 0xFF00_0000 else raw;
            const v: i32 = @bitCast(sign_ext);
            break :blk @as(f64, @floatFromInt(v)) / 8388608.0;
        },
        .pcm_i32 => blk: {
            const v = std.mem.readInt(i32, bytes[0..4], .little);
            break :blk @as(f64, @floatFromInt(v)) / 2147483648.0;
        },
        .ieee_f32 => blk: {
            const bits = std.mem.readInt(u32, bytes[0..4], .little);
            const f: f32 = @bitCast(bits);
            const d: f64 = @floatCast(f);
            break :blk if (std.math.isFinite(d)) std.math.clamp(d, -1.0, 1.0) else 0.0;
        },
    };
}

/// DSD container format parsed by `DsdDecoder`.
pub const DsdContainer = enum(u8) {
    dsf = 0,
    dff = 1,
};

/// Supported DSD1x rates (DSD64 .. DSD512).
pub const DsdRate = enum(u8) {
    dsd64 = 1,
    dsd128 = 2,
    dsd256 = 4,
    dsd512 = 8,

    pub fn fromBitRateHz(rate_hz: u32) ?DsdRate {
        return switch (rate_hz) {
            2_822_400 => .dsd64,
            5_644_800 => .dsd128,
            11_289_600 => .dsd256,
            22_579_200 => .dsd512,
            else => null,
        };
    }

    pub fn bitRateHz(self: DsdRate) u32 {
        return @as(u32, @backingInt(self)) * 2_822_400;
    }

    /// Official DoP v1.1 24-bit PCM carrier rate (`dsd_bit_rate / 16`).
    pub fn dopCarrierRateHz(self: DsdRate) u32 {
        return self.bitRateHz() / 16;
    }
};

/// Zero-heap DSF and DFF (DSDIFF) DSD64..512 header parser and DoP v1.1 framer.
///
/// Packs 16 DSD bits per channel into 24-bit PCM frames with alternating DoP
/// marker bytes `0x05` and `0xFA` in bits `[23:16]` (`readDopFrames24`).
pub const DsdDecoder = struct {
    pub const dop_marker_a: u8 = 0x05;
    pub const dop_marker_b: u8 = 0xFA;

    reader: ByteReader,
    container: DsdContainer = .dsf,
    dsd_rate: DsdRate = .dsd64,
    channels: u8 = 2,
    lsb_first: bool = true,
    block_size_per_ch: u32 = 4096,
    data_offset: u64 = 0,
    data_size: u64 = 0,
    total_dop_frames: u64 = 0,
    cursor_dop_frame: u64 = 0,
    marker_toggle: bool = false,

    /// Auto-detects DSF (`"DSD "`) or DFF/DSDIFF (`"FRM8"`/`"DSD "`) and parses headers.
    pub fn open(reader: ByteReader) DecoderError!DsdDecoder {
        var magic: [4]u8 = undefined;
        try reader.readExact(0, &magic);
        if (std.mem.eql(u8, &magic, "DSD ")) {
            return openDsf(reader);
        }
        if (std.mem.eql(u8, &magic, "FRM8")) {
            return openDff(reader);
        }
        return error.InvalidHeader;
    }

    fn openDsf(reader: ByteReader) DecoderError!DsdDecoder {
        var dsd_hdr: [28]u8 = undefined;
        try reader.readExact(0, &dsd_hdr);
        const dsd_chunk_size = std.mem.readInt(u64, dsd_hdr[4..12], .little);
        if (dsd_chunk_size < 28) return error.InvalidHeader;

        var fmt_hdr: [52]u8 = undefined;
        try reader.readExact(dsd_chunk_size, &fmt_hdr);
        if (!std.mem.eql(u8, fmt_hdr[0..4], "fmt ")) return error.InvalidHeader;
        const fmt_size = std.mem.readInt(u64, fmt_hdr[4..12], .little);
        if (fmt_size < 52) return error.InvalidHeader;

        const format_version = std.mem.readInt(u32, fmt_hdr[12..16], .little);
        const format_id = std.mem.readInt(u32, fmt_hdr[16..20], .little);
        if (format_version != 1 or format_id != 0) return error.UnsupportedFormat;

        const channel_num = std.mem.readInt(u32, fmt_hdr[24..28], .little);
        const sample_freq = std.mem.readInt(u32, fmt_hdr[28..32], .little);
        const bits_per_sample = std.mem.readInt(u32, fmt_hdr[32..36], .little);
        const sample_count = std.mem.readInt(u64, fmt_hdr[36..44], .little);
        const block_size = std.mem.readInt(u32, fmt_hdr[44..48], .little);

        if (channel_num != 1 and channel_num != 2) return error.UnsupportedFormat;
        const rate = DsdRate.fromBitRateHz(sample_freq) orelse return error.UnsupportedFormat;
        if (bits_per_sample != 1 and bits_per_sample != 8) return error.UnsupportedFormat;
        if (block_size < 2 or (block_size % 2) != 0) return error.InvalidHeader;

        const data_hdr_off = dsd_chunk_size + fmt_size;
        var data_hdr: [12]u8 = undefined;
        try reader.readExact(data_hdr_off, &data_hdr);
        if (!std.mem.eql(u8, data_hdr[0..4], "data")) return error.InvalidHeader;
        const data_chunk_size = std.mem.readInt(u64, data_hdr[4..12], .little);
        if (data_chunk_size < 12) return error.InvalidHeader;

        const payload_size = data_chunk_size - 12;
        const payload_off = data_hdr_off + 12;
        if (payload_off + payload_size > reader.size(reader.ptr)) return error.TruncatedStream;

        const total_dop = if (sample_count > 0)
            sample_count / 16
        else
            payload_size / (@as(u64, channel_num) * 2);

        return .{
            .reader = reader,
            .container = .dsf,
            .dsd_rate = rate,
            .channels = @intCast(channel_num),
            .lsb_first = (bits_per_sample == 1),
            .block_size_per_ch = block_size,
            .data_offset = payload_off,
            .data_size = payload_size,
            .total_dop_frames = total_dop,
        };
    }

    fn openDff(reader: ByteReader) DecoderError!DsdDecoder {
        var top: [16]u8 = undefined;
        try reader.readExact(0, &top);
        if (!std.mem.eql(u8, top[0..4], "FRM8") or !std.mem.eql(u8, top[12..16], "DSD ")) {
            return error.InvalidHeader;
        }

        const total_size = reader.size(reader.ptr);
        var pos: u64 = 16;
        var sample_freq: u32 = 0;
        var channels: u16 = 0;
        var found_prop = false;
        var found_dsd = false;
        var data_off: u64 = 0;
        var data_len: u64 = 0;

        while (pos + 12 <= total_size) {
            var chdr: [12]u8 = undefined;
            try reader.readExact(pos, &chdr);
            const cid = chdr[0..4];
            const csize = std.mem.readInt(u64, chdr[4..12], .big);
            const payload_off = pos + 12;
            if (payload_off + csize > total_size) return error.TruncatedStream;

            if (std.mem.eql(u8, cid, "PROP")) {
                if (csize < 4) return error.InvalidHeader;
                var ptype: [4]u8 = undefined;
                try reader.readExact(payload_off, &ptype);
                if (std.mem.eql(u8, &ptype, "SND ")) {
                    var sub_pos = payload_off + 4;
                    const prop_end = payload_off + csize;
                    while (sub_pos + 12 <= prop_end) {
                        var shdr: [12]u8 = undefined;
                        try reader.readExact(sub_pos, &shdr);
                        const sid = shdr[0..4];
                        const ssize = std.mem.readInt(u64, shdr[4..12], .big);
                        const spay = sub_pos + 12;
                        if (spay + ssize > prop_end) return error.TruncatedStream;

                        if (std.mem.eql(u8, sid, "FS  ") and ssize >= 4) {
                            var fs_b: [4]u8 = undefined;
                            try reader.readExact(spay, &fs_b);
                            sample_freq = std.mem.readInt(u32, &fs_b, .big);
                        } else if (std.mem.eql(u8, sid, "CHNL") and ssize >= 2) {
                            var ch_b: [2]u8 = undefined;
                            try reader.readExact(spay, &ch_b);
                            channels = std.mem.readInt(u16, &ch_b, .big);
                        } else if (std.mem.eql(u8, sid, "CMPR") and ssize >= 4) {
                            var cmp_b: [4]u8 = undefined;
                            try reader.readExact(spay, &cmp_b);
                            if (!std.mem.eql(u8, &cmp_b, "DSD ")) return error.UnsupportedFormat;
                        }
                        sub_pos = spay + ssize + (ssize & 1);
                    }
                    found_prop = true;
                }
            } else if (std.mem.eql(u8, cid, "DSD ")) {
                data_off = payload_off;
                data_len = csize;
                found_dsd = true;
                break;
            }
            pos = payload_off + csize + (csize & 1);
        }

        if (!found_prop or !found_dsd) return error.InvalidHeader;
        if (channels != 1 and channels != 2) return error.UnsupportedFormat;
        const rate = DsdRate.fromBitRateHz(sample_freq) orelse return error.UnsupportedFormat;

        return .{
            .reader = reader,
            .container = .dff,
            .dsd_rate = rate,
            .channels = @intCast(channels),
            .lsb_first = false, // DSDIFF is strictly MSB-first, byte-interleaved.
            .block_size_per_ch = 2,
            .data_offset = data_off,
            .data_size = data_len,
            .total_dop_frames = data_len / (@as(u64, channels) * 2),
        };
    }

    pub fn info(self: *const DsdDecoder) StreamInfo {
        return .{
            .codec = .dsd,
            .sample_rate_hz = self.dsd_rate.dopCarrierRateHz(),
            .bit_depth = 24,
            .channels = self.channels,
            .total_frames = self.total_dop_frames,
            .is_dsd = true,
            .dop_carrier_rate_hz = self.dsd_rate.dopCarrierRateHz(),
        };
    }

    pub fn reset(self: *DsdDecoder) void {
        self.cursor_dop_frame = 0;
        self.marker_toggle = false;
    }

    pub fn seekDopFrame(self: *DsdDecoder, dop_frame_idx: u64) bool {
        if (dop_frame_idx > self.total_dop_frames) return false;
        self.cursor_dop_frame = dop_frame_idx;
        self.marker_toggle = (dop_frame_idx & 1) != 0;
        return true;
    }

    /// Reads stereo DoP v1.1 24-bit words (`[23:16]` = alternating `0x05`/`0xFA`,
    /// `[15:8]` = first 8 DSD bits MSB-first, `[7:0]` = next 8 DSD bits MSB-first).
    pub fn readDopFrames24(self: *DsdDecoder, out: [][2]i32) usize {
        var count: usize = 0;
        while (count < out.len and self.cursor_dop_frame < self.total_dop_frames) {
            var l_pair: [2]u8 = .{ 0x69, 0x69 };
            var r_pair: [2]u8 = .{ 0x69, 0x69 };
            if (!self.readChannelPair(self.cursor_dop_frame, &l_pair, &r_pair)) break;

            if (self.lsb_first) {
                l_pair[0] = @bitReverse(l_pair[0]);
                l_pair[1] = @bitReverse(l_pair[1]);
                r_pair[0] = @bitReverse(r_pair[0]);
                r_pair[1] = @bitReverse(r_pair[1]);
            }

            const marker: u8 = if (self.marker_toggle) dop_marker_b else dop_marker_a;
            self.marker_toggle = !self.marker_toggle;

            out[count] = .{
                packDopWord(marker, l_pair[0], l_pair[1]),
                packDopWord(marker, r_pair[0], r_pair[1]),
            };
            self.cursor_dop_frame += 1;
            count += 1;
        }
        return count;
    }

    /// 16:1 decimated PCM preview for routing DSD tracks through the PCM DSP chain.
    pub fn readFrames(self: *DsdDecoder, out: [][2]f64) dsp_pipeline.SourceRead {
        var dop_buf: [64][2]i32 = undefined;
        var produced: usize = 0;
        while (produced < out.len) {
            const want = @min(out.len - produced, dop_buf.len);
            const got = self.readDopFrames24(dop_buf[0..want]);
            if (got == 0) break;
            for (0..got) |i| {
                out[produced + i] = .{
                    decimate16Bits(@truncate(@as(u32, @bitCast(dop_buf[i][0])))),
                    decimate16Bits(@truncate(@as(u32, @bitCast(dop_buf[i][1])))),
                };
            }
            produced += got;
        }
        return .{
            .frames_read = produced,
            .end_of_track = self.cursor_dop_frame >= self.total_dop_frames,
        };
    }

    fn readChannelPair(self: *const DsdDecoder, dop_idx: u64, l_out: *[2]u8, r_out: *[2]u8) bool {
        switch (self.container) {
            .dsf => {
                const byte_idx = dop_idx * 2;
                const blk_idx = byte_idx / self.block_size_per_ch;
                const in_blk = byte_idx % self.block_size_per_ch;
                const stride: u64 = @as(u64, self.block_size_per_ch) * @as(u64, self.channels);
                const l_off = self.data_offset + blk_idx * stride + in_blk;
                if (self.reader.readAt(self.reader.ptr, l_off, l_out) < 2) return false;
                if (self.channels == 2) {
                    const r_off = l_off + self.block_size_per_ch;
                    if (self.reader.readAt(self.reader.ptr, r_off, r_out) < 2) return false;
                } else {
                    r_out.* = l_out.*;
                }
                return true;
            },
            .dff => {
                if (self.channels == 2) {
                    var quad: [4]u8 = undefined;
                    const off = self.data_offset + dop_idx * 4;
                    if (self.reader.readAt(self.reader.ptr, off, &quad) < 4) return false;
                    // DSDIFF stereo byte interleave: L0, R0, L1, R1
                    l_out.* = .{ quad[0], quad[2] };
                    r_out.* = .{ quad[1], quad[3] };
                } else {
                    const off = self.data_offset + dop_idx * 2;
                    if (self.reader.readAt(self.reader.ptr, off, l_out) < 2) return false;
                    r_out.* = l_out.*;
                }
                return true;
            },
        }
    }

    pub fn decoder(self: *DsdDecoder) AudioDecoder {
        return .{
            .ptr = @ptrCast(self),
            .info = vtableInfo,
            .readFrames = vtableRead,
            .seekFrame = vtableSeek,
            .reset = vtableReset,
        };
    }

    fn vtableInfo(ctx: *const anyopaque) StreamInfo {
        const self: *const DsdDecoder = @ptrCast(@alignCast(ctx));
        return self.info();
    }
    fn vtableRead(ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
        const self: *DsdDecoder = @ptrCast(@alignCast(ctx));
        return self.readFrames(out);
    }
    fn vtableSeek(ctx: *anyopaque, idx: u64) bool {
        const self: *DsdDecoder = @ptrCast(@alignCast(ctx));
        return self.seekDopFrame(idx);
    }
    fn vtableReset(ctx: *anyopaque) void {
        const self: *DsdDecoder = @ptrCast(@alignCast(ctx));
        self.reset();
    }
};

/// Packs a DoP v1.1 marker and 16 DSD bits into a 24-bit word (in low 24 bits of `i32`).
pub fn packDopWord(marker: u8, dsd_msb: u8, dsd_lsb: u8) i32 {
    const raw: u32 = (@as(u32, marker) << 16) | (@as(u32, dsd_msb) << 8) | @as(u32, dsd_lsb);
    return @bitCast(raw);
}

/// Extracts the DoP v1.1 marker byte (`0x05` or `0xFA`) from a packed word.
pub fn dopWordMarker(word: i32) u8 {
    const raw: u32 = @bitCast(word);
    return @truncate(raw >> 16);
}

fn decimate16Bits(bits: u16) f64 {
    const ones: i32 = @intCast(@popCount(bits));
    const zeros: i32 = 16 - ones;
    return @as(f64, @floatFromInt(ones - zeros)) / 16.0;
}

/// Clean adapter hook wrapping external `fw_audio` compressed decoders
/// (FLAC/ALAC/MP3/AAC/Opus/Vorbis) with exact gapless trim metadata.
pub const CompressedDecoderHook = struct {
    ptr: *anyopaque,
    readFramesFn: *const fn (ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead,
    seekFrameFn: *const fn (ctx: *anyopaque, frame_idx: u64) bool,
    resetFn: *const fn (ctx: *anyopaque) void,
    stream_info: StreamInfo,

    pub fn toQueueTrack(self: *const CompressedDecoderHook, track_id: u32) queue_mod.QueueTrack {
        return .{
            .track_id = track_id,
            .duration_ms = self.stream_info.durationMs(),
            .encoder_delay_samples = self.stream_info.encoder_delay_samples,
            .encoder_padding_samples = self.stream_info.encoder_padding_samples,
            .sample_rate_hz = self.stream_info.sample_rate_hz,
            .bit_depth = self.stream_info.bit_depth,
            .channels = self.stream_info.channels,
            .codec = self.stream_info.codec,
        };
    }

    pub fn decoder(self: *CompressedDecoderHook) AudioDecoder {
        return .{
            .ptr = @ptrCast(self),
            .info = vtableInfo,
            .readFrames = vtableRead,
            .seekFrame = vtableSeek,
            .reset = vtableReset,
        };
    }

    fn vtableInfo(ctx: *const anyopaque) StreamInfo {
        const self: *const CompressedDecoderHook = @ptrCast(@alignCast(ctx));
        return self.stream_info;
    }
    fn vtableRead(ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
        const self: *CompressedDecoderHook = @ptrCast(@alignCast(ctx));
        return self.readFramesFn(self.ptr, out);
    }
    fn vtableSeek(ctx: *anyopaque, idx: u64) bool {
        const self: *CompressedDecoderHook = @ptrCast(@alignCast(ctx));
        return self.seekFrameFn(self.ptr, idx);
    }
    fn vtableReset(ctx: *anyopaque) void {
        const self: *CompressedDecoderHook = @ptrCast(@alignCast(ctx));
        self.resetFn(self.ptr);
    }
};

test "StreamInfo durationMs saturates cleanly on extreme total_frames without u64 overflow" {
    const info = StreamInfo{ .sample_rate_hz = 48_000, .total_frames = std.math.maxInt(u64) };
    try std.testing.expectEqual(std.math.maxInt(u32), info.durationMs());
    const zero_sr = StreamInfo{ .sample_rate_hz = 0, .total_frames = 1000 };
    try std.testing.expectEqual(@as(u32, 0), zero_sr.durationMs());
}

const audio = @import("root.zig");
const dec = @This();

fn buildSyntheticWav(
    out: []u8,
    format_tag: u16,
    channels: u16,
    sample_rate: u32,
    bits_per_sample: u16,
    with_junk: bool,
    payload: []const u8,
) []const u8 {
    var pos: usize = 0;
    @memcpy(out[pos..][0..4], "RIFF");
    pos += 8; // Placeholder for RIFF size
    @memcpy(out[pos..][0..4], "WAVE");
    pos += 4;

    if (with_junk) {
        @memcpy(out[pos..][0..4], "JUNK");
        std.mem.writeInt(u32, out[pos + 4 ..][0..4], 6, .little);
        @memset(out[pos + 8 ..][0..6], 0xAA);
        pos += 14;
    }

    const block_align: u16 = channels * (bits_per_sample / 8);
    const byte_rate: u32 = sample_rate * block_align;
    @memcpy(out[pos..][0..4], "fmt ");
    std.mem.writeInt(u32, out[pos + 4 ..][0..4], 16, .little);
    std.mem.writeInt(u16, out[pos + 8 ..][0..2], format_tag, .little);
    std.mem.writeInt(u16, out[pos + 10 ..][0..2], channels, .little);
    std.mem.writeInt(u32, out[pos + 12 ..][0..4], sample_rate, .little);
    std.mem.writeInt(u32, out[pos + 16 ..][0..4], byte_rate, .little);
    std.mem.writeInt(u16, out[pos + 20 ..][0..2], block_align, .little);
    std.mem.writeInt(u16, out[pos + 22 ..][0..2], bits_per_sample, .little);
    pos += 24;

    @memcpy(out[pos..][0..4], "data");
    std.mem.writeInt(u32, out[pos + 4 ..][0..4], @intCast(payload.len), .little);
    pos += 8;
    @memcpy(out[pos..][0..payload.len], payload);
    pos += payload.len;

    std.mem.writeInt(u32, out[4..8], @intCast(pos - 8), .little);
    return out[0..pos];
}

test "WavDecoder decodes 16/24/32-bit int and 32-bit float with JUNK skip and exact seek" {
    var wav_buf: [512]u8 = undefined;

    // 1. 16-bit stereo PCM with preceding JUNK chunk
    var pcm16: [16]u8 = undefined;
    std.mem.writeInt(i16, pcm16[0..2], 16384, .little); // +0.5
    std.mem.writeInt(i16, pcm16[2..4], -16384, .little); // -0.5
    std.mem.writeInt(i16, pcm16[4..6], 8192, .little); // +0.25
    std.mem.writeInt(i16, pcm16[6..8], -8192, .little); // -0.25
    std.mem.writeInt(i16, pcm16[8..10], 0, .little);
    std.mem.writeInt(i16, pcm16[10..12], 32767, .little);
    std.mem.writeInt(i16, pcm16[12..14], -32768, .little);
    std.mem.writeInt(i16, pcm16[14..16], 4096, .little);

    const bytes16 = buildSyntheticWav(&wav_buf, 1, 2, 48_000, 16, true, &pcm16);
    var r16 = dec.SliceByteReader.init(bytes16);
    var d16 = try dec.WavDecoder.open(r16.reader());
    try std.testing.expectEqual(@as(u32, 48_000), d16.info().sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 16), d16.info().bit_depth);
    try std.testing.expectEqual(@as(u64, 4), d16.info().total_frames);

    var frames: [4][2]f64 = undefined;
    const res16 = d16.readFrames(&frames);
    try std.testing.expectEqual(@as(usize, 4), res16.frames_read);
    try std.testing.expect(res16.end_of_track);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), frames[0][0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, -0.5), frames[0][1], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, 0.25), frames[1][0], 1e-4);

    // Sample-accurate seek to frame 2
    try std.testing.expect(d16.seekFrame(2));
    var seek_out: [2][2]f64 = undefined;
    const res_seek = d16.readFrames(&seek_out);
    try std.testing.expectEqual(@as(usize, 2), res_seek.frames_read);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), seek_out[0][0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, -1.0), seek_out[1][0], 1e-4);

    // 2. 32-bit IEEE float mono (duplicated to stereo)
    var f32_pay: [8]u8 = undefined;
    std.mem.writeInt(u32, f32_pay[0..4], @bitCast(@as(f32, 0.75)), .little);
    std.mem.writeInt(u32, f32_pay[4..8], @bitCast(@as(f32, -0.25)), .little);
    const bytes_f32 = buildSyntheticWav(&wav_buf, 3, 1, 96_000, 32, false, &f32_pay);
    var rf = dec.SliceByteReader.init(bytes_f32);
    var df = try dec.WavDecoder.open(rf.reader());
    try std.testing.expectEqual(@as(u8, 32), df.info().bit_depth);
    try std.testing.expectEqual(@as(u8, 1), df.info().channels);
    var f_out: [2][2]f64 = undefined;
    _ = df.readFrames(&f_out);
    try std.testing.expectApproxEqAbs(@as(f64, 0.75), f_out[0][0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.75), f_out[0][1], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, -0.25), f_out[1][0], 1e-6);

    // 3. 32-bit int stereo
    var i32_pay: [8]u8 = undefined;
    std.mem.writeInt(i32, i32_pay[0..4], 1_073_741_824, .little); // +0.5
    std.mem.writeInt(i32, i32_pay[4..8], -536_870_912, .little); // -0.25
    const bytes_i32 = buildSyntheticWav(&wav_buf, 1, 2, 192_000, 32, false, &i32_pay);
    var r32 = dec.SliceByteReader.init(bytes_i32);
    var d32 = try dec.WavDecoder.open(r32.reader());
    var i32_out: [1][2]f64 = undefined;
    _ = d32.readFrames(&i32_out);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), i32_out[0][0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, -0.25), i32_out[0][1], 1e-6);
}

test "DsdDecoder parses DSF DSD64 + DFF DSD128 and frames alternating 0x05/0xFA DoP v1.1" {
    // Build synthetic DSF (DSD64, stereo, LSB-first, block_size = 4 bytes/ch -> 2 DoP frames)
    var dsf: [28 + 52 + 12 + 8]u8 = @splat(0);
    // DSD chunk (28 bytes)
    @memcpy(dsf[0..4], "DSD ");
    std.mem.writeInt(u64, dsf[4..12], 28, .little);
    std.mem.writeInt(u64, dsf[12..20], dsf.len, .little);
    // fmt chunk (52 bytes @ offset 28)
    @memcpy(dsf[28..32], "fmt ");
    std.mem.writeInt(u64, dsf[32..40], 52, .little);
    std.mem.writeInt(u32, dsf[40..44], 1, .little); // format_version
    std.mem.writeInt(u32, dsf[44..48], 0, .little); // format_id (DSD raw)
    std.mem.writeInt(u32, dsf[48..52], 2, .little); // channel_type (stereo)
    std.mem.writeInt(u32, dsf[52..56], 2, .little); // channel_num
    std.mem.writeInt(u32, dsf[56..60], 2_822_400, .little); // DSD64
    std.mem.writeInt(u32, dsf[60..64], 1, .little); // LSB-first
    std.mem.writeInt(u64, dsf[64..72], 32, .little); // 32 DSD bit-samples = 2 DoP frames
    std.mem.writeInt(u32, dsf[72..76], 4, .little); // block_size_per_ch
    // data chunk (12 + 8 bytes @ offset 80)
    @memcpy(dsf[80..84], "data");
    std.mem.writeInt(u64, dsf[84..92], 20, .little);
    // Left channel 4 bytes (LSB-first: 0x80 -> bitReverse = 0x01, 0x01 -> 0x80)
    dsf[92] = 0x80;
    dsf[93] = 0x01;
    dsf[94] = 0xF0;
    dsf[95] = 0x0F;
    // Right channel 4 bytes
    dsf[96] = 0xAA;
    dsf[97] = 0x55;
    dsf[98] = 0xFF;
    dsf[99] = 0x00;

    var r_dsf = dec.SliceByteReader.init(&dsf);
    var d_dsf = try dec.DsdDecoder.open(r_dsf.reader());
    try std.testing.expectEqual(dec.DsdContainer.dsf, d_dsf.container);
    try std.testing.expectEqual(dec.DsdRate.dsd64, d_dsf.dsd_rate);
    try std.testing.expectEqual(@as(u32, 176_400), d_dsf.info().dop_carrier_rate_hz);
    try std.testing.expect(d_dsf.info().is_dsd);

    var dop_words: [2][2]i32 = undefined;
    try std.testing.expectEqual(@as(usize, 2), d_dsf.readDopFrames24(&dop_words));
    // Verify DoP v1.1 markers alternate 0x05 -> 0xFA and bits were reversed from LSB-first!
    try std.testing.expectEqual(@as(u8, 0x05), dec.dopWordMarker(dop_words[0][0]));
    try std.testing.expectEqual(@as(u8, 0x05), dec.dopWordMarker(dop_words[0][1]));
    try std.testing.expectEqual(@as(u8, 0xFA), dec.dopWordMarker(dop_words[1][0]));
    try std.testing.expectEqual(@as(u8, 0xFA), dec.dopWordMarker(dop_words[1][1]));
    try std.testing.expectEqual(dec.packDopWord(0x05, 0x01, 0x80), dop_words[0][0]);
    try std.testing.expectEqual(dec.packDopWord(0xFA, 0x0F, 0xF0), dop_words[1][0]);

    // Build synthetic DFF (DSDIFF, DSD128, stereo, MSB-first, interleaved L0 R0 L1 R1)
    var dff: [128]u8 = @splat(0);
    var p: usize = 0;
    @memcpy(dff[p..][0..4], "FRM8");
    p += 12;
    @memcpy(dff[p..][0..4], "DSD ");
    p += 4;
    // PROP chunk
    const prop_start = p;
    @memcpy(dff[p..][0..4], "PROP");
    p += 12;
    @memcpy(dff[p..][0..4], "SND ");
    p += 4;
    // FS subchunk
    @memcpy(dff[p..][0..4], "FS  ");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 4, .big);
    std.mem.writeInt(u32, dff[p + 12 ..][0..4], 5_644_800, .big); // DSD128
    p += 16;
    // CHNL subchunk
    @memcpy(dff[p..][0..4], "CHNL");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 2, .big);
    std.mem.writeInt(u16, dff[p + 12 ..][0..2], 2, .big);
    p += 14;
    // CMPR subchunk
    @memcpy(dff[p..][0..4], "CMPR");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 4, .big);
    @memcpy(dff[p + 12 ..][0..4], "DSD ");
    p += 16;
    std.mem.writeInt(u64, dff[prop_start + 4 ..][0..8], p - (prop_start + 12), .big);
    // DSD data chunk (8 bytes = 2 stereo DoP frames)
    @memcpy(dff[p..][0..4], "DSD ");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 8, .big);
    p += 12;
    const dsd_bytes = [_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 };
    @memcpy(dff[p..][0..8], &dsd_bytes);
    p += 8;
    std.mem.writeInt(u64, dff[4..12], p - 12, .big);

    var r_dff = dec.SliceByteReader.init(dff[0..p]);
    var d_dff = try dec.DsdDecoder.open(r_dff.reader());
    try std.testing.expectEqual(dec.DsdContainer.dff, d_dff.container);
    try std.testing.expectEqual(dec.DsdRate.dsd128, d_dff.dsd_rate);
    try std.testing.expectEqual(@as(u32, 352_800), d_dff.info().dop_carrier_rate_hz);

    var dff_dop: [2][2]i32 = undefined;
    try std.testing.expectEqual(@as(usize, 2), d_dff.readDopFrames24(&dff_dop));
    try std.testing.expectEqual(dec.packDopWord(0x05, 0x11, 0x33), dff_dop[0][0]);
    try std.testing.expectEqual(dec.packDopWord(0x05, 0x22, 0x44), dff_dop[0][1]);
    try std.testing.expectEqual(dec.packDopWord(0xFA, 0x55, 0x77), dff_dop[1][0]);
    try std.testing.expectEqual(dec.packDopWord(0xFA, 0x66, 0x88), dff_dop[1][1]);
}

test "WavDecoder feeds DspAudioPipeline cleanly through DecoderPcmSource" {
    var wav_buf: [1200]u8 = undefined;
    var pcm16: [256 * 4]u8 = undefined;
    for (0..256) |i| {
        const s: i16 = if ((i & 1) == 0) 16_384 else -16_384;
        std.mem.writeInt(i16, pcm16[i * 4 ..][0..2], s, .little);
        std.mem.writeInt(i16, pcm16[i * 4 + 2 ..][0..2], s, .little);
    }
    const wav_bytes = buildSyntheticWav(&wav_buf, 1, 2, 48_000, 16, false, &pcm16);

    var sr = dec.SliceByteReader.init(wav_bytes);
    var wd = try dec.WavDecoder.open(sr.reader());
    var dec_src = dec.DecoderPcmSource.init(wd.decoder());

    const CountSink = struct {
        frames: u64 = 0,
        fn write(ctx: *anyopaque, in: []const [2]i32, _: u32, _: u8) usize {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.frames += in.len;
            return in.len;
        }
        fn iface(self: *@This()) audio.PcmSink {
            return .{ .ptr = @ptrCast(self), .writeFrames = write };
        }
    };
    var sink: CountSink = .{};

    var pipe = audio.DspAudioPipeline.init(dec_src.pcmSource(), sink.iface(), .none, 1);
    const qt: audio.QueueTrack = .{
        .track_id = 42,
        .duration_ms = 0,
        .sample_rate_hz = 48_000,
        .bit_depth = 16,
        .codec = .pcm,
    };
    try std.testing.expect(pipe.openTrack(&qt, 0));
    const res = pipe.renderFrames(512);
    try std.testing.expect(res.end_of_track);
    try std.testing.expectEqual(@as(u32, 256), res.frames_produced);
    try std.testing.expectEqual(@as(u64, 256), sink.frames);
}

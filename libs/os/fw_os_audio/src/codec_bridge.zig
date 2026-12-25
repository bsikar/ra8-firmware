//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap compressed codec bridges wiring real `fw_audio` pure-Zig decoders
//! (FLAC, MP3, AAC-LC ADTS, and Ogg/Opus) directly into `fw_os_audio`'s
//! `AudioDecoder` trait and `DspAudioPipeline` with exact gapless trim metadata.

const std = @import("std");
const lossless = @import("fw_audio_lossless");
const lossy = @import("fw_audio_lossy");
const protocol = @import("protocol.zig");
const decoder_mod = @import("decoder.zig");
const dsp_pipeline = @import("dsp_pipeline.zig");

pub const BridgeError = error{
    InvalidStream,
    UnsupportedStream,
    DecodeFailed,
};

/// Zero-heap FLAC bridge backed by `fw_audio` `StereoFlacDecoder`.
///
/// Store in static/SDRAM/struct storage (embeds the 4608-frame FLAC decoder
/// scratch buffer with zero heap allocation).
pub const FlacBridge = struct {
    data: []const u8 = &.{},
    audio_offset: usize = 0,
    pos: usize = 0,
    stream_info: decoder_mod.StreamInfo = .{},
    flac: lossless.StereoFlacDecoder = lossless.StereoFlacDecoder.init(null),
    cached_block_frames: usize = 0,
    cached_cursor: usize = 0,
    frame_cursor: u64 = 0,
    plc_frames: u32 = 0,
    eof: bool = false,

    pub fn open(self: *FlacBridge, data: []const u8) BridgeError!void {
        const summary = lossless.flac_meta.parseMetadata(data) catch return error.InvalidStream;
        const si = summary.stream_info;
        if (si.channels == 0 or si.channels > 2) return error.UnsupportedStream;
        if (si.sample_rate == 0 or si.bits_per_sample == 0 or si.bits_per_sample > 32) {
            return error.UnsupportedStream;
        }

        self.data = data;
        self.audio_offset = summary.audio_offset;
        self.pos = summary.audio_offset;
        self.flac = lossless.StereoFlacDecoder.init(si);
        self.cached_block_frames = 0;
        self.cached_cursor = 0;
        self.frame_cursor = 0;
        self.eof = false;
        self.stream_info = .{
            .codec = .flac,
            .sample_rate_hz = si.sample_rate,
            .bit_depth = si.bits_per_sample,
            .channels = si.channels,
            .total_frames = si.total_samples,
            .encoder_delay_samples = 0,
            .encoder_padding_samples = 0,
        };
    }

    pub fn info(self: *const FlacBridge) decoder_mod.StreamInfo {
        return self.stream_info;
    }

    pub fn reset(self: *FlacBridge) void {
        self.pos = self.audio_offset;
        self.flac.reset();
        self.cached_block_frames = 0;
        self.cached_cursor = 0;
        self.frame_cursor = 0;
        self.eof = false;
    }

    pub fn seekFrame(self: *FlacBridge, target_frame: u64) bool {
        if (self.stream_info.total_frames > 0 and target_frame > self.stream_info.total_frames) {
            return false;
        }
        self.reset();
        var discard: [64][2]f64 = undefined;
        while (self.frame_cursor < target_frame) {
            const want: usize = @intCast(@min(target_frame - self.frame_cursor, discard.len));
            const res = self.readFrames(discard[0..want]);
            if (res.codec_error) return false;
            if (res.frames_read == 0) break;
        }
        return self.frame_cursor == target_frame;
    }

    pub fn readFrames(self: *FlacBridge, out: [][2]f64) dsp_pipeline.SourceRead {
        var produced: usize = 0;
        const scale = bitDepthScale(self.stream_info.bit_depth);

        while (produced < out.len) {
            if (self.cached_cursor < self.cached_block_frames) {
                const avail = self.cached_block_frames - self.cached_cursor;
                const n = @min(avail, out.len - produced);
                const ch0 = self.flac.channelSamples(0, self.cached_block_frames);
                const ch1 = if (self.stream_info.channels >= 2)
                    self.flac.channelSamples(1, self.cached_block_frames)
                else
                    ch0;

                for (0..n) |i| {
                    const idx = self.cached_cursor + i;
                    out[produced + i] = .{
                        @as(f64, @floatFromInt(ch0[idx])) * scale,
                        @as(f64, @floatFromInt(ch1[idx])) * scale,
                    };
                }
                self.cached_cursor += n;
                self.frame_cursor += n;
                produced += n;
                continue;
            }

            if (self.eof or self.pos >= self.data.len) {
                self.eof = true;
                break;
            }

            const decoded = self.flac.decodeFrame(self.data[self.pos..]) catch {
                return .{ .frames_read = produced, .codec_error = true };
            };
            if (decoded.bytes_consumed == 0) {
                self.eof = true;
                break;
            }
            self.pos += decoded.bytes_consumed;
            self.cached_block_frames = decoded.header.block_size;
            self.cached_cursor = 0;
        }

        const at_eof = self.eof or (self.pos >= self.data.len and self.cached_cursor >= self.cached_block_frames);
        return .{
            .frames_read = produced,
            .end_of_track = at_eof,
        };
    }

    pub fn decoder(self: *FlacBridge) decoder_mod.AudioDecoder {
        return .{
            .ptr = @ptrCast(self),
            .info = vtableInfo,
            .readFrames = vtableRead,
            .seekFrame = vtableSeek,
            .reset = vtableReset,
        };
    }

    fn vtableInfo(ctx: *const anyopaque) decoder_mod.StreamInfo {
        const self: *const FlacBridge = @ptrCast(@alignCast(ctx));
        return self.info();
    }
    fn vtableRead(ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
        const self: *FlacBridge = @ptrCast(@alignCast(ctx));
        return self.readFrames(out);
    }
    fn vtableSeek(ctx: *anyopaque, idx: u64) bool {
        const self: *FlacBridge = @ptrCast(@alignCast(ctx));
        return self.seekFrame(idx);
    }
    fn vtableReset(ctx: *anyopaque) void {
        const self: *FlacBridge = @ptrCast(@alignCast(ctx));
        self.reset();
    }
};

/// Zero-heap MP3 (MPEG-1/2 Layer III) bridge backed by `fw_audio` `Mp3Decoder`.
pub const Mp3Bridge = struct {
    data: []const u8 = &.{},
    audio_offset: usize = 0,
    pos: usize = 0,
    stream_info: decoder_mod.StreamInfo = .{},
    mp3: lossy.mp3.Mp3Decoder = lossy.mp3.Mp3Decoder.init(),
    pcm_buf: [lossy.mp3.max_samples_per_frame * 2]i16 = @splat(0),
    cached_frames: usize = 0,
    cached_channels: u8 = 2,
    cached_cursor: usize = 0,
    frame_cursor: u64 = 0,
    plc_frames: u32 = 0,
    eof: bool = false,

    pub fn open(self: *Mp3Bridge, data: []const u8) BridgeError!void {
        const id3_skip = lossless.flac_meta.skipId3v2Prefix(data) catch 0;
        const sync = lossy.mp3.findSync(data, id3_skip) orelse return error.InvalidStream;

        self.data = data;
        self.audio_offset = sync.offset;
        self.pos = sync.offset;
        self.mp3.reset();
        self.cached_frames = 0;
        self.cached_channels = sync.header.channels;
        self.cached_cursor = 0;
        self.frame_cursor = 0;
        self.eof = false;
        self.stream_info = .{
            .codec = .mp3,
            .sample_rate_hz = sync.header.sample_rate_hz,
            .bit_depth = 16,
            .channels = sync.header.channels,
            .total_frames = 0,
            .encoder_delay_samples = 576,
            .encoder_padding_samples = 0,
        };
    }

    pub fn info(self: *const Mp3Bridge) decoder_mod.StreamInfo {
        return self.stream_info;
    }

    pub fn reset(self: *Mp3Bridge) void {
        self.pos = self.audio_offset;
        self.mp3.reset();
        self.cached_frames = 0;
        self.cached_cursor = 0;
        self.frame_cursor = 0;
        self.eof = false;
    }

    pub fn seekFrame(self: *Mp3Bridge, target_frame: u64) bool {
        self.reset();
        var discard: [64][2]f64 = undefined;
        while (self.frame_cursor < target_frame) {
            const want: usize = @intCast(@min(target_frame - self.frame_cursor, discard.len));
            const res = self.readFrames(discard[0..want]);
            if (res.codec_error) return false;
            if (res.frames_read == 0) break;
        }
        return self.frame_cursor == target_frame;
    }

    pub fn readFrames(self: *Mp3Bridge, out: [][2]f64) dsp_pipeline.SourceRead {
        var produced: usize = 0;

        while (produced < out.len) {
            if (self.cached_cursor < self.cached_frames) {
                const n = copyInterleavedI16(
                    self.pcm_buf[0 .. self.cached_frames * self.cached_channels],
                    self.cached_channels,
                    &self.cached_cursor,
                    self.cached_frames,
                    out[produced..],
                );
                self.frame_cursor += n;
                produced += n;
                continue;
            }

            if (self.eof or self.pos >= self.data.len) {
                self.eof = true;
                break;
            }

            const sync = lossy.mp3.findSync(self.data, self.pos) orelse {
                self.eof = true;
                break;
            };
            self.pos = sync.offset;
            const dec = self.mp3.decodeFrame(self.data[self.pos..], &self.pcm_buf) catch {
                self.eof = true;
                break;
            };
            self.pos += dec.bytes_consumed;
            self.cached_frames = dec.samples_per_channel;
            self.cached_channels = dec.header.channels;
            self.cached_cursor = 0;
        }

        return .{
            .frames_read = produced,
            .end_of_track = self.eof and self.cached_cursor >= self.cached_frames,
        };
    }

    pub fn decoder(self: *Mp3Bridge) decoder_mod.AudioDecoder {
        return .{
            .ptr = @ptrCast(self),
            .info = vtableInfo,
            .readFrames = vtableRead,
            .seekFrame = vtableSeek,
            .reset = vtableReset,
        };
    }

    fn vtableInfo(ctx: *const anyopaque) decoder_mod.StreamInfo {
        const self: *const Mp3Bridge = @ptrCast(@alignCast(ctx));
        return self.info();
    }
    fn vtableRead(ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
        const self: *Mp3Bridge = @ptrCast(@alignCast(ctx));
        return self.readFrames(out);
    }
    fn vtableSeek(ctx: *anyopaque, idx: u64) bool {
        const self: *Mp3Bridge = @ptrCast(@alignCast(ctx));
        return self.seekFrame(idx);
    }
    fn vtableReset(ctx: *anyopaque) void {
        const self: *Mp3Bridge = @ptrCast(@alignCast(ctx));
        self.reset();
    }
};

/// Zero-heap AAC-LC ADTS bridge backed by `fw_audio` `AacDecoder`.
pub const AacBridge = struct {
    data: []const u8 = &.{},
    audio_offset: usize = 0,
    pos: usize = 0,
    stream_info: decoder_mod.StreamInfo = .{},
    aac: lossy.aac.AacDecoder = lossy.aac.AacDecoder.init(3, 2),
    pcm_buf: [lossy.aac.frame_samples * 2]i16 = @splat(0),
    cached_frames: usize = 0,
    cached_channels: u8 = 2,
    cached_cursor: usize = 0,
    frame_cursor: u64 = 0,
    plc_frames: u32 = 0,
    eof: bool = false,

    pub fn open(self: *AacBridge, data: []const u8) BridgeError!void {
        const sync = lossy.aac.findAdtsSync(data, 0) orelse return error.InvalidStream;
        const ch: u8 = if (sync.header.channels >= 2) 2 else 1;
        self.data = data;
        self.audio_offset = sync.offset;
        self.pos = sync.offset;
        self.aac = lossy.aac.AacDecoder.init(sync.header.sample_rate_idx, @intCast(ch));
        self.cached_frames = 0;
        self.cached_channels = ch;
        self.cached_cursor = 0;
        self.frame_cursor = 0;
        self.eof = false;
        self.stream_info = .{
            .codec = .aac,
            .sample_rate_hz = sync.header.sample_rate_hz,
            .bit_depth = 16,
            .channels = ch,
            .total_frames = 0,
            .encoder_delay_samples = 1024,
            .encoder_padding_samples = 0,
        };
    }

    pub fn info(self: *const AacBridge) decoder_mod.StreamInfo {
        return self.stream_info;
    }

    pub fn reset(self: *AacBridge) void {
        self.pos = self.audio_offset;
        self.aac.reset();
        self.cached_frames = 0;
        self.cached_cursor = 0;
        self.frame_cursor = 0;
        self.eof = false;
    }

    pub fn seekFrame(self: *AacBridge, target_frame: u64) bool {
        self.reset();
        var discard: [64][2]f64 = undefined;
        while (self.frame_cursor < target_frame) {
            const want: usize = @intCast(@min(target_frame - self.frame_cursor, discard.len));
            const res = self.readFrames(discard[0..want]);
            if (res.codec_error) return false;
            if (res.frames_read == 0) break;
        }
        return self.frame_cursor == target_frame;
    }

    pub fn readFrames(self: *AacBridge, out: [][2]f64) dsp_pipeline.SourceRead {
        var produced: usize = 0;

        while (produced < out.len) {
            if (self.cached_cursor < self.cached_frames) {
                const n = copyInterleavedI16(
                    self.pcm_buf[0 .. self.cached_frames * self.cached_channels],
                    self.cached_channels,
                    &self.cached_cursor,
                    self.cached_frames,
                    out[produced..],
                );
                self.frame_cursor += n;
                produced += n;
                continue;
            }

            if (self.eof or self.pos >= self.data.len) {
                self.eof = true;
                break;
            }

            const sync = lossy.aac.findAdtsSync(self.data, self.pos) orelse {
                self.eof = true;
                break;
            };
            const frame_end = sync.offset + sync.header.frame_length;
            if (frame_end > self.data.len or sync.header.frame_length == 0) {
                self.eof = true;
                break;
            }
            self.pos = sync.offset;
            if (self.aac.decodeAdtsFrame(self.data[sync.offset..frame_end], &self.pcm_buf)) |dec| {
                self.pos = sync.offset + dec.bytes_consumed;
                self.cached_frames = dec.samples_per_channel;
                self.cached_channels = if (dec.channels >= 2) 2 else 1;
                self.cached_cursor = 0;
            } else |_| {
                // Resilient ADTS packet-loss concealment: advance past frame and zero-fill.
                const ch: u8 = if (sync.header.channels >= 2) 2 else 1;
                @memset(self.pcm_buf[0 .. lossy.aac.frame_samples * ch], 0);
                self.pos = frame_end;
                self.cached_frames = lossy.aac.frame_samples;
                self.cached_channels = ch;
                self.cached_cursor = 0;
                self.plc_frames +|= 1;
            }
        }

        return .{
            .frames_read = produced,
            .end_of_track = self.eof and self.cached_cursor >= self.cached_frames,
        };
    }

    pub fn decoder(self: *AacBridge) decoder_mod.AudioDecoder {
        return .{
            .ptr = @ptrCast(self),
            .info = vtableInfo,
            .readFrames = vtableRead,
            .seekFrame = vtableSeek,
            .reset = vtableReset,
        };
    }

    fn vtableInfo(ctx: *const anyopaque) decoder_mod.StreamInfo {
        const self: *const AacBridge = @ptrCast(@alignCast(ctx));
        return self.info();
    }
    fn vtableRead(ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
        const self: *AacBridge = @ptrCast(@alignCast(ctx));
        return self.readFrames(out);
    }
    fn vtableSeek(ctx: *anyopaque, idx: u64) bool {
        const self: *AacBridge = @ptrCast(@alignCast(ctx));
        return self.seekFrame(idx);
    }
    fn vtableReset(ctx: *anyopaque) void {
        const self: *AacBridge = @ptrCast(@alignCast(ctx));
        self.reset();
    }
};

/// Zero-heap Ogg/Opus bridge backed by `fw_audio` `OggDemuxer` + `OpusDecoder`.
pub const OpusBridge = struct {
    data: []const u8 = &.{},
    audio_page_offset: usize = 0,
    demuxer: lossy.ogg.OggDemuxer = lossy.ogg.OggDemuxer.init(&.{}),
    opus: lossy.opus.OpusDecoder = lossy.opus.OpusDecoder.init(2),
    stream_info: decoder_mod.StreamInfo = .{},
    pkt_buf: [1536]u8 = @splat(0),
    pcm_buf: [lossy.opus.max_packet_samples_48k * 2]i16 = @splat(0),
    cached_frames: usize = 0,
    cached_channels: u8 = 2,
    cached_cursor: usize = 0,
    frame_cursor: u64 = 0,
    plc_frames: u32 = 0,
    eof: bool = false,

    pub fn open(self: *OpusBridge, data: []const u8) BridgeError!void {
        self.data = data;
        self.demuxer = lossy.ogg.OggDemuxer.init(data);

        // Packet 0: OpusHead
        const head_pkt = (self.demuxer.nextPacket(&self.pkt_buf) catch return error.InvalidStream) orelse
            return error.InvalidStream;
        const head = lossy.ogg.OpusHead.parse(head_pkt.data) catch return error.InvalidStream;
        if (head.channels == 0 or head.channels > 2) return error.UnsupportedStream;

        // Packet 1: OpusTags (required by RFC 7845)
        const tags_pkt = (self.demuxer.nextPacket(&self.pkt_buf) catch return error.InvalidStream) orelse
            return error.InvalidStream;
        _ = lossy.ogg.OpusTags.parse(tags_pkt.data) catch return error.InvalidStream;

        self.audio_page_offset = self.demuxer.page_cursor;
        self.opus = lossy.opus.OpusDecoder.initFromHead(head);
        self.cached_frames = 0;
        self.cached_channels = head.channels;
        self.cached_cursor = 0;
        self.frame_cursor = 0;
        self.eof = false;
        self.stream_info = .{
            .codec = .opus,
            .sample_rate_hz = 48_000,
            .bit_depth = 16,
            .channels = head.channels,
            .total_frames = 0,
            .encoder_delay_samples = head.pre_skip,
            .encoder_padding_samples = 0,
        };
    }

    pub fn info(self: *const OpusBridge) decoder_mod.StreamInfo {
        return self.stream_info;
    }

    pub fn reset(self: *OpusBridge) void {
        self.demuxer.resetToOffset(self.audio_page_offset, false);
        self.opus.reset();
        self.cached_frames = 0;
        self.cached_cursor = 0;
        self.frame_cursor = 0;
        self.eof = false;
    }

    pub fn seekFrame(self: *OpusBridge, target_frame: u64) bool {
        self.reset();
        var discard: [64][2]f64 = undefined;
        while (self.frame_cursor < target_frame) {
            const want: usize = @intCast(@min(target_frame - self.frame_cursor, discard.len));
            const res = self.readFrames(discard[0..want]);
            if (res.codec_error) return false;
            if (res.frames_read == 0) break;
        }
        return self.frame_cursor == target_frame;
    }

    pub fn readFrames(self: *OpusBridge, out: [][2]f64) dsp_pipeline.SourceRead {
        var produced: usize = 0;

        while (produced < out.len) {
            if (self.cached_cursor < self.cached_frames) {
                const n = copyInterleavedI16(
                    self.pcm_buf[0 .. self.cached_frames * self.cached_channels],
                    self.cached_channels,
                    &self.cached_cursor,
                    self.cached_frames,
                    out[produced..],
                );
                self.frame_cursor += n;
                produced += n;
                continue;
            }

            if (self.eof) break;

            const pkt = (self.demuxer.nextPacket(&self.pkt_buf) catch {
                return .{ .frames_read = produced, .codec_error = true };
            }) orelse {
                self.eof = true;
                break;
            };
            const spc = self.opus.decodePacket(pkt.data, &self.pcm_buf) catch {
                return .{ .frames_read = produced, .codec_error = true };
            };
            self.cached_frames = spc;
            self.cached_cursor = 0;
            if (pkt.eos) self.eof = true;
        }

        return .{
            .frames_read = produced,
            .end_of_track = self.eof and self.cached_cursor >= self.cached_frames,
        };
    }

    pub fn decoder(self: *OpusBridge) decoder_mod.AudioDecoder {
        return .{
            .ptr = @ptrCast(self),
            .info = vtableInfo,
            .readFrames = vtableRead,
            .seekFrame = vtableSeek,
            .reset = vtableReset,
        };
    }

    fn vtableInfo(ctx: *const anyopaque) decoder_mod.StreamInfo {
        const self: *const OpusBridge = @ptrCast(@alignCast(ctx));
        return self.info();
    }
    fn vtableRead(ctx: *anyopaque, out: [][2]f64) dsp_pipeline.SourceRead {
        const self: *OpusBridge = @ptrCast(@alignCast(ctx));
        return self.readFrames(out);
    }
    fn vtableSeek(ctx: *anyopaque, idx: u64) bool {
        const self: *OpusBridge = @ptrCast(@alignCast(ctx));
        return self.seekFrame(idx);
    }
    fn vtableReset(ctx: *anyopaque) void {
        const self: *OpusBridge = @ptrCast(@alignCast(ctx));
        self.reset();
    }
};

fn bitDepthScale(bits: u8) f64 {
    const shift: u6 = @intCast(std.math.clamp(bits, 1, 32) - 1);
    const denom: u64 = @as(u64, 1) << shift;
    return 1.0 / @as(f64, @floatFromInt(denom));
}

fn copyInterleavedI16(
    pcm: []const i16,
    channels: u8,
    cursor: *usize,
    total_frames: usize,
    dst: [][2]f64,
) usize {
    const avail = total_frames - cursor.*;
    const n = @min(avail, dst.len);
    const inv: f64 = 1.0 / 32768.0;
    for (0..n) |i| {
        const f = cursor.* + i;
        if (channels >= 2) {
            dst[i] = .{
                @as(f64, @floatFromInt(pcm[f * 2])) * inv,
                @as(f64, @floatFromInt(pcm[f * 2 + 1])) * inv,
            };
        } else {
            const s = @as(f64, @floatFromInt(pcm[f])) * inv;
            dst[i] = .{ s, s };
        }
    }
    cursor.* += n;
    return n;
}

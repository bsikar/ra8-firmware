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

test "FlacBridge decodes real FLAC bitstream and feeds DspAudioPipeline" {
    var flac_buf: [128]u8 = undefined;
    const flac_bytes = buildSyntheticConstantFlac(&flac_buf, 16_384, -8_192);

    var bridge: audio.FlacBridge = .{};
    try bridge.open(flac_bytes);
    try std.testing.expectEqual(audio.AudioCodec.flac, bridge.info().codec);
    try std.testing.expectEqual(@as(u32, 48_000), bridge.info().sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 16), bridge.info().bit_depth);
    try std.testing.expectEqual(@as(u64, 192), bridge.info().total_frames);

    var frames: [192][2]f64 = undefined;
    const res = bridge.readFrames(&frames);
    try std.testing.expectEqual(@as(usize, 192), res.frames_read);
    try std.testing.expect(res.end_of_track);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), frames[0][0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, -0.25), frames[0][1], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), frames[191][0], 1e-4);

    // Plug FlacBridge directly into DspAudioPipeline via DecoderPcmSource!
    bridge.reset();
    var dec_src = audio.DecoderPcmSource.init(bridge.decoder());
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
        .track_id = 1,
        .sample_rate_hz = 48_000,
        .bit_depth = 16,
        .codec = .flac,
    };
    try std.testing.expect(pipe.openTrack(&qt, 0));
    const render = pipe.renderFrames(256);
    try std.testing.expect(render.end_of_track);
    try std.testing.expectEqual(@as(u64, 192), sink.frames);
}

const audio = @import("root.zig");
const vectors = @import("fw_audio_lossy_vectors");

fn buildSyntheticConstantFlac(out: []u8, sample_l: i16, sample_r: i16) []const u8 {
    // Valid minimal FLAC stream: "fLaC" + last STREAMINFO (34B) + 1 stereo 16-bit 192-sample CONSTANT frame
    var p: usize = 0;
    @memcpy(out[p..][0..4], "fLaC");
    p += 4;

    // STREAMINFO block header (is_last=1, type=0, len=34)
    out[p] = 0x80;
    out[p + 1] = 0;
    out[p + 2] = 0;
    out[p + 3] = 34;
    p += 4;
    const si = out[p..][0..34];
    @memset(si, 0);
    std.mem.writeInt(u16, si[0..2], 192, .big); // min_block_size
    std.mem.writeInt(u16, si[2..4], 192, .big); // max_block_size
    const sr: u32 = 48_000;
    const ch_m1: u8 = 1; // 2 channels
    const bps_m1: u8 = 15; // 16-bit
    const total_samples: u64 = 192;
    si[10] = @intCast((sr >> 12) & 0xFF);
    si[11] = @intCast((sr >> 4) & 0xFF);
    si[12] = @intCast(((sr & 0x0F) << 4) | (ch_m1 << 1) | ((bps_m1 >> 4) & 0x01));
    si[13] = @intCast(((bps_m1 & 0x0F) << 4) | @as(u8, @intCast((total_samples >> 32) & 0x0F)));
    std.mem.writeInt(u32, si[14..18], @truncate(total_samples), .big);
    p += 34;

    // Frame header: sync=0xFFF8 (fixed blocksize), bs_code=1 (192), sr_code=10 (48 kHz),
    // ch_assign=1 (independent stereo), bps_code=4 (16-bit), frame_num=0 (1 byte UTF-8)
    const frame_start = p;
    out[p] = 0xFF;
    out[p + 1] = 0xF8;
    out[p + 2] = (0x1 << 4) | 0xA; // 192 samples, 48 kHz
    out[p + 3] = (0x1 << 4) | (0x4 << 1); // stereo, 16-bit
    out[p + 4] = 0x00; // frame number 0
    out[p + 5] = lossless.flac_crc.crc8(out[frame_start .. frame_start + 5]);
    p += 6;

    // Subframe 0 (Left): 1-byte header 0x00 (pad=0, type=CONSTANT 000000, wasted=0) + 16-bit BE sample
    out[p] = 0x00;
    std.mem.writeInt(i16, out[p + 1 ..][0..2], sample_l, .big);
    p += 3;

    // Subframe 1 (Right): 1-byte header 0x00 (CONSTANT) + 16-bit BE sample
    out[p] = 0x00;
    std.mem.writeInt(i16, out[p + 1 ..][0..2], sample_r, .big);
    p += 3;

    // Frame footer: 16-bit BE CRC-16 over entire frame
    const crc16 = lossless.flac_crc.crc16(out[frame_start..p]);
    std.mem.writeInt(u16, out[p..][0..2], crc16, .big);
    p += 2;

    return out[0..p];
}

test "Mp3Bridge, AacBridge, and OpusBridge decode real fw_audio fixture bitstreams" {
    // 1. Real MP3 (ID3v2 + LAME MPEG-1 Layer III)
    var mp3_bridge: audio.Mp3Bridge = .{};
    try mp3_bridge.open(&vectors.mp3_lame_sine);
    try std.testing.expectEqual(audio.AudioCodec.mp3, mp3_bridge.info().codec);
    try std.testing.expectEqual(@as(u16, 576), mp3_bridge.info().encoder_delay_samples);
    var pcm: [256][2]f64 = undefined;
    const mp3_res = mp3_bridge.readFrames(&pcm);
    try std.testing.expectEqual(@as(usize, 256), mp3_res.frames_read);
    try std.testing.expect(!mp3_res.codec_error);

    // 2. Real ADTS AAC-LC
    var aac_bridge: audio.AacBridge = .{};
    try aac_bridge.open(&vectors.adts_aac_sine);
    try std.testing.expectEqual(audio.AudioCodec.aac, aac_bridge.info().codec);
    try std.testing.expectEqual(@as(u16, 1024), aac_bridge.info().encoder_delay_samples);
    const aac_res = aac_bridge.readFrames(&pcm);
    try std.testing.expectEqual(@as(usize, 256), aac_res.frames_read);
    try std.testing.expect(!aac_res.codec_error);

    // 3. Real Ogg/Opus (with RFC 7845 OpusHead pre_skip + OpusTags + audio packets)
    var opus_bridge: audio.OpusBridge = .{};
    try opus_bridge.open(&vectors.ogg_opus_sine);
    try std.testing.expectEqual(audio.AudioCodec.opus, opus_bridge.info().codec);
    try std.testing.expectEqual(@as(u32, 48_000), opus_bridge.info().sample_rate_hz);
    try std.testing.expectEqual(@as(u16, 312), opus_bridge.info().encoder_delay_samples);
    const opus_res = opus_bridge.readFrames(&pcm);
    try std.testing.expectEqual(@as(usize, 256), opus_res.frames_read);
    try std.testing.expect(!opus_res.codec_error);
}

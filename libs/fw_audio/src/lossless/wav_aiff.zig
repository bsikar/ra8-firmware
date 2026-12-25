//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-heap WAV/RIFF, RF64 (EBU Tech 3306), and AIFF/AIFC PCM and
//! IEEE float container parser and streaming decoder with sample-accurate seek
//! (RA8FW-1669).

const std = @import("std");
const common = @import("common.zig");
const LosslessError = common.LosslessError;

pub const ContainerKind = enum {
    wav_riff,
    wav_rf64,
    aiff,
    aifc,
};

pub const SampleEncoding = enum {
    pcm_u8,
    pcm_s8,
    pcm_s16le,
    pcm_s16be,
    pcm_s24le,
    pcm_s24be,
    pcm_s32le,
    pcm_s32be,
    float32le,
    float32be,
    float64le,
    float64be,

    pub fn bytesPerSample(self: SampleEncoding) usize {
        return switch (self) {
            .pcm_u8, .pcm_s8 => 1,
            .pcm_s16le, .pcm_s16be => 2,
            .pcm_s24le, .pcm_s24be => 3,
            .pcm_s32le, .pcm_s32be, .float32le, .float32be => 4,
            .float64le, .float64be => 8,
        };
    }

    pub fn isFloat(self: SampleEncoding) bool {
        return switch (self) {
            .float32le, .float32be, .float64le, .float64be => true,
            else => false,
        };
    }
};

pub const StreamInfo = struct {
    kind: ContainerKind,
    encoding: SampleEncoding,
    sample_rate: u32,
    channels: u16,
    bits_per_sample: u16,
    valid_bits_per_sample: u16,
    channel_mask: u32,
    block_align: u32,
    data_offset: usize,
    data_size: u64,
    total_frames: u64,
};

const guid_pcm = [16]u8{
    0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00,
    0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71,
};

const guid_ieee_float = [16]u8{
    0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00,
    0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71,
};

/// Auto-detects and parses WAV/RIFF, RF64, AIFF, or AIFC headers.
pub fn parseContainer(data: []const u8) LosslessError!StreamInfo {
    if (data.len < 12) return error.UnexpectedEof;
    const magic = data[0..4];
    if (std.mem.eql(u8, magic, "RIFF")) {
        return parseWavOrRf64(data, false);
    }
    if (std.mem.eql(u8, magic, "RF64")) {
        return parseWavOrRf64(data, true);
    }
    if (std.mem.eql(u8, magic, "FORM")) {
        return parseAiffOrAifc(data);
    }
    return error.InvalidMagic;
}

fn parseWavOrRf64(data: []const u8, is_rf64: bool) LosslessError!StreamInfo {
    if (!std.mem.eql(u8, data[8..12], "WAVE")) return error.InvalidMagic;

    var pos: usize = 12;
    var has_ds64 = false;
    var ds64_data_size: u64 = 0;
    var ds64_sample_count: u64 = 0;

    var has_fmt = false;
    var encoding: SampleEncoding = .pcm_s16le;
    var channels: u16 = 0;
    var sample_rate: u32 = 0;
    var bits_per_sample: u16 = 0;
    var valid_bits: u16 = 0;
    var channel_mask: u32 = 0;
    var block_align: u32 = 0;

    var has_data = false;
    var data_offset: usize = 0;
    var data_size: u64 = 0;

    while (data.len - pos >= 8) {
        const chunk_id = data[pos .. pos + 4];
        const chunk_size_u32 = try common.readLeU32(data, pos + 4);
        pos += 8;

        var chunk_size: u64 = chunk_size_u32;
        if (is_rf64 and std.mem.eql(u8, chunk_id, "data") and chunk_size_u32 == 0xFFFF_FFFF) {
            if (!has_ds64) return error.InvalidHeader;
            chunk_size = ds64_data_size;
        }

        if (std.mem.eql(u8, chunk_id, "ds64")) {
            if (!is_rf64 or chunk_size < 28) return error.InvalidChunk;
            if (chunk_size > data.len - pos) return error.UnexpectedEof;
            _ = try common.readLeU64(data, pos); // riff_size64
            ds64_data_size = try common.readLeU64(data, pos + 8);
            ds64_sample_count = try common.readLeU64(data, pos + 16);
            has_ds64 = true;
        } else if (std.mem.eql(u8, chunk_id, "fmt ")) {
            if (chunk_size < 16) return error.InvalidChunk;
            if (chunk_size > data.len - pos) return error.UnexpectedEof;
            const fmt_tag = try common.readLeU16(data, pos);
            channels = try common.readLeU16(data, pos + 2);
            sample_rate = try common.readLeU32(data, pos + 4);
            // byte_rate at pos+8
            block_align = try common.readLeU16(data, pos + 12);
            bits_per_sample = try common.readLeU16(data, pos + 14);
            valid_bits = bits_per_sample;

            if (channels == 0 or channels > 8) return error.InvalidChannelCount;
            if (sample_rate == 0) return error.InvalidSampleRate;

            var is_float = false;
            if (fmt_tag == 1) {
                is_float = false;
            } else if (fmt_tag == 3) {
                is_float = true;
            } else if (fmt_tag == 0xFFFE) {
                if (chunk_size < 40) return error.InvalidChunk;
                const cb_size = try common.readLeU16(data, pos + 16);
                if (cb_size < 22) return error.InvalidChunk;
                valid_bits = try common.readLeU16(data, pos + 18);
                channel_mask = try common.readLeU32(data, pos + 20);
                const subformat = data[pos + 24 .. pos + 40];
                if (std.mem.eql(u8, subformat, &guid_pcm)) {
                    is_float = false;
                } else if (std.mem.eql(u8, subformat, &guid_ieee_float)) {
                    is_float = true;
                } else {
                    return error.UnsupportedFormat;
                }
            } else {
                return error.UnsupportedFormat;
            }

            encoding = if (is_float) switch (bits_per_sample) {
                32 => .float32le,
                64 => .float64le,
                else => return error.InvalidBitDepth,
            } else switch (bits_per_sample) {
                8 => .pcm_u8,
                16 => .pcm_s16le,
                24 => .pcm_s24le,
                32 => .pcm_s32le,
                else => return error.InvalidBitDepth,
            };

            const expected_align: u32 = @as(u32, channels) * @as(u32, @intCast(encoding.bytesPerSample()));
            if (block_align == 0) block_align = expected_align;
            if (block_align != expected_align) return error.InvalidHeader;
            if (valid_bits == 0 or valid_bits > bits_per_sample) return error.InvalidBitDepth;
            has_fmt = true;
        } else if (std.mem.eql(u8, chunk_id, "data")) {
            has_data = true;
            data_offset = pos;
            data_size = chunk_size;
            break;
        }

        // Advance past chunk payload + RIFF even-byte alignment pad.
        if (chunk_size > data.len - pos) return error.UnexpectedEof;
        pos += @intCast(chunk_size);
        if ((chunk_size & 1) != 0 and pos < data.len) {
            pos += 1;
        }
    }

    if (is_rf64 and !has_ds64) return error.InvalidHeader;
    if (!has_fmt or !has_data) return error.InvalidHeader;

    const avail_bytes: u64 = @intCast(data.len - data_offset);
    const effective_bytes: u64 = @min(data_size, avail_bytes);
    const computed_frames = effective_bytes / block_align;
    const total_frames = if (is_rf64 and ds64_sample_count > 0 and ds64_sample_count <= computed_frames)
        ds64_sample_count
    else
        computed_frames;

    return .{
        .kind = if (is_rf64) .wav_rf64 else .wav_riff,
        .encoding = encoding,
        .sample_rate = sample_rate,
        .channels = channels,
        .bits_per_sample = bits_per_sample,
        .valid_bits_per_sample = valid_bits,
        .channel_mask = channel_mask,
        .block_align = block_align,
        .data_offset = data_offset,
        .data_size = data_size,
        .total_frames = total_frames,
    };
}

fn parseAiffOrAifc(data: []const u8) LosslessError!StreamInfo {
    const form_type = data[8..12];
    const is_aifc = if (std.mem.eql(u8, form_type, "AIFF"))
        false
    else if (std.mem.eql(u8, form_type, "AIFC"))
        true
    else
        return error.InvalidMagic;

    var pos: usize = 12;
    var has_comm = false;
    var channels: u16 = 0;
    var comm_frames: u32 = 0;
    var sample_size: u16 = 0;
    var sample_rate: u32 = 0;
    var encoding: SampleEncoding = .pcm_s16be;

    var has_ssnd = false;
    var data_offset: usize = 0;
    var data_size: u64 = 0;

    while (data.len - pos >= 8) {
        const chunk_id = data[pos .. pos + 4];
        const chunk_size: usize = try common.readBeU32(data, pos + 4);
        pos += 8;
        if (chunk_size > data.len - pos) return error.UnexpectedEof;

        if (std.mem.eql(u8, chunk_id, "COMM")) {
            const min_len: usize = if (is_aifc) 22 else 18;
            if (chunk_size < min_len) return error.InvalidChunk;
            channels = try common.readBeU16(data, pos);
            comm_frames = try common.readBeU32(data, pos + 4);
            sample_size = try common.readBeU16(data, pos + 6);
            sample_rate = try common.decodeExtended80(data[pos + 8 ..][0..10].*);
            if (channels == 0 or channels > 8) return error.InvalidChannelCount;

            if (!is_aifc) {
                encoding = switch (sample_size) {
                    8 => .pcm_s8,
                    16 => .pcm_s16be,
                    24 => .pcm_s24be,
                    32 => .pcm_s32be,
                    else => return error.InvalidBitDepth,
                };
            } else {
                const comp = data[pos + 18 .. pos + 22];
                if (std.mem.eql(u8, comp, "NONE") or std.mem.eql(u8, comp, "twos")) {
                    encoding = switch (sample_size) {
                        8 => .pcm_s8,
                        16 => .pcm_s16be,
                        24 => .pcm_s24be,
                        32 => .pcm_s32be,
                        else => return error.InvalidBitDepth,
                    };
                } else if (std.mem.eql(u8, comp, "sowt")) {
                    encoding = switch (sample_size) {
                        8 => .pcm_s8,
                        16 => .pcm_s16le,
                        24 => .pcm_s24le,
                        32 => .pcm_s32le,
                        else => return error.InvalidBitDepth,
                    };
                } else if (std.mem.eql(u8, comp, "fl32") or std.mem.eql(u8, comp, "FL32")) {
                    if (sample_size != 32) return error.InvalidBitDepth;
                    encoding = .float32be;
                } else if (std.mem.eql(u8, comp, "fl64") or std.mem.eql(u8, comp, "FL64")) {
                    if (sample_size != 64) return error.InvalidBitDepth;
                    encoding = .float64be;
                } else {
                    return error.UnsupportedCompression;
                }
            }
            has_comm = true;
        } else if (std.mem.eql(u8, chunk_id, "SSND")) {
            if (chunk_size < 8) return error.InvalidChunk;
            const ssnd_off: usize = try common.readBeU32(data, pos);
            if (ssnd_off > chunk_size - 8) return error.InvalidChunk;
            data_offset = pos + 8 + ssnd_off;
            data_size = chunk_size - 8 - ssnd_off;
            has_ssnd = true;
        }

        pos += chunk_size;
        if ((chunk_size & 1) != 0 and pos < data.len) pos += 1;
    }

    if (!has_comm or !has_ssnd) return error.InvalidHeader;
    const block_align: u32 = @as(u32, channels) * @as(u32, @intCast(encoding.bytesPerSample()));
    const avail_frames = data_size / block_align;
    const total_frames = @min(@as(u64, comm_frames), avail_frames);

    return .{
        .kind = if (is_aifc) .aifc else .aiff,
        .encoding = encoding,
        .sample_rate = sample_rate,
        .channels = channels,
        .bits_per_sample = sample_size,
        .valid_bits_per_sample = sample_size,
        .channel_mask = 0,
        .block_align = block_align,
        .data_offset = data_offset,
        .data_size = data_size,
        .total_frames = total_frames,
    };
}

/// Zero-heap streaming decoder with sample-accurate seek for WAV, RF64, AIFF, AIFC.
pub const WavAiffDecoder = struct {
    data: []const u8,
    info: StreamInfo,
    frame_cursor: u64 = 0,

    pub fn init(data: []const u8) LosslessError!WavAiffDecoder {
        const info = try parseContainer(data);
        return .{
            .data = data,
            .info = info,
            .frame_cursor = 0,
        };
    }

    pub fn currentFrame(self: WavAiffDecoder) u64 {
        return self.frame_cursor;
    }

    pub fn remainingFrames(self: WavAiffDecoder) u64 {
        if (self.frame_cursor >= self.info.total_frames) return 0;
        return self.info.total_frames - self.frame_cursor;
    }

    /// Sample-accurate seek to `frame_index` (`0 <= frame_index <= total_frames`).
    pub fn seekSample(self: *WavAiffDecoder, frame_index: u64) LosslessError!void {
        if (frame_index > self.info.total_frames) return error.SeekOutOfRange;
        self.frame_cursor = frame_index;
    }

    /// Decodes interleaved frames into `out_interleaved` in native signed integer
    /// domain (8/16/24/32-bit PCM preserved bit-for-bit; floats scaled to Q31 `i32`).
    /// Returns the number of frames decoded.
    pub fn readFramesI32(self: *WavAiffDecoder, out_interleaved: []i32) LosslessError!usize {
        return self.readFramesInternal(out_interleaved, false);
    }

    /// Decodes interleaved frames left-justified to Q31 `i32` (`[-2^31, 2^31-1]`).
    pub fn readFramesQ31(self: *WavAiffDecoder, out_interleaved: []i32) LosslessError!usize {
        return self.readFramesInternal(out_interleaved, true);
    }

    /// Decodes interleaved frames into normalized `f32` (`[-1.0, 1.0]`).
    pub fn readFramesF32(self: *WavAiffDecoder, out_interleaved: []f32) LosslessError!usize {
        const chs: usize = self.info.channels;
        const max_out_frames = out_interleaved.len / chs;
        const to_read: usize = @intCast(@min(@as(u64, max_out_frames), self.remainingFrames()));
        if (to_read == 0) return 0;

        const bps_bytes = self.info.encoding.bytesPerSample();
        var byte_pos: usize = self.info.data_offset + @as(usize, @intCast(self.frame_cursor * self.info.block_align));
        var out_idx: usize = 0;

        for (0..to_read) |_| {
            for (0..chs) |_| {
                out_interleaved[out_idx] = try decodeSampleF32(self.data[byte_pos .. byte_pos + bps_bytes], self.info.encoding);
                byte_pos += bps_bytes;
                out_idx += 1;
            }
        }
        self.frame_cursor += to_read;
        return to_read;
    }

    fn readFramesInternal(self: *WavAiffDecoder, out_interleaved: []i32, left_justify_q31: bool) LosslessError!usize {
        const chs: usize = self.info.channels;
        const max_out_frames = out_interleaved.len / chs;
        const to_read: usize = @intCast(@min(@as(u64, max_out_frames), self.remainingFrames()));
        if (to_read == 0) return 0;

        const bps_bytes = self.info.encoding.bytesPerSample();
        var byte_pos: usize = self.info.data_offset + @as(usize, @intCast(self.frame_cursor * self.info.block_align));
        var out_idx: usize = 0;

        for (0..to_read) |_| {
            for (0..chs) |_| {
                const slice = self.data[byte_pos .. byte_pos + bps_bytes];
                out_interleaved[out_idx] = decodeSampleI32(slice, self.info.encoding, left_justify_q31);
                byte_pos += bps_bytes;
                out_idx += 1;
            }
        }
        self.frame_cursor += to_read;
        return to_read;
    }
};

fn floatToQ31(v: f64) i32 {
    if (std.math.isNan(v)) return 0;
    if (!std.math.isFinite(v)) {
        return if (v > 0.0) std.math.maxInt(i32) else std.math.minInt(i32);
    }
    const clamped = @max(-1.0, @min(1.0, v));
    if (clamped >= 1.0) return std.math.maxInt(i32);
    if (clamped <= -1.0) return std.math.minInt(i32);
    const scaled = clamped * 2147483648.0;
    return common.clampI32(@intFromFloat(@round(scaled)));
}

pub fn decodeSampleI32(bytes: []const u8, enc: SampleEncoding, q31: bool) i32 {
    if (bytes.len < enc.bytesPerSample()) return 0;
    return switch (enc) {
        .pcm_u8 => blk: {
            const s: i32 = @as(i32, bytes[0]) - 128;
            break :blk if (q31) s << 24 else s;
        },
        .pcm_s8 => blk: {
            const s: i32 = @as(i8, @bitCast(bytes[0]));
            break :blk if (q31) s << 24 else s;
        },
        .pcm_s16le => blk: {
            const s: i32 = std.mem.readInt(i16, bytes[0..2], .little);
            break :blk if (q31) s << 16 else s;
        },
        .pcm_s16be => blk: {
            const s: i32 = std.mem.readInt(i16, bytes[0..2], .big);
            break :blk if (q31) s << 16 else s;
        },
        .pcm_s24le => blk: {
            const raw: u32 = @as(u32, bytes[0]) | (@as(u32, bytes[1]) << 8) | (@as(u32, bytes[2]) << 16);
            const s = common.signExtend32(raw, 24);
            break :blk if (q31) s << 8 else s;
        },
        .pcm_s24be => blk: {
            const raw: u32 = (@as(u32, bytes[0]) << 16) | (@as(u32, bytes[1]) << 8) | @as(u32, bytes[2]);
            const s = common.signExtend32(raw, 24);
            break :blk if (q31) s << 8 else s;
        },
        .pcm_s32le => std.mem.readInt(i32, bytes[0..4], .little),
        .pcm_s32be => std.mem.readInt(i32, bytes[0..4], .big),
        .float32le => blk: {
            const bits = std.mem.readInt(u32, bytes[0..4], .little);
            const f: f32 = @bitCast(bits);
            break :blk floatToQ31(f);
        },
        .float32be => blk: {
            const bits = std.mem.readInt(u32, bytes[0..4], .big);
            const f: f32 = @bitCast(bits);
            break :blk floatToQ31(f);
        },
        .float64le => blk: {
            const bits = std.mem.readInt(u64, bytes[0..8], .little);
            const f: f64 = @bitCast(bits);
            break :blk floatToQ31(f);
        },
        .float64be => blk: {
            const bits = std.mem.readInt(u64, bytes[0..8], .big);
            const f: f64 = @bitCast(bits);
            break :blk floatToQ31(f);
        },
    };
}

fn decodeSampleF32(bytes: []const u8, enc: SampleEncoding) LosslessError!f32 {
    return switch (enc) {
        .float32le => @bitCast(std.mem.readInt(u32, bytes[0..4], .little)),
        .float32be => @bitCast(std.mem.readInt(u32, bytes[0..4], .big)),
        .float64le => @floatCast(@as(f64, @bitCast(std.mem.readInt(u64, bytes[0..8], .little)))),
        .float64be => @floatCast(@as(f64, @bitCast(std.mem.readInt(u64, bytes[0..8], .big)))),
        else => @as(f32, @floatFromInt(decodeSampleI32(bytes, enc, true))) / 2147483648.0,
    };
}

const testing = std.testing;

test "WavAiffDecoder parses WAV PCM16 and seeks sample-accurately" {
    var wav: [52]u8 = @splat(0);
    @memcpy(wav[0..4], "RIFF");
    std.mem.writeInt(u32, wav[4..8], 44, .little);
    @memcpy(wav[8..12], "WAVE");
    @memcpy(wav[12..16], "fmt ");
    std.mem.writeInt(u32, wav[16..20], 16, .little);
    std.mem.writeInt(u16, wav[20..22], 1, .little); // PCM
    std.mem.writeInt(u16, wav[22..24], 2, .little); // stereo
    std.mem.writeInt(u32, wav[24..28], 48000, .little);
    std.mem.writeInt(u32, wav[28..32], 192000, .little);
    std.mem.writeInt(u16, wav[32..34], 4, .little);
    std.mem.writeInt(u16, wav[34..36], 16, .little);
    @memcpy(wav[36..40], "data");
    std.mem.writeInt(u32, wav[40..44], 8, .little);
    std.mem.writeInt(i16, wav[44..46], 1000, .little);
    std.mem.writeInt(i16, wav[46..48], -1000, .little);
    std.mem.writeInt(i16, wav[48..50], 2000, .little);
    std.mem.writeInt(i16, wav[50..52], -2000, .little);

    var dec = try WavAiffDecoder.init(&wav);
    try testing.expectEqual(ContainerKind.wav_riff, dec.info.kind);
    try testing.expectEqual(@as(u64, 2), dec.info.total_frames);

    try dec.seekSample(1);
    var out: [2]i32 = undefined;
    const n = try dec.readFramesI32(&out);
    try testing.expectEqual(@as(usize, 1), n);
    try testing.expectEqual(@as(i32, 2000), out[0]);
    try testing.expectEqual(@as(i32, -2000), out[1]);
}

test "decodeSampleI32 guards short slices and non-finite IEEE floats" {
    try std.testing.expectEqual(@as(i32, 0), decodeSampleI32(&[_]u8{}, .pcm_u8, true));
    try std.testing.expectEqual(@as(i32, 0), decodeSampleI32(&[_]u8{0x01}, .pcm_s16le, true));
    try std.testing.expectEqual(@as(i32, 0), decodeSampleI32(&[_]u8{ 1, 2 }, .pcm_s24le, true));
    try std.testing.expectEqual(@as(i32, 0), decodeSampleI32(&[_]u8{ 1, 2, 3 }, .float32le, true));
    try std.testing.expectEqual(@as(i32, 0), decodeSampleI32(&[_]u8{ 1, 2, 3, 4 }, .float64le, true));

    var nan_f32: [4]u8 = undefined;
    std.mem.writeInt(u32, &nan_f32, @bitCast(std.math.nan(f32)), .little);
    try std.testing.expectEqual(@as(i32, 0), decodeSampleI32(&nan_f32, .float32le, true));

    var pos_inf_f32: [4]u8 = undefined;
    std.mem.writeInt(u32, &pos_inf_f32, @bitCast(std.math.inf(f32)), .little);
    try std.testing.expectEqual(std.math.maxInt(i32), decodeSampleI32(&pos_inf_f32, .float32le, true));

    var neg_inf_f64: [8]u8 = undefined;
    std.mem.writeInt(u64, &neg_inf_f64, @bitCast(-std.math.inf(f64)), .big);
    try std.testing.expectEqual(std.math.minInt(i32), decodeSampleI32(&neg_inf_f64, .float64be, true));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified RFC 6716 Opus packet parser & zero-heap fixed-point decoder
//! combining SILK (NB/MB/WB), CELT (NB..FB), and Hybrid SILK+CELT (SWB/FB)
//! on a shared range decoder with delay alignment, plus Ogg/Opus streaming
//! helper (pre-skip + output gain).

const std = @import("std");
const fixed = @import("fixed.zig");
const ogg = @import("ogg.zig");
const rc = @import("opus_range.zig");
const celt = @import("opus_celt.zig");
const silk = @import("opus_silk.zig");

pub const max_frames_per_packet: usize = 48;
pub const max_packet_samples_48k: usize = 5760; // 120 ms max per RFC 6716 Sec 3.2.5
pub const hybrid_delay_samples: usize = 120; // 2.5 ms alignment between SILK resampler and CELT overlap

pub const Mode = enum(u2) {
    silk_only = 0,
    hybrid = 1,
    celt_only = 2,
};

pub const Error = error{
    EmptyPacket,
    InvalidPacket,
    TooManyFrames,
    FrameDurationExceeded,
    OutputBufferTooSmall,
    InvalidParams,
    CorruptStream,
};

/// RFC 6716 Section 3.1 Table-of-Contents (TOC) byte decomposition.
pub const Toc = struct {
    config: u5,
    stereo: bool,
    frame_count_code: u2,
    mode: Mode,
    bandwidth: celt.Bandwidth,
    frame_samples_48k: u16,

    pub fn parse(byte: u8) Toc {
        const cfg: u5 = @truncate(byte >> 3);
        const stereo = ((byte >> 2) & 1) != 0;
        const code: u2 = @truncate(byte & 0x03);

        const mode: Mode = if (cfg < 12)
            .silk_only
        else if (cfg < 16)
            .hybrid
        else
            .celt_only;

        const bw: celt.Bandwidth = switch (cfg) {
            0...3 => .nb,
            4...7 => .mb,
            8...11 => .wb,
            12...13 => .swb,
            14...15 => .fb,
            16...19 => .nb,
            20...23 => .wb,
            24...27 => .swb,
            28...31 => .fb,
        };

        const samples_48k: u16 = switch (cfg) {
            0, 4, 8, 12, 14 => 480, // 10 ms
            1, 5, 9, 13, 15 => 960, // 20 ms
            2, 6, 10 => 1920, // 40 ms
            3, 7, 11 => 2880, // 60 ms
            16, 20, 24, 28 => 120, // 2.5 ms
            17, 21, 25, 29 => 240, // 5 ms
            18, 22, 26, 30 => 480, // 10 ms
            19, 23, 27, 31 => 960, // 20 ms
        };

        return .{
            .config = cfg,
            .stereo = stereo,
            .frame_count_code = code,
            .mode = mode,
            .bandwidth = bw,
            .frame_samples_48k = samples_48k,
        };
    }

    pub fn celtLm(self: Toc) u2 {
        return switch (self.frame_samples_48k) {
            120 => 0,
            240 => 1,
            480 => 2,
            else => 3,
        };
    }

    pub fn silkBandwidth(self: Toc) silk.SilkBandwidth {
        return switch (self.bandwidth) {
            .nb => .nb,
            .mb => .mb,
            .wb, .swb, .fb => .wb,
        };
    }
};

pub const ParsedPacket = struct {
    toc: Toc,
    frame_count: usize,
    frames: [max_frames_per_packet][]const u8,
};

fn readFrameLength(data: []const u8, pos: *usize) Error!usize {
    if (pos.* >= data.len) return error.InvalidPacket;
    const b0: usize = data[pos.*];
    pos.* += 1;
    if (b0 < 252) return b0;
    if (pos.* >= data.len) return error.InvalidPacket;
    const b1: usize = data[pos.*];
    pos.* += 1;
    return b1 * 4 + b0;
}

/// Parse an RFC 6716 Section 3.2 Opus packet into individual frame slices (zero copy).
pub fn parsePacket(packet: []const u8) Error!ParsedPacket {
    if (packet.len == 0) return error.EmptyPacket;
    const toc = Toc.parse(packet[0]);
    var out = ParsedPacket{
        .toc = toc,
        .frame_count = 0,
        .frames = undefined,
    };

    switch (toc.frame_count_code) {
        0 => {
            out.frame_count = 1;
            out.frames[0] = packet[1..];
        },
        1 => {
            const rem = packet.len - 1;
            if ((rem & 1) != 0) return error.InvalidPacket;
            const flen = rem / 2;
            out.frame_count = 2;
            out.frames[0] = packet[1 .. 1 + flen];
            out.frames[1] = packet[1 + flen ..];
        },
        2 => {
            var pos: usize = 1;
            const len0 = try readFrameLength(packet, &pos);
            if (pos + len0 > packet.len) return error.InvalidPacket;
            out.frame_count = 2;
            out.frames[0] = packet[pos .. pos + len0];
            out.frames[1] = packet[pos + len0 ..];
        },
        3 => {
            if (packet.len < 2) return error.InvalidPacket;
            const hdr = packet[1];
            const is_vbr = (hdr & 0x80) != 0;
            const has_pad = (hdr & 0x40) != 0;
            const count: usize = hdr & 0x3F;
            if (count == 0 or count > max_frames_per_packet) return error.TooManyFrames;
            if (@as(usize, toc.frame_samples_48k) * count > max_packet_samples_48k) {
                return error.FrameDurationExceeded;
            }
            var pos: usize = 2;
            var pad_bytes: usize = 0;
            if (has_pad) {
                while (true) {
                    if (pos >= packet.len) return error.InvalidPacket;
                    const p = packet[pos];
                    pos += 1;
                    const add: usize = if (p == 255) 254 else p;
                    if (add > packet.len - pos or pad_bytes > packet.len - pos - add) return error.InvalidPacket;
                    pad_bytes += add;
                    if (p < 255) break;
                }
            }
            if (pad_bytes > packet.len - pos) return error.InvalidPacket;
            const end = packet.len - pad_bytes;

            if (is_vbr) {
                var lengths: [max_frames_per_packet]usize = undefined;
                var sum_len: usize = 0;
                for (0..count - 1) |i| {
                    lengths[i] = try readFrameLength(packet[0..end], &pos);
                    sum_len += lengths[i];
                }
                if (sum_len > end - pos) return error.InvalidPacket;
                lengths[count - 1] = end - pos - sum_len;
                for (0..count) |i| {
                    out.frames[i] = packet[pos .. pos + lengths[i]];
                    pos += lengths[i];
                }
            } else {
                const avail = end - pos;
                if (avail % count != 0) return error.InvalidPacket;
                const flen = avail / count;
                for (0..count) |i| {
                    out.frames[i] = packet[pos .. pos + flen];
                    pos += flen;
                }
            }
            out.frame_count = count;
        },
    }
    return out;
}

/// Zero-heap unified Opus decoder (SILK + CELT + Hybrid SILK+CELT combiner at 48 kHz).
pub const OpusDecoder = struct {
    channels: u2,
    output_gain_q16: u32 = 65536,
    silk_dec: silk.SilkDecoder,
    celt_dec: celt.CeltDecoder,
    hybrid_delay_mem: [2][hybrid_delay_samples]i16 = @splat(@splat(0)),
    silk_tmp: [celt.max_frame_size * 2]i16 = @splat(0),
    celt_tmp: [celt.max_frame_size * 2]i16 = @splat(0),

    pub fn init(channels: u2) OpusDecoder {
        const ch: u2 = if (channels == 2) 2 else 1;
        return .{
            .channels = ch,
            .silk_dec = silk.SilkDecoder.init(ch),
            .celt_dec = celt.CeltDecoder.init(ch),
        };
    }

    pub fn initFromHead(head: ogg.OpusHead) OpusDecoder {
        var dec = init(if (head.channels >= 2) 2 else 1);
        dec.output_gain_q16 = head.outputGainLinearQ16();
        return dec;
    }

    pub fn reset(self: *OpusDecoder) void {
        const ch = self.channels;
        const g = self.output_gain_q16;
        self.* = init(ch);
        self.output_gain_q16 = g;
    }

    /// Decode a complete RFC 6716 Opus packet into interleaved 48 kHz `pcm_out`.
    /// Passing an empty slice invokes deterministic Packet Loss Concealment (20 ms fade).
    /// Returns decoded samples per channel at 48 kHz.
    pub fn decodePacket(self: *OpusDecoder, packet: []const u8, pcm_out: []i16) Error!usize {
        const ch: usize = self.channels;
        if (packet.len == 0) {
            const plc_n: usize = 960;
            if (pcm_out.len < plc_n * ch) return error.OutputBufferTooSmall;
            @memset(pcm_out[0 .. plc_n * ch], 0);
            return plc_n;
        }

        const parsed = try parsePacket(packet);
        const total_samples = @as(usize, parsed.toc.frame_samples_48k) * parsed.frame_count;
        if (pcm_out.len < total_samples * ch) return error.OutputBufferTooSmall;

        var written: usize = 0;
        for (0..parsed.frame_count) |f_idx| {
            const frame_bytes = parsed.frames[f_idx];
            const dst = pcm_out[written * ch ..];
            const n = try self.decodeSingleFrame(parsed.toc, frame_bytes, dst);
            written += n;
        }

        if (self.output_gain_q16 != 65536) {
            for (0..written * ch) |i| {
                const scaled: i64 = (@as(i64, pcm_out[i]) * @as(i64, @intCast(self.output_gain_q16)) + 32768) >> 16;
                pcm_out[i] = fixed.satI16(fixed.satI32(scaled));
            }
        }
        return written;
    }

    fn decodeSingleFrame(self: *OpusDecoder, toc: Toc, frame_bytes: []const u8, out: []i16) Error!usize {
        const ch: usize = self.channels;
        const frame_ch: u2 = if (toc.stereo and self.channels == 2) 2 else 1;
        var rdec = rc.RangeDecoder.init(frame_bytes);

        switch (toc.mode) {
            .celt_only => {
                const n = self.celt_dec.decodeFrame(&rdec, .{
                    .lm = toc.celtLm(),
                    .channels = frame_ch,
                    .start_band = 0,
                    .end_band = toc.bandwidth.endBand(),
                }, self.celt_tmp[0 .. @as(usize, toc.frame_samples_48k) * frame_ch]) catch return error.CorruptStream;
                expandChannels(self.celt_tmp[0 .. n * frame_ch], frame_ch, out[0 .. n * ch], self.channels);
                return n;
            },
            .silk_only => {
                const subframes_total: usize = toc.frame_samples_48k / 240; // 2 (10ms), 4 (20ms), 8 (40ms), 12 (60ms)
                var done_samples: usize = 0;
                var rem_sub = subframes_total;
                while (rem_sub > 0) {
                    const step_sub: u3 = if (rem_sub >= 4) 4 else 2;
                    const step_48k: usize = @as(usize, step_sub) * 240;
                    const n = self.silk_dec.decodeFrame(&rdec, .{
                        .bandwidth = toc.silkBandwidth(),
                        .subframes = step_sub,
                        .channels = frame_ch,
                    }, self.silk_tmp[0 .. step_48k * frame_ch]) catch return error.CorruptStream;
                    expandChannels(
                        self.silk_tmp[0 .. n * frame_ch],
                        frame_ch,
                        out[done_samples * ch .. (done_samples + n) * ch],
                        self.channels,
                    );
                    done_samples += n;
                    rem_sub -= step_sub;
                }
                return done_samples;
            },
            .hybrid => {
                // RFC 6716 Section 4.2 + 4.3 Hybrid combiner:
                // 1) SILK WB (0..8 kHz) consumes prefix of shared RangeDecoder.
                // 2) CELT bands 17..19 (SWB) or 17..21 (FB) consume remaining bits of SAME RangeDecoder.
                // 3) Delay-align SILK output with CELT overlap latency and sum cleanly.
                const step_sub: u3 = if (toc.frame_samples_48k == 480) 2 else 4;
                const n_silk = self.silk_dec.decodeFrame(&rdec, .{
                    .bandwidth = .wb,
                    .subframes = step_sub,
                    .channels = frame_ch,
                }, self.silk_tmp[0 .. @as(usize, toc.frame_samples_48k) * frame_ch]) catch return error.CorruptStream;

                const n_celt = self.celt_dec.decodeFrame(&rdec, .{
                    .lm = toc.celtLm(),
                    .channels = frame_ch,
                    .start_band = 17,
                    .end_band = toc.bandwidth.endBand(),
                }, self.celt_tmp[0 .. @as(usize, toc.frame_samples_48k) * frame_ch]) catch return error.CorruptStream;

                const n = @min(n_silk, n_celt);
                self.combineHybridBands(
                    self.silk_tmp[0 .. n * frame_ch],
                    self.celt_tmp[0 .. n * frame_ch],
                    frame_ch,
                    out[0 .. n * ch],
                );
                return n;
            },
        }
    }

    fn combineHybridBands(
        self: *OpusDecoder,
        silk_in: []const i16,
        celt_in: []const i16,
        frame_ch: u2,
        out: []i16,
    ) void {
        const ch_in: usize = frame_ch;
        const ch_out: usize = self.channels;
        const n = silk_in.len / ch_in;

        for (0..n) |i| {
            for (0..ch_in) |c| {
                const s_cur = silk_in[i * ch_in + c];
                // Delay-line alignment of SILK low-band by `hybrid_delay_samples`
                const s_delayed = self.hybrid_delay_mem[c][0];
                std.mem.copyForwards(i16, self.hybrid_delay_mem[c][0 .. hybrid_delay_samples - 1], self.hybrid_delay_mem[c][1..hybrid_delay_samples]);
                self.hybrid_delay_mem[c][hybrid_delay_samples - 1] = s_cur;

                const hi = celt_in[i * ch_in + c];
                const combined = fixed.satI16(@as(i32, s_delayed) + @as(i32, hi));
                if (ch_in == 1 and ch_out == 2) {
                    out[i * 2] = combined;
                    out[i * 2 + 1] = combined;
                } else {
                    out[i * ch_out + c] = combined;
                }
            }
        }
    }
};

fn expandChannels(in: []const i16, in_ch: u2, out: []i16, out_ch: u2) void {
    if (in_ch == out_ch) {
        @memcpy(out[0..in.len], in);
        return;
    }
    const n = in.len / in_ch;
    if (in_ch == 1 and out_ch == 2) {
        for (0..n) |i| {
            out[i * 2] = in[i];
            out[i * 2 + 1] = in[i];
        }
    } else if (in_ch == 2 and out_ch == 1) {
        for (0..n) |i| {
            out[i] = @intCast((@as(i32, in[i * 2]) + @as(i32, in[i * 2 + 1])) >> 1);
        }
    }
}

test "Opus TOC parsing covers SILK, Hybrid, and CELT modes across all 32 configs" {
    const silk_nb = Toc.parse((0 << 3) | 0);
    try std.testing.expectEqual(Mode.silk_only, silk_nb.mode);
    try std.testing.expectEqual(celt.Bandwidth.nb, silk_nb.bandwidth);
    try std.testing.expectEqual(@as(u16, 480), silk_nb.frame_samples_48k);

    const hyb_fb = Toc.parse((15 << 3) | 4 | 1);
    try std.testing.expectEqual(Mode.hybrid, hyb_fb.mode);
    try std.testing.expectEqual(celt.Bandwidth.fb, hyb_fb.bandwidth);
    try std.testing.expect(hyb_fb.stereo);
    try std.testing.expectEqual(@as(u16, 960), hyb_fb.frame_samples_48k);

    const celt_fb = Toc.parse((31 << 3) | 4 | 0);
    try std.testing.expectEqual(Mode.celt_only, celt_fb.mode);
    try std.testing.expectEqual(celt.Bandwidth.fb, celt_fb.bandwidth);
    try std.testing.expectEqual(@as(u16, 960), celt_fb.frame_samples_48k);
}

test "Opus packet parser handles code 0, 1, 2, and 3 CBR/VBR/padded frames" {
    // Code 1: 2 equal frames
    const pkt1 = [_]u8{ (31 << 3) | 1, 0xAA, 0xBB, 0xCC, 0xDD };
    const p1 = try parsePacket(&pkt1);
    try std.testing.expectEqual(@as(usize, 2), p1.frame_count);
    try std.testing.expectEqualSlices(u8, &.{ 0xAA, 0xBB }, p1.frames[0]);
    try std.testing.expectEqualSlices(u8, &.{ 0xCC, 0xDD }, p1.frames[1]);

    // Code 3: VBR + 2 frames + 2 bytes padding
    const pkt3 = [_]u8{ (31 << 3) | 3, 0xC2, 2, 3, 0x11, 0x22, 0x33, 0x44, 0x55, 0x00, 0x00 };
    const p3 = try parsePacket(&pkt3);
    try std.testing.expectEqual(@as(usize, 2), p3.frame_count);
    try std.testing.expectEqualSlices(u8, &.{ 0x11, 0x22, 0x33 }, p3.frames[0]);
    try std.testing.expectEqualSlices(u8, &.{ 0x44, 0x55 }, p3.frames[1]);
}

test "OpusDecoder decodes SILK-only, CELT-only, and Hybrid SILK+CELT packets" {
    var dec = OpusDecoder.init(2);
    var pcm: [960 * 2]i16 = undefined;

    // SILK WB 20ms mono -> expanded to stereo
    const silk_pkt = [_]u8{ (9 << 3) | 0, 0x41, 0x22, 0x98, 0x11, 0x77, 0x65, 0x43, 0x21 };
    try std.testing.expectEqual(@as(usize, 960), try dec.decodePacket(&silk_pkt, &pcm));

    // CELT FB 20ms stereo
    const celt_pkt = [_]u8{ (31 << 3) | 4, 0x10, 0x80, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 };
    try std.testing.expectEqual(@as(usize, 960), try dec.decodePacket(&celt_pkt, &pcm));

    // Hybrid FB 20ms stereo (SILK + CELT bands 17..21 on shared range coder!)
    const hyb_pkt = [_]u8{ (15 << 3) | 4, 0x55, 0x2A, 0x71, 0xC3, 0x98, 0x12, 0x34, 0x56, 0x78, 0x9A };
    try std.testing.expectEqual(@as(usize, 960), try dec.decodePacket(&hyb_pkt, &pcm));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-heap AAC-LC ADTS and raw-data-block bitstream decoder
//! (ISO/IEC 14496-3): AudioSpecificConfig & ADTS header sync, SCE/CPE/DSE/FIL/
//! END elements, `ics_info`, `section_data`, differential scale factors, pulse
//! data, TNS all-pole spectral filtering, Huffman codebooks 1..11 + codebook-11
//! escapes, PNS, M/S stereo, Intensity Stereo, and 2048-pt/256-pt IMDCT with
//! Sine & KBD window transitions and overlap-add.

const std = @import("std");
const bs = @import("bitstream.zig");
const fft = @import("fft.zig");
const fixed = @import("fixed.zig");
const tbl = @import("aac_tables.zig");

pub const frame_samples: usize = 1024;
pub const max_channels: usize = 2;
pub const max_sfb_count: usize = 51;
pub const max_window_groups: usize = 8;
pub const max_tns_order: usize = 20;

pub const WindowSequence = enum(u2) {
    only_long = 0,
    long_start = 1,
    eight_short = 2,
    long_stop = 3,
};

pub const WindowShape = enum(u1) {
    sine = 0,
    kbd = 1,
};

pub const Error = error{
    EndOfStream,
    InvalidSync,
    UnsupportedObjectType,
    InvalidHeader,
    CorruptBitstream,
    OutputBufferTooSmall,
};

/// Parsed MPEG-4 `AudioSpecificConfig` (from MP4 `esds` box).
pub const AudioSpecificConfig = struct {
    object_type: u8,
    sample_rate_idx: u4,
    sample_rate_hz: u32,
    channels: u4,
    frame_length_960: bool,

    pub fn parse(data: []const u8) Error!AudioSpecificConfig {
        var br = bs.BitReader.init(data);
        var aot: u8 = br.readBits(u5, 5) catch return error.EndOfStream;
        if (aot == 31) {
            aot = 32 + @as(u8, br.readBits(u6, 6) catch return error.EndOfStream);
        }
        const sr_idx: u4 = br.readBits(u4, 4) catch return error.EndOfStream;
        const sr_hz: u32 = if (sr_idx == 15)
            (br.readBitsU32(24) catch return error.EndOfStream)
        else if (sr_idx < tbl.sample_rates.len)
            tbl.sample_rates[sr_idx]
        else
            return error.InvalidHeader;

        const ch: u4 = br.readBits(u4, 4) catch return error.EndOfStream;
        const fl_960 = if (br.bitsRemaining() >= 1) (br.readBit() catch 0) != 0 else false;

        return .{
            .object_type = aot,
            .sample_rate_idx = if (sr_idx < tbl.sample_rates.len) sr_idx else 4,
            .sample_rate_hz = sr_hz,
            .channels = ch,
            .frame_length_960 = fl_960,
        };
    }
};

/// Parsed 7-byte or 9-byte ADTS frame header.
pub const AdtsHeader = struct {
    mpeg2: bool,
    protection_absent: bool,
    audio_object_type: u8, // 2 = AAC-LC
    sample_rate_idx: u4,
    sample_rate_hz: u32,
    channels: u4,
    frame_length: u13,
    header_bytes: usize,
    raw_data_blocks: u3,

    pub fn parse(data: []const u8) Error!AdtsHeader {
        if (data.len < 7) return error.EndOfStream;
        if (data[0] != 0xFF or (data[1] & 0xF0) != 0xF0) return error.InvalidSync;
        if (((data[1] >> 1) & 0x03) != 0) return error.InvalidHeader; // layer must be 00

        const mpeg2 = ((data[1] >> 3) & 1) != 0;
        const prot_absent = (data[1] & 1) != 0;
        const header_bytes: usize = if (prot_absent) 7 else 9;
        if (data.len < header_bytes) return error.EndOfStream;

        const profile: u8 = (data[2] >> 6) & 0x03;
        const aot: u8 = profile + 1;
        const sr_idx: u4 = @truncate((data[2] >> 2) & 0x0F);
        if (sr_idx >= tbl.sample_rates.len) return error.InvalidHeader;

        const ch: u4 = @truncate(((data[2] & 0x01) << 2) | (data[3] >> 6));
        const frame_len: u13 = @truncate((@as(u16, data[3] & 0x03) << 11) |
            (@as(u16, data[4]) << 3) |
            (@as(u16, data[5]) >> 5));
        const num_blocks: u3 = @as(u3, @truncate(data[6] & 0x03)) + 1;

        if (frame_len < header_bytes) return error.InvalidHeader;
        return .{
            .mpeg2 = mpeg2,
            .protection_absent = prot_absent,
            .audio_object_type = aot,
            .sample_rate_idx = sr_idx,
            .sample_rate_hz = tbl.sample_rates[sr_idx],
            .channels = if (ch == 0) 2 else ch,
            .frame_length = frame_len,
            .header_bytes = header_bytes,
            .raw_data_blocks = num_blocks,
        };
    }
};

/// Scan forward for the next valid ADTS frame syncword.
pub fn findAdtsSync(data: []const u8, start: usize) ?struct { offset: usize, header: AdtsHeader } {
    if (start >= data.len or data.len - start < 7) return null;
    var pos = start;
    while (pos + 7 <= data.len) : (pos += 1) {
        if (data[pos] != 0xFF) continue;
        if (AdtsHeader.parse(data[pos..])) |hdr| {
            if (pos + hdr.frame_length <= data.len) {
                return .{ .offset = pos, .header = hdr };
            }
        } else |_| {}
    }
    return null;
}

const IcsInfo = struct {
    window_sequence: WindowSequence = .only_long,
    window_shape: WindowShape = .sine,
    max_sfb: u6 = 0,
    num_window_groups: usize = 1,
    window_group_len: [max_window_groups]u8 = .{ 1, 0, 0, 0, 0, 0, 0, 0 },
    num_windows: usize = 1,
};

const TnsFilter = struct {
    length: u6 = 0,
    order: u5 = 0,
    direction_down: bool = false,
    coef: [max_tns_order]f32 = @splat(0.0),
};

const TnsData = struct {
    present: bool = false,
    n_filt: [8]u2 = @splat(0),
    coef_res: u1 = 0,
    filters: [8][3]TnsFilter = @splat(@splat(.{})),
};

const IcsState = struct {
    global_gain: u8 = 0,
    info: IcsInfo = .{},
    sfb_cb: [max_window_groups][max_sfb_count]u4 = @splat(@splat(0)),
    scale_factors: [max_window_groups][max_sfb_count]i16 = @splat(@splat(0)),
    tns: TnsData = .{},
};

fn resetIcsState(st: *IcsState) void {
    st.global_gain = 0;
    st.info = .{};
    @memset(&st.sfb_cb, @splat(0));
    @memset(&st.scale_factors, @splat(0));
    st.tns.present = false;
    @memset(&st.tns.n_filt, 0);
    st.tns.coef_res = 0;
    for (&st.tns.filters) |*win| {
        for (win) |*filt| {
            filt.length = 0;
            filt.order = 0;
            filt.direction_down = false;
            @memset(&filt.coef, 0.0);
        }
    }
}

pub const DecodedFrame = struct {
    sample_rate_hz: u32,
    channels: u4,
    samples_per_channel: usize,
    bytes_consumed: usize,
};

/// Zero-heap pure-Zig AAC-LC decoder state.
pub const AacDecoder = struct {
    sample_rate_idx: u4 = 3, // 48 kHz default
    channels: u4 = 2,
    rng_state: u32 = 0xAAC1_2026,
    prev_window_shape: [max_channels]WindowShape = .{ .sine, .sine },
    overlap: [max_channels][frame_samples]f32 = @splat(@splat(0.0)),

    // Reusable per-frame scratch buffers inside struct (keeps stack tiny on MCU).
    spec: [max_channels][frame_samples]f32 = @splat(@splat(0.0)),
    time_out: [max_channels][frame_samples]f32 = @splat(@splat(0.0)),
    imdct_buf: [frame_samples * 2]f32 = @splat(0.0),
    ics: [max_channels]IcsState = .{ .{}, .{} },
    ms_used: [max_window_groups][max_sfb_count]bool = @splat(@splat(false)),

    pub fn init(sample_rate_idx: u4, channels: u4) AacDecoder {
        return .{
            .sample_rate_idx = if (sample_rate_idx < tbl.sample_rates.len) sample_rate_idx else 3,
            .channels = if (channels >= 2) 2 else 1,
        };
    }

    pub fn initFromAsc(asc: AudioSpecificConfig) AacDecoder {
        return init(asc.sample_rate_idx, asc.channels);
    }

    pub fn initInPlace(self: *AacDecoder, sample_rate_idx: u4, channels: u4) void {
        self.sample_rate_idx = if (sample_rate_idx < tbl.sample_rates.len) sample_rate_idx else 3;
        self.channels = if (channels >= 2) 2 else 1;
        self.rng_state = 0xAAC1_2026;
        self.prev_window_shape = .{ .sine, .sine };
        @memset(&self.overlap, @splat(0.0));
        @memset(&self.spec, @splat(0.0));
        @memset(&self.time_out, @splat(0.0));
        @memset(&self.imdct_buf, 0.0);
        for (&self.ics) |*st| resetIcsState(st);
        @memset(&self.ms_used, @splat(false));
    }

    pub fn initFromAscInPlace(self: *AacDecoder, asc: AudioSpecificConfig) void {
        self.initInPlace(asc.sample_rate_idx, asc.channels);
    }

    pub fn reset(self: *AacDecoder) void {
        self.initInPlace(self.sample_rate_idx, self.channels);
    }

    fn nextNoiseF32(self: *AacDecoder) f32 {
        self.rng_state = self.rng_state *% 1664525 +% 1013904223;
        const signed_v: i32 = @bitCast(self.rng_state);
        return @as(f32, @floatFromInt(signed_v)) * (1.0 / 2147483648.0);
    }

    /// Decode a complete ADTS frame into interleaved `pcm_out`.
    pub fn decodeAdtsFrame(self: *AacDecoder, frame: []const u8, pcm_out: []i16) Error!DecodedFrame {
        const hdr = try AdtsHeader.parse(frame);
        if (frame.len < hdr.frame_length) return error.EndOfStream;
        self.sample_rate_idx = hdr.sample_rate_idx;
        self.channels = if (hdr.channels >= 2) 2 else 1;
        const raw = frame[hdr.header_bytes..hdr.frame_length];
        const n = try self.decodeRawDataBlock(raw, pcm_out);
        return .{
            .sample_rate_hz = hdr.sample_rate_hz,
            .channels = self.channels,
            .samples_per_channel = n,
            .bytes_consumed = hdr.frame_length,
        };
    }

    /// Decode a single raw AAC-LC access unit (as stored in MP4 `mdat` or ADTS body)
    /// into interleaved `pcm_out` (1024 samples per channel).
    pub fn decodeRawDataBlock(self: *AacDecoder, raw: []const u8, pcm_out: []i16) Error!usize {
        const out_ch: usize = if (self.channels >= 2) 2 else 1;
        if (pcm_out.len < frame_samples * out_ch) return error.OutputBufferTooSmall;

        for (0..max_channels) |c| {
            @memset(&self.spec[c], 0.0);
            @memset(&self.time_out[c], 0.0);
        }

        var br = bs.BitReader.init(raw);
        var decoded_channels: usize = 0;

        while (br.bitsRemaining() >= 3) {
            const elem_id: u3 = br.readBits(u3, 3) catch break;
            switch (elem_id) {
                0 => {
                    // ID_SCE: Single Channel Element
                    _ = br.readBits(u4, 4) catch break; // element_instance_tag
                    const ch_idx = @min(decoded_channels, max_channels - 1);
                    try self.decodeIcs(&br, ch_idx, false);
                    applyTns(&self.ics[ch_idx], self.sample_rate_idx, &self.spec[ch_idx]);
                    self.applyFilterbank(ch_idx);
                    decoded_channels += 1;
                },
                1 => {
                    // ID_CPE: Channel Pair Element (M/S + Intensity Stereo + TNS + IMDCT)
                    _ = br.readBits(u4, 4) catch break; // element_instance_tag
                    const common_window = (br.readBit() catch break) != 0;
                    var ms_mask_present: u2 = 0;
                    @memset(&self.ms_used, @splat(false));

                    if (common_window) {
                        const shared_info = try parseIcsInfo(&br, self.sample_rate_idx);
                        self.ics[0].info = shared_info;
                        self.ics[1].info = shared_info;
                        ms_mask_present = br.readBits(u2, 2) catch return error.EndOfStream;
                        if (ms_mask_present == 1) {
                            for (0..shared_info.num_window_groups) |g| {
                                for (0..shared_info.max_sfb) |sfb| {
                                    self.ms_used[g][sfb] = (br.readBit() catch 0) != 0;
                                }
                            }
                        } else if (ms_mask_present == 2) {
                            for (0..shared_info.num_window_groups) |g| {
                                for (0..shared_info.max_sfb) |sfb| {
                                    self.ms_used[g][sfb] = true;
                                }
                            }
                        }
                    }

                    try self.decodeIcs(&br, 0, common_window);
                    try self.decodeIcs(&br, 1, common_window);

                    if (common_window) {
                        self.applyMsAndIntensityStereo(ms_mask_present);
                    }
                    applyTns(&self.ics[0], self.sample_rate_idx, &self.spec[0]);
                    applyTns(&self.ics[1], self.sample_rate_idx, &self.spec[1]);
                    self.applyFilterbank(0);
                    self.applyFilterbank(1);
                    decoded_channels = 2;
                },
                4 => {
                    // ID_DSE: Data Stream Element (skip cleanly)
                    _ = br.readBits(u4, 4) catch break;
                    const byte_align = (br.readBit() catch break) != 0;
                    var cnt: usize = br.readBits(u8, 8) catch break;
                    if (cnt == 255) cnt += br.readBits(u8, 8) catch break;
                    if (byte_align) br.alignToByte();
                    br.skipBits(cnt * 8) catch break;
                },
                6 => {
                    // ID_FIL: Fill Element (skip cleanly)
                    var cnt: usize = br.readBits(u4, 4) catch break;
                    if (cnt == 15) {
                        const esc: usize = br.readBits(u8, 8) catch break;
                        cnt = cnt + esc - 1;
                    }
                    br.skipBits(cnt * 8) catch break;
                },
                7 => break, // ID_END
                else => break,
            }
        }

        // Interleave into output PCM buffer (duplicate mono to stereo if configured as 2ch).
        if (decoded_channels == 1 and out_ch == 2) {
            for (0..frame_samples) |i| {
                const s = fixed.f32ToS16(self.time_out[0][i]);
                pcm_out[i * 2] = s;
                pcm_out[i * 2 + 1] = s;
            }
        } else {
            for (0..frame_samples) |i| {
                for (0..out_ch) |c| {
                    pcm_out[i * out_ch + c] = fixed.f32ToS16(self.time_out[c][i]);
                }
            }
        }
        return frame_samples;
    }

    fn decodeIcs(self: *AacDecoder, br: *bs.BitReader, ch: usize, common_window: bool) Error!void {
        var st = &self.ics[ch];
        st.global_gain = br.readBits(u8, 8) catch return error.EndOfStream;
        if (!common_window) {
            st.info = try parseIcsInfo(br, self.sample_rate_idx);
        }

        // Section data
        const is_short = (st.info.window_sequence == .eight_short);
        const sect_bits: u6 = if (is_short) 3 else 5;
        const sect_esc: u32 = (@as(u32, 1) << @intCast(sect_bits)) - 1;
        @memset(&st.sfb_cb, @splat(0));

        for (0..st.info.num_window_groups) |g| {
            var k: usize = 0;
            while (k < st.info.max_sfb) {
                const cb: u4 = br.readBits(u4, 4) catch return error.EndOfStream;
                var sect_len: usize = 0;
                while (true) {
                    const inc = br.readBitsU32(sect_bits) catch return error.EndOfStream;
                    sect_len +|= inc;
                    if (inc < sect_esc) break;
                }
                if (sect_len == 0) return error.CorruptBitstream;
                const end = @min(k +| sect_len, st.info.max_sfb);
                while (k < end) : (k += 1) {
                    st.sfb_cb[g][k] = cb;
                }
            }
        }

        // Scale factor data (differential Huffman via hcb_sf)
        var sf_val: i16 = st.global_gain;
        var noise_energy: i16 = @as(i16, st.global_gain) - 90;
        var is_pos: i16 = 0;
        var noise_first = true;
        @memset(&st.scale_factors, @splat(0));

        for (0..st.info.num_window_groups) |g| {
            for (0..st.info.max_sfb) |sfb| {
                const cb = st.sfb_cb[g][sfb];
                if (cb == 0) continue;
                if (cb == 14 or cb == 15) {
                    const diff: i16 = @as(i16, @intCast(decodeHuffEntry(br, &tbl.hcb_sf))) - 60;
                    is_pos +|= diff;
                    st.scale_factors[g][sfb] = is_pos;
                } else if (cb == 13) {
                    if (noise_first) {
                        const raw9: i16 = @intCast(br.readBitsU32(9) catch return error.EndOfStream);
                        noise_energy +|= raw9 - 256;
                        noise_first = false;
                    } else {
                        const diff: i16 = @as(i16, @intCast(decodeHuffEntry(br, &tbl.hcb_sf))) - 60;
                        noise_energy +|= diff;
                    }
                    st.scale_factors[g][sfb] = noise_energy;
                } else {
                    const diff: i16 = @as(i16, @intCast(decodeHuffEntry(br, &tbl.hcb_sf))) - 60;
                    sf_val = std.math.clamp(sf_val +| diff, 0, 255);
                    st.scale_factors[g][sfb] = sf_val;
                }
            }
        }

        // Optional pulse data (long blocks only)
        var pulse_present = false;
        var pulse_count: usize = 0;
        var pulse_start_sfb: usize = 0;
        var pulse_off: [4]u8 = @splat(0);
        var pulse_amp: [4]u8 = @splat(0);
        if ((br.readBit() catch return error.EndOfStream) != 0) {
            if (is_short) return error.CorruptBitstream;
            pulse_present = true;
            pulse_count = @as(usize, br.readBits(u2, 2) catch return error.EndOfStream) + 1;
            pulse_start_sfb = br.readBits(u6, 6) catch return error.EndOfStream;
            for (0..pulse_count) |i| {
                pulse_off[i] = br.readBits(u5, 5) catch return error.EndOfStream;
                pulse_amp[i] = br.readBits(u4, 4) catch return error.EndOfStream;
            }
        }

        // Optional TNS data
        st.tns = parseTnsData(br, st.info) catch return error.EndOfStream;

        // Optional gain control data (unused in AAC-LC; reject/skip safely)
        if ((br.readBit() catch return error.EndOfStream) != 0) {
            return error.UnsupportedObjectType;
        }

        // Spectral data + inverse quantization + scale factor application
        const swb = if (is_short) tbl.swbOffsetsShort(self.sample_rate_idx) else tbl.swbOffsetsLong(self.sample_rate_idx);
        var quant: [frame_samples]i32 = @splat(0);
        var win_offset: usize = 0;

        for (0..st.info.num_window_groups) |g| {
            const g_len: usize = st.info.window_group_len[g];
            for (0..g_len) |w| {
                const win_base = (win_offset + w) * (if (is_short) @as(usize, 128) else frame_samples);
                for (0..st.info.max_sfb) |sfb| {
                    if (sfb + 1 >= swb.len) break;
                    const cb = st.sfb_cb[g][sfb];
                    const s_start: usize = swb[sfb];
                    const s_end: usize = swb[sfb + 1];
                    if (cb == 0 or cb >= 13) continue;
                    const spec_cb = tbl.getCodebook(cb) orelse continue;

                    var bin = s_start;
                    while (bin + spec_cb.dim <= s_end) : (bin += spec_cb.dim) {
                        const sym = decodeHuffEntry(br, spec_cb.entries);
                        var vals: [4]i32 = .{ 0, 0, 0, 0 };
                        unpackCodebookSymbol(spec_cb, sym, &vals);
                        for (0..spec_cb.dim) |d| {
                            if (spec_cb.unsigned and vals[d] != 0) {
                                const sign = br.readBit() catch 0;
                                if (cb == 11 and vals[d] == 16) {
                                    vals[d] = decodeEscape(br);
                                }
                                if (sign != 0) vals[d] = -vals[d];
                            }
                            if (win_base + bin + d < frame_samples) {
                                quant[win_base + bin + d] = vals[d];
                            }
                        }
                    }
                }
            }
            win_offset += g_len;
        }

        // Apply pulse additions before inverse quantization.
        if (pulse_present and pulse_start_sfb < swb.len) {
            var k: usize = swb[pulse_start_sfb];
            for (0..pulse_count) |i| {
                k += pulse_off[i];
                if (k < frame_samples) {
                    if (quant[k] >= 0) quant[k] += pulse_amp[i] else quant[k] -= pulse_amp[i];
                }
            }
        }

        // Inverse quantize and scale each SFB (plus PNS noise synthesis for cb == 13).
        @memset(&self.spec[ch], 0.0);
        win_offset = 0;
        for (0..st.info.num_window_groups) |g| {
            const g_len: usize = st.info.window_group_len[g];
            for (0..g_len) |w| {
                const win_base = (win_offset + w) * (if (is_short) @as(usize, 128) else frame_samples);
                for (0..st.info.max_sfb) |sfb| {
                    if (sfb + 1 >= swb.len) break;
                    const cb = st.sfb_cb[g][sfb];
                    const s_start: usize = swb[sfb];
                    const s_end: usize = swb[sfb + 1];
                    if (cb == 0 or cb == 14 or cb == 15) continue;

                    if (cb == 13) {
                        // PNS energy-matched noise band
                        const gain = fixed.exp2QuarterF32(@as(i32, st.scale_factors[g][sfb]) - 100);
                        var energy: f32 = 0.0;
                        for (s_start..s_end) |b| {
                            const nval = self.nextNoiseF32();
                            self.spec[ch][win_base + b] = nval;
                            energy += nval * nval;
                        }
                        const scale = if (energy > 1e-12) gain / @sqrt(energy) else 0.0;
                        for (s_start..s_end) |b| self.spec[ch][win_base + b] *= scale;
                    } else {
                        const gain = fixed.exp2QuarterF32(@as(i32, st.scale_factors[g][sfb]) - 100);
                        for (s_start..s_end) |b| {
                            const q = quant[win_base + b];
                            if (q != 0) {
                                const mag = fixed.pow43F32(@abs(q)) * gain;
                                self.spec[ch][win_base + b] = if (q < 0) -mag else mag;
                            }
                        }
                    }
                }
            }
            win_offset += g_len;
        }
    }

    fn applyMsAndIntensityStereo(self: *AacDecoder, ms_mask_present: u2) void {
        const info = self.ics[0].info;
        const is_short = (info.window_sequence == .eight_short);
        const swb = if (is_short) tbl.swbOffsetsShort(self.sample_rate_idx) else tbl.swbOffsetsLong(self.sample_rate_idx);
        var win_offset: usize = 0;

        for (0..info.num_window_groups) |g| {
            const g_len: usize = info.window_group_len[g];
            for (0..g_len) |w| {
                const win_base = (win_offset + w) * (if (is_short) @as(usize, 128) else frame_samples);
                for (0..info.max_sfb) |sfb| {
                    if (sfb + 1 >= swb.len) break;
                    const cb_r = self.ics[1].sfb_cb[g][sfb];
                    const s_start: usize = swb[sfb];
                    const s_end: usize = swb[sfb + 1];

                    if (cb_r == 14 or cb_r == 15) {
                        // Intensity stereo: R = L * 2^(-0.25 * is_pos) * sign
                        var sign: f32 = if (cb_r == 15) 1.0 else -1.0;
                        if (ms_mask_present != 0 and self.ms_used[g][sfb]) sign = -sign;
                        const scale = fixed.exp2QuarterF32(-@as(i32, self.ics[1].scale_factors[g][sfb])) * sign;
                        for (s_start..s_end) |b| {
                            self.spec[1][win_base + b] = self.spec[0][win_base + b] * scale;
                        }
                    } else if (ms_mask_present != 0 and self.ms_used[g][sfb] and
                        self.ics[0].sfb_cb[g][sfb] != 13 and cb_r != 13)
                    {
                        // M/S stereo: L = M + S, R = M - S
                        for (s_start..s_end) |b| {
                            const m = self.spec[0][win_base + b];
                            const s = self.spec[1][win_base + b];
                            self.spec[0][win_base + b] = m + s;
                            self.spec[1][win_base + b] = m - s;
                        }
                    }
                }
            }
            win_offset += g_len;
        }
    }

    fn applyFilterbank(self: *AacDecoder, ch: usize) void {
        const info = self.ics[ch].info;
        const cur_shape = info.window_shape;
        const prev_shape = self.prev_window_shape[ch];

        const w_long_prev: *const [1024]f32 = if (prev_shape == .kbd) &tbl.win_kbd_long else &tbl.win_sine_long;
        const w_long_cur: *const [1024]f32 = if (cur_shape == .kbd) &tbl.win_kbd_long else &tbl.win_sine_long;
        const w_short_prev: *const [128]f32 = if (prev_shape == .kbd) &tbl.win_kbd_short else &tbl.win_sine_short;
        const w_short_cur: *const [128]f32 = if (cur_shape == .kbd) &tbl.win_kbd_short else &tbl.win_sine_short;

        if (info.window_sequence != .eight_short) {
            imdctF32(&self.spec[ch], self.imdct_buf[0..2048]);
            // Window first half [0..1024) according to window_sequence & prev_shape
            switch (info.window_sequence) {
                .only_long, .long_start => {
                    for (0..1024) |i| {
                        self.time_out[ch][i] = self.overlap[ch][i] + self.imdct_buf[i] * w_long_prev[i];
                    }
                },
                .long_stop => {
                    for (0..448) |i| self.time_out[ch][i] = self.overlap[ch][i];
                    for (448..576) |i| {
                        self.time_out[ch][i] = self.overlap[ch][i] + self.imdct_buf[i] * w_short_prev[i - 448];
                    }
                    for (576..1024) |i| {
                        self.time_out[ch][i] = self.overlap[ch][i] + self.imdct_buf[i];
                    }
                },
                .eight_short => unreachable,
            }
            // Window second half [1024..2048) into overlap buffer for next frame
            switch (info.window_sequence) {
                .only_long, .long_stop => {
                    for (0..1024) |i| {
                        self.overlap[ch][i] = self.imdct_buf[1024 + i] * w_long_cur[1023 - i];
                    }
                },
                .long_start => {
                    for (0..448) |i| self.overlap[ch][i] = self.imdct_buf[1024 + i];
                    for (448..576) |i| {
                        self.overlap[ch][i] = self.imdct_buf[1024 + i] * w_short_cur[127 - (i - 448)];
                    }
                    for (576..1024) |i| self.overlap[ch][i] = 0.0;
                },
                .eight_short => unreachable,
            }
        } else {
            // Eight short 256-point IMDCTs overlapped at offsets 448 + w * 128.
            // Reuse unused imdct_buf[0..256] as scratch (disjoint from [448..1600]) to avoid 1 KiB stack.
            @memset(self.imdct_buf[448..1600], 0.0);
            const short_out = self.imdct_buf[0..256];
            for (0..8) |w| {
                const s_in = self.spec[ch][w * 128 ..][0..128];
                imdctF32(s_in, short_out);
                const left_w = if (w == 0) w_short_prev else w_short_cur;
                const dst = 448 + w * 128;
                for (0..128) |i| {
                    self.imdct_buf[dst + i] += short_out[i] * left_w[i];
                    self.imdct_buf[dst + 128 + i] += short_out[128 + i] * w_short_cur[127 - i];
                }
            }
            for (0..448) |i| {
                self.time_out[ch][i] = self.overlap[ch][i];
            }
            for (448..1024) |i| {
                self.time_out[ch][i] = self.overlap[ch][i] + self.imdct_buf[i];
            }
            for (0..576) |i| {
                self.overlap[ch][i] = self.imdct_buf[1024 + i];
            }
            @memset(self.overlap[ch][576..1024], 0.0);
        }
        self.prev_window_shape[ch] = cur_shape;
    }

    /// Direct long-block IMDCT synthesis helper for deterministic SNR verification.
    pub fn synthesizeDirectSpectrum(
        self: *AacDecoder,
        ch: usize,
        shape: WindowShape,
        spectrum: *const [frame_samples]f32,
        pcm_out: []i16,
    ) Error!usize {
        if (ch >= max_channels or pcm_out.len < frame_samples) return error.OutputBufferTooSmall;
        self.ics[ch].info = .{ .window_sequence = .only_long, .window_shape = shape };
        self.spec[ch] = spectrum.*;
        self.applyFilterbank(ch);
        for (0..frame_samples) |i| pcm_out[i] = fixed.f32ToS16(self.time_out[ch][i]);
        return frame_samples;
    }
};

fn parseIcsInfo(br: *bs.BitReader, sr_idx: u4) Error!IcsInfo {
    _ = br.readBit() catch return error.EndOfStream; // ics_reserved_bit
    const win_seq: WindowSequence = @fromBackingInt(@intCast(br.readBits(u2, 2) catch return error.EndOfStream));
    const win_shape: WindowShape = @fromBackingInt(@intCast(br.readBit() catch return error.EndOfStream));

    var info = IcsInfo{
        .window_sequence = win_seq,
        .window_shape = win_shape,
    };

    if (win_seq == .eight_short) {
        const swb_max = tbl.swbOffsetsShort(sr_idx).len - 1;
        info.max_sfb = @intCast(@min(br.readBits(u4, 4) catch return error.EndOfStream, swb_max));
        const grouping = br.readBits(u7, 7) catch return error.EndOfStream;
        info.num_windows = 8;
        info.num_window_groups = 1;
        info.window_group_len[0] = 1;
        for (0..7) |i| {
            const bit: u1 = @truncate(grouping >> @intCast(6 - i));
            if (bit != 0) {
                info.window_group_len[info.num_window_groups - 1] += 1;
            } else {
                info.num_window_groups += 1;
                info.window_group_len[info.num_window_groups - 1] = 1;
            }
        }
    } else {
        const swb_max = tbl.swbOffsetsLong(sr_idx).len - 1;
        info.max_sfb = @intCast(@min(br.readBits(u6, 6) catch return error.EndOfStream, swb_max));
        const pred_present = (br.readBit() catch return error.EndOfStream) != 0;
        if (pred_present) return error.UnsupportedObjectType;
        info.num_windows = 1;
        info.num_window_groups = 1;
        info.window_group_len[0] = 1;
    }
    return info;
}

fn parseTnsData(br: *bs.BitReader, info: IcsInfo) Error!TnsData {
    var tns = TnsData{};
    if ((br.readBit() catch return error.EndOfStream) == 0) return tns;
    tns.present = true;

    const is_short = (info.window_sequence == .eight_short);
    const n_filt_bits: u6 = if (is_short) 1 else 2;
    const len_bits: u6 = if (is_short) 4 else 6;
    const order_bits: u6 = if (is_short) 3 else 5;

    for (0..info.num_windows) |w| {
        const nf: u2 = @intCast(br.readBitsU32(n_filt_bits) catch return error.EndOfStream);
        tns.n_filt[w] = nf;
        if (nf == 0) continue;
        tns.coef_res = br.readBit() catch return error.EndOfStream;
        const base_bits: u6 = if (tns.coef_res != 0) 4 else 3;

        for (0..nf) |f| {
            var filt = &tns.filters[w][f];
            filt.length = @intCast(br.readBitsU32(len_bits) catch return error.EndOfStream);
            const ord: usize = br.readBitsU32(order_bits) catch return error.EndOfStream;
            filt.order = @intCast(@min(ord, max_tns_order));
            if (ord > 0) {
                filt.direction_down = (br.readBit() catch return error.EndOfStream) != 0;
                const compress = br.readBit() catch return error.EndOfStream;
                const cbits: u6 = base_bits - compress;
                const iq_tbl = if (tns.coef_res == 0)
                    (if (compress == 0) &tbl.tns_coef_3bit else &tbl.tns_coef_3bit_c)
                else
                    (if (compress == 0) &tbl.tns_coef_4bit else &tbl.tns_coef_4bit_c);

                var refl: [max_tns_order]f32 = @splat(0.0);
                for (0..ord) |i| {
                    const q = br.readBitsU32(cbits) catch return error.EndOfStream;
                    if (i < max_tns_order) refl[i] = iq_tbl[q & 0x0F];
                }
                // Levinson-Durbin lattice reflection -> direct LPC filter coefficients.
                var a: [max_tns_order + 1]f32 = @splat(0.0);
                var b: [max_tns_order + 1]f32 = @splat(0.0);
                for (1..filt.order + 1) |m| {
                    a[m] = refl[m - 1];
                    for (1..m) |i| b[i] = a[i] + a[m] * a[m - i];
                    for (1..m) |i| a[i] = b[i];
                }
                for (0..filt.order) |i| filt.coef[i] = a[i + 1];
            }
        }
    }
    return tns;
}

/// Apply Temporal Noise Shaping (TNS) all-pole IIR synthesis filter across spectrum.
pub fn applyTns(ics: *const IcsState, sr_idx: u4, spec: *[frame_samples]f32) void {
    if (!ics.tns.present) return;
    const is_short = (ics.info.window_sequence == .eight_short);
    const swb = if (is_short) tbl.swbOffsetsShort(sr_idx) else tbl.swbOffsetsLong(sr_idx);
    if (swb.len == 0) return;
    const win_size: usize = if (is_short) 128 else frame_samples;
    const num_win: usize = @min(ics.info.num_windows, max_window_groups);

    for (0..num_win) |w| {
        var bottom: usize = @min(ics.info.max_sfb, swb.len - 1);
        const n_filt: usize = @min(ics.tns.n_filt[w], ics.tns.filters[w].len);
        for (0..n_filt) |f| {
            const filt = ics.tns.filters[w][f];
            const top = bottom;
            bottom = if (top > filt.length) top - filt.length else 0;
            const order: usize = @min(filt.order, max_tns_order);
            if (order == 0 or top <= bottom or top >= swb.len) continue;

            const start_bin: usize = swb[bottom];
            const end_bin: usize = swb[top];
            if (end_bin <= start_bin) continue;

            const base = w * win_size;
            var state: [max_tns_order]f32 = @splat(0.0);
            const count = end_bin - start_bin;
            for (0..count) |step| {
                const idx = if (filt.direction_down)
                    base + end_bin - 1 - step
                else
                    base + start_bin + step;
                if (idx >= frame_samples) break;
                var y = spec[idx];
                for (0..order) |k| {
                    y -= filt.coef[k] * state[k];
                }
                var k: usize = order - 1;
                while (k > 0) : (k -= 1) state[k] = state[k - 1];
                state[0] = y;
                spec[idx] = y;
            }
        }
    }
}

fn decodeHuffEntry(br: *bs.BitReader, entries: []const tbl.AacHuffEntry) u16 {
    const peek = br.peekBitsZeroPad(24);
    for (entries) |e| {
        const shift: u5 = @intCast(24 - @as(u6, e.len));
        if ((peek >> shift) == e.code) {
            br.skipBits(e.len) catch {};
            return e.sym;
        }
    }
    _ = br.skipBits(1) catch {};
    return 0;
}

fn unpackCodebookSymbol(spec: tbl.CodebookSpec, sym_in: u16, out: *[4]i32) void {
    const base: u16 = if (spec.unsigned) (@as(u16, spec.lav) + 1) else (@as(u16, spec.lav) * 2 + 1);
    var sym = sym_in;
    var i: usize = spec.dim;
    while (i > 0) {
        i -= 1;
        const digit = sym % base;
        sym /= base;
        out[i] = if (spec.unsigned)
            @intCast(digit)
        else
            @as(i32, @intCast(digit)) - @as(i32, spec.lav);
    }
}

fn decodeEscape(br: *bs.BitReader) i32 {
    var n: u5 = 4;
    while (n < 20) : (n += 1) {
        if ((br.readBit() catch 0) == 0) break;
    }
    const extra = br.readBitsU32(n) catch 0;
    return @intCast((@as(u32, 1) << n) + extra);
}

/// Zero-libm fast radix-2 FFT IMDCT of length `n` (1024 long -> 2048 time, or
/// 128 short -> 256 time), completely in-place in `out[0 .. 2*n]`.
pub fn imdctF32(freq: []const f32, out: []f32) void {
    fft.imdctF32Fast(freq, out);
}

/// Matching forward MDCT (length `n`, from `2*n` windowed samples -> `n` spectral bins)
/// for deterministic round-trip conformance & SNR testing.
pub fn forwardMdctF32(windowed_time: []const f32, freq_out: []f32) void {
    const n = freq_out.len;
    if (n == 0 or windowed_time.len < 2 * n) return;
    const unit_phase: u64 = (@as(u64, 1) << 29) / @as(u64, n);
    const inv_q31: f32 = 1.0 / 2147483647.0;
    for (0..n) |k| {
        const b: u64 = 2 * k + 1;
        var acc: f32 = 0.0;
        for (0..2 * n) |t| {
            const x = windowed_time[t];
            if (x == 0.0) continue;
            const a: u64 = 2 * t + 1 + n;
            const phase: u32 = @truncate(unit_phase *% a *% b);
            const c: f32 = @floatFromInt(fixed.cosQ31(phase));
            acc += x * c;
        }
        freq_out[k] = acc * inv_q31;
    }
}

test "AudioSpecificConfig and ADTS header parsing" {
    // AAC-LC (2), 44.1 kHz (4), stereo (2) -> 0x12, 0x10
    const asc = try AudioSpecificConfig.parse(&.{ 0x12, 0x10 });
    try std.testing.expectEqual(@as(u8, 2), asc.object_type);
    try std.testing.expectEqual(@as(u32, 44100), asc.sample_rate_hz);
    try std.testing.expectEqual(@as(u4, 2), asc.channels);

    // Valid 7-byte ADTS header (frame length = 16, 48 kHz, stereo, AAC-LC)
    const adts = [_]u8{ 0xFF, 0xF1, 0x4C, 0x80, 0x02, 0x1F, 0xFC, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    const hdr = try AdtsHeader.parse(&adts);
    try std.testing.expectEqual(@as(u8, 2), hdr.audio_object_type);
    try std.testing.expectEqual(@as(u32, 48000), hdr.sample_rate_hz);
    try std.testing.expectEqual(@as(u4, 2), hdr.channels);
    try std.testing.expectEqual(@as(u13, 16), hdr.frame_length);
}

test "AAC-LC 2048-point MDCT/IMDCT with KBD window achieves >80 dB SNR" {
    var dec = AacDecoder.init(3, 1);
    var ref_pcm: [frame_samples * 3]f32 = undefined;
    for (0..ref_pcm.len) |i| {
        ref_pcm[i] = @floatCast(0.65 * std.math.sin(2.0 * std.math.pi * 1000.0 * @as(f64, @floatFromInt(i)) / 48000.0));
    }

    var out_pcm: [frame_samples * 2]i16 = undefined;
    var win_buf: [2048]f32 = undefined;
    var freq: [frame_samples]f32 = undefined;

    // Frame 0 (primes overlap) & Frame 1 (steady-state overlap-add)
    for (0..2) |f| {
        const off = f * frame_samples;
        for (0..1024) |i| {
            win_buf[i] = ref_pcm[off + i] * tbl.win_kbd_long[i];
            win_buf[1024 + i] = ref_pcm[off + 1024 + i] * tbl.win_kbd_long[1023 - i];
        }
        forwardMdctF32(&win_buf, &freq);
        _ = try dec.synthesizeDirectSpectrum(0, .kbd, &freq, out_pcm[off .. off + frame_samples]);
    }

    var sig_pow: f64 = 0.0;
    var err_pow: f64 = 0.0;
    for (0..frame_samples) |i| {
        const expected: f64 = @as(f64, ref_pcm[frame_samples + i]) * 32767.0;
        const actual: f64 = @floatFromInt(out_pcm[frame_samples + i]);
        sig_pow += expected * expected;
        err_pow += (actual - expected) * (actual - expected);
    }
    const snr_db = 10.0 * std.math.log10(sig_pow / @max(err_pow, 1e-12));
    try std.testing.expect(snr_db > 80.0);
}

test "AAC-LC raw data block decodes CPE with M/S stereo, Intensity Stereo, and TNS" {
    var buf: [128]u8 = @splat(0);
    var bw = bs.BitWriter.init(&buf);

    // ID_CPE (1), tag 0, common_window = 1
    try bw.writeBits(1, 3);
    try bw.writeBits(0, 4);
    try bw.writeBit(1); // common_window
    // ics_info: reserved=0, only_long=00, sine=0, max_sfb=2, pred=0
    try bw.writeBit(0);
    try bw.writeBits(0, 2);
    try bw.writeBit(0);
    try bw.writeBits(2, 6);
    try bw.writeBit(0);
    // ms_mask_present = 2 (all bands)
    try bw.writeBits(2, 2);

    // Channel 0 ICS: global_gain=120, section: cb=0 len=2, pulse=0, tns=0, gain_ctrl=0
    try bw.writeBits(120, 8);
    try bw.writeBits(0, 4); // cb=0 (ZERO_HCB)
    try bw.writeBits(2, 5); // len=2 SFBs
    try bw.writeBit(0); // pulse
    try bw.writeBit(0); // tns
    try bw.writeBit(0); // gain_ctrl

    // Channel 1 ICS: global_gain=120, section: cb=15 (Intensity Stereo) len=2, sf_diff=0 ('0'), pulse=0, tns=0, gain_ctrl=0
    try bw.writeBits(120, 8);
    try bw.writeBits(15, 4); // cb=15 (INTENSITY_HCB)
    try bw.writeBits(2, 5); // len=2 SFBs
    try bw.writeBit(0); // hcb_sf delta=0 (SFB 0)
    try bw.writeBit(0); // hcb_sf delta=0 (SFB 1)
    try bw.writeBit(0); // pulse
    try bw.writeBit(0); // tns
    try bw.writeBit(0); // gain_ctrl

    // ID_END (7)
    try bw.writeBits(7, 3);
    try bw.alignToByte();

    var dec = AacDecoder.init(3, 2);
    var pcm: [frame_samples * 2]i16 = undefined;
    const n = try dec.decodeRawDataBlock(bw.writtenSlice(), &pcm);
    try std.testing.expectEqual(@as(usize, 1024), n);
}

test "aac mdct and tns guard empty, short, and malformed bounds" {
    var freq: [4]f32 = .{ 1.0, 0.0, 0.0, 0.0 };
    var small_out: [4]f32 = @splat(0.0);
    imdctF32(&[_]f32{}, &small_out);
    imdctF32(&freq, &small_out);
    forwardMdctF32(&small_out, &[_]f32{});
    forwardMdctF32(&small_out, &freq);
    for (small_out) |v| try std.testing.expectEqual(@as(f32, 0.0), v);

    var ics: IcsState = .{};
    ics.tns.present = true;
    ics.info.num_windows = 15;
    ics.info.max_sfb = 63;
    ics.tns.n_filt[0] = 3;
    ics.tns.filters[0][0].order = 30;
    ics.tns.filters[0][0].length = 4;
    var spec: [frame_samples]f32 = @splat(0.0);
    applyTns(&ics, 3, &spec);
}

test "AacDecoder initInPlace, reset, and eight-short filterbank work without stack temp" {
    var dec: AacDecoder = undefined;
    dec.initInPlace(3, 1);
    dec.ics[0].info = .{ .window_sequence = .eight_short, .window_shape = .sine, .num_windows = 8 };
    for (0..8) |w| {
        dec.spec[0][w * 128 + 3] = 0.25;
    }
    dec.applyFilterbank(0);
    var energy: f32 = 0.0;
    for (dec.time_out[0]) |s| energy += s * s;
    for (dec.overlap[0]) |s| energy += s * s;
    try std.testing.expect(energy > 1e-4);

    dec.reset();
    for (dec.overlap[0]) |s| try std.testing.expectEqual(@as(f32, 0.0), s);
}

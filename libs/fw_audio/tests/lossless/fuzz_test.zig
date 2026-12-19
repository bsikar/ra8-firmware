//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig 0.17 `std.testing.fuzz` targets and deterministic seeded PRNG
//! mutation fuzzers for FLAC, WAV/RF64/AIFF/AIFC, ALAC, and DSD parsers and
//! decoders (RA8FW-1675).

const std = @import("std");
const testing = std.testing;
const lossless = @import("lossless");
const fuzz_corpus = @import("fuzz_corpus.zig");

const flac_meta = lossless.flac_meta;
const flac_decoder = lossless.flac_decoder;
const wav_aiff = lossless.wav_aiff;
const alac = lossless.alac;
const dsd_container = lossless.dsd_container;
const dsd_decimator = lossless.dsd_decimator;

// Compact stack-friendly instantiations for high-throughput fuzzing.
const FuzzFlacDecoder = flac_decoder.FlacDecoder(2, 512);
const FuzzAlacDecoder = alac.AlacDecoder(2, 512);

// --- Seed corpora (comptime valid headers/frames for each codec) ---

const flac_seed = [_]u8{
    'f', 'L', 'a', 'C',
    0x80, 0x00, 0x00, 0x22, // STREAMINFO, is_last=1, len=34
    0x00, 0x20, 0x00, 0x20, // min/max block size 32
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, // min/max frame size
    0x0A, 0xC4, 0x40, 0xF0, 0x00, 0x00, 0x00, 0x20, // 44100 Hz, 1ch, 16-bit, 32 samples
    0,    0,    0,    0,    0,    0,    0,    0,
    0,    0,    0,    0,    0,    0,    0,    0,
    // Minimal frame header + CONSTANT subframe
    0xFF, 0xF8, 0x19, 0x08, 0x00, 0x00, 0x00, 0x12,
    0x34, 0x00, 0x00,
};

const wav_seed = [_]u8{
    'R',  'I',  'F', 'F', 44, 0,    0,    0, 'W', 'A', 'V', 'E',
    'f',  'm',  't', ' ', 16, 0,    0,    0, 1,   0,   2,   0,
    0x80, 0xBB, 0,   0,   0,  0xEE, 0x02, 0, 4,   0,   16,  0,
    'd',  'a',  't', 'a', 8,  0,    0,    0, 1,   2,   3,   4,
    5,    6,    7,   8,
};

const aiff_seed = [_]u8{
    'F', 'O', 'R', 'M', 0,    0,    0,    46,   'A',  'I',  'F', 'F',
    'C', 'O', 'M', 'M', 0,    0,    0,    18,   0,    1,    0,   0,
    0,   2,   0,   16,  0x40, 0x0E, 0xAC, 0x44, 0,    0,    0,   0,
    0,   0,   'S', 'S', 'N',  'D',  0,    0,    0,    12,   0,   0,
    0,   0,   0,   0,   0,    0,    0x12, 0x34, 0xFE, 0xDC,
};

const alac_seed = [_]u8{
    // 24-byte ALACSpecificConfig + 8-byte packet tail
    0, 0, 0, 16, // frame_length = 16
    0, 16, 40, 10, 14, 1, // ver=0, 16-bit, pb=40, mb=10, kb=14, 1ch
    0, 255, // max_run
    0, 0, 0, 0, // max_frame_bytes
    0, 0, 0, 0, // avg_bit_rate
    0,    0,    0xAC, 0x44, // 44100 Hz
    0x00, 0x00, 0x10, 0x00,
    0x00, 0xE0, 0x00, 0x00,
};

const dsf_seed = [_]u8{
    'D', 'S', 'D', ' ', 28,  0,   0,   0,   0,  0, 0, 0,
    108, 0,   0,   0,   0,   0,   0,   0,   0,  0, 0, 0,
    0,   0,   0,   0,   'f', 'm', 't', ' ', 52, 0, 0, 0,
    0,   0,   0,   0,   1,   0,   0,   0,   0,  0, 0, 0,
    2,   0,   0,   0,   2,   0,   0,   0,
    0x00, 0x11, 0x2B, 0x00, // 2822400 Hz
    1,    0,    0,    0,
    64,   0,    0,    0,
    0,    0,    0,    0,
    8,    0,    0,    0,
    0,    0,    0,    0,
    'd',  'a',  't',  'a',
    28,   0,    0,    0,
    0,    0,    0,    0,
    0x69, 0x69, 0x69, 0x69,
    0x69, 0x69, 0x69, 0x69,
    0x69, 0x69, 0x69, 0x69,
    0x69, 0x69, 0x69, 0x69,
};

const dff_seed = [_]u8{
    'F', 'R', 'M',  '8',  0,    0,    0,    0,    0,    0,    0, 82, 'D',  'S',  'D',  ' ',
    'P', 'R', 'O',  'P',  0,    0,    0,    0,    0,    0,    0, 58, 'S',  'N',  'D',  ' ',
    'F', 'S', ' ',  ' ',  0,    0,    0,    0,    0,    0,    0, 4,  0x00, 0x2B, 0x11, 0x00,
    'C', 'H', 'N',  'L',  0,    0,    0,    0,    0,    0,    0, 10, 0,    2,    'S',  'L',
    'F', 'T', 'S',  'R',  'G',  'T',  'C',  'M',  'P',  'R',  0, 0,  0,    0,    0,    0,
    0,   4,   'D',  'S',  'D',  ' ',  'D',  'S',  'D',  ' ',  0, 0,  0,    0,    0,    0,
    0,   8,   0x69, 0x69, 0x69, 0x69, 0x69, 0x69, 0x69, 0x69,
};

// --- Fuzz invariant drivers (must never panic, crash, overflow, or allocate) ---

fn fuzzFlac(input: []const u8) void {
    // Exercise metadata parser and Vorbis/SeekTable/Picture sub-parsers directly.
    if (flac_meta.parseMetadata(input)) |meta| {
        if (meta.seek_table) |st| {
            _ = st.lookupSample(1234) catch {};
        }
        if (meta.vorbis_comments) |vc| {
            _ = vc.find("TITLE") catch {};
        }
        var dec = FuzzFlacDecoder.init(meta.stream_info);
        var out_pcm: [1024]i32 = undefined;
        if (meta.audio_offset < input.len) {
            _ = dec.decodeFrameInterleaved(input[meta.audio_offset..], &out_pcm) catch {};
        }
    } else |_| {}

    // Also fuzz raw frame decoder directly (without metadata prefix).
    var dec_raw = FuzzFlacDecoder.init(null);
    dec_raw.verify_crc = false; // also exercise subframe/Rice paths even on mutated CRC bytes
    _ = dec_raw.decodeFrame(input) catch {};
}

fn fuzzWavAiff(input: []const u8) void {
    var dec = wav_aiff.WavAiffDecoder.init(input) catch return;
    var pcm: [64]i32 = undefined;
    var flt: [64]f32 = undefined;
    _ = dec.readFramesI32(&pcm) catch {};
    _ = dec.readFramesQ31(&pcm) catch {};
    _ = dec.readFramesF32(&flt) catch {};
    if (dec.info.total_frames > 0) {
        _ = dec.seekSample(dec.info.total_frames / 2) catch {};
        _ = dec.readFramesI32(&pcm) catch {};
    }
    _ = dec.seekSample(dec.info.total_frames +| 1) catch {};
}

fn fuzzAlac(input: []const u8) void {
    // Try whole input as magic cookie.
    _ = alac.parseMagicCookie(input) catch {};

    // Split input: first 24 bytes as cookie, remainder as ALAC access unit.
    if (input.len > 24) {
        if (FuzzAlacDecoder.init(input[0..24])) |dec_init| {
            var dec = dec_init;
            var pcm: [1024]i32 = undefined;
            _ = dec.decodePacket(input[24..], &pcm) catch {};
        } else |_| {}
    }

    // Also exercise packet decoder directly with a fixed valid stereo 16-bit config.
    const cfg = alac.SpecificConfig{
        .frame_length = 32,
        .compatible_version = 0,
        .bit_depth = 16,
        .pb = 40,
        .mb = 10,
        .kb = 14,
        .num_channels = 2,
        .max_run = 255,
        .max_frame_bytes = 0,
        .avg_bit_rate = 0,
        .sample_rate = 44100,
    };
    var dec = FuzzAlacDecoder.initFromConfig(cfg) catch unreachable;
    var pcm: [64]i32 = undefined;
    _ = dec.decodePacket(input, &pcm) catch {};
}

fn fuzzDsd(input: []const u8) void {
    _ = dsd_container.parseId3v2(input) catch {};

    if (dsd_container.DsdReader.init(input)) |r_init| {
        var reader = r_init;
        var b0: [64]u8 = undefined;
        var b1: [64]u8 = undefined;
        var bufs: [dsd_container.max_dsd_channels][64]u8 = undefined;
        var slices: [dsd_container.max_dsd_channels][]u8 = undefined;
        for (0..dsd_container.max_dsd_channels) |i| slices[i] = &bufs[i];
        _ = &b0;
        _ = &b1;

        const nbytes = reader.readPlanarBytes(slices[0..reader.info.channels], 64) catch 0;
        if (nbytes > 0 and reader.info.channels <= 2) {
            var dec = dsd_decimator.StereoDsdDecimator.init(.x32, reader.info.bit_order, .vector);
            var out: [64]i32 = undefined;
            _ = dec.processChannel(0, slices[0][0..nbytes], &out) catch {};
        }
        _ = reader.seekDsdSample(reader.info.total_dsd_samples / 2) catch {};
    } else |_| {}
}

fn mutate(rng: std.Random, seed: []const u8, buf: []u8) []const u8 {
    const base_len = @min(seed.len, buf.len);
    @memcpy(buf[0..base_len], seed[0..base_len]);
    var len = base_len;
    const ops = rng.intRangeAtMost(usize, 1, 6);
    for (0..ops) |_| {
        switch (rng.intRangeAtMost(u8, 0, 3)) {
            0 => if (len > 0) {
                const pos = rng.uintLessThan(usize, len);
                buf[pos] ^= @as(u8, 1) << rng.int(u3);
            },
            1 => if (len > 0) {
                const pos = rng.uintLessThan(usize, len);
                buf[pos] = rng.int(u8);
            },
            2 => {
                len = rng.uintAtMost(usize, buf.len);
                if (len > base_len) rng.bytes(buf[base_len..len]);
            },
            3 => if (len > 1) {
                len = rng.uintLessThan(usize, len);
            },
            else => unreachable,
        }
    }
    return buf[0..len];
}

// --- Deterministic seeded PRNG mutation rounds (executed on every `zig test`) ---

test "seeded PRNG mutation fuzzing over FLAC, WAV/RF64/AIFF, ALAC, and DSD" {
    var prng = std.Random.DefaultPrng.init(0x1675_F022_C0DE);
    const rng = prng.random();
    var buf: [512]u8 = undefined;

    for (0..1_000) |_| {
        fuzzFlac(mutate(rng, &flac_seed, &buf));
        fuzzWavAiff(mutate(rng, &wav_seed, &buf));
        fuzzWavAiff(mutate(rng, &aiff_seed, &buf));
        fuzzAlac(mutate(rng, &alac_seed, &buf));
        fuzzDsd(mutate(rng, &dsf_seed, &buf));
        fuzzDsd(mutate(rng, &dff_seed, &buf));
    }

    // Pure random byte streams across all four targets.
    for (0..1_000) |_| {
        const len = rng.uintAtMost(usize, 256);
        rng.bytes(buf[0..len]);
        const s = buf[0..len];
        fuzzFlac(s);
        fuzzWavAiff(s);
        fuzzAlac(s);
        fuzzDsd(s);
    }
}

// --- Native Zig 0.17 `std.testing.fuzz` targets (`--fuzz`) ---

test "fuzz: FLAC metadata and frame decoder" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [512]u8 = undefined;
            fuzzFlac(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&.{&flac_seed});
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

test "fuzz: WAV/RF64/AIFF/AIFC parser and streaming decoder" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [512]u8 = undefined;
            fuzzWavAiff(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&.{ &wav_seed, &aiff_seed });
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

test "fuzz: ALAC magic cookie and packet decoder" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [512]u8 = undefined;
            fuzzAlac(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&.{&alac_seed});
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

test "fuzz: DSD (DSF/DFF) container, ID3v2, and FIR decimator" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [512]u8 = undefined;
            fuzzDsd(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&.{ &dsf_seed, &dff_seed });
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

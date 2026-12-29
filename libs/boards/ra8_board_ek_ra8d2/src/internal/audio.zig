//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The DA7212 audio link: bring SSIE0 up in I2S controller mode, then feed
//! it PCM.

const audio_pins = @import("audio_pins.zig");
const audio_word = @import("audio_word.zig");
const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

const Audio = vocab.Audio;
const Err = vocab.Err;

/// SSIE roles and formats, HUM SSICR.
const Role = struct {
    const controller: u32 = 1;
};
const Format = struct {
    const i2s: u32 = 0;
    const monaural: u32 = 3;
};
/// AUDIO_MCK / 4 lands near 12.288 MHz / 4 = 3.072 MHz BCK, which is 48 kHz
/// at two channels of 32-bit frames. Finer rate matching is left to an
/// application that re-initialises SSIE with a tuned divider.
const bclk_div_4: u32 = 2;

var initialized: bool = false;

/// Test seam: whether a successful init has been recorded.
pub fn isInitialized() bool {
    return initialized;
}

/// Test seam: forget the init, so a suite can exercise the not-initialized path.
pub fn forgetInit() void {
    initialized = false;
}

fn buildCfg(channels: u8, words: audio_word.Words) hal.SsieCfg {
    return .{
        .role = Role.controller,
        .format = if (channels == Audio.channels_mono) Format.monaural else Format.i2s,
        .data_word = words.data,
        .system_word = words.system,
        .bclk_div = bclk_div_4,
        .use_gpt_clk = false,
        .long_frame = false,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = false,
        .bck_idle_stop = false,
        .enable_aucke = true,
        .tx_threshold = 0,
        .rx_threshold = 0,
    };
}

/// Test seam: the config the given frame shape produces.
pub fn configFor(channels: u8, bit_depth: u8) ?hal.SsieCfg {
    const words = audio_word.forBits(bit_depth) orelse return null;
    return buildCfg(channels, words);
}

/// Route the DAI pins, then bring SSIE0 up. `sample_rate_hz` is validated but
/// not yet programmed: the divider above fixes the frame rate.
pub fn init(sample_rate_hz: u32, bit_depth: u8, channels: u8) u16 {
    if (sample_rate_hz == 0) return Err.invalid_arg;
    if (channels != Audio.channels_mono and channels != Audio.channels_stereo) {
        return Err.invalid_arg;
    }
    const words = audio_word.forBits(bit_depth) orelse return Err.invalid_arg;

    const route_err = audio_pins.routeAll();
    if (route_err != Err.ok) return route_err;

    const cfg = buildCfg(channels, words);
    if (hal.ra8_ssie_init(Audio.ssie_channel, &cfg) != Err.ok) return Err.hw_init_failed;
    initialized = true;
    return Err.ok;
}

/// Push one block of PCM at the SSIE FIFO. Two int16 samples pack into one
/// 32-bit word, so `len` has to be even; the caller's buffer is 32-bit
/// aligned, which one stereo frame satisfies naturally.
pub fn playSampleBlock(buf: ?[*]const i16, len: u32) u16 {
    const samples = buf orelse return Err.invalid_arg;
    if (len == 0 or len % Audio.samples_per_word != 0) return Err.invalid_arg;
    if (!initialized) return Err.not_initialized;

    const words: u16 = @intCast(len / Audio.samples_per_word);
    const packed_words: [*]const u32 = @ptrCast(@alignCast(samples));
    var written: u16 = 0;
    const err = hal.ra8_ssie_write_buffer(Audio.ssie_channel, packed_words, words, &written);
    if (err != Err.ok) return err;
    if (written != words) return Err.hw_timeout;
    return Err.ok;
}

test "a stereo 16-bit link comes up" {
    reset();
    try std.testing.expectEqual(ok, initStereo16());
}

const std = @import("std");
const audio = @This();

const ok: u32 = 0;
const invalid_arg: u32 = 0x103;
const not_initialized: u32 = 0x10F;
const hw_init_failed: u16 = 0x201;
const hw_timeout: u32 = 0x203;
const gpio_conflict: u32 = 0x205;

var routed: usize = 0;
var route_fails: bool = false;
var ssie_init_calls: usize = 0;
var ssie_init_fails: bool = false;
var last_channel: u8 = 0xFF;
var write_words: u16 = 0;
var write_short_by: u16 = 0;
var write_err: u16 = ok;

fn reset() void {
    audio.setHooks(.{
        .pfs_route_peripheral = &mockPfsRoute,
        .ssie_init = &mockSsieInit,
        .ssie_write_buffer = &mockSsieWriteBuffer,
    });
    routed = 0;
    route_fails = false;
    ssie_init_calls = 0;
    ssie_init_fails = false;
    last_channel = 0xFF;
    write_words = 0;
    write_short_by = 0;
    write_err = ok;
    audio.forgetInit();
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    _ = pin;
    _ = psel;
    _ = owner;
    if (route_fails) return gpio_conflict;
    routed += 1;
    return ok;
}

fn mockSsieInit(channel: u8, cfg: *const audio.hooks.SsieCfg) u16 {
    _ = cfg;
    ssie_init_calls += 1;
    last_channel = channel;
    return if (ssie_init_fails) hw_init_failed else ok;
}

fn mockSsieWriteBuffer(channel: u8, data: [*]const u32, len: u16, out_written: *u16) u16 {
    _ = data;
    last_channel = channel;
    write_words = len;
    out_written.* = len - write_short_by;
    return write_err;
}

fn initStereo16() u32 {
    return audio.init(48_000, 16, 2);
}

test "bring-up routes all six DA7212 pins" {
    reset();
    _ = initStereo16();
    try std.testing.expectEqual(@as(usize, 6), routed);
}

test "bring-up uses SSIE channel 0" {
    reset();
    _ = initStereo16();
    try std.testing.expectEqual(@as(u8, 0), last_channel);
}

test "a zero sample rate is refused before anything is routed" {
    reset();
    try std.testing.expectEqual(invalid_arg, audio.init(0, 16, 2));
    try std.testing.expectEqual(@as(usize, 0), routed);
}

test "only mono and stereo are accepted" {
    reset();
    try std.testing.expectEqual(ok, audio.init(48_000, 16, 1));
    reset();
    try std.testing.expectEqual(invalid_arg, audio.init(48_000, 16, 0));
    try std.testing.expectEqual(invalid_arg, audio.init(48_000, 16, 3));
    try std.testing.expectEqual(invalid_arg, audio.init(48_000, 16, 8));
}

test "an unmappable bit depth is refused before anything is routed" {
    reset();
    try std.testing.expectEqual(invalid_arg, audio.init(48_000, 17, 2));
    try std.testing.expectEqual(@as(usize, 0), routed);
}

test "a pin conflict aborts bring-up before SSIE is touched" {
    reset();
    route_fails = true;
    try std.testing.expectEqual(gpio_conflict, initStereo16());
    try std.testing.expectEqual(@as(usize, 0), ssie_init_calls);
}

test "an SSIE failure is reported as a hardware init failure" {
    reset();
    ssie_init_fails = true;
    try std.testing.expectEqual(hw_init_failed, initStereo16());
}

test "a failed bring-up does not count as initialized" {
    reset();
    ssie_init_fails = true;
    _ = initStereo16();
    try std.testing.expect(!audio.isInitialized());
}

test "a clean bring-up records the init" {
    reset();
    _ = initStereo16();
    try std.testing.expect(audio.isInitialized());
}

test "mono selects the monaural format, stereo selects I2S" {
    try std.testing.expectEqual(@as(u32, 3), audio.configFor(1, 16).?.format);
    try std.testing.expectEqual(@as(u32, 0), audio.configFor(2, 16).?.format);
}

test "the link is always an SSIE controller with AUCKE on" {
    const cfg = audio.configFor(2, 16).?;
    try std.testing.expectEqual(@as(u32, 1), cfg.role);
    try std.testing.expect(cfg.enable_aucke);
}

test "the bit-clock divider is 4, for 3.072 MHz from a 12.288 MHz master" {
    try std.testing.expectEqual(@as(u32, 2), audio.configFor(2, 32).?.bclk_div);
}

test "the config carries the word pair the depth maps to" {
    const cfg = audio.configFor(2, 24).?;
    try std.testing.expectEqual(@as(u32, 5), cfg.data_word);
    try std.testing.expectEqual(@as(u32, 2), cfg.system_word);
}

test "every optional SSIE behaviour is left off" {
    const cfg = audio.configFor(2, 16).?;
    try std.testing.expect(!cfg.use_gpt_clk);
    try std.testing.expect(!cfg.long_frame);
    try std.testing.expect(!cfg.byte_swap);
    try std.testing.expect(!cfg.lr_continue);
    try std.testing.expect(!cfg.bck_idle_stop);
    try std.testing.expectEqual(@as(u8, 0), cfg.tx_threshold);
    try std.testing.expectEqual(@as(u8, 0), cfg.rx_threshold);
}

test "playing before bring-up is refused" {
    reset();
    const pcm = [_]i16{ 1, 2, 3, 4 };
    try std.testing.expectEqual(not_initialized, audio.playSampleBlock(&pcm, pcm.len));
}

test "a null buffer is refused" {
    reset();
    _ = initStereo16();
    try std.testing.expectEqual(invalid_arg, audio.playSampleBlock(null, 4));
}

test "an empty block is refused" {
    reset();
    _ = initStereo16();
    const pcm = [_]i16{ 1, 2 };
    try std.testing.expectEqual(invalid_arg, audio.playSampleBlock(&pcm, 0));
}

test "an odd sample count cannot pack into 32-bit words" {
    reset();
    _ = initStereo16();
    const pcm = [_]i16{ 1, 2, 3 };
    try std.testing.expectEqual(invalid_arg, audio.playSampleBlock(&pcm, 3));
}

test "the argument checks run before the init check" {
    reset();
    try std.testing.expectEqual(invalid_arg, audio.playSampleBlock(null, 4));
}

test "a well-formed block is written" {
    reset();
    _ = initStereo16();
    const pcm align(4) = [_]i16{ 1, 2, 3, 4, 5, 6, 7, 8 };
    try std.testing.expectEqual(ok, audio.playSampleBlock(&pcm, pcm.len));
}

test "two samples pack into one FIFO word" {
    reset();
    _ = initStereo16();
    const pcm align(4) = [_]i16{ 1, 2, 3, 4, 5, 6, 7, 8 };
    _ = audio.playSampleBlock(&pcm, pcm.len);
    try std.testing.expectEqual(@as(u16, 4), write_words);
}

test "a short write is reported as a timeout" {
    reset();
    _ = initStereo16();
    write_short_by = 1;
    const pcm align(4) = [_]i16{ 1, 2, 3, 4 };
    try std.testing.expectEqual(hw_timeout, audio.playSampleBlock(&pcm, pcm.len));
}

test "a driver error is passed through unchanged" {
    reset();
    _ = initStereo16();
    write_err = 0x777;
    const pcm align(4) = [_]i16{ 1, 2, 3, 4 };
    try std.testing.expectEqual(@as(u32, 0x777), audio.playSampleBlock(&pcm, pcm.len));
}

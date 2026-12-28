//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_audio demo: in-memory PCM replay through the source seam.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const fw_audio = @import("fw_audio");
const io = @import("ra8_io");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_invalid_state: u16 = core.err.invalid_state;
const k_ra8_err_invalid_size: u16 = core.err.invalid_size;
const k_ra8_err_not_supported: u16 = core.err.not_supported;
const k_ra8_err_not_initialized: u16 = core.err.not_initialized;
const k_ra8_err_null_ptr: u16 = core.err.null_ptr;
const pcm_s16le: u8 = 0;

const uart_chan: u8 = 8;
const console_baud_val: u32 = 115_200;
const channels_val: u32 = 2;
const samples: u32 = 32;
const container: u32 = 2;
const valid_bits_val: u8 = 16;
const rate_hz: u32 = 16_000;
const timestamp_ms_val: u32 = 1234;
const fixture_bytes: usize = 128;
const short_bytes: u32 = 64;
const ramp_step: i32 = 257;

const AudioBuffer = fw_audio.Buffer;
const AudioFrame = fw_audio.Frame;
const AudioSourceInfo = fw_audio.Info;

const AudioSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const AudioSourceMemoryState = extern struct {
    frame: AudioFrame = .{},
};

const FrameCb = *const fn (?*anyopaque, *const AudioFrame) callconv(.c) void;

inline fn fw_audio_source_memory_init(source: *AudioSource, state: *AudioSourceMemoryState, frame: *const AudioFrame) u16 {
    return fw_audio.sourceMemoryInit(@ptrCast(source), @ptrCast(state), @ptrCast(frame));
}
inline fn fw_audio_source_get_info(source: *AudioSource, out_info: *AudioSourceInfo) u16 {
    return fw_audio.sourceGetInfo(@ptrCast(source), @ptrCast(out_info));
}
inline fn fw_audio_source_capture(source: *AudioSource, buffer: *const AudioBuffer, out_frame: *AudioFrame) u16 {
    return fw_audio.sourceCapture(@ptrCast(source), @ptrCast(buffer), @ptrCast(out_frame));
}
inline fn fw_audio_source_stream_start(source: *AudioSource, buffer: *const AudioBuffer, cb: *const fn (?*anyopaque, *const AudioFrame) callconv(.c) void, ctx: ?*anyopaque) u16 {
    return fw_audio.sourceStreamStart(@ptrCast(source), @ptrCast(buffer), @ptrCast(cb), ctx);
}
inline fn fw_audio_source_stop(source: *AudioSource) u16 {
    return fw_audio.sourceStop(@ptrCast(source));
}

var fixture_val: [samples * channels_val]i16 = @splat(0);
var capture: [fixture_bytes]u8 = @splat(0);
var uart: io.Stream = .{ .iface = null, .ctx = null };

fn print(text: [:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(&uart, text.ptr);
}

fn fillFixture() void {
    for (0..fixture_val.len) |i| {
        const v: i32 = @as(i32, @intCast(i)) * ramp_step;
        fixture_val[i] = @truncate(v);
    }
}

fn fixtureFrame() AudioFrame {
    return .{
        .data = &fixture_val,
        .bytes = samples * channels_val * container,
        .sample_count = samples,
        .sample_rate_hz = rate_hz,
        .timestamp_ms = timestamp_ms_val,
        .channels = @intCast(channels_val),
        .valid_bits = valid_bits_val,
        .format = pcm_s16le,
    };
}

fn bytesMatch(captured: [*]const u8, len: u32) bool {
    const want: [*]const u8 = @ptrCast(&fixture_val);
    for (0..len) |i| {
        if (captured[i] != want[i]) {
            return false;
        }
    }
    return true;
}

fn checkValidate() u16 {
    const good = fixtureFrame();
    if (fw_audio.validateFrame(&good) != .ok) return k_ra8_err_invalid_state;

    var no_data = good;
    no_data.data = null;
    if (fw_audio.validateFrame(&no_data) != .null_data) return k_ra8_err_invalid_state;

    var torn = good;
    torn.bytes = good.bytes - container;
    if (fw_audio.validateFrame(&torn) != .bytes_mismatch) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn ignoreFrame(ctx: ?*anyopaque, frame: *const AudioFrame) callconv(.c) void {
    _ = ctx;
    _ = frame;
}

fn replayRoundTrip() u16 {
    const fixture = fixtureFrame();
    var state = AudioSourceMemoryState{};
    var source = AudioSource{};
    var err = fw_audio_source_memory_init(&source, &state, &fixture);
    if (err != k_ra8_ok) return err;

    var info = AudioSourceInfo{};
    err = fw_audio_source_get_info(&source, &info);
    if (err != k_ra8_ok) return err;
    if (info.frame_bytes != fixture.bytes or
        info.samples_per_frame != fixture.sample_count or
        info.sample_rate_hz != fixture.sample_rate_hz or
        info.channels != fixture.channels or
        info.valid_bits != fixture.valid_bits or
        info.format != fixture.format)
    {
        return k_ra8_err_invalid_state;
    }
    if (info.frame_bytes > fixture_bytes) return k_ra8_err_invalid_size;

    const short_buf = AudioBuffer{ .data = &capture, .capacity = short_bytes };
    var out: AudioFrame = .{};
    if (fw_audio_source_capture(&source, &short_buf, &out) != k_ra8_err_invalid_size) {
        return k_ra8_err_invalid_state;
    }

    const buf = AudioBuffer{ .data = &capture, .capacity = info.frame_bytes };
    err = fw_audio_source_capture(&source, &buf, &out);
    if (err != k_ra8_ok) return err;
    if (out.data != @as(?*const anyopaque, &capture) or
        out.bytes != info.frame_bytes or
        out.sample_count != fixture.sample_count or
        out.timestamp_ms != fixture.timestamp_ms)
    {
        return k_ra8_err_invalid_state;
    }
    if (!bytesMatch(&capture, out.bytes)) return k_ra8_err_invalid_state;
    if (fw_audio.validateFrame(&out) != .ok) return k_ra8_err_invalid_state;

    @memset(&capture, 0);
    err = fw_audio_source_capture(&source, &buf, &out);
    if (err != k_ra8_ok) return err;
    if (!bytesMatch(&capture, out.bytes)) return k_ra8_err_invalid_state;

    if (fw_audio_source_stream_start(&source, &buf, ignoreFrame, null) != k_ra8_err_not_supported) {
        return k_ra8_err_invalid_state;
    }

    err = fw_audio_source_stop(&source);
    if (err != k_ra8_ok) return err;
    if (source.iface != null) return k_ra8_err_invalid_state;
    if (fw_audio_source_get_info(&source, &info) != k_ra8_err_not_initialized) {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

pub fn main() void {
    core.log.init();
    const bringup_cfg: board.bringup.Cfg = .{ .console_baud = console_baud_val };
    var bringup_out: board.bringup.Rates = .{};
    const bringup_err = board.bringup.run(&bringup_cfg, &bringup_out);
    _ = board.console_stream.open(@ptrCast(&uart));
    _ = io.abi.ra8_io_log_attach(&uart);
    print("audio_memory_replay_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        print("audio_memory_replay_demo: bringup FAIL\r\n");
        _ = hal.abi.ra8_sci_flush(uart_chan);
        while (true) {}
    }

    fillFixture();
    if (checkValidate() != k_ra8_ok) {
        print("audio_memory_replay_demo: frame validate FAIL\r\n");
    } else if (replayRoundTrip() != k_ra8_ok) {
        print("audio_memory_replay_demo: memory replay FAIL\r\n");
    } else {
        print("audio_memory_replay_demo: memory replay PASS\r\n");
    }

    _ = hal.abi.ra8_sci_flush(uart_chan);
    while (true) {}
}

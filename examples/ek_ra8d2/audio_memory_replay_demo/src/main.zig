//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_audio demo: in-memory PCM replay through the source seam.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const io = @import("ra8_io");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_invalid_state: u16 = core.err.invalid_state;
const k_ra8_err_invalid_size: u16 = core.err.invalid_size;
const k_ra8_err_not_supported: u16 = core.err.not_supported;
const k_ra8_err_not_initialized: u16 = core.err.not_initialized;
const k_ra8_err_null_ptr: u16 = core.err.null_ptr;
const k_pcm_s16le: u8 = 0;

const k_uart_chan: u8 = 8;
const k_console_baud: u32 = 115_200;
const k_channels: u32 = 2;
const k_samples: u32 = 32;
const k_container: u32 = 2;
const k_valid_bits: u8 = 16;
const k_rate_hz: u32 = 16_000;
const k_timestamp_ms: u32 = 1234;
const k_fixture_bytes: usize = 128;
const k_short_bytes: u32 = 64;
const k_ramp_step: i32 = 257;

const AudioBuffer = extern struct {
    data: ?*anyopaque,
    capacity: u32,
};

const AudioFrame = extern struct {
    data: ?*const anyopaque,
    bytes: u32,
    sample_count: u32,
    sample_rate_hz: u32,
    timestamp_ms: u32,
    channels: u8,
    valid_bits: u8,
    format: u8,
};

const AudioSourceInfo = extern struct {
    frame_bytes: u32 = 0,
    samples_per_frame: u32 = 0,
    sample_rate_hz: u32 = 0,
    channels: u8 = 0,
    valid_bits: u8 = 0,
    format: u8 = 0,
};

const AudioSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const AudioSourceMemoryState = extern struct {
    frame: AudioFrame = std.mem.zeroes(AudioFrame),
};

const FrameCb = *const fn (?*anyopaque, *const AudioFrame) callconv(.c) void;

extern fn fw_audio_frame_validate(frame: ?*const AudioFrame) u16;
extern fn fw_audio_source_memory_init(
    source: *AudioSource,
    state: *AudioSourceMemoryState,
    frame: *const AudioFrame,
) u16;
extern fn fw_audio_source_get_info(source: *AudioSource, out_info: *AudioSourceInfo) u16;
extern fn fw_audio_source_capture(
    source: *AudioSource,
    buffer: *const AudioBuffer,
    out_frame: *AudioFrame,
) u16;
extern fn fw_audio_source_stream_start(
    source: *AudioSource,
    buffer: *const AudioBuffer,
    callback: FrameCb,
    ctx: ?*anyopaque,
) u16;
extern fn fw_audio_source_stop(source: *AudioSource) u16;

var s_fixture: [k_samples * k_channels]i16 = @splat(0);
var s_capture: [k_fixture_bytes]u8 = @splat(0);
var s_uart: io.Stream = .{ .iface = null, .ctx = null };

fn print(text: [:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(&s_uart, text.ptr);
}

fn fillFixture() void {
    for (0..s_fixture.len) |i| {
        const v: i32 = @as(i32, @intCast(i)) * k_ramp_step;
        s_fixture[i] = @truncate(v);
    }
}

fn fixtureFrame() AudioFrame {
    return .{
        .data = &s_fixture,
        .bytes = k_samples * k_channels * k_container,
        .sample_count = k_samples,
        .sample_rate_hz = k_rate_hz,
        .timestamp_ms = k_timestamp_ms,
        .channels = @intCast(k_channels),
        .valid_bits = k_valid_bits,
        .format = k_pcm_s16le,
    };
}

fn bytesMatch(captured: [*]const u8, len: u32) bool {
    const want: [*]const u8 = @ptrCast(&s_fixture);
    for (0..len) |i| {
        if (captured[i] != want[i]) {
            return false;
        }
    }
    return true;
}

fn checkValidate() u16 {
    const good = fixtureFrame();
    if (fw_audio_frame_validate(&good) != k_ra8_ok) return k_ra8_err_invalid_state;
    if (fw_audio_frame_validate(null) != k_ra8_err_null_ptr) return k_ra8_err_invalid_state;

    var no_data = good;
    no_data.data = null;
    if (fw_audio_frame_validate(&no_data) != k_ra8_err_null_ptr) return k_ra8_err_invalid_state;

    var torn = good;
    torn.bytes = good.bytes - k_container;
    if (fw_audio_frame_validate(&torn) != k_ra8_err_invalid_size) return k_ra8_err_invalid_state;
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
    if (info.frame_bytes > k_fixture_bytes) return k_ra8_err_invalid_size;

    const short_buf = AudioBuffer{ .data = &s_capture, .capacity = k_short_bytes };
    var out = std.mem.zeroes(AudioFrame);
    if (fw_audio_source_capture(&source, &short_buf, &out) != k_ra8_err_invalid_size) {
        return k_ra8_err_invalid_state;
    }

    const buf = AudioBuffer{ .data = &s_capture, .capacity = info.frame_bytes };
    err = fw_audio_source_capture(&source, &buf, &out);
    if (err != k_ra8_ok) return err;
    if (out.data != @as(?*const anyopaque, &s_capture) or
        out.bytes != info.frame_bytes or
        out.sample_count != fixture.sample_count or
        out.timestamp_ms != fixture.timestamp_ms)
    {
        return k_ra8_err_invalid_state;
    }
    if (!bytesMatch(&s_capture, out.bytes)) return k_ra8_err_invalid_state;
    if (fw_audio_frame_validate(&out) != k_ra8_ok) return k_ra8_err_invalid_state;

    @memset(&s_capture, 0);
    err = fw_audio_source_capture(&source, &buf, &out);
    if (err != k_ra8_ok) return err;
    if (!bytesMatch(&s_capture, out.bytes)) return k_ra8_err_invalid_state;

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
    const bringup_cfg: board.bringup.Cfg = .{ .console_baud = k_console_baud };
    var bringup_out: board.bringup.Rates = .{};
    const bringup_err = board.bringup.run(&bringup_cfg, &bringup_out);
    _ = board.console_stream.open(@ptrCast(&s_uart));
    _ = io.abi.ra8_io_log_attach(&s_uart);
    print("audio_memory_replay_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        print("audio_memory_replay_demo: bringup FAIL\r\n");
        _ = hal.abi.ra8_sci_flush(k_uart_chan);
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

    _ = hal.abi.ra8_sci_flush(k_uart_chan);
    while (true) {}
}

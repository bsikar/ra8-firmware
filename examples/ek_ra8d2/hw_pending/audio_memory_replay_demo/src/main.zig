//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_audio demo: in-memory PCM replay through the source seam.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_state: u16 = 0x104;
const k_ra8_err_invalid_size: u16 = 0x105;
const k_ra8_err_not_supported: u16 = 0x107;
const k_ra8_err_not_initialized: u16 = 0x10F;
const k_ra8_err_null_ptr: u16 = 0x504;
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

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const IoStream = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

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

extern fn ra8_log_init() void;
extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32;
extern fn ra8_board_console_stream(out: *IoStream) u32;
extern fn ra8_io_log_attach(s: *IoStream) u16;
extern fn ra8_io_stream_puts(s: *IoStream, str: [*:0]const u8) u16;
extern fn ra8_sci_flush(channel: u8) u16;
extern fn ra8_audio_frame_validate(frame: ?*const AudioFrame) u16;
extern fn ra8_audio_source_memory_init(
    source: *AudioSource,
    state: *AudioSourceMemoryState,
    frame: *const AudioFrame,
) u16;
extern fn ra8_audio_source_get_info(source: *AudioSource, out_info: *AudioSourceInfo) u16;
extern fn ra8_audio_source_capture(
    source: *AudioSource,
    buffer: *const AudioBuffer,
    out_frame: *AudioFrame,
) u16;
extern fn ra8_audio_source_stream_start(
    source: *AudioSource,
    buffer: *const AudioBuffer,
    callback: FrameCb,
    ctx: ?*anyopaque,
) u16;
extern fn ra8_audio_source_stop(source: *AudioSource) u16;

var s_fixture: [k_samples * k_channels]i16 = @splat(0);
var s_capture: [k_fixture_bytes]u8 = @splat(0);
var s_uart: IoStream = .{};

fn print(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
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
    if (ra8_audio_frame_validate(&good) != k_ra8_ok) return k_ra8_err_invalid_state;
    if (ra8_audio_frame_validate(null) != k_ra8_err_null_ptr) return k_ra8_err_invalid_state;

    var no_data = good;
    no_data.data = null;
    if (ra8_audio_frame_validate(&no_data) != k_ra8_err_null_ptr) return k_ra8_err_invalid_state;

    var torn = good;
    torn.bytes = good.bytes - k_container;
    if (ra8_audio_frame_validate(&torn) != k_ra8_err_invalid_size) return k_ra8_err_invalid_state;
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
    var err = ra8_audio_source_memory_init(&source, &state, &fixture);
    if (err != k_ra8_ok) return err;

    var info = AudioSourceInfo{};
    err = ra8_audio_source_get_info(&source, &info);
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
    if (ra8_audio_source_capture(&source, &short_buf, &out) != k_ra8_err_invalid_size) {
        return k_ra8_err_invalid_state;
    }

    const buf = AudioBuffer{ .data = &s_capture, .capacity = info.frame_bytes };
    err = ra8_audio_source_capture(&source, &buf, &out);
    if (err != k_ra8_ok) return err;
    if (out.data != @as(?*const anyopaque, &s_capture) or
        out.bytes != info.frame_bytes or
        out.sample_count != fixture.sample_count or
        out.timestamp_ms != fixture.timestamp_ms)
    {
        return k_ra8_err_invalid_state;
    }
    if (!bytesMatch(&s_capture, out.bytes)) return k_ra8_err_invalid_state;
    if (ra8_audio_frame_validate(&out) != k_ra8_ok) return k_ra8_err_invalid_state;

    @memset(&s_capture, 0);
    err = ra8_audio_source_capture(&source, &buf, &out);
    if (err != k_ra8_ok) return err;
    if (!bytesMatch(&s_capture, out.bytes)) return k_ra8_err_invalid_state;

    if (ra8_audio_source_stream_start(&source, &buf, ignoreFrame, null) != k_ra8_err_not_supported) {
        return k_ra8_err_invalid_state;
    }

    err = ra8_audio_source_stop(&source);
    if (err != k_ra8_ok) return err;
    if (source.iface != null) return k_ra8_err_invalid_state;
    if (ra8_audio_source_get_info(&source, &info) != k_ra8_err_not_initialized) {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

pub export fn main() void {
    ra8_log_init();
    const bringup_cfg = BringupCfg{ .console_baud = k_console_baud };
    var bringup_out = BringupOut{};
    const bringup_err = ra8_board_bringup(&bringup_cfg, &bringup_out);
    _ = ra8_board_console_stream(&s_uart);
    _ = ra8_io_log_attach(&s_uart);
    print("audio_memory_replay_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        print("audio_memory_replay_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(k_uart_chan);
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

    _ = ra8_sci_flush(k_uart_chan);
    while (true) {}
}

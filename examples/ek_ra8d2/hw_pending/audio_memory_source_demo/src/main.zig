//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_audio demo: in-memory PCM source facade self-check.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_arg: u16 = 0x103;
const k_ra8_err_invalid_state: u16 = 0x104;
const k_ra8_err_invalid_size: u16 = 0x105;
const k_ra8_err_not_supported: u16 = 0x107;
const k_ra8_err_not_initialized: u16 = 0x10F;
const k_pcm_s16le: u8 = 0;

const k_uart_chan: u8 = 8;
const k_console_baud: u32 = 115_200;
const k_samples: u32 = 64;
const k_channels: u8 = 2;
const k_valid_bits: u8 = 16;
const k_rate_hz: u32 = 16_000;
const k_timestamp_ms: u32 = 12;
const k_frame_bytes: u32 = 256;
const k_pcm_words: usize = 128;
const k_ramp_step: u32 = 37;
const k_ramp_mask: u32 = 0x7FFF;
const k_wipe_byte: u8 = 0xA5;
const k_bad_bits: u8 = 24;
const k_short_by: u32 = 1;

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

var s_source_pcm: [k_pcm_words]i16 = @splat(0);
var s_capture: [k_frame_bytes]u8 = @splat(0);
var s_uart: IoStream = .{};
var s_callback_fired: bool = false;

fn print(text: [*:0]const u8) void {
    _ = ra8_io_stream_puts(&s_uart, text);
}

fn fail(what: [*:0]const u8) void {
    print("audio_memory_source_demo: ");
    print(what);
    print(" FAIL\r\n");
}

fn fillSource() void {
    for (0..k_pcm_words) |i| {
        const value = (@as(u32, @intCast(i)) * k_ramp_step) & k_ramp_mask;
        s_source_pcm[i] = @intCast(value);
    }
}

fn makeFrame() AudioFrame {
    return .{
        .data = &s_source_pcm,
        .bytes = k_frame_bytes,
        .sample_count = k_samples,
        .sample_rate_hz = k_rate_hz,
        .timestamp_ms = k_timestamp_ms,
        .channels = k_channels,
        .valid_bits = k_valid_bits,
        .format = k_pcm_s16le,
    };
}

fn streamCb(ctx: ?*anyopaque, frame: *const AudioFrame) callconv(.c) void {
    _ = ctx;
    _ = frame;
    s_callback_fired = true;
}

fn legValidate(frame: *const AudioFrame) u16 {
    if (ra8_audio_frame_validate(frame) != k_ra8_ok) return k_ra8_err_invalid_state;

    var short_bytes = frame.*;
    short_bytes.bytes -= k_short_by;
    if (ra8_audio_frame_validate(&short_bytes) != k_ra8_err_invalid_size) return k_ra8_err_invalid_state;

    var wide_bits = frame.*;
    wide_bits.valid_bits = k_bad_bits;
    if (ra8_audio_frame_validate(&wide_bits) != k_ra8_err_invalid_arg) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn legBind(
    source: *AudioSource,
    state: *AudioSourceMemoryState,
    frame: *const AudioFrame,
    out_info: *AudioSourceInfo,
) u16 {
    const init_err = ra8_audio_source_memory_init(source, state, frame);
    if (init_err != k_ra8_ok) return init_err;
    if (source.ctx != @as(?*anyopaque, state)) return k_ra8_err_invalid_state;

    const info_err = ra8_audio_source_get_info(source, out_info);
    if (info_err != k_ra8_ok) return info_err;
    if (out_info.frame_bytes != frame.bytes or
        out_info.samples_per_frame != frame.sample_count or
        out_info.sample_rate_hz != frame.sample_rate_hz or
        out_info.channels != frame.channels or
        out_info.valid_bits != frame.valid_bits or
        out_info.format != frame.format)
    {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn captureMatchesSource() bool {
    const src_bytes: [*]const u8 = @ptrCast(&s_source_pcm);
    return std.mem.eql(u8, &s_capture, src_bytes[0..k_frame_bytes]);
}

fn legCapture(source: *AudioSource, buffer: *const AudioBuffer, frame: *const AudioFrame) u16 {
    var got = std.mem.zeroes(AudioFrame);
    var err = ra8_audio_source_capture(source, buffer, &got);
    if (err != k_ra8_ok) return err;
    if (got.data != @as(?*const anyopaque, buffer.data)) return k_ra8_err_invalid_state;
    if (got.bytes != frame.bytes or
        got.sample_count != frame.sample_count or
        got.sample_rate_hz != frame.sample_rate_hz or
        got.channels != frame.channels or
        got.valid_bits != frame.valid_bits or
        got.format != frame.format)
    {
        return k_ra8_err_invalid_state;
    }
    if (!captureMatchesSource()) return k_ra8_err_invalid_state;

    @memset(&s_capture, k_wipe_byte);
    var again = std.mem.zeroes(AudioFrame);
    err = ra8_audio_source_capture(source, buffer, &again);
    if (err != k_ra8_ok) return err;
    if (!captureMatchesSource()) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn legShortBuffer(source: *AudioSource) u16 {
    @memset(&s_capture, k_wipe_byte);
    const small = AudioBuffer{
        .data = &s_capture,
        .capacity = k_frame_bytes - k_short_by,
    };
    var got = std.mem.zeroes(AudioFrame);
    if (ra8_audio_source_capture(source, &small, &got) != k_ra8_err_invalid_size) {
        return k_ra8_err_invalid_state;
    }
    for (s_capture) |b| {
        if (b != k_wipe_byte) return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn legNoStream(source: *AudioSource, buffer: *const AudioBuffer) u16 {
    const err = ra8_audio_source_stream_start(source, buffer, streamCb, null);
    if (err != k_ra8_err_not_supported) return k_ra8_err_invalid_state;
    return if (s_callback_fired) k_ra8_err_invalid_state else k_ra8_ok;
}

fn legStop(source: *AudioSource) u16 {
    const err = ra8_audio_source_stop(source);
    if (err != k_ra8_ok) return err;
    if (source.ctx != null or source.iface != null) return k_ra8_err_invalid_state;
    var info = AudioSourceInfo{};
    if (ra8_audio_source_get_info(source, &info) != k_ra8_err_not_initialized) {
        return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn runDemo() u16 {
    fillSource();
    const frame = makeFrame();

    var err = legValidate(&frame);
    if (err != k_ra8_ok) {
        fail("leg 1 frame validate");
        return err;
    }

    var source = AudioSource{};
    var state = AudioSourceMemoryState{};
    var info = AudioSourceInfo{};
    err = legBind(&source, &state, &frame, &info);
    if (err != k_ra8_ok) {
        fail("leg 2 bind and contract");
        return err;
    }

    const buffer = AudioBuffer{ .data = &s_capture, .capacity = info.frame_bytes };
    err = legCapture(&source, &buffer, &frame);
    if (err != k_ra8_ok) {
        fail("leg 3/4 capture and replay");
        return err;
    }

    err = legShortBuffer(&source);
    if (err != k_ra8_ok) {
        fail("leg 5 short buffer refusal");
        return err;
    }

    err = legNoStream(&source, &buffer);
    if (err != k_ra8_ok) {
        fail("leg 6 streaming refusal");
        return err;
    }

    err = legStop(&source);
    if (err != k_ra8_ok) {
        fail("leg 7 stop unbinds");
        return err;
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
    print("audio_memory_source_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        print("audio_memory_source_demo: bringup FAIL\r\n");
        _ = ra8_sci_flush(k_uart_chan);
        while (true) {}
    }

    if (runDemo() == k_ra8_ok) {
        print("audio_memory_source_demo: memory source PASS\r\n");
    } else {
        print("audio_memory_source_demo: memory source FAIL\r\n");
    }

    _ = ra8_sci_flush(k_uart_chan);
    while (true) {}
}

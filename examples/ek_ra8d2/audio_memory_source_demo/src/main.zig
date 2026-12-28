//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! fw_audio demo: in-memory PCM source facade self-check.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const fw_audio = @import("fw_audio");
const io = @import("ra8_io");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;
const k_ra8_err_invalid_arg: u16 = core.err.invalid_arg;
const k_ra8_err_invalid_state: u16 = core.err.invalid_state;
const k_ra8_err_invalid_size: u16 = core.err.invalid_size;
const k_ra8_err_not_supported: u16 = core.err.not_supported;
const k_ra8_err_not_initialized: u16 = core.err.not_initialized;
const pcm_s16le: u8 = 0;

const uart_chan: u8 = 8;
const console_baud_val: u32 = 115_200;
const samples: u32 = 64;
const channels_val: u8 = 2;
const valid_bits_val: u8 = 16;
const rate_hz: u32 = 16_000;
const timestamp_ms_val: u32 = 12;
const frame_bytes_val: u32 = 256;
const pcm_words: usize = 128;
const ramp_step: u32 = 37;
const ramp_mask: u32 = 0x7FFF;
const wipe_byte: u8 = 0xA5;
const bad_bits: u8 = 24;
const short_by: u32 = 1;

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

var source_pcm: [pcm_words]i16 = @splat(0);
var capture: [frame_bytes_val]u8 = @splat(0);
var uart: io.Stream = .{ .iface = null, .ctx = null };
var callback_fired: bool = false;

fn print(text: [:0]const u8) void {
    _ = io.abi.ra8_io_stream_puts(&uart, text.ptr);
}

fn fail(what: [:0]const u8) void {
    print("audio_memory_source_demo: ");
    print(what);
    print(" FAIL\r\n");
}

fn fillSource() void {
    for (0..pcm_words) |i| {
        const value = (@as(u32, @intCast(i)) * ramp_step) & ramp_mask;
        source_pcm[i] = @intCast(value);
    }
}

fn makeFrame() AudioFrame {
    return .{
        .data = &source_pcm,
        .bytes = frame_bytes_val,
        .sample_count = samples,
        .sample_rate_hz = rate_hz,
        .timestamp_ms = timestamp_ms_val,
        .channels = channels_val,
        .valid_bits = valid_bits_val,
        .format = pcm_s16le,
    };
}

fn streamCb(ctx: ?*anyopaque, frame: *const AudioFrame) callconv(.c) void {
    _ = ctx;
    _ = frame;
    callback_fired = true;
}

fn legValidate(frame: *const AudioFrame) u16 {
    if (fw_audio.validateFrame(frame) != .ok) return k_ra8_err_invalid_state;

    var short_bytes = frame.*;
    short_bytes.bytes -= short_by;
    if (fw_audio.validateFrame(&short_bytes) != .bytes_mismatch) return k_ra8_err_invalid_state;

    var wide_bits = frame.*;
    wide_bits.valid_bits = bad_bits;
    if (fw_audio.validateFrame(&wide_bits) != .valid_bits_too_wide) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn legBind(
    source: *AudioSource,
    state: *AudioSourceMemoryState,
    frame: *const AudioFrame,
    out_info: *AudioSourceInfo,
) u16 {
    const init_err = fw_audio_source_memory_init(source, state, frame);
    if (init_err != k_ra8_ok) return init_err;
    if (source.ctx != @as(?*anyopaque, state)) return k_ra8_err_invalid_state;

    const info_err = fw_audio_source_get_info(source, out_info);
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
    const src_bytes: [*]const u8 = @ptrCast(&source_pcm);
    return std.mem.eql(u8, &capture, src_bytes[0..frame_bytes_val]);
}

fn legCapture(source: *AudioSource, buffer: *const AudioBuffer, frame: *const AudioFrame) u16 {
    var got: AudioFrame = .{};
    var err = fw_audio_source_capture(source, buffer, &got);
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

    @memset(&capture, wipe_byte);
    var again: AudioFrame = .{};
    err = fw_audio_source_capture(source, buffer, &again);
    if (err != k_ra8_ok) return err;
    if (!captureMatchesSource()) return k_ra8_err_invalid_state;
    return k_ra8_ok;
}

fn legShortBuffer(source: *AudioSource) u16 {
    @memset(&capture, wipe_byte);
    const small = AudioBuffer{
        .data = &capture,
        .capacity = frame_bytes_val - short_by,
    };
    var got: AudioFrame = .{};
    if (fw_audio_source_capture(source, &small, &got) != k_ra8_err_invalid_size) {
        return k_ra8_err_invalid_state;
    }
    for (capture) |b| {
        if (b != wipe_byte) return k_ra8_err_invalid_state;
    }
    return k_ra8_ok;
}

fn legNoStream(source: *AudioSource, buffer: *const AudioBuffer) u16 {
    const err = fw_audio_source_stream_start(source, buffer, streamCb, null);
    if (err != k_ra8_err_not_supported) return k_ra8_err_invalid_state;
    return if (callback_fired) k_ra8_err_invalid_state else k_ra8_ok;
}

fn legStop(source: *AudioSource) u16 {
    const err = fw_audio_source_stop(source);
    if (err != k_ra8_ok) return err;
    if (source.ctx != null or source.iface != null) return k_ra8_err_invalid_state;
    var info = AudioSourceInfo{};
    if (fw_audio_source_get_info(source, &info) != k_ra8_err_not_initialized) {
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

    const buffer = AudioBuffer{ .data = &capture, .capacity = info.frame_bytes };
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

pub fn main() void {
    core.log.init();
    const bringup_cfg: board.bringup.Cfg = .{ .console_baud = console_baud_val };
    var bringup_out: board.bringup.Rates = .{};
    const bringup_err = board.bringup.run(&bringup_cfg, &bringup_out);
    _ = board.console_stream.open(@ptrCast(&uart));
    _ = io.abi.ra8_io_log_attach(&uart);
    print("audio_memory_source_demo: boot\r\n");
    if (bringup_err != k_ra8_ok) {
        print("audio_memory_source_demo: bringup FAIL\r\n");
        _ = hal.abi.ra8_sci_flush(uart_chan);
        while (true) {}
    }

    if (runDemo() == k_ra8_ok) {
        print("audio_memory_source_demo: memory source PASS\r\n");
    } else {
        print("audio_memory_source_demo: memory source FAIL\r\n");
    }

    _ = hal.abi.ra8_sci_flush(uart_chan);
    while (true) {}
}

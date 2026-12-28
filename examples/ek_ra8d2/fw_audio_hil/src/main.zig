//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 Cortex-M85 HIL validation for `fw_audio` (`RA8FW-1706`).
//! Exercises the `fw_audio` in-memory PCM source facade (get_info, capture,
//! frame validation, stop) across 1,024 48 kHz stereo S16LE frames and
//! reports real Armv8-M DWT `CYCCNT` throughput over SCI8.

const std = @import("std");
const board = @import("ra8_board");
const fw_audio = @import("fw_audio");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const baud: u32 = 115_200;
const pcm_s16le: u8 = 0;
const channels_val: u8 = 2;
const valid_bits_val: u8 = 16;
const rate_hz: u32 = 48_000;
const frame_samples: u32 = 64;
const frame_bytes_val: u32 = frame_samples * channels_val * 2;
const pcm_words: usize = frame_bytes_val / 2;
const iters: u32 = 1024;

const demcr: *volatile u32 = @ptrFromInt(0xE000_EDFC);
const dwt_ctrl: *volatile u32 = @ptrFromInt(0xE000_1000);
const dwt_cyccnt: *volatile u32 = @ptrFromInt(0xE000_1004);

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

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

inline fn fw_audio_source_memory_init(source: *AudioSource, state: *AudioSourceMemoryState, frame: *const AudioFrame) u16 {
    return fw_audio.sourceMemoryInit(@ptrCast(source), @ptrCast(state), @ptrCast(frame));
}
inline fn fw_audio_source_get_info(source: *AudioSource, out_info: *AudioSourceInfo) u16 {
    return fw_audio.sourceGetInfo(@ptrCast(source), @ptrCast(out_info));
}
inline fn fw_audio_source_capture(source: *AudioSource, buffer: *const AudioBuffer, out_frame: *AudioFrame) u16 {
    return fw_audio.sourceCapture(@ptrCast(source), @ptrCast(buffer), @ptrCast(out_frame));
}
inline fn fw_audio_source_stop(source: *AudioSource) u16 {
    return fw_audio.sourceStop(@ptrCast(source));
}

var src_pcm: [pcm_words]i16 = undefined;
var dst_pcm: [pcm_words]i16 = undefined;
var mem_state: AudioSourceMemoryState = .{};

fn emit(s: []const u8) void {
    _ = board.console.write(s);
    _ = board.console.flush();
}

fn emitU32(val_in: u32) void {
    var buf: [12]u8 = undefined;
    var n: usize = 0;
    var v = val_in;
    if (v == 0) {
        buf[0] = '0';
        n = 1;
    } else {
        while (v > 0 and n < buf.len) : (n += 1) {
            buf[n] = @intCast('0' + (v % 10));
            v /= 10;
        }
    }
    var rev: [12]u8 = undefined;
    for (0..n) |i| rev[i] = buf[n - 1 - i];
    emit(rev[0..n]);
}

fn dwtEnable() void {
    demcr.* |= (1 << 24);
    dwt_cyccnt.* = 0;
    dwt_ctrl.* |= 1;
    asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
}

fn runAudioBench(cpu_hz: u32) bool {
    for (&src_pcm, 0..) |*s, i| {
        const x: i32 = @intCast((i * 37) & 0x3FFF);
        s.* = @intCast(x - 8192);
    }

    const seed_frame: AudioFrame = .{
        .data = &src_pcm,
        .bytes = frame_bytes_val,
        .sample_count = frame_samples,
        .sample_rate_hz = rate_hz,
        .timestamp_ms = 0,
        .channels = channels_val,
        .valid_bits = valid_bits_val,
        .format = pcm_s16le,
    };
    if (fw_audio.validateFrame(&seed_frame) != .ok) return false;

    var src: AudioSource = .{};
    if (fw_audio_source_memory_init(&src, &mem_state, &seed_frame) != k_ra8_ok) return false;

    var info: AudioSourceInfo = .{};
    if (fw_audio_source_get_info(&src, &info) != k_ra8_ok) return false;
    if (info.sample_rate_hz != rate_hz or info.channels != channels_val or info.frame_bytes != frame_bytes_val) {
        return false;
    }

    const dst_buf: AudioBuffer = .{ .data = &dst_pcm, .capacity = frame_bytes_val };
    dwtEnable();
    const t0 = dwt_cyccnt.*;
    var acc: i64 = 0;
    var iter: u32 = 0;
    while (iter < iters) : (iter += 1) {
        var frame: AudioFrame = .{};
        if (fw_audio_source_capture(&src, &dst_buf, &frame) != k_ra8_ok) return false;
        if (fw_audio.validateFrame(&frame) != .ok) return false;
        if (frame.bytes != frame_bytes_val) return false;
        acc += dst_pcm[iter & (pcm_words - 1)];
    }
    const cyc = dwt_cyccnt.* -% t0;
    if (fw_audio_source_stop(&src) != k_ra8_ok) return false;

    emit("AUDIO_METRIC|cpu_hz=");
    emitU32(cpu_hz);
    emit("|frames=");
    emitU32(iters);
    emit("|bytes=");
    emitU32(iters * frame_bytes_val);
    emit("|cyccnt=");
    emitU32(cyc);
    emit("|cyc_per_frame=");
    emitU32(cyc / iters);
    emit("|chk=");
    emitU32(@truncate(@as(u64, @bitCast(acc))));
    emit("\r\n");
    emit("fw_audio_hil: frames=1024 rate=48000 PASS\r\n");
    return true;
}

pub fn main() void {
    const cfg: BringupCfg = .{ .console_baud = baud };
    var out: BringupOut = .{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) {
        emit("fw_audio_hil: FAIL bringup\r\n");
        while (true) asm volatile ("wfi");
    }
    if (!runAudioBench(out.cpuclk0_hz)) {
        emit("fw_audio_hil: FAIL check\r\n");
    }
    while (true) asm volatile ("wfi");
}

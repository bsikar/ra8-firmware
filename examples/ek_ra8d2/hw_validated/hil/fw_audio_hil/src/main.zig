//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 Cortex-M85 HIL validation for `fw_audio` (`RA8FW-1706`).
//! Exercises the `fw_audio` in-memory PCM source facade (get_info, capture,
//! frame validation, stop) across 1,024 48 kHz stereo S16LE frames and
//! reports real Armv8-M DWT `CYCCNT` throughput over SCI8.

const std = @import("std");
pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_baud: u32 = 115_200;
const k_pcm_s16le: u8 = 0;
const k_channels: u8 = 2;
const k_valid_bits: u8 = 16;
const k_rate_hz: u32 = 48_000;
const k_frame_samples: u32 = 64;
const k_frame_bytes: u32 = k_frame_samples * k_channels * 2;
const k_pcm_words: usize = k_frame_bytes / 2;
const k_iters: u32 = 1024;

const k_demcr: *volatile u32 = @ptrFromInt(0xE000_EDFC);
const k_dwt_ctrl: *volatile u32 = @ptrFromInt(0xE000_1000);
const k_dwt_cyccnt: *volatile u32 = @ptrFromInt(0xE000_1004);

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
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

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn fw_audio_frame_validate(frame: ?*const AudioFrame) callconv(.c) u16;
extern fn fw_audio_source_memory_init(
    source: *AudioSource,
    state: *AudioSourceMemoryState,
    frame: *const AudioFrame,
) callconv(.c) u16;
extern fn fw_audio_source_get_info(source: *AudioSource, out_info: *AudioSourceInfo) callconv(.c) u16;
extern fn fw_audio_source_capture(
    source: *AudioSource,
    buffer: *const AudioBuffer,
    out_frame: *AudioFrame,
) callconv(.c) u16;
extern fn fw_audio_source_stop(source: *AudioSource) callconv(.c) u16;

var s_src_pcm: [k_pcm_words]i16 = undefined;
var s_dst_pcm: [k_pcm_words]i16 = undefined;
var s_mem_state: AudioSourceMemoryState = .{};

fn emit(s: []const u8) void {
    _ = ra8_board_uart_console_write(s.ptr, s.len);
    _ = ra8_board_uart_console_flush();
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
    k_demcr.* |= (1 << 24);
    k_dwt_cyccnt.* = 0;
    k_dwt_ctrl.* |= 1;
    asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
}

fn runAudioBench(cpu_hz: u32) bool {
    for (&s_src_pcm, 0..) |*s, i| {
        const x: i32 = @intCast((i * 37) & 0x3FFF);
        s.* = @intCast(x - 8192);
    }

    const seed_frame: AudioFrame = .{
        .data = &s_src_pcm,
        .bytes = k_frame_bytes,
        .sample_count = k_frame_samples,
        .sample_rate_hz = k_rate_hz,
        .timestamp_ms = 0,
        .channels = k_channels,
        .valid_bits = k_valid_bits,
        .format = k_pcm_s16le,
    };
    if (fw_audio_frame_validate(&seed_frame) != k_ra8_ok) return false;

    var src: AudioSource = .{};
    if (fw_audio_source_memory_init(&src, &s_mem_state, &seed_frame) != k_ra8_ok) return false;

    var info: AudioSourceInfo = .{};
    if (fw_audio_source_get_info(&src, &info) != k_ra8_ok) return false;
    if (info.sample_rate_hz != k_rate_hz or info.channels != k_channels or info.frame_bytes != k_frame_bytes) {
        return false;
    }

    const dst_buf: AudioBuffer = .{ .data = &s_dst_pcm, .capacity = k_frame_bytes };
    dwtEnable();
    const t0 = k_dwt_cyccnt.*;
    var acc: i64 = 0;
    var iter: u32 = 0;
    while (iter < k_iters) : (iter += 1) {
        var frame: AudioFrame = std.mem.zeroes(AudioFrame);
        if (fw_audio_source_capture(&src, &dst_buf, &frame) != k_ra8_ok) return false;
        if (fw_audio_frame_validate(&frame) != k_ra8_ok) return false;
        if (frame.bytes != k_frame_bytes) return false;
        acc += s_dst_pcm[iter & (k_pcm_words - 1)];
    }
    const cyc = k_dwt_cyccnt.* -% t0;
    if (fw_audio_source_stop(&src) != k_ra8_ok) return false;

    emit("AUDIO_METRIC|cpu_hz=");
    emitU32(cpu_hz);
    emit("|frames=");
    emitU32(k_iters);
    emit("|bytes=");
    emitU32(k_iters * k_frame_bytes);
    emit("|cyccnt=");
    emitU32(cyc);
    emit("|cyc_per_frame=");
    emitU32(cyc / k_iters);
    emit("|chk=");
    emitU32(@truncate(@as(u64, @bitCast(acc))));
    emit("\r\n");
    emit("fw_audio_hil: frames=1024 rate=48000 PASS\r\n");
    return true;
}

pub fn main() void {
    const cfg: BringupCfg = .{ .console_baud = k_baud };
    var out: BringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) {
        emit("fw_audio_hil: FAIL bringup\r\n");
        while (true) asm volatile ("wfi");
    }
    if (!runAudioBench(out.cpuclk0_hz)) {
        emit("fw_audio_hil: FAIL check\r\n");
    }
    while (true) asm volatile ("wfi");
}

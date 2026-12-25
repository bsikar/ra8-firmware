//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Interrupt-driven onboard PDM microphone recorder for camera servers.

const std = @import("std");
const c = @import("c6_api.zig");
const wav = @import("wav");
const board_zig = @import("ra8_board_ek_ra8d2");

var s_audio_source: c.fw_audio_source_t = undefined;
var s_audio_state: c.fw_audio_source_pdm_state_t = undefined;
var s_audio_frame: [wav.frame_samples]i32 align(4) = @splat(0);

var s_audio_ring: [wav.bank_count][wav.ring_samples]i32 align(32) linksection(".sdram_data") =
    @splat(@splat(0));
var s_audio_wav: [wav.wav_capacity]u8 align(8) linksection(".sdram_data") = @splat(0);

var s_audio_active_bank: u8 = 0;
var s_audio_banks: [wav.bank_count]wav.AudioBank = .{ .{}, .{} };

fn onAudioFrame(ctx: ?*anyopaque, frame_opt: ?*const c.fw_audio_frame_t) callconv(.c) void {
    _ = ctx;
    const frame = frame_opt orelse return;
    const data_ptr = frame.data orelse return;
    if (frame.format != c.k_ra8_audio_format_pcm_s32le) return;

    const bank: usize = @atomicLoad(u8, &s_audio_active_bank, .monotonic);
    if (bank >= wav.bank_count) return;
    const meta = &s_audio_banks[bank];
    const samples: [*]const i32 = @ptrCast(@alignCast(data_ptr));
    const n: usize = @min(@as(usize, frame.sample_count), wav.frame_samples);
    wav.appendFrame(&s_audio_ring[bank], meta, samples[0..n], frame.timestamp_ms);
}

pub export fn c6_cam_audio_start() callconv(.c) c.ra8_err_t {
    var err = board_zig.pdm.micRoute();
    if (err != c.k_ra8_ok) return err;

    var board = std.mem.zeroes(board_zig.pdm.MicConfig);
    err = board_zig.pdm.micGetConfig(board_zig.pdm.mic1, &board);
    if (err != c.k_ra8_ok) return err;
    if (board.sample_rate_hz != wav.rate_hz) return c.k_ra8_err_invalid_state;

    const pdm_cfg: *const c.ra8_pdm_channel_cfg_t = @ptrCast(&board.pdm);
    const cfg: c.fw_audio_source_pdm_cfg_t = .{
        .pdm = pdm_cfg.*,
        .sample_rate_hz = board.sample_rate_hz,
        .samples_per_frame = wav.frame_samples,
        .settle_ms = wav.settle_ms,
        .discard_samples = wav.discard_samples,
        .poll_attempts = wav.poll_attempts,
        .channel = board.channel,
        .valid_bits = board.valid_bits,
        .irq_priority = wav.irq_priority,
    };
    err = c.fw_audio_source_pdm_init(&s_audio_source, &s_audio_state, &cfg);
    if (err != c.k_ra8_ok) return err;

    const buffer: c.fw_audio_buffer_t = .{
        .data = &s_audio_frame,
        .capacity = @sizeOf(@TypeOf(s_audio_frame)),
    };
    err = c.fw_audio_source_stream_start(&s_audio_source, &buffer, onAudioFrame, null);
    if (err != c.k_ra8_ok) {
        _ = c.fw_audio_source_stop(&s_audio_source);
    }
    return err;
}

pub export fn c6_cam_audio_snapshot_wav(
    out_wav_opt: ?*?[*]const u8,
    out_bytes_opt: ?*u32,
    out_timestamp_ms_opt: ?*u32,
) callconv(.c) c.ra8_err_t {
    const out_wav = out_wav_opt orelse return c.k_ra8_err_null_ptr;
    const out_bytes = out_bytes_opt orelse return c.k_ra8_err_null_ptr;
    const out_timestamp_ms = out_timestamp_ms_opt orelse return c.k_ra8_err_null_ptr;

    out_wav.* = null;
    out_bytes.* = 0;
    out_timestamp_ms.* = 0;

    const saved_primask = enterCritical();
    const snapshot_bank: u8 = @atomicLoad(u8, &s_audio_active_bank, .monotonic);
    const samples = s_audio_banks[snapshot_bank].sample_count;
    if (samples == 0) {
        exitCritical(saved_primask);
        return c.k_ra8_err_no_data;
    }
    const write = s_audio_banks[snapshot_bank].write_index;
    const timestamp_ms = s_audio_banks[snapshot_bank].oldest_timestamp_ms;
    const capture_bank: u8 = snapshot_bank ^ 1;
    s_audio_banks[capture_bank] = .{};
    @atomicStore(u8, &s_audio_active_bank, capture_bank, .monotonic);
    exitCritical(saved_primask);

    out_bytes.* = wav.encodeSnapshot(&s_audio_ring[snapshot_bank], samples, write, &s_audio_wav);
    out_wav.* = &s_audio_wav;
    out_timestamp_ms.* = timestamp_ms;
    return c.k_ra8_ok;
}

inline fn enterCritical() u32 {
    const primask = asm volatile ("mrs %[ret], primask"
        : [ret] "=r" (-> u32),
    );
    asm volatile ("cpsid i" ::: .{ .memory = true });
    return primask;
}

inline fn exitCritical(primask: u32) void {
    asm volatile ("msr primask, %[val]"
        :
        : [val] "r" (primask),
        : .{ .memory = true });
}

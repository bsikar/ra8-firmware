//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Interrupt-driven onboard PDM microphone recorder for camera servers.

const core = @import("fw_core");
const hal = @import("ra8_hal");
const wav = @import("wav");
const board_zig = @import("ra8_board_ek_ra8d2");

const Ra8Err = core.err.Err;
const no_data: Ra8Err = 0x10A;
const ra8_audio_format_pcm_s32le: u8 = 1;
const ra8_pdm_hpf_h_count: usize = 2;
const ra8_pdm_comp_h_count: usize = 11;
const ra8_pdm_lpf_h1_count: usize = 20;

const FwAudioBuffer = extern struct {
    data: ?*anyopaque = null,
    capacity: u32 = 0,
};

const FwAudioFrame = extern struct {
    data: ?*const anyopaque = null,
    bytes: u32 = 0,
    sample_count: u32 = 0,
    sample_rate_hz: u32 = 0,
    timestamp_ms: u32 = 0,
    channels: u8 = 0,
    format: u8 = 0,
    _pad: [2]u8 = .{ 0, 0 },
};

const FwAudioFrameCallback = *const fn (?*anyopaque, ?*const FwAudioFrame) callconv(.c) void;

const FwAudioSource = extern struct {
    iface: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const Ra8PdmChannelCfg = extern struct {
    sound_detect_lower: i32 = 0,
    sound_detect_upper: i32 = 0,
    short_circuit_high: u16 = 0,
    short_circuit_low: u16 = 0,
    hpf_h: [ra8_pdm_hpf_h_count]u16 = @splat(0),
    comp_h: [ra8_pdm_comp_h_count]u16 = @splat(0),
    lpf_h1: [ra8_pdm_lpf_h1_count]u16 = @splat(0),
    clk_div: u8 = 0,
    sinc_order: u8 = 0,
    sinc_ratio: u8 = 0,
    sinc_shift: u8 = 0,
    hpf_shift: u8 = 0,
    hpf_k: u8 = 0,
    lpf_h0: u8 = 0,
    data_edge: u8 = 0,
    pcm_width: u8 = 0,
    short_circuit_enable: bool = false,
};

const FwAudioSourcePdmCfg = extern struct {
    pdm: Ra8PdmChannelCfg = .{},
    sample_rate_hz: u32 = 0,
    samples_per_frame: u32 = 0,
    settle_ms: u32 = 0,
    discard_samples: u32 = 0,
    poll_attempts: u32 = 0,
    channel: u8 = 0,
    valid_bits: u8 = 0,
    irq_priority: u8 = 0,
};

const FwAudioSourcePdmState = extern struct {
    buffer: FwAudioBuffer = .{},
    cb: ?FwAudioFrameCallback = null,
    cb_ctx: ?*anyopaque = null,
    sample_rate_hz: u32 = 0,
    samples_per_frame: u32 = 0,
    poll_attempts: u32 = 0,
    write_idx: u32 = 0,
    discard_remaining: u32 = 0,
    channel: u8 = 0,
    valid_bits: u8 = 0,
    streaming: bool = false,
};

const fw_audio = @import("fw_audio");
inline fn fw_audio_source_stream_start(
    source: ?*FwAudioSource,
    buffer: ?*const FwAudioBuffer,
    cb: ?FwAudioFrameCallback,
    ctx: ?*anyopaque,
) Ra8Err {
    return fw_audio.sourceStreamStart(@ptrCast(@alignCast(source)), @ptrCast(@alignCast(buffer)), @ptrCast(cb), ctx);
}
inline fn fw_audio_source_stop(source: ?*FwAudioSource) Ra8Err {
    return fw_audio.sourceStop(@ptrCast(@alignCast(source)));
}

var audio_source: FwAudioSource = undefined;
var audio_state: FwAudioSourcePdmState = undefined;
var audio_frame: [wav.frame_samples]i32 align(4) = @splat(0);

var audio_ring: [wav.bank_count][wav.ring_samples]i32 align(32) linksection(".sdram_data") =
    @splat(@splat(0));
var audio_wav: [wav.wav_capacity]u8 align(8) linksection(".sdram_data") = @splat(0);

var audio_active_bank: u8 = 0;
var audio_banks: [wav.bank_count]wav.AudioBank = .{ .{}, .{} };

fn onAudioFrame(ctx: ?*anyopaque, frame_opt: ?*const FwAudioFrame) callconv(.c) void {
    _ = ctx;
    const frame = frame_opt orelse return;
    const data_ptr = frame.data orelse return;
    if (frame.format != ra8_audio_format_pcm_s32le) return;

    const bank: usize = @atomicLoad(u8, &audio_active_bank, .monotonic);
    if (bank >= wav.bank_count) return;
    const meta = &audio_banks[bank];
    const samples: [*]const i32 = @ptrCast(@alignCast(data_ptr));
    const n: usize = @min(@as(usize, frame.sample_count), wav.frame_samples);
    wav.appendFrame(&audio_ring[bank], meta, samples[0..n], frame.timestamp_ms);
}

pub fn start() Ra8Err {
    var err = board_zig.pdm.micRoute();
    if (err != core.err.ok) return err;

    var board: board_zig.pdm.MicConfig = undefined;
    err = board_zig.pdm.micGetConfig(board_zig.pdm.mic1, &board);
    if (err != core.err.ok) return err;
    if (board.sample_rate_hz != wav.rate_hz) return core.err.invalid_state;

    const pdm_cfg: *const Ra8PdmChannelCfg = @ptrCast(&board.pdm);
    const cfg: FwAudioSourcePdmCfg = .{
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
    err = hal.abi.fw_audio_source_pdm_init(&audio_source, &audio_state, &cfg);
    if (err != core.err.ok) return err;

    const buffer: FwAudioBuffer = .{
        .data = &audio_frame,
        .capacity = @sizeOf(@TypeOf(audio_frame)),
    };
    err = fw_audio_source_stream_start(&audio_source, &buffer, onAudioFrame, null);
    if (err != core.err.ok) {
        _ = fw_audio_source_stop(&audio_source);
    }
    return err;
}

pub fn snapshotWav(
    out_wav_opt: ?*?[*]const u8,
    out_bytes_opt: ?*u32,
    out_timestamp_ms_opt: ?*u32,
) Ra8Err {
    const out_wav = out_wav_opt orelse return core.err.null_ptr;
    const out_bytes = out_bytes_opt orelse return core.err.null_ptr;
    const out_timestamp_ms = out_timestamp_ms_opt orelse return core.err.null_ptr;

    out_wav.* = null;
    out_bytes.* = 0;
    out_timestamp_ms.* = 0;

    const saved_primask = enterCritical();
    const snapshot_bank: u8 = @atomicLoad(u8, &audio_active_bank, .monotonic);
    const samples = audio_banks[snapshot_bank].sample_count;
    if (samples == 0) {
        exitCritical(saved_primask);
        return no_data;
    }
    const write = audio_banks[snapshot_bank].write_index;
    const timestamp_ms = audio_banks[snapshot_bank].oldest_timestamp_ms;
    const capture_bank: u8 = snapshot_bank ^ 1;
    audio_banks[capture_bank] = .{};
    @atomicStore(u8, &audio_active_bank, capture_bank, .monotonic);
    exitCritical(saved_primask);

    out_bytes.* = wav.encodeSnapshot(&audio_ring[snapshot_bank], samples, write, &audio_wav);
    out_wav.* = &audio_wav;
    out_timestamp_ms.* = timestamp_ms;
    return core.err.ok;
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

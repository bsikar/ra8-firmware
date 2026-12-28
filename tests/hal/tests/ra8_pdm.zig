//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the PDM-IF driver, board mic policy and audio source.

const std = @import("std");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const fw_audio = @import("fw_audio");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");
const fw_core = @import("fw_core");

const FwAudioSourcePdmCfg = extern struct {
    pdm: hal.pdm.Config = .{},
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
    info: fw_audio.Info = .{},
    poll_attempts: u32 = 0,
    stream_data: ?*anyopaque = null,
    stream_callback: ?fw_audio.FrameCallback = null,
    stream_ctx: ?*anyopaque = null,
    stream_filled: u32 = 0,
    stream_timestamp_ms: u32 = 0,
    channel: u8 = 0,
    irq_priority: u8 = 0,
    initialized: bool = false,
    streaming: bool = false,
};

const t_sinc_dec: u16 = 0x7C;
const t_sinc_range: u16 = 0x05;
const t_hpf_s0: u16 = 0x3F61;
const t_hpf_k1: u16 = 0x3EC1;
const t_hpf_h0: u16 = 0x4000;
const t_hpf_h1: u16 = 0xC000;
const t_comp_tap: u16 = 0x1FE8;
const t_lpf_h0: u16 = 0x0400;
const t_lpf_tap: u16 = 0x1FF8;
const t_comp_last: usize = 10;
const t_lpf_last: usize = 19;

const t_fifo_over_cap: u32 = 10;
const t_sample_pos: u32 = 0x12345;
const t_sample_neg1: u32 = 0xFFFFF;
const t_sample_min: u32 = 0x80000;

const test_ch: u8 = 2;

const t_src_rate_hz: u32 = 16000;
const t_src_samples: u32 = 4;
const t_src_bytes: u32 = 16;
const t_src_attempts: u32 = 4;
const t_src_discards: u32 = 2;
const t_src_burst: u32 = 6;
const t_src_remainder: u32 = 2;
const t_src_overflow: u32 = 0x40000000;
const t_src_ts_first: u32 = 5;
const t_src_ts_second: u32 = 7;

const t_src_valid_bits: u8 = 20;
const t_src_priority: u8 = 5;
const t_src_settle_ms: u8 = 2;
const t_src_misalign: usize = 1;

var stream_calls: u32 = 0;
var stream_samples: u32 = 0;
var stream_first: i32 = 0;
var stream_ctx_ok: bool = true;

var frame_calls: u32 = 0;
var frame_last: fw_audio.Frame = .{};
var frame_samples: [t_src_samples]i32 = @splat(0);
var frame_ctx_ok: bool = true;

fn streamCallback(ctx: ?*anyopaque, samples: ?[*]const i32, count: u32) callconv(.c) void {
    if (@intFromPtr(ctx) != @intFromPtr(&stream_calls)) {
        stream_ctx_ok = false;
    }
    stream_calls += 1;
    stream_samples += count;
    stream_first = samples.?[0];
}

fn frameCallback(ctx: ?*anyopaque, frame: ?*const fw_audio.Frame) callconv(.c) void {
    if (@intFromPtr(ctx) != @intFromPtr(&frame_calls)) {
        frame_ctx_ok = false;
    }
    frame_calls += 1;
    frame_last = frame.?.*;
    const src: [*]const i32 = @ptrCast(@alignCast(frame.?.*.data.?));
    @memcpy(&frame_samples, src[0..t_src_samples]);
}

fn prep() void {
    mocks.ra8_fake_mmio_reset();
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_isr_init();
    stream_calls = 0;
    stream_samples = 0;
    stream_first = 0;
    stream_ctx_ok = true;
    frame_calls = 0;
    frame_last = .{};
    frame_samples = @splat(0);
    frame_ctx_ok = true;
}

fn makeCfg(cfg: *hal.pdm.Config) void {
    cfg.* = .{};
    cfg.*.sinc_order = 4;
    cfg.*.clock_div = 0;
    cfg.*.sinc_dec = @intCast(t_sinc_dec);
    cfg.*.sinc_range = @intCast(t_sinc_range);
    cfg.*.data_shift = 0;
    cfg.*.edge = 0;
    cfg.*.rx_threshold = 4;
    cfg.*.hpf_s0 = t_hpf_s0;
    cfg.*.hpf_k1 = t_hpf_k1;
    cfg.*.hpf_h[0] = t_hpf_h0;
    cfg.*.hpf_h[1] = t_hpf_h1;
    cfg.*.comp_h[0] = t_comp_tap;
    cfg.*.comp_h[t_comp_last] = t_comp_tap;
    cfg.*.lpf_h0 = t_lpf_h0;
    cfg.*.lpf_h1[0] = t_lpf_tap;
    cfg.*.lpf_h1[t_lpf_last] = t_lpf_tap;
}

fn stageFifo(count: u32, word: u32) void {
    soc.pdm.ra8_pdm_ch(test_ch).*.PDDSR = count;
    soc.pdm.ra8_pdm_ch(test_ch).*.PDDRR = word;
}

fn makeSourceCfg(cfg: *FwAudioSourcePdmCfg) void {
    cfg.* = .{};
    cfg.*.sample_rate_hz = t_src_rate_hz;
    cfg.*.samples_per_frame = t_src_samples;
    cfg.*.settle_ms = t_src_settle_ms;
    cfg.*.discard_samples = t_src_discards;
    cfg.*.poll_attempts = t_src_attempts;
    cfg.*.channel = test_ch;
    cfg.*.valid_bits = t_src_valid_bits;
    cfg.*.irq_priority = t_src_priority;
    makeCfg(&cfg.*.pdm);
}

fn openSource(
    source: *fw_audio.Source,
    state: *FwAudioSourcePdmState,
    priority: u8,
) !void {
    var cfg: FwAudioSourcePdmCfg = .{};
    makeSourceCfg(&cfg);
    cfg.irq_priority = priority;
    stageFifo(t_src_samples, t_sample_pos);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.fw_audio_source_pdm_init(source, state, &cfg));
}

test "pdm init/deinit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_deinit());
}

test "pdm configure" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_init());
    var cfg: hal.pdm.Config = .{};
    makeCfg(&cfg);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_configure(test_ch, &cfg));

    const reg = soc.pdm.ra8_pdm_ch(test_ch);
    try std.testing.expectEqual(@as(u32, 0x00000040), reg.*.PDMDSR);
    try std.testing.expectEqual(@as(u32, 0x057C0000), reg.*.PDSFCR);
    try std.testing.expectEqual(@as(u32, 0x00003F61), reg.*.PDHFCS0R);
    try std.testing.expectEqual(@as(u32, 0x00001FE8), reg.*.PDCFCHR[0]);
    try std.testing.expectEqual(@as(u32, 0x00001FE8), reg.*.PDCFCHR[10]);
    try std.testing.expectEqual(@as(u32, 0x00000400), reg.*.PDLFCH010R);
    try std.testing.expectEqual(@as(u32, 0x00001FF8), reg.*.PDLFCH1R[19]);
    try std.testing.expectEqual(@as(u32, 0x00000004), reg.*.PDDBCR);

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_pdm_configure(test_ch, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_pdm_configure(@intCast(ht.ra8_pdm_ch_count), &cfg));
}

test "pdm start + read_enable" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_start(test_ch));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << @intCast(test_ch)), soc.pdm.ra8_pdm().*.PDCSTRTR);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_read_enable(test_ch));
    try std.testing.expectEqual(@as(u32, 0x1), soc.pdm.ra8_pdm_ch(test_ch).*.PDDRCR);

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_pdm_start(@intCast(ht.ra8_pdm_ch_count)));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_pdm_read_enable(@intCast(ht.ra8_pdm_ch_count)));
}

test "pdm read samples" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_init());
    const reg = soc.pdm.ra8_pdm_ch(test_ch);
    var buf: [8]i32 = @splat(0);
    var got: u32 = 0;

    reg.*.PDDSR = 3;
    reg.*.PDDRR = t_sample_pos;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_read(test_ch, &buf, 8, &got));
    try std.testing.expectEqual(@as(u32, 3), got);
    try std.testing.expectEqual(@as(i32, 0x12345), buf[0]);

    reg.*.PDDSR = 1;
    reg.*.PDDRR = t_sample_neg1;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_read(test_ch, &buf, 8, &got));
    try std.testing.expectEqual(@as(u32, 1), got);
    try std.testing.expectEqual(@as(i32, -1), buf[0]);

    reg.*.PDDSR = t_fifo_over_cap;
    reg.*.PDDRR = t_sample_min;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_read(test_ch, &buf, 4, &got));
    try std.testing.expectEqual(@as(u32, 4), got);
    try std.testing.expectEqual(@as(i32, -524288), buf[3]);
}

test "pdm read validation" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_init());
    var buf: [4]i32 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_pdm_read(test_ch, null, 4, &got));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_pdm_read(test_ch, &buf, 4, null));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_pdm_read(@intCast(ht.ra8_pdm_ch_count), &buf, 4, &got));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_pdm_read(test_ch, &buf, 0, &got));
}

test "pdm stop" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_init());

    soc.pdm.ra8_pdm().*.PDCSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_stop(test_ch));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << @intCast(test_ch)), soc.pdm.ra8_pdm().*.PDCSTPTR);
    try std.testing.expectEqual(@as(u32, 0), soc.pdm.ra8_pdm_ch(test_ch).*.PDDRCR);

    soc.pdm.ra8_pdm().*.PDCSR = @as(u32, 1) << @intCast(test_ch);
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_pdm_stop(test_ch));

    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_pdm_stop(@intCast(ht.ra8_pdm_ch_count)));
}

test "pdm interrupt stream" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_read_enable(test_ch));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_pdm_stream_enable(test_ch, null, null, 5));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_pdm_stream_enable(test_ch, streamCallback, &stream_calls, std.math.maxInt(u8)),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_stream_enable(test_ch, streamCallback, &stream_calls, 5));
    try std.testing.expectEqual(
        @as(u32, @intCast(soc.pdm.ra8_pdm_pdicr_idre)),
        soc.pdm.ra8_pdm_ch(test_ch).*.PDICR & @as(u32, @intCast(soc.pdm.ra8_pdm_pdicr_idre)),
    );
    try std.testing.expectEqual(fw_core.err.exists, hal.abi.ra8_pdm_stream_enable(test_ch, streamCallback, &stream_calls, 5));

    soc.pdm.ra8_pdm_ch(test_ch).*.PDDSR = 3;
    soc.pdm.ra8_pdm_ch(test_ch).*.PDDRR = t_sample_neg1;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_irq_fire(soc.elc.ra8_elc_event_pdm_dat2));
    try std.testing.expect(stream_ctx_ok);
    try std.testing.expectEqual(@as(u32, 1), stream_calls);
    try std.testing.expectEqual(@as(u32, 3), stream_samples);
    try std.testing.expectEqual(@as(i32, -1), stream_first);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_stream_disable(test_ch));
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.pdm.ra8_pdm_ch(test_ch).*.PDICR & @as(u32, @intCast(soc.pdm.ra8_pdm_pdicr_idre)),
    );
    try std.testing.expectEqual(fw_core.err.not_initialized, hal.abi.ra8_pdm_stream_disable(test_ch));
}

test "pdm source config validation" {
    prep();
    var source: fw_audio.Source = .{};
    var state: FwAudioSourcePdmState = .{};
    var cfg: FwAudioSourcePdmCfg = .{};
    makeSourceCfg(&cfg);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.fw_audio_source_pdm_init(&source, null, &cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.fw_audio_source_pdm_init(&source, &state, null));

    cfg.sample_rate_hz = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.fw_audio_source_pdm_init(&source, &state, &cfg));
    makeSourceCfg(&cfg);
    cfg.samples_per_frame = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.fw_audio_source_pdm_init(&source, &state, &cfg));
    makeSourceCfg(&cfg);
    cfg.poll_attempts = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.fw_audio_source_pdm_init(&source, &state, &cfg));
    makeSourceCfg(&cfg);
    cfg.valid_bits = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.fw_audio_source_pdm_init(&source, &state, &cfg));
    makeSourceCfg(&cfg);
    cfg.samples_per_frame = t_src_overflow;
    try std.testing.expectEqual(fw_core.err.invalid_size, hal.abi.fw_audio_source_pdm_init(&source, &state, &cfg));

    try std.testing.expectEqual(@as(u32, 0), soc.pdm.ra8_pdm().*.PDCSTRTR);
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_pdm_deinit());
}

test "pdm source init + info" {
    prep();
    var source: fw_audio.Source = .{};
    var state: FwAudioSourcePdmState = .{};
    var cfg: FwAudioSourcePdmCfg = .{};
    makeSourceCfg(&cfg);
    stageFifo(t_src_samples, t_sample_pos);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.fw_audio_source_pdm_init(&source, &state, &cfg));

    try std.testing.expectEqual(@as(u32, 0x00000040), soc.pdm.ra8_pdm_ch(test_ch).*.PDMDSR);
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << @intCast(test_ch)), soc.pdm.ra8_pdm().*.PDCSTRTR);
    try std.testing.expectEqual(@as(u32, @intCast(soc.pdm.ra8_pdm_pddrcr_datre)), soc.pdm.ra8_pdm_ch(test_ch).*.PDDRCR);

    var info: fw_audio.Info = .{};
    try std.testing.expectEqual(fw_core.err.ok, fw_audio.sourceGetInfo(&source, &info));
    try std.testing.expectEqual(t_src_bytes, info.frame_bytes);
    try std.testing.expectEqual(t_src_samples, info.samples_per_frame);
    try std.testing.expectEqual(t_src_rate_hz, info.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 1), info.channels);
    try std.testing.expectEqual(t_src_valid_bits, info.valid_bits);
    try std.testing.expectEqual(ht.ra8_audio_format_pcm_s32le, info.format);
    try std.testing.expectEqual(fw_core.err.ok, fw_audio.sourceStop(&source));
}

test "pdm source capture" {
    prep();
    mocks.ra8_fake_time_reset();
    var source: fw_audio.Source = .{};
    var state: FwAudioSourcePdmState = .{};
    try openSource(&source, &state, t_src_priority);

    var pcm: [t_src_samples]i32 = @splat(0);
    const buffer: fw_audio.Buffer = .{
        .data = &pcm,
        .capacity = @sizeOf(@TypeOf(pcm)),
    };
    var frame: fw_audio.Frame = .{};
    mocks.ra8_fake_time_advance_ms(t_src_ts_first);
    stageFifo(t_src_samples, t_sample_neg1);
    try std.testing.expectEqual(fw_core.err.ok, fw_audio.sourceCapture(&source, &buffer, &frame));
    try std.testing.expectEqual(@intFromPtr(&pcm), @intFromPtr(frame.data));
    try std.testing.expectEqual(t_src_bytes, frame.bytes);
    try std.testing.expectEqual(t_src_samples, frame.sample_count);
    try std.testing.expectEqual(t_src_rate_hz, frame.sample_rate_hz);
    try std.testing.expectEqual(t_src_ts_first, frame.timestamp_ms);
    try std.testing.expectEqual(@as(u8, 1), frame.channels);
    try std.testing.expectEqual(t_src_valid_bits, frame.valid_bits);
    try std.testing.expectEqual(ht.ra8_audio_format_pcm_s32le, frame.format);
    try std.testing.expectEqual(@as(i32, -1), pcm[0]);
    try std.testing.expectEqual(@as(i32, -1), pcm[t_src_samples - 1]);
    try std.testing.expectEqual(fw_core.err.ok, fw_audio.sourceStop(&source));
}

test "pdm source capture faults" {
    prep();
    var source: fw_audio.Source = .{};
    var state: FwAudioSourcePdmState = .{};
    try openSource(&source, &state, t_src_priority);

    var pcm: [t_src_samples + 1]i32 = @splat(0);
    const pcm_bytes: [*]u8 = @ptrCast(&pcm);
    const misaligned: fw_audio.Buffer = .{
        .data = @ptrCast(pcm_bytes + t_src_misalign),
        .capacity = t_src_bytes,
    };
    const buffer: fw_audio.Buffer = .{
        .data = &pcm,
        .capacity = t_src_bytes,
    };
    var frame: fw_audio.Frame = .{};
    try std.testing.expectEqual(fw_core.err.invalid_arg, fw_audio.sourceCapture(&source, &misaligned, &frame));

    stageFifo(0, 0);
    try std.testing.expectEqual(fw_core.err.hw_timeout, fw_audio.sourceCapture(&source, &buffer, &frame));
    try std.testing.expect(frame.data == null);

    stageFifo(t_src_samples, t_sample_pos);
    state.channel = @intCast(ht.ra8_pdm_ch_count);
    try std.testing.expectEqual(fw_core.err.invalid_arg, fw_audio.sourceCapture(&source, &buffer, &frame));
    state.channel = test_ch;
    try std.testing.expectEqual(fw_core.err.ok, fw_audio.sourceStop(&source));
}

test "pdm source stop paths" {
    prep();
    var source: fw_audio.Source = .{};
    var state: FwAudioSourcePdmState = .{};
    try openSource(&source, &state, t_src_priority);
    const bound = source;

    soc.pdm.ra8_pdm().*.PDCSR = @as(u32, 1) << @intCast(test_ch);
    try std.testing.expectEqual(fw_core.err.hw_timeout, fw_audio.sourceStop(&source));
    try std.testing.expect(state.initialized);

    soc.pdm.ra8_pdm().*.PDCSR = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_deinit());
    try std.testing.expectEqual(fw_core.err.invalid_state, fw_audio.sourceStop(&source));
    try std.testing.expect(state.initialized);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pdm_init());
    try std.testing.expectEqual(fw_core.err.ok, fw_audio.sourceStop(&source));
    try std.testing.expect(!state.initialized);
    try std.testing.expect(source.iface == null);

    var info: fw_audio.Info = .{};
    var bound_mut = bound;
    try std.testing.expectEqual(fw_core.err.not_initialized, fw_audio.sourceStop(&bound_mut));
    try std.testing.expectEqual(fw_core.err.not_initialized, fw_audio.sourceGetInfo(&bound_mut, &info));

    var detached = bound;
    detached.ctx = null;
    try std.testing.expectEqual(fw_core.err.not_initialized, fw_audio.sourceStop(&detached));
    try std.testing.expectEqual(fw_core.err.not_initialized, fw_audio.sourceGetInfo(&detached, &info));
}

test "pdm source stream delivery" {
    prep();
    mocks.ra8_fake_time_reset();
    var source: fw_audio.Source = .{};
    var state: FwAudioSourcePdmState = .{};
    try openSource(&source, &state, t_src_priority);

    var assembly: [t_src_samples]i32 = @splat(0);
    const buffer: fw_audio.Buffer = .{
        .data = &assembly,
        .capacity = @sizeOf(@TypeOf(assembly)),
    };
    frame_calls = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        fw_audio.sourceStreamStart(&source, &buffer, frameCallback, &frame_calls),
    );
    try std.testing.expectEqual(
        @as(u32, @intCast(soc.pdm.ra8_pdm_pdicr_idre)),
        soc.pdm.ra8_pdm_ch(test_ch).*.PDICR & @as(u32, @intCast(soc.pdm.ra8_pdm_pdicr_idre)),
    );
    try std.testing.expectEqual(
        fw_core.err.exists,
        fw_audio.sourceStreamStart(&source, &buffer, frameCallback, &frame_calls),
    );

    mocks.ra8_fake_time_advance_ms(t_src_ts_first);
    stageFifo(t_src_burst, t_sample_pos);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_irq_fire(soc.elc.ra8_elc_event_pdm_dat2));
    try std.testing.expect(frame_ctx_ok);
    try std.testing.expectEqual(@as(u32, 1), frame_calls);
    try std.testing.expectEqual(t_src_bytes, frame_last.bytes);
    try std.testing.expectEqual(t_src_samples, frame_last.sample_count);
    try std.testing.expectEqual(t_src_ts_first, frame_last.timestamp_ms);
    try std.testing.expectEqual(@as(i32, @intCast(t_sample_pos)), frame_samples[t_src_samples - 1]);

    mocks.ra8_fake_time_advance_ms(t_src_ts_second);
    stageFifo(t_src_remainder, t_sample_neg1);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_irq_fire(soc.elc.ra8_elc_event_pdm_dat2));
    try std.testing.expectEqual(@as(u32, 2), frame_calls);
    try std.testing.expectEqual(t_src_ts_first, frame_last.timestamp_ms);
    try std.testing.expectEqual(@as(i32, @intCast(t_sample_pos)), frame_samples[1]);
    try std.testing.expectEqual(@as(i32, -1), frame_samples[2]);

    state.streaming = false;
    stageFifo(t_src_burst, t_sample_pos);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_irq_fire(soc.elc.ra8_elc_event_pdm_dat2));
    try std.testing.expectEqual(@as(u32, 2), frame_calls);
    state.streaming = true;
    try std.testing.expectEqual(fw_core.err.ok, fw_audio.sourceStop(&source));
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.pdm.ra8_pdm_ch(test_ch).*.PDICR & @as(u32, @intCast(soc.pdm.ra8_pdm_pdicr_idre)),
    );
}

test "pdm source stream start faults" {
    prep();
    var source: fw_audio.Source = .{};
    var state: FwAudioSourcePdmState = .{};
    try openSource(&source, &state, std.math.maxInt(u8));

    var assembly: [t_src_samples + 1]i32 = @splat(0);
    const asm_bytes: [*]u8 = @ptrCast(&assembly);
    const misaligned: fw_audio.Buffer = .{
        .data = @ptrCast(asm_bytes + t_src_misalign),
        .capacity = t_src_bytes,
    };
    const buffer: fw_audio.Buffer = .{
        .data = &assembly,
        .capacity = t_src_bytes,
    };
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        fw_audio.sourceStreamStart(&source, &misaligned, frameCallback, &frame_calls),
    );
    try std.testing.expect(!state.streaming);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        fw_audio.sourceStreamStart(&source, &buffer, frameCallback, &frame_calls),
    );
    try std.testing.expect(!state.streaming);
    try std.testing.expect(state.stream_data == null);
    try std.testing.expect(state.stream_callback == null);
    try std.testing.expect(state.stream_ctx == null);
    try std.testing.expectEqual(
        @as(u32, 0),
        soc.pdm.ra8_pdm_ch(test_ch).*.PDICR & @as(u32, @intCast(soc.pdm.ra8_pdm_pdicr_idre)),
    );

    state.irq_priority = t_src_priority;
    try std.testing.expectEqual(
        fw_core.err.ok,
        fw_audio.sourceStreamStart(&source, &buffer, frameCallback, &frame_calls),
    );
    try std.testing.expect(state.streaming);
    try std.testing.expectEqual(fw_core.err.ok, fw_audio.sourceStop(&source));
}

test "pdm source prepare faults" {
    prep();
    var source: fw_audio.Source = .{};
    var state: FwAudioSourcePdmState = .{};
    var cfg: FwAudioSourcePdmCfg = .{};
    makeSourceCfg(&cfg);

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.mstp.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 0), soc.pdm.ra8_pdm_ch(test_ch).*.PDMDSR);
    try std.testing.expectEqual(@as(u32, 0), soc.pdm.ra8_pdm().*.PDCSTRTR);
    try std.testing.expect(!state.initialized);
    try std.testing.expect(source.iface == null);
    mocks.ra8_fake_mmio_reset();

    stageFifo(0, 0);
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << @intCast(test_ch)), soc.pdm.ra8_pdm().*.PDCSTPTR);
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_pdm_deinit());
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the PDM-IF driver, board mic policy and audio source.

const std = @import("std");
const c = @import("c");
const ra8_core = @import("ra8_core");

const k_t_sinc_dec: u16 = 0x7C;
const k_t_sinc_range: u16 = 0x05;
const k_t_hpf_s0: u16 = 0x3F61;
const k_t_hpf_k1: u16 = 0x3EC1;
const k_t_hpf_h0: u16 = 0x4000;
const k_t_hpf_h1: u16 = 0xC000;
const k_t_comp_tap: u16 = 0x1FE8;
const k_t_lpf_h0: u16 = 0x0400;
const k_t_lpf_tap: u16 = 0x1FF8;
const k_t_comp_last: usize = 10;
const k_t_lpf_last: usize = 19;

const k_t_fifo_over_cap: u32 = 10;
const k_t_sample_pos: u32 = 0x12345;
const k_t_sample_neg1: u32 = 0xFFFFF;
const k_t_sample_min: u32 = 0x80000;

const k_test_ch: u8 = 2;

const k_t_src_rate_hz: u32 = 16000;
const k_t_src_samples: u32 = 4;
const k_t_src_bytes: u32 = 16;
const k_t_src_attempts: u32 = 4;
const k_t_src_discards: u32 = 2;
const k_t_src_burst: u32 = 6;
const k_t_src_remainder: u32 = 2;
const k_t_src_overflow: u32 = 0x40000000;
const k_t_src_ts_first: u32 = 5;
const k_t_src_ts_second: u32 = 7;

const k_t_src_valid_bits: u8 = 20;
const k_t_src_priority: u8 = 5;
const k_t_src_settle_ms: u8 = 2;
const k_t_src_misalign: usize = 1;

var s_stream_calls: u32 = 0;
var s_stream_samples: u32 = 0;
var s_stream_first: i32 = 0;
var s_stream_ctx_ok: bool = true;

var s_frame_calls: u32 = 0;
var s_frame_last: c.ra8_audio_frame_t = .{};
var s_frame_samples: [k_t_src_samples]i32 = @splat(0);
var s_frame_ctx_ok: bool = true;

fn streamCallback(ctx: ?*anyopaque, samples: [*c]const i32, count: u32) callconv(.c) void {
    if (@intFromPtr(ctx) != @intFromPtr(&s_stream_calls)) {
        s_stream_ctx_ok = false;
    }
    s_stream_calls += 1;
    s_stream_samples += count;
    s_stream_first = samples[0];
}

fn frameCallback(ctx: ?*anyopaque, frame: [*c]const c.ra8_audio_frame_t) callconv(.c) void {
    if (@intFromPtr(ctx) != @intFromPtr(&s_frame_calls)) {
        s_frame_ctx_ok = false;
    }
    s_frame_calls += 1;
    s_frame_last = frame.*;
    const src: [*]const i32 = @ptrCast(@alignCast(frame.*.data.?));
    @memcpy(&s_frame_samples, src[0..k_t_src_samples]);
}

fn prep() void {
    c.ra8_fake_mmio_reset();
    c.ra8_fake_mmap_reset();
    ra8_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_isr_init();
    s_stream_calls = 0;
    s_stream_samples = 0;
    s_stream_first = 0;
    s_stream_ctx_ok = true;
    s_frame_calls = 0;
    s_frame_last = .{};
    s_frame_samples = @splat(0);
    s_frame_ctx_ok = true;
}

fn makeCfg(cfg: *c.ra8_pdm_channel_cfg_t) void {
    cfg.* = .{};
    cfg.*.sinc_order = 4;
    cfg.*.clock_div = 0;
    cfg.*.sinc_dec = @intCast(k_t_sinc_dec);
    cfg.*.sinc_range = @intCast(k_t_sinc_range);
    cfg.*.data_shift = 0;
    cfg.*.edge = 0;
    cfg.*.rx_threshold = 4;
    cfg.*.hpf_s0 = k_t_hpf_s0;
    cfg.*.hpf_k1 = k_t_hpf_k1;
    cfg.*.hpf_h[0] = k_t_hpf_h0;
    cfg.*.hpf_h[1] = k_t_hpf_h1;
    cfg.*.comp_h[0] = k_t_comp_tap;
    cfg.*.comp_h[k_t_comp_last] = k_t_comp_tap;
    cfg.*.lpf_h0 = k_t_lpf_h0;
    cfg.*.lpf_h1[0] = k_t_lpf_tap;
    cfg.*.lpf_h1[k_t_lpf_last] = k_t_lpf_tap;
}

fn stageFifo(count: u32, word: u32) void {
    c.ra8_pdm_ch(k_test_ch).*.PDDSR = count;
    c.ra8_pdm_ch(k_test_ch).*.PDDRR = word;
}

fn makeSourceCfg(cfg: *c.ra8_audio_source_pdm_cfg_t) void {
    cfg.* = .{};
    cfg.*.sample_rate_hz = k_t_src_rate_hz;
    cfg.*.samples_per_frame = k_t_src_samples;
    cfg.*.settle_ms = k_t_src_settle_ms;
    cfg.*.discard_samples = k_t_src_discards;
    cfg.*.poll_attempts = k_t_src_attempts;
    cfg.*.channel = k_test_ch;
    cfg.*.valid_bits = k_t_src_valid_bits;
    cfg.*.irq_priority = k_t_src_priority;
    makeCfg(&cfg.*.pdm);
}

fn openSource(
    source: *c.ra8_audio_source_t,
    state: *c.ra8_audio_source_pdm_state_t,
    priority: u8,
) !void {
    var cfg: c.ra8_audio_source_pdm_cfg_t = .{};
    makeSourceCfg(&cfg);
    cfg.irq_priority = priority;
    stageFifo(k_t_src_samples, k_t_sample_pos);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_pdm_init(source, state, &cfg));
}

test "pdm init/deinit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_deinit());
}

test "pdm configure" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());
    var cfg: c.ra8_pdm_channel_cfg_t = .{};
    makeCfg(&cfg);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_configure(k_test_ch, &cfg));

    const reg = c.ra8_pdm_ch(k_test_ch);
    try std.testing.expectEqual(@as(u32, 0x00000040), reg.*.PDMDSR);
    try std.testing.expectEqual(@as(u32, 0x057C0000), reg.*.PDSFCR);
    try std.testing.expectEqual(@as(u32, 0x00003F61), reg.*.PDHFCS0R);
    try std.testing.expectEqual(@as(u32, 0x00001FE8), reg.*.PDCFCHR[0]);
    try std.testing.expectEqual(@as(u32, 0x00001FE8), reg.*.PDCFCHR[10]);
    try std.testing.expectEqual(@as(u32, 0x00000400), reg.*.PDLFCH010R);
    try std.testing.expectEqual(@as(u32, 0x00001FF8), reg.*.PDLFCH1R[19]);
    try std.testing.expectEqual(@as(u32, 0x00000004), reg.*.PDDBCR);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_pdm_configure(k_test_ch, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_pdm_configure(@intCast(c.k_ra8_pdm_ch_count), &cfg));
}

test "pdm start + read_enable" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_start(k_test_ch));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << @intCast(k_test_ch)), c.ra8_pdm().*.PDCSTRTR);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_read_enable(k_test_ch));
    try std.testing.expectEqual(@as(u32, 0x1), c.ra8_pdm_ch(k_test_ch).*.PDDRCR);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_pdm_start(@intCast(c.k_ra8_pdm_ch_count)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_pdm_read_enable(@intCast(c.k_ra8_pdm_ch_count)));
}

test "pdm read samples" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());
    const reg = c.ra8_pdm_ch(k_test_ch);
    var buf: [8]i32 = @splat(0);
    var got: u32 = 0;

    reg.*.PDDSR = 3;
    reg.*.PDDRR = k_t_sample_pos;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_read(k_test_ch, &buf, 8, &got));
    try std.testing.expectEqual(@as(u32, 3), got);
    try std.testing.expectEqual(@as(i32, 0x12345), buf[0]);

    reg.*.PDDSR = 1;
    reg.*.PDDRR = k_t_sample_neg1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_read(k_test_ch, &buf, 8, &got));
    try std.testing.expectEqual(@as(u32, 1), got);
    try std.testing.expectEqual(@as(i32, -1), buf[0]);

    reg.*.PDDSR = k_t_fifo_over_cap;
    reg.*.PDDRR = k_t_sample_min;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_read(k_test_ch, &buf, 4, &got));
    try std.testing.expectEqual(@as(u32, 4), got);
    try std.testing.expectEqual(@as(i32, -524288), buf[3]);
}

test "pdm read validation" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());
    var buf: [4]i32 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_pdm_read(k_test_ch, null, 4, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_pdm_read(k_test_ch, &buf, 4, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_pdm_read(@intCast(c.k_ra8_pdm_ch_count), &buf, 4, &got));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_pdm_read(k_test_ch, &buf, 0, &got));
}

test "pdm stop" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());

    c.ra8_pdm().*.PDCSR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_stop(k_test_ch));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << @intCast(k_test_ch)), c.ra8_pdm().*.PDCSTPTR);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_pdm_ch(k_test_ch).*.PDDRCR);

    c.ra8_pdm().*.PDCSR = @as(u32, 1) << @intCast(k_test_ch);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_pdm_stop(k_test_ch));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_pdm_stop(@intCast(c.k_ra8_pdm_ch_count)));
}

test "pdm interrupt stream" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_read_enable(k_test_ch));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_pdm_stream_enable(k_test_ch, null, null, 5));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_pdm_stream_enable(k_test_ch, streamCallback, &s_stream_calls, std.math.maxInt(u8)),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_stream_enable(k_test_ch, streamCallback, &s_stream_calls, 5));
    try std.testing.expectEqual(
        @as(u32, @intCast(c.k_ra8_pdm_pdicr_idre)),
        c.ra8_pdm_ch(k_test_ch).*.PDICR & @as(u32, @intCast(c.k_ra8_pdm_pdicr_idre)),
    );
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_pdm_stream_enable(k_test_ch, streamCallback, &s_stream_calls, 5));

    c.ra8_pdm_ch(k_test_ch).*.PDDSR = 3;
    c.ra8_pdm_ch(k_test_ch).*.PDDRR = k_t_sample_neg1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_irq_fire(c.k_ra8_elc_event_pdm_dat2));
    try std.testing.expect(s_stream_ctx_ok);
    try std.testing.expectEqual(@as(u32, 1), s_stream_calls);
    try std.testing.expectEqual(@as(u32, 3), s_stream_samples);
    try std.testing.expectEqual(@as(i32, -1), s_stream_first);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_stream_disable(k_test_ch));
    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_pdm_ch(k_test_ch).*.PDICR & @as(u32, @intCast(c.k_ra8_pdm_pdicr_idre)),
    );
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_pdm_stream_disable(k_test_ch));
}

test "pdm source config validation" {
    prep();
    var source: c.ra8_audio_source_t = .{};
    var state: c.ra8_audio_source_pdm_state_t = .{};
    var cfg: c.ra8_audio_source_pdm_cfg_t = .{};
    makeSourceCfg(&cfg);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_audio_source_pdm_init(&source, null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_audio_source_pdm_init(&source, &state, null));

    cfg.sample_rate_hz = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_audio_source_pdm_init(&source, &state, &cfg));
    makeSourceCfg(&cfg);
    cfg.samples_per_frame = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_audio_source_pdm_init(&source, &state, &cfg));
    makeSourceCfg(&cfg);
    cfg.poll_attempts = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_audio_source_pdm_init(&source, &state, &cfg));
    makeSourceCfg(&cfg);
    cfg.valid_bits = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_audio_source_pdm_init(&source, &state, &cfg));
    makeSourceCfg(&cfg);
    cfg.samples_per_frame = k_t_src_overflow;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_audio_source_pdm_init(&source, &state, &cfg));

    try std.testing.expectEqual(@as(u32, 0), c.ra8_pdm().*.PDCSTRTR);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_pdm_deinit());
}

test "pdm source init + info" {
    prep();
    var source: c.ra8_audio_source_t = .{};
    var state: c.ra8_audio_source_pdm_state_t = .{};
    var cfg: c.ra8_audio_source_pdm_cfg_t = .{};
    makeSourceCfg(&cfg);
    stageFifo(k_t_src_samples, k_t_sample_pos);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_pdm_init(&source, &state, &cfg));

    try std.testing.expectEqual(@as(u32, 0x00000040), c.ra8_pdm_ch(k_test_ch).*.PDMDSR);
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << @intCast(k_test_ch)), c.ra8_pdm().*.PDCSTRTR);
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_pdm_pddrcr_datre)), c.ra8_pdm_ch(k_test_ch).*.PDDRCR);

    var info: c.ra8_audio_source_info_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_get_info(&source, &info));
    try std.testing.expectEqual(k_t_src_bytes, info.frame_bytes);
    try std.testing.expectEqual(k_t_src_samples, info.samples_per_frame);
    try std.testing.expectEqual(k_t_src_rate_hz, info.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 1), info.channels);
    try std.testing.expectEqual(k_t_src_valid_bits, info.valid_bits);
    try std.testing.expectEqual(c.k_ra8_audio_format_pcm_s32le, info.format);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_stop(&source));
}

test "pdm source capture" {
    prep();
    c.ra8_fake_time_reset();
    var source: c.ra8_audio_source_t = .{};
    var state: c.ra8_audio_source_pdm_state_t = .{};
    try openSource(&source, &state, k_t_src_priority);

    var pcm: [k_t_src_samples]i32 = @splat(0);
    const buffer: c.ra8_audio_buffer_t = .{
        .data = &pcm,
        .capacity = @sizeOf(@TypeOf(pcm)),
    };
    var frame: c.ra8_audio_frame_t = .{};
    c.ra8_fake_time_advance_ms(k_t_src_ts_first);
    stageFifo(k_t_src_samples, k_t_sample_neg1);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_capture(&source, &buffer, &frame));
    try std.testing.expectEqual(@intFromPtr(&pcm), @intFromPtr(frame.data));
    try std.testing.expectEqual(k_t_src_bytes, frame.bytes);
    try std.testing.expectEqual(k_t_src_samples, frame.sample_count);
    try std.testing.expectEqual(k_t_src_rate_hz, frame.sample_rate_hz);
    try std.testing.expectEqual(k_t_src_ts_first, frame.timestamp_ms);
    try std.testing.expectEqual(@as(u8, 1), frame.channels);
    try std.testing.expectEqual(k_t_src_valid_bits, frame.valid_bits);
    try std.testing.expectEqual(c.k_ra8_audio_format_pcm_s32le, frame.format);
    try std.testing.expectEqual(@as(i32, -1), pcm[0]);
    try std.testing.expectEqual(@as(i32, -1), pcm[k_t_src_samples - 1]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_stop(&source));
}

test "pdm source capture faults" {
    prep();
    var source: c.ra8_audio_source_t = .{};
    var state: c.ra8_audio_source_pdm_state_t = .{};
    try openSource(&source, &state, k_t_src_priority);

    var pcm: [k_t_src_samples + 1]i32 = @splat(0);
    const pcm_bytes: [*]u8 = @ptrCast(&pcm);
    const misaligned: c.ra8_audio_buffer_t = .{
        .data = @ptrCast(pcm_bytes + k_t_src_misalign),
        .capacity = k_t_src_bytes,
    };
    const buffer: c.ra8_audio_buffer_t = .{
        .data = &pcm,
        .capacity = k_t_src_bytes,
    };
    var frame: c.ra8_audio_frame_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_audio_source_capture(&source, &misaligned, &frame));

    stageFifo(0, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_audio_source_capture(&source, &buffer, &frame));
    try std.testing.expect(frame.data == null);

    stageFifo(k_t_src_samples, k_t_sample_pos);
    state.channel = @intCast(c.k_ra8_pdm_ch_count);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_audio_source_capture(&source, &buffer, &frame));
    state.channel = k_test_ch;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_stop(&source));
}

test "pdm source stop paths" {
    prep();
    var source: c.ra8_audio_source_t = .{};
    var state: c.ra8_audio_source_pdm_state_t = .{};
    try openSource(&source, &state, k_t_src_priority);
    const bound = source;

    c.ra8_pdm().*.PDCSR = @as(u32, 1) << @intCast(k_test_ch);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_audio_source_stop(&source));
    try std.testing.expect(state.initialized);

    c.ra8_pdm().*.PDCSR = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_deinit());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_audio_source_stop(&source));
    try std.testing.expect(state.initialized);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_stop(&source));
    try std.testing.expect(!state.initialized);
    try std.testing.expect(source.iface == null);

    var info: c.ra8_audio_source_info_t = .{};
    var bound_mut = bound;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_audio_source_stop(&bound_mut));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_audio_source_get_info(&bound_mut, &info));

    var detached = bound;
    detached.ctx = null;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_audio_source_stop(&detached));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_audio_source_get_info(&detached, &info));
}

test "pdm source stream delivery" {
    prep();
    c.ra8_fake_time_reset();
    var source: c.ra8_audio_source_t = .{};
    var state: c.ra8_audio_source_pdm_state_t = .{};
    try openSource(&source, &state, k_t_src_priority);

    var assembly: [k_t_src_samples]i32 = @splat(0);
    const buffer: c.ra8_audio_buffer_t = .{
        .data = &assembly,
        .capacity = @sizeOf(@TypeOf(assembly)),
    };
    s_frame_calls = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_audio_source_stream_start(&source, &buffer, frameCallback, &s_frame_calls),
    );
    try std.testing.expectEqual(
        @as(u32, @intCast(c.k_ra8_pdm_pdicr_idre)),
        c.ra8_pdm_ch(k_test_ch).*.PDICR & @as(u32, @intCast(c.k_ra8_pdm_pdicr_idre)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_exists,
        c.ra8_audio_source_stream_start(&source, &buffer, frameCallback, &s_frame_calls),
    );

    c.ra8_fake_time_advance_ms(k_t_src_ts_first);
    stageFifo(k_t_src_burst, k_t_sample_pos);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_irq_fire(c.k_ra8_elc_event_pdm_dat2));
    try std.testing.expect(s_frame_ctx_ok);
    try std.testing.expectEqual(@as(u32, 1), s_frame_calls);
    try std.testing.expectEqual(k_t_src_bytes, s_frame_last.bytes);
    try std.testing.expectEqual(k_t_src_samples, s_frame_last.sample_count);
    try std.testing.expectEqual(k_t_src_ts_first, s_frame_last.timestamp_ms);
    try std.testing.expectEqual(@as(i32, @intCast(k_t_sample_pos)), s_frame_samples[k_t_src_samples - 1]);

    c.ra8_fake_time_advance_ms(k_t_src_ts_second);
    stageFifo(k_t_src_remainder, k_t_sample_neg1);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_irq_fire(c.k_ra8_elc_event_pdm_dat2));
    try std.testing.expectEqual(@as(u32, 2), s_frame_calls);
    try std.testing.expectEqual(k_t_src_ts_first, s_frame_last.timestamp_ms);
    try std.testing.expectEqual(@as(i32, @intCast(k_t_sample_pos)), s_frame_samples[1]);
    try std.testing.expectEqual(@as(i32, -1), s_frame_samples[2]);

    state.streaming = false;
    stageFifo(k_t_src_burst, k_t_sample_pos);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_irq_fire(c.k_ra8_elc_event_pdm_dat2));
    try std.testing.expectEqual(@as(u32, 2), s_frame_calls);
    state.streaming = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_stop(&source));
    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_pdm_ch(k_test_ch).*.PDICR & @as(u32, @intCast(c.k_ra8_pdm_pdicr_idre)),
    );
}

test "pdm source stream start faults" {
    prep();
    var source: c.ra8_audio_source_t = .{};
    var state: c.ra8_audio_source_pdm_state_t = .{};
    try openSource(&source, &state, std.math.maxInt(u8));

    var assembly: [k_t_src_samples + 1]i32 = @splat(0);
    const asm_bytes: [*]u8 = @ptrCast(&assembly);
    const misaligned: c.ra8_audio_buffer_t = .{
        .data = @ptrCast(asm_bytes + k_t_src_misalign),
        .capacity = k_t_src_bytes,
    };
    const buffer: c.ra8_audio_buffer_t = .{
        .data = &assembly,
        .capacity = k_t_src_bytes,
    };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_audio_source_stream_start(&source, &misaligned, frameCallback, &s_frame_calls),
    );
    try std.testing.expect(!state.streaming);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_audio_source_stream_start(&source, &buffer, frameCallback, &s_frame_calls),
    );
    try std.testing.expect(!state.streaming);
    try std.testing.expect(state.stream_data == null);
    try std.testing.expect(state.stream_callback == null);
    try std.testing.expect(state.stream_ctx == null);
    try std.testing.expectEqual(
        @as(u32, 0),
        c.ra8_pdm_ch(k_test_ch).*.PDICR & @as(u32, @intCast(c.k_ra8_pdm_pdicr_idre)),
    );

    state.irq_priority = k_t_src_priority;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_audio_source_stream_start(&source, &buffer, frameCallback, &s_frame_calls),
    );
    try std.testing.expect(state.streaming);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_audio_source_stop(&source));
}

test "pdm source prepare faults" {
    prep();
    var source: c.ra8_audio_source_t = .{};
    var state: c.ra8_audio_source_pdm_state_t = .{};
    var cfg: c.ra8_audio_source_pdm_cfg_t = .{};
    makeSourceCfg(&cfg);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c.ra8_mstp().*.MSTPCRC));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_pdm_ch(k_test_ch).*.PDMDSR);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_pdm().*.PDCSTRTR);
    try std.testing.expect(!state.initialized);
    try std.testing.expect(source.iface == null);
    c.ra8_fake_mmio_reset();

    stageFifo(0, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, @as(u32, 1) << @intCast(k_test_ch)), c.ra8_pdm().*.PDCSTPTR);
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_pdm_deinit());
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8 PDM-IF audio-source backend. Adapts bounded FIFO polling and the
//! interrupt stream to the generic facade while every buffer and all mutable
//! state stay with the caller.
//!
//! The PDM HAL and the millisecond clock stay `extern`, so the host fixture
//! in `test_ra8_pdm` substitutes them at link time exactly as
//! it did for the C implementation.

const common = @import("hal_common.zig");
const std = @import("std");
pub const abi = @import("audio_abi_types");
pub const pdm_core = @import("internal/audio_source_pdm.zig");
pub const core = struct {
    pub const format_pcm_s32le = abi.core.format_pcm_s32le;
    pub const capacityFits = abi.core.capacityFits;
    pub const pdmBufferAligned = pdm_core.pdmBufferAligned;
    pub const validatePdmCfg = pdm_core.validatePdmCfg;
    pub const pdmFrameBytes = pdm_core.pdmFrameBytes;
    pub const chunkLen = pdm_core.chunkLen;
    pub const ReadOutcome = pdm_core.ReadOutcome;
    pub const FillStatus = pdm_core.FillStatus;
    pub const PdmCfgFault = pdm_core.PdmCfgFault;
    pub const fillSamples = pdm_core.fillSamples;
};

/// `ra8_pdm_channel_cfg_t`: filter/mode registers for one channel.
pub const PdmChannelCfg = extern struct {
    sinc_order: u8 = 0,
    clock_div: u8 = 0,
    sinc_dec: u8 = 0,
    sinc_range: u8 = 0,
    data_shift: u8 = 0,
    edge: u8 = 0,
    hpf_shift: u8 = 0,
    cf_shift: u8 = 0,
    lpf_shift: u8 = 0,
    rx_threshold: u8 = 0,
    hpf_s0: u16 = 0,
    hpf_k1: u16 = 0,
    hpf_h: [2]u16 = @splat(0),
    comp_h: [11]u16 = @splat(0),
    lpf_h0: u16 = 0,
    lpf_h1: [20]u16 = @splat(0),
};

/// `fw_audio_source_pdm_cfg_t`.
pub const PdmCfg = extern struct {
    pdm: PdmChannelCfg = .{},
    sample_rate_hz: u32 = 0,
    samples_per_frame: u32 = 0,
    settle_ms: u32 = 0,
    discard_samples: u32 = 0,
    poll_attempts: u32 = 0,
    channel: u8 = 0,
    valid_bits: u8 = 0,
    irq_priority: u8 = 0,
};

/// `fw_audio_source_pdm_state_t`: caller-owned mutable backend state.
pub const PdmState = extern struct {
    info: abi.Info = .{},
    poll_attempts: u32 = 0,
    stream_data: ?*anyopaque = null,
    stream_callback: ?abi.FrameCallback = null,
    stream_ctx: ?*anyopaque = null,
    stream_filled: u32 = 0,
    stream_timestamp_ms: u32 = 0,
    channel: u8 = 0,
    irq_priority: u8 = 0,
    initialized: bool = false,
    streaming: bool = false,
};

const ptr_bytes = @sizeOf(usize);

comptime {
    // The coefficient block is 2-byte aligned, so the u32 policy fields that
    // follow it sit at 84 on every target this repo builds for.
    std.debug.assert(@sizeOf(PdmChannelCfg) == 82);
    std.debug.assert(@alignOf(PdmChannelCfg) == 2);
    std.debug.assert(@offsetOf(PdmChannelCfg, "hpf_s0") == 10);
    std.debug.assert(@offsetOf(PdmChannelCfg, "hpf_h") == 14);
    std.debug.assert(@offsetOf(PdmChannelCfg, "comp_h") == 18);
    std.debug.assert(@offsetOf(PdmChannelCfg, "lpf_h0") == 40);
    std.debug.assert(@offsetOf(PdmChannelCfg, "lpf_h1") == 42);

    std.debug.assert(@sizeOf(PdmCfg) == 108);
    std.debug.assert(@alignOf(PdmCfg) == 4);
    std.debug.assert(@offsetOf(PdmCfg, "sample_rate_hz") == 84);
    std.debug.assert(@offsetOf(PdmCfg, "samples_per_frame") == 88);
    std.debug.assert(@offsetOf(PdmCfg, "settle_ms") == 92);
    std.debug.assert(@offsetOf(PdmCfg, "discard_samples") == 96);
    std.debug.assert(@offsetOf(PdmCfg, "poll_attempts") == 100);
    std.debug.assert(@offsetOf(PdmCfg, "channel") == 104);
    std.debug.assert(@offsetOf(PdmCfg, "valid_bits") == 105);
    std.debug.assert(@offsetOf(PdmCfg, "irq_priority") == 106);

    // The four trailing bytes ride inside one pointer-sized slot, so the state
    // is 8 pointers wide on the host and 11 words on 32-bit Arm.
    std.debug.assert(@offsetOf(PdmState, "info") == 0);
    std.debug.assert(@offsetOf(PdmState, "poll_attempts") == 16);
    std.debug.assert(@offsetOf(PdmState, "stream_data") == std.mem.alignForward(usize, 20, ptr_bytes));
    std.debug.assert(@offsetOf(PdmState, "stream_callback") == @offsetOf(PdmState, "stream_data") + ptr_bytes);
    std.debug.assert(@offsetOf(PdmState, "stream_ctx") == @offsetOf(PdmState, "stream_data") + ptr_bytes * 2);
    std.debug.assert(@offsetOf(PdmState, "stream_filled") == @offsetOf(PdmState, "stream_data") + ptr_bytes * 3);
    std.debug.assert(@offsetOf(PdmState, "stream_timestamp_ms") == @offsetOf(PdmState, "stream_filled") + 4);
    std.debug.assert(@offsetOf(PdmState, "channel") == @offsetOf(PdmState, "stream_filled") + 8);
    std.debug.assert(@offsetOf(PdmState, "irq_priority") == @offsetOf(PdmState, "channel") + 1);
    std.debug.assert(@offsetOf(PdmState, "initialized") == @offsetOf(PdmState, "channel") + 2);
    std.debug.assert(@offsetOf(PdmState, "streaming") == @offsetOf(PdmState, "channel") + 3);
    std.debug.assert(
        @sizeOf(PdmState) == std.mem.alignForward(usize, @offsetOf(PdmState, "channel") + 4, ptr_bytes),
    );
}

/// `ra8_pdm_data_callback_t`.
pub const PdmDataCallback = *const fn (?*anyopaque, ?[*]const i32, u32) void;

pub const Hooks = struct {
    pdm_init: ?*const fn () u16 = null,
    pdm_deinit: ?*const fn () u16 = null,
    pdm_configure: ?*const fn (u8, *const PdmChannelCfg) u16 = null,
    pdm_start: ?*const fn (u8) u16 = null,
    pdm_read_enable: ?*const fn (u8) u16 = null,
    pdm_read: ?*const fn (u8, [*]i32, u32, *u32) u16 = null,
    pdm_stream_enable: ?*const fn (u8, ?PdmDataCallback, ?*anyopaque, u8) u16 = null,
    pdm_stop: ?*const fn (u8) u16 = null,
    time_ms: ?*const fn () u32 = null,
    delay_ms: ?*const fn (u32) void = null,
};

var hooks: Hooks = .{};

pub fn setHooks(next: Hooks) void {
    hooks = next;
}

inline fn ra8_pdm_init() u16 {
    if (hooks.pdm_init) |cb| return cb();
    const target = @import("pdm.zig").ra8_pdm_init;
    return common.coerceRet(u16, target());
}
inline fn ra8_pdm_deinit() u16 {
    if (hooks.pdm_deinit) |cb| return cb();
    const target = @import("pdm.zig").ra8_pdm_deinit;
    return common.coerceRet(u16, target());
}
inline fn ra8_pdm_configure(_p0: u8, _p1: *const PdmChannelCfg) u16 {
    if (hooks.pdm_configure) |cb| return cb(_p0, _p1);
    const target = @import("pdm.zig").ra8_pdm_configure;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_pdm_start(_p0: u8) u16 {
    if (hooks.pdm_start) |cb| return cb(_p0);
    const target = @import("pdm.zig").ra8_pdm_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_pdm_read_enable(_p0: u8) u16 {
    if (hooks.pdm_read_enable) |cb| return cb(_p0);
    const target = @import("pdm.zig").ra8_pdm_read_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_pdm_read(_p0: u8, _p1: [*]i32, _p2: u32, _p3: *u32) u16 {
    if (hooks.pdm_read) |cb| return cb(_p0, _p1, _p2, _p3);
    const target = @import("pdm.zig").ra8_pdm_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_pdm_stream_enable(_p0: u8, _p1: ?PdmDataCallback, _p2: ?*anyopaque, _p3: u8) u16 {
    if (hooks.pdm_stream_enable) |cb| return cb(_p0, _p1, _p2, _p3);
    const target = @import("pdm.zig").ra8_pdm_stream_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_pdm_stop(_p0: u8) u16 {
    if (hooks.pdm_stop) |cb| return cb(_p0);
    const target = @import("pdm.zig").ra8_pdm_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_time_ms() u32 {
    if (hooks.time_ms) |cb| return cb();
    return common.timeMs();
}
inline fn ra8_delay_ms(ms: u32) void {
    if (hooks.delay_ms) |cb| {
        cb(ms);
        return;
    }
    common.delayMs(ms);
}

/// One PDM channel viewed as a bounded sample reader for `core.fillSamples`.
const FifoReader = struct {
    channel: u8,

    pub fn read(self: *FifoReader, out: []i32) core.ReadOutcome {
        var got: u32 = 0;
        const status = ra8_pdm_read(self.channel, out.ptr, @intCast(out.len), &got);
        return .{ .status = status, .got = got };
    }
};

fn fillStatusErr(status: core.FillStatus) u16 {
    return switch (status) {
        .complete => abi.err.ok,
        .timeout => abi.err.hw_timeout,
        .failed => |code| code,
    };
}

fn constStateOf(ctx: *anyopaque) *const PdmState {
    return @ptrCast(@alignCast(ctx));
}

fn stateOf(ctx: *anyopaque) *PdmState {
    return @ptrCast(@alignCast(ctx));
}

fn pdmGetInfo(ctx: ?*anyopaque, out_info: ?*abi.Info) u16 {
    const context = ctx orelse return abi.err.not_initialized;
    const state = constStateOf(context);
    if (!state.initialized) return abi.err.not_initialized;
    const out = out_info orelse return abi.err.null_ptr;
    out.* = state.info;
    return abi.err.ok;
}

fn pdmCapture(
    ctx: ?*anyopaque,
    buffer: ?*const abi.Buffer,
    out_frame: ?*abi.Frame,
) u16 {
    const context = ctx orelse return abi.err.not_initialized;
    const state = constStateOf(context);
    if (!state.initialized) return abi.err.not_initialized;
    const span = buffer orelse return abi.err.null_ptr;
    if (!core.capacityFits(span.capacity, state.info.frame_bytes)) return abi.err.invalid_size;
    const data = span.data orelse return abi.err.null_ptr;
    if (!core.pdmBufferAligned(@intFromPtr(data))) return abi.err.invalid_arg;
    const out = out_frame orelse return abi.err.null_ptr;

    const timestamp_ms = ra8_time_ms();
    var reader = FifoReader{ .channel = state.channel };
    const samples: [*]i32 = @ptrCast(@alignCast(data));
    const status = fillStatusErr(core.fillSamples(
        &reader,
        samples[0..state.info.samples_per_frame],
        state.poll_attempts,
    ));
    if (status != abi.err.ok) return status;

    out.* = .{
        .data = data,
        .bytes = state.info.frame_bytes,
        .sample_count = state.info.samples_per_frame,
        .sample_rate_hz = state.info.sample_rate_hz,
        .timestamp_ms = timestamp_ms,
        .channels = state.info.channels,
        .valid_bits = state.info.valid_bits,
        .format = state.info.format,
    };
    return abi.err.ok;
}

/// FIFO span handler installed with the HAL. Runs in interrupt context and
/// performs only bounded copies into the caller's assembly buffer.
fn pdmStreamData(ctx: ?*anyopaque, samples: ?[*]const i32, count: u32) void {
    const context = ctx orelse return;
    const state = stateOf(context);
    if (!state.streaming) return;
    const origin = samples orelse return;
    const assembly = state.stream_data orelse return;
    const publish = state.stream_callback orelse return;
    const destination: [*]i32 = @ptrCast(@alignCast(assembly));

    var consumed: u32 = 0;
    while (consumed < count) {
        if (state.stream_filled == 0) state.stream_timestamp_ms = ra8_time_ms();
        const remaining = state.info.samples_per_frame -| state.stream_filled;
        const copy = core.chunkLen(count - consumed, remaining);
        // Only reachable on a hand-built state whose frame is zero samples
        // long; the C would have spun here forever on an unsigned underflow.
        if (copy == 0) return;
        @memcpy(
            destination[state.stream_filled..][0..copy],
            origin[consumed..][0..copy],
        );
        state.stream_filled += copy;
        consumed += copy;
        if (state.stream_filled == state.info.samples_per_frame) {
            const frame = abi.Frame{
                .data = assembly,
                .bytes = state.info.frame_bytes,
                .sample_count = state.info.samples_per_frame,
                .sample_rate_hz = state.info.sample_rate_hz,
                .timestamp_ms = state.stream_timestamp_ms,
                .channels = state.info.channels,
                .valid_bits = state.info.valid_bits,
                .format = state.info.format,
            };
            state.stream_filled = 0;
            publish(state.stream_ctx, &frame);
        }
    }
}

fn pdmStreamStart(
    ctx: ?*anyopaque,
    buffer: ?*const abi.Buffer,
    callback: ?abi.FrameCallback,
    callback_ctx: ?*anyopaque,
) u16 {
    const context = ctx orelse return abi.err.not_initialized;
    const state = stateOf(context);
    if (!state.initialized) return abi.err.not_initialized;
    if (state.streaming) return abi.err.exists;
    const span = buffer orelse return abi.err.null_ptr;
    const data = span.data orelse return abi.err.null_ptr;
    if (!core.pdmBufferAligned(@intFromPtr(data))) return abi.err.invalid_arg;

    state.stream_data = data;
    state.stream_callback = callback;
    state.stream_ctx = callback_ctx;
    state.stream_filled = 0;
    state.stream_timestamp_ms = 0;
    state.streaming = true;
    const status = ra8_pdm_stream_enable(state.channel, pdmStreamData, state, state.irq_priority);
    if (status != abi.err.ok) {
        state.streaming = false;
        state.stream_data = null;
        state.stream_callback = null;
        state.stream_ctx = null;
    }
    return status;
}

fn pdmStop(ctx: ?*anyopaque) u16 {
    const context = ctx orelse return abi.err.not_initialized;
    const state = stateOf(context);
    if (!state.initialized) return abi.err.not_initialized;
    const stop_status = ra8_pdm_stop(state.channel);
    if (stop_status != abi.err.ok) return stop_status;
    const deinit_status = ra8_pdm_deinit();
    if (deinit_status == abi.err.ok) state.initialized = false;
    return deinit_status;
}

/// `s_pdm_source_iface`.
const pdm_iface: abi.SourceIface = .{
    .get_info = pdmGetInfo,
    .capture = pdmCapture,
    .stream_start = pdmStreamStart,
    .stop = pdmStop,
};

fn cfgErr(fault: core.PdmCfgFault) u16 {
    return switch (fault) {
        .ok => abi.err.ok,
        .bad_channel,
        .zero_sample_rate,
        .zero_samples_per_frame,
        .zero_poll_attempts,
        .zero_valid_bits,
        .valid_bits_too_wide,
        => abi.err.invalid_arg,
        .frame_bytes_overflow => abi.err.invalid_size,
    };
}

/// `internal_pdm_prepare_hardware`: initialize, configure, start, settle,
/// read-enable, then burn the requested startup samples. Hardware that was
/// brought up is torn down again on any failure.
fn prepareHardware(cfg: *const PdmCfg) u16 {
    var status = ra8_pdm_init();
    if (status != abi.err.ok) return status;
    status = ra8_pdm_configure(cfg.channel, &cfg.pdm);
    if (status == abi.err.ok) status = ra8_pdm_start(cfg.channel);
    if (status != abi.err.ok) {
        _ = ra8_pdm_deinit();
        return status;
    }
    ra8_delay_ms(cfg.settle_ms);
    status = ra8_pdm_read_enable(cfg.channel);
    var discard: i32 = 0;
    var index: u32 = 0;
    while (index < cfg.discard_samples) : (index += 1) {
        if (status != abi.err.ok) break;
        var reader = FifoReader{ .channel = cfg.channel };
        status = fillStatusErr(core.fillSamples(&reader, (&discard)[0..1], cfg.poll_attempts));
    }
    if (status != abi.err.ok) {
        _ = ra8_pdm_stop(cfg.channel);
        _ = ra8_pdm_deinit();
    }
    return status;
}

pub fn fw_audio_source_pdm_init(
    source: ?*abi.Source,
    state: ?*PdmState,
    cfg: ?*const PdmCfg,
) u16 {
    const handle = source orelse return abi.err.null_ptr;
    const backing = state orelse return abi.err.null_ptr;
    const config = cfg orelse return abi.err.null_ptr;
    handle.* = .{};
    backing.* = .{};

    const fault = core.validatePdmCfg(
        config.channel,
        config.sample_rate_hz,
        config.samples_per_frame,
        config.poll_attempts,
        config.valid_bits,
    );
    if (fault != .ok) return cfgErr(fault);
    const frame_bytes: u32 = @intCast(core.pdmFrameBytes(config.samples_per_frame));

    const status = prepareHardware(config);
    if (status != abi.err.ok) return status;

    backing.* = .{
        .info = .{
            .frame_bytes = frame_bytes,
            .samples_per_frame = config.samples_per_frame,
            .sample_rate_hz = config.sample_rate_hz,
            .channels = 1,
            .valid_bits = config.valid_bits,
            .format = core.format_pcm_s32le,
        },
        .poll_attempts = config.poll_attempts,
        .channel = config.channel,
        .irq_priority = config.irq_priority,
        .initialized = true,
    };
    handle.* = .{ .iface = &pdm_iface, .ctx = @ptrCast(backing) };
    return abi.err.ok;
}

test "pdm_init rejects each absent argument before touching hardware" {
    resetHal();
    var source = abi.Source{};
    var state = pdm.PdmState{};
    const cfg = goodCfg();
    try std.testing.expectEqual(abi.err.null_ptr, pdm.fw_audio_source_pdm_init(null, &state, &cfg));
    try std.testing.expectEqual(abi.err.null_ptr, pdm.fw_audio_source_pdm_init(&source, null, &cfg));
    try std.testing.expectEqual(abi.err.null_ptr, pdm.fw_audio_source_pdm_init(&source, &state, null));
    try std.testing.expectEqual(@as(u32, 0), hal.init_calls);
}

const pdm = @This();

const fw_audio = @import("fw_audio");
const fw_audio_source_get_info = fw_audio.sourceGetInfo;
const fw_audio_source_capture = fw_audio.sourceCapture;
const fw_audio_source_stream_start = fw_audio.sourceStreamStart;
const fw_audio_source_stop = fw_audio.sourceStop;
const fw_audio_frame_validate = fw_audio.frameValidate;

const err_invalid_arg: u16 = 0x103;
const err_hw_init_failed: u16 = 0x201;
const err_hw_timeout: u16 = 0x203;
const err_nack: u16 = 0x407;

/// Everything the fake HAL records or injects for one test.
const Hal = struct {
    init_status: u16 = 0,
    configure_status: u16 = 0,
    start_status: u16 = 0,
    read_enable_status: u16 = 0,
    read_status: u16 = 0,
    stream_status: u16 = 0,
    stop_status: u16 = 0,
    deinit_status: u16 = 0,

    init_calls: u32 = 0,
    configure_calls: u32 = 0,
    start_calls: u32 = 0,
    read_enable_calls: u32 = 0,
    read_calls: u32 = 0,
    stream_calls: u32 = 0,
    stop_calls: u32 = 0,
    deinit_calls: u32 = 0,

    per_read: u32 = 64,
    next_sample: i32 = 100,
    seen_channel: u8 = 0xFF,
    seen_priority: u8 = 0xFF,
    seen_cfg_sinc_order: u8 = 0,
    installed: ?pdm.PdmDataCallback = null,
    installed_ctx: ?*anyopaque = null,
    now_ms: u32 = 0,
    delays: u32 = 0,
    last_delay_ms: u32 = 0,
};

var hal: Hal = .{};

fn resetHal() void {
    hal = .{};
    pdm.setHooks(.{
        .pdm_init = &mockPdmInit,
        .pdm_deinit = &mockPdmDeinit,
        .pdm_configure = &mockPdmConfigure,
        .pdm_start = &mockPdmStart,
        .pdm_read_enable = &mockPdmReadEnable,
        .pdm_read = &mockPdmRead,
        .pdm_stream_enable = &mockPdmStreamEnable,
        .pdm_stop = &mockPdmStop,
        .time_ms = &mockTimeMs,
        .delay_ms = &mockDelayMs,
    });
}

fn mockPdmInit() u16 {
    hal.init_calls += 1;
    return hal.init_status;
}

fn mockPdmDeinit() u16 {
    hal.deinit_calls += 1;
    return hal.deinit_status;
}

fn mockPdmConfigure(ch: u8, cfg: *const pdm.PdmChannelCfg) u16 {
    hal.configure_calls += 1;
    hal.seen_channel = ch;
    hal.seen_cfg_sinc_order = cfg.sinc_order;
    return hal.configure_status;
}

fn mockPdmStart(ch: u8) u16 {
    _ = ch;
    hal.start_calls += 1;
    return hal.start_status;
}

fn mockPdmReadEnable(ch: u8) u16 {
    _ = ch;
    hal.read_enable_calls += 1;
    return hal.read_enable_status;
}

fn mockPdmRead(ch: u8, out: [*]i32, max: u32, out_count: *u32) u16 {
    _ = ch;
    hal.read_calls += 1;
    if (hal.read_status != 0) {
        out_count.* = 0;
        return hal.read_status;
    }
    const give = @min(hal.per_read, max);
    var index: u32 = 0;
    while (index < give) : (index += 1) {
        out[index] = hal.next_sample;
        hal.next_sample += 1;
    }
    out_count.* = give;
    return 0;
}

fn mockPdmStreamEnable(
    ch: u8,
    callback: ?pdm.PdmDataCallback,
    ctx: ?*anyopaque,
    priority: u8,
) u16 {
    hal.stream_calls += 1;
    hal.seen_channel = ch;
    hal.seen_priority = priority;
    if (hal.stream_status != 0) return hal.stream_status;
    hal.installed = callback;
    hal.installed_ctx = ctx;
    return 0;
}

fn mockPdmStop(ch: u8) u16 {
    _ = ch;
    hal.stop_calls += 1;
    return hal.stop_status;
}

fn mockTimeMs() u32 {
    return hal.now_ms;
}

fn mockDelayMs(ms: u32) void {
    hal.delays += 1;
    hal.last_delay_ms = ms;
}

fn goodCfg() pdm.PdmCfg {
    var cfg = pdm.PdmCfg{
        .sample_rate_hz = 16000,
        .samples_per_frame = 8,
        .settle_ms = 25,
        .discard_samples = 0,
        .poll_attempts = 4,
        .channel = 2,
        .valid_bits = 24,
        .irq_priority = 7,
    };
    cfg.pdm.sinc_order = 3;
    return cfg;
}

/// Frames the test callback observed.
var seen_frames: u32 = 0;
var seen_last: abi.Frame = .{};
var seen_ctx_token: ?*anyopaque = null;

fn frameSink(ctx: ?*anyopaque, frame: ?*const abi.Frame) void {
    seen_frames += 1;
    seen_ctx_token = ctx;
    if (frame) |view| seen_last = view.*;
}

fn resetSink() void {
    seen_frames = 0;
    seen_last = .{};
    seen_ctx_token = null;
}

fn openSource(source: *abi.Source, state: *pdm.PdmState) !void {
    const cfg = goodCfg();
    try std.testing.expectEqual(@as(u16, 0), pdm.fw_audio_source_pdm_init(source, state, &cfg));
}

test "pdm_init clears both caller objects before validating" {
    resetHal();
    var source = abi.Source{ .iface = undefined, .ctx = null };
    source.iface = null;
    var state = pdm.PdmState{ .initialized = true, .stream_filled = 9 };
    var cfg = goodCfg();
    cfg.channel = 3;
    try std.testing.expectEqual(err_invalid_arg, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expect(!state.initialized);
    try std.testing.expectEqual(@as(u32, 0), state.stream_filled);
    try std.testing.expect(source.iface == null);
    try std.testing.expectEqual(@as(u32, 0), hal.init_calls);
}

test "pdm_init rejects every invalid configuration field" {
    resetHal();
    var source = abi.Source{};
    var state = pdm.PdmState{};

    var cfg = goodCfg();
    cfg.sample_rate_hz = 0;
    try std.testing.expectEqual(err_invalid_arg, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    cfg = goodCfg();
    cfg.samples_per_frame = 0;
    try std.testing.expectEqual(err_invalid_arg, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    cfg = goodCfg();
    cfg.poll_attempts = 0;
    try std.testing.expectEqual(err_invalid_arg, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    cfg = goodCfg();
    cfg.valid_bits = 0;
    try std.testing.expectEqual(err_invalid_arg, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    cfg = goodCfg();
    cfg.valid_bits = 33;
    try std.testing.expectEqual(err_invalid_arg, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    cfg = goodCfg();
    cfg.samples_per_frame = 0x4000_0000;
    try std.testing.expectEqual(abi.err.invalid_size, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 0), hal.init_calls);
}

test "pdm_init brings the channel up in order and settles it" {
    resetHal();
    hal.now_ms = 1234;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    try std.testing.expectEqual(@as(u32, 1), hal.init_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.configure_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.start_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.read_enable_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.delays);
    try std.testing.expectEqual(@as(u32, 25), hal.last_delay_ms);
    try std.testing.expectEqual(@as(u8, 2), hal.seen_channel);
    try std.testing.expectEqual(@as(u8, 3), hal.seen_cfg_sinc_order);
    try std.testing.expectEqual(@as(u32, 0), hal.deinit_calls);

    // The advertised contract is mono PCM-S32LE at four bytes per sample.
    var info: abi.Info = .{};
    try std.testing.expectEqual(abi.err.ok, fw_audio_source_get_info(&source, &info));
    try std.testing.expectEqual(@as(u32, 32), info.frame_bytes);
    try std.testing.expectEqual(@as(u32, 8), info.samples_per_frame);
    try std.testing.expectEqual(@as(u32, 16000), info.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 1), info.channels);
    try std.testing.expectEqual(@as(u8, 24), info.valid_bits);
    try std.testing.expectEqual(@as(u8, 1), info.format);
}

test "a failing HAL init leaves the source unbound and nothing torn down" {
    resetHal();
    hal.init_status = err_hw_init_failed;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    const cfg = goodCfg();
    try std.testing.expectEqual(err_hw_init_failed, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expect(source.iface == null);
    try std.testing.expectEqual(@as(u32, 0), hal.configure_calls);
    try std.testing.expectEqual(@as(u32, 0), hal.deinit_calls);
}

test "a failing configure deinitializes without stopping" {
    resetHal();
    hal.configure_status = err_invalid_arg;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    const cfg = goodCfg();
    try std.testing.expectEqual(err_invalid_arg, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 0), hal.start_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.deinit_calls);
    try std.testing.expectEqual(@as(u32, 0), hal.stop_calls);
    try std.testing.expect(!state.initialized);
}

test "a failing start deinitializes without stopping" {
    resetHal();
    hal.start_status = err_hw_init_failed;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    const cfg = goodCfg();
    try std.testing.expectEqual(err_hw_init_failed, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 1), hal.deinit_calls);
    try std.testing.expectEqual(@as(u32, 0), hal.stop_calls);
    try std.testing.expectEqual(@as(u32, 0), hal.read_enable_calls);
}

test "a failing read-enable stops and deinitializes" {
    resetHal();
    hal.read_enable_status = err_invalid_arg;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    const cfg = goodCfg();
    try std.testing.expectEqual(err_invalid_arg, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 1), hal.stop_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.deinit_calls);
    try std.testing.expect(source.iface == null);
}

test "startup samples are discarded one at a time" {
    resetHal();
    hal.per_read = 1;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    var cfg = goodCfg();
    cfg.discard_samples = 5;
    try std.testing.expectEqual(@as(u16, 0), pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 5), hal.read_calls);
}

test "a discard read that never fills times out and tears the channel down" {
    resetHal();
    hal.per_read = 0;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    var cfg = goodCfg();
    cfg.discard_samples = 2;
    try std.testing.expectEqual(err_hw_timeout, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 4), hal.read_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.stop_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.deinit_calls);
}

test "a transport error during discard is forwarded verbatim" {
    resetHal();
    hal.read_status = err_nack;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    var cfg = goodCfg();
    cfg.discard_samples = 3;
    try std.testing.expectEqual(err_nack, pdm.fw_audio_source_pdm_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as(u32, 1), hal.read_calls);
    try std.testing.expectEqual(@as(u32, 1), hal.stop_calls);
}

test "an uninitialized state answers not_initialized on every row" {
    resetHal();
    var state = pdm.PdmState{};
    var source = abi.Source{};
    try openSource(&source, &state);
    state.initialized = false;

    var info: abi.Info = .{};
    try std.testing.expectEqual(abi.err.not_initialized, fw_audio_source_get_info(&source, &info));
    var storage: [8]i32 = @splat(0);
    const buffer = abi.Buffer{ .data = @ptrCast(&storage), .capacity = 32 };
    var frame: abi.Frame = .{};
    try std.testing.expectEqual(abi.err.not_initialized, fw_audio_source_capture(&source, &buffer, &frame));
    try std.testing.expectEqual(
        abi.err.not_initialized,
        fw_audio_source_stream_start(&source, &buffer, frameSink, null),
    );
    try std.testing.expectEqual(abi.err.not_initialized, fw_audio_source_stop(&source));
}

test "polled capture fills the caller buffer and timestamps the frame" {
    resetHal();
    hal.now_ms = 777;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var storage: [8]i32 = @splat(0);
    const buffer = abi.Buffer{ .data = @ptrCast(&storage), .capacity = 32 };
    var frame: abi.Frame = .{};
    try std.testing.expectEqual(abi.err.ok, fw_audio_source_capture(&source, &buffer, &frame));
    try std.testing.expectEqual(@intFromPtr(&storage), @intFromPtr(frame.data.?));
    try std.testing.expectEqual(@as(u32, 777), frame.timestamp_ms);
    try std.testing.expectEqual(@as(u32, 32), frame.bytes);
    try std.testing.expectEqual(@as(i32, 100), storage[0]);
    try std.testing.expectEqual(@as(i32, 107), storage[7]);
}

test "capture collects a frame across several partial FIFO reads" {
    resetHal();
    hal.per_read = 3;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var storage: [8]i32 = @splat(0);
    const buffer = abi.Buffer{ .data = @ptrCast(&storage), .capacity = 32 };
    var frame: abi.Frame = .{};
    try std.testing.expectEqual(abi.err.ok, fw_audio_source_capture(&source, &buffer, &frame));
    try std.testing.expectEqual(@as(u32, 3), hal.read_calls);
    try std.testing.expectEqual(@as(i32, 107), storage[7]);
}

test "capture times out when the attempt budget is spent" {
    resetHal();
    hal.per_read = 1;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var storage: [8]i32 = @splat(0);
    const buffer = abi.Buffer{ .data = @ptrCast(&storage), .capacity = 32 };
    var frame: abi.Frame = .{};
    // Four attempts, one sample each, eight samples wanted.
    try std.testing.expectEqual(err_hw_timeout, fw_audio_source_capture(&source, &buffer, &frame));
    try std.testing.expectEqual(@as(u32, 4), hal.read_calls);
}

test "capture forwards a FIFO read error" {
    resetHal();
    hal.read_status = err_nack;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var storage: [8]i32 = @splat(0);
    const buffer = abi.Buffer{ .data = @ptrCast(&storage), .capacity = 32 };
    var frame: abi.Frame = .{};
    try std.testing.expectEqual(err_nack, fw_audio_source_capture(&source, &buffer, &frame));
}

test "capture checks the buffer size before its alignment" {
    resetHal();
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var storage: [64]u8 align(4) = @splat(0);
    var frame: abi.Frame = .{};
    const small = abi.Buffer{ .data = @ptrCast(&storage), .capacity = 28 };
    try std.testing.expectEqual(abi.err.invalid_size, fw_audio_source_capture(&source, &small, &frame));

    const misaligned = abi.Buffer{ .data = @ptrCast(storage[1..].ptr), .capacity = 32 };
    try std.testing.expectEqual(abi.err.invalid_arg, fw_audio_source_capture(&source, &misaligned, &frame));
    try std.testing.expectEqual(@as(u32, 0), hal.read_calls);
}

test "stream_start refuses a misaligned assembly buffer and a second stream" {
    resetHal();
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var storage: [64]u8 align(4) = @splat(0);
    const misaligned = abi.Buffer{ .data = @ptrCast(storage[2..].ptr), .capacity = 32 };
    try std.testing.expectEqual(
        abi.err.invalid_arg,
        fw_audio_source_stream_start(&source, &misaligned, frameSink, null),
    );
    try std.testing.expect(!state.streaming);

    const good = abi.Buffer{ .data = @ptrCast(&storage), .capacity = 32 };
    try std.testing.expectEqual(abi.err.ok, fw_audio_source_stream_start(&source, &good, frameSink, null));
    try std.testing.expect(state.streaming);
    try std.testing.expectEqual(abi.err.exists, fw_audio_source_stream_start(&source, &good, frameSink, null));
    try std.testing.expectEqual(@as(u32, 1), hal.stream_calls);
}

test "a failing stream enable clears every retained stream pointer" {
    resetHal();
    hal.stream_status = err_invalid_arg;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var storage: [8]i32 align(4) = @splat(0);
    const good = abi.Buffer{ .data = @ptrCast(&storage), .capacity = 32 };
    try std.testing.expectEqual(
        err_invalid_arg,
        fw_audio_source_stream_start(&source, &good, frameSink, null),
    );
    try std.testing.expect(!state.streaming);
    try std.testing.expect(state.stream_data == null);
    try std.testing.expect(state.stream_callback == null);
    try std.testing.expect(state.stream_ctx == null);
}

test "the installed FIFO handler assembles and publishes whole frames" {
    resetHal();
    resetSink();
    hal.now_ms = 4242;
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var assembly: [8]i32 = @splat(0);
    const good = abi.Buffer{ .data = @ptrCast(&assembly), .capacity = 32 };
    var token: u32 = 3;
    try std.testing.expectEqual(
        abi.err.ok,
        fw_audio_source_stream_start(&source, &good, frameSink, @ptrCast(&token)),
    );
    try std.testing.expectEqual(@as(u8, 2), hal.seen_channel);
    try std.testing.expectEqual(@as(u8, 7), hal.seen_priority);

    const handler = hal.installed.?;
    const ctx = hal.installed_ctx.?;
    const first = [_]i32{ 1, 2, 3 };
    handler(ctx, &first, first.len);
    try std.testing.expectEqual(@as(u32, 0), seen_frames);
    try std.testing.expectEqual(@as(u32, 3), state.stream_filled);
    try std.testing.expectEqual(@as(u32, 4242), state.stream_timestamp_ms);

    // A later span carries the rest of this frame plus the whole next one.
    hal.now_ms = 5000;
    const rest = [_]i32{ 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    handler(ctx, &rest, rest.len);
    try std.testing.expectEqual(@as(u32, 2), seen_frames);
    try std.testing.expectEqual(@as(u32, 0), state.stream_filled);
    try std.testing.expectEqual(@as(u32, 5000), seen_last.timestamp_ms);
    try std.testing.expectEqual(@as(u32, 32), seen_last.bytes);
    try std.testing.expectEqual(@as(u32, 8), seen_last.sample_count);
    try std.testing.expectEqual(@as(u8, 1), seen_last.channels);
    try std.testing.expectEqual(@intFromPtr(&assembly), @intFromPtr(seen_last.data.?));
    try std.testing.expectEqual(@intFromPtr(&token), @intFromPtr(seen_ctx_token.?));
    // The second frame is the tail of the span, samples 9..16.
    try std.testing.expectEqual(@as(i32, 9), assembly[0]);
    try std.testing.expectEqual(@as(i32, 16), assembly[7]);
    // The first frame's timestamp was taken when its first sample landed.
    try std.testing.expectEqual(@as(u16, 0), fw_audio_frame_validate(&seen_last));
}

test "the handler ignores spans once the stream is no longer active" {
    resetHal();
    resetSink();
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    var assembly: [8]i32 = @splat(0);
    const good = abi.Buffer{ .data = @ptrCast(&assembly), .capacity = 32 };
    try std.testing.expectEqual(abi.err.ok, fw_audio_source_stream_start(&source, &good, frameSink, null));
    const handler = hal.installed.?;
    const ctx = hal.installed_ctx.?;

    state.streaming = false;
    const span = [_]i32{ 1, 2, 3, 4, 5, 6, 7, 8 };
    handler(ctx, &span, span.len);
    try std.testing.expectEqual(@as(u32, 0), seen_frames);
    try std.testing.expectEqual(@as(u32, 0), state.stream_filled);

    // An absent context is ignored rather than dereferenced.
    handler(null, &span, span.len);
    try std.testing.expectEqual(@as(u32, 0), seen_frames);
}

test "stop stops before deinitializing and only then marks the source down" {
    resetHal();
    var source = abi.Source{};
    var state = pdm.PdmState{};
    try openSource(&source, &state);

    hal.stop_status = err_invalid_arg;
    try std.testing.expectEqual(err_invalid_arg, fw_audio_source_stop(&source));
    try std.testing.expectEqual(@as(u32, 0), hal.deinit_calls);
    try std.testing.expect(state.initialized);
    try std.testing.expect(source.iface != null);

    hal.stop_status = 0;
    hal.deinit_status = err_invalid_arg;
    try std.testing.expectEqual(err_invalid_arg, fw_audio_source_stop(&source));
    try std.testing.expect(state.initialized);

    hal.deinit_status = 0;
    try std.testing.expectEqual(abi.err.ok, fw_audio_source_stop(&source));
    try std.testing.expect(!state.initialized);
    try std.testing.expect(source.iface == null);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Click-free volume, mute, and sample-rate transition ramp controller:
//! - Pure-integer Q1.31 smooth S-curve (`3t^2 - 2t^3`) and linear gain ramps
//!   with zero derivative discontinuity at ramp endpoints.
//! - Zero-crossing mute gate with bounded wait timeout so DC or silence never
//!   stalls muting.
//! - Ordered `RateTransitionFsm` guaranteeing DSP output reaches exact zero
//!   (`gain == 0`) BEFORE any `ES9039Q2M` sample-rate / PCM<->DSD / filter
//!   register reconfiguration, followed by post-switch dwell and smooth fade-in.

const std = @import("std");
const biquad = @import("biquad_eq.zig");
const es = @import("es9039q2m.zig");
const es_dsp = @import("es9039q2m_dsp.zig");
const mock = @import("mock.zig");

pub const q30_one: i64 = 1 << 30;
pub const q30_one_i32: i32 = 1 << 30;

pub const RampCurve = enum(u8) {
    linear = 0,
    s_curve = 1,
};

/// Computes ramp sample count for a given sample rate and duration in ms
/// (clamped to `[1, 48_000]`).
pub fn rampSamplesForMs(sample_rate_hz: u32, duration_ms: u16) u32 {
    const raw: u64 = (@as(u64, sample_rate_hz) * @as(u64, duration_ms)) / 1_000;
    return @intCast(std.math.clamp(raw, 1, 48_000));
}

/// Converts an `ES9039Q2M` 0.5 dB attenuation step (`0` = 0.0 dB unity,
/// `255` = full mute) into Q30 linear gain (`0..2^30`).
pub fn linearGainFromHalfDbQ30(atten_half_db: u8) i32 {
    if (atten_half_db >= 255) return 0;
    const tenth_db: i16 = -@as(i16, atten_half_db) * 5;
    const g = biquad.linearGainFromTenthDbQ30(tenth_db);
    return @intCast(std.math.clamp(g, 0, q30_one));
}

/// Evaluates normalized curve `f(t)` in Q30 for `step` in `0..total_steps`.
pub fn evalCurveQ30(curve: RampCurve, step: u32, total_steps: u32) i64 {
    if (total_steps == 0 or step >= total_steps) return q30_one;
    const t: i64 = @intCast((@as(u64, step) << 30) / @as(u64, total_steps));
    return switch (curve) {
        .linear => t,
        .s_curve => blk: {
            // Smoothstep: 3*t^2 - 2*t^3 in Q30.
            const t2: i64 = @intCast((@as(i128, t) * t) >> 30);
            const t3: i64 = @intCast((@as(i128, t2) * t) >> 30);
            break :blk std.math.clamp(3 * t2 - 2 * t3, 0, q30_one);
        },
    };
}

/// Zero-heap stereo sample-by-sample click-free gain ramp.
pub const GainRamp = struct {
    curve: RampCurve = .s_curve,
    start_gain_q30: i32 = 0,
    target_gain_q30: i32 = 0,
    current_gain_q30: i32 = 0,
    total_steps: u32 = 0,
    step_idx: u32 = 0,
    active: bool = false,

    pub fn initAtGain(gain_q30: i32, curve: RampCurve) GainRamp {
        const g: i32 = @intCast(std.math.clamp(gain_q30, 0, q30_one_i32));
        return .{
            .curve = curve,
            .start_gain_q30 = g,
            .target_gain_q30 = g,
            .current_gain_q30 = g,
        };
    }

    pub fn startToGain(self: *GainRamp, target_q30: i32, samples: u32) void {
        const clamped: i32 = @intCast(std.math.clamp(target_q30, 0, q30_one_i32));
        if (samples == 0 or clamped == self.current_gain_q30) {
            self.start_gain_q30 = clamped;
            self.target_gain_q30 = clamped;
            self.current_gain_q30 = clamped;
            self.total_steps = 0;
            self.step_idx = 0;
            self.active = false;
            return;
        }
        self.start_gain_q30 = self.current_gain_q30;
        self.target_gain_q30 = clamped;
        self.total_steps = samples;
        self.step_idx = 0;
        self.active = true;
    }

    pub fn startToHalfDb(self: *GainRamp, atten_half_db: u8, samples: u32) void {
        self.startToGain(linearGainFromHalfDbQ30(atten_half_db), samples);
    }

    pub fn startFadeOut(self: *GainRamp, samples: u32) void {
        self.startToGain(0, samples);
    }

    pub fn isSilent(self: *const GainRamp) bool {
        return !self.active and self.current_gain_q30 == 0;
    }

    pub fn nextGainQ30(self: *GainRamp) i32 {
        if (!self.active) return self.current_gain_q30;
        self.step_idx += 1;
        if (self.step_idx >= self.total_steps) {
            self.current_gain_q30 = self.target_gain_q30;
            self.active = false;
            return self.current_gain_q30;
        }
        const frac = evalCurveQ30(self.curve, self.step_idx, self.total_steps);
        const delta: i64 = @as(i64, self.target_gain_q30) - @as(i64, self.start_gain_q30);
        const offset: i64 = @intCast(@divTrunc(@as(i128, delta) * frac, q30_one));
        self.current_gain_q30 = @intCast(std.math.clamp(
            @as(i64, self.start_gain_q30) + offset,
            0,
            q30_one,
        ));
        return self.current_gain_q30;
    }

    pub fn applyFrame(self: *GainRamp, in: biquad.StereoFrame) biquad.StereoFrame {
        const g = self.nextGainQ30();
        if (g == 0) return .{ .left = 0, .right = 0 };
        if (g == q30_one_i32) return in;
        return .{
            .left = scaleQ30(in.left, g),
            .right = scaleQ30(in.right, g),
        };
    }

    pub fn applyBlock(self: *GainRamp, frames: []biquad.StereoFrame) void {
        for (frames) |*f| {
            f.* = self.applyFrame(f.*);
        }
    }
};

inline fn scaleQ30(sample: i32, gain_q30: i32) i32 {
    const prod: i64 = @as(i64, sample) * @as(i64, gain_q30);
    const half: i64 = 1 << 29;
    const rounded: i64 = if (prod >= 0) (prod + half) >> 30 else -((-prod + half) >> 30);
    return @intCast(std.math.clamp(rounded, std.math.minInt(i32), std.math.maxInt(i32)));
}

/// Zero-crossing-assisted click-free mute gate with bounded wait timeout.
pub const MuteGate = struct {
    ramp: GainRamp = GainRamp.initAtGain(q30_one_i32, .s_curve),
    unmuted_gain_q30: i32 = q30_one_i32,
    ramp_samples: u32 = 128,
    max_zc_wait_samples: u16 = 32,
    pending_mute: bool = false,
    zc_wait_elapsed: u16 = 0,
    prev_left: i32 = 0,

    pub fn requestMute(self: *MuteGate) void {
        if (self.ramp.isSilent()) return;
        self.pending_mute = true;
        self.zc_wait_elapsed = 0;
    }

    pub fn requestUnmute(self: *MuteGate, target_gain_q30: i32) void {
        self.pending_mute = false;
        self.unmuted_gain_q30 = @intCast(std.math.clamp(target_gain_q30, 0, q30_one_i32));
        self.ramp.startToGain(self.unmuted_gain_q30, self.ramp_samples);
    }

    pub fn isMuted(self: *const MuteGate) bool {
        return self.ramp.isSilent() and !self.pending_mute;
    }

    pub fn processFrame(self: *MuteGate, in: biquad.StereoFrame) biquad.StereoFrame {
        if (self.pending_mute) {
            const crossed = (self.prev_left <= 0 and in.left >= 0) or (self.prev_left >= 0 and in.left <= 0);
            self.zc_wait_elapsed += 1;
            if (crossed or self.zc_wait_elapsed >= self.max_zc_wait_samples) {
                self.pending_mute = false;
                self.ramp.startFadeOut(self.ramp_samples);
            }
        }
        self.prev_left = in.left;
        return self.ramp.applyFrame(in);
    }
};

pub const TransitionPhase = enum(u8) {
    idle = 0,
    ramping_down = 1,
    hardware_reconfig = 2,
    post_switch_dwell = 3,
    ramping_up = 4,
};

pub const PendingFormat = struct {
    mode: es.InputMode = .i2s_pcm,
    rate: es.SampleRate = .pcm_48k,
    depth: es.BitDepth = .bits_32,
    filter: ?es.FilterPreset = null,
    target_atten_half_db: u8 = 0,
};

pub const RateTransitionConfig = struct {
    fade_out_samples: u32 = 64,
    post_switch_dwell_samples: u32 = 16,
    fade_in_samples: u32 = 64,
    curve: RampCurve = .s_curve,
};

/// Click-free hardware sample-rate / mode / filter transition FSM.
/// Strictly guarantees `ramp.current_gain_q30 == 0` before calling any
/// `ES9039Q2M` reconfiguration API.
pub const RateTransitionFsm = struct {
    cfg: RateTransitionConfig = .{},
    phase: TransitionPhase = .idle,
    ramp: GainRamp = GainRamp.initAtGain(q30_one_i32, .s_curve),
    pending: PendingFormat = .{},
    dwell_remaining: u32 = 0,
    switches_completed: u32 = 0,
    reconfig_while_nonzero_violations: u32 = 0,

    pub fn init(cfg: RateTransitionConfig, initial_atten_half_db: u8) RateTransitionFsm {
        return .{
            .cfg = cfg,
            .ramp = GainRamp.initAtGain(linearGainFromHalfDbQ30(initial_atten_half_db), cfg.curve),
        };
    }

    pub fn requestSwitch(self: *RateTransitionFsm, target: PendingFormat) void {
        self.pending = target;
        self.ramp.startFadeOut(self.cfg.fade_out_samples);
        self.phase = if (self.ramp.isSilent()) .hardware_reconfig else .ramping_down;
    }

    /// Processes a stereo audio block through the transition FSM, executing the
    /// `ES9039Q2M` hardware switch strictly at exact silence (`gain == 0`).
    pub fn processBlock(
        self: *RateTransitionFsm,
        frames: []biquad.StereoFrame,
        dac: ?*es.Es9039q2m,
    ) es_dsp.DspError!void {
        for (frames) |*f| {
            switch (self.phase) {
                .idle => {
                    f.* = self.ramp.applyFrame(f.*);
                },
                .ramping_down => {
                    f.* = self.ramp.applyFrame(f.*);
                    if (self.ramp.isSilent()) {
                        self.phase = .hardware_reconfig;
                    }
                },
                .hardware_reconfig => {
                    if (self.ramp.current_gain_q30 != 0) {
                        self.reconfig_while_nonzero_violations += 1;
                    }
                    if (dac) |d| {
                        _ = try es_dsp.switchAudioMode(
                            d,
                            self.pending.mode,
                            self.pending.rate,
                            self.pending.depth,
                            .{ .unmute_after = false },
                        );
                        if (self.pending.filter) |flt| {
                            try d.setFilter(flt);
                        }
                    }
                    f.* = .{ .left = 0, .right = 0 };
                    self.dwell_remaining = self.cfg.post_switch_dwell_samples;
                    self.phase = if (self.dwell_remaining > 0) .post_switch_dwell else .ramping_up;
                    if (self.phase == .ramping_up) {
                        if (dac) |d| try d.unmute();
                        self.ramp.startToHalfDb(self.pending.target_atten_half_db, self.cfg.fade_in_samples);
                    }
                },
                .post_switch_dwell => {
                    f.* = .{ .left = 0, .right = 0 };
                    self.dwell_remaining -= 1;
                    if (self.dwell_remaining == 0) {
                        if (dac) |d| try d.unmute();
                        self.ramp.startToHalfDb(self.pending.target_atten_half_db, self.cfg.fade_in_samples);
                        self.phase = .ramping_up;
                    }
                },
                .ramping_up => {
                    f.* = self.ramp.applyFrame(f.*);
                    if (!self.ramp.active) {
                        self.phase = .idle;
                        self.switches_completed += 1;
                    }
                },
            }
        }
    }
};

fn hashFrames(frames: []const biquad.StereoFrame) u32 {
    var h = std.hash.Crc32.init();
    for (frames) |f| {
        var b: [8]u8 = undefined;
        std.mem.writeInt(i32, b[0..4], f.left, .little);
        std.mem.writeInt(i32, b[4..8], f.right, .little);
        h.update(&b);
    }
    return h.final();
}

test "GainRamp S-curve produces smooth click-free volume and mute fades with golden CRC-32" {
    try std.testing.expectEqual(@as(u32, 240), rampSamplesForMs(48_000, 5));
    try std.testing.expectEqual(q30_one_i32, linearGainFromHalfDbQ30(0));
    try std.testing.expectEqual(@as(i32, 0), linearGainFromHalfDbQ30(255));

    var ramp = GainRamp.initAtGain(q30_one_i32, .s_curve);
    ramp.startFadeOut(64);

    var frames: [80]biquad.StereoFrame = undefined;
    for (0..frames.len) |i| {
        const ph: u32 = @truncate(@as(u64, i) * ((@as(u64, 1_000) << 32) / 48_000));
        const s: i32 = @intCast(biquad.sinCosQ30(ph).sin);
        frames[i] = .{ .left = s, .right = s };
    }
    ramp.applyBlock(&frames);

    try std.testing.expect(ramp.isSilent());
    try std.testing.expectEqual(@as(i32, 0), frames[79].left);

    // Check bounded sample-to-sample derivative (no hard step click).
    var max_step: u64 = 0;
    for (1..frames.len) |i| {
        const d: u64 = @abs(@as(i64, frames[i].left) - @as(i64, frames[i - 1].left));
        if (d > max_step) max_step = d;
    }
    try std.testing.expect(max_step < @as(u64, @intCast(q30_one / 4)));
    try std.testing.expectEqual(@as(u32, 0x1585_746D), hashFrames(&frames));
}

test "MuteGate snaps near zero-crossing and respects bounded timeout on DC signal" {
    var gate = MuteGate{ .ramp_samples = 16, .max_zc_wait_samples = 8 };
    gate.requestMute();

    // Constant DC signal has no zero-crossing -> timeout forces fade-out cleanly.
    var last = biquad.StereoFrame{ .left = 100_000, .right = 100_000 };
    for (0..32) |_| {
        last = gate.processFrame(.{ .left = 100_000, .right = 100_000 });
    }
    try std.testing.expect(gate.isMuted());
    try std.testing.expectEqual(@as(i32, 0), last.left);

    gate.requestUnmute(q30_one_i32);
    for (0..20) |_| {
        last = gate.processFrame(.{ .left = 100_000, .right = 100_000 });
    }
    try std.testing.expect(!gate.isMuted());
    try std.testing.expectEqual(@as(i32, 100_000), last.left);
}

test "RateTransitionFsm guarantees exact silence before ES9039Q2M rate/DSD switch" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dac_dev = i2c.addDevice(es.default_i2c_addr).?;
    dac_dev.regs[es.reg.chip_id_read] = es.expected_chip_id;
    dac_dev.on_write = struct {
        fn cb(d: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == es.reg.system_config and (val & es.reg.sys_soft_reset_bit) != 0) {
                d.regs[r] = val & ~es.reg.sys_soft_reset_bit;
            } else if (r == es.reg.data_path_config) {
                d.regs[es.reg.status_read] = es.reg.status_locked_bit | es.reg.status_dsd_bit;
            }
        }
    }.cb;

    var dac = try es.Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});
    try dac.unmute();

    var fsm = RateTransitionFsm.init(.{
        .fade_out_samples = 32,
        .post_switch_dwell_samples = 8,
        .fade_in_samples = 32,
    }, 0);
    fsm.requestSwitch(.{
        .mode = .dsd_native,
        .rate = .dsd256,
        .depth = .bits_32,
        .filter = .minimum_phase_slow,
        .target_atten_half_db = 12,
    });

    var frames: [96]biquad.StereoFrame = undefined;
    for (0..frames.len) |i| {
        const ph: u32 = @truncate(@as(u64, i) * ((@as(u64, 1_000) << 32) / 48_000));
        const s: i32 = @intCast(biquad.sinCosQ30(ph).sin);
        frames[i] = .{ .left = s, .right = s };
    }
    try fsm.processBlock(&frames, &dac);

    try std.testing.expectEqual(TransitionPhase.idle, fsm.phase);
    try std.testing.expectEqual(@as(u32, 1), fsm.switches_completed);
    try std.testing.expectEqual(@as(u32, 0), fsm.reconfig_while_nonzero_violations);
    try std.testing.expectEqual(es.SampleRate.dsd256, dac.sample_rate);
    try std.testing.expectEqual(es.FilterPreset.minimum_phase_slow, dac.filter);
    try std.testing.expect(!dac.isMuted());
    // Dwell window (samples 32..40) must be strictly zero.
    for (32..40) |i| {
        try std.testing.expectEqual(@as(i32, 0), frames[i].left);
    }
    try std.testing.expectEqual(@as(u32, 0xFDCA_EA24), hashFrames(&frames));
}

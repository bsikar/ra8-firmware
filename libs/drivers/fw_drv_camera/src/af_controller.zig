//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hybrid PDAF + Contrast Autofocus state machine driving `Dw9807` VCM with
//! bounded macro/infinity limits, settle delays, and an optional low-light
//! flash-assist hook (`FlashAssist`, backed externally by `tps61052.zig`).

const std = @import("std");
const bus_mod = @import("bus.zig");
const dw9807_mod = @import("dw9807.zig");
const imx708_mod = @import("imx708.zig");

pub const Clock = bus_mod.Clock;
pub const FlashAssist = bus_mod.FlashAssist;
pub const BusError = bus_mod.BusError;
pub const Dw9807 = dw9807_mod.Dw9807;
pub const PdafSummary = imx708_mod.PdafSummary;

pub const Error = BusError || error{
    InvalidBounds,
};

/// Autofocus state machine phase.
pub const State = enum(u8) {
    idle,
    pdaf_converge,
    coarse_sweep,
    fine_sweep,
    locked,
    failed,
};

/// Autofocus tuning & physical lens-travel limits.
pub const AfConfig = struct {
    /// Minimum VCM DAC code (infinity stop).
    infinity_code: u16 = 120,
    /// Maximum VCM DAC code (macro stop, <= 1023).
    macro_code: u16 = 880,
    /// Step size for coarse contrast sweep.
    coarse_step: u16 = 64,
    /// Step size for fine contrast refinement around coarse peak.
    fine_step: u16 = 12,
    /// Mechanical lens settle delay (ms) after each move.
    settle_ms: u32 = 15,
    /// Minimum PDAF confidence (`0..1023`) to trust phase feedback.
    pdaf_min_confidence: u16 = 64,
    /// Phase error deadband (Q4 = 1/16th pixel) considered in-focus.
    pdaf_deadband_q4: i16 = 4,
    /// Proportional step gain (`delta_code = phase_q4 * num / den`).
    pdaf_gain_num: i32 = 3,
    pdaf_gain_den: i32 = 2,
    /// Mean scene luma (`0..255`) below which AF flash assist is requested.
    low_light_luma_threshold: u8 = 40,
    /// AF assist torch current requested from external `tps61052` (mA).
    flash_assist_current_ma: u16 = 100,
    /// Hard iteration cap guaranteeing bounded focus latency.
    max_iterations: u16 = 40,
};

/// Per-frame autofocus measurement fed by the camera pipeline.
pub const FrameMetric = struct {
    /// Spatial contrast / sharpness score (higher = sharper focus).
    contrast_score: u32,
    /// Optional Sony IMX708 PDAF phase summary for this frame.
    pdaf: ?PdafSummary = null,
};

/// Hybrid PDAF + Contrast AF controller (zero heap allocations).
pub const AfController = struct {
    vcm: *Dw9807,
    clock: Clock,
    flash: ?FlashAssist = null,
    cfg: AfConfig = .{},
    state: State = .idle,
    assist_active: bool = false,
    iterations: u16 = 0,
    best_code: u16 = 0,
    best_contrast: u32 = 0,
    sweep_pos: u16 = 0,
    fine_end: u16 = 0,
    last_move_ms: u64 = 0,
    pdaf_stable_hits: u8 = 0,

    pub fn init(vcm: *Dw9807, clock: Clock, flash: ?FlashAssist, cfg: AfConfig) Error!AfController {
        if (cfg.infinity_code >= cfg.macro_code or cfg.macro_code > dw9807_mod.max_code) {
            return error.InvalidBounds;
        }
        if (cfg.coarse_step == 0 or cfg.fine_step == 0 or cfg.pdaf_gain_den <= 0) {
            return error.InvalidBounds;
        }
        return .{
            .vcm = vcm,
            .clock = clock,
            .flash = flash,
            .cfg = cfg,
            .best_code = cfg.infinity_code,
        };
    }

    /// Start a single-shot autofocus cycle; engages low-light flash assist if needed.
    pub fn startSingleShot(self: *AfController, scene_luma: u8) Error!void {
        self.iterations = 0;
        self.best_contrast = 0;
        self.best_code = self.clampLens(self.vcm.position);
        self.pdaf_stable_hits = 0;

        if (scene_luma < self.cfg.low_light_luma_threshold) {
            if (self.flash) |fl| {
                fl.setAssist(true, self.cfg.flash_assist_current_ma) catch {};
                self.assist_active = true;
            }
        }

        // Start in PDAF closed-loop mode at a clamped midpoint if lens is unpositioned.
        const start_pos = if (self.vcm.position >= self.cfg.infinity_code and
            self.vcm.position <= self.cfg.macro_code)
            self.vcm.position
        else
            self.cfg.infinity_code + (self.cfg.macro_code - self.cfg.infinity_code) / 2;

        try self.moveAndSettle(start_pos);
        self.state = .pdaf_converge;
    }

    /// Advance the AF state machine with one new frame's contrast/PDAF metrics.
    pub fn step(self: *AfController, metric: FrameMetric) Error!State {
        if (self.state == .idle or self.state == .locked or self.state == .failed) {
            return self.state;
        }
        // Wait for mechanical settle window before consuming frame metric.
        const now = self.clock.nowMs();
        if (now < self.last_move_ms + self.cfg.settle_ms) {
            return self.state;
        }

        self.iterations += 1;
        if (self.iterations > self.cfg.max_iterations) {
            return self.finish(.failed);
        }

        if (metric.contrast_score >= self.best_contrast) {
            self.best_contrast = metric.contrast_score;
            self.best_code = self.vcm.position;
        }

        return switch (self.state) {
            .pdaf_converge => self.stepPdaf(metric),
            .coarse_sweep => self.stepCoarse(metric),
            .fine_sweep => self.stepFine(metric),
            else => self.state,
        };
    }

    /// Cancel an active AF cycle and always release flash assist.
    pub fn cancel(self: *AfController) void {
        self.releaseAssist();
        self.state = .idle;
    }

    fn stepPdaf(self: *AfController, metric: FrameMetric) Error!State {
        const pdaf = metric.pdaf orelse return self.beginCoarseSweep();
        if (pdaf.valid_zones == 0 or pdaf.confidence < self.cfg.pdaf_min_confidence) {
            return self.beginCoarseSweep();
        }
        const abs_phase: i32 = if (pdaf.phase_q4 < 0) -@as(i32, pdaf.phase_q4) else @as(i32, pdaf.phase_q4);
        if (abs_phase <= self.cfg.pdaf_deadband_q4) {
            self.pdaf_stable_hits += 1;
            self.best_code = self.vcm.position;
            if (self.pdaf_stable_hits >= 2) {
                return self.finish(.locked);
            }
            return self.state;
        }
        self.pdaf_stable_hits = 0;
        const delta = @divTrunc(@as(i32, pdaf.phase_q4) * self.cfg.pdaf_gain_num, self.cfg.pdaf_gain_den);
        const step_delta: i32 = if (delta == 0) (if (pdaf.phase_q4 > 0) @as(i32, 1) else -1) else delta;
        const next_i32 = @as(i32, self.vcm.position) + step_delta;
        const next = self.clampLensI32(next_i32);
        if (next == self.vcm.position) {
            // Reached macro/infinity stop while still reporting phase error: refine via contrast.
            return self.beginFineSweep(next);
        }
        try self.moveAndSettle(next);
        return self.state;
    }

    fn beginCoarseSweep(self: *AfController) Error!State {
        self.best_contrast = 0;
        self.best_code = self.cfg.infinity_code;
        self.sweep_pos = self.cfg.infinity_code;
        try self.moveAndSettle(self.sweep_pos);
        self.state = .coarse_sweep;
        return self.state;
    }

    fn stepCoarse(self: *AfController, metric: FrameMetric) Error!State {
        _ = metric;
        if (self.sweep_pos >= self.cfg.macro_code) {
            return self.beginFineSweep(self.best_code);
        }
        self.sweep_pos = @min(self.cfg.macro_code, self.sweep_pos +| self.cfg.coarse_step);
        try self.moveAndSettle(self.sweep_pos);
        return self.state;
    }

    fn beginFineSweep(self: *AfController, center: u16) Error!State {
        const half = self.cfg.coarse_step;
        const start = self.clampLens(center -| half);
        self.fine_end = self.clampLens(center +| half);
        self.sweep_pos = start;
        try self.moveAndSettle(self.sweep_pos);
        self.state = .fine_sweep;
        return self.state;
    }

    fn stepFine(self: *AfController, metric: FrameMetric) Error!State {
        _ = metric;
        if (self.sweep_pos >= self.fine_end) {
            try self.moveAndSettle(self.best_code);
            return self.finish(if (self.best_contrast > 0) .locked else .failed);
        }
        self.sweep_pos = @min(self.fine_end, self.sweep_pos +| self.cfg.fine_step);
        try self.moveAndSettle(self.sweep_pos);
        return self.state;
    }

    fn finish(self: *AfController, final_state: State) State {
        self.releaseAssist();
        self.state = final_state;
        return final_state;
    }

    fn releaseAssist(self: *AfController) void {
        if (self.assist_active) {
            if (self.flash) |fl| {
                fl.setAssist(false, 0) catch {};
            }
            self.assist_active = false;
        }
    }

    fn moveAndSettle(self: *AfController, target: u16) Error!void {
        const clamped = self.clampLens(target);
        _ = try self.vcm.setPosition(clamped);
        self.last_move_ms = self.clock.nowMs();
    }

    fn clampLens(self: *const AfController, code: u16) u16 {
        return @max(self.cfg.infinity_code, @min(code, self.cfg.macro_code));
    }

    fn clampLensI32(self: *const AfController, code: i32) u16 {
        const lo: i32 = self.cfg.infinity_code;
        const hi: i32 = self.cfg.macro_code;
        return @intCast(std.math.clamp(code, lo, hi));
    }
};

fn syntheticContrast(pos: u16, peak: u16) u32 {
    const d: i32 = @as(i32, pos) - @as(i32, peak);
    const dist: u32 = @intCast(if (d < 0) -d else d);
    return if (dist >= 1000) 1 else 1000 - dist;
}

test "AfController locks rapidly via PDAF and releases low-light flash assist" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var clk: bus_mod.MockClock = .{};
    var flash: bus_mod.MockFlashAssist = .{};
    var vcm = Dw9807.init(mock_i2c.bus(), clk.clock());
    try vcm.wake(.{});

    var af = try AfController.init(&vcm, clk.clock(), flash.assist(), .{
        .infinity_code = 100,
        .macro_code = 900,
        .settle_ms = 10,
        .low_light_luma_threshold = 45,
    });

    try af.startSingleShot(20); // low light -> assist ON
    try std.testing.expect(flash.enabled);
    try std.testing.expectEqual(@as(usize, 1), flash.on_count);
    try std.testing.expectEqual(State.pdaf_converge, af.state);

    const target_pos: u16 = 620;
    var steps: usize = 0;
    while (af.state != .locked and steps < 20) : (steps += 1) {
        clk.delayMs(10);
        const err_codes: i32 = @as(i32, target_pos) - @as(i32, vcm.position);
        const phase_q4: i16 = @intCast(std.math.clamp(@divTrunc(err_codes * 2, 3), -200, 200));
        _ = try af.step(.{
            .contrast_score = syntheticContrast(vcm.position, target_pos),
            .pdaf = .{ .phase_q4 = phase_q4, .confidence = 240, .valid_zones = 8 },
        });
    }

    try std.testing.expectEqual(State.locked, af.state);
    try std.testing.expect(!flash.enabled);
    try std.testing.expectEqual(@as(usize, 1), flash.off_count);
    const diff = if (vcm.position > target_pos) vcm.position - target_pos else target_pos - vcm.position;
    try std.testing.expect(diff <= 8);
}

test "AfController falls back to coarse-to-fine contrast sweep when PDAF confidence is low" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var clk: bus_mod.MockClock = .{};
    var vcm = Dw9807.init(mock_i2c.bus(), clk.clock());
    try vcm.wake(.{});

    var af = try AfController.init(&vcm, clk.clock(), null, .{
        .infinity_code = 120,
        .macro_code = 600,
        .coarse_step = 80,
        .fine_step = 16,
        .settle_ms = 5,
        .max_iterations = 40,
    });

    try af.startSingleShot(120); // bright scene -> no flash assist
    const target_pos: u16 = 412;
    var guard: usize = 0;
    while (af.state != .locked and af.state != .failed and guard < 45) : (guard += 1) {
        clk.delayMs(5);
        _ = try af.step(.{
            .contrast_score = syntheticContrast(vcm.position, target_pos),
            .pdaf = .{ .phase_q4 = 0, .confidence = 10, .valid_zones = 0 },
        });
    }

    try std.testing.expectEqual(State.locked, af.state);
    const diff = if (vcm.position > target_pos) vcm.position - target_pos else target_pos - vcm.position;
    try std.testing.expect(diff <= 16);
}

test "AfController respects settle delay and rejects invalid bounds" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var clk: bus_mod.MockClock = .{};
    var vcm = Dw9807.init(mock_i2c.bus(), clk.clock());

    try std.testing.expectError(error.InvalidBounds, AfController.init(&vcm, clk.clock(), null, .{
        .infinity_code = 500,
        .macro_code = 400,
    }));
    try std.testing.expectError(error.InvalidBounds, AfController.init(&vcm, clk.clock(), null, .{
        .macro_code = 1024,
    }));

    var af = try AfController.init(&vcm, clk.clock(), null, .{ .settle_ms = 20 });
    try af.startSingleShot(100);
    // Stepping before settle_ms elapses does not advance iterations
    try std.testing.expectEqual(State.pdaf_converge, try af.step(.{ .contrast_score = 500 }));
    try std.testing.expectEqual(@as(u16, 0), af.iterations);
    af.cancel();
    try std.testing.expectEqual(State.idle, af.state);
}

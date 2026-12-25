//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-integer motion gesture & orientation hysteresis state machines for
//! `LIS2DTW12` 3-axis accelerometer samples (`SampleMg`, zero floats/heap):
//! - `TapDetector`: single-tap and double-tap impulse/quiet-window debouncer
//! - `TiltDetector`: 4-direction pitch/roll tilt debouncer with enter/exit hysteresis
//! - `FreefallDebouncer`: glitch-tolerant free-fall + drop-impact debouncer with cooldown
//! - `HystereticOrientationTracker`: Schmitt-trigger 4-way orientation hysteresis

const std = @import("std");
const accel = @import("accel.zig");

pub const SampleMg = accel.SampleMg;
pub const Orientation = accel.Orientation;

pub const TapEvent = enum(u8) {
    none = 0,
    single_tap = 1,
    double_tap = 2,
};

pub const TapConfig = struct {
    /// Dynamic (gravity-subtracted) acceleration threshold for a tap impulse (mg).
    threshold_mg: u32 = 750,
    /// Minimum impulse duration to filter 1-sample electrical spikes (ms).
    min_pulse_ms: u32 = 10,
    /// Maximum impulse duration (longer impulses are shakes/tilts, not taps) (ms).
    max_pulse_ms: u32 = 120,
    /// Minimum quiet gap after first tap before accepting a second tap (ms).
    double_min_gap_ms: u32 = 60,
    /// Maximum window after first tap to complete a double-tap before committing single-tap (ms).
    double_max_gap_ms: u32 = 350,
    /// Cooldown lockout after emitting a tap event (ms).
    refractory_ms: u32 = 250,
};

/// Single-tap and double-tap debouncer operating on high-pass dynamic acceleration.
pub const TapDetector = struct {
    cfg: TapConfig = .{},
    grav_initialized: bool = false,
    gx_mg: i32 = 0,
    gy_mg: i32 = 0,
    gz_mg: i32 = 0,

    in_pulse: bool = false,
    pulse_start_ms: u64 = 0,
    pulse_aborted: bool = false,

    awaiting_second: bool = false,
    first_tap_end_ms: u64 = 0,
    refractory_until_ms: u64 = 0,

    single_tap_count: u32 = 0,
    double_tap_count: u32 = 0,

    fn dynamicMagSq(self: *TapDetector, s: SampleMg) u64 {
        if (!self.grav_initialized) {
            self.grav_initialized = true;
            self.gx_mg = s.x_mg;
            self.gy_mg = s.y_mg;
            self.gz_mg = s.z_mg;
            return 0;
        }
        const dx: i64 = @as(i64, s.x_mg) - @as(i64, self.gx_mg);
        const dy: i64 = @as(i64, s.y_mg) - @as(i64, self.gy_mg);
        const dz: i64 = @as(i64, s.z_mg) - @as(i64, self.gz_mg);
        // Slow integer low-pass gravity estimate (alpha = 1/8) when not inside a tap pulse.
        if (!self.in_pulse) {
            self.gx_mg = @intCast(std.math.clamp(@as(i64, self.gx_mg) + @divTrunc(dx, 8), std.math.minInt(i32), std.math.maxInt(i32)));
            self.gy_mg = @intCast(std.math.clamp(@as(i64, self.gy_mg) + @divTrunc(dy, 8), std.math.minInt(i32), std.math.maxInt(i32)));
            self.gz_mg = @intCast(std.math.clamp(@as(i64, self.gz_mg) + @divTrunc(dz, 8), std.math.minInt(i32), std.math.maxInt(i32)));
        }
        const ax: u128 = @abs(dx);
        const ay: u128 = @abs(dy);
        const az: u128 = @abs(dz);
        const sum_sq: u128 = (ax * ax) + (ay * ay) + (az * az);
        return @intCast(@min(sum_sq, std.math.maxInt(u64)));
    }

    pub fn update(self: *TapDetector, s: SampleMg, now_ms: u64) TapEvent {
        const dyn_sq = self.dynamicMagSq(s);
        const thr_sq: u64 = @as(u64, self.cfg.threshold_mg) * self.cfg.threshold_mg;
        const above = dyn_sq >= thr_sq;

        if (now_ms < self.refractory_until_ms) {
            self.in_pulse = false;
            self.pulse_aborted = false;
            return .none;
        }

        // Commit pending single tap once double-tap window expires without a second pulse.
        if (self.awaiting_second and !self.in_pulse and
            (now_ms -| self.first_tap_end_ms > self.cfg.double_max_gap_ms))
        {
            self.awaiting_second = false;
            self.refractory_until_ms = now_ms +| self.cfg.refractory_ms;
            self.single_tap_count +|= 1;
            return .single_tap;
        }

        if (above) {
            if (!self.in_pulse) {
                self.in_pulse = true;
                self.pulse_start_ms = now_ms;
                self.pulse_aborted = false;
            } else if (now_ms -| self.pulse_start_ms > self.cfg.max_pulse_ms) {
                self.pulse_aborted = true;
            }
            return .none;
        }

        // Falling edge of a pulse.
        if (self.in_pulse) {
            self.in_pulse = false;
            const dur = now_ms -| self.pulse_start_ms;
            const valid_pulse = !self.pulse_aborted and
                dur >= self.cfg.min_pulse_ms and
                dur <= self.cfg.max_pulse_ms;
            self.pulse_aborted = false;
            if (!valid_pulse) return .none;

            if (self.awaiting_second) {
                const gap = self.pulse_start_ms -| self.first_tap_end_ms;
                if (gap >= self.cfg.double_min_gap_ms and gap <= self.cfg.double_max_gap_ms) {
                    self.awaiting_second = false;
                    self.refractory_until_ms = now_ms +| self.cfg.refractory_ms;
                    self.double_tap_count +|= 1;
                    return .double_tap;
                }
                // Too fast after first tap (ringing bounce); ignore.
                return .none;
            }
            self.awaiting_second = true;
            self.first_tap_end_ms = now_ms;
        }
        return .none;
    }
};

pub const TiltDirection = enum(u8) {
    level = 0,
    tilt_left = 1,
    tilt_right = 2,
    tilt_forward = 3,
    tilt_back = 4,
};

pub const TiltConfig = struct {
    /// Axis magnitude required to enter a tilted state (mg, ~30 deg).
    enter_mg: i32 = 500,
    /// Axis magnitude below which a tilted state returns to `.level` (mg, ~17 deg).
    exit_mg: i32 = 300,
    /// Minimum margin between dominant and orthogonal axes to enter a tilt (mg).
    axis_margin_mg: i32 = 150,
    /// Sustained dwell duration required to commit a tilt transition (ms).
    debounce_ms: u32 = 180,
    /// Cooldown after emitting a non-level tilt before emitting another (ms).
    cooldown_ms: u32 = 300,
};

/// Hysteretic 4-direction pitch/roll tilt debouncer (e.g. tilt-to-wake / page turn).
pub const TiltDetector = struct {
    cfg: TiltConfig = .{},
    current: TiltDirection = .level,
    pending: ?TiltDirection = null,
    pending_since_ms: u64 = 0,
    cooldown_until_ms: u64 = 0,
    tilt_events: u32 = 0,

    fn absToI64(v: i32) i64 {
        return @intCast(@abs(v));
    }

    fn classifyRaw(self: TiltDetector, s: SampleMg) TiltDirection {
        const ax = absToI64(s.x_mg);
        const ay = absToI64(s.y_mg);
        const exit_i64: i64 = self.cfg.exit_mg;

        // If already tilted, stay in current direction until magnitude falls below exit_mg.
        switch (self.current) {
            .tilt_right => if (@as(i64, s.x_mg) >= exit_i64) return .tilt_right,
            .tilt_left => if (@as(i64, s.x_mg) <= -exit_i64) return .tilt_left,
            .tilt_forward => if (@as(i64, s.y_mg) >= exit_i64) return .tilt_forward,
            .tilt_back => if (@as(i64, s.y_mg) <= -exit_i64) return .tilt_back,
            .level => {},
        }

        if (ax >= self.cfg.enter_mg and ax - ay >= self.cfg.axis_margin_mg) {
            return if (s.x_mg > 0) .tilt_right else .tilt_left;
        }
        if (ay >= self.cfg.enter_mg and ay - ax >= self.cfg.axis_margin_mg) {
            return if (s.y_mg > 0) .tilt_forward else .tilt_back;
        }
        return .level;
    }

    pub fn update(self: *TiltDetector, s: SampleMg, now_ms: u64) ?TiltDirection {
        const raw = self.classifyRaw(s);
        if (raw == self.current) {
            self.pending = null;
            return null;
        }
        if (raw != .level and now_ms < self.cooldown_until_ms) {
            self.pending = null;
            return null;
        }
        if (self.pending) |p| {
            if (p != raw) {
                self.pending = raw;
                self.pending_since_ms = now_ms;
                return null;
            }
            if (now_ms -| self.pending_since_ms >= self.cfg.debounce_ms) {
                self.current = raw;
                self.pending = null;
                if (raw != .level) {
                    self.cooldown_until_ms = now_ms +| self.cfg.cooldown_ms;
                    self.tilt_events +|= 1;
                }
                return raw;
            }
            return null;
        }
        self.pending = raw;
        self.pending_since_ms = now_ms;
        return null;
    }
};

pub const FreefallEvent = enum(u8) {
    none = 0,
    freefall_confirmed = 1,
    drop_impact_confirmed = 2,
};

pub const FreefallDebounceConfig = struct {
    /// Total acceleration at/below this enters free-fall (mg).
    enter_threshold_mg: u32 = 320,
    /// Total acceleration above this exits free-fall (hysteresis > enter_threshold_mg).
    exit_threshold_mg: u32 = 480,
    /// Sustained free-fall duration required to confirm a drop (ms).
    min_duration_ms: u32 = 120,
    /// Consecutive above-exit noise samples tolerated without resetting free-fall.
    max_glitch_samples: u8 = 1,
    /// High-G impact threshold following a confirmed free-fall (mg).
    impact_threshold_mg: u32 = 3000,
    /// Window after free-fall confirmation in which an impact emits `.drop_impact_confirmed` (ms).
    impact_window_ms: u32 = 1000,
    /// Refractory cooldown after free-fall/impact emission (ms).
    refractory_ms: u32 = 500,
};

/// Glitch-tolerant free-fall and drop-impact debouncer with Schmitt hysteresis.
pub const FreefallDebouncer = struct {
    cfg: FreefallDebounceConfig = .{},
    in_freefall: bool = false,
    start_ms: u64 = 0,
    emitted: bool = false,
    glitch_streak: u8 = 0,
    last_drop_ms: ?u64 = null,
    refractory_until_ms: u64 = 0,
    confirmed_drops: u32 = 0,
    confirmed_impacts: u32 = 0,

    pub fn update(self: *FreefallDebouncer, s: SampleMg, now_ms: u64) FreefallEvent {
        const mag2 = s.magnitudeSq();
        const enter_sq: u64 = @as(u64, self.cfg.enter_threshold_mg) * self.cfg.enter_threshold_mg;
        const exit_sq: u64 = @as(u64, self.cfg.exit_threshold_mg) * self.cfg.exit_threshold_mg;
        const impact_sq: u64 = @as(u64, self.cfg.impact_threshold_mg) * self.cfg.impact_threshold_mg;

        if (self.last_drop_ms) |drop_t| {
            if (now_ms -| drop_t > self.cfg.impact_window_ms) {
                self.last_drop_ms = null;
            } else if (mag2 >= impact_sq) {
                self.last_drop_ms = null;
                self.in_freefall = false;
                self.emitted = false;
                self.glitch_streak = 0;
                self.refractory_until_ms = now_ms +| self.cfg.refractory_ms;
                self.confirmed_impacts +|= 1;
                return .drop_impact_confirmed;
            }
        }

        if (now_ms < self.refractory_until_ms) return .none;

        if (!self.in_freefall) {
            if (mag2 <= enter_sq) {
                self.in_freefall = true;
                self.start_ms = now_ms;
                self.emitted = false;
                self.glitch_streak = 0;
            }
            return .none;
        }

        // Inside free-fall: allow exit hysteresis band & brief single-sample noise glitches.
        if (mag2 > exit_sq) {
            self.glitch_streak +|= 1;
            if (self.glitch_streak > self.cfg.max_glitch_samples) {
                self.in_freefall = false;
                self.emitted = false;
                self.glitch_streak = 0;
            }
            return .none;
        }

        self.glitch_streak = 0;
        if (!self.emitted and (now_ms -| self.start_ms >= self.cfg.min_duration_ms)) {
            self.emitted = true;
            self.last_drop_ms = now_ms;
            self.confirmed_drops +|= 1;
            return .freefall_confirmed;
        }
        return .none;
    }
};

pub const OrientationHysteresisConfig = struct {
    /// Dominant axis required to switch to a NEW orientation (mg).
    enter_axis_mg: i32 = 680,
    /// Lower threshold keeping the CURRENT orientation latched (mg, `< enter_axis_mg`).
    stay_axis_mg: i32 = 520,
    /// Axis separation required to switch to a NEW orientation (mg).
    enter_deadband_mg: i32 = 280,
    /// Lower separation keeping the CURRENT orientation latched (mg).
    stay_deadband_mg: i32 = 140,
    /// `|z_mg|` above this enters flat-on-desk hold mode (mg).
    flat_enter_z_mg: i32 = 860,
    /// `|z_mg|` must fall below this to exit flat-on-desk hold mode (mg).
    flat_exit_z_mg: i32 = 740,
    /// Sustained dwell time before committing a rotation (ms).
    hold_ms: u32 = 350,
    /// Post-rotation settle cooldown preventing bounce-back (ms).
    settle_cooldown_ms: u32 = 400,
};

/// Schmitt-trigger 4-way orientation hysteresis tracker with flat-desk latch
/// and post-rotation settle cooldown.
pub const HystereticOrientationTracker = struct {
    cfg: OrientationHysteresisConfig = .{},
    current: Orientation = .portrait,
    flat_latched: bool = false,
    locked: bool = false,
    pending: ?Orientation = null,
    pending_since_ms: u64 = 0,
    cooldown_until_ms: u64 = 0,
    rotations: u32 = 0,

    pub fn init(cfg: OrientationHysteresisConfig, initial: Orientation) HystereticOrientationTracker {
        return .{ .cfg = cfg, .current = initial };
    }

    fn absI32(v: i32) i32 {
        return if (v < 0) -v else v;
    }

    fn currentStillValid(self: HystereticOrientationTracker, s: SampleMg) bool {
        const ax = absI32(s.x_mg);
        const ay = absI32(s.y_mg);
        return switch (self.current) {
            .portrait => s.y_mg >= self.cfg.stay_axis_mg and (ay - ax) >= self.cfg.stay_deadband_mg,
            .portrait_inv => s.y_mg <= -self.cfg.stay_axis_mg and (ay - ax) >= self.cfg.stay_deadband_mg,
            .landscape_cw => s.x_mg >= self.cfg.stay_axis_mg and (ax - ay) >= self.cfg.stay_deadband_mg,
            .landscape_ccw => s.x_mg <= -self.cfg.stay_axis_mg and (ax - ay) >= self.cfg.stay_deadband_mg,
        };
    }

    fn classifyNew(self: HystereticOrientationTracker, s: SampleMg) ?Orientation {
        const ax = absI32(s.x_mg);
        const ay = absI32(s.y_mg);
        if (ay >= self.cfg.enter_axis_mg and (ay - ax) >= self.cfg.enter_deadband_mg) {
            return if (s.y_mg >= 0) .portrait else .portrait_inv;
        }
        if (ax >= self.cfg.enter_axis_mg and (ax - ay) >= self.cfg.enter_deadband_mg) {
            return if (s.x_mg >= 0) .landscape_cw else .landscape_ccw;
        }
        return null;
    }

    pub fn update(self: *HystereticOrientationTracker, s: SampleMg, now_ms: u64) ?Orientation {
        const az = absI32(s.z_mg);
        if (self.flat_latched) {
            if (az <= self.cfg.flat_exit_z_mg) self.flat_latched = false;
        } else if (az >= self.cfg.flat_enter_z_mg) {
            self.flat_latched = true;
        }

        if (self.locked or self.flat_latched or now_ms < self.cooldown_until_ms) {
            self.pending = null;
            return null;
        }

        // Hysteresis: while current orientation still satisfies its stay band, never rotate.
        if (self.currentStillValid(s)) {
            self.pending = null;
            return null;
        }

        const cand = self.classifyNew(s) orelse {
            self.pending = null;
            return null;
        };
        if (cand == self.current) {
            self.pending = null;
            return null;
        }

        if (self.pending) |p| {
            if (p != cand) {
                self.pending = cand;
                self.pending_since_ms = now_ms;
                return null;
            }
            if (now_ms -| self.pending_since_ms >= self.cfg.hold_ms) {
                self.current = cand;
                self.pending = null;
                self.cooldown_until_ms = now_ms + self.cfg.settle_cooldown_ms;
                self.rotations +|= 1;
                return cand;
            }
            return null;
        }
        self.pending = cand;
        self.pending_since_ms = now_ms;
        return null;
    }
};

test "TapDetector distinguishes single-tap, double-tap, and rejects long shakes" {
    var det = TapDetector{};
    const rest = SampleMg{ .x_mg = 0, .y_mg = 0, .z_mg = 1000 };
    const hit = SampleMg{ .x_mg = 0, .y_mg = 0, .z_mg = 2000 };

    // Establish gravity baseline.
    try std.testing.expectEqual(TapEvent.none, det.update(rest, 0));

    // Single tap: 30 ms pulse, then quiet past 350 ms double-tap window.
    try std.testing.expectEqual(TapEvent.none, det.update(hit, 100));
    try std.testing.expectEqual(TapEvent.none, det.update(rest, 130));
    try std.testing.expectEqual(TapEvent.none, det.update(rest, 300));
    try std.testing.expectEqual(TapEvent.single_tap, det.update(rest, 500));
    try std.testing.expectEqual(@as(u32, 1), det.single_tap_count);

    // Double tap after refractory window (500 + 250 = 750 ms).
    try std.testing.expectEqual(TapEvent.none, det.update(hit, 900));
    try std.testing.expectEqual(TapEvent.none, det.update(rest, 930));
    try std.testing.expectEqual(TapEvent.none, det.update(hit, 1050)); // 120 ms gap
    try std.testing.expectEqual(TapEvent.double_tap, det.update(rest, 1080));
    try std.testing.expectEqual(@as(u32, 1), det.double_tap_count);

    // Long sustained shake (> 120 ms) is rejected.
    try std.testing.expectEqual(TapEvent.none, det.update(hit, 1500));
    try std.testing.expectEqual(TapEvent.none, det.update(hit, 1650));
    try std.testing.expectEqual(TapEvent.none, det.update(rest, 1700));
    try std.testing.expectEqual(TapEvent.none, det.update(rest, 2200));
    try std.testing.expectEqual(@as(u32, 1), det.single_tap_count);
}

test "TiltDetector applies enter/exit hysteresis, debounce, and cooldown" {
    var tilt = TiltDetector{ .cfg = .{
        .enter_mg = 500,
        .exit_mg = 300,
        .debounce_ms = 150,
        .cooldown_ms = 250,
    } };
    const level = SampleMg{ .x_mg = 0, .y_mg = 0, .z_mg = 1000 };
    const right_enter = SampleMg{ .x_mg = 600, .y_mg = 0, .z_mg = 800 };
    const right_hold = SampleMg{ .x_mg = 380, .y_mg = 0, .z_mg = 925 }; // between exit (300) and enter (500)

    try std.testing.expectEqual(@as(?TiltDirection, null), tilt.update(right_enter, 0));
    try std.testing.expectEqual(@as(?TiltDirection, null), tilt.update(right_enter, 100));
    try std.testing.expectEqual(@as(?TiltDirection, .tilt_right), tilt.update(right_enter, 160));

    // Inside hysteresis band (380 mg > 300 mg exit) stays tilted without chattering back to level.
    try std.testing.expectEqual(@as(?TiltDirection, null), tilt.update(right_hold, 300));
    try std.testing.expectEqual(@as(?TiltDirection, null), tilt.update(right_hold, 600));
    try std.testing.expectEqual(TiltDirection.tilt_right, tilt.current);

    // Drop below exit_mg returns to level after debounce.
    try std.testing.expectEqual(@as(?TiltDirection, null), tilt.update(level, 700));
    try std.testing.expectEqual(@as(?TiltDirection, .level), tilt.update(level, 860));
}

test "FreefallDebouncer tolerates single noise glitch and confirms drop then impact" {
    var ff = FreefallDebouncer{};
    const zero_g = SampleMg{ .x_mg = 40, .y_mg = -30, .z_mg = 50 };
    const mid_hyst = SampleMg{ .x_mg = 250, .y_mg = 200, .z_mg = 200 }; // ~377 mg (between 320 enter and 480 exit)
    const glitch = SampleMg{ .x_mg = 0, .y_mg = 0, .z_mg = 700 };
    const impact = SampleMg{ .x_mg = 3200, .y_mg = -1000, .z_mg = 500 };

    try std.testing.expectEqual(FreefallEvent.none, ff.update(zero_g, 0));
    try std.testing.expectEqual(FreefallEvent.none, ff.update(mid_hyst, 40)); // stays in freefall via hysteresis
    try std.testing.expectEqual(FreefallEvent.none, ff.update(glitch, 60)); // 1 noise sample tolerated
    try std.testing.expectEqual(FreefallEvent.freefall_confirmed, ff.update(zero_g, 130));
    try std.testing.expectEqual(@as(u32, 1), ff.confirmed_drops);

    try std.testing.expectEqual(FreefallEvent.drop_impact_confirmed, ff.update(impact, 250));
    try std.testing.expectEqual(@as(u32, 1), ff.confirmed_impacts);

    // Immediately after impact, refractory window suppresses re-trigger.
    try std.testing.expectEqual(FreefallEvent.none, ff.update(zero_g, 300));
    try std.testing.expectEqual(FreefallEvent.none, ff.update(zero_g, 500));
}

test "HystereticOrientationTracker latches flat-desk hysteresis and settle cooldown" {
    var trk = HystereticOrientationTracker.init(.{}, .portrait);
    const flat_enter = SampleMg{ .x_mg = 900, .y_mg = 0, .z_mg = 900 }; // |z| >= 860
    const flat_mid = SampleMg{ .x_mg = 900, .y_mg = 0, .z_mg = 780 }; // stays latched (> 740 exit)
    const landscape = SampleMg{ .x_mg = 950, .y_mg = 50, .z_mg = 100 };
    const portrait_back = SampleMg{ .x_mg = 50, .y_mg = 950, .z_mg = 100 };

    // Flat-on-desk latches and stays latched at 780 mg until z drops below 740 mg.
    try std.testing.expectEqual(@as(?Orientation, null), trk.update(flat_enter, 0));
    try std.testing.expect(trk.flat_latched);
    try std.testing.expectEqual(@as(?Orientation, null), trk.update(flat_mid, 400));
    try std.testing.expect(trk.flat_latched);

    // Tilting upright clears flat latch and commits landscape_cw after hold_ms (350 ms).
    try std.testing.expectEqual(@as(?Orientation, null), trk.update(landscape, 500));
    try std.testing.expect(!trk.flat_latched);
    try std.testing.expectEqual(@as(?Orientation, .landscape_cw), trk.update(landscape, 860));

    // Inside settle cooldown (860..1260 ms), immediate swing back to portrait is ignored.
    try std.testing.expectEqual(@as(?Orientation, null), trk.update(portrait_back, 1000));
    try std.testing.expectEqual(@as(?Orientation, null), trk.update(portrait_back, 1250));

    // After cooldown expires, sustained portrait commits cleanly.
    try std.testing.expectEqual(@as(?Orientation, null), trk.update(portrait_back, 1300));
    try std.testing.expectEqual(@as(?Orientation, .portrait), trk.update(portrait_back, 1660));
    try std.testing.expectEqual(@as(u32, 2), trk.rotations);
}

test "motion detectors handle minInt/maxInt(i32) samples and maxInt(u64) timestamps without overflow" {
    var tap = TapDetector{};
    _ = tap.update(.{ .x_mg = std.math.maxInt(i32), .y_mg = 0, .z_mg = 0 }, std.math.maxInt(u64) - 5);
    _ = tap.update(.{ .x_mg = std.math.minInt(i32), .y_mg = std.math.minInt(i32), .z_mg = std.math.maxInt(i32) }, std.math.maxInt(u64) - 2);
    var tilt = TiltDetector{};
    _ = tilt.update(.{ .x_mg = std.math.minInt(i32), .y_mg = 0, .z_mg = 0 }, std.math.maxInt(u64) - 500);
    const ev = tilt.update(.{ .x_mg = std.math.minInt(i32), .y_mg = 0, .z_mg = 0 }, std.math.maxInt(u64) - 10);
    try std.testing.expectEqual(@as(?TiltDirection, .tilt_left), ev);
    try std.testing.expectEqual(std.math.maxInt(u64), tilt.cooldown_until_ms);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap burst and timelapse capture state machine for `fw_drv_camera`.
//!
//! Features:
//! - Rapid multi-frame burst mode with optional AE/AF lock on frame 0 and
//!   exposure bracketing (quarter-stop EV offsets, e.g. -1 / 0 / +1 EV)
//! - Fixed-cadence timelapse mode with monotonic wrap-safe millisecond timing,
//!   drift-free scheduling, overrun interval-drop accounting (no catch-up storm),
//!   and optional rail sleep + pre-wake lead time between shots
//! - Bounded consecutive-error fault latch, pause/resume, and explicit abort
//!   reasons (user cancel, storage full, low battery, thermal lockout)

const std = @import("std");

pub const Error = error{
    InvalidConfig,
    InvalidState,
};

/// Operating mode of a capture session.
pub const SessionMode = enum(u8) {
    burst,
    timelapse,
};

/// Reason a session was stopped early.
pub const AbortReason = enum(u8) {
    none,
    user_cancelled,
    storage_full,
    low_battery,
    thermal_lockout,
    sensor_fault,
};

/// Lifecycle state of `CaptureSessionFsm`.
pub const State = enum(u8) {
    idle,
    warming_up,
    ready_to_capture,
    capturing,
    waiting_interval,
    paused,
    completed,
    aborted,
    faulted,
};

/// Maximum bracket entries stored inline (zero heap).
pub const max_bracket_steps: usize = 5;

/// Session configuration for burst or timelapse capture.
pub const Config = struct {
    mode: SessionMode = .burst,
    /// Total frames to capture. Must be > 0 for `.burst`; `0` means unlimited
    /// (until explicitly aborted) for `.timelapse`.
    target_frames: u32 = 3,
    /// Minimum spacing between consecutive frames in milliseconds.
    min_inter_frame_ms: u32 = 100,
    /// Target interval between frames for `.timelapse` (ms). Ignored for `.burst`
    /// unless greater than `min_inter_frame_ms`.
    interval_ms: u32 = 5_000,
    /// Power down sensor/VCM rails between timelapse shots when true.
    sleep_between_frames: bool = false,
    /// Wake rails this many ms before the next timelapse frame is due.
    wakeup_lead_ms: u32 = 400,
    /// Lock AE and AF after frame 0 in burst mode for consistent exposure/focus.
    lock_ae_af_after_first: bool = true,
    /// Maximum warmup frames to wait for AE/AWB convergence before forcing capture.
    max_warmup_frames: u8 = 8,
    /// Consecutive capture errors before transitioning to `.faulted`.
    max_consecutive_errors: u8 = 3,
    /// Optional exposure bracketing offsets in quarter-stops (`4` = +1 EV, `-4` = -1 EV).
    /// `bracket_len == 0` disables bracketing (always `0` EV offset).
    bracket_ev_q4: [max_bracket_steps]i8 = @splat(0),
    bracket_len: u8 = 0,

    pub fn validate(self: Config) Error!void {
        if (self.mode == .burst and self.target_frames == 0) return error.InvalidConfig;
        if (self.max_consecutive_errors == 0) return error.InvalidConfig;
        if (self.bracket_len > max_bracket_steps) return error.InvalidConfig;
        for (self.bracket_ev_q4[0..self.bracket_len]) |ev| {
            if (ev < -16 or ev > 16) return error.InvalidConfig;
        }
        if (self.mode == .timelapse) {
            if (self.interval_ms == 0 or self.interval_ms < self.min_inter_frame_ms) {
                return error.InvalidConfig;
            }
            if (self.sleep_between_frames and self.wakeup_lead_ms >= self.interval_ms) {
                return error.InvalidConfig;
            }
        }
    }
};

/// Command emitted by `CaptureSessionFsm.poll()` telling the caller what to do next.
pub const Action = union(enum) {
    /// Wait; `wait_ms` hints how long until the next interesting edge.
    wait: u32,
    /// Wake sensor/VCM rails and prepare for capture.
    wake_rails,
    /// Run one preview / AE-AWB convergence frame.
    settle_preview,
    /// Trigger still capture for this frame slot.
    capture: CaptureDirective,
    /// Power down sensor/VCM rails during timelapse idle window.
    sleep_rails,
    /// Session finished cleanly.
    completed,
    /// Session terminated early due to abort or persistent fault.
    stopped: AbortReason,
};

/// Parameters for the next still capture issued by the FSM.
pub const CaptureDirective = struct {
    frame_index: u32,
    /// Exposure offset in quarter-stops (`0` = nominal, `+4` = +1 EV, `-4` = -1 EV).
    ev_q4_offset: i8,
    /// True when the caller should hold AE/AF locked rather than re-metering.
    hold_ae_af_lock: bool,
};

/// Immutable telemetry snapshot of session progress.
pub const Telemetry = struct {
    state: State,
    mode: SessionMode,
    captured_frames: u32,
    target_frames: u32,
    dropped_intervals: u32,
    consecutive_errors: u8,
    total_errors: u32,
    rails_awake: bool,
    abort_reason: AbortReason,
};

/// Zero-heap burst & timelapse capture FSM.
pub const CaptureSessionFsm = struct {
    config: Config = .{},
    state: State = .idle,
    captured_frames: u32 = 0,
    dropped_intervals: u32 = 0,
    warmup_frames: u8 = 0,
    consecutive_errors: u8 = 0,
    total_errors: u32 = 0,
    rails_awake: bool = false,
    wake_requested: bool = false,
    sleep_requested: bool = false,
    next_due_ms: u32 = 0,
    paused_remaining_ms: u32 = 0,
    abort_reason: AbortReason = .none,

    pub fn init(cfg: Config) Error!CaptureSessionFsm {
        try cfg.validate();
        return .{ .config = cfg };
    }

    /// Start the session at monotonic timestamp `now_ms`.
    pub fn start(self: *CaptureSessionFsm, now_ms: u32, rails_already_awake: bool) Error!void {
        if (self.state != .idle and self.state != .completed and self.state != .aborted and self.state != .faulted) {
            return error.InvalidState;
        }
        self.captured_frames = 0;
        self.dropped_intervals = 0;
        self.warmup_frames = 0;
        self.consecutive_errors = 0;
        self.total_errors = 0;
        self.rails_awake = rails_already_awake;
        self.wake_requested = false;
        self.sleep_requested = false;
        self.next_due_ms = now_ms;
        self.paused_remaining_ms = 0;
        self.abort_reason = .none;
        self.state = if (self.config.max_warmup_frames > 0) .warming_up else .ready_to_capture;
    }

    /// Poll the FSM at monotonic timestamp `now_ms` to obtain the next action.
    pub fn poll(self: *CaptureSessionFsm, now_ms: u32) Action {
        switch (self.state) {
            .idle => return .{ .wait = 0 },
            .completed => return .completed,
            .aborted, .faulted => return .{ .stopped = self.abort_reason },
            .paused => return .{ .wait = self.paused_remaining_ms },
            .capturing => return .{ .wait = 0 },

            .warming_up => {
                if (!self.rails_awake) {
                    self.wake_requested = true;
                    return .wake_rails;
                }
                if (self.warmup_frames >= self.config.max_warmup_frames) {
                    self.state = .ready_to_capture;
                    return self.issueCapture();
                }
                return .settle_preview;
            },

            .ready_to_capture => {
                if (!self.rails_awake) {
                    self.wake_requested = true;
                    return .wake_rails;
                }
                return self.issueCapture();
            },

            .waiting_interval => {
                const rem = remainingMs(now_ms, self.next_due_ms);
                if (rem == 0) {
                    // Check if host stalled across multiple intervals (drift-free overrun tracking).
                    const period = self.effectivePeriodMs();
                    const late = now_ms -% self.next_due_ms;
                    if (period > 0 and late >= period) {
                        const skipped = late / period;
                        self.dropped_intervals +|= skipped;
                        self.next_due_ms = self.next_due_ms +% (skipped *% period);
                    }
                    if (!self.rails_awake) {
                        self.wake_requested = true;
                        return .wake_rails;
                    }
                    self.state = if (self.sleep_requested and self.config.max_warmup_frames > 0)
                        .warming_up
                    else
                        .ready_to_capture;
                    self.sleep_requested = false;
                    self.warmup_frames = 0;
                    return if (self.state == .warming_up) .settle_preview else self.issueCapture();
                }

                if (self.config.mode == .timelapse and self.config.sleep_between_frames) {
                    if (self.rails_awake and rem > self.config.wakeup_lead_ms) {
                        self.sleep_requested = true;
                        return .sleep_rails;
                    }
                    if (!self.rails_awake and rem <= self.config.wakeup_lead_ms) {
                        self.wake_requested = true;
                        return .wake_rails;
                    }
                }
                return .{ .wait = rem };
            },
        }
    }

    /// Notify the FSM that hardware rails are now awake and streaming.
    pub fn reportRailsAwake(self: *CaptureSessionFsm) void {
        self.rails_awake = true;
        self.wake_requested = false;
        if (self.state == .waiting_interval and self.sleep_requested) {
            // Woke up ahead of schedule for pre-wake warmup.
            self.sleep_requested = false;
            self.warmup_frames = 0;
        }
    }

    /// Notify the FSM that hardware rails have been powered down cleanly.
    pub fn reportRailsAsleep(self: *CaptureSessionFsm) void {
        self.rails_awake = false;
    }

    /// Report completion of one preview/convergence frame during `.warming_up`.
    pub fn reportWarmupFrame(self: *CaptureSessionFsm, converged: bool) Error!void {
        if (self.state != .warming_up) return error.InvalidState;
        self.warmup_frames +|= 1;
        if (converged or self.warmup_frames >= self.config.max_warmup_frames) {
            self.state = .ready_to_capture;
        }
    }

    /// Report successful completion of the active capture at `now_ms`.
    pub fn reportCaptureSuccess(self: *CaptureSessionFsm, now_ms: u32) Error!void {
        if (self.state != .capturing) return error.InvalidState;
        self.captured_frames +|= 1;
        self.consecutive_errors = 0;

        if (self.config.target_frames > 0 and self.captured_frames >= self.config.target_frames) {
            self.state = .completed;
            return;
        }

        const period = self.effectivePeriodMs();
        if (self.config.mode == .timelapse) {
            // Fixed-cadence scheduling: anchor to previous scheduled deadline when not overrun.
            const candidate = self.next_due_ms +% period;
            self.next_due_ms = if (remainingMs(now_ms, candidate) == 0)
                now_ms +% self.config.min_inter_frame_ms
            else
                candidate;
        } else {
            self.next_due_ms = now_ms +% period;
        }
        self.state = .waiting_interval;
    }

    /// Report a transient or persistent capture error at `now_ms`.
    pub fn reportCaptureError(self: *CaptureSessionFsm, now_ms: u32) Error!void {
        if (self.state != .capturing) return error.InvalidState;
        self.consecutive_errors +|= 1;
        self.total_errors +|= 1;
        if (self.consecutive_errors >= self.config.max_consecutive_errors) {
            self.abort_reason = .sensor_fault;
            self.state = .faulted;
            return;
        }
        self.next_due_ms = now_ms +% self.config.min_inter_frame_ms;
        self.state = .waiting_interval;
    }

    /// Pause an active waiting/ready/warmup session, preserving remaining interval time.
    pub fn pause(self: *CaptureSessionFsm, now_ms: u32) Error!void {
        switch (self.state) {
            .waiting_interval, .ready_to_capture, .warming_up => {
                self.paused_remaining_ms = remainingMs(now_ms, self.next_due_ms);
                self.state = .paused;
            },
            else => return error.InvalidState,
        }
    }

    /// Resume a paused session at `now_ms`.
    pub fn @"resume"(self: *CaptureSessionFsm, now_ms: u32) Error!void {
        if (self.state != .paused) return error.InvalidState;
        self.next_due_ms = now_ms +% self.paused_remaining_ms;
        self.paused_remaining_ms = 0;
        self.state = if (self.next_due_ms == now_ms) .ready_to_capture else .waiting_interval;
    }

    /// Abort the session immediately with a reason (storage full, low battery, user cancel).
    pub fn abort(self: *CaptureSessionFsm, reason: AbortReason) void {
        if (self.state == .completed) return;
        self.abort_reason = if (reason == .none) .user_cancelled else reason;
        self.state = .aborted;
    }

    /// Reset a faulted or aborted session back to `.idle` after recovery.
    pub fn reset(self: *CaptureSessionFsm) void {
        self.state = .idle;
        self.consecutive_errors = 0;
        self.warmup_frames = 0;
        self.wake_requested = false;
        self.sleep_requested = false;
        self.abort_reason = .none;
    }

    pub fn telemetry(self: CaptureSessionFsm) Telemetry {
        return .{
            .state = self.state,
            .mode = self.config.mode,
            .captured_frames = self.captured_frames,
            .target_frames = self.config.target_frames,
            .dropped_intervals = self.dropped_intervals,
            .consecutive_errors = self.consecutive_errors,
            .total_errors = self.total_errors,
            .rails_awake = self.rails_awake,
            .abort_reason = self.abort_reason,
        };
    }

    fn effectivePeriodMs(self: CaptureSessionFsm) u32 {
        return switch (self.config.mode) {
            .burst => self.config.min_inter_frame_ms,
            .timelapse => @max(self.config.interval_ms, self.config.min_inter_frame_ms),
        };
    }

    fn issueCapture(self: *CaptureSessionFsm) Action {
        const idx = self.captured_frames;
        const ev_q4: i8 = if (self.config.bracket_len > 0)
            self.config.bracket_ev_q4[@intCast(idx % self.config.bracket_len)]
        else
            0;
        const hold_lock = (self.config.mode == .burst) and self.config.lock_ae_af_after_first and (idx > 0);
        self.state = .capturing;
        return .{ .capture = .{
            .frame_index = idx,
            .ev_q4_offset = ev_q4,
            .hold_ae_af_lock = hold_lock,
        } };
    }
};

/// Signed wrap-safe remaining milliseconds until `due_ms` (`0` if due or past due).
pub fn remainingMs(now_ms: u32, due_ms: u32) u32 {
    const diff: i32 = @bitCast(due_ms -% now_ms);
    if (diff <= 0) return 0;
    return @intCast(diff);
}

test "burst_timelapse burst mode executes EV bracketing with AE/AF lock and completes" {
    var fsm = try CaptureSessionFsm.init(.{
        .mode = .burst,
        .target_frames = 3,
        .min_inter_frame_ms = 120,
        .lock_ae_af_after_first = true,
        .max_warmup_frames = 2,
        .bracket_ev_q4 = .{ -4, 0, 4, 0, 0 },
        .bracket_len = 3,
    });

    try fsm.start(1_000, false);
    try std.testing.expectEqual(Action.wake_rails, fsm.poll(1_000));
    fsm.reportRailsAwake();
    try std.testing.expectEqual(Action.settle_preview, fsm.poll(1_010));
    try fsm.reportWarmupFrame(true);

    // Frame 0: -1 EV, unlocked.
    const a0 = fsm.poll(1_020);
    try std.testing.expectEqual(@as(u32, 0), a0.capture.frame_index);
    try std.testing.expectEqual(@as(i8, -4), a0.capture.ev_q4_offset);
    try std.testing.expect(!a0.capture.hold_ae_af_lock);
    try fsm.reportCaptureSuccess(1_050);

    // Must wait min_inter_frame_ms (120 ms -> due at 1170).
    try std.testing.expectEqual(@as(u32, 70), fsm.poll(1_100).wait);

    // Frame 1: 0 EV, AE/AF locked.
    const a1 = fsm.poll(1_170);
    try std.testing.expectEqual(@as(u32, 1), a1.capture.frame_index);
    try std.testing.expectEqual(@as(i8, 0), a1.capture.ev_q4_offset);
    try std.testing.expect(a1.capture.hold_ae_af_lock);
    try fsm.reportCaptureSuccess(1_200);

    // Frame 2: +1 EV, AE/AF locked -> completes.
    const a2 = fsm.poll(1_320);
    try std.testing.expectEqual(@as(u32, 2), a2.capture.frame_index);
    try std.testing.expectEqual(@as(i8, 4), a2.capture.ev_q4_offset);
    try std.testing.expect(a2.capture.hold_ae_af_lock);
    try fsm.reportCaptureSuccess(1_350);

    try std.testing.expectEqual(Action.completed, fsm.poll(1_400));
    try std.testing.expectEqual(@as(u32, 3), fsm.telemetry().captured_frames);
}

test "burst_timelapse timelapse mode sleeps rails, pre-wakes, and accounts overrun drops" {
    var fsm = try CaptureSessionFsm.init(.{
        .mode = .timelapse,
        .target_frames = 3,
        .interval_ms = 10_000,
        .min_inter_frame_ms = 200,
        .sleep_between_frames = true,
        .wakeup_lead_ms = 500,
        .max_warmup_frames = 0,
    });

    try fsm.start(0, true);
    const f0 = fsm.poll(0);
    try std.testing.expectEqual(@as(u32, 0), f0.capture.frame_index);
    try fsm.reportCaptureSuccess(200);

    // Immediately after capture with 9800 ms left (> 500 ms lead): sleep rails.
    try std.testing.expectEqual(Action.sleep_rails, fsm.poll(250));
    fsm.reportRailsAsleep();

    // Still sleeping at t=5000 ms (5000 ms left).
    try std.testing.expectEqual(@as(u32, 5_000), fsm.poll(5_000).wait);

    // Within wakeup_lead_ms at t=9600 ms (400 ms left): pre-wake rails!
    try std.testing.expectEqual(Action.wake_rails, fsm.poll(9_600));
    fsm.reportRailsAwake();
    try std.testing.expectEqual(@as(u32, 400), fsm.poll(9_600).wait);

    // Capture frame 1 at exact cadence t=10000 ms.
    const f1 = fsm.poll(10_000);
    try std.testing.expectEqual(@as(u32, 1), f1.capture.frame_index);
    try fsm.reportCaptureSuccess(10_100);

    // Simulate host stall across 2 full intervals (next due was 20_000, now is 42_000).
    const f2 = fsm.poll(42_000);
    try std.testing.expectEqual(@as(u32, 2), f2.capture.frame_index);
    try std.testing.expectEqual(@as(u32, 2), fsm.telemetry().dropped_intervals);
    try fsm.reportCaptureSuccess(42_100);
    try std.testing.expectEqual(Action.completed, fsm.poll(42_200));
}

test "burst_timelapse handles u32 ms wraparound, pause/resume, abort, and fault latch" {
    var fsm = try CaptureSessionFsm.init(.{
        .mode = .burst,
        .target_frames = 5,
        .min_inter_frame_ms = 100,
        .max_warmup_frames = 0,
        .max_consecutive_errors = 2,
    });

    const near_wrap: u32 = 0xFFFF_FFC0;
    try fsm.start(near_wrap, true);
    _ = fsm.poll(near_wrap);
    try fsm.reportCaptureSuccess(near_wrap);

    // Due at near_wrap + 100 = 0x24 (wrapped). At 0xFFFF_FFE0, 68 ms remain.
    try std.testing.expectEqual(@as(u32, 68), fsm.poll(0xFFFF_FFE0).wait);

    // Pause and resume across wraparound.
    try fsm.pause(0xFFFF_FFE0);
    try std.testing.expectEqual(State.paused, fsm.state);
    try fsm.@"resume"(0x0000_0100);
    try std.testing.expectEqual(@as(u32, 68), fsm.poll(0x0000_0100).wait);

    // Two consecutive capture errors latch `.faulted`.
    _ = fsm.poll(0x0000_0144);
    try fsm.reportCaptureError(0x0000_0150);
    try std.testing.expectEqual(State.waiting_interval, fsm.state);
    _ = fsm.poll(0x0000_0200);
    try fsm.reportCaptureError(0x0000_0210);
    try std.testing.expectEqual(State.faulted, fsm.state);
    try std.testing.expectEqual(AbortReason.sensor_fault, fsm.poll(0x0000_0300).stopped);

    // Reset + explicit storage-full abort.
    fsm.reset();
    try fsm.start(500, true);
    fsm.abort(.storage_full);
    try std.testing.expectEqual(AbortReason.storage_full, fsm.poll(510).stopped);
}

test "burst_timelapse rejects invalid configurations" {
    try std.testing.expectError(error.InvalidConfig, CaptureSessionFsm.init(.{ .mode = .burst, .target_frames = 0 }));
    try std.testing.expectError(error.InvalidConfig, CaptureSessionFsm.init(.{
        .mode = .timelapse,
        .interval_ms = 500,
        .sleep_between_frames = true,
        .wakeup_lead_ms = 500,
    }));
    try std.testing.expectError(error.InvalidConfig, CaptureSessionFsm.init(.{
        .bracket_ev_q4 = .{ 20, 0, 0, 0, 0 },
        .bracket_len = 1,
    }));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap E-Ink partial-refresh and sleep/wake transition planner
//! coordinated with `WaveformScheduler` (`waveform_sched.zig`) and `ED060KHE`.
//!
//! Supported bounded transitions:
//! - `page_turn_du_strip`: horizontal/vertical `DU` strip wipe across viewport
//! - `gc16_anti_ghost_clear`: 1- or 2-stage full `GC16` anti-ghost flash clear
//! - `dim_to_screensaver`: smooth frontlight dim ramp -> `GC16` sleep frame -> HV power-down
//! - `wake_reveal`: `DU`/`GC16` screen reveal -> smooth frontlight ramp-up

const std = @import("std");
const ed060khe = @import("ed060khe.zig");
const waveform_sched = @import("waveform_sched.zig");

/// Direction for strip-based page-turn or wake-reveal transitions.
pub const Direction = enum(u8) {
    left_to_right,
    right_to_left,
    top_to_bottom,
    bottom_to_top,
};

/// Active transition sequence kind.
pub const TransitionKind = enum(u8) {
    idle,
    page_turn_du_strip,
    gc16_anti_ghost_clear,
    dim_to_screensaver,
    wake_reveal,
};

/// Bounded latency and temperature envelope for a transition.
pub const Budget = struct {
    /// Hard maximum number of steps emitted by this transition (`1..16`).
    max_steps: u8 = 8,
    /// Hard maximum cumulative refresh time budget in milliseconds.
    max_total_ms: u32 = 1_200,
    /// Current panel temperature in degrees C (used for E-Ink LUT timing hints).
    temp_c: i8 = 25,
};

/// Configuration for a `DU` partial-strip page turn.
pub const PageTurnConfig = struct {
    viewport: ed060khe.Rect = ed060khe.Rect.full(),
    direction: Direction = .right_to_left,
    strip_count: u8 = 4,
    step_delay_ms: u16 = 30,
    budget: Budget = .{ .max_steps = 6, .max_total_ms = 900 },
};

/// Configuration for a `GC16` anti-ghost flash clear.
pub const AntiGhostConfig = struct {
    region: ed060khe.Rect = ed060khe.Rect.full(),
    /// When true, emits an inverted flash frame before the final clean `GC16` pass.
    two_stage_invert_flash: bool = true,
    inter_stage_delay_ms: u16 = 40,
    budget: Budget = .{ .max_steps = 2, .max_total_ms = 1_800 },
};

/// Configuration for smooth dim-to-screensaver sleep entry.
pub const DimToScreensaverConfig = struct {
    viewport: ed060khe.Rect = ed060khe.Rect.full(),
    /// Initial frontlight level in permille (`0..1000`).
    start_brightness_permille: u16 = 600,
    /// Number of frontlight dim ramp ticks before screensaver commit (`1..8`).
    dim_steps: u8 = 4,
    /// Delay per frontlight ramp tick (ms).
    dim_tick_ms: u16 = 25,
    budget: Budget = .{ .max_steps = 10, .max_total_ms = 1_600 },
};

/// Configuration for wake reveal and frontlight ramp-up.
pub const WakeRevealConfig = struct {
    viewport: ed060khe.Rect = ed060khe.Rect.full(),
    /// Target frontlight brightness in permille (`0..1000`).
    target_brightness_permille: u16 = 600,
    /// Number of frontlight ramp-up ticks after display reveal (`1..8`).
    ramp_steps: u8 = 4,
    /// Delay per frontlight ramp tick (ms).
    ramp_tick_ms: u16 = 25,
    /// True for a single crisp `GC16` reveal; false for a fast 2-strip `DU` reveal.
    crisp_gc16_reveal: bool = true,
    budget: Budget = .{ .max_steps = 10, .max_total_ms = 1_600 },
};

/// Concrete per-step action emitted by `TransitionPlanner`.
pub const StepAction = struct {
    kind: TransitionKind,
    step_index: u8,
    total_steps: u8,
    refresh_rect: ?ed060khe.Rect = null,
    refresh_mode: ?ed060khe.RefreshMode = null,
    invert_frame: bool = false,
    frontlight_permille: ?u16 = null,
    delay_ms: u16 = 0,
    estimated_refresh_ms: u16 = 0,
    power_down_hv: bool = false,
    is_final: bool = false,
};

/// Combined result of advancing the planner and coordinating with `WaveformScheduler`.
pub const ScheduledStep = struct {
    action: StepAction,
    scheduled: ?waveform_sched.ScheduledRefresh = null,
};

/// Errors returned by `TransitionPlanner`.
pub const Error = error{
    InvalidRect,
    InvalidConfig,
} || waveform_sched.Error || ed060khe.LutError;

/// Zero-heap stateful E-Ink transition planner with strict frame/ms budgets.
pub const TransitionPlanner = struct {
    kind: TransitionKind = .idle,
    viewport: ed060khe.Rect = ed060khe.Rect.full(),
    direction: Direction = .right_to_left,
    step_index: u8 = 0,
    total_steps: u8 = 0,
    strip_count: u8 = 0,
    dim_steps: u8 = 0,
    ramp_steps: u8 = 0,
    start_brightness: u16 = 0,
    target_brightness: u16 = 0,
    step_delay_ms: u16 = 0,
    two_stage_flash: bool = false,
    crisp_wake: bool = true,
    budget: Budget = .{},
    spent_ms: u32 = 0,
    last_step_ms: u64 = 0,
    has_started: bool = false,

    pub fn isActive(self: *const TransitionPlanner) bool {
        return self.kind != .idle;
    }

    /// Start a bounded `DU` strip page-turn transition.
    pub fn startPageTurn(self: *TransitionPlanner, cfg: PageTurnConfig) Error!void {
        if (!cfg.viewport.isValid()) return error.InvalidRect;
        if (cfg.strip_count == 0 or cfg.strip_count > 16 or cfg.budget.max_steps == 0) {
            return error.InvalidConfig;
        }
        _ = try ed060khe.temperatureBand(cfg.budget.temp_c);

        const clamped_strips = @min(cfg.strip_count, cfg.budget.max_steps);
        self.* = .{
            .kind = .page_turn_du_strip,
            .viewport = cfg.viewport.alignToSourceBus(),
            .direction = cfg.direction,
            .total_steps = clamped_strips,
            .strip_count = clamped_strips,
            .step_delay_ms = cfg.step_delay_ms,
            .budget = cfg.budget,
        };
    }

    /// Start a 1- or 2-stage `GC16` anti-ghosting flash clear.
    pub fn startAntiGhostClear(self: *TransitionPlanner, cfg: AntiGhostConfig) Error!void {
        if (!cfg.region.isValid()) return error.InvalidRect;
        if (cfg.budget.max_steps == 0) return error.InvalidConfig;
        _ = try ed060khe.temperatureBand(cfg.budget.temp_c);

        const stages: u8 = if (cfg.two_stage_invert_flash and cfg.budget.max_steps >= 2) 2 else 1;
        self.* = .{
            .kind = .gc16_anti_ghost_clear,
            .viewport = cfg.region.alignToSourceBus(),
            .total_steps = stages,
            .two_stage_flash = (stages == 2),
            .step_delay_ms = cfg.inter_stage_delay_ms,
            .budget = cfg.budget,
        };
    }

    /// Start a dim-to-screensaver sleep sequence (dim ramp -> `GC16` sleep frame -> HV power-down).
    pub fn startDimToScreensaver(self: *TransitionPlanner, cfg: DimToScreensaverConfig) Error!void {
        if (!cfg.viewport.isValid()) return error.InvalidRect;
        if (cfg.dim_steps == 0 or cfg.dim_steps > 8 or cfg.start_brightness_permille > 1000) {
            return error.InvalidConfig;
        }
        if (cfg.budget.max_steps < 2) return error.InvalidConfig;
        _ = try ed060khe.temperatureBand(cfg.budget.temp_c);

        const max_dim = @min(cfg.dim_steps, cfg.budget.max_steps - 1);
        const eff_dim: u8 = if (cfg.start_brightness_permille == 0) 0 else max_dim;
        self.* = .{
            .kind = .dim_to_screensaver,
            .viewport = cfg.viewport.alignToSourceBus(),
            .dim_steps = eff_dim,
            .total_steps = eff_dim + 2, // dim ticks + GC16 screensaver + HV power-down
            .start_brightness = cfg.start_brightness_permille,
            .step_delay_ms = cfg.dim_tick_ms,
            .budget = cfg.budget,
        };
    }

    /// Start a wake reveal transition (display reveal -> smooth frontlight ramp-up).
    pub fn startWakeReveal(self: *TransitionPlanner, cfg: WakeRevealConfig) Error!void {
        if (!cfg.viewport.isValid()) return error.InvalidRect;
        if (cfg.ramp_steps == 0 or cfg.ramp_steps > 8 or cfg.target_brightness_permille > 1000) {
            return error.InvalidConfig;
        }
        if (cfg.budget.max_steps < 2) return error.InvalidConfig;
        _ = try ed060khe.temperatureBand(cfg.budget.temp_c);

        const reveal_steps: u8 = if (cfg.crisp_gc16_reveal) 1 else 2;
        const avail_ramp = if (cfg.budget.max_steps > reveal_steps) cfg.budget.max_steps - reveal_steps else 0;
        const eff_ramp: u8 = if (cfg.target_brightness_permille == 0) 0 else @min(cfg.ramp_steps, avail_ramp);
        self.* = .{
            .kind = .wake_reveal,
            .viewport = cfg.viewport.alignToSourceBus(),
            .direction = .top_to_bottom,
            .strip_count = reveal_steps,
            .ramp_steps = eff_ramp,
            .total_steps = reveal_steps + eff_ramp,
            .target_brightness = cfg.target_brightness_permille,
            .step_delay_ms = cfg.ramp_tick_ms,
            .crisp_wake = cfg.crisp_gc16_reveal,
            .budget = cfg.budget,
        };
    }

    /// Cancel an active transition and return a safe completion/settle action (or `null` if idle).
    pub fn cancel(self: *TransitionPlanner) ?StepAction {
        if (self.kind == .idle) return null;
        const prev_kind = self.kind;
        const vp = self.viewport;
        const target_fl: ?u16 = switch (prev_kind) {
            .dim_to_screensaver => 0,
            .wake_reveal => self.target_brightness,
            else => null,
        };
        const action = StepAction{
            .kind = prev_kind,
            .step_index = self.step_index,
            .total_steps = self.step_index + 1,
            .refresh_rect = vp,
            .refresh_mode = .du,
            .frontlight_permille = target_fl,
            .power_down_hv = (prev_kind == .dim_to_screensaver),
            .is_final = true,
        };
        self.kind = .idle;
        return action;
    }

    /// Advance the active transition by one step at timestamp `now_ms`.
    /// Returns `null` when idle or when waiting for the current inter-step delay.
    pub fn nextStep(self: *TransitionPlanner, now_ms: u64) Error!?StepAction {
        if (self.kind == .idle) return null;
        if (self.has_started and now_ms < self.last_step_ms + self.step_delay_ms) {
            return null;
        }

        const band = try ed060khe.temperatureBand(self.budget.temp_c);
        const du_ms = waveform_sched.WaveformScheduler.timingHintFor(.du, band).estimated_duration_ms;
        const gc16_ms = waveform_sched.WaveformScheduler.timingHintFor(.gc16, band).estimated_duration_ms;

        const action: StepAction = switch (self.kind) {
            .idle => return null,
            .page_turn_du_strip => self.buildPageTurnStep(du_ms),
            .gc16_anti_ghost_clear => self.buildAntiGhostStep(gc16_ms),
            .dim_to_screensaver => self.buildDimStep(gc16_ms),
            .wake_reveal => self.buildWakeStep(du_ms, gc16_ms),
        };

        self.has_started = true;
        self.last_step_ms = now_ms;
        self.spent_ms +|= action.estimated_refresh_ms;
        self.step_index += 1;
        if (action.is_final) {
            self.kind = .idle;
        }
        return action;
    }

    /// Advance the planner and immediately coordinate any refresh step through `WaveformScheduler`.
    pub fn nextAndSchedule(
        self: *TransitionPlanner,
        sched: *waveform_sched.WaveformScheduler,
        now_ms: u64,
    ) Error!?ScheduledStep {
        const act = (try self.nextStep(now_ms)) orelse return null;
        var scheduled: ?waveform_sched.ScheduledRefresh = null;

        if (act.refresh_rect) |rect| {
            const mode = act.refresh_mode orelse .du;
            try sched.markDirty(rect, .{
                .preferred_mode = mode,
                .has_dark_to_light = (act.kind == .page_turn_du_strip or act.invert_frame),
                .is_panning = false,
                .timestamp_ms = now_ms,
            });
            if (try sched.planNext(self.budget.temp_c, now_ms)) |plan| {
                sched.commitRefresh(plan);
                scheduled = plan;
            }
        }

        return .{
            .action = act,
            .scheduled = scheduled,
        };
    }

    fn buildPageTurnStep(self: *const TransitionPlanner, du_ms: u16) StepAction {
        const idx = self.step_index;
        const remaining_strips = self.strip_count - idx;
        // Collapse remaining strips into one final bounding rect if budget cannot afford another step.
        const budget_exhausted = (remaining_strips > 1) and
            (self.spent_ms +| (@as(u32, du_ms) * 2) > self.budget.max_total_ms);

        const rect = if (budget_exhausted)
            unionRemainingStrips(self.viewport, self.direction, idx, self.strip_count)
        else
            computeStripRect(self.viewport, self.direction, idx, self.strip_count);

        const is_final = budget_exhausted or (idx + 1 >= self.strip_count);
        return .{
            .kind = .page_turn_du_strip,
            .step_index = idx,
            .total_steps = if (budget_exhausted) idx + 1 else self.strip_count,
            .refresh_rect = rect,
            .refresh_mode = .du,
            .delay_ms = if (is_final) 0 else self.step_delay_ms,
            .estimated_refresh_ms = du_ms,
            .is_final = is_final,
        };
    }

    fn buildAntiGhostStep(self: *const TransitionPlanner, gc16_ms: u16) StepAction {
        const idx = self.step_index;
        const is_invert_stage = self.two_stage_flash and idx == 0;
        const is_final = !is_invert_stage;
        return .{
            .kind = .gc16_anti_ghost_clear,
            .step_index = idx,
            .total_steps = self.total_steps,
            .refresh_rect = self.viewport,
            .refresh_mode = .gc16,
            .invert_frame = is_invert_stage,
            .delay_ms = if (is_final) 0 else self.step_delay_ms,
            .estimated_refresh_ms = gc16_ms,
            .is_final = is_final,
        };
    }

    fn buildDimStep(self: *const TransitionPlanner, gc16_ms: u16) StepAction {
        const idx = self.step_index;
        if (idx < self.dim_steps) {
            const rem: u32 = self.dim_steps - 1 - idx;
            const fl: u16 = @intCast((@as(u32, self.start_brightness) * rem) / self.dim_steps);
            return .{
                .kind = .dim_to_screensaver,
                .step_index = idx,
                .total_steps = self.total_steps,
                .frontlight_permille = fl,
                .delay_ms = self.step_delay_ms,
                .estimated_refresh_ms = self.step_delay_ms,
                .is_final = false,
            };
        }
        if (idx == self.dim_steps) {
            return .{
                .kind = .dim_to_screensaver,
                .step_index = idx,
                .total_steps = self.total_steps,
                .refresh_rect = self.viewport,
                .refresh_mode = .gc16,
                .frontlight_permille = 0,
                .delay_ms = 0,
                .estimated_refresh_ms = gc16_ms,
                .is_final = false,
            };
        }
        return .{
            .kind = .dim_to_screensaver,
            .step_index = idx,
            .total_steps = self.total_steps,
            .frontlight_permille = 0,
            .power_down_hv = true,
            .is_final = true,
        };
    }

    fn buildWakeStep(self: *const TransitionPlanner, du_ms: u16, gc16_ms: u16) StepAction {
        const idx = self.step_index;
        if (idx < self.strip_count) {
            const mode: ed060khe.RefreshMode = if (self.crisp_wake) .gc16 else .du;
            const rect = if (self.crisp_wake)
                self.viewport
            else
                computeStripRect(self.viewport, self.direction, idx, self.strip_count);
            const is_final = (idx + 1 >= self.total_steps);
            return .{
                .kind = .wake_reveal,
                .step_index = idx,
                .total_steps = self.total_steps,
                .refresh_rect = rect,
                .refresh_mode = mode,
                .frontlight_permille = 0,
                .delay_ms = if (is_final) 0 else self.step_delay_ms,
                .estimated_refresh_ms = if (self.crisp_wake) gc16_ms else du_ms,
                .is_final = is_final,
            };
        }
        const ramp_idx = idx - self.strip_count;
        const fl: u16 = if (ramp_idx + 1 >= self.ramp_steps)
            self.target_brightness
        else
            @intCast((@as(u32, self.target_brightness) * (ramp_idx + 1)) / self.ramp_steps);
        const is_final = (idx + 1 >= self.total_steps);
        return .{
            .kind = .wake_reveal,
            .step_index = idx,
            .total_steps = self.total_steps,
            .frontlight_permille = fl,
            .delay_ms = if (is_final) 0 else self.step_delay_ms,
            .estimated_refresh_ms = self.step_delay_ms,
            .is_final = is_final,
        };
    }
};

/// Compute the `ed060khe` source-bus-aligned rectangle for strip `idx` of `count`.
pub fn computeStripRect(vp: ed060khe.Rect, dir: Direction, idx: u8, count: u8) ed060khe.Rect {
    const n: u32 = @max(@as(u32, 1), count);
    const i: u32 = @min(@as(u32, idx), n - 1);

    const raw: ed060khe.Rect = switch (dir) {
        .left_to_right => blk: {
            const x0: u16 = @intCast(@min(@as(u32, vp.x) + (@as(u32, vp.width) * i) / n, std.math.maxInt(u16)));
            const x1: u16 = @intCast(@min(@as(u32, vp.x) + (@as(u32, vp.width) * (i + 1)) / n, std.math.maxInt(u16)));
            break :blk .{ .x = x0, .y = vp.y, .width = @max(@as(u16, 1), x1 -| x0), .height = vp.height };
        },
        .right_to_left => blk: {
            const rev = n - 1 - i;
            const x0: u16 = @intCast(@min(@as(u32, vp.x) + (@as(u32, vp.width) * rev) / n, std.math.maxInt(u16)));
            const x1: u16 = @intCast(@min(@as(u32, vp.x) + (@as(u32, vp.width) * (rev + 1)) / n, std.math.maxInt(u16)));
            break :blk .{ .x = x0, .y = vp.y, .width = @max(@as(u16, 1), x1 -| x0), .height = vp.height };
        },
        .top_to_bottom => blk: {
            const y0: u16 = @intCast(@min(@as(u32, vp.y) + (@as(u32, vp.height) * i) / n, std.math.maxInt(u16)));
            const y1: u16 = @intCast(@min(@as(u32, vp.y) + (@as(u32, vp.height) * (i + 1)) / n, std.math.maxInt(u16)));
            break :blk .{ .x = vp.x, .y = y0, .width = vp.width, .height = @max(@as(u16, 1), y1 -| y0) };
        },
        .bottom_to_top => blk: {
            const rev = n - 1 - i;
            const y0: u16 = @intCast(@min(@as(u32, vp.y) + (@as(u32, vp.height) * rev) / n, std.math.maxInt(u16)));
            const y1: u16 = @intCast(@min(@as(u32, vp.y) + (@as(u32, vp.height) * (rev + 1)) / n, std.math.maxInt(u16)));
            break :blk .{ .x = vp.x, .y = y0, .width = vp.width, .height = @max(@as(u16, 1), y1 -| y0) };
        },
    };
    return raw.alignToSourceBus();
}

fn unionRemainingStrips(vp: ed060khe.Rect, dir: Direction, start_idx: u8, count: u8) ed060khe.Rect {
    var acc = computeStripRect(vp, dir, start_idx, count);
    var i: u16 = @as(u16, start_idx) + 1;
    while (i < count) : (i += 1) {
        const s = computeStripRect(vp, dir, @intCast(i), count);
        const x0 = @min(acc.x, s.x);
        const y0 = @min(acc.y, s.y);
        const x1 = @max(@as(u32, acc.x) + acc.width, @as(u32, s.x) + s.width);
        const y1 = @max(@as(u32, acc.y) + acc.height, @as(u32, s.y) + s.height);
        acc = .{
            .x = x0,
            .y = y0,
            .width = @intCast(x1 - x0),
            .height = @intCast(y1 - y0),
        };
    }
    return acc.alignToSourceBus();
}

test "transitions page_turn_du_strip covers full viewport and collapses safely under tight budget" {
    var planner = TransitionPlanner{};
    var sched = waveform_sched.WaveformScheduler{};

    // Normal 4-strip right-to-left page turn.
    try planner.startPageTurn(.{
        .viewport = ed060khe.Rect.full(),
        .direction = .right_to_left,
        .strip_count = 4,
        .step_delay_ms = 20,
        .budget = .{ .max_steps = 4, .max_total_ms = 2_000, .temp_c = 25 },
    });

    var t: u64 = 100;
    var steps: u8 = 0;
    var min_x: u16 = ed060khe.width_px;
    var max_x: u32 = 0;
    while (planner.isActive()) {
        // Respect delay gating: calling before delay returns null.
        if (steps > 0) {
            try std.testing.expect((try planner.nextStep(t - 5)) == null);
        }
        const res = (try planner.nextAndSchedule(&sched, t)).?;
        const rect = res.action.refresh_rect.?;
        try std.testing.expect(rect.isValid());
        try std.testing.expectEqual(@as(u16, 0), rect.x % 4);
        if (rect.x < min_x) min_x = rect.x;
        if (@as(u32, rect.x) + rect.width > max_x) max_x = @as(u32, rect.x) + rect.width;
        try std.testing.expect(res.scheduled != null);
        steps += 1;
        t += 20;
    }
    try std.testing.expectEqual(@as(u8, 4), steps);
    try std.testing.expectEqual(@as(u16, 0), min_x);
    try std.testing.expectEqual(@as(u32, ed060khe.width_px), max_x);

    // Tight ms budget (< 2 * DU refresh duration) collapses remaining strips into one final rect.
    try planner.startPageTurn(.{
        .viewport = ed060khe.Rect.full(),
        .direction = .left_to_right,
        .strip_count = 4,
        .step_delay_ms = 10,
        .budget = .{ .max_steps = 4, .max_total_ms = 200, .temp_c = 25 },
    });
    const collapsed = (try planner.nextStep(500)).?;
    try std.testing.expect(collapsed.is_final);
    try std.testing.expectEqual(@as(u16, 0), collapsed.refresh_rect.?.x);
    try std.testing.expectEqual(ed060khe.width_px, collapsed.refresh_rect.?.width);
    try std.testing.expect(!planner.isActive());
}

test "transitions anti_ghost clear resets scheduler ghosting, and sleep/wake ramp frontlight cleanly" {
    var planner = TransitionPlanner{};
    var sched = waveform_sched.WaveformScheduler{};

    // Accumulate ghosting first via a partial DU update (stays DU without full-screen promotion).
    try sched.markDirty(.{ .x = 0, .y = 0, .width = 256, .height = 256 }, .{
        .preferred_mode = .du,
        .has_dark_to_light = true,
        .timestamp_ms = 10,
    });
    if (try sched.planNext(25, 10)) |p| sched.commitRefresh(p);
    try std.testing.expect(sched.global_ghosting_score > 0);

    // 1. Two-stage GC16 anti-ghost flash clear resets global ghosting cleanly to 0.
    try planner.startAntiGhostClear(.{
        .region = ed060khe.Rect.full(),
        .two_stage_invert_flash = true,
        .inter_stage_delay_ms = 30,
    });
    const s0 = (try planner.nextAndSchedule(&sched, 100)).?;
    try std.testing.expect(s0.action.invert_frame and !s0.action.is_final);
    try std.testing.expectEqual(ed060khe.RefreshMode.gc16, s0.action.refresh_mode.?);
    const s1 = (try planner.nextAndSchedule(&sched, 130)).?;
    try std.testing.expect(!s1.action.invert_frame and s1.action.is_final);
    try std.testing.expectEqual(@as(u32, 0), sched.global_ghosting_score);

    // 2. Dim-to-screensaver ramps frontlight monotonically to 0 -> GC16 -> HV power-down.
    try planner.startDimToScreensaver(.{
        .start_brightness_permille = 800,
        .dim_steps = 4,
        .dim_tick_ms = 20,
    });
    var prev_fl: u16 = 801;
    var saw_gc16 = false;
    var saw_hv_off = false;
    var now: u64 = 200;
    var crc_hasher = std.hash.Crc32.init();
    while (planner.isActive()) : (now += 20) {
        const res = (try planner.nextAndSchedule(&sched, now)).?;
        const a = res.action;
        if (a.frontlight_permille) |fl| {
            try std.testing.expect(fl <= prev_fl);
            prev_fl = fl;
        }
        if (a.refresh_mode == .gc16) saw_gc16 = true;
        if (a.power_down_hv) saw_hv_off = true;
        crc_hasher.update(&.{ @backingInt(a.kind), a.step_index, @intFromBool(a.power_down_hv), @intFromBool(a.is_final) });
    }
    try std.testing.expectEqual(@as(u16, 0), prev_fl);
    try std.testing.expect(saw_gc16 and saw_hv_off);

    // 3. Wake reveal emits reveal refresh then ramps frontlight monotonically to target.
    try planner.startWakeReveal(.{
        .target_brightness_permille = 750,
        .ramp_steps = 3,
        .ramp_tick_ms = 20,
        .crisp_gc16_reveal = false,
    });
    var last_fl: u16 = 0;
    var reveal_steps: u8 = 0;
    while (planner.isActive()) : (now += 20) {
        const res = (try planner.nextAndSchedule(&sched, now)).?;
        const a = res.action;
        if (a.refresh_rect != null) reveal_steps += 1;
        if (a.frontlight_permille) |fl| {
            try std.testing.expect(fl >= last_fl);
            last_fl = fl;
        }
        crc_hasher.update(&.{ @backingInt(a.kind), a.step_index, @intFromBool(a.refresh_rect != null), @intFromBool(a.is_final) });
    }
    try std.testing.expectEqual(@as(u8, 2), reveal_steps);
    try std.testing.expectEqual(@as(u16, 750), last_fl);
    try std.testing.expectEqual(@as(u32, 0x0B712D4E), crc_hasher.final());

    // 4. Cancel mid-transition emits a clean final settle action and idles planner.
    try planner.startPageTurn(.{ .strip_count = 4 });
    _ = try planner.nextStep(now);
    const canceled = planner.cancel().?;
    try std.testing.expect(canceled.is_final);
    try std.testing.expect(!planner.isActive());
}

test "transitions validates vertical strips and rejects out-of-range configs" {
    var planner = TransitionPlanner{};
    const vp = ed060khe.Rect{ .x = 0, .y = 0, .width = 400, .height = 600 };

    // Top-to-bottom and bottom-to-top cover full viewport height cleanly.
    const dirs = [_]Direction{ .top_to_bottom, .bottom_to_top };
    for (dirs) |dir| {
        try planner.startPageTurn(.{
            .viewport = vp,
            .direction = dir,
            .strip_count = 3,
            .step_delay_ms = 10,
            .budget = .{ .max_steps = 3, .max_total_ms = 2_000, .temp_c = 20 },
        });
        var min_y: u16 = 600;
        var max_y: u32 = 0;
        var t: u64 = 1000;
        while (planner.isActive()) : (t += 10) {
            const a = (try planner.nextStep(t)).?;
            const r = a.refresh_rect.?;
            if (r.y < min_y) min_y = r.y;
            if (@as(u32, r.y) + r.height > max_y) max_y = @as(u32, r.y) + r.height;
        }
        try std.testing.expectEqual(@as(u16, 0), min_y);
        try std.testing.expectEqual(@as(u32, 600), max_y);
    }

    // Invalid configs fail closed.
    try std.testing.expectError(error.InvalidConfig, planner.startPageTurn(.{ .strip_count = 0 }));
    try std.testing.expectError(error.InvalidConfig, planner.startDimToScreensaver(.{ .start_brightness_permille = 1001 }));
    try std.testing.expectError(error.InvalidConfig, planner.startWakeReveal(.{ .ramp_steps = 0 }));
    try std.testing.expectError(error.TemperatureOutOfRange, planner.startAntiGhostClear(.{
        .budget = .{ .temp_c = 90 },
    }));
}

test "computeStripRect and unionRemainingStrips handle count=0 and start_idx=255 without overflow" {
    const vp = ed060khe.Rect{ .x = 0, .y = 0, .width = 128, .height = 64 };
    const r0 = computeStripRect(vp, .left_to_right, 0, 0);
    try std.testing.expect(r0.width >= 1 and r0.height == 64);
    const u = unionRemainingStrips(vp, .bottom_to_top, 255, 255);
    try std.testing.expect(u.width >= 1 and u.height >= 1);
}

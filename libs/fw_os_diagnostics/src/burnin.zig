//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic zero-heap hardware soak / burn-in runner:
//! Repeatedly executes non-destructive bringup stages plus optional SDRAM /
//! EPD / audio stress hooks while enforcing live thermal ceiling, battery
//! brownout cutoff, HV-off safety invariant, and transient fault budgets.

const std = @import("std");
const suite = @import("suite.zig");
const telemetry_export = @import("telemetry_export.zig");

pub const StopReason = enum(u8) {
    running = 0,
    completed = 1,
    aborted_thermal = 2,
    aborted_low_battery = 3,
    aborted_safety = 4,
    aborted_fault_limit = 5,
    aborted_stress_failure = 6,

    pub fn name(self: StopReason) []const u8 {
        return switch (self) {
            .running => "running",
            .completed => "completed",
            .aborted_thermal => "aborted_thermal",
            .aborted_low_battery => "aborted_low_battery",
            .aborted_safety => "aborted_safety",
            .aborted_fault_limit => "aborted_fault_limit",
            .aborted_stress_failure => "aborted_stress_failure",
        };
    }
};

pub const EnvSample = struct {
    board_temp_mc: i32 = 30_000,
    batt_mv: u16 = 3_900,
    hv_desk_off: bool = true,
};

pub const StressHookFn = *const fn (ctx: *anyopaque, cycle_idx: u32) bool;
pub const EnvSampleFn = *const fn (ctx: *anyopaque, cycle_idx: u32) EnvSample;

pub const StressHooks = struct {
    ctx: *anyopaque,
    sample_env: ?EnvSampleFn = null,
    sdram_pass: ?StressHookFn = null,
    epd_refresh: ?StressHookFn = null,
    audio_idle_check: ?StressHookFn = null,
};

pub const BurnInConfig = struct {
    target_cycles: u32 = 10,
    cycle_interval_ms: u32 = 100,
    /// Abort soak immediately if board temp exceeds ceiling (default 68.0 C).
    max_temp_mc: i32 = 68_000,
    /// Abort soak immediately if battery drops below brownout floor (default 3.35 V).
    min_batt_mv: u16 = 3_350,
    /// Maximum allowed non-safety stage failures before aborting soak.
    max_allowed_transient_faults: u32 = 0,
    /// Suite configuration used for each soak cycle.
    suite_cfg: suite.SuiteConfig = .{},
};

pub const BurnInReport = struct {
    stop_reason: StopReason = .running,
    cycles_completed: u32 = 0,
    cycles_passed: u32 = 0,
    transient_faults: u32 = 0,
    stress_failures: u32 = 0,
    peak_temp_mc: i32 = std.math.minInt(i32),
    min_batt_mv: u16 = std.math.maxInt(u16),
    safety_invariant_ok: bool = true,
    total_duration_ms: u32 = 0,
    stage_fail_counts: [suite.stage_count]u16 = @splat(0),

    pub fn passed(self: *const BurnInReport) bool {
        return self.stop_reason == .completed and
            self.safety_invariant_ok and
            self.stress_failures == 0 and
            self.cycles_completed > 0 and
            self.cycles_passed == self.cycles_completed;
    }

    pub fn toCertSummary(self: *const BurnInReport) telemetry_export.BurninCertSummary {
        return .{
            .cycles_completed = self.cycles_completed,
            .fault_count = self.transient_faults +| self.stress_failures,
            .peak_temp_mc = if (self.peak_temp_mc == std.math.minInt(i32)) 25_000 else self.peak_temp_mc,
            .min_batt_mv = if (self.min_batt_mv == std.math.maxInt(u16)) 0 else self.min_batt_mv,
            .passed = self.passed(),
        };
    }

    pub fn formatSummary(self: *const BurnInReport, out: []u8) telemetry_export.ExportError![]const u8 {
        const peak_c: i32 = if (self.peak_temp_mc == std.math.minInt(i32)) 0 else @divTrunc(self.peak_temp_mc, 1_000);
        const min_mv: u16 = if (self.min_batt_mv == std.math.maxInt(u16)) 0 else self.min_batt_mv;
        return std.fmt.bufPrint(
            out,
            "BURNIN {s} reason={s} cyc={d}/{d} faults={d} stress_err={d} peak={d}C min_vbat={d}mV hv_ok={d} dt={d}ms",
            .{
                if (self.passed()) "PASS" else "FAIL",
                self.stop_reason.name(),
                self.cycles_passed,
                self.cycles_completed,
                self.transient_faults,
                self.stress_failures,
                peak_c,
                min_mv,
                @as(u8, if (self.safety_invariant_ok) 1 else 0),
                self.total_duration_ms,
            },
        ) catch return error.BufferTooSmall;
    }
};

pub const BurnInRunner = struct {
    cfg: BurnInConfig = .{},
    report: BurnInReport = .{},
    start_ms: ?u64 = null,

    pub fn init(cfg: BurnInConfig) BurnInRunner {
        return .{ .cfg = cfg };
    }

    pub fn isFinished(self: *const BurnInRunner) bool {
        return self.report.stop_reason != .running;
    }

    /// Runs one deterministic burn-in cycle. Returns `true` if more cycles remain.
    pub fn stepCycle(
        self: *BurnInRunner,
        probes: suite.ProbeTable,
        hooks: ?StressHooks,
        clk: ?suite.Clock,
    ) bool {
        if (self.isFinished()) return false;
        const now: u64 = if (clk) |c| c.nowMs() else 0;
        if (self.start_ms == null) self.start_ms = now;

        if (self.cfg.target_cycles == 0) {
            self.report.stop_reason = .completed;
            self.updateDuration(clk);
            return false;
        }

        const cycle_idx = self.report.cycles_completed;

        // 1. Sample environment & check safety/thermal/battery gates BEFORE stress.
        if (hooks) |h| {
            if (h.sample_env) |fn_env| {
                const env = fn_env(h.ctx, cycle_idx);
                if (env.board_temp_mc > self.report.peak_temp_mc) {
                    self.report.peak_temp_mc = env.board_temp_mc;
                }
                if (env.batt_mv < self.report.min_batt_mv) {
                    self.report.min_batt_mv = env.batt_mv;
                }
                if (!env.hv_desk_off) {
                    self.report.safety_invariant_ok = false;
                    self.report.stop_reason = .aborted_safety;
                    self.updateDuration(clk);
                    return false;
                }
                if (env.board_temp_mc > self.cfg.max_temp_mc) {
                    self.report.stop_reason = .aborted_thermal;
                    self.updateDuration(clk);
                    return false;
                }
                if (env.batt_mv < self.cfg.min_batt_mv) {
                    self.report.stop_reason = .aborted_low_battery;
                    self.updateDuration(clk);
                    return false;
                }
            }
        }

        // 2. Run diagnostic suite cycle.
        const runner = suite.SuiteRunner{ .cfg = self.cfg.suite_cfg };
        const srep = runner.run(probes, clk);

        // Track thermal/battery readings from suite stages as fallback telemetry.
        const therm_st = srep.stage(.thermal);
        if (therm_st.outcome == .pass or therm_st.outcome == .warn or therm_st.outcome == .fail) {
            if (therm_st.detail.measured_i32 > self.report.peak_temp_mc) {
                self.report.peak_temp_mc = therm_st.detail.measured_i32;
            }
        }
        const fg_st = srep.stage(.charger_fuel_gauge);
        if ((fg_st.outcome == .pass or fg_st.outcome == .warn) and fg_st.detail.measured_i32 > 0) {
            const mv: u16 = @intCast(@min(fg_st.detail.measured_i32, std.math.maxInt(u16)));
            if (mv < self.report.min_batt_mv) self.report.min_batt_mv = mv;
        }

        if (!srep.safety_invariant_ok) {
            self.report.safety_invariant_ok = false;
            self.report.cycles_completed += 1;
            self.report.stop_reason = .aborted_safety;
            self.updateDuration(clk);
            return false;
        }

        const cycle_ok = srep.allPassed();
        if (srep.failed_mask != 0) {
            for (0..suite.stage_count) |i| {
                const bit: u16 = @as(u16, 1) << @as(u4, @intCast(i));
                if ((srep.failed_mask & bit) != 0) {
                    self.report.stage_fail_counts[i] +|= 1;
                    self.report.transient_faults +|= 1;
                }
            }
            if (self.report.transient_faults > self.cfg.max_allowed_transient_faults) {
                self.report.cycles_completed += 1;
                self.report.stop_reason = .aborted_fault_limit;
                self.updateDuration(clk);
                return false;
            }
        }

        // 3. Run optional subsystem stress hooks (SDRAM, EPD refresh, audio idle).
        if (hooks) |h| {
            const hook_list = [_]?StressHookFn{ h.sdram_pass, h.epd_refresh, h.audio_idle_check };
            for (hook_list) |hook_opt| {
                if (hook_opt) |hook_fn| {
                    if (!hook_fn(h.ctx, cycle_idx)) {
                        self.report.stress_failures +|= 1;
                        self.report.cycles_completed += 1;
                        self.report.stop_reason = .aborted_stress_failure;
                        self.updateDuration(clk);
                        return false;
                    }
                }
            }
        }

        self.report.cycles_completed += 1;
        if (cycle_ok) self.report.cycles_passed += 1;

        if (self.report.cycles_completed >= self.cfg.target_cycles) {
            self.report.stop_reason = .completed;
            self.updateDuration(clk);
            return false;
        }

        if (self.cfg.cycle_interval_ms > 0) {
            if (clk) |c| c.delayMs(self.cfg.cycle_interval_ms);
        }
        self.updateDuration(clk);
        return true;
    }

    /// Executes all configured cycles until completion or safety abort.
    pub fn runToCompletion(
        self: *BurnInRunner,
        probes: suite.ProbeTable,
        hooks: ?StressHooks,
        clk: ?suite.Clock,
    ) BurnInReport {
        while (self.stepCycle(probes, hooks, clk)) {}
        return self.report;
    }

    fn updateDuration(self: *BurnInRunner, clk: ?suite.Clock) void {
        if (clk) |c| {
            if (self.start_ms) |s| {
                self.report.total_duration_ms = @intCast(@min(c.nowMs() -| s, std.math.maxInt(u32)));
            }
        }
    }
};

const BurnInTestCtx = struct {
    temp_step_mc: i32 = 1_000,
    base_temp_mc: i32 = 34_000,
    batt_step_mv: u16 = 10,
    base_batt_mv: u16 = 4_000,
    sdram_fail_cycle: ?u32 = null,
    hv_trip_cycle: ?u32 = null,
    sdram_calls: u32 = 0,
    epd_calls: u32 = 0,
};

fn okProbe(_: *anyopaque, d: *suite.StageDetail) suite.StageOutcome {
    d.setNote("ok");
    return .pass;
}

fn makeMinimalProbes(ctx: *BurnInTestCtx) suite.ProbeTable {
    var t = suite.ProbeTable{ .ctx = ctx };
    for (0..suite.stage_count) |i| {
        t.set(@fromBackingInt(@intCast(i)), okProbe);
    }
    return t;
}

fn makeTestHooks(ctx: *BurnInTestCtx) StressHooks {
    return .{
        .ctx = ctx,
        .sample_env = struct {
            fn cb(ptr: *anyopaque, cyc: u32) EnvSample {
                const c: *BurnInTestCtx = @ptrCast(@alignCast(ptr));
                return .{
                    .board_temp_mc = c.base_temp_mc + @as(i32, @intCast(cyc)) * c.temp_step_mc,
                    .batt_mv = c.base_batt_mv -| @as(u16, @intCast(cyc)) * c.batt_step_mv,
                    .hv_desk_off = c.hv_trip_cycle != cyc,
                };
            }
        }.cb,
        .sdram_pass = struct {
            fn cb(ptr: *anyopaque, cyc: u32) bool {
                const c: *BurnInTestCtx = @ptrCast(@alignCast(ptr));
                c.sdram_calls += 1;
                return c.sdram_fail_cycle != cyc;
            }
        }.cb,
        .epd_refresh = struct {
            fn cb(ptr: *anyopaque, _: u32) bool {
                const c: *BurnInTestCtx = @ptrCast(@alignCast(ptr));
                c.epd_calls += 1;
                return true;
            }
        }.cb,
    };
}

test "BurnInRunner completes nominal multi-cycle soak and records min/max telemetry" {
    var clk = suite.MockClock{};
    var ctx = BurnInTestCtx{ .base_temp_mc = 35_000, .temp_step_mc = 2_000, .base_batt_mv = 4_050, .batt_step_mv = 25 };
    var runner = BurnInRunner.init(.{
        .target_cycles = 5,
        .cycle_interval_ms = 50,
    });
    const rep = runner.runToCompletion(makeMinimalProbes(&ctx), makeTestHooks(&ctx), clk.clock());

    try std.testing.expect(rep.passed());
    try std.testing.expectEqual(StopReason.completed, rep.stop_reason);
    try std.testing.expectEqual(@as(u32, 5), rep.cycles_completed);
    try std.testing.expectEqual(@as(u32, 5), ctx.sdram_calls);
    try std.testing.expectEqual(@as(u32, 5), ctx.epd_calls);
    try std.testing.expectEqual(@as(i32, 43_000), rep.peak_temp_mc);
    try std.testing.expectEqual(@as(u16, 3_950), rep.min_batt_mv);
    try std.testing.expectEqual(@as(u32, 200), rep.total_duration_ms);

    var buf: [160]u8 = undefined;
    const line = try rep.formatSummary(&buf);
    try std.testing.expect(std.mem.startsWith(u8, line, "BURNIN PASS reason=completed cyc=5/5"));
}

test "BurnInRunner aborts cleanly on thermal ceiling, low battery, HV safety, and SDRAM failure" {
    var clk = suite.MockClock{};

    // 1. Thermal ceiling abort on cycle 2 (60C + 2*5C = 70C > 68C).
    var tctx = BurnInTestCtx{ .base_temp_mc = 60_000, .temp_step_mc = 5_000 };
    var trun = BurnInRunner.init(.{ .target_cycles = 10, .max_temp_mc = 68_000 });
    const trep = trun.runToCompletion(makeMinimalProbes(&tctx), makeTestHooks(&tctx), clk.clock());
    try std.testing.expect(!trep.passed());
    try std.testing.expectEqual(StopReason.aborted_thermal, trep.stop_reason);
    try std.testing.expectEqual(@as(u32, 2), trep.cycles_completed);

    // 2. Low-battery brownout cutoff.
    var bctx = BurnInTestCtx{ .base_batt_mv = 3_400, .batt_step_mv = 60 };
    var brun = BurnInRunner.init(.{ .target_cycles = 10, .min_batt_mv = 3_350 });
    const brep = brun.runToCompletion(makeMinimalProbes(&bctx), makeTestHooks(&bctx), clk.clock());
    try std.testing.expectEqual(StopReason.aborted_low_battery, brep.stop_reason);
    try std.testing.expectEqual(@as(u32, 1), brep.cycles_completed);

    // 3. HV safety violation during soak.
    var hctx = BurnInTestCtx{ .hv_trip_cycle = 1 };
    var hrun = BurnInRunner.init(.{ .target_cycles = 5 });
    const hrep = hrun.runToCompletion(makeMinimalProbes(&hctx), makeTestHooks(&hctx), clk.clock());
    try std.testing.expectEqual(StopReason.aborted_safety, hrep.stop_reason);
    try std.testing.expect(!hrep.safety_invariant_ok);

    // 4. SDRAM walking-ones stress failure.
    var sctx = BurnInTestCtx{ .sdram_fail_cycle = 2 };
    var srun = BurnInRunner.init(.{ .target_cycles = 5 });
    const srep = srun.runToCompletion(makeMinimalProbes(&sctx), makeTestHooks(&sctx), clk.clock());
    try std.testing.expectEqual(StopReason.aborted_stress_failure, srep.stop_reason);
    try std.testing.expectEqual(@as(u32, 1), srep.stress_failures);
}

test "BurnInRunner tracks per-stage failures and enforces transient fault budget" {
    const FlakyCtx = struct {
        calls: u32 = 0,
    };
    var fctx = FlakyCtx{};
    var probes = suite.ProbeTable{ .ctx = &fctx };
    for (0..suite.stage_count) |i| {
        probes.set(@fromBackingInt(@intCast(i)), okProbe);
    }
    probes.set(.comms, struct {
        fn p(ptr: *anyopaque, d: *suite.StageDetail) suite.StageOutcome {
            const c: *FlakyCtx = @ptrCast(@alignCast(ptr));
            c.calls += 1;
            if (c.calls == 2 or c.calls == 3) {
                d.fault_code = 0x10;
                d.setNote("comms retry miss");
                return .fail;
            }
            return .pass;
        }
    }.p);

    var clk = suite.MockClock{};
    var runner = BurnInRunner.init(.{
        .target_cycles = 5,
        .max_allowed_transient_faults = 1,
    });
    const rep = runner.runToCompletion(probes, null, clk.clock());
    try std.testing.expect(!rep.passed());
    try std.testing.expectEqual(StopReason.aborted_fault_limit, rep.stop_reason);
    try std.testing.expectEqual(@as(u32, 2), rep.transient_faults);
    try std.testing.expectEqual(@as(u16, 2), rep.stage_fail_counts[suite.StageId.comms.index()]);
}

test "BurnInReport toCertSummary saturates fault_count without u32 overflow" {
    const rep = BurnInReport{
        .stop_reason = .aborted_fault_limit,
        .cycles_completed = 2,
        .transient_faults = std.math.maxInt(u32),
        .stress_failures = 5,
    };
    const cert = rep.toCertSummary();
    try std.testing.expectEqual(std.math.maxInt(u32), cert.fault_count);
    try std.testing.expect(!cert.passed);
}

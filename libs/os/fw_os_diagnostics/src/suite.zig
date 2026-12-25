//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Ordered non-destructive hardware bringup and manufacturing test suite:
//! Executes up to 10 hardware validation stages in deterministic power-safe
//! order (`power_rails` -> `charger_fuel_gauge` -> `usb_pd` -> `thermal` ->
//! `audio_post` -> `epd_vcom` -> `sensors` -> `comms` -> `camera` -> `rtc`),
//! aborting downstream stages automatically on upstream power/thermal faults
//! or any violation of the non-destructive HV-off safety invariant.

const std = @import("std");

pub const stage_count: usize = 10;
pub const max_note_bytes: usize = 48;

pub const fault_none: u16 = 0;
pub const fault_aborted_upstream: u16 = 0xFF01;
pub const fault_hv_energized: u16 = 0xFF02;
pub const fault_probe_missing: u16 = 0xFF03;
pub const fault_out_of_range: u16 = 0xFF04;
pub const fault_sdram_vcc_low: u16 = 0xFF05;

pub const StageId = enum(u8) {
    power_rails = 0,
    charger_fuel_gauge = 1,
    usb_pd = 2,
    thermal = 3,
    audio_post = 4,
    epd_vcom = 5,
    sensors = 6,
    comms = 7,
    camera = 8,
    rtc = 9,

    pub fn index(self: StageId) usize {
        return @backingInt(self);
    }

    pub fn bit(self: StageId) u16 {
        return @as(u16, 1) << @as(u4, @intCast(@backingInt(self)));
    }

    pub fn name(self: StageId) []const u8 {
        return switch (self) {
            .power_rails => "power_rails",
            .charger_fuel_gauge => "charger_fg",
            .usb_pd => "usb_pd",
            .thermal => "thermal",
            .audio_post => "audio_post",
            .epd_vcom => "epd_vcom",
            .sensors => "sensors",
            .comms => "comms",
            .camera => "camera",
            .rtc => "rtc",
        };
    }

    pub fn displayLabel(self: StageId) []const u8 {
        return switch (self) {
            .power_rails => "Power Rails",
            .charger_fuel_gauge => "Charger / FG",
            .usb_pd => "USB-PD",
            .thermal => "Thermal",
            .audio_post => "Audio POST",
            .epd_vcom => "EPD VCOM",
            .sensors => "Sensors",
            .comms => "Wi-Fi / SDHI",
            .camera => "Camera",
            .rtc => "RTC 32kHz",
        };
    }
};

pub const all_stages_mask: u16 = (@as(u16, 1) << stage_count) - 1;

pub const StageOutcome = enum(u8) {
    not_run = 0,
    pass = 1,
    warn = 2,
    fail = 3,
    skipped = 4,

    pub fn tag(self: StageOutcome) []const u8 {
        return switch (self) {
            .not_run => "NRUN",
            .pass => "PASS",
            .warn => "WARN",
            .fail => "FAIL",
            .skipped => "SKIP",
        };
    }
};

/// Zero-heap monotonic millisecond clock vtable.
pub const Clock = struct {
    ptr: *anyopaque,
    nowMsFn: *const fn (ptr: *anyopaque) u64,
    delayMsFn: *const fn (ptr: *anyopaque, ms: u32) void,

    pub fn nowMs(self: Clock) u64 {
        return self.nowMsFn(self.ptr);
    }

    pub fn delayMs(self: Clock, ms: u32) void {
        self.delayMsFn(self.ptr, ms);
    }
};

/// Deterministic mock clock for host testing.
pub const MockClock = struct {
    ticks_ms: u64 = 0,

    pub fn clock(self: *MockClock) Clock {
        return .{
            .ptr = self,
            .nowMsFn = nowMsImpl,
            .delayMsFn = delayMsImpl,
        };
    }

    fn nowMsImpl(ptr: *anyopaque) u64 {
        const self: *MockClock = @ptrCast(@alignCast(ptr));
        return self.ticks_ms;
    }

    fn delayMsImpl(ptr: *anyopaque, ms: u32) void {
        const self: *MockClock = @ptrCast(@alignCast(ptr));
        self.ticks_ms += ms;
    }
};

pub const StageDetail = struct {
    measured_i32: i32 = 0,
    expected_min_i32: i32 = 0,
    expected_max_i32: i32 = 0,
    fault_code: u16 = fault_none,
    /// Must remain true for every non-destructive bringup probe.
    hv_remained_off: bool = true,
    note_buf: [max_note_bytes]u8 = @splat(0),
    note_len: u8 = 0,

    pub fn setNote(self: *StageDetail, text: []const u8) void {
        const n: usize = @min(text.len, max_note_bytes);
        @memcpy(self.note_buf[0..n], text[0..n]);
        self.note_len = @intCast(n);
    }

    pub fn note(self: *const StageDetail) []const u8 {
        return self.note_buf[0..self.note_len];
    }
};

pub const StageResult = struct {
    id: StageId = .power_rails,
    outcome: StageOutcome = .not_run,
    duration_ms: u32 = 0,
    detail: StageDetail = .{},
};

pub const ProbeFn = *const fn (ctx: *anyopaque, out_detail: *StageDetail) StageOutcome;

pub const ProbeTable = struct {
    ctx: *anyopaque,
    probes: [stage_count]?ProbeFn = @splat(null),

    pub fn set(self: *ProbeTable, id: StageId, probe: ProbeFn) void {
        self.probes[id.index()] = probe;
    }
};

pub const SuiteConfig = struct {
    /// Bitmask of stages to execute (default: all 10 stages).
    stage_mask: u16 = all_stages_mask,
    /// When true, failure in `power_rails` or `thermal` skips all downstream
    /// stages so downstream ICs are never energized on a bad rail/over-temp board.
    abort_on_power_or_thermal_fault: bool = true,
    /// Treat missing probe callbacks for enabled stages as `.skipped` when false,
    /// or `.fail` (`fault_probe_missing`) when true.
    fail_on_missing_probe: bool = true,
    /// Hardware board revision code (e.g. `0x0101` for Rev 1.1).
    board_rev: u16 = 0x0101,
    /// 64-bit deterministic device serial hash.
    serial_hash: u64 = 0,
    /// Optional inter-stage settle delay in milliseconds.
    inter_stage_delay_ms: u32 = 0,
};

pub const SuiteReport = struct {
    board_rev: u16 = 0x0101,
    serial_hash: u64 = 0,
    attempted_mask: u16 = 0,
    passed_mask: u16 = 0,
    warn_mask: u16 = 0,
    failed_mask: u16 = 0,
    skipped_mask: u16 = 0,
    total_duration_ms: u32 = 0,
    aborted_early: bool = false,
    safety_invariant_ok: bool = true,
    stages: [stage_count]StageResult = initEmptyStages(),

    fn initEmptyStages() [stage_count]StageResult {
        var out: [stage_count]StageResult = undefined;
        for (0..stage_count) |i| {
            out[i] = .{ .id = @fromBackingInt(@intCast(i)) };
        }
        return out;
    }

    pub fn allPassed(self: *const SuiteReport) bool {
        return self.safety_invariant_ok and
            !self.aborted_early and
            self.failed_mask == 0 and
            self.attempted_mask != 0 and
            (self.passed_mask | self.warn_mask) == self.attempted_mask;
    }

    pub fn hasCriticalFailure(self: *const SuiteReport) bool {
        return !self.safety_invariant_ok or self.failed_mask != 0;
    }

    pub fn passCount(self: *const SuiteReport) u8 {
        return @popCount(self.passed_mask);
    }

    pub fn warnCount(self: *const SuiteReport) u8 {
        return @popCount(self.warn_mask);
    }

    pub fn failCount(self: *const SuiteReport) u8 {
        return @popCount(self.failed_mask);
    }

    pub fn skipCount(self: *const SuiteReport) u8 {
        return @popCount(self.skipped_mask);
    }

    pub fn stage(self: *const SuiteReport, id: StageId) *const StageResult {
        return &self.stages[id.index()];
    }
};

pub const SuiteRunner = struct {
    cfg: SuiteConfig = .{},

    pub fn run(self: SuiteRunner, probes: ProbeTable, clk: ?Clock) SuiteReport {
        var report = SuiteReport{
            .board_rev = self.cfg.board_rev,
            .serial_hash = self.cfg.serial_hash,
        };
        const suite_start: u64 = if (clk) |c| c.nowMs() else 0;
        var aborted = false;

        for (0..stage_count) |i| {
            const id: StageId = @fromBackingInt(@intCast(i));
            const bit = id.bit();
            var res = &report.stages[i];
            res.id = id;

            if ((self.cfg.stage_mask & bit) == 0) {
                res.outcome = .skipped;
                report.skipped_mask |= bit;
                continue;
            }

            if (aborted) {
                res.outcome = .skipped;
                res.detail.fault_code = fault_aborted_upstream;
                res.detail.setNote("aborted by upstream fault");
                report.skipped_mask |= bit;
                continue;
            }

            const probe_fn = probes.probes[i] orelse {
                if (self.cfg.fail_on_missing_probe) {
                    report.attempted_mask |= bit;
                    res.outcome = .fail;
                    res.detail.fault_code = fault_probe_missing;
                    res.detail.setNote("missing stage probe");
                    report.failed_mask |= bit;
                } else {
                    res.outcome = .skipped;
                    res.detail.setNote("probe not installed");
                    report.skipped_mask |= bit;
                }
                continue;
            };

            report.attempted_mask |= bit;
            const st_start: u64 = if (clk) |c| c.nowMs() else 0;
            var detail = StageDetail{};
            var outcome = probe_fn(probes.ctx, &detail);

            // Enforce non-destructive HV-off safety invariant on every stage.
            if (!detail.hv_remained_off) {
                report.safety_invariant_ok = false;
                outcome = .fail;
                detail.fault_code = fault_hv_energized;
                detail.setNote("HV rail energized during POST");
                aborted = true;
                report.aborted_early = true;
            }

            const st_end: u64 = if (clk) |c| c.nowMs() else 0;
            res.duration_ms = @intCast(@min(st_end -| st_start, std.math.maxInt(u32)));
            res.outcome = outcome;
            res.detail = detail;

            switch (outcome) {
                .pass => report.passed_mask |= bit,
                .warn => report.warn_mask |= bit,
                .fail => {
                    report.failed_mask |= bit;
                    if (self.cfg.abort_on_power_or_thermal_fault and
                        (id == .power_rails or id == .thermal))
                    {
                        aborted = true;
                        report.aborted_early = true;
                    }
                },
                .skipped, .not_run => report.skipped_mask |= bit,
            }

            if (self.cfg.inter_stage_delay_ms > 0 and !aborted) {
                if (clk) |c| c.delayMs(self.cfg.inter_stage_delay_ms);
            }
        }

        const suite_end: u64 = if (clk) |c| c.nowMs() else 0;
        report.total_duration_ms = @intCast(@min(suite_end -| suite_start, std.math.maxInt(u32)));
        return report;
    }
};

/// Generic closed-interval range validator populating `StageDetail`.
pub fn checkRangeI32(
    measured: i32,
    min_ok: i32,
    max_ok: i32,
    ok_note: []const u8,
    fail_note: []const u8,
    out_detail: *StageDetail,
) StageOutcome {
    out_detail.measured_i32 = measured;
    out_detail.expected_min_i32 = min_ok;
    out_detail.expected_max_i32 = max_ok;
    if (measured >= min_ok and measured <= max_ok) {
        out_detail.fault_code = fault_none;
        out_detail.setNote(ok_note);
        return .pass;
    }
    out_detail.fault_code = fault_out_of_range;
    out_detail.setNote(fail_note);
    return .fail;
}

pub const PowerRailReading = struct {
    vcc_3v3_mv: u16,
    vcc_1v8_mv: u16,
    vcc_sdram_mv: u16,
    audio_aux_pg: bool,
    hv_desk_off: bool,
};

/// Validates RA8P1 core rails including the hardware rule `VCC_SDRAM >= 3000 mV`
/// and mandatory HV-off state during bringup.
pub fn validatePowerRails(r: PowerRailReading, out_detail: *StageDetail) StageOutcome {
    out_detail.hv_remained_off = r.hv_desk_off;
    out_detail.measured_i32 = @intCast(r.vcc_sdram_mv);
    out_detail.expected_min_i32 = 3_000;
    out_detail.expected_max_i32 = 3_465;

    if (!r.hv_desk_off) {
        out_detail.fault_code = fault_hv_energized;
        out_detail.setNote("AUDIO_DESK_EN high at bringup");
        return .fail;
    }
    if (r.vcc_sdram_mv < 3_000) {
        out_detail.fault_code = fault_sdram_vcc_low;
        out_detail.setNote("VCC_SDRAM < 3000mV");
        return .fail;
    }
    if (r.vcc_3v3_mv < 3_135 or r.vcc_3v3_mv > 3_465) {
        out_detail.measured_i32 = @intCast(r.vcc_3v3_mv);
        out_detail.expected_min_i32 = 3_135;
        out_detail.expected_max_i32 = 3_465;
        out_detail.fault_code = fault_out_of_range;
        out_detail.setNote("3V3 rail out of 5% tolerance");
        return .fail;
    }
    if (r.vcc_1v8_mv < 1_710 or r.vcc_1v8_mv > 1_890) {
        out_detail.measured_i32 = @intCast(r.vcc_1v8_mv);
        out_detail.expected_min_i32 = 1_710;
        out_detail.expected_max_i32 = 1_890;
        out_detail.fault_code = fault_out_of_range;
        out_detail.setNote("1V8 rail out of 5% tolerance");
        return .fail;
    }
    if (!r.audio_aux_pg) {
        out_detail.fault_code = fault_out_of_range;
        out_detail.setNote("AUDIO_AUX_PG deasserted");
        return .fail;
    }
    out_detail.setNote("rails 3V3/1V8/SDRAM/AUX OK");
    return .pass;
}

/// Validates multi-zone board temperature in milli-Celsius (`-10..70 C` pass,
/// `60..70 C` warn, outside fail).
pub fn validateThermalZone(max_temp_mc: i32, therm_alert_active: bool, out_detail: *StageDetail) StageOutcome {
    out_detail.measured_i32 = max_temp_mc;
    out_detail.expected_min_i32 = -10_000;
    out_detail.expected_max_i32 = 70_000;
    if (therm_alert_active or max_temp_mc < -10_000 or max_temp_mc > 70_000) {
        out_detail.fault_code = fault_out_of_range;
        out_detail.setNote(if (therm_alert_active) "thermal alert asserted" else "temp out of range");
        return .fail;
    }
    if (max_temp_mc > 60_000) {
        out_detail.setNote("warm board (>60C)");
        return .warn;
    }
    out_detail.setNote("thermal nominal");
    return .pass;
}

/// Validates E-Ink EPD VCOM calibration millivolts (`-3500..-500 mV`).
pub fn validateEpdVcom(vcom_mv: i32, rails_good: bool, out_detail: *StageDetail) StageOutcome {
    if (!rails_good) {
        out_detail.measured_i32 = vcom_mv;
        out_detail.fault_code = fault_out_of_range;
        out_detail.setNote("EPD PMIC rails not ready");
        return .fail;
    }
    return checkRangeI32(vcom_mv, -3_500, -500, "VCOM calibrated", "VCOM out of range", out_detail);
}

/// Validates 3-axis accelerometer resting gravity magnitude squared (`700..1300 mg`).
pub fn validateAccelNormMg(x_mg: i32, y_mg: i32, z_mg: i32, out_detail: *StageDetail) StageOutcome {
    const sq: i64 = @as(i64, x_mg) * x_mg + @as(i64, y_mg) * y_mg + @as(i64, z_mg) * z_mg;
    const norm: i32 = @intCast(std.math.sqrt(@as(u64, @intCast(if (sq < 0) 0 else sq))));
    return checkRangeI32(norm, 700, 1_300, "1g accel vector OK", "accel norm out of 1g band", out_detail);
}

const TestBoardCtx = struct {
    clk: *MockClock,
    order: [stage_count]u8 = @splat(0xFF),
    order_len: usize = 0,
    power_fail: bool = false,
    thermal_fail: bool = false,
    hv_violation_stage: ?StageId = null,
    epd_vcom_mv: i32 = -1_850,
};

fn recordCall(ctx: *TestBoardCtx, id: StageId) void {
    if (ctx.order_len < stage_count) {
        ctx.order[ctx.order_len] = @backingInt(id);
        ctx.order_len += 1;
    }
    ctx.clk.ticks_ms += 5;
}

fn makeFullProbes(ctx: *TestBoardCtx) ProbeTable {
    var t = ProbeTable{ .ctx = ctx };
    t.set(.power_rails, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .power_rails);
            return validatePowerRails(.{
                .vcc_3v3_mv = 3_305,
                .vcc_1v8_mv = 1_802,
                .vcc_sdram_mv = if (c.power_fail) 2_850 else 3_300,
                .audio_aux_pg = true,
                .hv_desk_off = c.hv_violation_stage != .power_rails,
            }, d);
        }
    }.p);
    t.set(.charger_fuel_gauge, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .charger_fuel_gauge);
            return checkRangeI32(3_920, 3_000, 4_450, "BQ25895+FG OK", "VBAT OOR", d);
        }
    }.p);
    t.set(.usb_pd, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .usb_pd);
            return checkRangeI32(5_000, 4_750, 20_500, "PD 5V contract", "PD fault", d);
        }
    }.p);
    t.set(.thermal, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .thermal);
            return validateThermalZone(if (c.thermal_fail) 78_000 else 31_500, c.thermal_fail, d);
        }
    }.p);
    t.set(.audio_post, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .audio_post);
            d.measured_i32 = 0x3F;
            d.hv_remained_off = c.hv_violation_stage != .audio_post;
            d.setNote("ES9039/ADC/BT/XU316 OK");
            return .pass;
        }
    }.p);
    t.set(.epd_vcom, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .epd_vcom);
            return validateEpdVcom(c.epd_vcom_mv, true, d);
        }
    }.p);
    t.set(.sensors, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .sensors);
            return validateAccelNormMg(12, -18, 998, d);
        }
    }.p);
    t.set(.comms, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .comms);
            d.measured_i32 = -52;
            d.setNote("ESP32-C6 + SDHI OK");
            return .pass;
        }
    }.p);
    t.set(.camera, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .camera);
            d.measured_i32 = 0x0708;
            d.setNote("IMX708/DW9807 standby");
            return .pass;
        }
    }.p);
    t.set(.rtc, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *TestBoardCtx = @ptrCast(@alignCast(ptr));
            recordCall(c, .rtc);
            return checkRangeI32(32_768, 32_760, 32_776, "ABS07-LR ticking", "RTC stopped", d);
        }
    }.p);
    return t;
}

test "SuiteRunner executes all 10 hardware bringup stages in deterministic order" {
    var clk = MockClock{};
    var ctx = TestBoardCtx{ .clk = &clk };
    const runner = SuiteRunner{
        .cfg = .{ .board_rev = 0x0101, .serial_hash = 0xCAFE_BABE_0000_0001, .inter_stage_delay_ms = 2 },
    };
    const report = runner.run(makeFullProbes(&ctx), clk.clock());

    try std.testing.expect(report.allPassed());
    try std.testing.expect(report.safety_invariant_ok);
    try std.testing.expect(!report.aborted_early);
    try std.testing.expectEqual(all_stages_mask, report.attempted_mask);
    try std.testing.expectEqual(all_stages_mask, report.passed_mask);
    try std.testing.expectEqual(@as(u8, 10), report.passCount());
    try std.testing.expectEqual(@as(usize, 10), ctx.order_len);
    for (0..stage_count) |i| {
        try std.testing.expectEqual(@as(u8, @intCast(i)), ctx.order[i]);
        try std.testing.expectEqual(@as(u32, 5), report.stages[i].duration_ms);
    }
    try std.testing.expectEqual(@as(u32, 70), report.total_duration_ms);
}

test "SuiteRunner aborts downstream stages immediately on power rail failure" {
    var clk = MockClock{};
    var ctx = TestBoardCtx{ .clk = &clk, .power_fail = true };
    const report = (SuiteRunner{}).run(makeFullProbes(&ctx), clk.clock());

    try std.testing.expect(!report.allPassed());
    try std.testing.expect(report.aborted_early);
    try std.testing.expectEqual(@as(usize, 1), ctx.order_len);
    try std.testing.expectEqual(StageOutcome.fail, report.stage(.power_rails).outcome);
    try std.testing.expectEqual(fault_sdram_vcc_low, report.stage(.power_rails).detail.fault_code);
    try std.testing.expectEqual(@as(u8, 9), report.skipCount());
    try std.testing.expectEqual(fault_aborted_upstream, report.stage(.audio_post).detail.fault_code);
}

test "SuiteRunner enforces non-destructive HV-off safety invariant across all stages" {
    var clk = MockClock{};
    var ctx = TestBoardCtx{ .clk = &clk, .hv_violation_stage = .audio_post };
    const report = (SuiteRunner{}).run(makeFullProbes(&ctx), clk.clock());

    try std.testing.expect(!report.allPassed());
    try std.testing.expect(!report.safety_invariant_ok);
    try std.testing.expect(report.aborted_early);
    try std.testing.expectEqual(StageOutcome.fail, report.stage(.audio_post).outcome);
    try std.testing.expectEqual(fault_hv_energized, report.stage(.audio_post).detail.fault_code);
    try std.testing.expectEqual(StageOutcome.skipped, report.stage(.epd_vcom).outcome);
    try std.testing.expectEqual(@as(usize, 5), ctx.order_len);
}

test "SuiteRunner handles selective stage mask and missing probe policy" {
    var clk = MockClock{};
    var ctx = TestBoardCtx{ .clk = &clk };
    var probes = ProbeTable{ .ctx = &ctx };
    probes.set(.rtc, makeFullProbes(&ctx).probes[StageId.rtc.index()].?);

    const mask = StageId.rtc.bit() | StageId.camera.bit();
    const strict = (SuiteRunner{ .cfg = .{ .stage_mask = mask, .fail_on_missing_probe = true } }).run(probes, clk.clock());
    try std.testing.expect(!strict.allPassed());
    try std.testing.expectEqual(fault_probe_missing, strict.stage(.camera).detail.fault_code);
    try std.testing.expectEqual(StageOutcome.pass, strict.stage(.rtc).outcome);

    const lenient = (SuiteRunner{ .cfg = .{ .stage_mask = mask, .fail_on_missing_probe = false } }).run(probes, clk.clock());
    try std.testing.expect(lenient.allPassed());
    try std.testing.expectEqual(StageOutcome.skipped, lenient.stage(.camera).outcome);
}

test "SuiteRunner aborts downstream on thermal alert and validators reject OOR VCOM/accel/rails" {
    var clk = MockClock{};
    var ctx = TestBoardCtx{ .clk = &clk, .thermal_fail = true };
    const report = (SuiteRunner{}).run(makeFullProbes(&ctx), clk.clock());
    try std.testing.expect(!report.allPassed());
    try std.testing.expect(report.aborted_early);
    try std.testing.expectEqual(@as(usize, 4), ctx.order_len);
    try std.testing.expectEqual(StageOutcome.fail, report.stage(.thermal).outcome);
    try std.testing.expectEqual(StageOutcome.skipped, report.stage(.audio_post).outcome);

    var d = StageDetail{};
    try std.testing.expectEqual(StageOutcome.warn, validateThermalZone(64_000, false, &d));
    try std.testing.expectEqual(StageOutcome.fail, validateEpdVcom(-1_850, false, &d));
    try std.testing.expectEqual(StageOutcome.fail, validateEpdVcom(-4_200, true, &d));
    try std.testing.expectEqual(StageOutcome.fail, validateAccelNormMg(0, 0, 200, &d));
    try std.testing.expectEqual(StageOutcome.fail, validatePowerRails(.{
        .vcc_3v3_mv = 3_600,
        .vcc_1v8_mv = 1_800,
        .vcc_sdram_mv = 3_300,
        .audio_aux_pg = true,
        .hv_desk_off = true,
    }, &d));
    try std.testing.expectEqual(StageOutcome.fail, validatePowerRails(.{
        .vcc_3v3_mv = 3_300,
        .vcc_1v8_mv = 1_600,
        .vcc_sdram_mv = 3_300,
        .audio_aux_pg = true,
        .hv_desk_off = true,
    }, &d));
}

test "SuiteRunner marks missing probes as skipped or failed per fail_on_missing_probe" {
    var dummy: u8 = 0;
    const empty_probes = ProbeTable{ .ctx = &dummy };
    const s_skip = SuiteRunner{ .cfg = .{ .fail_on_missing_probe = false } };
    const rep_skip = s_skip.run(empty_probes, null);
    try std.testing.expectEqual(@as(u8, stage_count), rep_skip.skipCount());
    try std.testing.expectEqual(@as(u8, 0), rep_skip.failCount());

    const s_fail = SuiteRunner{ .cfg = .{ .fail_on_missing_probe = true } };
    const rep_fail = s_fail.run(empty_probes, null);
    try std.testing.expectEqual(@as(u8, stage_count), rep_fail.failCount());
}

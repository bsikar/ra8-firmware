//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! E-Ink display diagnostics, VCOM calibration sweep, ghosting score telemetry,
//! and CRC-32 persistent refresh wear counters for `ED060KHE` + `TPS651851`.
//!
//! Freestanding Zig, zero-heap, zero runtime float/`libm`, freestanding Cortex-M85.

const std = @import("std");
const mock_bus = @import("mock_bus.zig");
const tps651851 = @import("tps651851.zig");
const ed060khe = @import("ed060khe.zig");
const waveform_sched = @import("waveform_sched.zig");
const lut = @import("lut.zig");

/// Maximum measurement points captured by a single `runVcomSweep` pass.
pub const max_sweep_steps: usize = 64;

/// Binary wear-counter record size in bytes (`'EWRC'` v1 + IEEE CRC-32).
pub const wear_blob_size: usize = 64;
/// Magic header `'EWRC'`.
pub const wear_magic = [4]u8{ 0x45, 0x57, 0x52, 0x43 };
/// Wear-counter serialization schema version.
pub const wear_schema_version: u8 = 1;

/// Optical/photodiode flicker score measurement hook for VCOM calibration.
/// Lower score indicates lower flicker / better VCOM balance.
pub const VcomMeasureHook = struct {
    ptr: ?*const anyopaque = null,
    measureFn: *const fn (ctx: ?*const anyopaque, vcom_mv: u16) u16,

    pub fn measure(self: VcomMeasureHook, vcom_mv: u16) u16 {
        return self.measureFn(self.ptr, vcom_mv);
    }
};

/// Single VCOM sweep data point.
pub const SweepSample = struct {
    vcom_mv: u16 = 0,
    flicker_score: u16 = 0,
};

/// Parameters controlling a hardware-safe `TPS651851` VCOM calibration sweep.
pub const SweepConfig = struct {
    /// Start magnitude in mV (inclusive, representing `-start_mv`).
    start_mv: u16 = 1200,
    /// End magnitude in mV (inclusive, representing `-end_mv`).
    end_mv: u16 = 2400,
    /// Step size in mV (must be >= 10 mV and a multiple of `tps651851.vcom_step_mv`).
    step_mv: u16 = 50,
    /// Settle delay after updating VCOM DAC before sampling flicker score.
    settle_ms: u32 = 10,
    /// Program the optimal minimum-flicker VCOM back onto the PMIC upon completion.
    apply_best_vcom: bool = true,
};

/// Result of a completed VCOM calibration sweep.
pub const SweepResult = struct {
    sample_count: usize = 0,
    samples: [max_sweep_steps]SweepSample = @splat(.{}),
    best_vcom_mv: u16 = 0,
    best_flicker_score: u16 = 0xFFFF,
    applied_vcom_mv: ?u16 = null,

    pub fn slice(self: *const SweepResult) []const SweepSample {
        return self.samples[0..self.sample_count];
    }
};

/// Errors returned by diagnostics and wear-counter persistence.
pub const Error = error{
    InvalidSweepRange,
    TooManySweepSteps,
    PmicFaultDuringSweep,
    ShortBuffer,
    BadMagic,
    UnsupportedSchema,
    CrcMismatch,
} || tps651851.Error;

/// Execute a bounded, hardware-safe VCOM calibration sweep on `pmic`.
/// Enforces `pmic.config.vcom_limits`, checks `PG`/faults at every step,
/// and safely restores/applies optimal VCOM.
pub fn runVcomSweep(
    pmic: *tps651851.Driver,
    cfg: SweepConfig,
    hook: VcomMeasureHook,
) Error!SweepResult {
    if (cfg.step_mv < tps651851.vcom_step_mv or (cfg.step_mv % tps651851.vcom_step_mv) != 0) {
        return error.InvalidSweepRange;
    }
    if (cfg.start_mv > cfg.end_mv) return error.InvalidSweepRange;
    if (!pmic.config.vcom_limits.contains(cfg.start_mv) or !pmic.config.vcom_limits.contains(cfg.end_mv)) {
        return error.InvalidSweepRange;
    }

    const span: u32 = @as(u32, cfg.end_mv) - @as(u32, cfg.start_mv);
    const total_steps: u32 = (span / cfg.step_mv) + 1;
    if (total_steps > max_sweep_steps) return error.TooManySweepSteps;

    const was_active = (pmic.state == .active);
    var res = SweepResult{};

    errdefer if (!was_active) pmic.emergencyShutdown();

    // Seed initial VCOM before powering up if PMIC was asleep.
    _ = try pmic.setVcomMv(cfg.start_mv);
    if (!was_active) {
        try pmic.powerUp();
    }

    var current_mv: u32 = cfg.start_mv;
    while (current_mv <= cfg.end_mv and res.sample_count < max_sweep_steps) : (current_mv += cfg.step_mv) {
        const mv: u16 = @intCast(current_mv);
        const applied = try pmic.setVcomMv(mv);
        if (cfg.settle_ms > 0) pmic.clock.delayMs(cfg.settle_ms);

        const faults = try pmic.checkFaults();
        if (faults.hasFatalFault() or !faults.pg.allHvGood()) {
            pmic.emergencyShutdown();
            return error.PmicFaultDuringSweep;
        }

        const score = hook.measure(applied);
        res.samples[res.sample_count] = .{ .vcom_mv = applied, .flicker_score = score };
        res.sample_count += 1;

        if (score < res.best_flicker_score) {
            res.best_flicker_score = score;
            res.best_vcom_mv = applied;
        }
    }

    if (cfg.apply_best_vcom and res.sample_count > 0) {
        res.applied_vcom_mv = try pmic.setVcomMv(res.best_vcom_mv);
    }

    if (!was_active) {
        try pmic.powerDown();
    }
    return res;
}

/// High-level panel ghosting health classification.
pub const HealthGrade = enum(u8) {
    clean = 0,
    mild_ghosting = 1,
    refresh_recommended = 2,
    gc16_required = 3,
};

/// Live anti-ghosting telemetry snapshot computed from `WaveformScheduler`.
pub const GhostingTelemetry = struct {
    global_score: u32 = 0,
    max_tile_energy: u16 = 0,
    /// Mean energy across all 391 tiles scaled by 10 (e.g. `15` = `1.5`, zero float).
    mean_tile_energy_x10: u16 = 0,
    hottest_tile_col: u8 = 0,
    hottest_tile_row: u8 = 0,
    dirty_tiles: u16 = 0,
    panned_tiles: u16 = 0,
    tiles_needing_gc16: u16 = 0,
    max_dark_to_light: u8 = 0,
    health: HealthGrade = .clean,

    /// Sample a live ghosting telemetry snapshot from `sched` without mutating state.
    pub fn sample(sched: *const waveform_sched.WaveformScheduler) GhostingTelemetry {
        var out = GhostingTelemetry{
            .global_score = sched.global_ghosting_score,
        };
        var sum_energy: u64 = 0;

        for (0..waveform_sched.tile_rows) |ty| {
            for (0..waveform_sched.tile_cols) |tx| {
                const tile = sched.tiles[ty * waveform_sched.tile_cols + tx];
                sum_energy += tile.ghosting_energy;
                if (tile.dirty) out.dirty_tiles += 1;
                if (tile.panned) out.panned_tiles += 1;
                if (tile.dark_to_light_count > out.max_dark_to_light) {
                    out.max_dark_to_light = tile.dark_to_light_count;
                }
                if (tile.ghosting_energy > out.max_tile_energy) {
                    out.max_tile_energy = tile.ghosting_energy;
                    out.hottest_tile_col = @intCast(tx);
                    out.hottest_tile_row = @intCast(ty);
                }
                if (tile.ghosting_energy >= sched.config.tile_ghosting_gc16_threshold or
                    tile.dark_to_light_count >= sched.config.tile_dark_to_light_gc16_threshold)
                {
                    out.tiles_needing_gc16 += 1;
                }
            }
        }

        const mean_x10: u64 = (sum_energy * 10) / waveform_sched.total_tiles;
        out.mean_tile_energy_x10 = @intCast(@min(mean_x10, 65535));

        if (out.global_score >= sched.config.global_ghosting_gc16_threshold or out.tiles_needing_gc16 > 0) {
            out.health = .gc16_required;
        } else if (out.max_tile_energy * 2 >= sched.config.tile_ghosting_gc16_threshold or
            out.global_score * 2 >= sched.config.global_ghosting_gc16_threshold)
        {
            out.health = .refresh_recommended;
        } else if (out.global_score > 0 or out.max_tile_energy > 0) {
            out.health = .mild_ghosting;
        } else {
            out.health = .clean;
        }
        return out;
    }
};

/// Persistent lifetime EPD panel & HV PMIC refresh wear counters.
pub const WearCounters = struct {
    init_refreshes: u32 = 0,
    gc16_refreshes: u32 = 0,
    glr16_refreshes: u32 = 0,
    du_refreshes: u32 = 0,
    a2_refreshes: u32 = 0,
    hv_power_cycles: u32 = 0,
    hv_on_seconds: u32 = 0,
    pmic_fault_events: u32 = 0,
    min_temp_seen_c: i8 = 127,
    max_temp_seen_c: i8 = -128,
    last_vcom_mv: u16 = 0,

    /// Record a completed panel refresh and update thermal min/max envelopes.
    pub fn recordRefresh(self: *WearCounters, mode: ed060khe.RefreshMode, temp_c: i8) void {
        switch (mode) {
            .init => self.init_refreshes +|= 1,
            .gc16 => self.gc16_refreshes +|= 1,
            .glr16 => self.glr16_refreshes +|= 1,
            .du => self.du_refreshes +|= 1,
            .a2 => self.a2_refreshes +|= 1,
        }
        if (temp_c < self.min_temp_seen_c) self.min_temp_seen_c = temp_c;
        if (temp_c > self.max_temp_seen_c) self.max_temp_seen_c = temp_c;
    }

    /// Record a completed HV power-up/down cycle and accumulate active HV seconds.
    pub fn recordHvCycle(self: *WearCounters, active_ms: u32) void {
        self.hv_power_cycles +|= 1;
        const secs: u32 = (active_ms + 500) / 1000;
        self.hv_on_seconds +|= @max(@as(u32, if (active_ms > 0) 1 else 0), secs);
    }

    /// Record a PMIC/panel fault event.
    pub fn recordFault(self: *WearCounters) void {
        self.pmic_fault_events +|= 1;
    }

    /// Record last programmed VCOM magnitude in mV.
    pub fn recordVcom(self: *WearCounters, vcom_mv: u16) void {
        self.last_vcom_mv = vcom_mv;
    }

    /// Total refreshes across all waveform modes.
    pub fn totalRefreshes(self: *const WearCounters) u64 {
        return @as(u64, self.init_refreshes) +
            @as(u64, self.gc16_refreshes) +
            @as(u64, self.glr16_refreshes) +
            @as(u64, self.du_refreshes) +
            @as(u64, self.a2_refreshes);
    }

    /// Fraction of refreshes performed in fast/partial modes (`GLR16`/`DU`/`A2`) in permille (`0..1000`).
    pub fn fastModeRatioPermille(self: *const WearCounters) u16 {
        const total = self.totalRefreshes();
        if (total == 0) return 0;
        const fast: u64 = @as(u64, self.glr16_refreshes) + @as(u64, self.du_refreshes) + @as(u64, self.a2_refreshes);
        return @intCast((fast * 1000) / total);
    }

    /// Estimated panel wear in permille (`0..1000`) relative to a rated lifetime refresh count.
    pub fn wearPermille(self: *const WearCounters, rated_refreshes: u32) u16 {
        if (rated_refreshes == 0) return 1000;
        const total = self.totalRefreshes();
        const scaled = (total * 1000) / @as(u64, rated_refreshes);
        return @intCast(@min(scaled, 1000));
    }

    /// Serialize wear counters into a 64-byte CRC-32 protected record (`'EWRC'` v1).
    pub fn serialize(self: *const WearCounters, dst: *[wear_blob_size]u8) void {
        @memset(dst, 0);
        @memcpy(dst[0..4], &wear_magic);
        dst[4] = wear_schema_version;
        dst[5] = 0;
        std.mem.writeInt(u16, dst[6..8], self.last_vcom_mv, .little);
        std.mem.writeInt(u32, dst[8..12], self.init_refreshes, .little);
        std.mem.writeInt(u32, dst[12..16], self.gc16_refreshes, .little);
        std.mem.writeInt(u32, dst[16..20], self.glr16_refreshes, .little);
        std.mem.writeInt(u32, dst[20..24], self.du_refreshes, .little);
        std.mem.writeInt(u32, dst[24..28], self.a2_refreshes, .little);
        std.mem.writeInt(u32, dst[28..32], self.hv_power_cycles, .little);
        std.mem.writeInt(u32, dst[32..36], self.hv_on_seconds, .little);
        std.mem.writeInt(u32, dst[36..40], self.pmic_fault_events, .little);
        dst[40] = @bitCast(self.min_temp_seen_c);
        dst[41] = @bitCast(self.max_temp_seen_c);
        // Bytes [42..60] reserved zero; [60..64] IEEE CRC-32.
        const sum = lut.crc32(dst[0..60]);
        std.mem.writeInt(u32, dst[60..64], sum, .little);
    }

    /// Deserialize and verify a 64-byte CRC-32 protected wear-counter record.
    pub fn deserialize(src: []const u8) Error!WearCounters {
        if (src.len < wear_blob_size) return error.ShortBuffer;
        if (!std.mem.eql(u8, src[0..4], &wear_magic)) return error.BadMagic;
        if (src[4] != wear_schema_version) return error.UnsupportedSchema;

        const stored_crc = std.mem.readInt(u32, src[60..64], .little);
        if (stored_crc != lut.crc32(src[0..60])) return error.CrcMismatch;

        return .{
            .last_vcom_mv = std.mem.readInt(u16, src[6..8], .little),
            .init_refreshes = std.mem.readInt(u32, src[8..12], .little),
            .gc16_refreshes = std.mem.readInt(u32, src[12..16], .little),
            .glr16_refreshes = std.mem.readInt(u32, src[16..20], .little),
            .du_refreshes = std.mem.readInt(u32, src[20..24], .little),
            .a2_refreshes = std.mem.readInt(u32, src[24..28], .little),
            .hv_power_cycles = std.mem.readInt(u32, src[28..32], .little),
            .hv_on_seconds = std.mem.readInt(u32, src[32..36], .little),
            .pmic_fault_events = std.mem.readInt(u32, src[36..40], .little),
            .min_temp_seen_c = @bitCast(src[40]),
            .max_temp_seen_c = @bitCast(src[41]),
        };
    }
};

const SweepFixture = struct {
    clk: mock_bus.MockClock = .{},
    i2c: mock_bus.MockI2c = .{},
    wakeup: mock_bus.MockGpio = .{ .id = 1 },
    pwrup: mock_bus.MockGpio = .{ .id = 2 },
    vcom_ctrl: mock_bus.MockGpio = .{ .id = 3 },
    pwrgood: mock_bus.MockGpio = .{ .id = 4, .state = true },
    pmic: tps651851.Driver = undefined,

    fn init(self: *SweepFixture) !*mock_bus.I2cDevice {
        const dev = self.i2c.addDevice(tps651851.default_addr);
        dev.regs[@backingInt(tps651851.Reg.revid)] = 0x65;
        dev.read_clear_mask[@backingInt(tps651851.Reg.int1)] = 0xFF;
        dev.read_clear_mask[@backingInt(tps651851.Reg.int2)] = 0xFF;
        dev.on_write = struct {
            fn cb(d: *mock_bus.I2cDevice, reg: u8, val: u8) void {
                if (reg == @backingInt(tps651851.Reg.enable)) {
                    d.regs[@backingInt(tps651851.Reg.pg)] = if ((val & tps651851.enable_bits.active) != 0)
                        tps651851.PgStatus.hv_mask
                    else
                        0x00;
                }
            }
        }.cb;

        self.pmic = .{
            .i2c = self.i2c.interface(),
            .wakeup = self.wakeup.interface(),
            .pwrup = self.pwrup.interface(),
            .vcom_ctrl = self.vcom_ctrl.interface(),
            .pwrgood = self.pwrgood.interface(),
            .clock = self.clk.interface(),
            .config = .{ .vcom_limits = .{ .min_mv = 1000, .max_mv = 3000 } },
        };
        try self.pmic.init();
        return dev;
    }
};

test "diagnostics VCOM sweep finds minimum-flicker VCOM, enforces bounds, and aborts on fault" {
    var fx = SweepFixture{};
    const dev = try fx.init();

    // Synthetic optical response with true flicker minimum at -1850 mV.
    const hook = VcomMeasureHook{
        .measureFn = struct {
            fn measure(_: ?*const anyopaque, vcom_mv: u16) u16 {
                const target: i32 = 1850;
                const diff: i32 = @as(i32, vcom_mv) - target;
                return @intCast(@abs(diff));
            }
        }.measure,
    };

    // Out-of-limits range and invalid step rejected before powering HV.
    try std.testing.expectError(error.InvalidSweepRange, runVcomSweep(&fx.pmic, .{ .start_mv = 500, .end_mv = 2000, .step_mv = 50 }, hook));
    try std.testing.expectError(error.InvalidSweepRange, runVcomSweep(&fx.pmic, .{ .start_mv = 1500, .end_mv = 2000, .step_mv = 15 }, hook));
    try std.testing.expectEqual(tps651851.PowerState.sleep, fx.pmic.state);

    // Valid sweep [1500..2100] in 50 mV steps -> 13 samples, best = 1850 mV, returns to sleep.
    const res = try runVcomSweep(&fx.pmic, .{ .start_mv = 1500, .end_mv = 2100, .step_mv = 50, .settle_ms = 5 }, hook);
    try std.testing.expectEqual(@as(usize, 13), res.sample_count);
    try std.testing.expectEqual(@as(u16, 1850), res.best_vcom_mv);
    try std.testing.expectEqual(@as(u16, 0), res.best_flicker_score);
    try std.testing.expectEqual(@as(?u16, 1850), res.applied_vcom_mv);
    try std.testing.expectEqual(@as(?u16, 1850), fx.pmic.calibrated_vcom_mv);
    try std.testing.expectEqual(tps651851.PowerState.sleep, fx.pmic.state);

    // Inject PMIC VCOM fault mid-sweep -> immediate abort + emergency HV off.
    dev.on_write = struct {
        fn cb(d: *mock_bus.I2cDevice, reg: u8, val: u8) void {
            if (reg == @backingInt(tps651851.Reg.enable)) {
                d.regs[@backingInt(tps651851.Reg.pg)] = if ((val & tps651851.enable_bits.active) != 0)
                    tps651851.PgStatus.hv_mask
                else
                    0x00;
            } else if (reg == @backingInt(tps651851.Reg.vcom1) and val == 170) {
                d.regs[@backingInt(tps651851.Reg.int2)] = tps651851.FaultStatus.int2_vcomf;
            }
        }
    }.cb;
    try std.testing.expectError(error.PmicFaultDuringSweep, runVcomSweep(&fx.pmic, .{ .start_mv = 1600, .end_mv = 1800, .step_mv = 50 }, hook));
    try std.testing.expect(!fx.vcom_ctrl.state);
    try std.testing.expect(!fx.pwrup.state);
}

test "diagnostics ghosting telemetry tracks hottest tile and health grade progression" {
    var sched = waveform_sched.WaveformScheduler{
        .config = .{
            .tile_ghosting_gc16_threshold = 6,
            .tile_dark_to_light_gc16_threshold = 3,
            .global_ghosting_gc16_threshold = 100,
            .du_energy = 1,
            .dark_to_light_bonus = 2,
        },
    };

    const t0 = GhostingTelemetry.sample(&sched);
    try std.testing.expectEqual(HealthGrade.clean, t0.health);
    try std.testing.expectEqual(@as(u32, 0), t0.global_score);

    // 1 plain DU on tile (3, 4) -> mild_ghosting.
    try sched.markDirty(.{ .x = 3 * 64, .y = 4 * 64, .width = 64, .height = 64 }, .{ .preferred_mode = .du });
    const t1 = GhostingTelemetry.sample(&sched);
    try std.testing.expectEqual(HealthGrade.mild_ghosting, t1.health);
    try std.testing.expectEqual(@as(u8, 3), t1.hottest_tile_col);
    try std.testing.expectEqual(@as(u8, 4), t1.hottest_tile_row);

    // Dark-to-light DU on tile (3, 4) -> energy 1 + 3 = 4 (>= half of 6) -> refresh_recommended.
    try sched.markDirty(.{ .x = 3 * 64, .y = 4 * 64, .width = 64, .height = 64 }, .{ .preferred_mode = .du, .has_dark_to_light = true });
    const t2 = GhostingTelemetry.sample(&sched);
    try std.testing.expectEqual(HealthGrade.refresh_recommended, t2.health);
    try std.testing.expectEqual(@as(u16, 4), t2.max_tile_energy);

    // Another dark-to-light DU -> energy 7 >= 6 -> gc16_required.
    try sched.markDirty(.{ .x = 3 * 64, .y = 4 * 64, .width = 64, .height = 64 }, .{ .preferred_mode = .du, .has_dark_to_light = true });
    const t3 = GhostingTelemetry.sample(&sched);
    try std.testing.expectEqual(HealthGrade.gc16_required, t3.health);
    try std.testing.expectEqual(@as(u16, 1), t3.tiles_needing_gc16);
}

test "diagnostics wear counters record telemetry and survive CRC-32 binary round-trip" {
    var w = WearCounters{};
    w.recordRefresh(.init, 18);
    w.recordRefresh(.gc16, 22);
    w.recordRefresh(.glr16, 25);
    w.recordRefresh(.du, -2);
    w.recordRefresh(.du, 31);
    w.recordRefresh(.a2, 24);
    w.recordHvCycle(1400);
    w.recordHvCycle(250);
    w.recordFault();
    w.recordVcom(1850);

    try std.testing.expectEqual(@as(u64, 6), w.totalRefreshes());
    try std.testing.expectEqual(@as(u16, 666), w.fastModeRatioPermille()); // 4/6
    try std.testing.expectEqual(@as(i8, -2), w.min_temp_seen_c);
    try std.testing.expectEqual(@as(i8, 31), w.max_temp_seen_c);
    try std.testing.expectEqual(@as(u32, 2), w.hv_power_cycles);
    try std.testing.expectEqual(@as(u32, 2), w.hv_on_seconds);
    try std.testing.expectEqual(@as(u16, 600), w.wearPermille(10));

    var blob: [wear_blob_size]u8 = undefined;
    w.serialize(&blob);
    const decoded = try WearCounters.deserialize(&blob);
    try std.testing.expectEqual(w, decoded);

    // Reject truncated, bad magic, bad schema, and corrupted CRC records.
    try std.testing.expectError(error.ShortBuffer, WearCounters.deserialize(blob[0..32]));
    var bad = blob;
    bad[0] = 'Z';
    try std.testing.expectError(error.BadMagic, WearCounters.deserialize(&bad));
    bad = blob;
    bad[4] = 9;
    try std.testing.expectError(error.UnsupportedSchema, WearCounters.deserialize(&bad));
    bad = blob;
    bad[12] ^= 0x80;
    try std.testing.expectError(error.CrcMismatch, WearCounters.deserialize(&bad));
}

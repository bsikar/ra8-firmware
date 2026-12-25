//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Stuck-sensor & bus-fault detector and tiered recovery state machine for
//! `fw_drv_camera` (`IMX708` + `DW9807` + optional `FlashDriver`).
//!
//! Detects:
//! - Consecutive capture/DMA timeouts (CSI-2 / `VIN0` frame stall)
//! - Frozen identical frames via FNV-1a 64-bit frame digest streak
//! - Dead-bus frames (all-`0x00` or all-`0xFF` payload streaks)
//! - I2C NACK / bus errors and chip-ID brownout mismatches (`!= 0x0708`)
//!
//! Tiered escalating recovery ladder (bounded; never infinite-loops):
//! 1. Tier 1 (`soft_bounce`): stop stream -> settle -> verify chip ID -> start stream
//! 2. Tier 2 (`reconfigure`): soft reset -> verify chip ID -> reconfigure mode + AE + VCM -> start stream
//! 3. Tier 3 (`hard_power_cycle`): flash off -> VCM powerDown -> sensor powerOff -> discharge wait ->
//!    strict `PWUP` powerOn -> verify chip ID -> reconfigure mode + AE + VCM -> start stream
//! 4. Tier 4 (`quarantined`): safe reverse-order rail shutdown + permanent quarantine latch
//!    until explicit operator `clearQuarantine()`

const std = @import("std");
const bus_mod = @import("bus.zig");
const imx708 = @import("imx708.zig");
const dw9807 = @import("dw9807.zig");
const burst_pipeline = @import("burst_pipeline.zig");

pub const Error = error{
    InvalidConfig,
    SensorQuarantined,
    RecoveryFailed,
};

/// Specific fault class detected on the camera subsystem.
pub const FaultKind = enum(u8) {
    none,
    capture_timeout,
    frozen_frame,
    dead_bus_frame,
    i2c_bus_error,
    chip_id_mismatch,
};

/// Escalating recovery tier applied by `SensorHealthMonitor`.
pub const RecoveryTier = enum(u8) {
    none,
    soft_bounce,
    reconfigure,
    hard_power_cycle,
    quarantined,
};

/// Sensor/VCM operating snapshot restored after Tier 2 / Tier 3 recovery.
pub const RestoreProfile = struct {
    mode: imx708.Mode = .binned_1536x864,
    ae: imx708.AeUpdate = .{
        .exposure_lines = 500,
        .ana_gain_milli = 1123,
        .dig_gain_q8 = imx708.dig_gain_min_q8,
    },
    vcm_sac: dw9807.SacConfig = .{},
    vcm_position: u16 = 0,
};

/// Fault detection and recovery policy thresholds.
pub const Config = struct {
    /// Consecutive frame capture timeouts before triggering recovery.
    max_consecutive_timeouts: u8 = 2,
    /// Consecutive identical frame hashes before declaring sensor readout frozen.
    max_frozen_frames: u8 = 4,
    /// Consecutive all-0x00 or all-0xFF frames before declaring dead CSI/bus lane.
    max_dead_frames: u8 = 2,
    /// Consecutive I2C/bus errors before triggering recovery.
    max_i2c_errors: u8 = 2,
    /// Maximum soft-bounce attempts before escalating to full reconfigure.
    max_soft_bounces: u8 = 1,
    /// Maximum full reconfigure attempts before escalating to hard power cycle.
    max_reconfigures: u8 = 1,
    /// Maximum hard power-rail cold cycles before entering permanent `.quarantined`.
    max_hard_power_cycles: u8 = 2,
    /// Delay (ms) between stream stop and restart on Tier 1 soft bounce.
    soft_bounce_delay_ms: u32 = 15,
    /// Discharge delay (ms) with `PWR_EN=0` during Tier 3 hard power cycle.
    power_cycle_off_ms: u32 = 120,
    /// Subsampling stride for fast deterministic frame digesting (`>= 1`).
    hash_sample_step: usize = 16,

    pub fn validate(self: Config) Error!void {
        if (self.max_consecutive_timeouts == 0 or
            self.max_frozen_frames < 2 or
            self.max_dead_frames == 0 or
            self.max_i2c_errors == 0 or
            self.max_hard_power_cycles == 0 or
            self.hash_sample_step == 0)
        {
            return error.InvalidConfig;
        }
    }
};

/// Result of inspecting a received frame payload.
pub const FrameHealth = struct {
    hash: u64,
    is_dead_bus: bool,
    is_frozen: bool,
    fault: FaultKind,
};

/// Cumulative health & recovery telemetry.
pub const Stats = struct {
    healthy_frames: u32 = 0,
    total_faults: u32 = 0,
    soft_bounces: u16 = 0,
    reconfigures: u16 = 0,
    hard_power_cycles: u16 = 0,
    last_fault: FaultKind = .none,
    last_tier: RecoveryTier = .none,
    quarantined: bool = false,
};

/// Compute a fast deterministic FNV-1a 64-bit sampled frame digest and dead-bus check.
pub fn inspectFrameBytes(frame: []const u8, sample_step: usize) struct { hash: u64, dead_bus: bool } {
    if (frame.len == 0) return .{ .hash = 0, .dead_bus = true };
    const step = @max(@as(usize, 1), sample_step);
    var h: u64 = 0xcbf29ce484222325;
    var all_zero = true;
    var all_ff = true;

    var i: usize = 0;
    while (i < frame.len) : (i += step) {
        const b = frame[i];
        if (b != 0x00) all_zero = false;
        if (b != 0xFF) all_ff = false;
        h ^= b;
        h *%= 0x100000001b3;
    }
    // Always include final byte so short/tail changes affect digest.
    const last = frame[frame.len - 1];
    if (last != 0x00) all_zero = false;
    if (last != 0xFF) all_ff = false;
    h ^= last;
    h *%= 0x100000001b3;

    return .{ .hash = h, .dead_bus = all_zero or all_ff };
}

/// Stuck-sensor detector and tiered escalating recovery coordinator.
pub const SensorHealthMonitor = struct {
    config: Config,
    consecutive_timeouts: u8 = 0,
    consecutive_frozen: u8 = 0,
    consecutive_dead: u8 = 0,
    consecutive_i2c_errors: u8 = 0,
    has_last_hash: bool = false,
    last_hash: u64 = 0,
    // Escalation counters reset on the first healthy frame after recovery.
    episode_soft_bounces: u8 = 0,
    episode_reconfigures: u8 = 0,
    episode_hard_cycles: u8 = 0,
    stats: Stats = .{},

    pub fn init(cfg: Config) Error!SensorHealthMonitor {
        try cfg.validate();
        return .{ .config = cfg };
    }

    pub fn isQuarantined(self: SensorHealthMonitor) bool {
        return self.stats.quarantined;
    }

    /// Clear quarantine after operator/platform intervention.
    pub fn clearQuarantine(self: *SensorHealthMonitor) void {
        self.stats.quarantined = false;
        self.resetStreaks();
        self.resetEpisode();
    }

    /// Inspect a captured frame payload and update frozen/dead-bus streaks.
    pub fn observeFrame(self: *SensorHealthMonitor, frame: []const u8) FrameHealth {
        self.consecutive_timeouts = 0;
        self.consecutive_i2c_errors = 0;

        const info = inspectFrameBytes(frame, self.config.hash_sample_step);
        if (info.dead_bus) {
            self.consecutive_dead +|= 1;
            self.consecutive_frozen = 0;
            self.has_last_hash = false;
            const fault: FaultKind = if (self.consecutive_dead >= self.config.max_dead_frames) .dead_bus_frame else .none;
            if (fault != .none) self.recordFault(fault);
            return .{ .hash = info.hash, .is_dead_bus = true, .is_frozen = false, .fault = fault };
        }
        self.consecutive_dead = 0;

        const frozen = self.has_last_hash and (info.hash == self.last_hash);
        self.last_hash = info.hash;
        self.has_last_hash = true;

        if (frozen) {
            self.consecutive_frozen +|= 1;
            // Count includes the original frame (`+ 1` total identical frames).
            const fault: FaultKind = if ((self.consecutive_frozen +| 1) >= self.config.max_frozen_frames)
                .frozen_frame
            else
                .none;
            if (fault != .none) self.recordFault(fault);
            return .{ .hash = info.hash, .is_dead_bus = false, .is_frozen = true, .fault = fault };
        }

        // Healthy varying frame clears all active fault streaks and escalation budget.
        self.consecutive_frozen = 0;
        self.resetEpisode();
        self.stats.healthy_frames +|= 1;
        return .{ .hash = info.hash, .is_dead_bus = false, .is_frozen = false, .fault = .none };
    }

    /// Record a frame capture / DMA timeout. Returns `.capture_timeout` once threshold is reached.
    pub fn observeTimeout(self: *SensorHealthMonitor) FaultKind {
        self.consecutive_timeouts +|= 1;
        if (self.consecutive_timeouts >= self.config.max_consecutive_timeouts) {
            self.recordFault(.capture_timeout);
            return .capture_timeout;
        }
        return .none;
    }

    /// Record an I2C bus failure. Returns `.i2c_bus_error` once threshold is reached.
    pub fn observeI2cError(self: *SensorHealthMonitor) FaultKind {
        self.consecutive_i2c_errors +|= 1;
        if (self.consecutive_i2c_errors >= self.config.max_i2c_errors) {
            self.recordFault(.i2c_bus_error);
            return .i2c_bus_error;
        }
        return .none;
    }

    /// Execute the next appropriate recovery tier for `fault` against live hardware traits.
    /// Escalates automatically if the selected tier fails, up to hard power cycle and
    /// guaranteed safe-shutdown quarantine.
    pub fn recover(
        self: *SensorHealthMonitor,
        fault: FaultKind,
        sensor: *imx708.Imx708,
        vcm: *dw9807.Dw9807,
        clock: bus_mod.Clock,
        flash: ?burst_pipeline.FlashDriver,
        profile: RestoreProfile,
    ) Error!RecoveryTier {
        if (self.stats.quarantined) return error.SensorQuarantined;
        if (fault == .none) return .none;

        self.stats.last_fault = fault;
        self.resetStreaks();

        // Always kill flash/torch first before manipulating sensor rails.
        if (flash) |fl| fl.shutdown();

        // Severe bus/brownout faults skip Tier 1 soft bounce.
        const allow_soft = (fault == .frozen_frame or fault == .capture_timeout);
        if (allow_soft and self.episode_soft_bounces < self.config.max_soft_bounces) {
            self.episode_soft_bounces += 1;
            self.stats.soft_bounces +|= 1;
            if (self.trySoftBounce(sensor, clock)) {
                self.stats.last_tier = .soft_bounce;
                return .soft_bounce;
            }
        }

        if (self.episode_reconfigures < self.config.max_reconfigures) {
            self.episode_reconfigures += 1;
            self.stats.reconfigures +|= 1;
            if (self.tryReconfigure(sensor, vcm, profile)) {
                self.stats.last_tier = .reconfigure;
                return .reconfigure;
            }
        }

        while (self.episode_hard_cycles < self.config.max_hard_power_cycles) {
            self.episode_hard_cycles += 1;
            self.stats.hard_power_cycles +|= 1;
            if (self.tryHardPowerCycle(sensor, vcm, clock, flash, profile)) {
                self.stats.last_tier = .hard_power_cycle;
                return .hard_power_cycle;
            }
        }

        // Exhausted every recovery tier -> safe reverse-order rail shutdown + quarantine.
        self.safeRailShutdown(sensor, vcm, flash);
        self.stats.quarantined = true;
        self.stats.last_tier = .quarantined;
        return error.SensorQuarantined;
    }

    fn trySoftBounce(self: *SensorHealthMonitor, sensor: *imx708.Imx708, clock: bus_mod.Clock) bool {
        sensor.stopStreaming() catch return false;
        clock.delayMs(self.config.soft_bounce_delay_ms);
        _ = sensor.verifyChipId() catch return false;
        sensor.startStreaming() catch return false;
        return true;
    }

    fn tryReconfigure(_: *SensorHealthMonitor, sensor: *imx708.Imx708, vcm: *dw9807.Dw9807, profile: RestoreProfile) bool {
        sensor.stopStreaming() catch {};
        sensor.softReset() catch return false;
        _ = sensor.verifyChipId() catch return false;
        sensor.configureMode(profile.mode) catch return false;
        sensor.applyAeUpdate(profile.ae) catch return false;
        vcm.wake(profile.vcm_sac) catch return false;
        if (profile.vcm_position > 0) {
            _ = vcm.setPosition(profile.vcm_position) catch return false;
        }
        sensor.startStreaming() catch return false;
        return true;
    }

    fn tryHardPowerCycle(
        self: *SensorHealthMonitor,
        sensor: *imx708.Imx708,
        vcm: *dw9807.Dw9807,
        clock: bus_mod.Clock,
        flash: ?burst_pipeline.FlashDriver,
        profile: RestoreProfile,
    ) bool {
        self.safeRailShutdown(sensor, vcm, flash);
        clock.delayMs(self.config.power_cycle_off_ms);

        sensor.powerOn() catch return false;
        _ = sensor.verifyChipId() catch return false;
        sensor.configureMode(profile.mode) catch return false;
        sensor.applyAeUpdate(profile.ae) catch return false;
        vcm.wake(profile.vcm_sac) catch return false;
        if (profile.vcm_position > 0) {
            _ = vcm.setPosition(profile.vcm_position) catch return false;
        }
        sensor.startStreaming() catch return false;
        return true;
    }

    fn safeRailShutdown(
        _: *SensorHealthMonitor,
        sensor: *imx708.Imx708,
        vcm: *dw9807.Dw9807,
        flash: ?burst_pipeline.FlashDriver,
    ) void {
        if (flash) |fl| fl.shutdown();
        sensor.stopStreaming() catch {};
        vcm.powerDown() catch {};
        sensor.powerOff() catch {};
    }

    fn recordFault(self: *SensorHealthMonitor, fault: FaultKind) void {
        self.stats.total_faults +|= 1;
        self.stats.last_fault = fault;
    }

    fn resetStreaks(self: *SensorHealthMonitor) void {
        self.consecutive_timeouts = 0;
        self.consecutive_frozen = 0;
        self.consecutive_dead = 0;
        self.consecutive_i2c_errors = 0;
        self.has_last_hash = false;
    }

    fn resetEpisode(self: *SensorHealthMonitor) void {
        self.episode_soft_bounces = 0;
        self.episode_reconfigures = 0;
        self.episode_hard_cycles = 0;
    }
};

test "fault_recovery detects frozen frames and recovers via Tier 1 soft bounce" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var pwr_en: bus_mod.MockGpioPin = .{};
    var pwup: bus_mod.MockGpioPin = .{};
    var clk: bus_mod.MockClock = .{};
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id, 0x07);
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id + 1, 0x08);

    var sensor = imx708.Imx708.init(.{
        .i2c = mock_i2c.bus(),
        .clock = clk.clock(),
        .pwr_en = pwr_en.pin(),
        .pwup = pwup.pin(),
    });
    var vcm = dw9807.Dw9807.init(mock_i2c.bus(), clk.clock());
    try sensor.powerOn();
    try sensor.configureMode(.binned_1536x864);
    try sensor.startStreaming();
    try vcm.wake(.{});

    var mon = try SensorHealthMonitor.init(.{ .max_frozen_frames = 3, .hash_sample_step = 4 });
    var frame_a: [64]u8 = @splat(0x55);
    var frame_b: [64]u8 = @splat(0x77);

    // Varying frames stay healthy.
    try std.testing.expectEqual(FaultKind.none, mon.observeFrame(&frame_a).fault);
    try std.testing.expectEqual(FaultKind.none, mon.observeFrame(&frame_b).fault);
    try std.testing.expectEqual(@as(u32, 2), mon.stats.healthy_frames);

    // 3 identical frames in a row trigger `.frozen_frame`.
    try std.testing.expectEqual(FaultKind.none, mon.observeFrame(&frame_b).fault);
    const frozen_res = mon.observeFrame(&frame_b);
    try std.testing.expect(frozen_res.is_frozen);
    try std.testing.expectEqual(FaultKind.frozen_frame, frozen_res.fault);

    // Recover via Tier 1 soft bounce.
    const tier = try mon.recover(.frozen_frame, &sensor, &vcm, clk.clock(), null, .{});
    try std.testing.expectEqual(RecoveryTier.soft_bounce, tier);
    try std.testing.expectEqual(@as(u16, 1), mon.stats.soft_bounces);
    try std.testing.expect(!mon.isQuarantined());
}

test "fault_recovery escalates Tier 1 -> Tier 2 -> Tier 3 hard power cycle and restores AE/VCM" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var pwr_en: bus_mod.MockGpioPin = .{};
    var pwup: bus_mod.MockGpioPin = .{};
    var clk: bus_mod.MockClock = .{};
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id, 0x07);
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id + 1, 0x08);

    var sensor = imx708.Imx708.init(.{
        .i2c = mock_i2c.bus(),
        .clock = clk.clock(),
        .pwr_en = pwr_en.pin(),
        .pwup = pwup.pin(),
    });
    var vcm = dw9807.Dw9807.init(mock_i2c.bus(), clk.clock());
    try sensor.powerOn();
    try sensor.configureMode(.binned_1536x864);
    try sensor.startStreaming();
    try vcm.wake(.{});

    var mon = try SensorHealthMonitor.init(.{
        .max_consecutive_timeouts = 2,
        .max_soft_bounces = 1,
        .max_reconfigures = 1,
        .max_hard_power_cycles = 2,
    });
    const profile = RestoreProfile{
        .mode = .binned_2304x1296,
        .ae = .{ .exposure_lines = 1200, .ana_gain_milli = 2000, .dig_gain_q8 = 0x0120 },
        .vcm_position = 420,
    };

    // 1st fault -> Tier 1 soft_bounce.
    try std.testing.expectEqual(FaultKind.none, mon.observeTimeout());
    try std.testing.expectEqual(FaultKind.capture_timeout, mon.observeTimeout());
    try std.testing.expectEqual(RecoveryTier.soft_bounce, try mon.recover(.capture_timeout, &sensor, &vcm, clk.clock(), null, profile));

    // Still failing without healthy frame -> escalates to Tier 2 reconfigure.
    try std.testing.expectEqual(RecoveryTier.reconfigure, try mon.recover(.capture_timeout, &sensor, &vcm, clk.clock(), null, profile));
    try std.testing.expectEqual(@as(u16, 1200), sensor.exposure_lines);
    try std.testing.expectEqual(@as(u16, 420), vcm.position);

    // Still failing -> escalates to Tier 3 hard power cycle (toggles PWR_EN/PWUP, restores state).
    const before_ms = clk.now_ms;
    try std.testing.expectEqual(RecoveryTier.hard_power_cycle, try mon.recover(.capture_timeout, &sensor, &vcm, clk.clock(), null, profile));
    try std.testing.expect(clk.now_ms >= before_ms + 120 + imx708.pwup_low_reset_min_ms + imx708.pwup_high_before_sccb_min_ms);
    try std.testing.expectEqual(imx708.Mode.binned_2304x1296, sensor.mode);
    try std.testing.expectEqual(@as(u16, 420), vcm.position);
    try std.testing.expectEqual(bus_mod.GpioLevel.high, pwr_en.level);
    try std.testing.expectEqual(bus_mod.GpioLevel.high, pwup.level);
}

test "fault_recovery quarantines unrecoverable dead sensor with safe rail shutdown" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var pwr_en: bus_mod.MockGpioPin = .{};
    var pwup: bus_mod.MockGpioPin = .{};
    var clk: bus_mod.MockClock = .{};
    // Seed corrupt chip ID (0x0000 != 0x0708) so every recovery tier fails verifyChipId.
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id, 0x00);
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id + 1, 0x00);

    var sensor = imx708.Imx708.init(.{
        .i2c = mock_i2c.bus(),
        .clock = clk.clock(),
        .pwr_en = pwr_en.pin(),
        .pwup = pwup.pin(),
    });
    var vcm = dw9807.Dw9807.init(mock_i2c.bus(), clk.clock());
    try sensor.powerOn();

    var mon = try SensorHealthMonitor.init(.{ .max_dead_frames = 2, .max_hard_power_cycles = 1 });
    const zero_frame: [32]u8 = @splat(0x00);
    try std.testing.expectEqual(FaultKind.none, mon.observeFrame(&zero_frame).fault);
    try std.testing.expectEqual(FaultKind.dead_bus_frame, mon.observeFrame(&zero_frame).fault);

    try std.testing.expectError(
        error.SensorQuarantined,
        mon.recover(.dead_bus_frame, &sensor, &vcm, clk.clock(), null, .{}),
    );
    try std.testing.expect(mon.isQuarantined());
    try std.testing.expectEqual(RecoveryTier.quarantined, mon.stats.last_tier);
    // Strict safety guarantee: sensor rails are powered OFF in quarantine!
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwr_en.level);
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwup.level);

    // Subsequent calls immediately fail closed until clearQuarantine().
    try std.testing.expectError(
        error.SensorQuarantined,
        mon.recover(.dead_bus_frame, &sensor, &vcm, clk.clock(), null, .{}),
    );
    mon.clearQuarantine();
    try std.testing.expect(!mon.isQuarantined());
}

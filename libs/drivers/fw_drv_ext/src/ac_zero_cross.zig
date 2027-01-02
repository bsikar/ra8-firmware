//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding, zero-heap deterministic AC zero-cross tracker and full-cycle
//! Bresenham SSR/TRIAC modulator with watchdog-safe fail-off state.
//!
//! Features:
//!   - H11AA1 (or equivalent optocoupler) zero-cross glitch filtering and 50/60 Hz tracking
//!   - Signed wrap-safe microsecond elapsed-time diffs preventing ISR-vs-main wraparound faults
//!   - Mains-loss (`missing`) and out-of-band frequency (`freq_oor`) automatic fail-off
//!   - Command watchdog (`watchdog_timeout_us`) automatically forcing all loads OFF if the
//!     control loop stalls or stops refreshing commands
//!   - Exact integer full-cycle Bresenham / sigma-delta modulation (zero DC bias across pairs
//!     of positive/negative AC half-cycles)
//!   - Optional BLDC PWM tachometer stall detector and `GpioPin` actuator output applier

const std = @import("std");
const bus = @import("bus.zig");

/// Full-scale duty cycle in permille (100.0%).
pub const max_duty_permille: u16 = 1000;

/// Signed wrap-safe microsecond difference `now_us - prev_us`.
/// Returns `0` if `now_us` appears slightly behind `prev_us` (for example when a
/// zero-cross ISR updates `last_edge_us` after the main loop captured `now_us`).
pub fn elapsedSince(now_us: u32, prev_us: u32) u32 {
    const diff: i32 = @bitCast(now_us -% prev_us);
    return if (diff > 0) @intCast(diff) else 0;
}

/// Optional pump drive mode for combined heater + pump AC actuator engines.
pub const PumpMode = enum(u8) {
    triac_psm = 0,
    bldc_pwm = 1,
};

/// Configuration for zero-cross tracking, watchdog fail-off, and optional BLDC tach.
pub const AcConfig = struct {
    /// Expected nominal mains frequency in Hz (60 or 50).
    nominal_hz: u16 = 60,
    /// Minimum accepted half-cycle interval in microseconds (glitch rejection).
    min_half_cycle_us: u32 = 5_000,
    /// Maximum accepted half-cycle interval in microseconds before `freq_oor`.
    max_half_cycle_us: u32 = 12_500,
    /// Elapsed time without a valid zero-cross edge before faulting (35 ms @ 60 Hz, >=45 ms @ 50 Hz).
    missing_timeout_us: u32 = 35_000,
    /// Acceptable measured mains frequency band in tenths of Hz (45.0..65.0 Hz).
    min_freq_hz_x10: u16 = 450,
    max_freq_hz_x10: u16 = 650,
    /// Consecutive valid half-cycle intervals required before zero-cross lock.
    lock_edge_count: u8 = 2,
    /// Optional command watchdog timeout in microseconds (0 = disabled).
    /// When > 0, if `setCommands()` / `feedWatchdog()` is not called within this window,
    /// both `onZeroCrossIsr()` and `pollHealth()` force fail-off safe state.
    watchdog_timeout_us: u32 = 0,
    /// Selected auxiliary pump drive path.
    pump_mode: PumpMode = .triac_psm,
    /// BLDC tachometer pulses per revolution (typically 2 or 4 PPR).
    bldc_tach_ppr: u16 = 2,
    /// BLDC duty threshold (permille) above which tachometer pulses are required.
    bldc_stall_duty_min: u16 = 150,
    /// BLDC stall timeout in microseconds with zero tach pulses while commanded.
    bldc_stall_timeout_us: u32 = 500_000,

    /// Return tuned zero-cross parameters for 50 Hz or 60 Hz mains.
    pub fn forMainsHz(hz: u16) AcConfig {
        if (hz == 50) {
            return .{
                .nominal_hz = 50,
                .min_half_cycle_us = 7_500,
                .max_half_cycle_us = 12_500,
                .missing_timeout_us = 45_000,
                .min_freq_hz_x10 = 450,
                .max_freq_hz_x10 = 550,
            };
        }
        return .{
            .nominal_hz = 60,
            .min_half_cycle_us = 5_000,
            .max_half_cycle_us = 10_500,
            .missing_timeout_us = 35_000,
            .min_freq_hz_x10 = 550,
            .max_freq_hz_x10 = 650,
        };
    }

    /// Effective missing-edge timeout guaranteed to cover > 2 full mains cycles on 50 & 60 Hz.
    pub fn effectiveMissingTimeoutUs(self: AcConfig) u32 {
        if (self.nominal_hz <= 50 and self.missing_timeout_us < 45_000) {
            return 45_000;
        }
        return self.missing_timeout_us;
    }
};

/// Snapshot of zero-cross and watchdog health.
pub const ZeroCrossStatus = struct {
    locked: bool = false,
    missing: bool = false,
    freq_oor: bool = false,
    watchdog_expired: bool = false,
    freq_hz_x10: u16 = 0,
    full_cycle_count: u32 = 0,
    half_cycle_phase: u1 = 0,
};

/// Immediate fail-off-default actuator outputs applied on each zero-cross or control tick.
pub const ActuatorOutputs = struct {
    safety_relay_closed: bool = false,
    primary_ssr_on: bool = false,
    aux_triac_on: bool = false,
    solenoid_open: bool = false,
    bldc_pwm_permille: u16 = 0,

    pub fn isAllOff(self: ActuatorOutputs) bool {
        return !self.safety_relay_closed and
            !self.primary_ssr_on and
            !self.aux_triac_on and
            !self.solenoid_open and
            self.bldc_pwm_permille == 0;
    }
};

/// Optional `GpioPin` bindings to mirror `ActuatorOutputs` onto hardware pins without MMIO.
pub const ActuatorPins = struct {
    safety_relay: ?bus.GpioPin = null,
    primary_ssr: ?bus.GpioPin = null,
    aux_triac: ?bus.GpioPin = null,
    solenoid: ?bus.GpioPin = null,

    pub fn apply(self: ActuatorPins, out: ActuatorOutputs) bus.GpioError!void {
        if (self.primary_ssr) |p| try p.write(if (out.primary_ssr_on) .high else .low);
        if (self.aux_triac) |p| try p.write(if (out.aux_triac_on) .high else .low);
        if (self.solenoid) |p| try p.write(if (out.solenoid_open) .high else .low);
        if (self.safety_relay) |p| try p.write(if (out.safety_relay_closed) .high else .low);
    }

    pub fn forceAllLow(self: ActuatorPins) bus.GpioError!void {
        return self.apply(.{});
    }
};

/// Exact integer full-cycle Bresenham / sigma-delta duty-cycle modulator.
///
/// Advances strictly on full-cycle boundaries (every 2 half-cycles) so both
/// positive and negative AC half-cycles conduct together, eliminating DC bias
/// on SSRs, TRIACs, and inductive loads.
pub const FullCycleBresenham = struct {
    accumulator: i32 = 0,
    duty_permille: u16 = 0,
    output_on: bool = false,

    pub fn setDuty(self: *FullCycleBresenham, permille: u16) void {
        self.duty_permille = @min(permille, max_duty_permille);
    }

    pub fn reset(self: *FullCycleBresenham) void {
        self.accumulator = 0;
        self.duty_permille = 0;
        self.output_on = false;
    }

    /// Advance by one full AC cycle. Returns true when output is ON for both half-cycles.
    pub fn stepFullCycle(self: *FullCycleBresenham) bool {
        if (self.duty_permille == 0) {
            self.accumulator = 0;
            self.output_on = false;
            return false;
        }
        if (self.duty_permille >= max_duty_permille) {
            self.accumulator = 0;
            self.output_on = true;
            return true;
        }
        self.accumulator += @as(i32, self.duty_permille);
        if (self.accumulator >= @as(i32, max_duty_permille)) {
            self.accumulator -= @as(i32, max_duty_permille);
            self.output_on = true;
        } else {
            self.output_on = false;
        }
        return self.output_on;
    }
};

/// Optional BLDC pump PWM controller and tachometer stall monitor.
pub const BldcController = struct {
    commanded_permille: u16 = 0,
    last_tach_us: u32 = 0,
    has_tach_edge: bool = false,
    last_period_us: u32 = 0,
    command_active_since_us: u32 = 0,
    command_active: bool = false,
    rpm: u16 = 0,
    stalled: bool = false,

    pub fn reset(self: *BldcController) void {
        self.* = .{};
    }

    pub fn setDuty(self: *BldcController, duty_permille: u16, now_us: u32, cfg: AcConfig) void {
        const clamped = @min(duty_permille, max_duty_permille);
        self.commanded_permille = clamped;
        if (clamped >= cfg.bldc_stall_duty_min) {
            if (!self.command_active) {
                self.command_active = true;
                self.command_active_since_us = now_us;
            }
        } else {
            self.command_active = false;
            self.stalled = false;
            if (clamped == 0) self.rpm = 0;
        }
    }

    /// Record a tachometer pulse edge from timer/ICU capture ISR (O(1), zero heap).
    pub fn onTachPulseIsr(self: *BldcController, now_us: u32, cfg: AcConfig) void {
        if (self.has_tach_edge) {
            const dt = elapsedSince(now_us, self.last_tach_us);
            if (dt >= 500) {
                self.last_period_us = dt;
                const ppr: u64 = @max(@as(u64, cfg.bldc_tach_ppr), 1);
                const denom = @as(u64, dt) * ppr;
                const computed = 60_000_000 / denom;
                self.rpm = @intCast(@min(computed, std.math.maxInt(u16)));
            }
        }
        self.last_tach_us = now_us;
        self.has_tach_edge = true;
        self.stalled = false;
    }

    /// Poll stall detector from deterministic control tick.
    pub fn poll(self: *BldcController, now_us: u32, cfg: AcConfig) bool {
        if (!self.command_active) {
            self.stalled = false;
            return false;
        }
        const ref_us = if (self.has_tach_edge and elapsedSince(self.last_tach_us, self.command_active_since_us) > 0)
            self.last_tach_us
        else
            self.command_active_since_us;
        const elapsed = elapsedSince(now_us, ref_us);
        if (elapsed > cfg.bldc_stall_timeout_us) {
            self.rpm = 0;
            self.stalled = true;
        }
        return self.stalled;
    }
};

/// Combined zero-cross ISR handler, watchdog fail-off guard, and deterministic actuator engine.
///
/// Note on concurrency: callers on preemptive targets (e.g. Cortex-M33/M85 with ZCD IRQ
/// preempting the main loop) should invoke `setCommands`, `onZeroCrossIsr`, `pollHealth`,
/// and `forceSafeState` inside their target's critical-section / interrupt-mask guard.
pub const AcActuatorEngine = struct {
    cfg: AcConfig = .{},
    primary_mod: FullCycleBresenham = .{},
    aux_mod: FullCycleBresenham = .{},
    bldc: BldcController = .{},

    has_edge: bool = false,
    last_edge_us: u32 = 0,
    last_half_cycle_us: u32 = 0,
    valid_edge_streak: u8 = 0,
    half_cycle_phase: u1 = 0,
    full_cycle_count: u32 = 0,
    freq_hz_x10: u16 = 0,
    freq_oor: bool = false,
    missing: bool = false,

    has_watchdog_kick: bool = false,
    last_watchdog_us: u32 = 0,
    watchdog_expired: bool = false,

    outputs: ActuatorOutputs = .{},

    pub fn init(cfg: AcConfig) AcActuatorEngine {
        return .{ .cfg = cfg };
    }

    fn checkWatchdog(self: *AcActuatorEngine, now_us: u32) bool {
        if (self.cfg.watchdog_timeout_us == 0) {
            self.watchdog_expired = false;
            return false;
        }
        if (!self.has_watchdog_kick) {
            self.watchdog_expired = now_us > self.cfg.watchdog_timeout_us;
            return self.watchdog_expired;
        }
        const elapsed = elapsedSince(now_us, self.last_watchdog_us);
        self.watchdog_expired = elapsed > self.cfg.watchdog_timeout_us;
        return self.watchdog_expired;
    }

    /// Refresh the command watchdog timestamp without modifying duty setpoints.
    pub fn feedWatchdog(self: *AcActuatorEngine, now_us: u32) void {
        self.has_watchdog_kick = true;
        self.last_watchdog_us = now_us;
        self.watchdog_expired = false;
    }

    /// Force every actuator immediately to hardware-safe fail-off de-energized state.
    pub fn forceSafeState(self: *AcActuatorEngine) ActuatorOutputs {
        self.primary_mod.reset();
        self.aux_mod.reset();
        self.bldc.setDuty(0, self.last_edge_us, self.cfg);
        self.outputs = .{};
        return self.outputs;
    }

    /// Update desired actuator setpoints from the control loop and kick the watchdog.
    /// Both `safe_allow` and `relay_closed` must be true for any load to energize.
    pub fn setCommands(
        self: *AcActuatorEngine,
        now_us: u32,
        safe_allow: bool,
        relay_closed: bool,
        primary_duty_permille: u16,
        aux_duty_permille: u16,
        solenoid_open: bool,
    ) ActuatorOutputs {
        self.feedWatchdog(now_us);
        if (!safe_allow or !relay_closed) {
            return self.forceSafeState();
        }
        self.primary_mod.setDuty(primary_duty_permille);
        self.outputs.safety_relay_closed = true;
        self.outputs.solenoid_open = solenoid_open;
        switch (self.cfg.pump_mode) {
            .triac_psm => {
                self.aux_mod.setDuty(aux_duty_permille);
                self.bldc.setDuty(0, now_us, self.cfg);
                self.outputs.bldc_pwm_permille = 0;
            },
            .bldc_pwm => {
                self.aux_mod.setDuty(0);
                self.outputs.aux_triac_on = false;
                self.bldc.setDuty(aux_duty_permille, now_us, self.cfg);
                self.outputs.bldc_pwm_permille = self.bldc.commanded_permille;
            },
        }
        return self.outputs;
    }

    /// Zero-cross external IRQ handler (120 Hz on 60 Hz mains, 100 Hz on 50 Hz mains).
    /// Strictly O(1) and zero-heap; safe to invoke directly from an MCU external IRQ ISR.
    pub fn onZeroCrossIsr(self: *AcActuatorEngine, now_us: u32, safe_allow: bool) ActuatorOutputs {
        if (self.checkWatchdog(now_us)) {
            return self.forceSafeState();
        }

        if (!self.has_edge) {
            self.has_edge = true;
            self.last_edge_us = now_us;
            self.missing = false;
            self.valid_edge_streak = 1;
            if (!safe_allow) return self.forceSafeState();
            return self.outputs;
        }

        const dt = elapsedSince(now_us, self.last_edge_us);
        // Glitch filter: ignore ringing edges closer than min_half_cycle_us.
        if (dt < self.cfg.min_half_cycle_us) {
            return self.outputs;
        }

        self.last_edge_us = now_us;
        self.last_half_cycle_us = dt;
        self.missing = false;

        if (dt > self.cfg.max_half_cycle_us) {
            self.freq_oor = true;
            self.freq_hz_x10 = @intCast(@min(5_000_000 / @as(u64, dt), std.math.maxInt(u16)));
            self.valid_edge_streak = 0;
            return self.forceSafeState();
        }

        // Mains frequency in 0.1 Hz: f = 1 / (2 * dt_s) = 500_000 / dt_us -> x10 = 5_000_000 / dt_us.
        const measured_x10: u16 = @intCast(@min(5_000_000 / @as(u64, dt), std.math.maxInt(u16)));
        self.freq_hz_x10 = measured_x10;
        const in_band = measured_x10 >= self.cfg.min_freq_hz_x10 and
            measured_x10 <= self.cfg.max_freq_hz_x10;
        self.freq_oor = !in_band;

        if (!in_band or !safe_allow or !self.outputs.safety_relay_closed) {
            self.valid_edge_streak = 0;
            return self.forceSafeState();
        }

        const lock_req = @max(self.cfg.lock_edge_count, 1);
        if (self.valid_edge_streak < 255) {
            self.valid_edge_streak += 1;
        }

        // Update Bresenham modulators strictly on full-cycle boundaries (phase 0 -> 1 -> 0).
        if (self.half_cycle_phase == 0) {
            self.full_cycle_count +%= 1;
            const locked = self.valid_edge_streak >= lock_req;
            self.outputs.primary_ssr_on = locked and self.primary_mod.stepFullCycle();
            self.outputs.aux_triac_on = switch (self.cfg.pump_mode) {
                .triac_psm => locked and self.aux_mod.stepFullCycle(),
                .bldc_pwm => false,
            };
        }
        self.half_cycle_phase ^= 1;
        return self.outputs;
    }

    /// Periodic health poll (e.g. 100 Hz control tick) detecting missing zero-cross,
    /// command watchdog expiry, and optional BLDC tachometer stall.
    pub fn pollHealth(self: *AcActuatorEngine, now_us: u32) ZeroCrossStatus {
        const timeout_us = self.cfg.effectiveMissingTimeoutUs();
        if (!self.has_edge) {
            self.missing = now_us > timeout_us;
        } else {
            const elapsed = elapsedSince(now_us, self.last_edge_us);
            self.missing = elapsed > timeout_us;
        }

        const wdt_tripped = self.checkWatchdog(now_us);
        if (self.missing or wdt_tripped) {
            if (self.missing) self.valid_edge_streak = 0;
            _ = self.forceSafeState();
        }
        if (self.cfg.pump_mode == .bldc_pwm) {
            _ = self.bldc.poll(now_us, self.cfg);
        }
        const lock_req = @max(self.cfg.lock_edge_count, 1);
        return .{
            .locked = self.valid_edge_streak >= lock_req and !self.missing and !self.freq_oor and !wdt_tripped,
            .missing = self.missing,
            .freq_oor = self.freq_oor,
            .watchdog_expired = wdt_tripped,
            .freq_hz_x10 = self.freq_hz_x10,
            .full_cycle_count = self.full_cycle_count,
            .half_cycle_phase = self.half_cycle_phase,
        };
    }
};

// ============================================================================
// Host Unit Tests (Bresenham, 50/60 Hz Lock, Glitch/Mains-Loss, Watchdog, BLDC)
// ============================================================================

test "FullCycleBresenham achieves exact average duty ratios and boundary clamping" {
    var b = FullCycleBresenham{};
    b.setDuty(250);
    var on_count: u32 = 0;
    var i: u32 = 0;
    while (i < 1000) : (i += 1) {
        if (b.stepFullCycle()) on_count += 1;
    }
    try std.testing.expectEqual(@as(u32, 250), on_count);

    b.reset();
    b.setDuty(0);
    try std.testing.expect(!b.stepFullCycle());
    b.setDuty(5000); // clamped to 1000
    try std.testing.expectEqual(max_duty_permille, b.duty_permille);
    try std.testing.expect(b.stepFullCycle());
}

test "AcActuatorEngine tracks 60 Hz mains and fires paired full-cycle SSR/TRIAC pulses" {
    var eng = AcActuatorEngine.init(.{});
    _ = eng.setCommands(0, true, true, 500, 300, true);

    var t_us: u32 = 0;
    var primary_half_on: u32 = 0;
    var aux_half_on: u32 = 0;
    var prev_primary: bool = false;
    var prev_aux: bool = false;

    var edge: u32 = 0;
    while (edge < 204) : (edge += 1) {
        const out = eng.onZeroCrossIsr(t_us, true);
        if (edge >= 4) {
            if (out.primary_ssr_on) primary_half_on += 1;
            if (out.aux_triac_on) aux_half_on += 1;
            if (edge >= 5 and eng.half_cycle_phase == 0) {
                try std.testing.expectEqual(prev_primary, out.primary_ssr_on);
                try std.testing.expectEqual(prev_aux, out.aux_triac_on);
            }
        }
        prev_primary = out.primary_ssr_on;
        prev_aux = out.aux_triac_on;
        t_us += 8333;
    }

    const st = eng.pollHealth(t_us);
    try std.testing.expect(st.locked);
    try std.testing.expect(!st.missing);
    try std.testing.expect(!st.freq_oor);
    try std.testing.expect(st.freq_hz_x10 >= 595 and st.freq_hz_x10 <= 605);
    try std.testing.expectEqual(@as(u32, 0), primary_half_on % 2);
    try std.testing.expectEqual(@as(u32, 0), aux_half_on % 2);
    try std.testing.expectEqual(@as(u32, 100), primary_half_on);
    try std.testing.expectEqual(@as(u32, 60), aux_half_on);
}

test "AcActuatorEngine enforces watchdog-safe fail-off when command kicks expire" {
    var cfg = AcConfig.forMainsHz(60);
    cfg.watchdog_timeout_us = 100_000; // 100 ms
    var eng = AcActuatorEngine.init(cfg);

    _ = eng.setCommands(10_000, true, true, 1000, 1000, true);
    _ = eng.onZeroCrossIsr(10_000, true);
    _ = eng.onZeroCrossIsr(18_333, true);
    const on = eng.onZeroCrossIsr(26_666, true);
    try std.testing.expect(on.primary_ssr_on);
    try std.testing.expect(on.safety_relay_closed);

    // 110 ms later without setCommands/feedWatchdog -> ISR immediately forces fail-off.
    const expired_out = eng.onZeroCrossIsr(120_000, true);
    try std.testing.expect(expired_out.isAllOff());
    try std.testing.expect(eng.watchdog_expired);

    const st = eng.pollHealth(120_000);
    try std.testing.expect(st.watchdog_expired);
    try std.testing.expect(!st.locked);
}

test "AcActuatorEngine guards against ISR-newer timestamps, rejects glitches, and handles 50 Hz + OOR" {
    var eng = AcActuatorEngine.init(AcConfig.forMainsHz(50));
    _ = eng.setCommands(0, true, true, 500, 0, false);

    var t_us: u32 = 0;
    var i: u32 = 0;
    while (i < 6) : (i += 1) {
        _ = eng.onZeroCrossIsr(t_us, true);
        t_us += 10_000;
    }
    // Glitch 1 ms after last edge must be ignored.
    _ = eng.onZeroCrossIsr(t_us - 9_000, true);

    // ISR-newer timestamp (poll with slightly earlier now_us) must NOT false-trip missing.
    const preempt = eng.pollHealth(t_us - 11_000);
    try std.testing.expect(!preempt.missing);
    try std.testing.expect(preempt.locked);

    // 30 ms gap (< 45 ms 50 Hz timeout) stays locked at 50.0 Hz.
    const ok = eng.pollHealth(t_us + 20_000);
    try std.testing.expect(ok.locked);
    try std.testing.expectEqual(@as(u16, 500), ok.freq_hz_x10);

    // Out-of-range frequency (30 Hz -> 16,667 us half-cycle) forces safe off.
    _ = eng.onZeroCrossIsr(t_us + 16_667, true);
    try std.testing.expect(eng.freq_oor);
    try std.testing.expect(eng.outputs.isAllOff());
}

test "AcActuatorEngine BLDC tach stall detection and ActuatorPins GPIO application" {
    const MockPin = struct {
        high: bool = false,
        fn rd(ctx: *anyopaque) bus.GpioError!bus.GpioLevel {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            return if (self.high) .high else .low;
        }
        fn wr(ctx: *anyopaque, lvl: bus.GpioLevel) bus.GpioError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.high = (lvl == .high);
        }
        fn pin(self: *@This()) bus.GpioPin {
            return .{ .ctx = @ptrCast(self), .vtable = &.{ .read = rd, .write = wr } };
        }
    };

    var relay_pin = MockPin{};
    var ssr_pin = MockPin{};
    const pins = ActuatorPins{ .safety_relay = relay_pin.pin(), .primary_ssr = ssr_pin.pin() };

    var eng = AcActuatorEngine.init(.{
        .pump_mode = .bldc_pwm,
        .bldc_tach_ppr = 2,
        .bldc_stall_duty_min = 150,
        .bldc_stall_timeout_us = 200_000,
    });
    const out = eng.setCommands(1_000, true, true, 1000, 500, true);
    try std.testing.expectEqual(@as(u16, 500), out.bldc_pwm_permille);
    try std.testing.expect(!out.aux_triac_on);

    eng.bldc.onTachPulseIsr(10_000, eng.cfg);
    eng.bldc.onTachPulseIsr(20_000, eng.cfg);
    try std.testing.expectEqual(@as(u16, 3000), eng.bldc.rpm);
    try std.testing.expect(!eng.bldc.poll(100_000, eng.cfg));
    try std.testing.expect(eng.bldc.poll(250_000, eng.cfg));
    try std.testing.expectEqual(@as(u16, 0), eng.bldc.rpm);

    try pins.apply(out);
    try std.testing.expect(relay_pin.high);
    try pins.forceAllLow();
    try std.testing.expect(!relay_pin.high);
    try std.testing.expect(!ssr_pin.high);
}

test "AcActuatorEngine handles u32 timer wraparound, mains-loss fault, and safe_allow drop" {
    var eng = AcActuatorEngine.init(AcConfig.forMainsHz(60));
    var t_us: u32 = 0xFFFF_D000;
    _ = eng.setCommands(t_us, true, true, 1000, 1000, true);

    // Step across u32 wraparound at 60 Hz (8333 us half-cycles).
    var i: u32 = 0;
    while (i < 6) : (i += 1) {
        _ = eng.onZeroCrossIsr(t_us, true);
        t_us +%= 8333;
    }
    try std.testing.expect(eng.pollHealth(t_us).locked);
    try std.testing.expect(eng.outputs.primary_ssr_on);

    // Dropping safe_allow immediately forces all loads OFF.
    const drop = eng.onZeroCrossIsr(t_us, false);
    try std.testing.expect(drop.isAllOff());

    // Mains-loss timeout forces missing = true and fail-off.
    _ = eng.setCommands(t_us, true, true, 1000, 1000, true);
    const lost = eng.pollHealth(t_us +% 50_000);
    try std.testing.expect(lost.missing);
    try std.testing.expect(!lost.locked);
    try std.testing.expect(eng.outputs.isAllOff());
}

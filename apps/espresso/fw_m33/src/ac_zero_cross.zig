//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap deterministic AC zero-cross tracker and actuator modulators for
//! 120 V / 60 Hz mains control on RA8D2 Cortex-M33:
//!   - H11AA1 120 Hz zero-cross ISR debouncing and mains-loss detection
//!   - Full-cycle Bresenham boiler SSR/TRIAC modulation (zero DC bias)
//!   - Full-cycle Bresenham ULKA EX5 PSM via MOC3052M (respects 1N4007 diode)
//!   - 3-way solenoid interlock control
//!   - Optional config-driven 24 V BLDC PWM + tachometer stall detection

const std = @import("std");

pub const max_duty_permille: u16 = 1000;

/// Pump drive mode: stock ULKA vibratory PSM or optional 24 V BLDC PWM.
pub const PumpMode = enum(u8) {
    ulka_psm = 0,
    bldc_pwm = 1,
};

/// Configuration for H11AA1 zero-cross tracking and optional BLDC tachometer.
pub const AcConfig = struct {
    /// Expected nominal mains frequency in Hz (60 for North America, 50 for EU).
    nominal_hz: u16 = 60,
    /// Minimum accepted half-cycle interval in microseconds (rejects noise glitches).
    min_half_cycle_us: u32 = 5_000,
    /// Maximum accepted half-cycle interval in microseconds before freq OOR.
    max_half_cycle_us: u32 = 12_500,
    /// Elapsed time without a valid zero-cross edge before faulting (35 ms > 2 full 60 Hz cycles).
    missing_timeout_us: u32 = 35_000,
    /// Acceptable measured mains frequency band in tenths of Hz (45.0..65.0 Hz).
    min_freq_hz_x10: u16 = 450,
    max_freq_hz_x10: u16 = 650,
    /// Selected pump actuator path.
    pump_mode: PumpMode = .ulka_psm,
    /// BLDC tachometer pulses per revolution (typical 2 or 4 PPR).
    bldc_tach_ppr: u16 = 2,
    /// BLDC duty threshold (permille) above which tachometer motion is required.
    bldc_stall_duty_min: u16 = 150,
    /// BLDC stall timeout in microseconds with zero tach pulses while commanded.
    bldc_stall_timeout_us: u32 = 500_000,
};

/// Snapshot of zero-cross health returned by polling / ISR checks.
pub const ZeroCrossStatus = struct {
    locked: bool = false,
    missing: bool = false,
    freq_oor: bool = false,
    freq_hz_x10: u16 = 0,
    full_cycle_count: u32 = 0,
    half_cycle_phase: u1 = 0,
};

/// Immediate actuator command outputs applied on every zero-cross or control tick.
pub const ActuatorOutputs = struct {
    safety_relay_closed: bool = false,
    boiler_ssr_on: bool = false,
    ulka_triac_on: bool = false,
    solenoid_open: bool = false,
    bldc_pwm_permille: u16 = 0,
};

/// Integer full-cycle Bresenham / sigma-delta modulator.
///
/// Updates strictly on full-cycle boundaries (every 2 half-cycles on 60 Hz mains,
/// i.e. 16.667 ms) so both positive and negative AC half-cycles conduct together,
/// eliminating DC component on transformers/SSRs and matching ULKA half-wave timing.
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

    /// Advance by one complete AC full cycle. Returns true when output is ON for
    /// both half-cycles of this full cycle.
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

/// Optional 24 V BLDC pump PWM controller and tachometer stall monitor.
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

    /// Record a tachometer pulse edge from GPT/ICU capture ISR (O(1), zero heap).
    pub fn onTachPulseIsr(self: *BldcController, now_us: u32, cfg: AcConfig) void {
        if (self.has_tach_edge) {
            const dt = now_us -% self.last_tach_us;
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
        const ref_us = if (self.has_tach_edge and (self.last_tach_us -% self.command_active_since_us) < 0x8000_0000)
            self.last_tach_us
        else
            self.command_active_since_us;
        const elapsed = now_us -% ref_us;
        if (elapsed > cfg.bldc_stall_timeout_us) {
            self.rpm = 0;
            self.stalled = true;
        }
        return self.stalled;
    }
};

/// Combined zero-cross ISR handler and deterministic actuator engine.
pub const AcActuatorEngine = struct {
    cfg: AcConfig = .{},
    boiler_mod: FullCycleBresenham = .{},
    ulka_mod: FullCycleBresenham = .{},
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

    outputs: ActuatorOutputs = .{},

    pub fn init(cfg: AcConfig) AcActuatorEngine {
        return .{ .cfg = cfg };
    }

    /// Force every actuator immediately to hardware-safe de-energized state.
    pub fn forceSafeState(self: *AcActuatorEngine) ActuatorOutputs {
        self.boiler_mod.reset();
        self.ulka_mod.reset();
        self.bldc.setDuty(0, self.last_edge_us, self.cfg);
        self.outputs = .{
            .safety_relay_closed = false,
            .boiler_ssr_on = false,
            .ulka_triac_on = false,
            .solenoid_open = false,
            .bldc_pwm_permille = 0,
        };
        return self.outputs;
    }

    /// Update desired actuator setpoints from the control loop.
    /// `safe_allow` must be true and `relay_closed` must be true for any load to energize.
    pub fn setCommands(
        self: *AcActuatorEngine,
        now_us: u32,
        safe_allow: bool,
        relay_closed: bool,
        boiler_duty_permille: u16,
        pump_duty_permille: u16,
        solenoid_open: bool,
    ) ActuatorOutputs {
        if (!safe_allow or !relay_closed) {
            return self.forceSafeState();
        }
        self.boiler_mod.setDuty(boiler_duty_permille);
        self.outputs.safety_relay_closed = true;
        self.outputs.solenoid_open = solenoid_open;
        switch (self.cfg.pump_mode) {
            .ulka_psm => {
                self.ulka_mod.setDuty(pump_duty_permille);
                self.bldc.setDuty(0, now_us, self.cfg);
                self.outputs.bldc_pwm_permille = 0;
            },
            .bldc_pwm => {
                self.ulka_mod.setDuty(0);
                self.outputs.ulka_triac_on = false;
                self.bldc.setDuty(pump_duty_permille, now_us, self.cfg);
                self.outputs.bldc_pwm_permille = self.bldc.commanded_permille;
            },
        }
        return self.outputs;
    }

    /// H11AA1 zero-cross external IRQ handler (120 Hz on 60 Hz mains).
    /// Strictly O(1), zero heap, safe to invoke directly from Cortex-M33 ICU ISR.
    pub fn onZeroCrossIsr(self: *AcActuatorEngine, now_us: u32, safe_allow: bool) ActuatorOutputs {
        if (!self.has_edge) {
            self.has_edge = true;
            self.last_edge_us = now_us;
            self.missing = false;
            self.valid_edge_streak = 1;
            if (!safe_allow) return self.forceSafeState();
            return self.outputs;
        }

        const dt = now_us -% self.last_edge_us;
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

        if (self.valid_edge_streak < 4) {
            self.valid_edge_streak += 1;
        }

        // Update Bresenham modulators ONLY on full-cycle boundary (phase 0 -> 1 -> 0).
        if (self.half_cycle_phase == 0) {
            self.full_cycle_count +%= 1;
            const locked = self.valid_edge_streak >= 2;
            self.outputs.boiler_ssr_on = locked and self.boiler_mod.stepFullCycle();
            self.outputs.ulka_triac_on = switch (self.cfg.pump_mode) {
                .ulka_psm => locked and self.ulka_mod.stepFullCycle(),
                .bldc_pwm => false,
            };
        }
        self.half_cycle_phase ^= 1;
        return self.outputs;
    }

    /// Periodic poll (e.g., 100 Hz control tick) to detect missing AC zero-cross
    /// and optional BLDC tachometer stall.
    pub fn pollHealth(self: *AcActuatorEngine, now_us: u32) ZeroCrossStatus {
        if (!self.has_edge) {
            self.missing = now_us > self.cfg.missing_timeout_us;
        } else {
            const elapsed = now_us -% self.last_edge_us;
            self.missing = elapsed > self.cfg.missing_timeout_us;
        }
        if (self.missing) {
            self.valid_edge_streak = 0;
            _ = self.forceSafeState();
        }
        if (self.cfg.pump_mode == .bldc_pwm) {
            _ = self.bldc.poll(now_us, self.cfg);
        }
        return .{
            .locked = self.valid_edge_streak >= 2 and !self.missing and !self.freq_oor,
            .missing = self.missing,
            .freq_oor = self.freq_oor,
            .freq_hz_x10 = self.freq_hz_x10,
            .full_cycle_count = self.full_cycle_count,
            .half_cycle_phase = self.half_cycle_phase,
        };
    }
};

test "FullCycleBresenham hits exact average duty ratios" {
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
    b.setDuty(1000);
    try std.testing.expect(b.stepFullCycle());
}

test "AcActuatorEngine tracks 120 Hz zero-cross and fires full-cycle pairs" {
    var eng = AcActuatorEngine.init(.{});
    _ = eng.setCommands(0, true, true, 500, 300, true);

    var t_us: u32 = 0;
    var boiler_half_cycles_on: u32 = 0;
    var ulka_half_cycles_on: u32 = 0;
    var prev_boiler: bool = false;
    var prev_ulka: bool = false;

    // Run 204 half-cycles at 8333 us (60 Hz mains -> 102 full cycles).
    var edge: u32 = 0;
    while (edge < 204) : (edge += 1) {
        const out = eng.onZeroCrossIsr(t_us, true);
        if (edge >= 4) {
            if (out.boiler_ssr_on) boiler_half_cycles_on += 1;
            if (out.ulka_triac_on) ulka_half_cycles_on += 1;
            // After edge 4 (and every even edge), half_cycle_phase just flipped 1 -> 0,
            // so the output must match the positive half-cycle recorded on the prior edge.
            if (edge >= 5 and eng.half_cycle_phase == 0) {
                try std.testing.expectEqual(prev_boiler, out.boiler_ssr_on);
                try std.testing.expectEqual(prev_ulka, out.ulka_triac_on);
            }
        }
        prev_boiler = out.boiler_ssr_on;
        prev_ulka = out.ulka_triac_on;
        t_us += 8333;
    }

    const st = eng.pollHealth(t_us);
    try std.testing.expect(st.locked);
    try std.testing.expect(!st.missing);
    try std.testing.expect(!st.freq_oor);
    try std.testing.expect(st.freq_hz_x10 >= 595 and st.freq_hz_x10 <= 605);
    try std.testing.expectEqual(@as(u32, 0), boiler_half_cycles_on % 2);
    try std.testing.expectEqual(@as(u32, 0), ulka_half_cycles_on % 2);
    try std.testing.expectEqual(@as(u32, 100), boiler_half_cycles_on);
    try std.testing.expectEqual(@as(u32, 60), ulka_half_cycles_on);
}

test "AcActuatorEngine rejects glitches and faults on missing zero-cross" {
    var eng = AcActuatorEngine.init(.{});
    _ = eng.setCommands(0, true, true, 1000, 1000, true);
    _ = eng.onZeroCrossIsr(10_000, true);
    _ = eng.onZeroCrossIsr(18_333, true);
    // Ringing glitch 1 ms later must be ignored without corrupting phase or frequency.
    _ = eng.onZeroCrossIsr(19_333, true);
    _ = eng.onZeroCrossIsr(26_666, true);
    try std.testing.expect(eng.pollHealth(30_000).locked);

    // 40 ms gap exceeds 35 ms missing_timeout_us -> safe state forced.
    const lost = eng.pollHealth(70_000);
    try std.testing.expect(lost.missing);
    try std.testing.expect(!eng.outputs.boiler_ssr_on);
    try std.testing.expect(!eng.outputs.ulka_triac_on);
    try std.testing.expect(!eng.outputs.solenoid_open);
    try std.testing.expect(!eng.outputs.safety_relay_closed);
}

test "BLDC pump mode outputs PWM and detects tachometer stall" {
    var eng = AcActuatorEngine.init(.{
        .pump_mode = .bldc_pwm,
        .bldc_tach_ppr = 2,
        .bldc_stall_duty_min = 150,
        .bldc_stall_timeout_us = 200_000,
    });
    const out = eng.setCommands(1_000, true, true, 0, 500, true);
    try std.testing.expectEqual(@as(u16, 500), out.bldc_pwm_permille);
    try std.testing.expect(!out.ulka_triac_on);

    // Two tach pulses 10 ms apart at 2 PPR -> 3000 RPM.
    eng.bldc.onTachPulseIsr(10_000, eng.cfg);
    eng.bldc.onTachPulseIsr(20_000, eng.cfg);
    try std.testing.expectEqual(@as(u16, 3000), eng.bldc.rpm);
    try std.testing.expect(!eng.bldc.poll(100_000, eng.cfg));

    // No tach pulses for >200 ms -> stall detected.
    try std.testing.expect(eng.bldc.poll(250_000, eng.cfg));
    try std.testing.expectEqual(@as(u16, 0), eng.bldc.rpm);
}

test "AcActuatorEngine supports 50 Hz mains and rejects out-of-band frequency" {
    var eng = AcActuatorEngine.init(.{ .nominal_hz = 50 });
    _ = eng.setCommands(0, true, true, 500, 0, false);

    // 50 Hz mains = 10,000 us half-cycles -> locked at ~50.0 Hz.
    var t_us: u32 = 0;
    var i: u32 = 0;
    while (i < 6) : (i += 1) {
        _ = eng.onZeroCrossIsr(t_us, true);
        t_us += 10_000;
    }
    const ok = eng.pollHealth(t_us);
    try std.testing.expect(ok.locked);
    try std.testing.expectEqual(@as(u16, 500), ok.freq_hz_x10);

    // 30 Hz (16,667 us half-cycle) exceeds max_half_cycle_us -> freq_oor safe shutdown.
    _ = eng.onZeroCrossIsr(t_us + 16_667, true);
    try std.testing.expect(eng.freq_oor);
    try std.testing.expect(!eng.outputs.boiler_ssr_on);
    try std.testing.expect(!eng.outputs.safety_relay_closed);
}

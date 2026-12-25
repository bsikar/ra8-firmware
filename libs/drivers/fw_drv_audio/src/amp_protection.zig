//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Analog-stage thermal, over-current, short-circuit, and DC-offset protection
//! finite state machine for Portable (`2x OPA1622`, `±5.0V` / `±8.5V`) and
//! Desktop (`2x OPA1656 + 8x BUF634A`, `±8.5V` / `±12.0V`) headphone stages.
//!
//! Features deterministic cooldown auto-recovery for transient over-temperature
//! or over-current faults and a hard 3-trip lockout latch requiring explicit
//! manual reset once all live sensors verify safe.

const std = @import("std");
const amp_relays = @import("amp_relays.zig");
const mock = @import("mock.zig");

pub const Error = amp_relays.Error || error{
    StillUnsafeToReset,
    InvalidConfig,
};

pub const ProtectionState = enum(u8) {
    normal,
    thermal_foldback,
    cooling_down,
    locked_out,
};

pub const TripReason = enum(u8) {
    none,
    over_temperature,
    over_current,
    short_circuit,
    dc_offset,
    hardware_fault_pin,
};

pub const ProtectionAction = enum(u8) {
    none,
    foldback_portable,
    emergency_mute_off,
    auto_recover_ready,
    permanent_lockout,
};

pub const SensorSample = struct {
    now_ms: u64,
    /// Hot-zone board temperature (`TMP1075`) in millidegrees Celsius (e.g. 50000 = 50.0 C).
    board_temp_mc: i32 = 25_000,
    /// Measured peak amplifier leg output current in milliamps.
    leg_current_ma: u16 = 0,
    /// Measured absolute output DC offset in millivolts.
    dc_offset_mv: u16 = 0,
    /// Live hardware `AUDIO_FAULT_N` asserted state (`true` = fault active).
    hw_fault_active: bool = false,
    /// Live hardware `AUDIO_THERM_ALERT_N` asserted state (`true` = hot alert active).
    hw_therm_alert: bool = false,
    /// Current amplifier stage mode.
    mode: amp_relays.AmpMode = .off,
};

pub const ProtectionConfig = struct {
    /// Desktop thermal foldback threshold (`50.0 C` per Rev 1.1 thermal model).
    foldback_temp_mc: i32 = 50_000,
    /// Hysteresis release temperature below which thermal foldback clears (`46.0 C`).
    foldback_clear_temp_mc: i32 = 46_000,
    /// Critical thermal shutdown threshold (`60.0 C`).
    shutdown_temp_mc: i32 = 60_000,
    /// Portable `OPA1622` linear output over-current threshold (mA).
    portable_oc_ma: u16 = 140,
    /// Desktop `2x BUF634A` per-leg over-current threshold (mA).
    desktop_oc_ma: u16 = 480,
    /// Hard output short-circuit current threshold (mA).
    short_circuit_ma: u16 = 750,
    /// Absolute output DC offset threshold protecting IEM/headphone coils (mV).
    dc_offset_trip_mv: u16 = 45,
    /// Mandatory cooldown duration before auto-recovery is permitted (ms).
    cooldown_ms: u32 = 3_000,
    /// Trip count within `trip_window_ms` that engages the lockout latch.
    max_trips_before_lockout: u8 = 3,
    /// Continuous healthy operating duration after which the trip counter resets (ms).
    trip_window_ms: u32 = 60_000,

    pub fn validate(self: ProtectionConfig) Error!void {
        if (self.foldback_clear_temp_mc >= self.foldback_temp_mc) return error.InvalidConfig;
        if (self.foldback_temp_mc >= self.shutdown_temp_mc) return error.InvalidConfig;
        if (self.portable_oc_ma == 0 or self.desktop_oc_ma == 0) return error.InvalidConfig;
        if (self.short_circuit_ma <= self.desktop_oc_ma) return error.InvalidConfig;
        if (self.dc_offset_trip_mv == 0 or self.cooldown_ms == 0) return error.InvalidConfig;
        if (self.max_trips_before_lockout == 0) return error.InvalidConfig;
    }
};

pub const AmpProtectionFsm = struct {
    cfg: ProtectionConfig,
    state: ProtectionState = .normal,
    last_trip_reason: TripReason = .none,
    trip_count: u8 = 0,
    total_trips: u32 = 0,
    cooldown_until_ms: u64 = 0,
    healthy_since_ms: u64 = 0,
    last_temp_mc: i32 = 25_000,

    pub fn init(cfg: ProtectionConfig) Error!AmpProtectionFsm {
        try cfg.validate();
        return .{ .cfg = cfg };
    }

    pub fn isLockedOut(self: *const AmpProtectionFsm) bool {
        return self.state == .locked_out;
    }

    pub fn allowsDesktopHv(self: *const AmpProtectionFsm) bool {
        return self.state == .normal;
    }

    /// Evaluates live analog telemetry and advances the protection FSM.
    pub fn step(self: *AmpProtectionFsm, s: SensorSample) ProtectionAction {
        self.last_temp_mc = s.board_temp_mc;

        if (self.state == .locked_out) {
            return .permanent_lockout;
        }

        // Priority 1: Hard shutdown triggers (short-circuit, DC offset, HW fault, critical temp, OC).
        if (self.detectHardTrip(s)) |reason| {
            return self.recordTrip(reason, s.now_ms);
        }

        // Priority 2: Handle active cooldown auto-recovery once sensors return safe.
        if (self.state == .cooling_down) {
            if (s.board_temp_mc <= self.cfg.foldback_clear_temp_mc and
                !s.hw_therm_alert and
                s.now_ms >= self.cooldown_until_ms)
            {
                self.state = .normal;
                self.healthy_since_ms = s.now_ms;
                return .auto_recover_ready;
            }
            return .none;
        }

        // Priority 3: Thermal foldback hysteresis for Desktop HV stages.
        const hot_foldback = s.hw_therm_alert or s.board_temp_mc >= self.cfg.foldback_temp_mc;
        if (hot_foldback) {
            const was_normal = self.state == .normal;
            self.state = .thermal_foldback;
            if (s.mode.isDesktopHv() or was_normal) {
                return .foldback_portable;
            }
            return .none;
        }

        if (self.state == .thermal_foldback) {
            if (s.board_temp_mc <= self.cfg.foldback_clear_temp_mc and !s.hw_therm_alert) {
                self.state = .normal;
                self.healthy_since_ms = s.now_ms;
                return .auto_recover_ready;
            }
            return .none;
        }

        // Priority 4: Clear accumulated trip streak after sustained healthy runtime.
        if (self.trip_count > 0) {
            if (self.healthy_since_ms == 0) {
                self.healthy_since_ms = s.now_ms;
            } else if ((s.now_ms -% self.healthy_since_ms) >= self.cfg.trip_window_ms) {
                self.trip_count = 0;
                self.healthy_since_ms = s.now_ms;
            }
        }
        return .none;
    }

    /// Evaluates `sample` and applies the resulting protection action directly
    /// onto `AmpRelays` (emergency safe-off, thermal foldback, or fault clear).
    pub fn applyToRelays(
        self: *AmpProtectionFsm,
        relays: *amp_relays.AmpRelays,
        sample: SensorSample,
        safety_inputs: amp_relays.SafetyInputs,
    ) Error!ProtectionAction {
        const action = self.step(sample);
        switch (action) {
            .emergency_mute_off, .permanent_lockout => {
                const fk: amp_relays.FaultKind = switch (self.last_trip_reason) {
                    .over_temperature => .thermal_trip,
                    else => .dc_ocp_hardware,
                };
                relays.emergencySafeOff(fk);
            },
            .foldback_portable => {
                if (relays.desk_rail_active) {
                    try relays.foldbackToPortable(safety_inputs);
                }
            },
            .auto_recover_ready => {
                if (relays.fault != .none) {
                    relays.clearFault() catch {};
                }
            },
            .none => {},
        }
        return action;
    }

    /// Explicitly clears `.locked_out` or `.cooling_down` only after live
    /// sensors verify completely safe.
    pub fn manualReset(self: *AmpProtectionFsm, sample: SensorSample) Error!void {
        if (self.detectHardTrip(sample) != null) return error.StillUnsafeToReset;
        if (sample.hw_therm_alert or sample.board_temp_mc > self.cfg.foldback_clear_temp_mc) {
            return error.StillUnsafeToReset;
        }
        self.state = .normal;
        self.trip_count = 0;
        self.last_trip_reason = .none;
        self.cooldown_until_ms = 0;
        self.healthy_since_ms = sample.now_ms;
    }

    fn detectHardTrip(self: *const AmpProtectionFsm, s: SensorSample) ?TripReason {
        if (s.leg_current_ma >= self.cfg.short_circuit_ma) return .short_circuit;
        if (s.dc_offset_mv >= self.cfg.dc_offset_trip_mv) return .dc_offset;
        if (s.hw_fault_active) return .hardware_fault_pin;
        if (s.board_temp_mc >= self.cfg.shutdown_temp_mc) return .over_temperature;
        const oc_limit: u16 = switch (s.mode) {
            .off => self.cfg.short_circuit_ma,
            .portable => self.cfg.portable_oc_ma,
            .desktop_8v5, .desktop_12v0 => self.cfg.desktop_oc_ma,
        };
        if (s.leg_current_ma >= oc_limit) return .over_current;
        return null;
    }

    fn recordTrip(self: *AmpProtectionFsm, reason: TripReason, now_ms: u64) ProtectionAction {
        self.last_trip_reason = reason;
        self.healthy_since_ms = 0;
        if (self.state != .cooling_down) {
            if (self.trip_count < 255) self.trip_count += 1;
            self.total_trips += 1;
        }
        if (self.trip_count >= self.cfg.max_trips_before_lockout) {
            self.state = .locked_out;
            return .permanent_lockout;
        }
        self.state = .cooling_down;
        self.cooldown_until_ms = now_ms + self.cfg.cooldown_ms;
        return .emergency_mute_off;
    }
};

test "AmpProtectionFsm enforces thermal foldback hysteresis and cooldown auto-recovery" {
    try std.testing.expectError(error.InvalidConfig, AmpProtectionFsm.init(.{ .foldback_clear_temp_mc = 55_000 }));
    try std.testing.expectError(error.InvalidConfig, AmpProtectionFsm.init(.{ .max_trips_before_lockout = 0 }));

    var fsm = try AmpProtectionFsm.init(.{ .cooldown_ms = 2_000, .trip_window_ms = 10_000 });

    // 51 C on Desktop ±12V triggers thermal foldback (not a hard lockout trip).
    try std.testing.expectEqual(
        ProtectionAction.foldback_portable,
        fsm.step(.{ .now_ms = 100, .board_temp_mc = 51_000, .mode = .desktop_12v0 }),
    );
    try std.testing.expectEqual(ProtectionState.thermal_foldback, fsm.state);
    try std.testing.expect(!fsm.allowsDesktopHv());

    // 48 C stays in foldback (hysteresis band 46..50 C); 45 C recovers cleanly.
    try std.testing.expectEqual(
        ProtectionAction.none,
        fsm.step(.{ .now_ms = 200, .board_temp_mc = 48_000, .mode = .portable }),
    );
    try std.testing.expectEqual(
        ProtectionAction.auto_recover_ready,
        fsm.step(.{ .now_ms = 300, .board_temp_mc = 45_000, .mode = .portable }),
    );
    try std.testing.expectEqual(ProtectionState.normal, fsm.state);
    try std.testing.expect(fsm.allowsDesktopHv());
}

test "AmpProtectionFsm enforces 3-trip lockout latch, cooldown recovery, and safe manual reset" {
    var fsm = try AmpProtectionFsm.init(.{
        .cooldown_ms = 1_000,
        .max_trips_before_lockout = 3,
        .trip_window_ms = 30_000,
    });

    // Trip 1: Portable over-current (150 mA > 140 mA) -> emergency_mute_off + cooldown.
    try std.testing.expectEqual(
        ProtectionAction.emergency_mute_off,
        fsm.step(.{ .now_ms = 1_000, .leg_current_ma = 150, .mode = .portable }),
    );
    try std.testing.expectEqual(@as(u8, 1), fsm.trip_count);
    try std.testing.expectEqual(TripReason.over_current, fsm.last_trip_reason);

    // Still cooling down at t=1500 -> none; recovers at t=2000.
    try std.testing.expectEqual(ProtectionAction.none, fsm.step(.{ .now_ms = 1_500, .mode = .off }));
    try std.testing.expectEqual(ProtectionAction.auto_recover_ready, fsm.step(.{ .now_ms = 2_000, .mode = .off }));

    // Trip 2: DC offset (50 mV >= 45 mV) -> emergency_mute_off, recovers at t=3500.
    try std.testing.expectEqual(
        ProtectionAction.emergency_mute_off,
        fsm.step(.{ .now_ms = 2_500, .dc_offset_mv = 50, .mode = .desktop_12v0 }),
    );
    try std.testing.expectEqual(@as(u8, 2), fsm.trip_count);
    try std.testing.expectEqual(ProtectionAction.auto_recover_ready, fsm.step(.{ .now_ms = 3_500, .mode = .off }));

    // Trip 3: Hard short-circuit (800 mA) -> PERMANENT 3-trip lockout latch!
    try std.testing.expectEqual(
        ProtectionAction.permanent_lockout,
        fsm.step(.{ .now_ms = 4_000, .leg_current_ma = 800, .mode = .desktop_12v0 }),
    );
    try std.testing.expect(fsm.isLockedOut());
    try std.testing.expectEqual(@as(u8, 3), fsm.trip_count);
    try std.testing.expectEqual(TripReason.short_circuit, fsm.last_trip_reason);

    // Even after cooldown elapses, lockout stays latched until explicit manualReset.
    try std.testing.expectEqual(ProtectionAction.permanent_lockout, fsm.step(.{ .now_ms = 100_000, .mode = .off }));
    try std.testing.expectError(
        error.StillUnsafeToReset,
        fsm.manualReset(.{ .now_ms = 100_100, .board_temp_mc = 52_000 }),
    );
    try fsm.manualReset(.{ .now_ms = 100_200, .board_temp_mc = 30_000 });
    try std.testing.expect(!fsm.isLockedOut());
    try std.testing.expectEqual(@as(u8, 0), fsm.trip_count);
}

test "AmpProtectionFsm sustained healthy runtime resets transient trip count and integrates with AmpRelays" {
    var clk = mock.MockClock{};
    var mute_n = mock.MockGpioPin{};
    var out_sel = mock.MockGpioPin{};
    var aux_en = mock.MockGpioPin{};
    var aux_pg = mock.MockGpioPin{ .level = true };
    var desk_en = mock.MockGpioPin{};
    var rail_sel = mock.MockGpioPin{};
    var gain_sel = mock.MockGpioPin{};
    var det35_n = mock.MockGpioPin{ .level = true };
    var det44_n = mock.MockGpioPin{ .level = false };
    var fault_n = mock.MockGpioPin{ .level = true };
    var therm_n = mock.MockGpioPin{ .level = true };

    var relays = try amp_relays.AmpRelays.init(.{
        .mute_relay_n = mute_n.pin(),
        .out_sel = out_sel.pin(),
        .aux_en = aux_en.pin(),
        .aux_pg = aux_pg.pin(),
        .desk_en = desk_en.pin(),
        .hp_rail_sel = rail_sel.pin(),
        .gain_sel = gain_sel.pin(),
        .jack_det_35_n = det35_n.pin(),
        .jack_det_44_n = det44_n.pin(),
        .fault_n = fault_n.pin(),
        .therm_alert_n = therm_n.pin(),
    }, clk.clock(), .{});

    try relays.transition(
        .{ .jack = .bal_4_4mm, .mode = .desktop_12v0 },
        .{ .pd_desktop_capable = true },
    );

    var fsm = try AmpProtectionFsm.init(.{ .cooldown_ms = 1_000, .trip_window_ms = 5_000 });
    // Over-temp 52 C triggers controlled thermal foldback onto AmpRelays.
    const a1 = try fsm.applyToRelays(
        &relays,
        .{ .now_ms = 100, .board_temp_mc = 52_000, .mode = relays.mode },
        .{ .pd_desktop_capable = true },
    );
    try std.testing.expectEqual(ProtectionAction.foldback_portable, a1);
    try std.testing.expectEqual(amp_relays.AmpMode.portable, relays.mode);
    try std.testing.expect(!desk_en.level);

    // Transient OC trip kills relays, then cools down and auto-clears fault.
    const a2 = try fsm.applyToRelays(
        &relays,
        .{ .now_ms = 200, .board_temp_mc = 35_000, .leg_current_ma = 200, .mode = relays.mode },
        .{},
    );
    try std.testing.expectEqual(ProtectionAction.emergency_mute_off, a2);
    try std.testing.expectEqual(amp_relays.AmpMode.off, relays.mode);
    try std.testing.expect(!mute_n.level);

    const a3 = try fsm.applyToRelays(
        &relays,
        .{ .now_ms = 1_300, .board_temp_mc = 35_000, .mode = .off },
        .{},
    );
    try std.testing.expectEqual(ProtectionAction.auto_recover_ready, a3);
    try std.testing.expectEqual(amp_relays.FaultKind.none, relays.fault);

    // Sustained healthy window >= 5000 ms resets trip_count back to 0.
    _ = fsm.step(.{ .now_ms = 6_400, .board_temp_mc = 35_000, .mode = .off });
    try std.testing.expectEqual(@as(u8, 0), fsm.trip_count);
}

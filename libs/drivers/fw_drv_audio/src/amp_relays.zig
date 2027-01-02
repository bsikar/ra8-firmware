//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Safety-critical break-before-make headphone relay and amplifier rail state
//! machine for the `ereader` hybrid audio output stage:
//! - Omron `K404`/`K405` output selector (`AUDIO_OUT_SEL`: LOW = `3.5 mm` SE
//!   J401, HIGH = `4.4 mm` BAL J402) and anti-pop mute relay (`AUDIO_MUTE_RELAY_N`).
//! - Portable IEM stage (`2x OPA1622`, `±5.0V` quiet rails via `AUDIO_AUX_EN` /
//!   `AUDIO_AUX_PG`) and Desktop Balanced stage (`2x OPA1656 + 8x BUF634A`,
//!   `LT8582` `±8.5V` low-Z / `±12.0V` high-Z via `AUDIO_DESK_EN` /
//!   `AUDIO_HP_RAIL_SEL`).
//!
//! Enforced hardware safety invariants:
//! 1. Always boots into safe-off muted state (`AUDIO_MUTE_RELAY_N = LOW`).
//! 2. Mute-before-switch with settle delays before every relay or rail change.
//! 3. Break-before-make: HV desktop rail disables and discharges before any
//!    `K404`/`K405` switch or mode change.
//! 4. High-voltage rail lockout on `3.5 mm` SE earbuds (refuses `±8.5V` and
//!    `±12.0V` on SE output or whenever a `3.5 mm` plug is detected).
//! 5. Immediate safe-off and latched fault on `AUDIO_FAULT_N` (DC-offset/OCP),
//!    `AUDIO_THERM_ALERT_N` / software thermal trip, `AUDIO_AUX_PG` timeout,
//!    moisture detection, or hot-unplug.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const Error = bus.GpioError || error{
    HighVoltageLockoutOnSe,
    SeEarbudPresentLockout,
    JackNotDetected,
    PdRequiredForDesktop12v,
    MoistureLockout,
    FaultLatched,
    ThermalTripActive,
    AuxPowerGoodTimeout,
    InvalidTiming,
    InvalidCombination,
};

pub const OutputJack = enum(u8) {
    none,
    /// 3.5 mm single-ended TRRS jack J401 (`AUDIO_OUT_SEL = LOW`).
    se_3_5mm,
    /// 4.4 mm Pentaconn balanced jack J402 (`AUDIO_OUT_SEL = HIGH`).
    bal_4_4mm,
};

pub const AmpMode = enum(u8) {
    off,
    /// Portable ultra-quiet stage (`2x OPA1622`, `±5.0V` LT3045/LT3094 quiet rails).
    portable,
    /// Desktop balanced low-Z stage (`2x OPA1656 + 8x BUF634A`, `±8.5V` LT8582).
    desktop_8v5,
    /// Desktop balanced high-Z stage (`2x OPA1656 + 8x BUF634A`, `±12.0V` LT8582).
    desktop_12v0,

    pub fn isDesktopHv(self: AmpMode) bool {
        return self == .desktop_8v5 or self == .desktop_12v0;
    }

    pub fn railMillivolts(self: AmpMode) u16 {
        return switch (self) {
            .off => 0,
            .portable => 5_000,
            .desktop_8v5 => 8_500,
            .desktop_12v0 => 12_000,
        };
    }
};

pub const Gain = enum(u1) {
    low = 0,
    high = 1,
};

pub const FaultKind = enum(u8) {
    none,
    dc_ocp_hardware,
    thermal_trip,
    aux_pg_timeout,
    moisture_detected,
    io_failure,
};

/// Optional callback invoked before hardware mute engages and after unmute
/// completes so the upstream DAC (`Es9039q2m`) can soft-mute synchronously.
pub const SoftMuteHook = struct {
    ptr: *anyopaque,
    setMuted: *const fn (ptr: *anyopaque, muted: bool) void,

    pub fn call(self: SoftMuteHook, muted: bool) void {
        self.setMuted(self.ptr, muted);
    }
};

pub const Pins = struct {
    /// `AUDIO_MUTE_RELAY_N`: active-low mute (`false` = MUTED/safe, `true` = UNMUTED).
    mute_relay_n: bus.GpioPin,
    /// `AUDIO_OUT_SEL`: Omron `K404`/`K405` (`false` = 3.5 mm SE, `true` = 4.4 mm BAL).
    out_sel: bus.GpioPin,
    /// `AUDIO_AUX_EN`: Portable `2x OPA1622` quiet rails (`±5.0V`) & DAC AVCC enable.
    aux_en: bus.GpioPin,
    /// `AUDIO_AUX_PG`: Active-high power-good feedback for quiet audio rails.
    aux_pg: bus.GpioPin,
    /// `AUDIO_DESK_EN`: Desktop `LT8582` HV rail & `2x OPA1656 + 8x BUF634A` enable.
    desk_en: bus.GpioPin,
    /// `AUDIO_HP_RAIL_SEL`: `false` = `±8.5V` low-Z, `true` = `±12.0V` high-Z.
    hp_rail_sel: bus.GpioPin,
    /// `AUDIO_GAIN_SEL`: Headphone amplifier gain stage select.
    gain_sel: bus.GpioPin,
    /// `HP_JACK_DET_35_N`: Active-low 3.5 mm SE jack detect.
    jack_det_35_n: bus.GpioPin,
    /// `HP_JACK_DET_44_N`: Active-low 4.4 mm balanced jack detect.
    jack_det_44_n: bus.GpioPin,
    /// `AUDIO_FAULT_N`: Active-low DC-offset / OCP hardware fault input.
    fault_n: bus.GpioPin,
    /// `AUDIO_THERM_ALERT_N`: Active-low TMP1075 hot-zone thermal alert input.
    therm_alert_n: bus.GpioPin,
};

pub const PolicyConfig = struct {
    mute_settle_ms: u32 = 25,
    rail_discharge_ms: u32 = 60,
    relay_settle_ms: u32 = 15,
    rail_settle_ms: u32 = 30,
    aux_pg_timeout_ms: u32 = 100,
    require_jack_detect: bool = true,
    lockout_desktop_if_se_plugged: bool = true,
    require_pd_for_desktop_12v: bool = true,
    soft_mute: ?SoftMuteHook = null,
};

pub const SafetyInputs = struct {
    /// True when USB-C PD (`TPS25751S`) has an active >= 20 W / 15 V+ contract.
    pd_desktop_capable: bool = false,
    /// True when `JACK35_MOIST_ADC` detects liquid in the 3.5 mm jack.
    moisture_35: bool = false,
    /// True when `JACK44_MOIST_ADC` detects liquid in the 4.4 mm jack.
    moisture_44: bool = false,
    /// True when firmware thermal policy (`TMP1075`) has reached hot foldback/trip.
    sw_thermal_trip: bool = false,
};

pub const TransitionRequest = struct {
    jack: OutputJack,
    mode: AmpMode,
    gain: Gain = .low,
    keep_muted: bool = false,
};

pub const StateSnapshot = struct {
    jack: OutputJack,
    mode: AmpMode,
    gain: Gain,
    muted: bool,
    fault: FaultKind,
    aux_rail_active: bool,
    desk_rail_active: bool,
    rail_mv: u16,
};

pub const SafetyPollResult = enum(u8) {
    ok,
    fault_shutdown,
    thermal_shutdown,
    moisture_shutdown,
    jack_unplugged_shutdown,
};

pub const AmpRelays = struct {
    pins: Pins,
    clock: bus.Clock,
    policy: PolicyConfig,
    jack: OutputJack = .none,
    mode: AmpMode = .off,
    gain: Gain = .low,
    muted: bool = true,
    fault: FaultKind = .none,
    aux_rail_active: bool = false,
    desk_rail_active: bool = false,

    pub fn init(pins: Pins, clock: bus.Clock, policy: PolicyConfig) Error!AmpRelays {
        if (policy.mute_settle_ms == 0 or
            policy.rail_discharge_ms == 0 or
            policy.relay_settle_ms == 0 or
            policy.rail_settle_ms == 0 or
            policy.aux_pg_timeout_ms == 0)
        {
            return error.InvalidTiming;
        }
        var self = AmpRelays{
            .pins = pins,
            .clock = clock,
            .policy = policy,
        };
        try self.driveSafeOffStrict();
        return self;
    }

    pub fn snapshot(self: *const AmpRelays) StateSnapshot {
        return .{
            .jack = self.jack,
            .mode = self.mode,
            .gain = self.gain,
            .muted = self.muted,
            .fault = self.fault,
            .aux_rail_active = self.aux_rail_active,
            .desk_rail_active = self.desk_rail_active,
            .rail_mv = self.mode.railMillivolts(),
        };
    }

    pub fn isSeJackPresent(self: *const AmpRelays) Error!bool {
        return !(try self.pins.jack_det_35_n.readBool());
    }

    pub fn isBalJackPresent(self: *const AmpRelays) Error!bool {
        return !(try self.pins.jack_det_44_n.readBool());
    }

    pub fn isHardwareFaultActive(self: *const AmpRelays) Error!bool {
        return !(try self.pins.fault_n.readBool());
    }

    pub fn isThermalAlertActive(self: *const AmpRelays) Error!bool {
        return !(try self.pins.therm_alert_n.readBool());
    }

    /// Executes a full safety-validated break-before-make transition.
    pub fn transition(self: *AmpRelays, req: TransitionRequest, inputs: SafetyInputs) Error!void {
        if (req.mode == .off) {
            try self.safeOff();
            return;
        }
        if (req.jack == .none) return error.InvalidCombination;
        if (self.fault != .none) return error.FaultLatched;

        if (try self.isHardwareFaultActive()) {
            self.emergencySafeOff(.dc_ocp_hardware);
            return error.FaultLatched;
        }
        const therm_hot = (try self.isThermalAlertActive()) or inputs.sw_thermal_trip;
        if (therm_hot and req.mode.isDesktopHv()) {
            if (self.desk_rail_active) self.emergencySafeOff(.thermal_trip);
            return error.ThermalTripActive;
        }

        if ((req.jack == .se_3_5mm and inputs.moisture_35) or
            (req.jack == .bal_4_4mm and inputs.moisture_44))
        {
            if (self.mode != .off) self.emergencySafeOff(.moisture_detected);
            return error.MoistureLockout;
        }

        const se_present = try self.isSeJackPresent();
        const bal_present = try self.isBalJackPresent();

        if (req.mode.isDesktopHv()) {
            if (req.jack != .bal_4_4mm) return error.HighVoltageLockoutOnSe;
            if (self.policy.lockout_desktop_if_se_plugged and se_present) {
                return error.SeEarbudPresentLockout;
            }
            if (self.policy.require_jack_detect and !bal_present) {
                return error.JackNotDetected;
            }
            if (req.mode == .desktop_12v0 and
                self.policy.require_pd_for_desktop_12v and
                !inputs.pd_desktop_capable)
            {
                return error.PdRequiredForDesktop12v;
            }
        } else {
            if (self.policy.require_jack_detect) {
                if (req.jack == .se_3_5mm and !se_present) return error.JackNotDetected;
                if (req.jack == .bal_4_4mm and !bal_present) return error.JackNotDetected;
            }
        }

        self.executeBreakBeforeMake(req, inputs) catch |err| {
            if (self.fault == .none) self.emergencySafeOff(.io_failure);
            return err;
        };
    }

    /// Click-free mute/unmute without changing rails or output relays.
    pub fn setMuted(self: *AmpRelays, muted: bool) Error!void {
        if (!muted) {
            if (self.fault != .none) return error.FaultLatched;
            if (self.mode == .off) return error.InvalidCombination;
            if (try self.isHardwareFaultActive()) {
                self.emergencySafeOff(.dc_ocp_hardware);
                return error.FaultLatched;
            }
            if (self.desk_rail_active and (try self.isThermalAlertActive())) {
                self.emergencySafeOff(.thermal_trip);
                return error.ThermalTripActive;
            }
            try self.pins.mute_relay_n.setHigh();
            self.muted = false;
            if (self.policy.soft_mute) |hook| hook.call(false);
        } else {
            if (self.policy.soft_mute) |hook| hook.call(true);
            try self.pins.mute_relay_n.setLow();
            self.muted = true;
            self.clock.delayMs(self.policy.mute_settle_ms);
        }
    }

    /// Controlled thermal foldback from Desktop HV (`±8.5V`/`±12.0V`) down to
    /// Portable quiet mode (`±5.0V`) on the current jack with full mute-first
    /// and rail-discharge sequencing.
    pub fn foldbackToPortable(self: *AmpRelays, inputs: SafetyInputs) Error!void {
        if (self.fault != .none) return error.FaultLatched;
        if (try self.isHardwareFaultActive()) {
            self.emergencySafeOff(.dc_ocp_hardware);
            return error.FaultLatched;
        }
        if (self.mode == .off or self.jack == .none) return;
        const target_jack = self.jack;
        const preserve_unmuted = !self.muted;
        self.executeBreakBeforeMake(
            .{
                .jack = target_jack,
                .mode = .portable,
                .gain = .low,
                .keep_muted = !preserve_unmuted,
            },
            inputs,
        ) catch |err| {
            if (self.fault == .none) self.emergencySafeOff(.io_failure);
            return err;
        };
    }

    /// Polls live fault, thermal, moisture, and jack-detect signals and forces
    /// immediate safe-off whenever a safety violation occurs.
    pub fn pollSafety(self: *AmpRelays, inputs: SafetyInputs) Error!SafetyPollResult {
        if (try self.isHardwareFaultActive()) {
            self.emergencySafeOff(.dc_ocp_hardware);
            return .fault_shutdown;
        }

        const therm_hot = (try self.isThermalAlertActive()) or inputs.sw_thermal_trip;
        if (therm_hot and self.desk_rail_active) {
            self.emergencySafeOff(.thermal_trip);
            return .thermal_shutdown;
        }

        if ((self.jack == .se_3_5mm and inputs.moisture_35) or
            (self.jack == .bal_4_4mm and inputs.moisture_44))
        {
            self.emergencySafeOff(.moisture_detected);
            return .moisture_shutdown;
        }

        if (self.mode != .off and self.policy.require_jack_detect) {
            const active_present = switch (self.jack) {
                .se_3_5mm => try self.isSeJackPresent(),
                .bal_4_4mm => try self.isBalJackPresent(),
                .none => false,
            };
            if (!active_present) {
                try self.safeOff();
                return .jack_unplugged_shutdown;
            }
            if (self.desk_rail_active and self.policy.lockout_desktop_if_se_plugged) {
                if (try self.isSeJackPresent()) {
                    try self.safeOff();
                    return .jack_unplugged_shutdown;
                }
            }
        }
        return .ok;
    }

    /// Cleanly mutes, discharges active rails, and powers down without latching
    /// a fault.
    pub fn safeOff(self: *AmpRelays) Error!void {
        if (self.policy.soft_mute) |hook| hook.call(true);
        try self.pins.mute_relay_n.setLow();
        if (!self.muted) {
            self.muted = true;
            self.clock.delayMs(self.policy.mute_settle_ms);
        }
        const had_desk = self.desk_rail_active;
        try self.pins.desk_en.setLow();
        try self.pins.hp_rail_sel.setLow();
        self.desk_rail_active = false;
        if (had_desk) self.clock.delayMs(self.policy.rail_discharge_ms);

        try self.pins.aux_en.setLow();
        self.aux_rail_active = false;
        try self.pins.out_sel.setLow();
        try self.pins.gain_sel.setLow();
        self.clock.delayMs(self.policy.relay_settle_ms);

        self.jack = .none;
        self.mode = .off;
        self.gain = .low;
        self.muted = true;
    }

    /// Immediate best-effort fault shutdown: mutes first, kills Desktop HV and
    /// quiet rails, resets relays to safe default, and latches `reason`.
    pub fn emergencySafeOff(self: *AmpRelays, reason: FaultKind) void {
        if (self.policy.soft_mute) |hook| hook.call(true);
        self.pins.mute_relay_n.setLow() catch {};
        self.pins.desk_en.setLow() catch {};
        self.pins.hp_rail_sel.setLow() catch {};
        self.pins.aux_en.setLow() catch {};
        self.pins.out_sel.setLow() catch {};
        self.pins.gain_sel.setLow() catch {};
        self.muted = true;
        self.desk_rail_active = false;
        self.aux_rail_active = false;
        self.jack = .none;
        self.mode = .off;
        self.gain = .low;
        self.fault = reason;
    }

    /// Clears a latched fault only after hardware fault and thermal alert pins
    /// have both returned to their healthy (deasserted HIGH) state.
    pub fn clearFault(self: *AmpRelays) Error!void {
        if (try self.isHardwareFaultActive()) return error.FaultLatched;
        if (try self.isThermalAlertActive()) return error.ThermalTripActive;
        self.fault = .none;
    }

    fn driveSafeOffStrict(self: *AmpRelays) Error!void {
        if (self.policy.soft_mute) |hook| hook.call(true);
        try self.pins.mute_relay_n.setLow();
        try self.pins.desk_en.setLow();
        try self.pins.hp_rail_sel.setLow();
        try self.pins.aux_en.setLow();
        try self.pins.out_sel.setLow();
        try self.pins.gain_sel.setLow();
        self.muted = true;
        self.desk_rail_active = false;
        self.aux_rail_active = false;
        self.jack = .none;
        self.mode = .off;
        self.gain = .low;
    }

    fn executeBreakBeforeMake(self: *AmpRelays, req: TransitionRequest, inputs: SafetyInputs) Error!void {
        // 1. Mute BEFORE any rail or relay transition.
        if (self.policy.soft_mute) |hook| hook.call(true);
        try self.pins.mute_relay_n.setLow();
        self.muted = true;
        self.clock.delayMs(self.policy.mute_settle_ms);

        // 2. Break HV rail and wait for capacitor discharge before touching K404/K405.
        const need_break_desk = self.desk_rail_active;
        try self.pins.desk_en.setLow();
        try self.pins.hp_rail_sel.setLow();
        self.desk_rail_active = false;
        if (need_break_desk) {
            self.clock.delayMs(self.policy.rail_discharge_ms);
        }

        // 3. Switch Omron K404/K405 output selector and gain relay, then settle.
        try self.pins.out_sel.writeBool(req.jack == .bal_4_4mm);
        try self.pins.gain_sel.writeBool(req.gain == .high);
        self.clock.delayMs(self.policy.relay_settle_ms);

        // 4. Make quiet audio rails (`AUDIO_AUX_EN`) and verify `AUDIO_AUX_PG`.
        try self.pins.aux_en.setHigh();
        const pg_start = self.clock.nowMs();
        while (!(try self.pins.aux_pg.readBool())) {
            if (self.clock.elapsedMs(pg_start) >= self.policy.aux_pg_timeout_ms) {
                self.emergencySafeOff(.aux_pg_timeout);
                return error.AuxPowerGoodTimeout;
            }
            self.clock.delayMs(1);
        }
        self.aux_rail_active = true;

        // 5. Make Desktop HV rails ONLY after K404/K405 settled on 4.4 mm BAL.
        if (req.mode.isDesktopHv()) {
            if (req.jack != .bal_4_4mm) {
                self.emergencySafeOff(.none);
                return error.HighVoltageLockoutOnSe;
            }
            if (try self.isHardwareFaultActive()) {
                self.emergencySafeOff(.dc_ocp_hardware);
                return error.FaultLatched;
            }
            if ((try self.isThermalAlertActive()) or inputs.sw_thermal_trip) {
                self.emergencySafeOff(.thermal_trip);
                return error.ThermalTripActive;
            }
            try self.pins.hp_rail_sel.writeBool(req.mode == .desktop_12v0);
            try self.pins.desk_en.setHigh();
            self.desk_rail_active = true;
        }
        self.clock.delayMs(self.policy.rail_settle_ms);

        // 6. Final pre-unmute safety verification.
        if (try self.isHardwareFaultActive()) {
            self.emergencySafeOff(.dc_ocp_hardware);
            return error.FaultLatched;
        }
        if (self.desk_rail_active and ((try self.isThermalAlertActive()) or inputs.sw_thermal_trip)) {
            self.emergencySafeOff(.thermal_trip);
            return error.ThermalTripActive;
        }

        self.jack = req.jack;
        self.mode = req.mode;
        self.gain = req.gain;

        // 7. Unmute LAST once all relays and rails have settled cleanly.
        if (!req.keep_muted) {
            try self.pins.mute_relay_n.setHigh();
            self.muted = false;
            if (self.policy.soft_mute) |hook| hook.call(false);
        }
    }
};

const TestRig = struct {
    const id_mute: u8 = 1;
    const id_out_sel: u8 = 2;
    const id_aux_en: u8 = 3;
    const id_desk_en: u8 = 4;
    const id_rail_sel: u8 = 5;
    const id_gain_sel: u8 = 6;

    log: mock.EventLog = .{},
    clk: mock.MockClock = .{},
    mute_relay_n: mock.MockGpioPin = .{ .id = id_mute, .level = true },
    out_sel: mock.MockGpioPin = .{ .id = id_out_sel, .level = true },
    aux_en: mock.MockGpioPin = .{ .id = id_aux_en, .level = true },
    aux_pg: mock.MockGpioPin = .{ .level = true },
    desk_en: mock.MockGpioPin = .{ .id = id_desk_en, .level = true },
    hp_rail_sel: mock.MockGpioPin = .{ .id = id_rail_sel, .level = true },
    gain_sel: mock.MockGpioPin = .{ .id = id_gain_sel, .level = true },
    jack_det_35_n: mock.MockGpioPin = .{ .level = true }, // high = unplugged
    jack_det_44_n: mock.MockGpioPin = .{ .level = true }, // high = unplugged
    fault_n: mock.MockGpioPin = .{ .level = true }, // high = healthy
    therm_alert_n: mock.MockGpioPin = .{ .level = true }, // high = healthy

    fn bind(self: *TestRig) void {
        self.clk.log = &self.log;
        const ptrs = [_]*mock.MockGpioPin{
            &self.mute_relay_n,
            &self.out_sel,
            &self.aux_en,
            &self.desk_en,
            &self.hp_rail_sel,
            &self.gain_sel,
        };
        for (ptrs) |p| {
            p.clock = &self.clk;
            p.log = &self.log;
        }
    }

    fn pins(self: *TestRig) Pins {
        return .{
            .mute_relay_n = self.mute_relay_n.pin(),
            .out_sel = self.out_sel.pin(),
            .aux_en = self.aux_en.pin(),
            .aux_pg = self.aux_pg.pin(),
            .desk_en = self.desk_en.pin(),
            .hp_rail_sel = self.hp_rail_sel.pin(),
            .gain_sel = self.gain_sel.pin(),
            .jack_det_35_n = self.jack_det_35_n.pin(),
            .jack_det_44_n = self.jack_det_44_n.pin(),
            .fault_n = self.fault_n.pin(),
            .therm_alert_n = self.therm_alert_n.pin(),
        };
    }

    fn softMuteHook(self: *TestRig) SoftMuteHook {
        return .{
            .ptr = self,
            .setMuted = struct {
                fn cb(ptr: *anyopaque, muted: bool) void {
                    const rig: *TestRig = @ptrCast(@alignCast(ptr));
                    rig.log.push(.{
                        .time_ms = rig.clk.now_ms,
                        .kind = .soft_mute,
                        .id = 0,
                        .value = if (muted) 1 else 0,
                    });
                }
            }.cb,
        };
    }
};

test "AmpRelays init forces deterministic safe-off muted state and rejects zero timings" {
    var rig = TestRig{};
    rig.bind();

    try std.testing.expectError(
        error.InvalidTiming,
        AmpRelays.init(rig.pins(), rig.clk.clock(), .{ .mute_settle_ms = 0 }),
    );
    try std.testing.expectError(
        error.InvalidTiming,
        AmpRelays.init(rig.pins(), rig.clk.clock(), .{ .rail_discharge_ms = 0 }),
    );

    const amp = try AmpRelays.init(rig.pins(), rig.clk.clock(), .{ .soft_mute = rig.softMuteHook() });
    try std.testing.expect(!rig.mute_relay_n.level);
    try std.testing.expect(!rig.desk_en.level);
    try std.testing.expect(!rig.hp_rail_sel.level);
    try std.testing.expect(!rig.aux_en.level);
    try std.testing.expect(!rig.out_sel.level);
    try std.testing.expect(!rig.gain_sel.level);
    try std.testing.expect(amp.muted);
    try std.testing.expectEqual(AmpMode.off, amp.mode);
}

test "AmpRelays enforces strict chronological break-before-make mute -> discharge -> relay -> rail -> unmute" {
    var rig = TestRig{};
    rig.bind();
    rig.jack_det_44_n.level = false; // 4.4 mm balanced plugged in.

    var amp = try AmpRelays.init(rig.pins(), rig.clk.clock(), .{ .soft_mute = rig.softMuteHook() });

    // Enter Desktop ±12.0V on 4.4 mm BAL with PD active.
    try amp.transition(
        .{ .jack = .bal_4_4mm, .mode = .desktop_12v0, .gain = .high },
        .{ .pd_desktop_capable = true },
    );
    try std.testing.expect(!amp.muted);
    try std.testing.expect(rig.mute_relay_n.level);
    try std.testing.expect(rig.out_sel.level);
    try std.testing.expect(rig.desk_en.level);
    try std.testing.expect(rig.hp_rail_sel.level);
    try std.testing.expectEqual(@as(u16, 12_000), amp.snapshot().rail_mv);

    // Now swap from Desktop ±12V 4.4 mm BAL -> Portable 3.5 mm SE and verify exact ordering.
    rig.jack_det_44_n.level = true;
    rig.jack_det_35_n.level = false;
    rig.log.clear();

    try amp.transition(
        .{ .jack = .se_3_5mm, .mode = .portable, .gain = .low },
        .{ .pd_desktop_capable = true },
    );

    // Locate indices of each mandatory break-before-make step.
    var i_soft_mute: ?usize = null;
    var i_mute_low: ?usize = null;
    var i_mute_delay: ?usize = null;
    var i_desk_off: ?usize = null;
    var i_discharge_delay: ?usize = null;
    var i_out_se: ?usize = null;
    var i_relay_delay: ?usize = null;
    var i_rail_delay: ?usize = null;
    var i_mute_high: ?usize = null;

    for (rig.log.slice(), 0..) |ev, i| {
        if (ev.kind == .soft_mute and ev.value == 1 and i_soft_mute == null) i_soft_mute = i;
        if (ev.kind == .gpio_write and ev.id == TestRig.id_mute and ev.value == 0 and i_mute_low == null) i_mute_low = i;
        if (ev.kind == .delay_ms and ev.value == 25 and i_mute_delay == null) i_mute_delay = i;
        if (ev.kind == .gpio_write and ev.id == TestRig.id_desk_en and ev.value == 0 and i_desk_off == null) i_desk_off = i;
        if (ev.kind == .delay_ms and ev.value == 60 and i_discharge_delay == null) i_discharge_delay = i;
        if (ev.kind == .gpio_write and ev.id == TestRig.id_out_sel and ev.value == 0 and i_out_se == null) i_out_se = i;
        if (ev.kind == .delay_ms and ev.value == 15 and i_relay_delay == null) i_relay_delay = i;
        if (ev.kind == .delay_ms and ev.value == 30 and i_rail_delay == null) i_rail_delay = i;
        if (ev.kind == .gpio_write and ev.id == TestRig.id_mute and ev.value == 1) i_mute_high = i;
    }

    try std.testing.expect(i_soft_mute.? < i_mute_low.?);
    try std.testing.expect(i_mute_low.? < i_mute_delay.?);
    try std.testing.expect(i_mute_delay.? < i_desk_off.?);
    try std.testing.expect(i_desk_off.? < i_discharge_delay.?);
    try std.testing.expect(i_discharge_delay.? < i_out_se.?);
    try std.testing.expect(i_out_se.? < i_relay_delay.?);
    try std.testing.expect(i_relay_delay.? < i_rail_delay.?);
    try std.testing.expect(i_rail_delay.? < i_mute_high.?);
    try std.testing.expect(!rig.desk_en.level);
    try std.testing.expect(!rig.out_sel.level);
    try std.testing.expect(rig.aux_en.level);
    try std.testing.expect(rig.mute_relay_n.level);
}

test "AmpRelays enforces HV lockout on 3.5 mm SE earbuds, dual-jack lockout, PD, and moisture" {
    var rig = TestRig{};
    rig.bind();
    rig.jack_det_35_n.level = false; // 3.5 mm SE earbuds plugged in.

    var amp = try AmpRelays.init(rig.pins(), rig.clk.clock(), .{});
    const desk_writes_before = rig.desk_en.write_count;

    // Refuses both ±8.5V and ±12.0V desktop modes on 3.5 mm SE.
    try std.testing.expectError(
        error.HighVoltageLockoutOnSe,
        amp.transition(.{ .jack = .se_3_5mm, .mode = .desktop_8v5 }, .{ .pd_desktop_capable = true }),
    );
    try std.testing.expectError(
        error.HighVoltageLockoutOnSe,
        amp.transition(.{ .jack = .se_3_5mm, .mode = .desktop_12v0 }, .{ .pd_desktop_capable = true }),
    );
    try std.testing.expectEqual(desk_writes_before, rig.desk_en.write_count);
    try std.testing.expect(!rig.desk_en.level);

    // Even when 4.4 mm BAL is also plugged in, SE earbud presence locks out HV rails!
    rig.jack_det_44_n.level = false;
    try std.testing.expectError(
        error.SeEarbudPresentLockout,
        amp.transition(.{ .jack = .bal_4_4mm, .mode = .desktop_12v0 }, .{ .pd_desktop_capable = true }),
    );

    // Unplug SE earbuds -> ±12.0V requires PD contract; ±8.5V allowed on battery.
    rig.jack_det_35_n.level = true;
    try std.testing.expectError(
        error.PdRequiredForDesktop12v,
        amp.transition(.{ .jack = .bal_4_4mm, .mode = .desktop_12v0 }, .{ .pd_desktop_capable = false }),
    );
    try amp.transition(.{ .jack = .bal_4_4mm, .mode = .desktop_8v5 }, .{ .pd_desktop_capable = false });
    try std.testing.expect(rig.desk_en.level);
    try std.testing.expect(!rig.hp_rail_sel.level);
    try std.testing.expectEqual(@as(u16, 8_500), amp.snapshot().rail_mv);

    // Moisture lockout refuses activation and shuts down if detected while active.
    try std.testing.expectEqual(
        SafetyPollResult.moisture_shutdown,
        try amp.pollSafety(.{ .moisture_44 = true }),
    );
    try std.testing.expectEqual(FaultKind.moisture_detected, amp.fault);
    try std.testing.expect(!rig.desk_en.level);
    try std.testing.expect(!rig.mute_relay_n.level);
}

test "AmpRelays handles hardware fault, thermal trip, foldback, AUX PG timeout, and hot-unplug" {
    var rig = TestRig{};
    rig.bind();
    rig.jack_det_44_n.level = false;

    var amp = try AmpRelays.init(rig.pins(), rig.clk.clock(), .{});
    try amp.transition(
        .{ .jack = .bal_4_4mm, .mode = .desktop_12v0 },
        .{ .pd_desktop_capable = true },
    );

    // Controlled thermal foldback steps Desktop ±12V down to Portable ±5V safely.
    try amp.foldbackToPortable(.{ .pd_desktop_capable = true, .sw_thermal_trip = true });
    try std.testing.expectEqual(AmpMode.portable, amp.mode);
    try std.testing.expect(!rig.desk_en.level);
    try std.testing.expect(rig.aux_en.level);
    try std.testing.expect(!amp.muted);

    // Re-entering Desktop HV while thermal alert is asserted is blocked.
    rig.therm_alert_n.level = false;
    try std.testing.expectError(
        error.ThermalTripActive,
        amp.transition(.{ .jack = .bal_4_4mm, .mode = .desktop_8v5 }, .{ .pd_desktop_capable = true }),
    );
    rig.therm_alert_n.level = true;

    // Hardware DC/OCP fault during pollSafety latches fault and forces immediate safe-off.
    rig.fault_n.level = false;
    try std.testing.expectEqual(SafetyPollResult.fault_shutdown, try amp.pollSafety(.{}));
    try std.testing.expectEqual(FaultKind.dc_ocp_hardware, amp.fault);
    try std.testing.expect(!rig.mute_relay_n.level);
    try std.testing.expect(!rig.aux_en.level);
    try std.testing.expectError(error.FaultLatched, amp.clearFault());
    try std.testing.expectError(
        error.FaultLatched,
        amp.transition(.{ .jack = .bal_4_4mm, .mode = .portable }, .{}),
    );

    // Once hardware fault clears, explicit clearFault() unlocks transitions again.
    rig.fault_n.level = true;
    try amp.clearFault();
    try std.testing.expectEqual(FaultKind.none, amp.fault);

    // AUX power-good timeout aborts cleanly without unmuting.
    rig.aux_pg.level = false;
    try std.testing.expectError(
        error.AuxPowerGoodTimeout,
        amp.transition(.{ .jack = .bal_4_4mm, .mode = .portable }, .{}),
    );
    try std.testing.expectEqual(FaultKind.aux_pg_timeout, amp.fault);
    try std.testing.expect(!rig.mute_relay_n.level);
    try std.testing.expect(!rig.aux_en.level);

    // Recover and verify hot-unplug shuts down safely without latching a fault.
    rig.aux_pg.level = true;
    try amp.clearFault();
    try amp.transition(.{ .jack = .bal_4_4mm, .mode = .portable }, .{});
    rig.jack_det_44_n.level = true; // Unplugged mid-playback!
    try std.testing.expectEqual(SafetyPollResult.jack_unplugged_shutdown, try amp.pollSafety(.{}));
    try std.testing.expectEqual(AmpMode.off, amp.mode);
    try std.testing.expectEqual(FaultKind.none, amp.fault);
    try std.testing.expect(!rig.mute_relay_n.level);
    try std.testing.expect(!rig.aux_en.level);
}

test "AmpRelays enforces dual-jack plug-in safety, setMuted guards, thermal clearFault, and IO failure fallback" {
    var rig = TestRig{};
    rig.bind();
    rig.jack_det_44_n.level = false;

    var amp = try AmpRelays.init(rig.pins(), rig.clk.clock(), .{});
    try std.testing.expectError(
        error.InvalidCombination,
        amp.transition(.{ .jack = .none, .mode = .portable }, .{}),
    );
    try std.testing.expectError(error.InvalidCombination, amp.setMuted(false));

    // Enter Desktop ±12V on 4.4 mm BAL.
    try amp.transition(
        .{ .jack = .bal_4_4mm, .mode = .desktop_12v0 },
        .{ .pd_desktop_capable = true },
    );
    try amp.setMuted(true);
    try std.testing.expect(amp.muted);
    try amp.setMuted(false);
    try std.testing.expect(!amp.muted);

    // Plugging in 3.5 mm SE earbuds while Desktop HV is running triggers immediate safe-off!
    rig.jack_det_35_n.level = false;
    try std.testing.expectEqual(SafetyPollResult.jack_unplugged_shutdown, try amp.pollSafety(.{}));
    try std.testing.expectEqual(AmpMode.off, amp.mode);
    try std.testing.expect(!rig.desk_en.level);
    try std.testing.expect(!rig.mute_relay_n.level);

    // Thermal trip while clearFault attempted with therm_alert_n still active fails cleanly.
    rig.jack_det_35_n.level = true;
    try amp.transition(
        .{ .jack = .bal_4_4mm, .mode = .desktop_8v5 },
        .{},
    );
    rig.therm_alert_n.level = false;
    try std.testing.expectEqual(SafetyPollResult.thermal_shutdown, try amp.pollSafety(.{}));
    try std.testing.expectEqual(FaultKind.thermal_trip, amp.fault);
    try std.testing.expectError(error.ThermalTripActive, amp.clearFault());
    rig.therm_alert_n.level = true;
    try amp.clearFault();
    try std.testing.expectEqual(FaultKind.none, amp.fault);

    // GPIO write IO failure mid-transition trips emergencySafeOff(.io_failure).
    rig.out_sel.fail_write_after = rig.out_sel.write_count;
    try std.testing.expectError(
        error.IoError,
        amp.transition(.{ .jack = .bal_4_4mm, .mode = .portable }, .{}),
    );
    try std.testing.expectEqual(FaultKind.io_failure, amp.fault);
    try std.testing.expect(!rig.mute_relay_n.level);
    try std.testing.expect(!rig.desk_en.level);
    try std.testing.expect(!rig.aux_en.level);
}

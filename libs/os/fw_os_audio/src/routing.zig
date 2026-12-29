//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Safety-critical break-before-make (BBM) output relay and headphone amplifier
//! rail transition controller for `cpu1` (`AudioDaemon`).
//!
//! Hardware safety invariants enforced on every transition:
//! 1. DAC is always muted and settled before amplifier rails drop or relays toggle.
//! 2. Amplifier rails are powered `.off` before Omron `K404`/`K405` relays switch.
//! 3. Desktop high-voltage rails (`+/-8.5V` / `+/-12.0V`) are strictly locked out
//!    on 3.5 mm single-ended earbuds, BT, and USB-DAC routes.
//! 4. Thermal trip (`hot_disable_desktop_amp` / `critical_shutdown`) and USB-C PD
//!    loss automatically execute safe muted foldback or shutdown.

const protocol = @import("protocol.zig");

/// Low-level hardware control vtable implemented by board audio drivers.
pub const AmpHardware = struct {
    ptr: *anyopaque,
    setDacMute: *const fn (ctx: *anyopaque, muted: bool) bool,
    setOutputRelay: *const fn (ctx: *anyopaque, route: protocol.OutputRoute) bool,
    setAmpStage: *const fn (ctx: *anyopaque, rail: protocol.AmpRailLevel) bool,
    readFaults: *const fn (ctx: *anyopaque) u16,

    var noop_ctx: u8 = 0;

    fn noopMute(_: *anyopaque, _: bool) bool {
        return true;
    }
    fn noopRelay(_: *anyopaque, _: protocol.OutputRoute) bool {
        return true;
    }
    fn noopAmp(_: *anyopaque, _: protocol.AmpRailLevel) bool {
        return true;
    }
    fn noopFaults(_: *anyopaque) u16 {
        return protocol.FaultBits.none;
    }

    pub fn noop() AmpHardware {
        return .{
            .ptr = @ptrCast(&noop_ctx),
            .setDacMute = noopMute,
            .setOutputRelay = noopRelay,
            .setAmpStage = noopAmp,
            .readFaults = noopFaults,
        };
    }
};

/// External power and thermal telemetry inputs governing desktop amp lockouts.
pub const SafetyInputs = struct {
    thermal_tier: protocol.ThermalTier = .normal,
    temp_deci_c: i16 = 250,
    pd_desktop_capable: bool = false,
    battery_soc_pct: u8 = 80,
    battery_discharge_ok: bool = true,
};

/// Timing and safety policy parameters for break-before-make switching.
pub const RoutingPolicy = struct {
    mute_settle_ms: u32 = 10,
    amp_discharge_ms: u32 = 15,
    relay_settle_ms: u32 = 12,
    amp_enable_ms: u32 = 20,
    require_pd_for_desktop: bool = true,
    min_battery_soc_desktop_pct: u8 = 15,
    desktop_rail_target: protocol.AmpRailLevel = .desktop_12v,
};

/// Sequential phases of a safe break-before-make relay/amp transition.
pub const TransitionPhase = enum(u8) {
    idle = 0,
    muting = 1,
    disabling_amp = 2,
    switching_relay = 3,
    enabling_amp = 4,
    unmuting = 5,
};

pub const RouteError = error{
    SeHvLockout,
    ThermalLockout,
    PdLockout,
    RelayBusy,
    HardwareFault,
};

/// Deterministic break-before-make output route and amplifier rail state machine.
pub const RouteController = struct {
    hw: AmpHardware,
    policy: RoutingPolicy,
    safety: SafetyInputs = .{},

    active_route: protocol.OutputRoute = .se_3_5mm,
    active_mode: protocol.AmpMode = .portable,
    active_rail: protocol.AmpRailLevel = .off,

    target_route: protocol.OutputRoute = .se_3_5mm,
    target_mode: protocol.AmpMode = .portable,
    target_rail: protocol.AmpRailLevel = .portable_5v,

    phase: TransitionPhase = .idle,
    phase_started_ms: u64 = 0,
    dac_muted: bool = true,
    user_muted: bool = false,

    active_faults: u16 = protocol.FaultBits.none,
    fault_count: u32 = 0,
    relay_switches: u32 = 0,
    thermal_foldbacks: u32 = 0,
    pd_foldbacks: u32 = 0,

    pub fn init(hw: AmpHardware, policy: RoutingPolicy) RouteController {
        var ctrl: RouteController = .{
            .hw = hw,
            .policy = policy,
        };
        // Start safe: muted, amp rails off, default 3.5 mm SE route staged.
        _ = ctrl.hw.setDacMute(ctrl.hw.ptr, true);
        _ = ctrl.hw.setAmpStage(ctrl.hw.ptr, .off);
        _ = ctrl.hw.setOutputRelay(ctrl.hw.ptr, .se_3_5mm);
        ctrl.dac_muted = true;
        ctrl.active_rail = .off;
        return ctrl;
    }

    pub fn isTransitioning(self: *const RouteController) bool {
        return self.phase != .idle;
    }

    pub fn hasCriticalFault(self: *const RouteController) bool {
        return (self.active_faults & protocol.FaultBits.critical_mask) != 0;
    }

    /// Evaluates why desktop high-voltage amp mode is locked out (if at all)
    /// for a given route and safety snapshot.
    pub fn evaluateDesktopLockout(
        self: *const RouteController,
        route: protocol.OutputRoute,
        safety: SafetyInputs,
    ) protocol.DesktopLockout {
        if (safety.thermal_tier == .hot_disable_desktop_amp or
            safety.thermal_tier == .critical_shutdown)
        {
            return .thermal_limit;
        }
        if (route != .bal_4_4mm) {
            return .se_headphone_connected;
        }
        if (self.policy.require_pd_for_desktop and !safety.pd_desktop_capable) {
            return .no_pd_power;
        }
        if (!safety.battery_discharge_ok) {
            return .no_pd_power;
        }
        if (!safety.pd_desktop_capable and safety.battery_soc_pct < self.policy.min_battery_soc_desktop_pct) {
            return .no_pd_power;
        }
        return .none;
    }

    pub fn currentDesktopLockout(self: *const RouteController) protocol.DesktopLockout {
        return self.evaluateDesktopLockout(self.active_route, self.safety);
    }

    /// Computes the safe physical amplifier rail for `(route, mode)`.
    /// Single-ended and digital outputs can never resolve to desktop HV rails.
    pub fn railFor(
        self: *const RouteController,
        route: protocol.OutputRoute,
        mode: protocol.AmpMode,
    ) protocol.AmpRailLevel {
        return switch (route) {
            .bluetooth, .usb_dac => .off,
            .se_3_5mm => .portable_5v,
            .bal_4_4mm => if (mode == .desktop) self.policy.desktop_rail_target else .portable_5v,
        };
    }

    /// Brings the default portable output path up safely through the BBM sequence.
    pub fn powerUpDefault(self: *RouteController, now_ms: u64) RouteError!void {
        if (self.hasCriticalFault()) return error.HardwareFault;
        if (self.phase != .idle) return error.RelayBusy;
        const desired_rail = self.railFor(self.active_route, self.active_mode);
        if (self.active_rail == desired_rail and self.dac_muted == self.user_muted) return;
        try self.beginTransition(self.active_route, self.active_mode, now_ms);
    }

    /// Requests an output route change via a safe break-before-make sequence.
    /// Switching away from 4.4 mm balanced while in desktop mode automatically
    /// steps down to portable mode during the muted transition.
    pub fn requestRoute(
        self: *RouteController,
        new_route: protocol.OutputRoute,
        now_ms: u64,
    ) RouteError!void {
        if (self.hasCriticalFault()) return error.HardwareFault;
        if (self.phase != .idle) return error.RelayBusy;

        const next_mode: protocol.AmpMode = if (new_route != .bal_4_4mm and self.active_mode == .desktop)
            .portable
        else
            self.active_mode;

        const desired_rail = self.railFor(new_route, next_mode);
        if (new_route == self.active_route and next_mode == self.active_mode and desired_rail == self.active_rail) {
            return;
        }
        try self.beginTransition(new_route, next_mode, now_ms);
    }

    /// Requests portable or desktop amplifier mode with strict SE/thermal/PD lockouts.
    pub fn requestAmpMode(
        self: *RouteController,
        new_mode: protocol.AmpMode,
        now_ms: u64,
    ) RouteError!void {
        if (self.hasCriticalFault()) return error.HardwareFault;
        if (self.phase != .idle) return error.RelayBusy;

        if (new_mode == .desktop) {
            switch (self.evaluateDesktopLockout(self.active_route, self.safety)) {
                .none => {},
                .se_headphone_connected => return error.SeHvLockout,
                .thermal_limit => return error.ThermalLockout,
                .no_pd_power => return error.PdLockout,
            }
        }

        const desired_rail = self.railFor(self.active_route, new_mode);
        if (new_mode == self.active_mode and desired_rail == self.active_rail) return;
        try self.beginTransition(self.active_route, new_mode, now_ms);
    }

    /// Updates thermal/PD/battery safety inputs and triggers automatic muted
    /// foldback or emergency shutdown if desktop rails are no longer safe.
    /// Returns `true` if a protective foldback or shutdown was initiated.
    pub fn updateSafety(self: *RouteController, safety: SafetyInputs, now_ms: u64) bool {
        self.safety = safety;

        if (safety.thermal_tier == .critical_shutdown) {
            self.emergencyShutdown(protocol.FaultBits.thermal_trip);
            return true;
        }

        const desktop_active_or_pending =
            self.active_mode == .desktop or
            (self.phase != .idle and self.target_mode == .desktop);

        if (!desktop_active_or_pending) return false;

        const lockout = self.evaluateDesktopLockout(
            if (self.phase != .idle) self.target_route else self.active_route,
            safety,
        );
        switch (lockout) {
            .none => return false,
            .thermal_limit => {
                self.thermal_foldbacks += 1;
                self.forceFoldbackToPortable(now_ms);
                return true;
            },
            .no_pd_power => {
                self.pd_foldbacks += 1;
                self.forceFoldbackToPortable(now_ms);
                return true;
            },
            .se_headphone_connected => {
                self.forceFoldbackToPortable(now_ms);
                return true;
            },
        }
    }

    /// Updates the user's desired mute state without unmuting mid-transition.
    pub fn setUserMute(self: *RouteController, muted: bool) void {
        self.user_muted = muted;
        if (self.phase == .idle and !self.hasCriticalFault()) {
            if (!self.hw.setDacMute(self.hw.ptr, muted)) {
                self.emergencyShutdown(protocol.FaultBits.dac_fault);
                return;
            }
            self.dac_muted = muted;
        }
    }

    /// Clears latched faults after thermal/hardware conditions return to normal.
    pub fn clearFaults(self: *RouteController) bool {
        if (self.safety.thermal_tier == .critical_shutdown) return false;
        const hw_faults = self.hw.readFaults(self.hw.ptr);
        if ((hw_faults & protocol.FaultBits.critical_mask) != 0) {
            self.active_faults |= hw_faults;
            return false;
        }
        self.active_faults = protocol.FaultBits.none;
        return true;
    }

    /// Advances the break-before-make timer and monitors hardware fault lines.
    /// Returns `true` if state changed (phase completed or fault triggered).
    pub fn tick(self: *RouteController, now_ms: u64) bool {
        const hw_faults = self.hw.readFaults(self.hw.ptr);
        if ((hw_faults & protocol.FaultBits.critical_mask) != 0) {
            self.emergencyShutdown(hw_faults);
            return true;
        }

        if (self.phase == .idle) return false;
        const elapsed = now_ms -| self.phase_started_ms;

        switch (self.phase) {
            .idle => return false,
            .muting => {
                if (elapsed < self.policy.mute_settle_ms) return false;
                if (!self.hw.setAmpStage(self.hw.ptr, .off)) {
                    self.emergencyShutdown(protocol.FaultBits.amp_ocp);
                    return true;
                }
                self.active_rail = .off;
                self.phase = .disabling_amp;
                self.phase_started_ms = now_ms;
                return true;
            },
            .disabling_amp => {
                if (elapsed < self.policy.amp_discharge_ms) return false;
                // Hardware invariant: DAC is muted and amp rails are off before relay moves.
                if (!self.dac_muted or self.active_rail != .off) {
                    self.emergencyShutdown(protocol.FaultBits.relay_fault);
                    return true;
                }
                if (self.target_route != self.active_route) {
                    if (!self.hw.setOutputRelay(self.hw.ptr, self.target_route)) {
                        self.emergencyShutdown(protocol.FaultBits.relay_fault);
                        return true;
                    }
                    self.active_route = self.target_route;
                    self.relay_switches += 1;
                }
                self.phase = .switching_relay;
                self.phase_started_ms = now_ms;
                return true;
            },
            .switching_relay => {
                if (elapsed < self.policy.relay_settle_ms) return false;
                // Re-verify desktop lockout right before energizing high-voltage rails.
                if (self.target_mode == .desktop and
                    self.evaluateDesktopLockout(self.active_route, self.safety) != .none)
                {
                    self.target_mode = .portable;
                    self.target_rail = self.railFor(self.active_route, .portable);
                }
                if (!self.hw.setAmpStage(self.hw.ptr, self.target_rail)) {
                    self.emergencyShutdown(protocol.FaultBits.amp_ocp);
                    return true;
                }
                self.active_mode = self.target_mode;
                self.active_rail = self.target_rail;
                self.phase = .enabling_amp;
                self.phase_started_ms = now_ms;
                return true;
            },
            .enabling_amp => {
                if (elapsed < self.policy.amp_enable_ms) return false;
                if (!self.hw.setDacMute(self.hw.ptr, self.user_muted)) {
                    self.emergencyShutdown(protocol.FaultBits.dac_fault);
                    return true;
                }
                self.dac_muted = self.user_muted;
                self.phase = .unmuting;
                self.phase_started_ms = now_ms;
                return true;
            },
            .unmuting => {
                self.phase = .idle;
                return true;
            },
        }
    }

    fn beginTransition(
        self: *RouteController,
        next_route: protocol.OutputRoute,
        next_mode: protocol.AmpMode,
        now_ms: u64,
    ) RouteError!void {
        if (!self.hw.setDacMute(self.hw.ptr, true)) {
            self.emergencyShutdown(protocol.FaultBits.dac_fault);
            return error.HardwareFault;
        }
        self.dac_muted = true;
        self.target_route = next_route;
        self.target_mode = next_mode;
        self.target_rail = self.railFor(next_route, next_mode);
        self.phase = .muting;
        self.phase_started_ms = now_ms;
    }

    fn forceFoldbackToPortable(self: *RouteController, now_ms: u64) void {
        if (!self.hw.setDacMute(self.hw.ptr, true)) {
            self.emergencyShutdown(protocol.FaultBits.dac_fault);
            return;
        }
        self.dac_muted = true;
        self.target_route = self.active_route;
        self.target_mode = .portable;
        self.target_rail = self.railFor(self.active_route, .portable);
        self.phase = .muting;
        self.phase_started_ms = now_ms;
    }

    /// Immediate hardware-safe mute and rail power-down on fault or critical thermal trip.
    pub fn emergencyShutdown(self: *RouteController, fault_bits: u16) void {
        _ = self.hw.setDacMute(self.hw.ptr, true);
        _ = self.hw.setAmpStage(self.hw.ptr, .off);
        self.dac_muted = true;
        self.active_rail = .off;
        self.active_mode = .portable;
        self.target_mode = .portable;
        self.target_rail = .off;
        self.phase = .idle;
        if ((self.active_faults & fault_bits) != fault_bits) {
            self.fault_count += 1;
        }
        self.active_faults |= fault_bits;
    }
};

test "break-before-make mute-before-switch ordering has zero safety violations" {
    var hw: MockAmpHardware = .{};
    var ctrl = routing.RouteController.init(hw.iface(), .{});
    var t: u64 = 0;

    // Power up default 3.5mm SE portable stage
    try ctrl.powerUpDefault(t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.AmpRailLevel.portable_5v, ctrl.active_rail);
    try std.testing.expect(!ctrl.dac_muted);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);

    // Switch 3.5mm SE -> 4.4mm BAL and verify exact ordered hardware sequence
    hw.clearLog();
    try ctrl.requestRoute(.bal_4_4mm, t);
    t = pumpUntilIdle(&ctrl, t);

    try std.testing.expectEqual(@as(u32, 0), hw.violations);
    try std.testing.expectEqual(proto.OutputRoute.bal_4_4mm, ctrl.active_route);
    try std.testing.expectEqual(proto.AmpRailLevel.portable_5v, ctrl.active_rail);
    try std.testing.expectEqual(@as(u32, 1), ctrl.relay_switches);

    // Exact BBM sequence: mute(true) -> amp(.off) -> relay(.bal_4_4mm) -> amp(.portable_5v) -> mute(false)
    try std.testing.expectEqual(@as(usize, 5), hw.log_len);
    try std.testing.expectEqual(HwAction{ .mute = true }, hw.log[0]);
    try std.testing.expectEqual(HwAction{ .amp = .off }, hw.log[1]);
    try std.testing.expectEqual(HwAction{ .relay = .bal_4_4mm }, hw.log[2]);
    try std.testing.expectEqual(HwAction{ .amp = .portable_5v }, hw.log[3]);
    try std.testing.expectEqual(HwAction{ .mute = false }, hw.log[4]);
}

const std = @import("std");
const audio = @import("root.zig");
const proto = audio.protocol;
const routing = @This();

const HwAction = union(enum) {
    mute: bool,
    relay: proto.OutputRoute,
    amp: proto.AmpRailLevel,
};

const MockAmpHardware = struct {
    muted: bool = false,
    route: proto.OutputRoute = .se_3_5mm,
    rail: proto.AmpRailLevel = .off,
    faults: u16 = proto.FaultBits.none,
    violations: u32 = 0,
    log: [64]HwAction = undefined,
    log_len: usize = 0,

    fn record(self: *MockAmpHardware, action: HwAction) void {
        if (self.log_len < self.log.len) {
            self.log[self.log_len] = action;
            self.log_len += 1;
        }
    }

    fn clearLog(self: *MockAmpHardware) void {
        self.log_len = 0;
    }

    fn setDacMute(ctx: *anyopaque, muted: bool) bool {
        const self: *MockAmpHardware = @ptrCast(@alignCast(ctx));
        self.muted = muted;
        self.record(.{ .mute = muted });
        return true;
    }

    fn setOutputRelay(ctx: *anyopaque, route: proto.OutputRoute) bool {
        const self: *MockAmpHardware = @ptrCast(@alignCast(ctx));
        // Hardware safety invariant: relay must NEVER switch unmuted or with live rails!
        if (!self.muted or self.rail != .off) {
            self.violations += 1;
        }
        self.route = route;
        self.record(.{ .relay = route });
        return true;
    }

    fn setAmpStage(ctx: *anyopaque, rail: proto.AmpRailLevel) bool {
        const self: *MockAmpHardware = @ptrCast(@alignCast(ctx));
        // Hardware safety invariant: HV desktop rails must NEVER energize on non-balanced route!
        if ((rail == .desktop_8v5 or rail == .desktop_12v) and self.route != .bal_4_4mm) {
            self.violations += 1;
        }
        // Amp rail transitions (except emergency off) must happen while muted!
        if (rail != .off and !self.muted) {
            self.violations += 1;
        }
        self.rail = rail;
        self.record(.{ .amp = rail });
        return true;
    }

    fn readFaults(ctx: *anyopaque) u16 {
        const self: *MockAmpHardware = @ptrCast(@alignCast(ctx));
        return self.faults;
    }

    fn iface(self: *MockAmpHardware) routing.AmpHardware {
        return .{
            .ptr = @ptrCast(self),
            .setDacMute = setDacMute,
            .setOutputRelay = setOutputRelay,
            .setAmpStage = setAmpStage,
            .readFaults = readFaults,
        };
    }
};

fn pumpUntilIdle(ctrl: *routing.RouteController, start_ms: u64) u64 {
    var t = start_ms;
    var guard: usize = 0;
    while (ctrl.isTransitioning() and guard < 200) : (guard += 1) {
        t += 5;
        _ = ctrl.tick(t);
    }
    return t;
}

test "desktop +/-12V blocked on 3.5mm SE and without USB-C PD" {
    var hw: MockAmpHardware = .{};
    var ctrl = routing.RouteController.init(hw.iface(), .{});
    var t: u64 = 0;

    // Even with PD active and normal thermals, 3.5mm SE MUST refuse desktop +/-12V!
    _ = ctrl.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .normal }, t);
    try std.testing.expectError(error.SeHvLockout, ctrl.requestAmpMode(.desktop, t));
    try std.testing.expectEqual(proto.DesktopLockout.se_headphone_connected, ctrl.currentDesktopLockout());

    // Switch to 4.4mm BAL, then drop PD -> must refuse with PdLockout
    try ctrl.requestRoute(.bal_4_4mm, t);
    t = pumpUntilIdle(&ctrl, t);
    _ = ctrl.updateSafety(.{ .pd_desktop_capable = false, .thermal_tier = .normal }, t);
    try std.testing.expectError(error.PdLockout, ctrl.requestAmpMode(.desktop, t));
    try std.testing.expectEqual(proto.DesktopLockout.no_pd_power, ctrl.currentDesktopLockout());

    // Connect PD -> desktop +/-12V engages cleanly via BBM
    _ = ctrl.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .normal }, t);
    try std.testing.expectEqual(proto.DesktopLockout.none, ctrl.currentDesktopLockout());
    try ctrl.requestAmpMode(.desktop, t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.AmpMode.desktop, ctrl.active_mode);
    try std.testing.expectEqual(proto.AmpRailLevel.desktop_12v, ctrl.active_rail);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);

    // Switching back to 3.5mm SE while in desktop mode automatically steps down to portable +/-5V
    try ctrl.requestRoute(.se_3_5mm, t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.OutputRoute.se_3_5mm, ctrl.active_route);
    try std.testing.expectEqual(proto.AmpMode.portable, ctrl.active_mode);
    try std.testing.expectEqual(proto.AmpRailLevel.portable_5v, ctrl.active_rail);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);
}

test "thermal trip and PD unplug automatically fold desktop amp back to portable" {
    var hw: MockAmpHardware = .{};
    var ctrl = routing.RouteController.init(hw.iface(), .{});
    var t: u64 = 0;

    _ = ctrl.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .normal }, t);
    try ctrl.requestRoute(.bal_4_4mm, t);
    t = pumpUntilIdle(&ctrl, t);
    try ctrl.requestAmpMode(.desktop, t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.AmpRailLevel.desktop_12v, ctrl.active_rail);

    // Thermal hot tier triggers automatic safe muted foldback to portable +/-5V
    const folded = ctrl.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .hot_disable_desktop_amp, .temp_deci_c = 620 }, t);
    try std.testing.expect(folded);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.AmpMode.portable, ctrl.active_mode);
    try std.testing.expectEqual(proto.AmpRailLevel.portable_5v, ctrl.active_rail);
    try std.testing.expectEqual(@as(u32, 1), ctrl.thermal_foldbacks);
    try std.testing.expectError(error.ThermalLockout, ctrl.requestAmpMode(.desktop, t));
    try std.testing.expectEqual(@as(u32, 0), hw.violations);

    // Cool down, re-engage desktop, then unplug PD -> automatic PD foldback
    _ = ctrl.updateSafety(.{ .pd_desktop_capable = true, .thermal_tier = .normal, .temp_deci_c = 380 }, t);
    try ctrl.requestAmpMode(.desktop, t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.AmpMode.desktop, ctrl.active_mode);

    const pd_folded = ctrl.updateSafety(.{ .pd_desktop_capable = false, .thermal_tier = .normal }, t);
    try std.testing.expect(pd_folded);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.AmpMode.portable, ctrl.active_mode);
    try std.testing.expectEqual(@as(u32, 1), ctrl.pd_foldbacks);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);

    // Critical thermal shutdown immediately mutes DAC and kills amp rails
    const crit = ctrl.updateSafety(.{ .pd_desktop_capable = false, .thermal_tier = .critical_shutdown, .temp_deci_c = 780 }, t);
    try std.testing.expect(crit);
    try std.testing.expect(ctrl.dac_muted);
    try std.testing.expectEqual(proto.AmpRailLevel.off, ctrl.active_rail);
    try std.testing.expect(ctrl.hasCriticalFault());
    try std.testing.expectError(error.HardwareFault, ctrl.requestRoute(.bluetooth, t));
}

test "digital routes BT and USB-DAC power down analog amp rails safely" {
    var hw: MockAmpHardware = .{};
    var ctrl = routing.RouteController.init(hw.iface(), .{});
    var t: u64 = 0;

    try ctrl.powerUpDefault(t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.AmpRailLevel.portable_5v, ctrl.active_rail);

    try ctrl.requestRoute(.bluetooth, t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.OutputRoute.bluetooth, ctrl.active_route);
    try std.testing.expectEqual(proto.AmpRailLevel.off, ctrl.active_rail);

    try ctrl.requestRoute(.usb_dac, t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.OutputRoute.usb_dac, ctrl.active_route);
    try std.testing.expectEqual(proto.AmpRailLevel.off, ctrl.active_rail);
    try std.testing.expectEqual(@as(u32, 0), hw.violations);
}

test "hardware DC offset fault immediately forces safe shutdown" {
    var hw: MockAmpHardware = .{};
    var ctrl = routing.RouteController.init(hw.iface(), .{});
    var t: u64 = 0;

    try ctrl.powerUpDefault(t);
    t = pumpUntilIdle(&ctrl, t);
    try std.testing.expectEqual(proto.AmpRailLevel.portable_5v, ctrl.active_rail);

    hw.faults = proto.FaultBits.dc_offset;
    try std.testing.expect(ctrl.tick(t + 5));
    try std.testing.expect(ctrl.hasCriticalFault());
    try std.testing.expect(ctrl.dac_muted);
    try std.testing.expectEqual(proto.AmpRailLevel.off, ctrl.active_rail);
    try std.testing.expect(!ctrl.clearFaults());

    hw.faults = proto.FaultBits.none;
    try std.testing.expect(ctrl.clearFaults());
    try std.testing.expect(!ctrl.hasCriticalFault());
}

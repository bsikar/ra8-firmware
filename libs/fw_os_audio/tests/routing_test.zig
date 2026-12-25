//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os_audio.routing`: break-before-make mute-before-switch
//! relay/amp sequencing, SE high-voltage lockout, USB-C PD lockout/foldback,
//! thermal trip foldback/shutdown, and hardware fault monitoring.

const std = @import("std");
const audio = @import("fw_os_audio");
const proto = audio.protocol;
const routing = audio.routing;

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

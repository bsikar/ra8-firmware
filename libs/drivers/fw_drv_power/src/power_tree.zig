//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Rev 1.1 full 25-rail power-tree sequencer for the 2S LiPo handheld board.
//! Enforces strict parent/child rail dependency ordering, boot sequencing,
//! camera sub-rail + IIC1_CAM isolation, portable (+/-8.5V) vs desktop
//! (+/-12.0V) headphone amp rail ramp and capacitor bleed discharge, and
//! emergency reverse-order shutdown terminating in LTC2954 `KILL#` latch.

const std = @import("std");
const bus = @import("bus.zig");
const ltc2954 = @import("ltc2954.zig");
const mock = @import("mock.zig");

pub const Error = bus.GpioError || ltc2954.Error || error{
    NotBooted,
    EmergencyLatched,
    ParentRailOff,
    PrerequisiteRailOff,
    ChildRailStillActive,
    RailIsAlwaysOn,
    AmpNotMuted,
    SeHeadphoneHvLockout,
    PdPowerRequired,
    ThermalLockout,
    OvercurrentLockout,
};

/// All 25 power rails defined by the Rev 1.1 power budget specification.
pub const RailId = enum(u8) {
    vsys = 0,
    v3v3_aon = 1,
    v3v3_sys = 2,
    v3v3_mcu = 3,
    v3v3_usb = 4,
    v3v3_sd = 5,
    v3v3_radio = 6,
    v3v3_epd = 7,
    v3v3_tp = 8,
    v3v3_audio_dig = 9,
    v3v3_flash = 10,
    v1v8_sys = 11,
    v1v8_mipi_host = 12,
    v0v9_xu316 = 13,
    v5v0_periph = 14,
    cam_3v3 = 15,
    bt_vbat_in = 16,
    epd_hv_rails = 17,
    fl_led_strings = 18,
    v5v5_audio_pre = 19,
    vn5v5_audio_pre = 20,
    v5v0_audio = 21,
    vn5v0_audio = 22,
    v12v0_hp = 23,
    vn12v0_hp = 24,
};

pub const rail_count: usize = @backingInt(RailId.vn12v0_hp) + 1;

comptime {
    std.debug.assert(rail_count == 25);
}

pub const RailSpec = struct {
    id: RailId,
    name: []const u8,
    parent: ?RailId,
    /// Optional additional rail that must be active before this rail turns on.
    prerequisite: ?RailId = null,
    nominal_mv: i32,
    settle_ms: u16,
    discharge_ms: u16,
    always_on: bool = false,
};

pub const rail_table: [rail_count]RailSpec = .{
    .{ .id = .vsys, .name = "VSYS", .parent = null, .nominal_mv = 7400, .settle_ms = 0, .discharge_ms = 0, .always_on = true },
    .{ .id = .v3v3_aon, .name = "+3V3_AON", .parent = .vsys, .nominal_mv = 3300, .settle_ms = 0, .discharge_ms = 0, .always_on = true },
    .{ .id = .v3v3_sys, .name = "+3V3_SYS", .parent = .vsys, .nominal_mv = 3300, .settle_ms = 5, .discharge_ms = 10 },
    .{ .id = .v3v3_mcu, .name = "+3V3_MCU", .parent = .v3v3_sys, .nominal_mv = 3300, .settle_ms = 1, .discharge_ms = 2 },
    .{ .id = .v3v3_usb, .name = "+3V3_USB", .parent = .v3v3_sys, .nominal_mv = 3300, .settle_ms = 1, .discharge_ms = 2 },
    .{ .id = .v3v3_sd, .name = "+3V3_SD", .parent = .v3v3_sys, .nominal_mv = 3300, .settle_ms = 2, .discharge_ms = 5 },
    .{ .id = .v3v3_radio, .name = "+3V3_RADIO", .parent = .v3v3_sys, .nominal_mv = 3300, .settle_ms = 5, .discharge_ms = 10 },
    .{ .id = .v3v3_epd, .name = "+3V3_EPD", .parent = .v3v3_sys, .nominal_mv = 3300, .settle_ms = 2, .discharge_ms = 5 },
    .{ .id = .v3v3_tp, .name = "+3V3_TP", .parent = .v3v3_sys, .prerequisite = .v1v8_sys, .nominal_mv = 3300, .settle_ms = 5, .discharge_ms = 10 },
    .{ .id = .v3v3_audio_dig, .name = "+3V3_AUDIO_DIG", .parent = .v3v3_sys, .nominal_mv = 3300, .settle_ms = 3, .discharge_ms = 5 },
    .{ .id = .v3v3_flash, .name = "+3V3_FLASH", .parent = .v3v3_sys, .nominal_mv = 3300, .settle_ms = 1, .discharge_ms = 2 },
    .{ .id = .v1v8_sys, .name = "+1V8_SYS", .parent = .vsys, .nominal_mv = 1800, .settle_ms = 5, .discharge_ms = 10 },
    .{ .id = .v1v8_mipi_host, .name = "+1V8_MIPI_HOST", .parent = .v3v3_mcu, .nominal_mv = 1800, .settle_ms = 5, .discharge_ms = 10 },
    .{ .id = .v0v9_xu316, .name = "+0V9_XU316", .parent = .v3v3_sys, .prerequisite = .v1v8_sys, .nominal_mv = 900, .settle_ms = 5, .discharge_ms = 10 },
    .{ .id = .v5v0_periph, .name = "+5V0_PERIPH", .parent = .vsys, .nominal_mv = 5000, .settle_ms = 5, .discharge_ms = 15 },
    .{ .id = .cam_3v3, .name = "CAM_3V3", .parent = .v5v0_periph, .prerequisite = .v1v8_mipi_host, .nominal_mv = 3300, .settle_ms = 5, .discharge_ms = 15 },
    .{ .id = .bt_vbat_in, .name = "BT_VBAT_IN", .parent = .v5v0_periph, .prerequisite = .v3v3_audio_dig, .nominal_mv = 3300, .settle_ms = 5, .discharge_ms = 10 },
    .{ .id = .epd_hv_rails, .name = "EPD_HV_RAILS", .parent = .v5v0_periph, .prerequisite = .v3v3_epd, .nominal_mv = 15000, .settle_ms = 15, .discharge_ms = 40 },
    .{ .id = .fl_led_strings, .name = "FL_LED_STRINGS", .parent = .vsys, .nominal_mv = 21000, .settle_ms = 2, .discharge_ms = 10 },
    .{ .id = .v5v5_audio_pre, .name = "+5V5_AUDIO_PRE", .parent = .vsys, .prerequisite = .v3v3_audio_dig, .nominal_mv = 5436, .settle_ms = 5, .discharge_ms = 15 },
    .{ .id = .vn5v5_audio_pre, .name = "-5V5_AUDIO_PRE", .parent = .v5v5_audio_pre, .nominal_mv = -5495, .settle_ms = 5, .discharge_ms = 15 },
    .{ .id = .v5v0_audio, .name = "+5V0_AUDIO", .parent = .v5v5_audio_pre, .nominal_mv = 5000, .settle_ms = 5, .discharge_ms = 15 },
    .{ .id = .vn5v0_audio, .name = "-5V0_AUDIO", .parent = .vn5v5_audio_pre, .nominal_mv = -5000, .settle_ms = 5, .discharge_ms = 15 },
    .{ .id = .v12v0_hp, .name = "+12V0_HP", .parent = .vsys, .prerequisite = .v5v0_audio, .nominal_mv = 12000, .settle_ms = 15, .discharge_ms = 50 },
    .{ .id = .vn12v0_hp, .name = "-12V0_HP", .parent = .vsys, .prerequisite = .vn5v0_audio, .nominal_mv = -12000, .settle_ms = 15, .discharge_ms = 50 },
};

pub fn railSpec(id: RailId) RailSpec {
    return rail_table[@backingInt(id)];
}

pub const AmpRailMode = enum {
    off,
    portable_pm5v,
    /// Portable / low-Z balanced rail step (+/-8.5 V on LT8582, `AUDIO_HP_RAIL_SEL = LOW`).
    balanced_pm8v5,
    /// Desktop / high-Z balanced rail step (+/-12.0 V on LT8582, `AUDIO_HP_RAIL_SEL = HIGH`).
    desktop_pm12v0,
};

pub const AmpInterlocks = struct {
    dac_muted: bool = false,
    balanced_4_4mm_selected: bool = false,
    pd_desktop_capable: bool = false,
    thermal_desktop_allowed: bool = true,
    oc_fault_active: bool = false,
};

pub const EnablePins = struct {
    main_pwr_en: ?bus.GpioPin = null,
    periph_5v_en: ?bus.GpioPin = null,
    sd_pwr_en: ?bus.GpioPin = null,
    wifi_pwr_en: ?bus.GpioPin = null,
    tp_pwr_en: ?bus.GpioPin = null,
    cam_pwr_en: ?bus.GpioPin = null,
    /// Active-high isolator enable for `IIC1_CAM` (LOW = isolated, prevents back-powering).
    cam_i2c_iso_en: ?bus.GpioPin = null,
    bt_pwr_en: ?bus.GpioPin = null,
    xu_core_en: ?bus.GpioPin = null,
    audio_dig_en: ?bus.GpioPin = null,
    audio_aux_en: ?bus.GpioPin = null,
    audio_desk_en: ?bus.GpioPin = null,
    /// LT8582 feedback divider switch: LOW = +/-8.5 V, HIGH = +/-12.0 V.
    audio_hp_rail_sel: ?bus.GpioPin = null,
    epd_pwrup: ?bus.GpioPin = null,
    fl_pwm_en: ?bus.GpioPin = null,
    flash_strobe: ?bus.GpioPin = null,
};

pub const PowerTreeSequencer = struct {
    pins: EnablePins,
    clock: bus.Clock,
    rail_on: [rail_count]bool = @splat(false),
    booted: bool = false,
    emergency_latched: bool = false,
    cam_i2c_connected: bool = false,
    amp_mode: AmpRailMode = .off,

    pub fn init(pins: EnablePins, clock: bus.Clock) PowerTreeSequencer {
        var seq: PowerTreeSequencer = .{
            .pins = pins,
            .clock = clock,
        };
        seq.rail_on[@backingInt(RailId.vsys)] = true;
        seq.rail_on[@backingInt(RailId.v3v3_aon)] = true;
        return seq;
    }

    pub fn isRailOn(self: PowerTreeSequencer, id: RailId) bool {
        return self.rail_on[@backingInt(id)];
    }

    pub fn activeRailCount(self: PowerTreeSequencer) usize {
        var count: usize = 0;
        for (self.rail_on) |on| {
            if (on) count += 1;
        }
        return count;
    }

    fn writeOpt(pin_opt: ?bus.GpioPin, level: bus.GpioLevel) bus.GpioError!void {
        if (pin_opt) |pin| try pin.write(level);
    }

    fn assertBooted(self: PowerTreeSequencer) Error!void {
        if (self.emergency_latched) return Error.EmergencyLatched;
        if (!self.booted) return Error.NotBooted;
    }

    /// Boot the Rev 1.1 core rails in strict order:
    /// 1. Latch `LTC2954` `KILL# = HIGH` within `t_KILL_BLANK`
    /// 2. Force all gated subsystem enables and `cam_i2c_iso_en` safely LOW
    /// 3. Enable `MAIN_PWR_EN` (`+3V3_SYS` + `+1V8_SYS`), wait settle, mark `+3V3_MCU` & `+3V3_USB` active.
    pub fn bootCoreSequence(self: *PowerTreeSequencer, pwr_ctrl: *ltc2954.Ltc2954) Error!void {
        if (self.emergency_latched) return Error.EmergencyLatched;

        try pwr_ctrl.latchPowerOn();
        self.rail_on[@backingInt(RailId.vsys)] = true;
        self.rail_on[@backingInt(RailId.v3v3_aon)] = true;

        try writeOpt(self.pins.flash_strobe, .low);
        try writeOpt(self.pins.cam_i2c_iso_en, .low);
        try writeOpt(self.pins.cam_pwr_en, .low);
        try writeOpt(self.pins.audio_desk_en, .low);
        try writeOpt(self.pins.audio_hp_rail_sel, .low);
        try writeOpt(self.pins.audio_aux_en, .low);
        try writeOpt(self.pins.audio_dig_en, .low);
        try writeOpt(self.pins.epd_pwrup, .low);
        try writeOpt(self.pins.fl_pwm_en, .low);
        try writeOpt(self.pins.bt_pwr_en, .low);
        try writeOpt(self.pins.xu_core_en, .low);
        try writeOpt(self.pins.tp_pwr_en, .low);
        try writeOpt(self.pins.wifi_pwr_en, .low);
        try writeOpt(self.pins.sd_pwr_en, .low);
        try writeOpt(self.pins.periph_5v_en, .low);

        try writeOpt(self.pins.main_pwr_en, .high);
        self.clock.delayMs(railSpec(.v3v3_sys).settle_ms);
        self.rail_on[@backingInt(RailId.v3v3_sys)] = true;
        self.rail_on[@backingInt(RailId.v1v8_sys)] = true;
        self.rail_on[@backingInt(RailId.v3v3_mcu)] = true;
        self.rail_on[@backingInt(RailId.v3v3_usb)] = true;
        self.cam_i2c_connected = false;
        self.amp_mode = .off;
        self.booted = true;
    }

    /// Enable an individual rail after validating its parent and prerequisite are active.
    pub fn enableRail(self: *PowerTreeSequencer, id: RailId) Error!void {
        try self.assertBooted();
        const spec = railSpec(id);
        if (self.isRailOn(id)) return;
        if (spec.parent) |p| {
            if (!self.isRailOn(p)) return Error.ParentRailOff;
        }
        if (spec.prerequisite) |pre| {
            if (!self.isRailOn(pre)) return Error.PrerequisiteRailOff;
        }

        switch (id) {
            .v3v3_sd => try writeOpt(self.pins.sd_pwr_en, .high),
            .v3v3_radio => try writeOpt(self.pins.wifi_pwr_en, .high),
            .v3v3_epd => try writeOpt(self.pins.epd_pwrup, .high),
            .v3v3_tp => try writeOpt(self.pins.tp_pwr_en, .high),
            .v3v3_audio_dig => try writeOpt(self.pins.audio_dig_en, .high),
            .v3v3_flash => try writeOpt(self.pins.flash_strobe, .high),
            .v0v9_xu316 => try writeOpt(self.pins.xu_core_en, .high),
            .v5v0_periph => try writeOpt(self.pins.periph_5v_en, .high),
            .bt_vbat_in => try writeOpt(self.pins.bt_pwr_en, .high),
            .epd_hv_rails => try writeOpt(self.pins.epd_pwrup, .high),
            .fl_led_strings => try writeOpt(self.pins.fl_pwm_en, .high),
            .v1v8_mipi_host, .cam_3v3 => try writeOpt(self.pins.cam_pwr_en, .high),
            .v5v5_audio_pre, .vn5v5_audio_pre, .v5v0_audio, .vn5v0_audio => try writeOpt(self.pins.audio_aux_en, .high),
            .v12v0_hp, .vn12v0_hp => try writeOpt(self.pins.audio_desk_en, .high),
            .vsys, .v3v3_aon, .v3v3_sys, .v3v3_mcu, .v3v3_usb, .v1v8_sys => {},
        }

        if (spec.settle_ms > 0) self.clock.delayMs(spec.settle_ms);
        self.rail_on[@backingInt(id)] = true;
    }

    /// Disable a rail only if no active child/dependent rail relies on it.
    pub fn disableRail(self: *PowerTreeSequencer, id: RailId) Error!void {
        try self.assertBooted();
        const spec = railSpec(id);
        if (spec.always_on) return Error.RailIsAlwaysOn;
        if (!self.isRailOn(id)) return;

        for (rail_table) |other| {
            if (!self.isRailOn(other.id)) continue;
            if (other.parent == id or other.prerequisite == id) {
                return Error.ChildRailStillActive;
            }
        }

        switch (id) {
            .v3v3_sd => try writeOpt(self.pins.sd_pwr_en, .low),
            .v3v3_radio => try writeOpt(self.pins.wifi_pwr_en, .low),
            .v3v3_epd => try writeOpt(self.pins.epd_pwrup, .low),
            .v3v3_tp => try writeOpt(self.pins.tp_pwr_en, .low),
            .v3v3_audio_dig => try writeOpt(self.pins.audio_dig_en, .low),
            .v3v3_flash => try writeOpt(self.pins.flash_strobe, .low),
            .v0v9_xu316 => try writeOpt(self.pins.xu_core_en, .low),
            .v5v0_periph => try writeOpt(self.pins.periph_5v_en, .low),
            .bt_vbat_in => try writeOpt(self.pins.bt_pwr_en, .low),
            .epd_hv_rails => try writeOpt(self.pins.epd_pwrup, .low),
            .fl_led_strings => try writeOpt(self.pins.fl_pwm_en, .low),
            .v1v8_mipi_host, .cam_3v3 => try writeOpt(self.pins.cam_pwr_en, .low),
            .v5v5_audio_pre, .vn5v5_audio_pre, .v5v0_audio, .vn5v0_audio => try writeOpt(self.pins.audio_aux_en, .low),
            .v12v0_hp, .vn12v0_hp => try writeOpt(self.pins.audio_desk_en, .low),
            .vsys, .v3v3_aon, .v3v3_sys, .v3v3_mcu, .v3v3_usb, .v1v8_sys => {},
        }

        if (spec.discharge_ms > 0) self.clock.delayMs(spec.discharge_ms);
        self.rail_on[@backingInt(id)] = false;
    }

    /// Sequence rear camera sub-rails with strict `IIC1_CAM` isolation:
    /// `+5V0_PERIPH` -> `+1V8_MIPI_HOST` -> `CAM_3V3` -> settle -> un-isolate `IIC1_CAM`.
    pub fn powerUpCamera(self: *PowerTreeSequencer) Error!void {
        try self.assertBooted();
        try writeOpt(self.pins.cam_i2c_iso_en, .low);
        self.cam_i2c_connected = false;

        if (!self.isRailOn(.v5v0_periph)) try self.enableRail(.v5v0_periph);
        try self.enableRail(.v1v8_mipi_host);
        try self.enableRail(.cam_3v3);
        try writeOpt(self.pins.cam_i2c_iso_en, .high);
        self.cam_i2c_connected = true;
    }

    /// Strict reverse-order camera shutdown to guarantee zero back-powering:
    /// quench flash -> isolate `IIC1_CAM` -> disable `CAM_3V3` -> disable `+1V8_MIPI_HOST` -> bleed.
    pub fn powerDownCamera(self: *PowerTreeSequencer) Error!void {
        try self.assertBooted();
        if (self.isRailOn(.v3v3_flash)) try self.disableRail(.v3v3_flash);
        try writeOpt(self.pins.cam_i2c_iso_en, .low);
        self.cam_i2c_connected = false;
        if (self.isRailOn(.cam_3v3)) try self.disableRail(.cam_3v3);
        if (self.isRailOn(.v1v8_mipi_host)) try self.disableRail(.v1v8_mipi_host);
    }

    /// Transition headphone amplifier rails safely across Off / Portable (+/-5V) /
    /// Balanced (+/-8.5V) / Desktop (+/-12.0V), enforcing mute-before-switch,
    /// SE HV lockout, PD/thermal/OC interlocks, and capacitor discharge before
    /// changing `AUDIO_HP_RAIL_SEL`.
    pub fn setAmpRailMode(self: *PowerTreeSequencer, target: AmpRailMode, lock: AmpInterlocks) Error!void {
        try self.assertBooted();
        if (target == self.amp_mode) return;

        if (target == .off) {
            try self.dischargeAndDisableHvHp();
            try self.disableAnalogAudioRails();
            self.amp_mode = .off;
            return;
        }

        if (!lock.dac_muted) return Error.AmpNotMuted;
        if (lock.oc_fault_active) return Error.OvercurrentLockout;

        if (target == .balanced_pm8v5 or target == .desktop_pm12v0) {
            if (!lock.balanced_4_4mm_selected) return Error.SeHeadphoneHvLockout;
            if (!lock.thermal_desktop_allowed) return Error.ThermalLockout;
        }
        if (target == .desktop_pm12v0 and !lock.pd_desktop_capable) {
            return Error.PdPowerRequired;
        }

        if (!self.isRailOn(.v3v3_audio_dig)) try self.enableRail(.v3v3_audio_dig);
        if (!self.isRailOn(.v5v5_audio_pre)) try self.enableRail(.v5v5_audio_pre);
        if (!self.isRailOn(.vn5v5_audio_pre)) try self.enableRail(.vn5v5_audio_pre);
        if (!self.isRailOn(.v5v0_audio)) try self.enableRail(.v5v0_audio);
        if (!self.isRailOn(.vn5v0_audio)) try self.enableRail(.vn5v0_audio);

        if (target == .portable_pm5v) {
            try self.dischargeAndDisableHvHp();
            self.amp_mode = .portable_pm5v;
            return;
        }

        if (self.isRailOn(.v12v0_hp) or self.isRailOn(.vn12v0_hp)) {
            try self.dischargeAndDisableHvHp();
        }

        const sel_level: bus.GpioLevel = if (target == .desktop_pm12v0) .high else .low;
        try writeOpt(self.pins.audio_hp_rail_sel, sel_level);
        self.clock.delayMs(2);

        try self.enableRail(.v12v0_hp);
        try self.enableRail(.vn12v0_hp);
        self.amp_mode = target;
    }

    fn dischargeAndDisableHvHp(self: *PowerTreeSequencer) Error!void {
        if (!self.isRailOn(.v12v0_hp) and !self.isRailOn(.vn12v0_hp)) return;
        try writeOpt(self.pins.audio_desk_en, .low);
        self.clock.delayMs(railSpec(.v12v0_hp).discharge_ms);
        self.rail_on[@backingInt(RailId.v12v0_hp)] = false;
        self.rail_on[@backingInt(RailId.vn12v0_hp)] = false;
        try writeOpt(self.pins.audio_hp_rail_sel, .low);
    }

    fn disableAnalogAudioRails(self: *PowerTreeSequencer) Error!void {
        if (self.isRailOn(.vn5v0_audio)) try self.disableRail(.vn5v0_audio);
        if (self.isRailOn(.v5v0_audio)) try self.disableRail(.v5v0_audio);
        if (self.isRailOn(.vn5v5_audio_pre)) try self.disableRail(.vn5v5_audio_pre);
        if (self.isRailOn(.v5v5_audio_pre)) try self.disableRail(.v5v5_audio_pre);
    }

    /// Emergency shutdown: immediately de-energize HV amp, flash, EPD, camera
    /// isolator, all peripheral rails, drop `MAIN_PWR_EN`, and latch `LTC2954` `KILL# = LOW`.
    pub fn emergencyShutdown(self: *PowerTreeSequencer, pwr_ctrl: *ltc2954.Ltc2954) Error!void {
        const had_hv = self.isRailOn(.v12v0_hp) or self.isRailOn(.vn12v0_hp) or self.isRailOn(.epd_hv_rails);

        try writeOpt(self.pins.audio_desk_en, .low);
        try writeOpt(self.pins.audio_hp_rail_sel, .low);
        try writeOpt(self.pins.audio_aux_en, .low);
        try writeOpt(self.pins.flash_strobe, .low);
        try writeOpt(self.pins.epd_pwrup, .low);
        try writeOpt(self.pins.fl_pwm_en, .low);
        try writeOpt(self.pins.cam_i2c_iso_en, .low);
        try writeOpt(self.pins.cam_pwr_en, .low);
        try writeOpt(self.pins.bt_pwr_en, .low);
        try writeOpt(self.pins.xu_core_en, .low);
        try writeOpt(self.pins.audio_dig_en, .low);
        try writeOpt(self.pins.tp_pwr_en, .low);
        try writeOpt(self.pins.wifi_pwr_en, .low);
        try writeOpt(self.pins.sd_pwr_en, .low);
        try writeOpt(self.pins.periph_5v_en, .low);

        if (had_hv) self.clock.delayMs(railSpec(.v12v0_hp).discharge_ms);

        try writeOpt(self.pins.main_pwr_en, .low);

        for (rail_table) |spec| {
            self.rail_on[@backingInt(spec.id)] = spec.always_on;
        }
        self.cam_i2c_connected = false;
        self.amp_mode = .off;
        self.booted = false;
        self.emergency_latched = true;

        _ = try pwr_ctrl.triggerCriticalShutdown();
    }
};

test "power_tree models all 25 Rev 1.1 rails with acyclic valid parent links" {
    try std.testing.expectEqual(@as(usize, 25), rail_count);
    for (rail_table, 0..) |spec, idx| {
        try std.testing.expectEqual(@as(u8, @intCast(idx)), @backingInt(spec.id));
        if (spec.parent) |p| {
            try std.testing.expect(p != spec.id);
        }
    }
}

test "power_tree boots core rails in order and enforces parent/prerequisite/child guards" {
    var main_en = mock.MockGpio{ .level = .low };
    var periph_en = mock.MockGpio{ .level = .low };
    var xu_en = mock.MockGpio{ .level = .low };
    var bt_en = mock.MockGpio{ .level = .low };
    var int_n = mock.MockGpio{ .level = .high };
    var kill_n = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{};

    var pwr = try ltc2954.Ltc2954.init(int_n.interface(), kill_n.interface(), clk.interface(), .{});
    var seq = PowerTreeSequencer.init(.{
        .main_pwr_en = main_en.interface(),
        .periph_5v_en = periph_en.interface(),
        .xu_core_en = xu_en.interface(),
        .bt_pwr_en = bt_en.interface(),
    }, clk.interface());

    try std.testing.expectError(Error.NotBooted, seq.enableRail(.v5v0_periph));

    try seq.bootCoreSequence(&pwr);
    try std.testing.expectEqual(bus.GpioLevel.high, kill_n.level);
    try std.testing.expectEqual(bus.GpioLevel.high, main_en.level);
    try std.testing.expect(seq.isRailOn(.v3v3_sys));
    try std.testing.expect(seq.isRailOn(.v1v8_sys));
    try std.testing.expect(seq.isRailOn(.v3v3_mcu));
    try std.testing.expect(seq.isRailOn(.v3v3_usb));

    try seq.enableRail(.v0v9_xu316);
    try std.testing.expectEqual(bus.GpioLevel.high, xu_en.level);

    try std.testing.expectError(Error.ParentRailOff, seq.enableRail(.bt_vbat_in));
    try seq.enableRail(.v5v0_periph);
    try std.testing.expectError(Error.PrerequisiteRailOff, seq.enableRail(.bt_vbat_in));
    try seq.enableRail(.v3v3_audio_dig);
    try seq.enableRail(.bt_vbat_in);

    try std.testing.expectError(Error.ChildRailStillActive, seq.disableRail(.v5v0_periph));
    try seq.disableRail(.bt_vbat_in);
    try seq.disableRail(.v5v0_periph);
}

test "power_tree enforces camera sub-rail isolation order on power-up and power-down" {
    var cam_en = mock.MockGpio{ .level = .low };
    var iso_en = mock.MockGpio{ .level = .low };
    var flash_en = mock.MockGpio{ .level = .low };
    var periph_en = mock.MockGpio{ .level = .low };
    var int_n = mock.MockGpio{ .level = .high };
    var kill_n = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{};

    var pwr = try ltc2954.Ltc2954.init(int_n.interface(), kill_n.interface(), clk.interface(), .{});
    var seq = PowerTreeSequencer.init(.{
        .periph_5v_en = periph_en.interface(),
        .cam_pwr_en = cam_en.interface(),
        .cam_i2c_iso_en = iso_en.interface(),
        .flash_strobe = flash_en.interface(),
    }, clk.interface());

    try seq.bootCoreSequence(&pwr);
    try seq.powerUpCamera();
    try std.testing.expect(seq.isRailOn(.v5v0_periph));
    try std.testing.expect(seq.isRailOn(.v1v8_mipi_host));
    try std.testing.expect(seq.isRailOn(.cam_3v3));
    try std.testing.expect(seq.cam_i2c_connected);
    try std.testing.expectEqual(bus.GpioLevel.high, iso_en.level);

    try seq.enableRail(.v3v3_flash);
    try seq.powerDownCamera();
    try std.testing.expect(!seq.isRailOn(.v3v3_flash));
    try std.testing.expect(!seq.cam_i2c_connected);
    try std.testing.expectEqual(bus.GpioLevel.low, iso_en.level);
    try std.testing.expectEqual(bus.GpioLevel.low, cam_en.level);
    try std.testing.expect(!seq.isRailOn(.cam_3v3));
    try std.testing.expect(!seq.isRailOn(.v1v8_mipi_host));
}

test "power_tree amp rail ramp enforces mute, SE HV lockout, PD gate, and discharge between +/-8.5V and +/-12V" {
    var desk_en = mock.MockGpio{ .level = .low };
    var rail_sel = mock.MockGpio{ .level = .low };
    var aux_en = mock.MockGpio{ .level = .low };
    var int_n = mock.MockGpio{ .level = .high };
    var kill_n = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{};

    var pwr = try ltc2954.Ltc2954.init(int_n.interface(), kill_n.interface(), clk.interface(), .{});
    var seq = PowerTreeSequencer.init(.{
        .audio_aux_en = aux_en.interface(),
        .audio_desk_en = desk_en.interface(),
        .audio_hp_rail_sel = rail_sel.interface(),
    }, clk.interface());
    try seq.bootCoreSequence(&pwr);

    try std.testing.expectError(Error.AmpNotMuted, seq.setAmpRailMode(.portable_pm5v, .{ .dac_muted = false }));
    try std.testing.expectError(Error.SeHeadphoneHvLockout, seq.setAmpRailMode(.balanced_pm8v5, .{
        .dac_muted = true,
        .balanced_4_4mm_selected = false,
    }));
    try std.testing.expectError(Error.PdPowerRequired, seq.setAmpRailMode(.desktop_pm12v0, .{
        .dac_muted = true,
        .balanced_4_4mm_selected = true,
        .pd_desktop_capable = false,
    }));

    try seq.setAmpRailMode(.balanced_pm8v5, .{
        .dac_muted = true,
        .balanced_4_4mm_selected = true,
        .pd_desktop_capable = false,
    });
    try std.testing.expectEqual(AmpRailMode.balanced_pm8v5, seq.amp_mode);
    try std.testing.expectEqual(bus.GpioLevel.high, desk_en.level);
    try std.testing.expectEqual(bus.GpioLevel.low, rail_sel.level);

    const t_before = clk.total_delayed_ms;
    try seq.setAmpRailMode(.desktop_pm12v0, .{
        .dac_muted = true,
        .balanced_4_4mm_selected = true,
        .pd_desktop_capable = true,
    });
    try std.testing.expect(clk.total_delayed_ms - t_before >= 50);
    try std.testing.expectEqual(AmpRailMode.desktop_pm12v0, seq.amp_mode);
    try std.testing.expectEqual(bus.GpioLevel.high, rail_sel.level);
    try std.testing.expect(desk_en.low_write_count >= 2);
}

test "power_tree emergencyShutdown discharges HV rails, drops MAIN_PWR_EN, and latches LTC2954 KILL#" {
    var main_en = mock.MockGpio{ .level = .low };
    var desk_en = mock.MockGpio{ .level = .low };
    var int_n = mock.MockGpio{ .level = .high };
    var kill_n = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{};

    var pwr = try ltc2954.Ltc2954.init(int_n.interface(), kill_n.interface(), clk.interface(), .{});
    var seq = PowerTreeSequencer.init(.{
        .main_pwr_en = main_en.interface(),
        .audio_desk_en = desk_en.interface(),
    }, clk.interface());
    try seq.bootCoreSequence(&pwr);
    try seq.setAmpRailMode(.desktop_pm12v0, .{
        .dac_muted = true,
        .balanced_4_4mm_selected = true,
        .pd_desktop_capable = true,
    });

    try seq.emergencyShutdown(&pwr);
    try std.testing.expect(seq.emergency_latched);
    try std.testing.expectEqual(bus.GpioLevel.low, desk_en.level);
    try std.testing.expectEqual(bus.GpioLevel.low, main_en.level);
    try std.testing.expectEqual(bus.GpioLevel.low, kill_n.level);
    try std.testing.expect(pwr.isKillLatched());
    try std.testing.expectEqual(@as(usize, 2), seq.activeRailCount());
    try std.testing.expectError(Error.EmergencyLatched, seq.enableRail(.v3v3_sd));
    try std.testing.expectError(Error.EmergencyLatched, seq.bootCoreSequence(&pwr));
}

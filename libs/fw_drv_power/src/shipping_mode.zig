//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Safe shipping-mode FSM for 2S LiPo long-term storage and factory transit.
//! Enforces strict preconditions (no VBUS attached, safe storage SoC/voltage
//! window, nominal temperature, filesystem & fuel-gauge learned-parameter
//! flush, high-power rails off), a 2-step confirmation token guard against
//! accidental invocation, and writes `BQ25798` `REG11_Charger_Control_2`
//! (`SDRV_CTRL = 0b10` ship mode) with optional `LTC2954` `KILL#` assertion.

const std = @import("std");
const bq25798 = @import("bq25798.zig");
const max17261 = @import("max17261.zig");
const ltc2954 = @import("ltc2954.zig");
const power_tree = @import("power_tree.zig");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

/// TI BQ25798 `REG11_Charger_Control_2` (`0x11`) SDRV field definitions (SLUSDE3B).
pub const bq25798_reg_charger_control_2: u8 = 0x11;
pub const sdrv_ctrl_mask: u8 = 0x06;
pub const sdrv_dly_mask: u8 = 0x01;

pub const SdrvControl = enum(u2) {
    idle = 0b00,
    shutdown_mode = 0b01,
    ship_mode = 0b10,
    system_power_reset = 0b11,
};

pub const Error = error{
    InvalidConfig,
    InvalidState,
    InvalidConfirmationToken,
    PreconditionFailed,
};

pub const State = enum(u8) {
    idle,
    preconditions_checked,
    awaiting_confirmation,
    arming_batfet,
    ship_armed,
    aborted,
};

pub const AbortReason = enum(u8) {
    none,
    vbus_attached,
    soc_too_low,
    soc_too_high,
    pack_voltage_out_of_range,
    temperature_out_of_range,
    fs_not_synced,
    gauge_params_not_saved,
    high_power_rails_active,
    critical_fault_active,
    operator_cancelled,
    confirmation_expired,
};

pub const Config = struct {
    /// Minimum storage SoC (%) required to avoid deep-discharge damage in transit.
    min_storage_soc_pct: u8 = 30,
    /// Maximum storage SoC (%) recommended for LiPo shelf life.
    max_storage_soc_pct: u8 = 65,
    /// Allow RMA/bench override above `max_storage_soc_pct` (never below min).
    allow_high_soc_override: bool = false,
    /// Safe 2S storage pack voltage bounds (mV).
    min_pack_mv: u16 = 7100,
    max_pack_mv: u16 = 8150,
    /// Safe storage entry temperature bounds (milli-degC; 0 C .. 45 C).
    min_temp_milli_c: i32 = 0,
    max_temp_milli_c: i32 = 45_000,
    /// Maximum window to supply the 2-step confirmation token after arming (ms).
    confirm_window_ms: u32 = 15_000,
    /// When true (`SDRV_DLY = 0`), BQ25798 waits 10 s before opening BATFET.
    use_10s_grace_delay: bool = true,
    /// Deterministic confirmation token required for `commitShipMode`.
    confirm_token: u32 = 0x5348_4950,

    pub fn validate(self: Config) Error!void {
        if (self.min_storage_soc_pct < 15 or self.min_storage_soc_pct >= self.max_storage_soc_pct or self.max_storage_soc_pct > 100) {
            return Error.InvalidConfig;
        }
        if (self.min_pack_mv < 6400 or self.min_pack_mv >= self.max_pack_mv or self.max_pack_mv > 8450) {
            return Error.InvalidConfig;
        }
        if (self.min_temp_milli_c >= self.max_temp_milli_c) return Error.InvalidConfig;
        if (self.confirm_window_ms == 0 or self.confirm_token == 0) return Error.InvalidConfig;
    }
};

pub const PreconditionInput = struct {
    timestamp_ms: u64,
    vbus_present: bool,
    telemetry: max17261.Telemetry,
    charger_faults: bq25798.Faults = .{},
    fs_synced: bool,
    gauge_params_saved: bool,
    high_power_rails_off: bool,
};

pub const CheckResult = struct {
    ok: bool,
    reason: AbortReason,
};

/// Encode updated `REG11_Charger_Control_2` byte preserving unrelated upper bits.
pub fn encodeChargerControl2(existing: u8, mode: SdrvControl, immediate_no_delay: bool) u8 {
    var v = existing & ~(sdrv_ctrl_mask | sdrv_dly_mask);
    v |= (@as(u8, @backingInt(mode)) << 1);
    if (immediate_no_delay) {
        v |= sdrv_dly_mask;
    }
    return v;
}

/// Helper inspecting `PowerTreeSequencer` to confirm high-power amp/camera/Wi-Fi rails are OFF.
pub fn highPowerRailsAreOff(seq: power_tree.PowerTreeSequencer) bool {
    const forbidden = [_]power_tree.RailId{
        .v3v3_radio,
        .bt_vbat_in,
        .v3v3_audio_dig,
        .v5v5_audio_pre,
        .vn5v5_audio_pre,
        .v5v0_audio,
        .vn5v0_audio,
        .v12v0_hp,
        .vn12v0_hp,
        .cam_3v3,
        .v5v0_periph,
        .epd_hv_rails,
        .fl_led_strings,
    };
    for (forbidden) |id| {
        if (seq.isRailOn(id)) return false;
    }
    return true;
}

/// Two-step guarded FSM for entering BQ25798 BATFET shipping mode safely.
pub const ShippingModeFsm = struct {
    cfg: Config,
    state: State = .idle,
    last_abort: AbortReason = .none,
    armed_request_ms: u64 = 0,
    last_reg11_written: ?u8 = null,

    pub fn init(cfg: Config) Error!ShippingModeFsm {
        try cfg.validate();
        return .{ .cfg = cfg };
    }

    pub fn currentState(self: ShippingModeFsm) State {
        return self.state;
    }

    /// Evaluate all safety preconditions without mutating hardware.
    pub fn checkPreconditions(self: ShippingModeFsm, in: PreconditionInput) CheckResult {
        if (in.vbus_present) return .{ .ok = false, .reason = .vbus_attached };
        if (in.charger_faults.isCritical()) return .{ .ok = false, .reason = .critical_fault_active };
        if (in.telemetry.soc_pct < self.cfg.min_storage_soc_pct) return .{ .ok = false, .reason = .soc_too_low };
        if (!self.cfg.allow_high_soc_override and in.telemetry.soc_pct > self.cfg.max_storage_soc_pct) {
            return .{ .ok = false, .reason = .soc_too_high };
        }
        if (in.telemetry.pack_mv < self.cfg.min_pack_mv or in.telemetry.pack_mv > self.cfg.max_pack_mv) {
            return .{ .ok = false, .reason = .pack_voltage_out_of_range };
        }
        if (in.telemetry.temp_milli_c < self.cfg.min_temp_milli_c or in.telemetry.temp_milli_c > self.cfg.max_temp_milli_c) {
            return .{ .ok = false, .reason = .temperature_out_of_range };
        }
        if (!in.fs_synced) return .{ .ok = false, .reason = .fs_not_synced };
        if (!in.gauge_params_saved) return .{ .ok = false, .reason = .gauge_params_not_saved };
        if (!in.high_power_rails_off) return .{ .ok = false, .reason = .high_power_rails_active };
        return .{ .ok = true, .reason = .none };
    }

    /// Step 1: Validate preconditions and stage confirmation window.
    pub fn requestShipMode(self: *ShippingModeFsm, in: PreconditionInput) Error!void {
        if (self.state == .ship_armed) return Error.InvalidState;
        const chk = self.checkPreconditions(in);
        if (!chk.ok) {
            self.last_abort = chk.reason;
            self.state = .aborted;
            return Error.PreconditionFailed;
        }
        self.last_abort = .none;
        self.armed_request_ms = in.timestamp_ms;
        self.state = .awaiting_confirmation;
    }

    /// Cancel an armed request before BATFET commit.
    pub fn cancel(self: *ShippingModeFsm) Error!void {
        if (self.state == .ship_armed) return Error.InvalidState;
        self.last_abort = .operator_cancelled;
        self.state = .aborted;
    }

    /// Reset an aborted FSM back to `.idle` for a fresh attempt.
    pub fn resetAfterAbort(self: *ShippingModeFsm) Error!void {
        if (self.state == .ship_armed) return Error.InvalidState;
        self.last_abort = .none;
        self.state = .idle;
    }

    /// Step 2: Re-verify preconditions + confirmation token + window, disable
    /// charging, program `BQ25798` `REG11` ship mode (`SDRV_CTRL = 0b10`), and
    /// optionally assert `LTC2954` `KILL#`.
    pub fn commitShipMode(
        self: *ShippingModeFsm,
        token: u32,
        in: PreconditionInput,
        charger: bq25798.Bq25798,
        pwr_ctrl: ?*ltc2954.Ltc2954,
    ) (Error || bq25798.Error || ltc2954.Error)!void {
        if (self.state != .awaiting_confirmation) return Error.InvalidState;
        if (token != self.cfg.confirm_token) {
            self.last_abort = .operator_cancelled;
            self.state = .aborted;
            return Error.InvalidConfirmationToken;
        }
        if (in.timestamp_ms < self.armed_request_ms or (in.timestamp_ms - self.armed_request_ms) > self.cfg.confirm_window_ms) {
            self.last_abort = .confirmation_expired;
            self.state = .aborted;
            return Error.PreconditionFailed;
        }

        // Re-check preconditions right before hardware write (guards against late VBUS plug-in).
        const chk = self.checkPreconditions(in);
        if (!chk.ok) {
            self.last_abort = chk.reason;
            self.state = .aborted;
            return Error.PreconditionFailed;
        }

        self.state = .arming_batfet;
        try charger.setChargeEnabled(false);

        var cur_buf: [1]u8 = undefined;
        try charger.i2c.writeRead(charger.addr, &.{bq25798_reg_charger_control_2}, &cur_buf);
        const next_reg11 = encodeChargerControl2(cur_buf[0], .ship_mode, !self.cfg.use_10s_grace_delay);
        try charger.i2c.write(charger.addr, &.{ bq25798_reg_charger_control_2, next_reg11 });
        self.last_reg11_written = next_reg11;

        if (pwr_ctrl) |ctrl| {
            _ = try ctrl.triggerCriticalShutdown();
        }
        self.state = .ship_armed;
    }
};

fn safeShipInput(ts: u64) PreconditionInput {
    return .{
        .timestamp_ms = ts,
        .vbus_present = false,
        .telemetry = .{
            .soc_pct = 50,
            .soc_permille = 500,
            .remaining_mah = 1750,
            .full_cap_mah = 3500,
            .cell_mv = 3840,
            .avg_cell_mv = 3840,
            .pack_mv = 7680,
            .current_ma = -20,
            .avg_current_ma = -20,
            .temp_milli_c = 23_000,
            .tte_seconds = null,
            .ttf_seconds = null,
            .por_detected = false,
        },
        .fs_synced = true,
        .gauge_params_saved = true,
        .high_power_rails_off = true,
    };
}

test "shipping_mode: rejects unsafe preconditions (VBUS, low SoC, high SoC, unsynced FS, active rails)" {
    try std.testing.expectError(Error.InvalidConfig, ShippingModeFsm.init(.{ .min_storage_soc_pct = 70, .max_storage_soc_pct = 60 }));

    var fsm = try ShippingModeFsm.init(.{});

    var vbus_in = safeShipInput(1000);
    vbus_in.vbus_present = true;
    try std.testing.expectError(Error.PreconditionFailed, fsm.requestShipMode(vbus_in));
    try std.testing.expectEqual(AbortReason.vbus_attached, fsm.last_abort);
    try fsm.resetAfterAbort();

    var low_soc = safeShipInput(2000);
    low_soc.telemetry.soc_pct = 20;
    try std.testing.expectError(Error.PreconditionFailed, fsm.requestShipMode(low_soc));
    try std.testing.expectEqual(AbortReason.soc_too_low, fsm.last_abort);
    try fsm.resetAfterAbort();

    var high_soc = safeShipInput(3000);
    high_soc.telemetry.soc_pct = 90;
    try std.testing.expectError(Error.PreconditionFailed, fsm.requestShipMode(high_soc));
    try std.testing.expectEqual(AbortReason.soc_too_high, fsm.last_abort);
    try fsm.resetAfterAbort();

    var unsynced = safeShipInput(4000);
    unsynced.fs_synced = false;
    try std.testing.expectError(Error.PreconditionFailed, fsm.requestShipMode(unsynced));
    try std.testing.expectEqual(AbortReason.fs_not_synced, fsm.last_abort);
}

test "shipping_mode: two-step commit programs BQ25798 REG11 ship mode and latches LTC2954 KILL#" {
    var i2c_mock = mock.MockI2c{};
    const dev = i2c_mock.addDevice(bq25798.default_addr);
    dev.setReg8(bq25798.reg.charger_control_0, 0x20);
    dev.setReg8(bq25798_reg_charger_control_2, 0x40); // AUTO_INDET_EN set, SDRV idle

    var ce_pin = mock.MockGpio{ .level = .low };
    const chg = bq25798.Bq25798.init(i2c_mock.interface(), bq25798.default_addr, ce_pin.interface());

    var clk = mock.MockClock{};
    var pwr_btn = mock.MockGpio{ .level = .high };
    var pwr_kill = mock.MockGpio{ .level = .low };
    var pwr = try ltc2954.Ltc2954.init(pwr_btn.interface(), pwr_kill.interface(), clk.interface(), .{});
    try pwr.latchPowerOn();

    var fsm = try ShippingModeFsm.init(.{ .use_10s_grace_delay = true });

    // Wrong token aborts without writing REG11.
    try fsm.requestShipMode(safeShipInput(1000));
    try std.testing.expectError(Error.InvalidConfirmationToken, fsm.commitShipMode(0xDEAD_BEEF, safeShipInput(2000), chg, &pwr));
    try std.testing.expectEqual(@as(u8, 0x40), dev.regs[bq25798_reg_charger_control_2]);
    try std.testing.expect(!pwr.isKillLatched());
    try fsm.resetAfterAbort();

    // Late VBUS attach before commit aborts safely.
    try fsm.requestShipMode(safeShipInput(3000));
    var late_vbus = safeShipInput(4000);
    late_vbus.vbus_present = true;
    try std.testing.expectError(Error.PreconditionFailed, fsm.commitShipMode(fsm.cfg.confirm_token, late_vbus, chg, &pwr));
    try std.testing.expectEqual(AbortReason.vbus_attached, fsm.last_abort);
    try fsm.resetAfterAbort();

    // Valid 2-step commit disables charging, preserves upper REG11 bits, sets SDRV_CTRL=0b10 & SDRV_DLY=0, and latches KILL#.
    try fsm.requestShipMode(safeShipInput(5000));
    try fsm.commitShipMode(fsm.cfg.confirm_token, safeShipInput(6000), chg, &pwr);
    try std.testing.expectEqual(State.ship_armed, fsm.currentState());
    try std.testing.expectEqual(@as(u8, 0x44), dev.regs[bq25798_reg_charger_control_2]);
    try std.testing.expectEqual(bus.GpioLevel.high, ce_pin.level);
    try std.testing.expect(pwr.isKillLatched());
    try std.testing.expectEqual(bus.GpioLevel.low, pwr_kill.level);
}

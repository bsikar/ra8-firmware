//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public facade for `fw_drv_power`: pure-Zig power, thermal, USB-C PD IC
//! drivers (`BQ25798`, `MAX17261`, `TPS25751S`, `TMP1075`, `LTC2954`), and the
//! Rev 1.1 25-rail power-tree sequencer (`PowerTreeSequencer`) over minimal
//! allocation-free bus traits (`I2cBus`, `GpioPin`, `Clock`).

const std = @import("std");

pub const bus = @import("bus.zig");
pub const mock = @import("mock.zig");
pub const bq25798 = @import("bq25798.zig");
pub const max17261 = @import("max17261.zig");
pub const tps25751s = @import("tps25751s.zig");
pub const tmp1075 = @import("tmp1075.zig");
pub const ltc2954 = @import("ltc2954.zig");
pub const power_tree = @import("power_tree.zig");

pub const BusError = bus.BusError;
pub const I2cBus = bus.I2cBus;
pub const GpioError = bus.GpioError;
pub const GpioLevel = bus.GpioLevel;
pub const GpioPin = bus.GpioPin;
pub const Clock = bus.Clock;

pub const Bq25798 = bq25798.Bq25798;
pub const Max17261 = max17261.Max17261;
pub const Tps25751s = tps25751s.Tps25751s;
pub const Tmp1075 = tmp1075.Tmp1075;
pub const Ltc2954 = ltc2954.Ltc2954;
pub const PowerTreeSequencer = power_tree.PowerTreeSequencer;

/// Combined desktop-amp power and thermal gate across PD and TMP1075 state.
pub fn desktopAmpAllowed(pd_contract: tps25751s.Contract, thermal: tmp1075.ThermalPolicy) bool {
    return pd_contract.desktop_amp_capable and thermal.desktopAmpAllowed();
}

test {
    _ = bus;
    _ = mock;
    _ = bq25798;
    _ = max17261;
    _ = tps25751s;
    _ = tmp1075;
    _ = ltc2954;
    _ = power_tree;
}

test "integration: BQ25798 over TPS25751S 4CC proxy + TMP1075 escalation + LTC2954 KILL# latch" {
    var i2c_mock = mock.MockI2c{};
    const i2c = i2c_mock.interface();

    var private_charger = mock.MockI2cDevice{ .addr = bq25798.default_addr, .present = true };
    private_charger.setReg8(bq25798.reg.part_info, (@as(u8, bq25798.part_number_bq25798) << 3) | 0x01);
    private_charger.setReg16Be(bq25798.reg.vbus_adc, 20_010);
    private_charger.setReg16Be(bq25798.reg.vbat_adc, 7820);
    private_charger.setReg16Be(bq25798.reg.vsys_adc, 7900);
    private_charger.setReg16Be(bq25798.reg.ibat_adc, 1500);

    const pd_dev = i2c_mock.addDevice(tps25751s.default_addr_port_a);
    pd_dev.block_mode = true;
    pd_dev.proxy_target = &private_charger;
    pd_dev.setBlock(tps25751s.reg.mode, "APP ");
    pd_dev.setBlock(tps25751s.reg.power_status, &.{ 0x03 | (0x02 << 2), 0x00 });
    var pdo_buf: [6]u8 = @splat(0);
    std.mem.writeInt(u32, pdo_buf[0..4], tps25751s.Pdo.encodeFixed(20_000, 3000), .little);
    pd_dev.setBlock(tps25751s.reg.active_contract_pdo, &pdo_buf);
    var rdo_buf: [6]u8 = @splat(0);
    std.mem.writeInt(u32, rdo_buf[0..4], tps25751s.Rdo.encodeFixed(4, 3000, 3000, false), .little);
    pd_dev.setBlock(tps25751s.reg.active_contract_rdo, &rdo_buf);
    const zero_ev: [11]u8 = @splat(0);
    pd_dev.setBlock(tps25751s.reg.int_event1, &zero_ev);
    pd_dev.setBlock(tps25751s.reg.liquid_detection, &.{ 0x00, 0x00 });

    const temp_dev = i2c_mock.addDevice(tmp1075.default_addr);
    temp_dev.word16_mode = true;
    temp_dev.word16_big_endian = true;
    temp_dev.setReg16Be(tmp1075.reg.die_id, 0x7500);
    temp_dev.setReg16Be(tmp1075.reg.temp, try tmp1075.encodeTempRaw(35_000));

    var ce_pin = mock.MockGpio{ .level = .high };
    var pwr_int = mock.MockGpio{ .level = .high };
    var pwr_kill = mock.MockGpio{ .level = .low };
    var main_en = mock.MockGpio{ .level = .low };
    var desk_en = mock.MockGpio{ .level = .low };
    var rail_sel = mock.MockGpio{ .level = .low };
    var clk = mock.MockClock{};

    var pd = try Tps25751s.init(i2c, tps25751s.default_addr_port_a, null, null);
    var pd_proxy = pd.i2cProxy(clk.interface());
    const charger = Bq25798.init(pd_proxy.interface(), bq25798.default_addr, ce_pin.interface());
    const sensor = Tmp1075.init(i2c, tmp1075.default_addr, null);
    var policy = try tmp1075.ThermalPolicy.init(.{});
    var pwr = try Ltc2954.init(pwr_int.interface(), pwr_kill.interface(), clk.interface(), .{});
    var seq = PowerTreeSequencer.init(.{
        .main_pwr_en = main_en.interface(),
        .audio_desk_en = desk_en.interface(),
        .audio_hp_rail_sel = rail_sel.interface(),
    }, clk.interface());

    try seq.bootCoreSequence(&pwr);
    try std.testing.expectEqual(@as(u3, 1), try charger.verifyPartId());
    try charger.configure(.{ .charge_voltage_mv = 12_600, .charge_current_ma = 3500, .enable_charge = true });
    try std.testing.expectEqual(@as(u16, 840), private_charger.getReg16Be(bq25798.reg.charge_voltage_limit));
    try std.testing.expectEqual(@as(u16, 200), private_charger.getReg16Be(bq25798.reg.charge_current_limit));
    const adc = try charger.readAdc();
    try std.testing.expectEqual(@as(u16, 20_010), adc.vbus_mv);
    try std.testing.expectEqual(@as(i16, 1500), adc.ibat_ma);

    const ct = try pd.pollContract();
    _ = policy.evaluate(try sensor.readTempMilliC());
    try std.testing.expect(desktopAmpAllowed(ct, policy));
    try seq.setAmpRailMode(.desktop_pm12v0, .{
        .dac_muted = true,
        .balanced_4_4mm_selected = true,
        .pd_desktop_capable = ct.desktop_amp_capable,
        .thermal_desktop_allowed = policy.desktopAmpAllowed(),
    });
    try std.testing.expectEqual(GpioLevel.high, desk_en.level);
    try std.testing.expectEqual(GpioLevel.high, rail_sel.level);

    temp_dev.setReg16Be(tmp1075.reg.temp, try tmp1075.encodeTempRaw(52_000));
    try std.testing.expectEqual(tmp1075.ThermalTier.hot_disable_desktop_amp, policy.evaluate(try sensor.readTempMilliC()));
    try std.testing.expect(!desktopAmpAllowed(ct, policy));
    try seq.setAmpRailMode(.portable_pm5v, .{
        .dac_muted = true,
        .balanced_4_4mm_selected = true,
        .pd_desktop_capable = ct.desktop_amp_capable,
        .thermal_desktop_allowed = policy.desktopAmpAllowed(),
    });
    try std.testing.expectEqual(GpioLevel.low, desk_en.level);

    temp_dev.setReg16Be(tmp1075.reg.temp, try tmp1075.encodeTempRaw(61_000));
    if (policy.evaluate(try sensor.readTempMilliC()) == .critical_shutdown) {
        try charger.setChargeEnabled(false);
        try seq.emergencyShutdown(&pwr);
    }
    try std.testing.expectEqual(GpioLevel.high, ce_pin.level);
    try std.testing.expectEqual(GpioLevel.low, main_en.level);
    try std.testing.expect(pwr.isKillLatched());
    try std.testing.expectEqual(GpioLevel.low, pwr_kill.level);
}

test "integration: MAX17261 15%/8% low-battery nag coordinates with BQ25798 charge enable" {
    var i2c_mock = mock.MockI2c{};
    const i2c = i2c_mock.interface();

    const fg_dev = i2c_mock.addDevice(max17261.default_addr);
    fg_dev.word16_mode = true;
    fg_dev.setReg16Le(max17261.reg.status, 0);
    fg_dev.setReg16Le(max17261.reg.rep_soc, 15 << 8);
    fg_dev.setReg16Le(max17261.reg.vcell, 45440);
    fg_dev.setReg16Le(max17261.reg.tte, 320);
    fg_dev.setReg16Le(max17261.reg.ttf, 0xFFFF);

    const fg = try Max17261.init(i2c, max17261.default_addr, 10, 2);
    var nag = max17261.NagPolicy{};

    const t_low = try fg.readTelemetry();
    try std.testing.expectEqual(max17261.NagLevel.low, nag.step(t_low.soc_pct, false));

    fg_dev.setReg16Le(max17261.reg.rep_soc, 8 << 8);
    const t_crit = try fg.readTelemetry();
    try std.testing.expectEqual(max17261.NagLevel.critical, nag.step(t_crit.soc_pct, false));

    try std.testing.expectEqual(max17261.NagLevel.none, nag.step(t_crit.soc_pct, true));
    try std.testing.expect(!nag.low_raised);
    try std.testing.expect(!nag.critical_raised);
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_smbus_cov`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const ra8_io = @import("ra8_io");
const mocks = @import("ra8_test_mocks");
const p = @import("periph_test_helpers.zig");
const soc = @import("ra8_regs");

const t_byte_unset: u8 = 0xFF;
const t_block_cap: usize = 256;
const cov_target: u8 = 0x40;
const cov_cmd: u8 = 0x10;

var state_bus: p.Ra8IoI2cBus = .{};

fn i3cRegs(ch: u8) *volatile soc.i3c_i2c.RI3cI2cRegs {
    return @ptrCast(soc.i3c_i2c.i3c_i2c_regs(ch).?);
}

fn bindBus(out: *p.Ra8I2cBusOps) !void {
    const iic_cfg: p.Ra8I3cCfg = .{
        .mode = p.ra8_i3c_mode_i2c,
        .bus_hz = @as(u32, p.ra8_i3c_i2c_speed_fast),
        .pclka_hz = 60000000,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_i3c_init(0, &iic_cfg));
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_i2c_bus_bind_i3c(&state_bus, 0));
    try std.testing.expectEqual(err.ok, ra8_io.abi.ra8_io_i2c_bus_as_ops(&state_bus, out));
}

fn makeCfg(pec_enabled: bool) !p.Ra8SmbusCfg {
    var cfg: p.Ra8SmbusCfg = .{
        .bus = .{},
        .pec_enabled = pec_enabled,
    };
    try bindBus(&cfg.bus);
    return cfg;
}

fn prepPec(pec_enabled: bool) !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();
    const cfg = try makeCfg(pec_enabled);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_init(&cfg));
}

fn primeIicB() void {
    const reg = i3cRegs(0);
    reg.NTST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0);
    reg.BCST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref);
}

fn resetToUninit() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();
}

test "ra8_smbus_receive_byte: not_initialized guard (line 213)" {
    resetToUninit();
    var out: u8 = 0;
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_smbus_receive_byte(cov_target, &out));
}

test "ra8_smbus_write_byte_data: not_initialized guard (line 242)" {
    resetToUninit();
    try std.testing.expectEqual(
        err.not_initialized,
        hal.abi.ra8_smbus_write_byte_data(cov_target, cov_cmd, 0xA5),
    );
}

test "ra8_smbus_read_byte_data: not_initialized guard (line 262)" {
    resetToUninit();
    var out: u8 = 0;
    try std.testing.expectEqual(
        err.not_initialized,
        hal.abi.ra8_smbus_read_byte_data(cov_target, cov_cmd, &out),
    );
}

test "ra8_smbus_block_write: not_initialized guard (line 296)" {
    resetToUninit();
    const payload = [1]u8{0xA5};
    try std.testing.expectEqual(
        err.not_initialized,
        hal.abi.ra8_smbus_block_write(cov_target, cov_cmd, &payload, 1),
    );
}

test "ra8_smbus_block_read: not_initialized guard (line 330)" {
    resetToUninit();
    var buf = [4]u8{ 0, 0, 0, 0 };
    var got: u8 = 0;
    try std.testing.expectEqual(
        err.not_initialized,
        hal.abi.ra8_smbus_block_read(cov_target, cov_cmd, &buf, 4, &got),
    );
}

test "ra8_smbus_receive_byte: propagates ra8_i3c_read error (line 219)" {
    try prepPec(false);
    var out: u8 = 0;
    try std.testing.expectEqual(err.busy, hal.abi.ra8_smbus_receive_byte(cov_target, &out));
}

test "ra8_smbus_read_byte_data: propagates ra8_i3c_transfer error (line 270)" {
    try prepPec(false);
    var out: u8 = 0;
    try std.testing.expectEqual(err.busy, hal.abi.ra8_smbus_read_byte_data(cov_target, cov_cmd, &out));
}

test "ra8_smbus_block_read: propagates ra8_i3c_transfer error (line 343)" {
    try prepPec(false);
    var buf = [4]u8{ 0, 0, 0, 0 };
    var got: u8 = 0;
    try std.testing.expectEqual(err.busy, hal.abi.ra8_smbus_block_read(cov_target, cov_cmd, &buf, 4, &got));
}

test "ra8_smbus_alert_dispatch: propagates ra8_i3c_read error (line 396)" {
    try prepPec(false);
    try std.testing.expectEqual(err.busy, hal.abi.ra8_smbus_alert_dispatch());
}

test "ra8_smbus_read_byte_data: PEC mismatch path (lines 273-281)" {
    try prepPec(true);
    primeIicB();
    var out: u8 = t_byte_unset;
    try std.testing.expectEqual(
        err.crc_mismatch,
        hal.abi.ra8_smbus_read_byte_data(cov_target, cov_cmd, &out),
    );
    try std.testing.expectEqual(@as(u8, 0xFF), out);
}

test "ra8_smbus_block_read: PEC mismatch path (lines 354-366)" {
    try prepPec(true);
    primeIicB();
    var buf: [t_block_cap]u8 = @splat(0);
    var out_len: u8 = 0;
    try std.testing.expectEqual(
        err.crc_mismatch,
        hal.abi.ra8_smbus_block_read(cov_target, cov_cmd, &buf, 255, &out_len),
    );
}

test "ra8_smbus_block_read: count > cap returns invalid_size (line 348)" {
    try prepPec(false);
    primeIicB();
    var buf: u8 = 0;
    var out_len: u8 = 0;
    try std.testing.expectEqual(
        err.invalid_size,
        hal.abi.ra8_smbus_block_read(cov_target, cov_cmd, @ptrCast(&buf), 1, &out_len),
    );
    try std.testing.expectEqual(@as(u8, 0x81), out_len);
}

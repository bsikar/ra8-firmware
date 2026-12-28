// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_smbus`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const ra8_io = @import("ra8_io");
const mocks = @import("ra8_test_mocks");
const p = @import("periph_test_helpers.zig");
const soc = @import("ra8_regs");

const t_byte_unset: u8 = 0xFF;
const t_marker_seed: i32 = 42;
const t_block_cap: usize = 256;

const smbus_test_target: u8 = 0x40;
const smbus_test_cmd: u8 = 0x10;
const smbus_test_data_a: u8 = 0xA5;
const smbus_test_data_b: u8 = 0x5A;

var state_bus: p.Ra8IoI2cBus = .{};

var alert_count: i32 = 0;
var alert_addr: u8 = 0;
var alert_stat: u8 = 0;
var alert_ctx: ?*anyopaque = null;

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

fn primeIicB() void {
    const reg = i3cRegs(0);
    reg.NTST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0);
    reg.BCST = @as(u32, soc.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref);
}

fn prepPec(pec_enabled: bool) !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();
    const cfg = try makeCfg(pec_enabled);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_init(&cfg));
}

fn stubAlert(ctx: ?*anyopaque, target_7b: u8, status: u8) callconv(.c) void {
    alert_count += 1;
    alert_addr = target_7b;
    alert_stat = status;
    alert_ctx = ctx;
}

test "ra8_smbus_pec: NULL or zero-length returns init value 0" {
    try std.testing.expectEqual(@as(u8, 0), hal.abi.ra8_smbus_pec(null, 0));
    const one: u8 = 0xFF;
    try std.testing.expectEqual(@as(u8, 0), hal.abi.ra8_smbus_pec(@ptrCast(&one), 0));
    try std.testing.expectEqual(@as(u8, 0), hal.abi.ra8_smbus_pec(null, 5));
}

test "ra8_smbus_pec: known CRC-8/SMBus vectors" {
    const v_zero: u8 = 0x00;
    try std.testing.expectEqual(@as(u8, 0), hal.abi.ra8_smbus_pec(@ptrCast(&v_zero), 1));

    const v_one: u8 = 0x01;
    try std.testing.expectEqual(@as(u8, 0x07), hal.abi.ra8_smbus_pec(@ptrCast(&v_one), 1));

    const v_ff: u8 = 0xFF;
    try std.testing.expectEqual(@as(u8, 0xF3), hal.abi.ra8_smbus_pec(@ptrCast(&v_ff), 1));

    const check = "123456789";
    try std.testing.expectEqual(@as(u8, 0xF4), hal.abi.ra8_smbus_pec(check.ptr, 9));
}

test "ra8_smbus_init: NULL cfg rejected" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_smbus_init(null));
}

test "ra8_smbus_init: incomplete bus seam rejected" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();

    var bad = try makeCfg(false);
    bad.bus.write = null;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_smbus_init(&bad));
    bad = try makeCfg(false);
    bad.bus.read = null;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_smbus_init(&bad));
    bad = try makeCfg(false);
    bad.bus.transfer = null;
    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_smbus_init(&bad));
}

test "ra8_smbus_deinit: not_initialized when never inited" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_smbus_deinit());
}

test "ra8_smbus_init -> deinit cycle" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();
    const cfg = try makeCfg(false);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_init(&cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_deinit());
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_smbus_deinit());
}

test "ra8_smbus_send_byte: 1 byte payload, no PEC" {
    try prepPec(false);
    primeIicB();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_send_byte(smbus_test_target, smbus_test_data_a));
    try std.testing.expectEqual(@as(u32, smbus_test_data_a), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_send_byte: PEC enabled appends one extra byte" {
    try prepPec(true);
    primeIicB();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_send_byte(smbus_test_target, smbus_test_data_a));
    const frame = [2]u8{ 0x80, smbus_test_data_a };
    const expect = hal.abi.ra8_smbus_pec(&frame, 2);
    try std.testing.expectEqual(@as(u32, expect), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_send_byte: not_initialized when init missing" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();
    try std.testing.expectEqual(
        err.not_initialized,
        hal.abi.ra8_smbus_send_byte(smbus_test_target, smbus_test_data_a),
    );
}

test "ra8_smbus_receive_byte: no PEC, 1 byte returned" {
    try prepPec(false);
    primeIicB();
    var out: u8 = t_byte_unset;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_receive_byte(smbus_test_target, &out));
}

test "ra8_smbus_receive_byte: NULL out_data rejected" {
    try prepPec(false);
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_smbus_receive_byte(smbus_test_target, null));
}

test "ra8_smbus_receive_byte: PEC mismatch detected" {
    try prepPec(true);
    primeIicB();
    var out: u8 = 0;
    try std.testing.expectEqual(err.crc_mismatch, hal.abi.ra8_smbus_receive_byte(smbus_test_target, &out));
}

test "ra8_smbus_write_byte_data: cmd + data, no PEC" {
    try prepPec(false);
    primeIicB();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_smbus_write_byte_data(smbus_test_target, smbus_test_cmd, smbus_test_data_a),
    );
    try std.testing.expectEqual(@as(u32, smbus_test_data_a), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_write_byte_data: PEC trailing byte present" {
    try prepPec(true);
    primeIicB();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_smbus_write_byte_data(smbus_test_target, smbus_test_cmd, smbus_test_data_a),
    );
    const frame = [3]u8{ 0x80, smbus_test_cmd, smbus_test_data_a };
    const expect = hal.abi.ra8_smbus_pec(&frame, 3);
    try std.testing.expectEqual(@as(u32, expect), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_read_byte_data: combined xfer, no PEC" {
    try prepPec(false);
    primeIicB();
    var out: u8 = t_byte_unset;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_smbus_read_byte_data(smbus_test_target, smbus_test_cmd, &out),
    );
}

test "ra8_smbus_read_byte_data: NULL out rejected" {
    try prepPec(false);
    try std.testing.expectEqual(
        err.null_ptr,
        hal.abi.ra8_smbus_read_byte_data(smbus_test_target, smbus_test_cmd, null),
    );
}

test "ra8_smbus_block_write: cmd + count + data, no PEC" {
    try prepPec(false);
    primeIicB();
    const payload = [2]u8{ smbus_test_data_a, smbus_test_data_b };
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_smbus_block_write(smbus_test_target, smbus_test_cmd, &payload, 2),
    );
    try std.testing.expectEqual(@as(u32, smbus_test_data_b), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_block_write: zero len + null payload rejected" {
    try prepPec(false);
    const payload = [1]u8{smbus_test_data_a};
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_smbus_block_write(smbus_test_target, smbus_test_cmd, &payload, 0),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        hal.abi.ra8_smbus_block_write(smbus_test_target, smbus_test_cmd, null, 1),
    );
}

test "ra8_smbus_block_write: PEC trailing byte present" {
    try prepPec(true);
    primeIicB();
    const payload = [2]u8{ smbus_test_data_a, smbus_test_data_b };
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_smbus_block_write(smbus_test_target, smbus_test_cmd, &payload, 2),
    );
    const frame = [5]u8{ 0x80, smbus_test_cmd, 2, smbus_test_data_a, smbus_test_data_b };
    const expect = hal.abi.ra8_smbus_pec(&frame, 5);
    try std.testing.expectEqual(@as(u32, expect), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_block_read: happy path" {
    try prepPec(false);
    primeIicB();
    var buf: [t_block_cap]u8 = @splat(0);
    var got: u8 = t_byte_unset;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_smbus_block_read(smbus_test_target, smbus_test_cmd, &buf, 255, &got),
    );
}

test "ra8_smbus_block_read: NULL buf / out_len / cap == 0" {
    try prepPec(false);
    var buf: u8 = 0;
    var got: u8 = 0;
    try std.testing.expectEqual(
        err.null_ptr,
        hal.abi.ra8_smbus_block_read(smbus_test_target, smbus_test_cmd, null, 4, &got),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        hal.abi.ra8_smbus_block_read(smbus_test_target, smbus_test_cmd, @ptrCast(&buf), 4, null),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_smbus_block_read(smbus_test_target, smbus_test_cmd, @ptrCast(&buf), 0, &got),
    );
}

test "ra8_smbus_alert: register + dispatch fires callback" {
    try prepPec(false);
    primeIicB();

    var marker: i32 = t_marker_seed;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_alert_register_callback(stubAlert, &marker));

    alert_count = 0;
    alert_ctx = null;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_alert_dispatch());
    try std.testing.expectEqual(@as(i32, 1), alert_count);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&marker)), alert_ctx);
    _ = alert_addr;
    _ = alert_stat;
}

test "ra8_smbus_alert_dispatch: no callback installed -> ok" {
    try prepPec(false);
    primeIicB();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_alert_register_callback(null, null));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_smbus_alert_dispatch());
}

test "ra8_smbus_alert: not_initialized when init missing" {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_smbus_deinit();
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_smbus_alert_register_callback(stubAlert, null));
    try std.testing.expectEqual(err.not_initialized, hal.abi.ra8_smbus_alert_dispatch());
}

test "smbus MC/DC: ra8_smbus_pec 2-cond null+len decision" {
    const one: u8 = 0x01;
    try std.testing.expectEqual(@as(u8, 0x07), hal.abi.ra8_smbus_pec(@ptrCast(&one), 1));
    try std.testing.expectEqual(@as(u8, 0), hal.abi.ra8_smbus_pec(null, 5));
    try std.testing.expectEqual(@as(u8, 0), hal.abi.ra8_smbus_pec(@ptrCast(&one), 0));
}

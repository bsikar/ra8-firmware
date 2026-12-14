// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_smbus.c`.

const std = @import("std");
const c = @import("c");
const ra8_io = @import("ra8_io");
const soc = @import("soc_ra8");

const k_t_byte_unset: u8 = 0xFF;
const k_t_marker_seed: i32 = 42;
const k_t_block_cap: usize = 256;

const k_smbus_test_target: u8 = 0x40;
const k_smbus_test_cmd: u8 = 0x10;
const k_smbus_test_data_a: u8 = 0xA5;
const k_smbus_test_data_b: u8 = 0x5A;

var s_bus: c.ra8_io_i2c_bus_t = std.mem.zeroes(c.ra8_io_i2c_bus_t);

var s_alert_count: i32 = 0;
var s_alert_addr: u8 = 0;
var s_alert_stat: u8 = 0;
var s_alert_ctx: ?*anyopaque = null;

fn i3cRegs(ch: u8) *volatile soc.i3c_i2c.r_i3c_i2c_regs_t {
    return @ptrCast(soc.i3c_i2c.i3c_i2c_regs(ch).?);
}

fn bindBus(out: *c.ra8_i2c_bus_ops_t) !void {
    const iic_cfg: c.ra8_i3c_cfg_t = .{
        .mode = c.k_ra8_i3c_mode_i2c,
        .bus_hz = @as(u32, c.k_ra8_i3c_i2c_speed_fast),
        .pclka_hz = 60000000,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(0, &iic_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_i3c_compat.ra8_io_i2c_bus_bind_i3c_compat(@ptrCast(&s_bus), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_i2c_bus_as_ops(&s_bus, out));
}

fn makeCfg(pec_enabled: bool) !c.ra8_smbus_cfg_t {
    var cfg: c.ra8_smbus_cfg_t = .{
        .bus = std.mem.zeroes(c.ra8_i2c_bus_ops_t),
        .pec_enabled = pec_enabled,
    };
    try bindBus(&cfg.bus);
    return cfg;
}

fn primeIicB() void {
    const reg = i3cRegs(0);
    reg.NTST = @as(u32, soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0);
    reg.BCST = @as(u32, soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref);
}

fn prepPec(pec_enabled: bool) !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();
    const cfg = try makeCfg(pec_enabled);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_init(&cfg));
}

fn stubAlert(ctx: ?*anyopaque, target_7b: u8, status: u8) callconv(.c) void {
    s_alert_count += 1;
    s_alert_addr = target_7b;
    s_alert_stat = status;
    s_alert_ctx = ctx;
}

test "ra8_smbus_pec: NULL or zero-length returns init value 0" {
    try std.testing.expectEqual(@as(u8, 0), c.ra8_smbus_pec(null, 0));
    const one: u8 = 0xFF;
    try std.testing.expectEqual(@as(u8, 0), c.ra8_smbus_pec(&one, 0));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_smbus_pec(null, 5));
}

test "ra8_smbus_pec: known CRC-8/SMBus vectors" {
    const v_zero: u8 = 0x00;
    try std.testing.expectEqual(@as(u8, 0), c.ra8_smbus_pec(&v_zero, 1));

    const v_one: u8 = 0x01;
    try std.testing.expectEqual(@as(u8, 0x07), c.ra8_smbus_pec(&v_one, 1));

    const v_ff: u8 = 0xFF;
    try std.testing.expectEqual(@as(u8, 0xF3), c.ra8_smbus_pec(&v_ff, 1));

    const check = "123456789";
    try std.testing.expectEqual(@as(u8, 0xF4), c.ra8_smbus_pec(check.ptr, 9));
}

test "ra8_smbus_init: NULL cfg rejected" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_smbus_init(null));
}

test "ra8_smbus_init: incomplete bus seam rejected" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();

    var bad = try makeCfg(false);
    bad.bus.write = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_smbus_init(&bad));
    bad = try makeCfg(false);
    bad.bus.read = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_smbus_init(&bad));
    bad = try makeCfg(false);
    bad.bus.transfer = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_smbus_init(&bad));
}

test "ra8_smbus_deinit: not_initialized when never inited" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_smbus_deinit());
}

test "ra8_smbus_init -> deinit cycle" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();
    const cfg = try makeCfg(false);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_deinit());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_smbus_deinit());
}

test "ra8_smbus_send_byte: 1 byte payload, no PEC" {
    try prepPec(false);
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_send_byte(k_smbus_test_target, k_smbus_test_data_a));
    try std.testing.expectEqual(@as(u32, k_smbus_test_data_a), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_send_byte: PEC enabled appends one extra byte" {
    try prepPec(true);
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_send_byte(k_smbus_test_target, k_smbus_test_data_a));
    const frame = [2]u8{ 0x80, k_smbus_test_data_a };
    const expect = c.ra8_smbus_pec(&frame, 2);
    try std.testing.expectEqual(@as(u32, expect), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_send_byte: not_initialized when init missing" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_smbus_send_byte(k_smbus_test_target, k_smbus_test_data_a),
    );
}

test "ra8_smbus_receive_byte: no PEC, 1 byte returned" {
    try prepPec(false);
    primeIicB();
    var out: u8 = k_t_byte_unset;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_receive_byte(k_smbus_test_target, &out));
}

test "ra8_smbus_receive_byte: NULL out_data rejected" {
    try prepPec(false);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_smbus_receive_byte(k_smbus_test_target, null));
}

test "ra8_smbus_receive_byte: PEC mismatch detected" {
    try prepPec(true);
    primeIicB();
    var out: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_smbus_receive_byte(k_smbus_test_target, &out));
}

test "ra8_smbus_write_byte_data: cmd + data, no PEC" {
    try prepPec(false);
    primeIicB();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_smbus_write_byte_data(k_smbus_test_target, k_smbus_test_cmd, k_smbus_test_data_a),
    );
    try std.testing.expectEqual(@as(u32, k_smbus_test_data_a), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_write_byte_data: PEC trailing byte present" {
    try prepPec(true);
    primeIicB();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_smbus_write_byte_data(k_smbus_test_target, k_smbus_test_cmd, k_smbus_test_data_a),
    );
    const frame = [3]u8{ 0x80, k_smbus_test_cmd, k_smbus_test_data_a };
    const expect = c.ra8_smbus_pec(&frame, 3);
    try std.testing.expectEqual(@as(u32, expect), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_read_byte_data: combined xfer, no PEC" {
    try prepPec(false);
    primeIicB();
    var out: u8 = k_t_byte_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_smbus_read_byte_data(k_smbus_test_target, k_smbus_test_cmd, &out),
    );
}

test "ra8_smbus_read_byte_data: NULL out rejected" {
    try prepPec(false);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_smbus_read_byte_data(k_smbus_test_target, k_smbus_test_cmd, null),
    );
}

test "ra8_smbus_block_write: cmd + count + data, no PEC" {
    try prepPec(false);
    primeIicB();
    const payload = [2]u8{ k_smbus_test_data_a, k_smbus_test_data_b };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_smbus_block_write(k_smbus_test_target, k_smbus_test_cmd, &payload, 2),
    );
    try std.testing.expectEqual(@as(u32, k_smbus_test_data_b), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_block_write: zero len + null payload rejected" {
    try prepPec(false);
    const payload = [1]u8{k_smbus_test_data_a};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_smbus_block_write(k_smbus_test_target, k_smbus_test_cmd, &payload, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_smbus_block_write(k_smbus_test_target, k_smbus_test_cmd, null, 1),
    );
}

test "ra8_smbus_block_write: PEC trailing byte present" {
    try prepPec(true);
    primeIicB();
    const payload = [2]u8{ k_smbus_test_data_a, k_smbus_test_data_b };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_smbus_block_write(k_smbus_test_target, k_smbus_test_cmd, &payload, 2),
    );
    const frame = [5]u8{ 0x80, k_smbus_test_cmd, 2, k_smbus_test_data_a, k_smbus_test_data_b };
    const expect = c.ra8_smbus_pec(&frame, 5);
    try std.testing.expectEqual(@as(u32, expect), i3cRegs(0).NTDTBP0 & 0xFF);
}

test "ra8_smbus_block_read: happy path" {
    try prepPec(false);
    primeIicB();
    var buf: [k_t_block_cap]u8 = @splat(0);
    var got: u8 = k_t_byte_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_smbus_block_read(k_smbus_test_target, k_smbus_test_cmd, &buf, 255, &got),
    );
}

test "ra8_smbus_block_read: NULL buf / out_len / cap == 0" {
    try prepPec(false);
    var buf: u8 = 0;
    var got: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_smbus_block_read(k_smbus_test_target, k_smbus_test_cmd, null, 4, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_smbus_block_read(k_smbus_test_target, k_smbus_test_cmd, &buf, 4, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_smbus_block_read(k_smbus_test_target, k_smbus_test_cmd, &buf, 0, &got),
    );
}

test "ra8_smbus_alert: register + dispatch fires callback" {
    try prepPec(false);
    primeIicB();

    var marker: i32 = k_t_marker_seed;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_alert_register_callback(stubAlert, &marker));

    s_alert_count = 0;
    s_alert_ctx = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_alert_dispatch());
    try std.testing.expectEqual(@as(i32, 1), s_alert_count);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&marker)), s_alert_ctx);
    _ = s_alert_addr;
    _ = s_alert_stat;
}

test "ra8_smbus_alert_dispatch: no callback installed -> ok" {
    try prepPec(false);
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_alert_register_callback(null, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_alert_dispatch());
}

test "ra8_smbus_alert: not_initialized when init missing" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_smbus_alert_register_callback(stubAlert, null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_smbus_alert_dispatch());
}

test "smbus MC/DC: ra8_smbus_pec 2-cond null+len decision" {
    const one: u8 = 0x01;
    try std.testing.expectEqual(@as(u8, 0x07), c.ra8_smbus_pec(&one, 1));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_smbus_pec(null, 5));
    try std.testing.expectEqual(@as(u8, 0), c.ra8_smbus_pec(&one, 0));
}

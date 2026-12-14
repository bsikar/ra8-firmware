// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_smbus_cov.c`.

const std = @import("std");
const c = @import("c");
const ra8_io = @import("ra8_io");
const soc = @import("soc_ra8");

const k_t_byte_unset: u8 = 0xFF;
const k_t_block_cap: usize = 256;
const k_cov_target: u8 = 0x40;
const k_cov_cmd: u8 = 0x10;

var s_bus: c.ra8_io_i2c_bus_t = std.mem.zeroes(c.ra8_io_i2c_bus_t);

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

fn prepPec(pec_enabled: bool) !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();
    const cfg = try makeCfg(pec_enabled);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_smbus_init(&cfg));
}

fn primeIicB() void {
    const reg = i3cRegs(0);
    reg.NTST = @as(u32, soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_tdbef0) | @as(u32, soc.i3c_i2c.k_ra8_i3c_i2c_msk_ntst_rdbff0);
    reg.BCST = @as(u32, soc.i3c_i2c.k_ra8_i3c_i2c_msk_bcst_bfref);
}

fn resetToUninit() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_smbus_deinit();
}

test "ra8_smbus_receive_byte: not_initialized guard (line 213)" {
    resetToUninit();
    var out: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_smbus_receive_byte(k_cov_target, &out));
}

test "ra8_smbus_write_byte_data: not_initialized guard (line 242)" {
    resetToUninit();
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_smbus_write_byte_data(k_cov_target, k_cov_cmd, 0xA5),
    );
}

test "ra8_smbus_read_byte_data: not_initialized guard (line 262)" {
    resetToUninit();
    var out: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_smbus_read_byte_data(k_cov_target, k_cov_cmd, &out),
    );
}

test "ra8_smbus_block_write: not_initialized guard (line 296)" {
    resetToUninit();
    const payload = [1]u8{0xA5};
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_smbus_block_write(k_cov_target, k_cov_cmd, &payload, 1),
    );
}

test "ra8_smbus_block_read: not_initialized guard (line 330)" {
    resetToUninit();
    var buf = [4]u8{ 0, 0, 0, 0 };
    var got: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_smbus_block_read(k_cov_target, k_cov_cmd, &buf, 4, &got),
    );
}

test "ra8_smbus_receive_byte: propagates ra8_i3c_read error (line 219)" {
    try prepPec(false);
    var out: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_smbus_receive_byte(k_cov_target, &out));
}

test "ra8_smbus_read_byte_data: propagates ra8_i3c_transfer error (line 270)" {
    try prepPec(false);
    var out: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_smbus_read_byte_data(k_cov_target, k_cov_cmd, &out));
}

test "ra8_smbus_block_read: propagates ra8_i3c_transfer error (line 343)" {
    try prepPec(false);
    var buf = [4]u8{ 0, 0, 0, 0 };
    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_smbus_block_read(k_cov_target, k_cov_cmd, &buf, 4, &got));
}

test "ra8_smbus_alert_dispatch: propagates ra8_i3c_read error (line 396)" {
    try prepPec(false);
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_smbus_alert_dispatch());
}

test "ra8_smbus_read_byte_data: PEC mismatch path (lines 273-281)" {
    try prepPec(true);
    primeIicB();
    var out: u8 = k_t_byte_unset;
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        c.ra8_smbus_read_byte_data(k_cov_target, k_cov_cmd, &out),
    );
    try std.testing.expectEqual(@as(u8, 0xFF), out);
}

test "ra8_smbus_block_read: PEC mismatch path (lines 354-366)" {
    try prepPec(true);
    primeIicB();
    var buf: [k_t_block_cap]u8 = @splat(0);
    var out_len: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_crc_mismatch,
        c.ra8_smbus_block_read(k_cov_target, k_cov_cmd, &buf, 255, &out_len),
    );
}

test "ra8_smbus_block_read: count > cap returns invalid_size (line 348)" {
    try prepPec(false);
    primeIicB();
    var buf: u8 = 0;
    var out_len: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_smbus_block_read(k_cov_target, k_cov_cmd, &buf, 1, &out_len),
    );
    try std.testing.expectEqual(@as(u8, 0x81), out_len);
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_camera_seam.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_seam_pclkb_hz: u32 = 50000000;
const k_seam_reg_hi: u8 = 0x30;
const k_seam_reg_lo: u8 = 0x0A;
const k_seam_value: u8 = 0x5A;
const k_seam_rx_byte: u8 = 0xC3;
const k_seam_trace_cap: usize = 8;
const k_seam_addr_wr: u8 = 0x78;
const k_seam_trace_min: u8 = 4;
const k_seam_reg: u16 = 0x300A;

var s_seam_trace: [k_seam_trace_cap]u8 = @splat(0);
var s_seam_trace_len: u8 = 0;

fn seamTraceHook() callconv(.c) void {
    const reg = soc.i2c.ra8_i2c_regs(c.k_ra8_board_camera_i2c_channel);
    if (reg == null) return;
    if (s_seam_trace_len >= k_seam_trace_cap) return;
    const byte = reg.?.ICDRT;
    if (s_seam_trace_len != 0 and s_seam_trace[s_seam_trace_len - 1] == byte) {
        return;
    }
    s_seam_trace[s_seam_trace_len] = byte;
    s_seam_trace_len += 1;
}

fn seamPrep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_mstp_init();
    s_seam_trace_len = 0;
}

fn seamBusUp() !void {
    const cfg: c.ra8_i2c_cfg_t = .{
        .bus_hz = c.k_ra8_i2c_speed_standard,
        .pclkb_hz = k_seam_pclkb_hz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i2c_init(c.k_ra8_board_camera_i2c_channel, &cfg));
    const reg = soc.i2c.ra8_i2c_regs(c.k_ra8_board_camera_i2c_channel);
    reg.?.ICSR2 =
        @as(u8, @intCast(soc.i2c.k_ra8_i2c_msk_icsr2_tdre)) |
        @as(u8, @intCast(soc.i2c.k_ra8_i2c_msk_icsr2_tend)) |
        @as(u8, @intCast(soc.i2c.k_ra8_i2c_msk_icsr2_rdrf));
}

fn seamBind(dev: *c.fw_ov5640_t, ctx: *c.fw_ov5640_i2c_ctx_t) !void {
    var ops = std.mem.zeroes(c.ra8_i2c_bus_ops_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_i2c_ops(&ops));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_ov5640_bind_i2c(dev, ctx, &ops, c.ra8_board_camera_delay_ms),
    );
}

test "board.camera: i2c_ops rejects a null destination" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_board_camera_i2c_ops(null));
}

test "board.camera: i2c_ops publishes a complete seam" {
    var ops = std.mem.zeroes(c.ra8_i2c_bus_ops_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_i2c_ops(&ops));
    try std.testing.expect(ops.write != null);
    try std.testing.expect(ops.read != null);
    try std.testing.expect(ops.transfer != null);
    try std.testing.expect(ops.ctx != null);
}

test "board.camera: i2c_ops republishes the same bus" {
    var first = std.mem.zeroes(c.ra8_i2c_bus_ops_t);
    var second = std.mem.zeroes(c.ra8_i2c_bus_ops_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_i2c_ops(&first));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_i2c_ops(&second));
    try std.testing.expectEqual(first.ctx, second.ctx);
    try std.testing.expectEqual(first.transfer, second.transfer);
}

test "board.camera: a seam write emits the SCCB byte sequence" {
    seamPrep();
    try seamBusUp();

    var dev = std.mem.zeroes(c.fw_ov5640_t);
    var ctx = std.mem.zeroes(c.fw_ov5640_i2c_ctx_t);
    try seamBind(&dev, &ctx);

    c.ra8_fake_mmio_set_poll_hook(seamTraceHook);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_ov5640_write_reg(&dev, k_seam_reg, k_seam_value));
    c.ra8_fake_mmio_set_poll_hook(null);

    const reg = soc.i2c.ra8_i2c_regs(c.k_ra8_board_camera_i2c_channel);
    try std.testing.expect(s_seam_trace_len >= k_seam_trace_min);
    try std.testing.expectEqual(k_seam_addr_wr, s_seam_trace[1]);
    try std.testing.expectEqual(k_seam_reg_hi, s_seam_trace[2]);
    try std.testing.expectEqual(k_seam_reg_lo, s_seam_trace[3]);
    try std.testing.expectEqual(k_seam_value, reg.?.ICDRT);
}

test "board.camera: a seam read repeats the SCCB pointer bytes" {
    seamPrep();
    try seamBusUp();

    var dev = std.mem.zeroes(c.fw_ov5640_t);
    var ctx = std.mem.zeroes(c.fw_ov5640_i2c_ctx_t);
    try seamBind(&dev, &ctx);

    const rx = soc.i2c.ra8_i2c_regs(c.k_ra8_board_camera_i2c_channel).?;
    rx.*.ICDRR = k_seam_rx_byte;

    var value: u8 = 0;
    c.ra8_fake_mmio_set_poll_hook(seamTraceHook);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_ov5640_read_reg(&dev, k_seam_reg, &value));
    c.ra8_fake_mmio_set_poll_hook(null);

    try std.testing.expectEqual(k_seam_rx_byte, value);
    try std.testing.expect(s_seam_trace_len >= k_seam_trace_min);
    try std.testing.expectEqual(k_seam_addr_wr, s_seam_trace[1]);
    try std.testing.expectEqual(k_seam_reg_hi, s_seam_trace[2]);
    try std.testing.expectEqual(k_seam_reg_lo, s_seam_trace[3]);
}

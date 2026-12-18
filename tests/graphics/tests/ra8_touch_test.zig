// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_touch.c`.

const std = @import("std");
const c = @import("graphics_test_compat");
const ra8_io = @import("ra8_io");

const k_t_point_cap: usize = 5;
const k_t_got_seed_a: u8 = 7;
const k_t_got_seed_b: u8 = 9;
const k_t_got_seed_max: u8 = 99;
const k_t_i2c_addr_7b: u8 = 0x42;

const k_test_max_points_default: u8 = 5;
const k_test_irq_pin_unused: u8 = 32;
const k_test_max_count_wide: usize = 8;

const k_test_addr_default: u8 = 0x5D;
const k_test_addr_alt: u8 = 0x14;
const k_test_addr_bad: u8 = 0x42;
const k_test_byte_shift: u32 = 8;
const k_test_irq_pin_zero: u8 = 0;

const k_test_bus_hz: u32 = 400000;
const k_test_pclka_hz: u32 = 60000000;

const k_test_pid_byte_match: u8 = 0x39;
const k_test_pid_byte_mismatch: u8 = 0x35;
const k_test_status_ready_zero: u8 = 0x80;
const k_test_status_ready_one: u8 = 0x81;

var s_bus: c.ra8_io_i2c_bus_t = .{};
var s_bus_ops: c.ra8_i2c_bus_ops_t = .{};
var s_cfg_default: c.ra8_touch_cfg_t = .{};

var s_script_pid_armed: bool = false;
var s_script_pid_byte0: u8 = 0;
var s_script_status_armed: bool = false;
var s_script_status_byte: u8 = 0;

var s_cb_count: i32 = 0;
var s_cb_last_ctx: ?*anyopaque = null;

fn primeIicB() void {
    const reg = c.i3c_i2c_regs(0);
    reg.*.NTST = c.k_ra8_i3c_i2c_msk_ntst_tdbef0 | c.k_ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.*.BCST = c.k_ra8_i3c_i2c_msk_bcst_bfref;
}

fn trampWrite(ctx: ?*anyopaque, addr: u8, data: [*c]const u8, len: u32, send_stop: bool) callconv(.c) c.ra8_err_t {
    const real: *const c.ra8_i2c_bus_ops_t = @ptrCast(@alignCast(ctx.?));
    return real.write.?(real.ctx, addr, data, len, send_stop);
}

fn trampRead(ctx: ?*anyopaque, addr: u8, data: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    const real: *const c.ra8_i2c_bus_ops_t = @ptrCast(@alignCast(ctx.?));
    return real.read.?(real.ctx, addr, data, len);
}

fn trampDecodeReg(wr: [*c]const u8, wr_len: u32) u16 {
    if (wr == null or wr_len != c.k_ra8_touch_gt911_reg_ptr_bytes) {
        return 0;
    }
    return @intCast((@as(u32, wr[0]) << k_test_byte_shift) | @as(u32, wr[1]));
}

fn trampFillRx(rd: [*c]u8, rd_len: u32, byte0: u8) c.ra8_err_t {
    if (rd == null) {
        return c.k_ra8_err_null_ptr;
    }
    @memset(rd[0..rd_len], 0);
    if (rd_len > 0) {
        rd[0] = byte0;
    }
    return c.k_ra8_ok;
}

fn trampTransfer(
    ctx: ?*anyopaque,
    addr: u8,
    wr: [*c]const u8,
    wr_len: u32,
    rd: [*c]u8,
    rd_len: u32,
) callconv(.c) c.ra8_err_t {
    const real: *const c.ra8_i2c_bus_ops_t = @ptrCast(@alignCast(ctx.?));
    const reg = trampDecodeReg(wr, wr_len);
    if (s_script_pid_armed and reg == c.k_ra8_touch_gt911_reg_product) {
        return trampFillRx(rd, rd_len, s_script_pid_byte0);
    }
    if (s_script_status_armed and reg == c.k_ra8_touch_gt911_reg_status) {
        return trampFillRx(rd, rd_len, s_script_status_byte);
    }
    return real.transfer.?(real.ctx, addr, wr, wr_len, rd, rd_len);
}

fn prep() !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const iic_cfg: c.ra8_i3c_cfg_t = .{
        .mode = c.k_ra8_i3c_mode_i2c,
        .bus_hz = k_test_bus_hz,
        .pclka_hz = k_test_pclka_hz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_i3c_init(0, &iic_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, ra8_io.i2c_bus_i3c_compat.ra8_io_i2c_bus_bind_i3c_compat(@ptrCast(&s_bus), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_i2c_bus_as_ops(&s_bus, &s_bus_ops));

    s_script_pid_armed = true;
    s_script_pid_byte0 = k_test_pid_byte_match;
    s_script_status_armed = false;
    s_script_status_byte = 0;

    const tramp_ops: c.ra8_i2c_bus_ops_t = .{
        .write = trampWrite,
        .read = trampRead,
        .transfer = trampTransfer,
        .ctx = &s_bus_ops,
    };
    s_cfg_default = .{
        .bus = tramp_ops,
        .target_7b = k_test_addr_default,
        .irq_pin = k_test_irq_pin_unused,
        .max_points = k_test_max_points_default,
    };
}

fn touchCb(ctx: ?*anyopaque) callconv(.c) void {
    s_cb_count += 1;
    s_cb_last_ctx = ctx;
}

test "ra8_touch_open / close happy path" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_open: NULL cfg rejected" {
    try prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_touch_open(null));
}

test "ra8_touch_open: bad target address rejected" {
    try prep();
    primeIicB();
    var bad = s_cfg_default;
    bad.target_7b = k_test_addr_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_touch_open(&bad));
}

test "ra8_touch_open: incomplete bus seam rejected" {
    try prep();
    primeIicB();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());

    var bad = s_cfg_default;
    bad.bus.write = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_touch_open(&bad));

    bad = s_cfg_default;
    bad.bus.transfer = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_touch_open(&bad));
}

test "ra8_touch_open: already-open rejected" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_touch_open(&s_cfg_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_close: not-initialized rejected" {
    try prep();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_touch_close());
}

test "ra8_touch_read: NULL args rejected" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));
    var pt: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_touch_read(null, k_test_max_points_default, &got));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_touch_read(&pt, k_test_max_points_default, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_touch_read(&pt, 0, &got));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_read: returns ok with primed I2C transport" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));

    var pt: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = k_t_got_seed_max;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_read(&pt, k_test_max_points_default, &got));
    try std.testing.expect(got <= k_test_max_points_default);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_read: not-initialized rejected" {
    try prep();
    var pt: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_touch_read(&pt, k_test_max_points_default, &got));
}

test "ra8_touch_attach_handler + dispatch" {
    try prep();
    primeIicB();
    s_cb_count = 0;
    s_cb_last_ctx = null;

    const sentinel: ?*anyopaque = @ptrFromInt(0xCAFE);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_touch_attach_handler(touchCb, sentinel));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_attach_handler(touchCb, sentinel));

    c.ra8_touch_dispatch_irq();
    try std.testing.expectEqual(@as(i32, 1), s_cb_count);
    try std.testing.expectEqual(@as(usize, 0xCAFE), @intFromPtr(s_cb_last_ctx));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_attach_handler(null, null));
    c.ra8_touch_dispatch_irq();
    try std.testing.expectEqual(@as(i32, 1), s_cb_count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_calibrate: no-op returns ok" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_calibrate());
}

test "touch MC/DC: validate_cfg + stash_state 2-cond decisions" {
    try prep();
    primeIicB();

    var cfg = s_cfg_default;
    cfg.target_7b = c.k_ra8_touch_gt911_addr_low;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());

    cfg.target_7b = c.k_ra8_touch_gt911_addr_high;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());

    cfg.target_7b = k_t_i2c_addr_7b;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_touch_open(&cfg));

    cfg = s_cfg_default;
    cfg.max_points = k_t_point_cap;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());

    cfg.max_points = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());

    cfg.max_points = k_t_got_seed_max;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_open: in-range IRQ pin programs the ICU" {
    try prep();
    primeIicB();
    var cfg = s_cfg_default;
    cfg.irq_pin = k_test_irq_pin_zero;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_read: status bit7 clear -> no frame, got=0" {
    try prep();
    primeIicB();
    var cfg = s_cfg_default;
    cfg.target_7b = k_test_addr_alt;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&cfg));

    var pt: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = k_t_got_seed_a;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_read(&pt, k_test_max_points_default, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_read: emit clamped to max_points (5)" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));

    var pt: [k_test_max_count_wide]c.ra8_touch_point_t = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_read(&pt, @intCast(k_test_max_count_wide), &got));
    try std.testing.expectEqual(c.k_ra8_touch_max_points, got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_read: status-read transport error -> hw_error" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));

    const reg = c.i3c_i2c_regs(0);
    reg.*.BCST = 0;

    var pt: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = k_t_got_seed_b;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_touch_read(&pt, k_test_max_points_default, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_open: product-id read transport error -> hw_init_failed" {
    try prep();
    primeIicB();
    s_script_pid_armed = false;
    const reg = c.i3c_i2c_regs(0);
    reg.*.BCST = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_touch_open(&s_cfg_default));
}

test "ra8_touch_open: product-id VALUE match accepts, mismatch rejects" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());

    s_script_pid_byte0 = k_test_pid_byte_mismatch;
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_touch_open(&s_cfg_default));
}

test "ra8_touch_read: point-block transport error -> hw_error" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));

    s_script_status_armed = true;
    s_script_status_byte = k_test_status_ready_one;
    const reg = c.i3c_i2c_regs(0);
    reg.*.BCST = 0;

    var pt: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = k_t_got_seed_b;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_touch_read(&pt, k_test_max_points_default, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

test "ra8_touch_read: ready frame with zero contacts -> ok, got=0" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_open(&s_cfg_default));

    s_script_status_armed = true;
    s_script_status_byte = k_test_status_ready_zero;

    var pt: [k_t_point_cap]c.ra8_touch_point_t = undefined;
    var got: u8 = k_t_got_seed_a;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_read(&pt, k_test_max_points_default, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_touch_close());
}

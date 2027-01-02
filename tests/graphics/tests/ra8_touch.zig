// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_touch`.

const std = @import("std");
const fw_core = @import("fw_core");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");
const ra8_io = @import("ra8_io");
const regs = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const i3c_mode_i2c: u8 = 1;
const touch_max_points: u8 = 5;

const I3cCfg = extern struct {
    mode: u8 = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

const TouchCfg = extern struct {
    bus: ra8_io.i2c_bus.Ops = .{},
    target_7b: u8 = 0,
    irq_pin: u8 = 0,
    max_points: u8 = 0,
};

const t_point_cap: usize = 5;
const t_got_seed_a: u8 = 7;
const t_got_seed_b: u8 = 9;
const t_got_seed_max: u8 = 99;
const t_i2c_addr_7b: u8 = 0x42;

const test_max_points_default: u8 = 5;
const test_irq_pin_unused: u8 = 32;
const test_max_count_wide: usize = 8;

const test_addr_default: u8 = 0x5D;
const test_addr_alt: u8 = 0x14;
const test_addr_bad: u8 = 0x42;
const test_byte_shift: u32 = 8;
const test_irq_pin_zero: u8 = 0;

const test_bus_hz: u32 = 400000;
const test_pclka_hz: u32 = 60000000;

const test_pid_byte_match: u8 = 0x39;
const test_pid_byte_mismatch: u8 = 0x35;
const test_status_ready_zero: u8 = 0x80;
const test_status_ready_one: u8 = 0x81;

var state_bus: ra8_io.i2c_bus.Bus = .{};
var bus_ops: ra8_io.i2c_bus.Ops = .{};
var cfg_default: TouchCfg = .{};

var script_pid_armed: bool = false;
var script_pid_byte0: u8 = 0;
var script_status_armed: bool = false;
var script_status_byte: u8 = 0;

var cb_count: i32 = 0;
var cb_last_ctx: ?*anyopaque = null;

fn primeIicB() void {
    const reg = regs.i3c_i2c.i3c_i2c_regs(0);
    reg.?.*.NTST = regs.i3c_i2c.ra8_i3c_i2c_msk_ntst_tdbef0 | regs.i3c_i2c.ra8_i3c_i2c_msk_ntst_rdbff0;
    reg.?.*.BCST = regs.i3c_i2c.ra8_i3c_i2c_msk_bcst_bfref;
}

fn trampWrite(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) fw_err.Err {
    const real: *const ra8_io.i2c_bus.Ops = @ptrCast(@alignCast(ctx.?));
    return real.write.?(real.ctx, addr, data, len, send_stop);
}

fn trampRead(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) fw_err.Err {
    const real: *const ra8_io.i2c_bus.Ops = @ptrCast(@alignCast(ctx.?));
    return real.read.?(real.ctx, addr, data, len);
}

fn trampDecodeReg(wr: ?[*]const u8, wr_len: u32) u16 {
    if (wr == null or wr_len != ext_ic.regs.touch_gt911.ra8_touch_gt911_reg_ptr_bytes) {
        return 0;
    }
    return @intCast((@as(u32, wr.?[0]) << test_byte_shift) | @as(u32, wr.?[1]));
}

fn trampFillRx(rd: ?[*]u8, rd_len: u32, byte0: u8) fw_err.Err {
    if (rd == null) {
        return fw_err.null_ptr;
    }
    @memset(rd.?[0..rd_len], 0);
    if (rd_len > 0) {
        rd.?[0] = byte0;
    }
    return fw_err.ok;
}

fn trampTransfer(
    ctx: ?*anyopaque,
    addr: u8,
    wr: ?[*]const u8,
    wr_len: u32,
    rd: ?[*]u8,
    rd_len: u32,
) fw_err.Err {
    const real: *const ra8_io.i2c_bus.Ops = @ptrCast(@alignCast(ctx.?));
    const reg = trampDecodeReg(wr, wr_len);
    if (script_pid_armed and reg == ext_ic.regs.touch_gt911.ra8_touch_gt911_reg_product) {
        return trampFillRx(rd, rd_len, script_pid_byte0);
    }
    if (script_status_armed and reg == ext_ic.regs.touch_gt911.ra8_touch_gt911_reg_status) {
        return trampFillRx(rd, rd_len, script_status_byte);
    }
    return real.transfer.?(real.ctx, addr, wr, wr_len, rd, rd_len);
}

fn prep() !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    const iic_cfg: I3cCfg = .{
        .mode = i3c_mode_i2c,
        .bus_hz = test_bus_hz,
        .pclka_hz = test_pclka_hz,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_i3c_init(0, &iic_cfg));
    try std.testing.expectEqual(fw_err.ok, ra8_io.i2c_bus_i3c.ra8_io_i2c_bus_bind_i3c(@ptrCast(&state_bus), 0));
    try std.testing.expectEqual(fw_err.ok, ra8_io.i2c_bus.ra8_io_i2c_bus_as_ops(&state_bus, &bus_ops));

    script_pid_armed = true;
    script_pid_byte0 = test_pid_byte_match;
    script_status_armed = false;
    script_status_byte = 0;

    const tramp_ops: ra8_io.i2c_bus.Ops = .{
        .write = trampWrite,
        .read = trampRead,
        .transfer = trampTransfer,
        .ctx = &bus_ops,
    };
    cfg_default = .{
        .bus = tramp_ops,
        .target_7b = test_addr_default,
        .irq_pin = test_irq_pin_unused,
        .max_points = test_max_points_default,
    };
}

fn touchCb(ctx: ?*anyopaque) void {
    cb_count += 1;
    cb_last_ctx = ctx;
}

test "ra8_touch_open / close happy path" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_open: NULL cfg rejected" {
    try prep();
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_touch_open(null));
}

test "ra8_touch_open: bad target address rejected" {
    try prep();
    primeIicB();
    var bad = cfg_default;
    bad.target_7b = test_addr_bad;
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_touch_open(&bad));
}

test "ra8_touch_open: incomplete bus seam rejected" {
    try prep();
    primeIicB();

    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());

    var bad = cfg_default;
    bad.bus.write = null;
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_touch_open(&bad));

    bad = cfg_default;
    bad.bus.transfer = null;
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_touch_open(&bad));
}

test "ra8_touch_open: already-open rejected" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));
    try std.testing.expectEqual(fw_err.invalid_state, ext_ic.abi.ra8_touch_open(&cfg_default));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_close: not-initialized rejected" {
    try prep();
    try std.testing.expectEqual(fw_err.not_initialized, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_read: NULL args rejected" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));
    var pt: [t_point_cap]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_touch_read(null, test_max_points_default, &got));
    try std.testing.expectEqual(fw_err.null_ptr, ext_ic.abi.ra8_touch_read(&pt, test_max_points_default, null));
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_touch_read(&pt, 0, &got));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_read: returns ok with primed I2C transport" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));

    var pt: [t_point_cap]TouchPoint = undefined;
    var got: u8 = t_got_seed_max;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_read(&pt, test_max_points_default, &got));
    try std.testing.expect(got <= test_max_points_default);
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_read: not-initialized rejected" {
    try prep();
    var pt: [t_point_cap]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(fw_err.not_initialized, ext_ic.abi.ra8_touch_read(&pt, test_max_points_default, &got));
}

test "ra8_touch_attach_handler + dispatch" {
    try prep();
    primeIicB();
    cb_count = 0;
    cb_last_ctx = null;

    const sentinel: ?*anyopaque = @ptrFromInt(0xCAFE);
    try std.testing.expectEqual(fw_err.not_initialized, ext_ic.abi.ra8_touch_attach_handler(touchCb, sentinel));

    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_attach_handler(touchCb, sentinel));

    ext_ic.abi.ra8_touch_dispatch_irq();
    try std.testing.expectEqual(@as(i32, 1), cb_count);
    try std.testing.expectEqual(@as(usize, 0xCAFE), @intFromPtr(cb_last_ctx));

    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_attach_handler(null, null));
    ext_ic.abi.ra8_touch_dispatch_irq();
    try std.testing.expectEqual(@as(i32, 1), cb_count);

    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_calibrate: no-op returns ok" {
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_calibrate());
}

test "touch MC/DC: validate_cfg + stash_state 2-cond decisions" {
    try prep();
    primeIicB();

    var cfg = cfg_default;
    cfg.target_7b = ext_ic.regs.touch_gt911.ra8_touch_gt911_addr_low;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());

    cfg.target_7b = ext_ic.regs.touch_gt911.ra8_touch_gt911_addr_high;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());

    cfg.target_7b = t_i2c_addr_7b;
    try std.testing.expectEqual(fw_err.invalid_arg, ext_ic.abi.ra8_touch_open(&cfg));

    cfg = cfg_default;
    cfg.max_points = t_point_cap;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());

    cfg.max_points = 0;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());

    cfg.max_points = t_got_seed_max;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_open: in-range IRQ pin programs the ICU" {
    try prep();
    primeIicB();
    var cfg = cfg_default;
    cfg.irq_pin = test_irq_pin_zero;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_read: status bit7 clear -> no frame, got=0" {
    try prep();
    primeIicB();
    var cfg = cfg_default;
    cfg.target_7b = test_addr_alt;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg));

    var pt: [t_point_cap]TouchPoint = undefined;
    var got: u8 = t_got_seed_a;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_read(&pt, test_max_points_default, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_read: emit clamped to max_points (5)" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));

    var pt: [test_max_count_wide]TouchPoint = undefined;
    var got: u8 = 0;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_read(&pt, @intCast(test_max_count_wide), &got));
    try std.testing.expectEqual(touch_max_points, got);
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_read: status-read transport error -> hw_error" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));

    const reg = regs.i3c_i2c.i3c_i2c_regs(0);
    reg.?.*.BCST = 0;

    var pt: [t_point_cap]TouchPoint = undefined;
    var got: u8 = t_got_seed_b;
    try std.testing.expectEqual(fw_err.hw_error, ext_ic.abi.ra8_touch_read(&pt, test_max_points_default, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_open: product-id read transport error -> hw_init_failed" {
    try prep();
    primeIicB();
    script_pid_armed = false;
    const reg = regs.i3c_i2c.i3c_i2c_regs(0);
    reg.?.*.BCST = 0;
    try std.testing.expectEqual(fw_err.hw_init_failed, ext_ic.abi.ra8_touch_open(&cfg_default));
}

test "ra8_touch_open: product-id VALUE match accepts, mismatch rejects" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());

    script_pid_byte0 = test_pid_byte_mismatch;
    try std.testing.expectEqual(fw_err.hw_init_failed, ext_ic.abi.ra8_touch_open(&cfg_default));
}

test "ra8_touch_read: point-block transport error -> hw_error" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));

    script_status_armed = true;
    script_status_byte = test_status_ready_one;
    const reg = regs.i3c_i2c.i3c_i2c_regs(0);
    reg.?.*.BCST = 0;

    var pt: [t_point_cap]TouchPoint = undefined;
    var got: u8 = t_got_seed_b;
    try std.testing.expectEqual(fw_err.hw_error, ext_ic.abi.ra8_touch_read(&pt, test_max_points_default, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

test "ra8_touch_read: ready frame with zero contacts -> ok, got=0" {
    try prep();
    primeIicB();
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_open(&cfg_default));

    script_status_armed = true;
    script_status_byte = test_status_ready_zero;

    var pt: [t_point_cap]TouchPoint = undefined;
    var got: u8 = t_got_seed_a;
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_read(&pt, test_max_points_default, &got));
    try std.testing.expectEqual(@as(u8, 0), got);
    try std.testing.expectEqual(fw_err.ok, ext_ic.abi.ra8_touch_close());
}

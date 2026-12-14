// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `libs/ra8_dfu/tests/src/test_dfu_host.c`.
//! Links against `libra8_dfu.a` via `ra8_dfu_host.h` and exercises `Err.from`
//! across named HAL codes, valid out-of-subset `ra8_err_t` codes, and unknown raw codes.

const std = @import("std");
const c = @import("c");
const dfu_host = @import("ra8_dfu_host");

extern fn ra8_dfu_host_run(host_speed: c.ra8_usb_speed_t, image: ?[*]const u8, image_len: u32, out_result: ?*dfu_host.Result) callconv(.c) u16;
extern fn ra8_dfu_host_program(host_speed: c.ra8_usb_speed_t, image: ?[*]const u8, image_len: u32, out_result: ?*dfu_host.Result) callconv(.c) u16;

const test_block_bytes: usize = 64;
const test_img_fill: u8 = 0xA5;
const test_err_unknown: u16 = 0xFFFF;
const test_err_custom: u16 = 0xBEEF;
const test_flash_stub: u16 = 0x0107;
const test_line_j: u16 = 1;
const test_max_usb_addr: u8 = 127;

const DfuHostMock = struct {
    init_err: c.ra8_err_t = c.k_ra8_ok,
    xfer_err: c.ra8_err_t = c.k_ra8_ok,
    last_speed: c.ra8_usb_speed_t = c.k_ra8_usb_speed_fs,
    init_calls: u32 = 0,
    deinit_calls: u32 = 0,
    clock_ms: u32 = 0,
};

var s_mock: DfuHostMock = .{};

fn resetMock() void {
    s_mock = .{};
}

export fn ra8_usb_host_init(speed: c.ra8_usb_speed_t) callconv(.c) c.ra8_err_t {
    s_mock.last_speed = speed;
    s_mock.init_calls += 1;
    return s_mock.init_err;
}

export fn ra8_usb_host_deinit(speed: c.ra8_usb_speed_t) callconv(.c) c.ra8_err_t {
    s_mock.last_speed = speed;
    s_mock.deinit_calls += 1;
    return c.k_ra8_ok;
}

export fn ra8_usb_host_bus_reset(speed: c.ra8_usb_speed_t, _: bool) callconv(.c) c.ra8_err_t {
    s_mock.last_speed = speed;
    return c.k_ra8_ok;
}

export fn ra8_usb_host_set_uact(speed: c.ra8_usb_speed_t, _: bool) callconv(.c) c.ra8_err_t {
    s_mock.last_speed = speed;
    return c.k_ra8_ok;
}

export fn ra8_usb_host_set_target(speed: c.ra8_usb_speed_t, dev_addr: u8) callconv(.c) c.ra8_err_t {
    s_mock.last_speed = speed;
    return if (dev_addr <= test_max_usb_addr) c.k_ra8_ok else c.k_ra8_err_invalid_arg;
}

export fn ra8_usb_host_line_state(speed: c.ra8_usb_speed_t) callconv(.c) u16 {
    s_mock.last_speed = speed;
    return test_line_j;
}

export fn ra8_usb_host_control_xfer(
    speed: c.ra8_usb_speed_t,
    setup: ?*const c.ra8_usb_setup_t,
    data: [*c]u8,
    data_len: u16,
    out_received: ?*u16,
) callconv(.c) c.ra8_err_t {
    s_mock.last_speed = speed;
    if (setup == null) return c.k_ra8_err_null_ptr;
    if (data != null and data_len > 0) {
        data[0] = 0;
    }
    if (out_received) |ptr| {
        ptr.* = 0;
    }
    return s_mock.xfer_err;
}

export fn ra8_time_ms() callconv(.c) u32 {
    return s_mock.clock_ms;
}

export fn ra8_delay_ms(ms: u32) callconv(.c) void {
    s_mock.clock_ms += ms;
}

export fn ra8_flash_open(cfg: ?*const anyopaque) callconv(.c) u16 {
    return if (cfg != null) test_flash_stub else @intCast(c.k_ra8_err_null_ptr);
}

export fn ra8_flash_set_window(low: usize, high: usize) callconv(.c) u16 {
    return if (low <= high) test_flash_stub else @intCast(c.k_ra8_err_invalid_arg);
}

export fn ra8_flash_write_block(_: u32, src: ?[*]const u8, len: u32, _: u8) callconv(.c) u16 {
    return if (src != null and len > 0) test_flash_stub else @intCast(c.k_ra8_err_invalid_arg);
}

export fn ra8_scb_set_vtor(_: usize) callconv(.c) void {}

test "dfu_host_run preserves named and unknown init error codes across C ABI" {
    var img: [test_block_bytes]u8 = @splat(0);
    img[0] = test_img_fill;
    var res = std.mem.zeroes(dfu_host.Result);

    resetMock();
    s_mock.init_err = c.k_ra8_err_hw_init_failed;
    var err = ra8_dfu_host_run(c.k_ra8_usb_speed_hs, &img, img.len, &res);
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, err);
    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, res.last_err);
    try std.testing.expectEqual(@as(u32, 1), s_mock.init_calls);
    try std.testing.expectEqual(@as(u32, 0), s_mock.deinit_calls);

    resetMock();
    s_mock.init_err = test_err_unknown;
    err = ra8_dfu_host_run(c.k_ra8_usb_speed_fs, &img, img.len, &res);
    try std.testing.expectEqual(test_err_unknown, @as(u16, @intCast(err)));
    try std.testing.expectEqual(test_err_unknown, @as(u16, @intCast(res.last_err)));
}

test "dfu_host_program preserves named and unknown xfer error codes and deinits" {
    var img: [test_block_bytes]u8 = @splat(0);
    img[0] = test_img_fill;
    var res = std.mem.zeroes(dfu_host.Result);

    resetMock();
    s_mock.xfer_err = c.k_ra8_err_busy;
    var err = ra8_dfu_host_program(c.k_ra8_usb_speed_hs, &img, img.len, &res);
    try std.testing.expectEqual(c.k_ra8_err_busy, err);
    try std.testing.expectEqual(c.k_ra8_err_busy, res.last_err);
    try std.testing.expectEqual(@as(u32, 1), s_mock.deinit_calls);

    resetMock();
    s_mock.xfer_err = test_err_custom;
    err = ra8_dfu_host_program(c.k_ra8_usb_speed_hs, &img, img.len, &res);
    try std.testing.expectEqual(test_err_custom, @as(u16, @intCast(err)));
    try std.testing.expectEqual(test_err_custom, @as(u16, @intCast(res.last_err)));
    try std.testing.expectEqual(@as(u32, 1), s_mock.deinit_calls);
}

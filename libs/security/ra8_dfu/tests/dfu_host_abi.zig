// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig ABI test for `libs/security/ra8_dfu` linking `libra8_dfu.a`.
//! Exercises `Err.from` across named HAL codes, valid out-of-subset `ra8_err_t`
//! codes, and unknown raw codes.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_hal = @import("ra8_hal");
const dfu_host = @import("ra8_dfu_host");

const err_code = fw_core.err;
const ra8_err_t = err_code.ra8_err_t;
const usb = ra8_hal.usb;

fn ra8_dfu_host_run(host_speed: u8, image: ?[*]const u8, image_len: u32, out_result: ?*dfu_host.Result) u16 {
    return dfu_host.ra8_dfu_host_run(@fromBackingInt(@intCast(host_speed)), image, image_len, out_result);
}
fn ra8_dfu_host_program(host_speed: u8, image: ?[*]const u8, image_len: u32, out_result: ?*dfu_host.Result) u16 {
    return dfu_host.ra8_dfu_host_program(@fromBackingInt(@intCast(host_speed)), image, image_len, out_result);
}

const test_block_bytes: usize = 64;
const test_img_fill: u8 = 0xA5;
const test_err_unknown: u16 = 0xFFFF;
const test_err_custom: u16 = 0xBEEF;
const test_flash_stub: u16 = 0x0107;
const test_line_j: u16 = 1;
const test_max_usb_addr: u8 = 127;

const DfuHostMock = struct {
    init_err: ra8_err_t = err_code.k_ra8_ok,
    xfer_err: ra8_err_t = err_code.k_ra8_ok,
    last_speed: u8 = usb.speed_fs,
    init_calls: u32 = 0,
    deinit_calls: u32 = 0,
    clock_ms: u32 = 0,
};

var s_mock: DfuHostMock = .{};

fn resetMock() void {
    s_mock = .{};
}

export fn ra8_usb_host_init(speed: u8) callconv(.c) ra8_err_t {
    s_mock.last_speed = speed;
    s_mock.init_calls += 1;
    return s_mock.init_err;
}

export fn ra8_usb_host_deinit(speed: u8) callconv(.c) ra8_err_t {
    s_mock.last_speed = speed;
    s_mock.deinit_calls += 1;
    return err_code.k_ra8_ok;
}

export fn ra8_usb_host_bus_reset(speed: u8, _: bool) callconv(.c) ra8_err_t {
    s_mock.last_speed = speed;
    return err_code.k_ra8_ok;
}

export fn ra8_usb_host_set_uact(speed: u8, _: bool) callconv(.c) ra8_err_t {
    s_mock.last_speed = speed;
    return err_code.k_ra8_ok;
}

export fn ra8_usb_host_set_target(speed: u8, dev_addr: u8) callconv(.c) ra8_err_t {
    s_mock.last_speed = speed;
    return if (dev_addr <= test_max_usb_addr) err_code.k_ra8_ok else err_code.k_ra8_err_invalid_arg;
}

export fn ra8_usb_host_line_state(speed: u8) callconv(.c) u16 {
    s_mock.last_speed = speed;
    return test_line_j;
}

export fn ra8_usb_host_control_xfer(
    speed: u8,
    setup: ?*const usb.Setup,
    data: ?[*]u8,
    data_len: u16,
    out_received: ?*u16,
) callconv(.c) ra8_err_t {
    s_mock.last_speed = speed;
    if (setup == null) return err_code.k_ra8_err_null_ptr;
    if (data) |buf| {
        if (data_len > 0) buf[0] = 0;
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
    return if (cfg != null) test_flash_stub else err_code.k_ra8_err_null_ptr;
}

export fn ra8_flash_set_window(low: usize, high: usize) callconv(.c) u16 {
    return if (low <= high) test_flash_stub else err_code.k_ra8_err_invalid_arg;
}

export fn ra8_flash_write_block(_: u32, src: ?[*]const u8, len: u32, _: u8) callconv(.c) u16 {
    return if (src != null and len > 0) test_flash_stub else err_code.k_ra8_err_invalid_arg;
}

export fn ra8_scb_set_vtor(_: usize) callconv(.c) void {}

test "dfu_host_run preserves named and unknown init error codes across C ABI" {
    var img: [test_block_bytes]u8 = @splat(0);
    img[0] = test_img_fill;
    var res = std.mem.zeroes(dfu_host.Result);

    resetMock();
    s_mock.init_err = err_code.k_ra8_err_hw_init_failed;
    var err = ra8_dfu_host_run(usb.speed_hs, &img, img.len, &res);
    try std.testing.expectEqual(err_code.k_ra8_err_hw_init_failed, err);
    try std.testing.expectEqual(err_code.k_ra8_err_hw_init_failed, res.last_err);
    try std.testing.expectEqual(@as(u32, 1), s_mock.init_calls);
    try std.testing.expectEqual(@as(u32, 0), s_mock.deinit_calls);

    resetMock();
    s_mock.init_err = test_err_unknown;
    err = ra8_dfu_host_run(usb.speed_fs, &img, img.len, &res);
    try std.testing.expectEqual(test_err_unknown, err);
    try std.testing.expectEqual(test_err_unknown, res.last_err);
}

test "dfu_host_program preserves named and unknown xfer error codes and deinits" {
    var img: [test_block_bytes]u8 = @splat(0);
    img[0] = test_img_fill;
    var res = std.mem.zeroes(dfu_host.Result);

    resetMock();
    s_mock.xfer_err = err_code.k_ra8_err_busy;
    var err = ra8_dfu_host_program(usb.speed_hs, &img, img.len, &res);
    try std.testing.expectEqual(err_code.k_ra8_err_busy, err);
    try std.testing.expectEqual(err_code.k_ra8_err_busy, res.last_err);
    try std.testing.expectEqual(@as(u32, 1), s_mock.deinit_calls);

    resetMock();
    s_mock.xfer_err = test_err_custom;
    err = ra8_dfu_host_program(usb.speed_hs, &img, img.len, &res);
    try std.testing.expectEqual(test_err_custom, err);
    try std.testing.expectEqual(test_err_custom, res.last_err);
    try std.testing.expectEqual(@as(u32, 1), s_mock.deinit_calls);
}

test "dfu_host_run records null_ptr in out.last_err when image is null" {
    var res = std.mem.zeroes(dfu_host.Result);
    resetMock();
    const err = ra8_dfu_host_run(usb.speed_hs, null, test_block_bytes, &res);
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, err);
    try std.testing.expectEqual(err_code.k_ra8_err_null_ptr, res.last_err);
    try std.testing.expectEqual(@as(u32, 0), s_mock.init_calls);
}

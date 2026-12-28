//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage top-up for the USB device-mode data path (ra8_usb_xfer).
//! Covers bogus-speed g_dcp_last_err latch, ZLP drain, rearm/park pipe
//! MC/DC, and FRDY timeout/retry legs via ra8_fake_mmio.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

extern var g_dcp_last_err: u8;

const t_nrdysts_all: u16 = 0xFFFF;
const test_usb_speed_bogus: u16 = 9;
const test_usb_pipe_ok: u16 = 1;
const test_usb_pipe_lo_bad: u16 = 0;
const test_usb_pipe_hi_bad: u16 = 99;
const test_usb_dcp_err_arg: u8 = 2;
const test_usb_pipe1_bit: u16 = 0x02;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "ra8_usb_dcp_in_data rejects bogus speed and stamps g_dcp_last_err" {
    prep();

    const dcp_err: *volatile u8 = @volatileCast(&g_dcp_last_err);
    dcp_err.* = 0;
    const buf = [4]u8{ 0x11, 0x22, 0x33, 0x44 };
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_dcp_in_data(@intCast(test_usb_speed_bogus), &buf, 4),
    );
    try std.testing.expectEqual(test_usb_dcp_err_arg, dcp_err.*);
}

test "ra8_usb_queue_out ZLP leg releases bank via BCLR and reports no_data" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    var out: [8]u8 = @splat(0);
    var len: u16 = 8;

    reg.*.BRDYSTS = test_usb_pipe1_bit;
    reg.*.CFIFOCTR = @intCast(soc.usb.ra8_fifoctr_frdy);

    try std.testing.expectEqual(
        fw_err.no_data,
        hal.abi.ra8_usb_queue_out(hal.usb.speed_fs, @intCast(test_usb_pipe_ok), &out, &len, true),
    );
    try std.testing.expectEqual(@as(u16, 0), len);
    try std.testing.expect((reg.*.CFIFOCTR & @as(u16, @intCast(soc.usb.ra8_fifoctr_bclr))) != 0);
}

test "ra8_usb_rearm_out_pipe acks NRDYSTS + forces PID=BUF, rejects bogus speed" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.NRDYSTS = t_nrdysts_all;
    reg.*.PIPECTR[0] = @intCast(soc.usb.ra8_pid_nak);

    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_rearm_out_pipe(hal.usb.speed_fs, @intCast(test_usb_pipe_ok)),
    );
    const nrdysts_expected: u16 = ~test_usb_pipe1_bit;
    try std.testing.expectEqual(nrdysts_expected, reg.*.NRDYSTS);
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.ra8_pid_buf)),
        reg.*.PIPECTR[0] & @as(u16, @intCast(soc.usb.ra8_pid_mask)),
    );

    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_rearm_out_pipe(@intCast(test_usb_speed_bogus), @intCast(test_usb_pipe_ok)),
    );
}

test "mcdc: ra8_usb_rearm_out_pipe pipe_num decision" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));

    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_rearm_out_pipe(hal.usb.speed_fs, @intCast(test_usb_pipe_ok)),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_rearm_out_pipe(hal.usb.speed_fs, @intCast(test_usb_pipe_lo_bad)),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_rearm_out_pipe(hal.usb.speed_fs, @intCast(test_usb_pipe_hi_bad)),
    );
}

test "ra8_usb_park_out_pipe forces PID=NAK, rejects bogus speed" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.PIPECTR[0] = @intCast(soc.usb.ra8_pid_buf);

    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_park_out_pipe(hal.usb.speed_fs, @intCast(test_usb_pipe_ok)),
    );
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.ra8_pid_nak)),
        reg.*.PIPECTR[0] & @as(u16, @intCast(soc.usb.ra8_pid_mask)),
    );

    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_park_out_pipe(@intCast(test_usb_speed_bogus), @intCast(test_usb_pipe_ok)),
    );
}

test "mcdc: ra8_usb_park_out_pipe pipe_num decision" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));

    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_park_out_pipe(hal.usb.speed_fs, @intCast(test_usb_pipe_ok)),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_park_out_pipe(hal.usb.speed_fs, @intCast(test_usb_pipe_lo_bad)),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_park_out_pipe(hal.usb.speed_fs, @intCast(test_usb_pipe_hi_bad)),
    );
}

test "ra8_usb_queue_in FRDY timeout leg + satisfy-after retry leg" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));
    const reg = soc.usb.ra8_usb_fs();

    const payload = [4]u8{ 0x11, 0x22, 0x33, 0x44 };
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.*.CFIFOCTR));
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_queue_in(hal.usb.speed_fs, @intCast(test_usb_pipe_ok), &payload, 4),
    );

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.*.CFIFOCTR, 2));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_queue_in(hal.usb.speed_fs, @intCast(test_usb_pipe_ok), &payload, 4),
    );
    try std.testing.expect((reg.*.CFIFOCTR & @as(u16, @intCast(soc.usb.ra8_fifoctr_bval))) != 0);
}

test "ra8_usb_dcp_in_data FRDY timeout: chunk-push and ZLP legs" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));
    const reg = soc.usb.ra8_usb_fs();

    const payload = [4]u8{ 0xA1, 0xA2, 0xA3, 0xA4 };
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.*.CFIFOCTR));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_usb_dcp_in_data(hal.usb.speed_fs, &payload, 4));
    try std.testing.expectEqual(fw_err.hw_timeout, hal.abi.ra8_usb_dcp_in_data(hal.usb.speed_fs, null, 0));
}

test "ra8_usb_queue_out FRDY timeout leg after BRDY latch" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_device_init(hal.usb.speed_fs));
    const reg = soc.usb.ra8_usb_fs();

    var out: [8]u8 = @splat(0);
    var len: u16 = 8;
    reg.*.BRDYSTS = test_usb_pipe1_bit;
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.*.CFIFOCTR));
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_queue_out(hal.usb.speed_fs, @intCast(test_usb_pipe_ok), &out, &len, true),
    );
}

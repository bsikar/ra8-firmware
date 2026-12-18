//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage top-up for the USB device-mode data path (ra8_usb_xfer.c).
//! Covers bogus-speed g_dcp_last_err latch, ZLP drain, rearm/park pipe
//! MC/DC, and FRDY timeout/retry legs via ra8_fake_mmio.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");

extern var g_dcp_last_err: u8;

const k_t_nrdysts_all: u16 = 0xFFFF;
const k_test_usb_speed_bogus: u16 = 9;
const k_test_usb_pipe_ok: u16 = 1;
const k_test_usb_pipe_lo_bad: u16 = 0;
const k_test_usb_pipe_hi_bad: u16 = 99;
const k_test_usb_dcp_err_arg: u8 = 2;
const k_test_usb_pipe1_bit: u16 = 0x02;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

test "ra8_usb_dcp_in_data rejects bogus speed and stamps g_dcp_last_err" {
    prep();

    const dcp_err: *volatile u8 = @volatileCast(&g_dcp_last_err);
    dcp_err.* = 0;
    const buf = [4]u8{ 0x11, 0x22, 0x33, 0x44 };
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_dcp_in_data(@intCast(k_test_usb_speed_bogus), &buf, 4),
    );
    try std.testing.expectEqual(k_test_usb_dcp_err_arg, dcp_err.*);
}

test "ra8_usb_queue_out ZLP leg releases bank via BCLR and reports no_data" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    var out: [8]u8 = @splat(0);
    var len: u16 = 8;

    reg.*.BRDYSTS = k_test_usb_pipe1_bit;
    reg.*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);

    try std.testing.expectEqual(
        c.k_ra8_err_no_data,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_ok), &out, &len, true),
    );
    try std.testing.expectEqual(@as(u16, 0), len);
    try std.testing.expect((reg.*.CFIFOCTR & @as(u16, @intCast(soc.usb.k_ra8_fifoctr_bclr))) != 0);
}

test "ra8_usb_rearm_out_pipe acks NRDYSTS + forces PID=BUF, rejects bogus speed" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.NRDYSTS = k_t_nrdysts_all;
    reg.*.PIPECTR[0] = @intCast(soc.usb.k_ra8_pid_nak);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_rearm_out_pipe(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_ok)),
    );
    const nrdysts_expected: u16 = ~k_test_usb_pipe1_bit;
    try std.testing.expectEqual(nrdysts_expected, reg.*.NRDYSTS);
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.k_ra8_pid_buf)),
        reg.*.PIPECTR[0] & @as(u16, @intCast(soc.usb.k_ra8_pid_mask)),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_rearm_out_pipe(@intCast(k_test_usb_speed_bogus), @intCast(k_test_usb_pipe_ok)),
    );
}

test "mcdc: ra8_usb_rearm_out_pipe pipe_num decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_rearm_out_pipe(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_ok)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_rearm_out_pipe(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_lo_bad)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_rearm_out_pipe(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_hi_bad)),
    );
}

test "ra8_usb_park_out_pipe forces PID=NAK, rejects bogus speed" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.PIPECTR[0] = @intCast(soc.usb.k_ra8_pid_buf);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_park_out_pipe(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_ok)),
    );
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.k_ra8_pid_nak)),
        reg.*.PIPECTR[0] & @as(u16, @intCast(soc.usb.k_ra8_pid_mask)),
    );

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_park_out_pipe(@intCast(k_test_usb_speed_bogus), @intCast(k_test_usb_pipe_ok)),
    );
}

test "mcdc: ra8_usb_park_out_pipe pipe_num decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_park_out_pipe(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_ok)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_park_out_pipe(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_lo_bad)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_park_out_pipe(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_hi_bad)),
    );
}

test "ra8_usb_queue_in FRDY timeout leg + satisfy-after retry leg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    const reg = soc.usb.ra8_usb_fs();

    const payload = [4]u8{ 0x11, 0x22, 0x33, 0x44 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.CFIFOCTR));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_ok), &payload, 4),
    );

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.*.CFIFOCTR, 2));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_ok), &payload, 4),
    );
    try std.testing.expect((reg.*.CFIFOCTR & @as(u16, @intCast(soc.usb.k_ra8_fifoctr_bval))) != 0);
}

test "ra8_usb_dcp_in_data FRDY timeout: chunk-push and ZLP legs" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    const reg = soc.usb.ra8_usb_fs();

    const payload = [4]u8{ 0xA1, 0xA2, 0xA3, 0xA4 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.CFIFOCTR));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_dcp_in_data(c.k_ra8_usb_speed_fs, &payload, 4));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_dcp_in_data(c.k_ra8_usb_speed_fs, null, 0));
}

test "ra8_usb_queue_out FRDY timeout leg after BRDY latch" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    const reg = soc.usb.ra8_usb_fs();

    var out: [8]u8 = @splat(0);
    var len: u16 = 8;
    reg.*.BRDYSTS = k_test_usb_pipe1_bit;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.CFIFOCTR));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_test_usb_pipe_ok), &out, &len, true),
    );
}

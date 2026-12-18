//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vector tests for the native USB device-mode driver (ra8_usb.c).
//! Drives N+1 minimal MC/DC vectors for compound boolean decisions in
//! ra8_usb.c and ra8_usb_xfer.c.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");

const k_t_oversize_buf: u16 = 128;

const k_mcdc_usb_pipe_lo_bad: u16 = 0;
const k_mcdc_usb_pipe_hi_bad: u16 = 99;
const k_mcdc_usb_pipe_ok: u16 = 1;
const k_mcdc_usb_ep_lo_bad: u16 = 0;
const k_mcdc_usb_ep_hi_bad: u16 = 99;
const k_mcdc_usb_ep_ok: u16 = 1;
const k_mcdc_usb_mp_lo_bad: u16 = 0;
const k_mcdc_usb_mp_hi_bad: u16 = 9999;
const k_mcdc_usb_mp_ok: u16 = 64;
const k_mcdc_usb_len_zero: u16 = 0;
const k_mcdc_usb_len_ok: u16 = 4;
const k_mcdc_usb_len_too_big: u16 = 9999;
const k_mcdc_usb_speed_bogus: u16 = 9;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "mcdc: check_ep_args pipe_num decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_lo_bad),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_hi_bad),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
}

test "mcdc: check_ep_args ep_addr decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_lo_bad),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_hi_bad),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
}

test "mcdc: check_ep_args dir decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_out,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_ok),
            @intCast(9),
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
}

test "mcdc: check_ep_args max_packet decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_ok,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_lo_bad,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_configure_endpoint(
            c.k_ra8_usb_speed_fs,
            @intCast(k_mcdc_usb_pipe_ok),
            @intCast(k_mcdc_usb_ep_ok),
            c.k_ra8_usb_ep_dir_in,
            c.k_ra8_usb_ep_type_bulk,
            k_mcdc_usb_mp_hi_bad,
        ),
    );
}

test "mcdc: queue_in pipe_num decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var buf: [4]u8 = @splat(0);
    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, k_mcdc_usb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_lo_bad), &buf, k_mcdc_usb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_hi_bad), &buf, k_mcdc_usb_len_ok),
    );
}

test "mcdc: queue_in (len/data) compound decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var buf: [4]u8 = @splat(0);
    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, k_mcdc_usb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, k_mcdc_usb_len_too_big),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), null, k_mcdc_usb_len_ok),
    );
    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_queue_in(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), null, k_mcdc_usb_len_zero),
    );
}

test "mcdc: queue_out NULL-arg decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var len: u16 = 8;

    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(
        c.k_ra8_err_no_data,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, &len, true),
    );
    len = 8;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), null, &len, true),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, null, true),
    );
}

test "mcdc: queue_out pipe_num decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var len: u16 = 8;

    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(
        c.k_ra8_err_no_data,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, &len, true),
    );
    len = 8;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_lo_bad), &buf, &len, true),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_hi_bad), &buf, &len, true),
    );
}

test "mcdc: queue_out *inout_len decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var buf: [8]u8 = @splat(0);
    var len: u16 = k_mcdc_usb_len_ok + 4;

    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(
        c.k_ra8_err_no_data,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, &len, true),
    );
    var zero: u16 = k_mcdc_usb_len_zero;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, &zero, true),
    );
    var big: u16 = k_mcdc_usb_len_too_big;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_queue_out(c.k_ra8_usb_speed_fs, @intCast(k_mcdc_usb_pipe_ok), &buf, &big, true),
    );
}

test "mcdc: enter_stop speed decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_enter_stop(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_enter_stop(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_enter_stop(@intCast(k_mcdc_usb_speed_bogus)),
    );
}

test "mcdc: exit_stop speed decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));
    _ = c.ra8_usb_enter_stop(c.k_ra8_usb_speed_fs);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_exit_stop(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_hs));
    _ = c.ra8_usb_enter_stop(c.k_ra8_usb_speed_hs);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_exit_stop(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_exit_stop(@intCast(k_mcdc_usb_speed_bogus)),
    );
}

test "mcdc: dcp_in_data (len/data) compound decision" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_device_init(c.k_ra8_usb_speed_fs));

    var big_buf: [k_t_oversize_buf]u8 = @splat(0);
    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_dcp_in_data(c.k_ra8_usb_speed_fs, &big_buf, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_dcp_in_data(c.k_ra8_usb_speed_fs, null, 4));
    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_dcp_in_data(c.k_ra8_usb_speed_fs, null, 0));
    soc.usb.ra8_usb_fs().*.CFIFOCTR = @intCast(soc.usb.k_ra8_fifoctr_frdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_dcp_in_data(c.k_ra8_usb_speed_fs, &big_buf, 64));
}

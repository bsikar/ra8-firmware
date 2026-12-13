//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! White-box coverage for host-audio pipe setup error propagation.

const std = @import("std");
const c = @import("c");

const k_t_pipe_first_call: u8 = 1;
const k_t_pipe_never_fail: u8 = 0xFF;

var s_configure_call_count: u8 = 0;
var s_configure_fail_call: u8 = 0;

export fn internal_mock_configure_endpoint(
    speed: c.ra8_usb_speed_t,
    pipe_num: u8,
    ep_addr: u8,
    dir: c.ra8_usb_ep_dir_t,
    typ: c.ra8_usb_ep_type_t,
    max_packet: u16,
) callconv(.c) c.ra8_err_t {
    _ = speed;
    _ = pipe_num;
    _ = ep_addr;
    _ = dir;
    _ = typ;
    _ = max_packet;
    s_configure_call_count += 1;
    return if (s_configure_call_count == s_configure_fail_call) c.k_ra8_err_invalid_arg else c.k_ra8_ok;
}

fn prepPipeTest(fail_call: u8) void {
    s_configure_call_count = 0;
    s_configure_fail_call = fail_call;
    c.s_state.speed = c.k_ra8_usb_speed_fs;
    c.s_state.device.iso_out_ep = 1;
    c.s_state.device.iso_out_max_packet = 64;
    c.s_state.device.iso_in_ep = 0;
    c.s_state.device.iso_in_max_packet = 0;
}

test "host audio propagates ISO-OUT setup failure" {
    prepPipeTest(k_t_pipe_first_call);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.internal_configure_pipes());
    try std.testing.expectEqual(k_t_pipe_first_call, s_configure_call_count);

    prepPipeTest(k_t_pipe_never_fail);
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_configure_pipes());
}

test "host audio walk-desc propagates pipe setup status" {
    prepPipeTest(k_t_pipe_first_call);
    c.s_state.initialized = true;
    c.s_state.attached = false;
    c.s_state.step = c.k_ra8_haud_step_walk_desc;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_haud_step_pipe_cov());
    try std.testing.expect(!c.s_state.attached);
    try std.testing.expectEqual(c.k_ra8_haud_step_walk_desc, c.s_state.step);

    prepPipeTest(k_t_pipe_never_fail);
    c.s_state.initialized = true;
    c.s_state.attached = false;
    c.s_state.step = c.k_ra8_haud_step_walk_desc;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_haud_step_pipe_cov());
    try std.testing.expect(c.s_state.attached);
    try std.testing.expectEqual(c.k_ra8_haud_step_done, c.s_state.step);
}

test "host audio private copy has complete MC/DC vectors" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_haud_init_pipe_cov(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_haud_close_pipe_cov());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_haud_init_pipe_cov(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_haud_close_pipe_cov());
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_haud_init_pipe_cov(@as(c.ra8_usb_speed_t, 9)),
    );

    var sample: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_haud_send_samples_pipe_cov(null, 4));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_haud_send_samples_pipe_cov(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_haud_send_samples_pipe_cov(&sample, 1));

    try std.testing.expect(c.internal_format_ok(2, 16, 48000));
    try std.testing.expect(!c.internal_format_ok(0, 16, 48000));
    try std.testing.expect(!c.internal_format_ok(9, 16, 48000));
    try std.testing.expect(!c.internal_format_ok(2, 4, 48000));
    try std.testing.expect(!c.internal_format_ok(2, 64, 48000));
    try std.testing.expect(!c.internal_format_ok(2, 16, 4000));
    try std.testing.expect(!c.internal_format_ok(2, 16, 384000));
}

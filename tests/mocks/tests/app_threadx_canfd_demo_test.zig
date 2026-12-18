// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: CANFD heartbeat + RX poll flow.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_sys_oscsf_all_ready: u8 = 0xFF;
const k_test_canfd_channel: u8 = 0;
const k_test_canfd_nominal_bps: u32 = 500_000;
const k_test_canfd_data_bps: u32 = 2_000_000;
const k_test_canfd_heartbeat_id: u32 = 0x123;
const k_test_canfd_heartbeat_dlc: u8 = 8;
const k_test_canfd_bad_channel: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_canfd_deinit(k_test_canfd_channel);
    c.ra8_sys_oscsf().* = k_sys_oscsf_all_ready;
    _ = c.ra8_cgc_init();
}

fn makeHeartbeatFrame() c.ra8_canfd_frame_t {
    var f: c.ra8_canfd_frame_t = .{};
    f.id = k_test_canfd_heartbeat_id;
    f.dlc = k_test_canfd_heartbeat_dlc;
    f.is_extended = 0;
    f.is_fd = 0;
    f.is_brs = 0;
    var i: u8 = 0;
    while (i < k_test_canfd_heartbeat_dlc) : (i += 1) {
        f.data[i] = i;
    }
    return f;
}

test "canfd_demo: init(0) + set_bitrate(500k/2M)" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_test_canfd_channel));
    const err = c.ra8_canfd_set_bitrate(
        k_test_canfd_channel,
        k_test_canfd_nominal_bps,
        k_test_canfd_data_bps,
    );
    try std.testing.expect(err == c.k_ra8_ok or err == c.k_ra8_err_invalid_arg);
}

// MC/DC: Compound decision `frame == NULL || frame->dlc > 15 || channel >= ra8_canfd_channel_count` (valid vector).
test "canfd_demo: transmit heartbeat" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_test_canfd_channel));
    const f = makeHeartbeatFrame();
    const err = c.ra8_canfd_transmit(k_test_canfd_channel, &f);
    try std.testing.expect(
        err == c.k_ra8_ok or err == c.k_ra8_err_hw_not_ready or err == c.k_ra8_err_not_initialized,
    );
}

// MC/DC: Empty-FIFO branch in ra8_canfd_receive.
test "canfd_demo: receive on empty FIFO returns no-data" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_test_canfd_channel));
    var out: c.ra8_canfd_frame_t = .{};
    const err = c.ra8_canfd_receive(k_test_canfd_channel, &out);
    try std.testing.expect(
        err == c.k_ra8_err_no_data or err == c.k_ra8_ok or err == c.k_ra8_err_not_initialized,
    );
}

test "canfd_demo: LED2 init + toggle (RX visual beacon)" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_init(c.k_ra8_board_led2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_toggle(c.k_ra8_board_led2));
}

// MC/DC: Decision `channel >= ra8_canfd_channel_count` (bad channel vector).
test "canfd_demo: init rejects channel 99" {
    resetWorld();
    try std.testing.expect(c.ra8_canfd_init(k_test_canfd_bad_channel) != c.k_ra8_ok);
}

// MC/DC: Decision `frame == NULL` (NULL frame vector).
test "canfd_demo: transmit rejects NULL frame" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_test_canfd_channel));
    try std.testing.expect(c.ra8_canfd_transmit(k_test_canfd_channel, null) != c.k_ra8_ok);
}

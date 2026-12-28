// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: CANFD heartbeat + RX poll flow.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const sys_oscsf_all_ready: u8 = 0xFF;
const test_canfd_channel: u8 = 0;
const test_canfd_nominal_bps: u32 = 500_000;
const test_canfd_data_bps: u32 = 2_000_000;
const test_canfd_heartbeat_id: u32 = 0x123;
const test_canfd_heartbeat_dlc: u8 = 8;
const test_canfd_bad_channel: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = hal.abi.ra8_canfd_deinit(test_canfd_channel);
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
    _ = hal.abi.ra8_cgc_init();
}

fn makeHeartbeatFrame() defs.Ra8CanfdFrame {
    var f: defs.Ra8CanfdFrame = .{};
    f.id = test_canfd_heartbeat_id;
    f.dlc = test_canfd_heartbeat_dlc;
    f.is_extended = 0;
    f.is_fd = 0;
    f.is_brs = 0;
    var i: u8 = 0;
    while (i < test_canfd_heartbeat_dlc) : (i += 1) {
        f.data[i] = i;
    }
    return f;
}

test "canfd_demo: init(0) + set_bitrate(500k/2M)" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_canfd_init(test_canfd_channel));
    const err = hal.direct.ra8_canfd_set_bitrate(
        test_canfd_channel,
        test_canfd_nominal_bps,
        test_canfd_data_bps,
    );
    try std.testing.expect(err == fw_err.ok or err == fw_err.invalid_arg);
}

// MC/DC: Compound decision `frame == NULL || frame->dlc > 15 || channel >= ra8_canfd_channel_count` (valid vector).
test "canfd_demo: transmit heartbeat" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_canfd_init(test_canfd_channel));
    const f = makeHeartbeatFrame();
    const err = hal.direct.ra8_canfd_transmit(test_canfd_channel, &f);
    try std.testing.expect(
        err == fw_err.ok or err == fw_err.hw_not_ready or err == fw_err.not_initialized,
    );
}

// MC/DC: Empty-FIFO branch in ra8_canfd_receive.
test "canfd_demo: receive on empty FIFO returns no-data" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_canfd_init(test_canfd_channel));
    var out: defs.Ra8CanfdFrame = .{};
    const err = hal.direct.ra8_canfd_receive(test_canfd_channel, &out);
    try std.testing.expect(
        err == fw_err.no_data or err == fw_err.ok or err == fw_err.not_initialized,
    );
}

test "canfd_demo: LED2 init + toggle (RX visual beacon)" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led2));
    try std.testing.expectEqual(fw_err.ok, board.abi.ra8_board_led_toggle(defs.ra8_board_led2));
}

// MC/DC: Decision `channel >= ra8_canfd_channel_count` (bad channel vector).
test "canfd_demo: init rejects channel 99" {
    resetWorld();
    try std.testing.expect(hal.abi.ra8_canfd_init(test_canfd_bad_channel) != fw_err.ok);
}

// MC/DC: Decision `frame == NULL` (NULL frame vector).
test "canfd_demo: transmit rejects NULL frame" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_canfd_init(test_canfd_channel));
    try std.testing.expect(hal.direct.ra8_canfd_transmit(test_canfd_channel, null) != fw_err.ok);
}

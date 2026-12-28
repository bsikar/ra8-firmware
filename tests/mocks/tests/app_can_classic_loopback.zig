// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_can_classic_loopback`.
//! Mirrors `examples/ek_ra8d2/can_classic_loopback/src/main` bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const can_sts_all_ones: u32 = 0xFFFFFFFF;
const test_can_classic_bitrate: u32 = 250000;
const test_can_classic_id: u32 = 0x456;
const test_can_classic_ctme_mask: u32 = @as(u32, 1) << 24;
const test_can_classic_ctms_shift: u5 = 25;
const test_can_classic_ctms_intl: u32 = 0x3;

const test_can_classic_channel: u8 = 0;
const test_can_classic_dlc: u8 = 8;
const test_can_classic_bad_chan: u8 = 9;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// Golden bring-up: init + classic-mode bitrate + loopback ok.
// MC/DC: `ra8_canfd_init != ok || ra8_canfd_set_bitrate != ok` (3 vectors).
test "can_classic_loopback: init + classic bitrate ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_canfd_init(test_can_classic_channel));
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_canfd_set_bitrate(test_can_classic_channel, test_can_classic_bitrate, 0),
    );
}

// ra8_canfd_set_test_mode lands the internal-loopback selector.
// MC/DC: `reg == nullptr` (valid channel here + bad channel below).
test "can_classic_loopback: CTME / CTMS bits stamped" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_canfd_init(test_can_classic_channel));
    const reg = soc.canfd.ra8_canfd(test_can_classic_channel);
    try std.testing.expect(reg != null);
    reg.?.CFDC[0].STS = can_sts_all_ones;
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_canfd_set_test_mode(test_can_classic_channel, soc.canfd.ra8_ctms_self_test_1),
    );
    const actual = reg.?.CFDC[0].CTR;
    try std.testing.expect((actual & test_can_classic_ctme_mask) != 0);
    try std.testing.expectEqual(
        test_can_classic_ctms_intl,
        (actual >> test_can_classic_ctms_shift) & 0x3,
    );
}

// Transmit a classic frame (is_fd = 0).
// MC/DC: `transmit != ok || receive != ok`.
test "can_classic_loopback: TX classic frame" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_canfd_init(test_can_classic_channel));
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_canfd_set_bitrate(test_can_classic_channel, test_can_classic_bitrate, 0),
    );
    var tx: defs.Ra8CanfdFrame = .{
        .id = test_can_classic_id,
        .dlc = test_can_classic_dlc,
        .is_extended = 0,
        .is_fd = 0,
        .is_brs = 0,
    };
    const payload = [_]u8{ 0x01, 0xC1, 0xA5, 0x5C, 0x10, 0x20, 0x30, 0x40 };
    @memcpy(tx.data[0..payload.len], &payload);

    try std.testing.expectEqual(err.ok, hal.direct.ra8_canfd_transmit(test_can_classic_channel, &tx));
    var rx: defs.Ra8CanfdFrame = .{};
    const r = hal.direct.ra8_canfd_receive(test_can_classic_channel, &rx);
    try std.testing.expect(r == err.ok or r == err.no_data);
}

// Bad channel rejected by ra8_canfd_init.
// MC/DC: `channel < max_channel`.
test "can_classic_loopback: bad channel rejected" {
    resetWorld();
    try std.testing.expect(hal.abi.ra8_canfd_init(test_can_classic_bad_chan) != err.ok);
}

// Zero nominal bitrate rejected.
// MC/DC: `bitrate_bps == 0`.
test "can_classic_loopback: zero bitrate rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_canfd_init(test_can_classic_channel));
    try std.testing.expect(hal.direct.ra8_canfd_set_bitrate(test_can_classic_channel, 0, 0) != err.ok);
}

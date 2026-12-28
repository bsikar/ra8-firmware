// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_canfd_loopback`.
//! Mirrors `examples/ek_ra8d2/canfd_loopback/src/main` bring-up flow.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const canfd_sts_all_ones: u32 = 0xFFFFFFFF;
const test_canfd_app_bitrate: u32 = 500000;
const test_canfd_app_id: u32 = 0x123;
const test_canfd_app_ctme_mask: u32 = @as(u32, 1) << 24;
const test_canfd_app_ctms_shift: u5 = 25;
const test_canfd_app_ctms_intl: u32 = 0x3;

const test_canfd_app_channel: u8 = 0;
const test_canfd_app_dlc: u8 = 8;
const test_canfd_app_bad_chan: u8 = 9;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// Golden-path bring-up replays main.zig canfd_demo_setup_or_halt.
// MC/DC: `ra8_canfd_init != ok || ra8_canfd_set_bitrate != ok` (3 vectors).
test "canfd_loopback: init + bitrate ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_canfd_init(test_canfd_app_channel));
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_canfd_set_bitrate(
            test_canfd_app_channel,
            test_canfd_app_bitrate,
            test_canfd_app_bitrate,
        ),
    );
}

// ra8_canfd_set_test_mode lands the internal-loopback selector.
// MC/DC: `ra8_canfd(channel) == nullptr`.
test "canfd_loopback: CTME / CTMS bits stamped" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_canfd_init(test_canfd_app_channel));
    const reg = soc.canfd.ra8_canfd(test_canfd_app_channel);
    try std.testing.expect(reg != null);
    reg.?.CFDC[0].STS = canfd_sts_all_ones;
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_canfd_set_test_mode(test_canfd_app_channel, soc.canfd.ra8_ctms_self_test_1),
    );
    const actual = reg.?.CFDC[0].CTR;
    try std.testing.expect((actual & test_canfd_app_ctme_mask) != 0);
    try std.testing.expectEqual(
        test_canfd_app_ctms_intl,
        (actual >> test_canfd_app_ctms_shift) & 0x3,
    );
}

// One TX + RX poll round-trip exercises both API call sites.
// MC/DC: `transmit != ok || receive != ok`.
test "canfd_loopback: TX + RX poll round-trip" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_canfd_init(test_canfd_app_channel));
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_canfd_set_bitrate(
            test_canfd_app_channel,
            test_canfd_app_bitrate,
            test_canfd_app_bitrate,
        ),
    );
    var tx: defs.Ra8CanfdFrame = .{
        .id = test_canfd_app_id,
        .dlc = test_canfd_app_dlc,
        .is_extended = 0,
        .is_fd = 0,
        .is_brs = 0,
    };
    const payload = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x11, 0x22, 0x33 };
    @memcpy(tx.data[0..payload.len], &payload);

    try std.testing.expectEqual(err.ok, hal.direct.ra8_canfd_transmit(test_canfd_app_channel, &tx));
    var rx: defs.Ra8CanfdFrame = .{};
    const r = hal.direct.ra8_canfd_receive(test_canfd_app_channel, &rx);
    try std.testing.expect(r == err.ok or r == err.no_data);
}

// Bad channel index is rejected by ra8_canfd_init.
test "canfd_loopback: bad channel rejected" {
    resetWorld();
    try std.testing.expect(hal.abi.ra8_canfd_init(test_canfd_app_bad_chan) != err.ok);
}

// Zero bitrate is rejected by ra8_canfd_set_bitrate.
test "canfd_loopback: zero bitrate rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_canfd_init(test_canfd_app_channel));
    try std.testing.expect(hal.direct.ra8_canfd_set_bitrate(test_canfd_app_channel, 0, 0) != err.ok);
}

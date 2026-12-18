// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_canfd_loopback.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/canfd_loopback/src/main.c` bring-up flow.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_canfd_sts_all_ones: u32 = 0xFFFFFFFF;
const k_test_canfd_app_bitrate: u32 = 500000;
const k_test_canfd_app_id: u32 = 0x123;
const k_test_canfd_app_ctme_mask: u32 = @as(u32, 1) << 24;
const k_test_canfd_app_ctms_shift: u5 = 25;
const k_test_canfd_app_ctms_intl: u32 = 0x3;

const k_test_canfd_app_channel: u8 = 0;
const k_test_canfd_app_dlc: u8 = 8;
const k_test_canfd_app_bad_chan: u8 = 9;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// Golden-path bring-up replays main.c canfd_demo_setup_or_halt.
// MC/DC: `ra8_canfd_init != ok || ra8_canfd_set_bitrate != ok` (3 vectors).
test "canfd_loopback: init + bitrate ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_test_canfd_app_channel));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_bitrate(
            k_test_canfd_app_channel,
            k_test_canfd_app_bitrate,
            k_test_canfd_app_bitrate,
        ),
    );
}

// ra8_canfd_set_test_mode lands the internal-loopback selector.
// MC/DC: `ra8_canfd(channel) == nullptr`.
test "canfd_loopback: CTME / CTMS bits stamped" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_test_canfd_app_channel));
    const reg = c.ra8_canfd(k_test_canfd_app_channel);
    try std.testing.expect(reg != null);
    reg.?.CFDC[0].STS = k_canfd_sts_all_ones;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_test_mode(k_test_canfd_app_channel, c.k_ra8_ctms_self_test_1),
    );
    const actual = reg.?.CFDC[0].CTR;
    try std.testing.expect((actual & k_test_canfd_app_ctme_mask) != 0);
    try std.testing.expectEqual(
        k_test_canfd_app_ctms_intl,
        (actual >> k_test_canfd_app_ctms_shift) & 0x3,
    );
}

// One TX + RX poll round-trip exercises both API call sites.
// MC/DC: `transmit != ok || receive != ok`.
test "canfd_loopback: TX + RX poll round-trip" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_test_canfd_app_channel));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_bitrate(
            k_test_canfd_app_channel,
            k_test_canfd_app_bitrate,
            k_test_canfd_app_bitrate,
        ),
    );
    var tx: c.ra8_canfd_frame_t = .{
        .id = k_test_canfd_app_id,
        .dlc = k_test_canfd_app_dlc,
        .is_extended = 0,
        .is_fd = 0,
        .is_brs = 0,
    };
    const payload = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x11, 0x22, 0x33 };
    @memcpy(tx.data[0..payload.len], &payload);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_transmit(k_test_canfd_app_channel, &tx));
    var rx: c.ra8_canfd_frame_t = .{};
    const r = c.ra8_canfd_receive(k_test_canfd_app_channel, &rx);
    try std.testing.expect(r == c.k_ra8_ok or r == c.k_ra8_err_no_data);
}

// Bad channel index is rejected by ra8_canfd_init.
test "canfd_loopback: bad channel rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_canfd_init(k_test_canfd_app_bad_chan) != c.k_ra8_ok);
}

// Zero bitrate is rejected by ra8_canfd_set_bitrate.
test "canfd_loopback: zero bitrate rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_test_canfd_app_channel));
    try std.testing.expect(c.ra8_canfd_set_bitrate(k_test_canfd_app_channel, 0, 0) != c.k_ra8_ok);
}

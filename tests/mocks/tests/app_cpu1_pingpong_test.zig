// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_cpu1_pingpong.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/cpu1_pingpong/src/main.c` (CPU0-side).

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_ipc_ch_unset: u8 = 0xFF;
const k_test_ppong_magic_ping: u32 = 0x1234;
const k_test_ppong_magic_pong: u32 = 0x4321;
const k_test_ppong_dummy_entry: usize = 0x02080000;
const k_test_ppong_dummy_sp: usize = 0x22180000;
const k_test_ppong_pair_zero: u8 = 0;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_cpu1_halt();
}

// CPU1 release rejects NULL entry / NULL sp / mis-aligned addresses.
// MC/DC: `entry == nullptr || sp == nullptr` (3 vectors + alignment guards).
test "cpu1_pingpong: release validates inputs" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_cpu1_release(@ptrFromInt(k_test_ppong_dummy_entry), @ptrFromInt(k_test_ppong_dummy_sp)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_cpu1_release(null, @ptrFromInt(k_test_ppong_dummy_sp)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_cpu1_release(@ptrFromInt(k_test_ppong_dummy_entry), null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_cpu1_release(@ptrFromInt(k_test_ppong_dummy_entry + 1), @ptrFromInt(k_test_ppong_dummy_sp)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_cpu1_release(@ptrFromInt(k_test_ppong_dummy_entry), @ptrFromInt(k_test_ppong_dummy_sp + 1)),
    );
}

// Successful release transitions CPU1 to running.
test "cpu1_pingpong: release -> is_running" {
    resetWorld();
    try std.testing.expect(!c.ra8_cpu1_is_running());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_cpu1_release(@ptrFromInt(k_test_ppong_dummy_entry), @ptrFromInt(k_test_ppong_dummy_sp)),
    );
    try std.testing.expect(c.ra8_cpu1_is_running());
}

// Halt after release transitions CPU1 back to stopped.
test "cpu1_pingpong: halt round-trip" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_cpu1_release(@ptrFromInt(k_test_ppong_dummy_entry), @ptrFromInt(k_test_ppong_dummy_sp)),
    );
    try std.testing.expect(c.ra8_cpu1_is_running());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cpu1_halt());
    try std.testing.expect(!c.ra8_cpu1_is_running());
}

// Channel-pair resolution honours direction conventions.
// MC/DC: `out == NULL || core out-of-range || pair out-of-range` (4 vectors).
test "cpu1_pingpong: channel-pair resolution MC/DC" {
    resetWorld();
    var ch: u8 = k_ipc_ch_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, k_test_ppong_pair_zero, &ch),
    );
    try std.testing.expectEqual(@as(u8, 2), ch);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, k_test_ppong_pair_zero, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ipc_channel_for_send(@intCast(0xFF), k_test_ppong_pair_zero, &ch),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, 99, &ch),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_recv(c.k_ra8_ipc_core_cpu1, k_test_ppong_pair_zero, &ch),
    );
    try std.testing.expectEqual(@as(u8, 2), ch);
}

// End-to-end ping-pong flow against the IPC mock.
test "cpu1_pingpong: send/recv ping-pong round trip" {
    resetWorld();
    var ch_send_cpu0: u8 = k_ipc_ch_unset;
    var ch_recv_cpu0: u8 = k_ipc_ch_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, k_test_ppong_pair_zero, &ch_send_cpu0),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_recv(c.k_ra8_ipc_core_cpu0, k_test_ppong_pair_zero, &ch_recv_cpu0),
    );

    const cfg_send: c.ra8_ipc_config_t = .{
        .channel = ch_send_cpu0,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = c.k_ra8_ipc_event_msg_ready,
    };
    const cfg_recv: c.ra8_ipc_config_t = .{
        .channel = ch_recv_cpu0,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = c.k_ra8_ipc_event_msg_ready,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg_send));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg_recv));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_send_message(ch_send_cpu0, k_test_ppong_magic_ping));

    const recv_reg = c.ra8_ipc_channel(ch_recv_cpu0);
    try std.testing.expect(recv_reg != null);
    recv_reg.?.RXD = k_test_ppong_magic_pong;
    recv_reg.?.STA = c.k_ra8_ipc_sta_mask_rdy;

    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_recv_message(ch_recv_cpu0, &got));
    try std.testing.expectEqual(k_test_ppong_magic_pong, got);
}

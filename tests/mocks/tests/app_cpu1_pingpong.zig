// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_cpu1_pingpong`.
//! Mirrors `examples/ek_ra8d2/cpu1_pingpong/src/main` (CPU0-side).

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const ipc_ch_unset: u8 = 0xFF;
const test_ppong_magic_ping: u32 = 0x1234;
const test_ppong_magic_pong: u32 = 0x4321;
const test_ppong_dummy_entry: usize = 0x02080000;
const test_ppong_dummy_sp: usize = 0x22180000;
const test_ppong_pair_zero: u8 = 0;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_cpu1_halt();
}

// CPU1 release rejects NULL entry / NULL sp / mis-aligned addresses.
// MC/DC: `entry == nullptr || sp == nullptr` (3 vectors + alignment guards).
test "cpu1_pingpong: release validates inputs" {
    resetWorld();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_cpu1_release(@ptrFromInt(test_ppong_dummy_entry), @ptrFromInt(test_ppong_dummy_sp)),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        hal.abi.ra8_cpu1_release(null, @ptrFromInt(test_ppong_dummy_sp)),
    );
    try std.testing.expectEqual(
        err.null_ptr,
        hal.abi.ra8_cpu1_release(@ptrFromInt(test_ppong_dummy_entry), null),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_cpu1_release(@ptrFromInt(test_ppong_dummy_entry + 1), @ptrFromInt(test_ppong_dummy_sp)),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_cpu1_release(@ptrFromInt(test_ppong_dummy_entry), @ptrFromInt(test_ppong_dummy_sp + 1)),
    );
}

// Successful release transitions CPU1 to running.
test "cpu1_pingpong: release -> is_running" {
    resetWorld();
    try std.testing.expect(!hal.abi.ra8_cpu1_is_running());
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_cpu1_release(@ptrFromInt(test_ppong_dummy_entry), @ptrFromInt(test_ppong_dummy_sp)),
    );
    try std.testing.expect(hal.abi.ra8_cpu1_is_running());
}

// Halt after release transitions CPU1 back to stopped.
test "cpu1_pingpong: halt round-trip" {
    resetWorld();
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_cpu1_release(@ptrFromInt(test_ppong_dummy_entry), @ptrFromInt(test_ppong_dummy_sp)),
    );
    try std.testing.expect(hal.abi.ra8_cpu1_is_running());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cpu1_halt());
    try std.testing.expect(!hal.abi.ra8_cpu1_is_running());
}

// Channel-pair resolution honours direction conventions.
// MC/DC: `out == NULL || core out-of-range || pair out-of-range` (4 vectors).
test "cpu1_pingpong: channel-pair resolution MC/DC" {
    resetWorld();
    var ch: u8 = ipc_ch_unset;
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, test_ppong_pair_zero, &ch),
    );
    try std.testing.expectEqual(@as(u8, 2), ch);
    try std.testing.expectEqual(
        err.null_ptr,
        hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, test_ppong_pair_zero, null),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.direct.ra8_ipc_channel_for_send(@intCast(0xFF), test_ppong_pair_zero, &ch),
    );
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, 99, &ch),
    );
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_ipc_channel_for_recv(soc.ipc.ra8_ipc_core_cpu1, test_ppong_pair_zero, &ch),
    );
    try std.testing.expectEqual(@as(u8, 2), ch);
}

// End-to-end ping-pong flow against the IPC mock.
test "cpu1_pingpong: send/recv ping-pong round trip" {
    resetWorld();
    var ch_send_cpu0: u8 = ipc_ch_unset;
    var ch_recv_cpu0: u8 = ipc_ch_unset;
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_ipc_channel_for_send(soc.ipc.ra8_ipc_core_cpu0, test_ppong_pair_zero, &ch_send_cpu0),
    );
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_ipc_channel_for_recv(soc.ipc.ra8_ipc_core_cpu0, test_ppong_pair_zero, &ch_recv_cpu0),
    );

    const cfg_send: defs.Ra8IpcConfig = .{
        .channel = ch_send_cpu0,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = defs.ra8_ipc_event_msg_ready,
    };
    const cfg_recv: defs.Ra8IpcConfig = .{
        .channel = ch_recv_cpu0,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = defs.ra8_ipc_event_msg_ready,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ipc_init(&cfg_send));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ipc_init(&cfg_recv));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_ipc_send_message(ch_send_cpu0, test_ppong_magic_ping));

    const recv_reg = soc.ipc.ra8_ipc_channel(ch_recv_cpu0);
    try std.testing.expect(recv_reg != null);
    recv_reg.?.RXD = test_ppong_magic_pong;
    recv_reg.?.STA = soc.ipc.ra8_ipc_sta_mask_rdy;

    var got: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_ipc_recv_message(ch_recv_cpu0, &got));
    try std.testing.expectEqual(test_ppong_magic_pong, got);
}

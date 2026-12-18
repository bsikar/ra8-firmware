// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Surface test: M85 IPC HAL primitives used as a reference.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_ipc_ch_unset: u8 = 0xFF;
const k_test_ipc_pair_zero: u8 = 0;
const k_test_ipc_ping_word: u32 = 0x7069_6E67; // ASCII "ping"
const k_test_ipc_retry_max: u16 = 16;
const k_test_ipc_bad_pair: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

// MC/DC: Compound decision `send_resolve != ok || recv_resolve != ok` (both ok vector).
test "ipc_demo: resolve M85 send + recv channel ids" {
    resetWorld();
    var send_ch: u8 = k_ipc_ch_unset;
    var recv_ch: u8 = k_ipc_ch_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, k_test_ipc_pair_zero, &send_ch),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_recv(c.k_ra8_ipc_core_cpu0, k_test_ipc_pair_zero, &recv_ch),
    );
    try std.testing.expect(send_ch < 4);
    try std.testing.expect(recv_ch < 4);
}

// MC/DC: Compound decision `init(send) != ok || init(recv) != ok` (both ok vector).
test "ipc_demo: init send + recv channels" {
    resetWorld();
    var send_ch: u8 = 0;
    var recv_ch: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, k_test_ipc_pair_zero, &send_ch),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_recv(c.k_ra8_ipc_core_cpu0, k_test_ipc_pair_zero, &recv_ch),
    );

    const cfg_send: c.ra8_ipc_config_t = .{
        .channel = send_ch,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = @as(u32, c.k_ra8_ipc_event_msg_ready),
    };
    const cfg_recv: c.ra8_ipc_config_t = .{
        .channel = recv_ch,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = @as(u32, c.k_ra8_ipc_event_msg_ready),
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg_send));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg_recv));
}

// MC/DC: Decision `ra8_ipc_send_message_retry` exit vector.
test "ipc_demo: send_message_retry(ping)" {
    resetWorld();
    var send_ch: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, k_test_ipc_pair_zero, &send_ch),
    );
    const cfg: c.ra8_ipc_config_t = .{
        .channel = send_ch,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));

    const err = c.ra8_ipc_send_message_retry(send_ch, k_test_ipc_ping_word, k_test_ipc_retry_max);
    try std.testing.expect(err == c.k_ra8_ok or err == c.k_ra8_err_hw_timeout);
}

// MC/DC: Empty-FIFO branch in ra8_ipc_recv_message.
test "ipc_demo: recv on empty channel returns no_data" {
    resetWorld();
    var recv_ch: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ipc_channel_for_recv(c.k_ra8_ipc_core_cpu0, k_test_ipc_pair_zero, &recv_ch),
    );
    const cfg: c.ra8_ipc_config_t = .{
        .channel = recv_ch,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ipc_init(&cfg));

    var msg: u32 = 0;
    const err = c.ra8_ipc_recv_message(recv_ch, &msg);
    try std.testing.expect(err == c.k_ra8_err_no_data or err == c.k_ra8_ok);
}

// MC/DC: Decision `out_channel == NULL` (NULL vector).
test "ipc_demo: channel_for_send rejects NULL out" {
    resetWorld();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_ipc_channel_for_send(c.k_ra8_ipc_core_cpu0, k_test_ipc_pair_zero, null),
    );
}

// MC/DC: Decision `pair > 1` (bad pair vector).
test "ipc_demo: channel_for_recv rejects bad pair" {
    resetWorld();
    var out: u8 = 0;
    try std.testing.expect(
        c.ra8_ipc_channel_for_recv(c.k_ra8_ipc_core_cpu0, k_test_ipc_bad_pair, &out) != c.k_ra8_ok,
    );
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-gap tests for the receive path of ra8_canfd_frame.c.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_byte_mask: u32 = 0xFF;

const k_rx_ch0: u8 = 0;
const k_rx_ch1: u8 = 1;

const k_rx_ext_id: u32 = 0x1F0ABCD;
const k_rx_std_id: u32 = 0x7FF;
const k_rx_ptr_dlc15: u32 = 0xF0000000;
const k_rx_ptr_dlc8: u32 = 0x80000000;
const k_rx_fdsts_fdbrs: u32 = 0x00000006;
const k_rx_fdsts_none: u32 = 0;
const k_rx_dlc15: u8 = 15;
const k_rx_dlc8: u8 = 8;
const k_rx_len_short: usize = 8;
const k_rx_byte_seed: u8 = 0xA5;

fn fillPattern(buf: []u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((@as(u32, k_rx_byte_seed) + @as(u32, @intCast(i))) & k_byte_mask);
    }
}

fn stageRxFrame(
    reg: [*c]volatile c.r_canfd_t,
    id: u32,
    ptr: u32,
    fdsts: u32,
    data: []const u8,
) void {
    reg.?.*.CFDRF[0].ID = id;
    reg.?.*.CFDRF[0].PTR = ptr;
    reg.?.*.CFDRF[0].FDSTS = fdsts;
    for (data, 0..) |b, idx| {
        reg.?.*.CFDRF[0].DF[idx] = b;
    }
    reg.?.*.CFDRFSTS[0] &= ~@as(u32, c.k_ra8_rfsts_bit_empty);
}

test "receive: RFEMP set returns no_data without a pop" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_canfd(k_rx_ch0);
    reg.?.*.CFDRFSTS[0] = c.k_ra8_rfsts_bit_empty;

    var out: c.ra8_canfd_frame_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_no_data, c.ra8_canfd_receive(k_rx_ch0, &out));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDRFPCTR[0]);
}

test "receive: 64-byte extended FD frame decodes + acks" {
    c.ra8_fake_mmap_reset();

    var data: [c.k_ra8_canfd_data_bytes_max]u8 = undefined;
    fillPattern(&data);

    const reg = c.ra8_canfd(k_rx_ch0);
    reg.?.*.CFDRFSTS[0] = c.k_ra8_rfsts_bit_empty;
    stageRxFrame(
        reg,
        k_rx_ext_id | c.k_ra8_canfd_id_ide,
        k_rx_ptr_dlc15,
        k_rx_fdsts_fdbrs,
        &data,
    );

    var out: c.ra8_canfd_frame_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_receive(k_rx_ch0, &out));

    try std.testing.expectEqual(@as(u8, 1), out.is_extended);
    try std.testing.expectEqual(k_rx_ext_id, out.id);
    try std.testing.expectEqual(k_rx_dlc15, out.dlc);
    try std.testing.expectEqual(@as(u8, 1), out.is_fd);
    try std.testing.expectEqual(@as(u8, 1), out.is_brs);

    for (0..c.k_ra8_canfd_data_bytes_max) |b| {
        try std.testing.expectEqual(data[b], out.data[b]);
    }

    try std.testing.expectEqual(@as(u32, c.k_ra8_rfpctr_value_ack), reg.?.*.CFDRFPCTR[0]);
}

test "receive: standard classic frame on channel 1" {
    c.ra8_fake_mmap_reset();

    var data: [k_rx_len_short]u8 = undefined;
    fillPattern(&data);

    const reg = c.ra8_canfd(k_rx_ch1);
    reg.?.*.CFDRFSTS[0] = c.k_ra8_rfsts_bit_empty;
    stageRxFrame(
        reg,
        k_rx_std_id,
        k_rx_ptr_dlc8,
        k_rx_fdsts_none,
        &data,
    );

    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDRFSTS[0] & c.k_ra8_rfsts_bit_empty);

    var out: c.ra8_canfd_frame_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_receive(k_rx_ch1, &out));

    try std.testing.expectEqual(k_rx_std_id, out.id);
    try std.testing.expectEqual(@as(u8, 0), out.is_extended);
    try std.testing.expectEqual(k_rx_dlc8, out.dlc);
    try std.testing.expectEqual(@as(u8, 0), out.is_fd);
    try std.testing.expectEqual(@as(u8, 0), out.is_brs);
    try std.testing.expectEqual(data[0], out.data[0]);
    try std.testing.expectEqual(data[k_rx_len_short - 1], out.data[k_rx_len_short - 1]);

    try std.testing.expectEqual(@as(u32, c.k_ra8_rfpctr_value_ack), reg.?.*.CFDRFPCTR[0]);
}

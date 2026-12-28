//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-gap tests for the receive path of ra8_canfd_frame.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const byte_mask: u32 = 0xFF;

const rx_ch0: u8 = 0;
const rx_ch1: u8 = 1;

const rx_ext_id: u32 = 0x1F0ABCD;
const rx_std_id: u32 = 0x7FF;
const rx_ptr_dlc15: u32 = 0xF0000000;
const rx_ptr_dlc8: u32 = 0x80000000;
const rx_fdsts_fdbrs: u32 = 0x00000006;
const rx_fdsts_none: u32 = 0;
const rx_dlc15: u8 = 15;
const rx_dlc8: u8 = 8;
const rx_len_short: usize = 8;
const rx_byte_seed: u8 = 0xA5;

fn fillPattern(buf: []u8) void {
    for (buf, 0..) |*b, i| {
        b.* = @truncate((@as(u32, rx_byte_seed) + @as(u32, @intCast(i))) & byte_mask);
    }
}

fn stageRxFrame(
    reg: ?*volatile soc.canfd.RCanfd,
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
    reg.?.*.CFDRFSTS[0] &= ~@as(u32, soc.canfd.ra8_rfsts_bit_empty);
}

test "receive: RFEMP set returns no_data without a pop" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.canfd.ra8_canfd(rx_ch0);
    reg.?.*.CFDRFSTS[0] = soc.canfd.ra8_rfsts_bit_empty;

    var out: ht.Ra8CanfdFrame = .{};
    try std.testing.expectEqual(fw_core.err.no_data, hal.direct.ra8_canfd_receive(rx_ch0, &out));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDRFPCTR[0]);
}

test "receive: 64-byte extended FD frame decodes + acks" {
    mocks.ra8_fake_mmap_reset();

    var data: [soc.canfd.ra8_canfd_data_bytes_max]u8 = undefined;
    fillPattern(&data);

    const reg = soc.canfd.ra8_canfd(rx_ch0);
    reg.?.*.CFDRFSTS[0] = soc.canfd.ra8_rfsts_bit_empty;
    stageRxFrame(
        reg,
        rx_ext_id | soc.canfd.ra8_canfd_id_ide,
        rx_ptr_dlc15,
        rx_fdsts_fdbrs,
        &data,
    );

    var out: ht.Ra8CanfdFrame = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_receive(rx_ch0, &out));

    try std.testing.expectEqual(@as(u8, 1), out.is_extended);
    try std.testing.expectEqual(rx_ext_id, out.id);
    try std.testing.expectEqual(rx_dlc15, out.dlc);
    try std.testing.expectEqual(@as(u8, 1), out.is_fd);
    try std.testing.expectEqual(@as(u8, 1), out.is_brs);

    for (0..soc.canfd.ra8_canfd_data_bytes_max) |b| {
        try std.testing.expectEqual(data[b], out.data[b]);
    }

    try std.testing.expectEqual(@as(u32, soc.canfd.ra8_rfpctr_value_ack), reg.?.*.CFDRFPCTR[0]);
}

test "receive: standard classic frame on channel 1" {
    mocks.ra8_fake_mmap_reset();

    var data: [rx_len_short]u8 = undefined;
    fillPattern(&data);

    const reg = soc.canfd.ra8_canfd(rx_ch1);
    reg.?.*.CFDRFSTS[0] = soc.canfd.ra8_rfsts_bit_empty;
    stageRxFrame(
        reg,
        rx_std_id,
        rx_ptr_dlc8,
        rx_fdsts_none,
        &data,
    );

    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDRFSTS[0] & soc.canfd.ra8_rfsts_bit_empty);

    var out: ht.Ra8CanfdFrame = .{};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_receive(rx_ch1, &out));

    try std.testing.expectEqual(rx_std_id, out.id);
    try std.testing.expectEqual(@as(u8, 0), out.is_extended);
    try std.testing.expectEqual(rx_dlc8, out.dlc);
    try std.testing.expectEqual(@as(u8, 0), out.is_fd);
    try std.testing.expectEqual(@as(u8, 0), out.is_brs);
    try std.testing.expectEqual(data[0], out.data[0]);
    try std.testing.expectEqual(data[rx_len_short - 1], out.data[rx_len_short - 1]);

    try std.testing.expectEqual(@as(u32, soc.canfd.ra8_rfpctr_value_ack), reg.?.*.CFDRFPCTR[0]);
}

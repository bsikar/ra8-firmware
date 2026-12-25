//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for the bus_ops, blockdev, and stream seam stubs in libs/if_stub.

const std = @import("std");
const fw_if = @import("fw_if");
const i2c_stub = @import("i2c_bus_ops_stub");
const spi_stub = @import("spi_bus_ops_stub");
const bd_stub = @import("blockdev_stub");
const st_stub = @import("stream_stub");

test "i2c_bus_ops stub binds and enforces address/null guards" {
    var ops: fw_if.i2c_bus_ops.BusOps = .{};
    try std.testing.expectEqual(@as(u16, 0x103), i2c_stub.fw_i2c_bus_ops_stub_bind(null));
    try std.testing.expectEqual(@as(u16, 0), i2c_stub.fw_i2c_bus_ops_stub_bind(&ops));

    const payload = [_]u8{ 0xAA, 0xBB };
    var rx: [2]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), ops.write.?(ops.ctx, 0x3C, &payload, payload.len, true));
    try std.testing.expectEqual(@as(u16, 0), ops.read.?(ops.ctx, 0x3C, &rx, rx.len));
    try std.testing.expectEqual(@as(u8, 0xA5), rx[0]);
    try std.testing.expectEqual(@as(u16, 0), ops.transfer.?(ops.ctx, 0x3C, &payload, payload.len, &rx, rx.len));
    try std.testing.expectEqual(@as(u8, 0x5A), rx[0]);
    try std.testing.expectEqual(@as(u16, 0x103), ops.write.?(ops.ctx, 0x80, &payload, payload.len, true));
}

test "spi_bus_ops stub binds and echoes inverted byte" {
    var ops: fw_if.spi_bus_ops.BusOps = .{};
    try std.testing.expectEqual(@as(u16, 0x103), spi_stub.fw_spi_bus_ops_stub_bind(null));
    try std.testing.expectEqual(@as(u16, 0), spi_stub.fw_spi_bus_ops_stub_bind(&ops));

    var rx: u8 = 0;
    try std.testing.expectEqual(@as(u16, 0), ops.xfer8.?(ops.ctx, 0x55, &rx));
    try std.testing.expectEqual(@as(u8, 0xAA), rx);
    try std.testing.expectEqual(@as(u16, 0), ops.xfer8.?(ops.ctx, 0x12, null));
}

test "blockdev stub binds and serves caps and erased reads" {
    var dev: fw_if.blockdev.Device = .{};
    try std.testing.expectEqual(@as(u16, 0x103), bd_stub.fw_blockdev_stub_bind(null));
    try std.testing.expectEqual(@as(u16, 0), bd_stub.fw_blockdev_stub_bind(&dev));

    var caps: fw_if.blockdev.Caps = .{};
    try std.testing.expectEqual(@as(u16, 0), fw_if.blockdev.getCaps(&dev, &caps));
    try std.testing.expectEqual(@as(u32, 8), caps.block_count);
    try std.testing.expectEqual(fw_if.blockdev.block_bytes, caps.logical_block_bytes);

    var buf: [fw_if.blockdev.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0), fw_if.blockdev.read(&dev, 0, 1, &buf));
    try std.testing.expectEqual(@as(u8, fw_if.blockdev.erase_value_ones), buf[0]);
    try std.testing.expectEqual(@as(u16, 0), fw_if.blockdev.write(&dev, 0, 1, &buf));
    try std.testing.expectEqual(@as(u16, 0), fw_if.blockdev.erase(&dev, 0, 1));
    try std.testing.expectEqual(@as(u16, 0), fw_if.blockdev.sync(&dev));
}

test "stream stub binds and accepts writes and flushes" {
    var s: fw_if.stream.Stream = .{};
    try std.testing.expectEqual(@as(u16, 0x103), st_stub.fw_stream_stub_bind(null));
    try std.testing.expectEqual(@as(u16, 0), st_stub.fw_stream_stub_bind(&s));

    const msg = "hello";
    var written: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0), fw_if.stream.dispatchWrite(&s, msg, msg.len, &written));
    try std.testing.expectEqual(@as(u32, msg.len), written);
    try std.testing.expectEqual(@as(u16, 0), fw_if.stream.dispatchFlush(&s));
}

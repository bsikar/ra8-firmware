// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");

const t_log_cap: u32 = 128;

fn discardLogByte(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "attach rejects invalid" {
    fw_core.log.setByteSink(discardLogByte, null);
    defer fw_core.log.setByteSink(null, null);

    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.log.ra8_io_log_attach(null));

    var unbound: ra8_io.stream.Stream = .{}; // iface == null: never bound to a sink.
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.not_initialized),
        ra8_io.log.ra8_io_log_attach(&unbound),
    );
}

test "attach emit detach" {
    fw_core.log.setByteSink(discardLogByte, null);
    defer fw_core.log.setByteSink(null, null);

    var buf: [t_log_cap]u8 = @splat(0);
    var st: ra8_io.stream_ram.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_ram.ra8_io_stream_ram_init(&s, &st, &buf, t_log_cap - 1),
    );

    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.log.ra8_io_log_attach(&s));
    fw_core.log.init();
    fw_core.log.emitError("IOL", "line");
    ra8_io.log.ra8_io_log_detach();

    var used: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_used(&st, &used));
    try std.testing.expect(used > 0);
    const slice = buf[0..used];
    try std.testing.expect(std.mem.indexOf(u8, slice, "IOL") != null);
    try std.testing.expect(std.mem.indexOf(u8, slice, "line") != null);
}

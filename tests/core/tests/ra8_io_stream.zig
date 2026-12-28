// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");

const byte_mask: u32 = 0xFF;
const t_ram_cap: u32 = 64;
const t_bd_blocks: u32 = 4;
const t_stream_bytes: u32 = 600;
const t_log_cap: u32 = 256;
const t_first_chunk: usize = 512;
const t_tail_chunk: usize = 88;
const t_puts_bound: usize = 65535;

const StreamProbeMode = enum(u8) {
    exact = 0,
    short_success,
    over_success,
    error_partial,
};

const StreamProbe = struct {
    mode: StreamProbeMode = .exact,
    calls: u32 = 0,
};

var overlong: [t_puts_bound]u8 = @splat(0);

fn probeWrite(
    context: ?*anyopaque,
    bytes: ?[*]const u8,
    length: u32,
    written: ?*u32,
) callconv(.c) fw_core.err.Err {
    const probe: *StreamProbe = @ptrCast(@alignCast(context.?));
    _ = bytes;
    probe.calls += 1;
    switch (probe.mode) {
        .short_success => {
            written.?.* = length - 1;
            return fw_core.err.ok;
        },
        .over_success => {
            written.?.* = length + 1;
            return fw_core.err.ok;
        },
        .error_partial => {
            written.?.* = 1;
            return fw_core.err.fail;
        },
        .exact => {
            written.?.* = length;
            return fw_core.err.ok;
        },
    }
}

const probe_iface: ra8_io.stream.Iface = .{
    .write = probeWrite,
    .flush = null,
};

const missing_write_iface: ra8_io.stream.Iface = .{
    .write = null,
    .flush = null,
};

fn logSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "ram sink" {
    var buf: [t_ram_cap]u8 = @splat(0);
    var st: ra8_io.stream_ram.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_init(&s, &st, &buf, t_ram_cap));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_puts(&s, "n="));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_put_u32(&s, 42));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_putc(&s, '\n'));
    var used: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_used(&st, &used));
    try std.testing.expectEqual(@as(u32, 5), used);
    try std.testing.expectEqualSlices(u8, "n=42\n", buf[0..5]);
}

test "ram sink full" {
    var buf: [2]u8 = @splat(0);
    var st: ra8_io.stream_ram.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_init(&s, &st, &buf, 2));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.no_mem), ra8_io.stream.ra8_io_stream_puts(&s, "abc"));
    var used: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_used(&st, &used));
    try std.testing.expectEqual(@as(u32, 2), used);
}

test "formatting" {
    var buf: [t_ram_cap]u8 = @splat(0);
    var st: ra8_io.stream_ram.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_init(&s, &st, &buf, t_ram_cap));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_put_u32(&s, 0));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_put_u32(&s, 4294967295));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_put_hex(&s, 0xDEADBEEF, 8));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_put_hex(&s, 0xAB, 4));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream.ra8_io_stream_put_u64(&s, std.math.maxInt(u64)),
    );
    var used: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_used(&st, &used));
    const expected = "0 4294967295 deadbeef 00ab 18446744073709551615";
    try std.testing.expectEqual(@as(u32, expected.len), used);
    try std.testing.expectEqualSlices(u8, expected, buf[0..expected.len]);
    // min_digits range
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.invalid_arg), ra8_io.stream.ra8_io_stream_put_hex(&s, 1, 0));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.invalid_arg), ra8_io.stream.ra8_io_stream_put_hex(&s, 1, 9));
}

test "blockdev sink" {
    var disk: [t_bd_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    var bstate: ra8_io.blockdev_ram.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, t_bd_blocks, false),
    );

    var sstate: ra8_io.stream_blockdev.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_blockdev.ra8_io_stream_blockdev_init(&s, &sstate, &bd, 0),
    );

    var payload: [t_stream_bytes]u8 = undefined;
    for (0..t_stream_bytes) |i| {
        payload[i] = @intCast(((i * 3) + 1) & byte_mask);
    }
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream.ra8_io_stream_write(&s, &payload, t_stream_bytes, null),
    );
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_flush(&s));

    var blk0: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &blk0));
    try std.testing.expectEqualSlices(u8, payload[0..t_first_chunk], blk0[0..t_first_chunk]);

    var blk1: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.blockdev.ra8_io_blockdev_read(&bd, 1, 1, &blk1));
    try std.testing.expectEqualSlices(
        u8,
        payload[t_first_chunk .. t_first_chunk + t_tail_chunk],
        blk1[0..t_tail_chunk],
    );
    // tail of the second sector is zero-padded
    for (t_tail_chunk..ra8_io.blockdev_sdhi.block_bytes) |i| {
        try std.testing.expectEqual(@as(u8, 0), blk1[i]);
    }
}

test "one call, two targets" {
    var rbuf: [t_ram_cap]u8 = @splat(0);
    var rst: ra8_io.stream_ram.State = undefined;
    var a: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_init(&a, &rst, &rbuf, t_ram_cap));

    var disk: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    var bstate: ra8_io.blockdev_ram.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, 1, false));
    var sstate: ra8_io.stream_blockdev.State = undefined;
    var b: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_blockdev.ra8_io_stream_blockdev_init(&b, &sstate, &bd, 0));

    const msg = "hello";
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_puts(&a, msg));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_puts(&b, msg));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_flush(&b));
    try std.testing.expectEqualSlices(u8, msg, rbuf[0..5]);

    var blk: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.blockdev.ra8_io_blockdev_read(&bd, 0, 1, &blk));
    try std.testing.expectEqualSlices(u8, msg, blk[0..5]);
}

test "uart/usbcdc bind" {
    var s: ra8_io.stream.Stream = .{};
    var ust: ra8_io.stream_uart.State = undefined;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.stream_uart.ra8_io_stream_uart_init(null, &ust, 8));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_uart.ra8_io_stream_uart_init(&s, &ust, 8));

    var s2: ra8_io.stream.Stream = .{};
    var cst: ra8_io.stream_usbcdc.State = undefined;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.stream_usbcdc.ra8_io_stream_usbcdc_init(null, &cst, 0x81));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_usbcdc.ra8_io_stream_usbcdc_init(&s2, &cst, 0x81));
}

test "stream validation" {
    fw_core.log.setByteSink(logSink, null);
    defer fw_core.log.setByteSink(null, null);

    var unbound: ra8_io.stream.Stream = .{}; // iface == null
    const b: u8 = 'x';
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.not_initialized), ra8_io.stream.ra8_io_stream_write(&unbound, @ptrCast(&b), 1, null));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.not_initialized), ra8_io.stream.ra8_io_stream_flush(&unbound));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.not_initialized), ra8_io.stream.ra8_io_stream_putc(&unbound, 'y'));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.stream.ra8_io_stream_write(null, @ptrCast(&b), 1, null));

    var buf: [t_ram_cap]u8 = @splat(0);
    var st: ra8_io.stream_ram.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_init(&s, &st, &buf, t_ram_cap));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.stream.ra8_io_stream_write(&s, null, 1, null));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.stream.ra8_io_stream_puts(&s, null));
}

test "backend contract" {
    fw_core.log.setByteSink(logSink, null);
    defer fw_core.log.setByteSink(null, null);

    var probe: StreamProbe = .{};
    var stream: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.stream.ra8_io_stream_bind(null, &probe_iface, &probe));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.stream.ra8_io_stream_bind(&stream, null, &probe));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.stream.ra8_io_stream_bind(&stream, &probe_iface, null));
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.invalid_arg),
        ra8_io.stream.ra8_io_stream_bind(&stream, &missing_write_iface, &probe),
    );
    try std.testing.expect(stream.iface == null);
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_bind(&stream, &probe_iface, &probe));

    const bytes = [_]u8{ 1, 2 };
    var written: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_write(&stream, &bytes, bytes.len, &written));
    try std.testing.expectEqual(@as(u32, bytes.len), written);

    probe.mode = .short_success;
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.protocol_error),
        ra8_io.stream.ra8_io_stream_write(&stream, &bytes, bytes.len, &written),
    );
    try std.testing.expectEqual(@as(u32, 1), written);

    probe.mode = .over_success;
    written = 77;
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.protocol_error),
        ra8_io.stream.ra8_io_stream_write(&stream, &bytes, bytes.len, &written),
    );
    try std.testing.expectEqual(@as(u32, 77), written);

    probe.mode = .error_partial;
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.fail),
        ra8_io.stream.ra8_io_stream_write(&stream, &bytes, bytes.len, &written),
    );
    try std.testing.expectEqual(@as(u32, 1), written);
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_flush(&stream));
}

test "puts bound" {
    fw_core.log.setByteSink(logSink, null);
    defer fw_core.log.setByteSink(null, null);

    @memset(&overlong, 'x');
    var probe: StreamProbe = .{};
    var stream: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_bind(&stream, &probe_iface, &probe));
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.invalid_size),
        ra8_io.stream.ra8_io_stream_puts(&stream, @ptrCast(&overlong)),
    );
    try std.testing.expectEqual(@as(u32, 0), probe.calls);
}

test "ra8_log redirect" {
    fw_core.log.setByteSink(logSink, null);
    defer fw_core.log.setByteSink(null, null);

    var buffer: [t_log_cap]u8 = @splat(0);
    var st: ra8_io.stream_ram.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_ram.ra8_io_stream_ram_init(&s, &st, &buffer, t_log_cap - 1),
    );
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), ra8_io.log.ra8_io_log_attach(null));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.log.ra8_io_log_attach(&s));
    fw_core.log.init();
    fw_core.log.emitError("TST", "boom");
    ra8_io.log.ra8_io_log_detach();
    var used: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream_ram.ra8_io_stream_ram_used(&st, &used));
    try std.testing.expect(used > 0);
    const slice = buffer[0..used];
    try std.testing.expect(std.mem.indexOf(u8, slice, "TST") != null);
    try std.testing.expect(std.mem.indexOf(u8, slice, "boom") != null);
}

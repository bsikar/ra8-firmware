// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_io_stream.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

const k_byte_mask: u32 = 0xFF;
const k_t_ram_cap: u32 = 64;
const k_t_bd_blocks: u32 = 4;
const k_t_stream_bytes: u32 = 600;
const k_t_log_cap: u32 = 256;
const k_t_first_chunk: usize = 512;
const k_t_tail_chunk: usize = 88;
const k_t_puts_bound: usize = 65535;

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

var s_overlong: [k_t_puts_bound]u8 = @splat(0);

fn internalProbeWrite(
    context: ?*anyopaque,
    bytes: [*c]const u8,
    length: u32,
    written: [*c]u32,
) callconv(.c) c.ra8_err_t {
    const probe: *StreamProbe = @ptrCast(@alignCast(context.?));
    _ = bytes;
    probe.calls += 1;
    switch (probe.mode) {
        .short_success => {
            written.* = length - 1;
            return c.k_ra8_ok;
        },
        .over_success => {
            written.* = length + 1;
            return c.k_ra8_ok;
        },
        .error_partial => {
            written.* = 1;
            return c.k_ra8_fail;
        },
        .exact => {
            written.* = length;
            return c.k_ra8_ok;
        },
    }
}

const s_probe_iface: c.ra8_io_stream_iface_t = .{
    .write = internalProbeWrite,
    .flush = null,
};

const s_missing_write_iface: c.ra8_io_stream_iface_t = .{
    .write = null,
    .flush = null,
};

fn internalLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "ram sink" {
    var buf: [k_t_ram_cap]u8 = @splat(0);
    var st: c.ra8_io_stream_ram_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_init(&s, &st, &buf, k_t_ram_cap));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_puts(&s, "n="));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_put_u32(&s, 42));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_putc(&s, '\n'));
    var used: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_used(&st, &used));
    try std.testing.expectEqual(@as(u32, 5), used);
    try std.testing.expectEqualSlices(u8, "n=42\n", buf[0..5]);
}

test "ram sink full" {
    var buf: [2]u8 = @splat(0);
    var st: c.ra8_io_stream_ram_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_init(&s, &st, &buf, 2));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_io_stream_puts(&s, "abc"));
    var used: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_used(&st, &used));
    try std.testing.expectEqual(@as(u32, 2), used);
}

test "formatting" {
    var buf: [k_t_ram_cap]u8 = @splat(0);
    var st: c.ra8_io_stream_ram_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_init(&s, &st, &buf, k_t_ram_cap));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_put_u32(&s, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_put_u32(&s, 4294967295));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_put_hex(&s, 0xDEADBEEF, 8));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_put_hex(&s, 0xAB, 4));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_put_u64(&s, std.math.maxInt(u64)),
    );
    var used: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_used(&st, &used));
    const expected = "0 4294967295 deadbeef 00ab 18446744073709551615";
    try std.testing.expectEqual(@as(u32, expected.len), used);
    try std.testing.expectEqualSlices(u8, expected, buf[0..expected.len]);
    // min_digits range
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_io_stream_put_hex(&s, 1, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_io_stream_put_hex(&s, 1, 9));
}

test "blockdev sink" {
    var disk: [k_t_bd_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    var bstate: c.ra8_io_blockdev_ram_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, k_t_bd_blocks, false),
    );

    var sstate: c.ra8_io_stream_blockdev_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_blockdev_init(&s, &sstate, &bd, 0),
    );

    var payload: [k_t_stream_bytes]u8 = undefined;
    for (0..k_t_stream_bytes) |i| {
        payload[i] = @intCast(((i * 3) + 1) & k_byte_mask);
    }
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_write(&s, &payload, k_t_stream_bytes, null),
    );
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_flush(&s));

    var blk0: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_blockdev_read(&bd, 0, 1, &blk0));
    try std.testing.expectEqualSlices(u8, payload[0..k_t_first_chunk], blk0[0..k_t_first_chunk]);

    var blk1: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_blockdev_read(&bd, 1, 1, &blk1));
    try std.testing.expectEqualSlices(
        u8,
        payload[k_t_first_chunk .. k_t_first_chunk + k_t_tail_chunk],
        blk1[0..k_t_tail_chunk],
    );
    // tail of the second sector is zero-padded
    for (k_t_tail_chunk..c.k_ra8_io_block_size_bytes) |i| {
        try std.testing.expectEqual(@as(u8, 0), blk1[i]);
    }
}

test "one call, two targets" {
    var rbuf: [k_t_ram_cap]u8 = @splat(0);
    var rst: c.ra8_io_stream_ram_state_t = .{};
    var a: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_init(&a, &rst, &rbuf, k_t_ram_cap));

    var disk: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    var bstate: c.ra8_io_blockdev_ram_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, 1, false));
    var sstate: c.ra8_io_stream_blockdev_state_t = .{};
    var b: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_blockdev_init(&b, &sstate, &bd, 0));

    const msg = "hello";
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_puts(&a, msg));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_puts(&b, msg));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_flush(&b));
    try std.testing.expectEqualSlices(u8, msg, rbuf[0..5]);

    var blk: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_blockdev_read(&bd, 0, 1, &blk));
    try std.testing.expectEqualSlices(u8, msg, blk[0..5]);
}

test "uart/usbcdc bind" {
    var s: c.ra8_io_stream_t = .{};
    var ust: c.ra8_io_stream_uart_state_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_stream_uart_init(null, &ust, 8));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_uart_init(&s, &ust, 8));

    var s2: c.ra8_io_stream_t = .{};
    var cst: c.ra8_io_stream_usbcdc_state_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_stream_usbcdc_init(null, &cst, 0x81));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_usbcdc_init(&s2, &cst, 0x81));
}

test "stream validation" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var unbound: c.ra8_io_stream_t = .{}; // iface == null
    const b: u8 = 'x';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.ra8_io_stream_write(&unbound, &b, 1, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.ra8_io_stream_flush(&unbound));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.ra8_io_stream_putc(&unbound, 'y'));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_stream_write(null, &b, 1, null));

    var buf: [k_t_ram_cap]u8 = @splat(0);
    var st: c.ra8_io_stream_ram_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_init(&s, &st, &buf, k_t_ram_cap));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_stream_write(&s, null, 1, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_stream_puts(&s, null));
}

test "backend contract" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var probe: StreamProbe = .{};
    var stream: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_stream_bind(null, &s_probe_iface, &probe));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_stream_bind(&stream, null, &probe));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_stream_bind(&stream, &s_probe_iface, null));
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_arg),
        c.ra8_io_stream_bind(&stream, &s_missing_write_iface, &probe),
    );
    try std.testing.expect(stream.iface == null);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_bind(&stream, &s_probe_iface, &probe));

    const bytes = [_]u8{ 1, 2 };
    var written: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_write(&stream, &bytes, bytes.len, &written));
    try std.testing.expectEqual(@as(u32, bytes.len), written);

    probe.mode = .short_success;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_protocol_error),
        c.ra8_io_stream_write(&stream, &bytes, bytes.len, &written),
    );
    try std.testing.expectEqual(@as(u32, 1), written);

    probe.mode = .over_success;
    written = 77;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_protocol_error),
        c.ra8_io_stream_write(&stream, &bytes, bytes.len, &written),
    );
    try std.testing.expectEqual(@as(u32, 77), written);

    probe.mode = .error_partial;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_fail),
        c.ra8_io_stream_write(&stream, &bytes, bytes.len, &written),
    );
    try std.testing.expectEqual(@as(u32, 1), written);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_flush(&stream));
}

test "puts bound" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    @memset(&s_overlong, 'x');
    var probe: StreamProbe = .{};
    var stream: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_bind(&stream, &s_probe_iface, &probe));
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_size),
        c.ra8_io_stream_puts(&stream, @ptrCast(&s_overlong)),
    );
    try std.testing.expectEqual(@as(u32, 0), probe.calls);
}

test "ra8_log redirect" {
    c.ra8_log_set_byte_sink(internalLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var buffer: [k_t_log_cap]u8 = @splat(0);
    var st: c.ra8_io_stream_ram_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_ram_init(&s, &st, &buffer, k_t_log_cap - 1),
    );
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_io_log_attach(null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_log_attach(&s));
    c.ra8_log_init();
    c.ra8_log_error("TST", "boom");
    c.ra8_io_log_detach();
    var used: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_ram_used(&st, &used));
    try std.testing.expect(used > 0);
    const slice = buffer[0..used];
    try std.testing.expect(std.mem.indexOf(u8, slice, "TST") != null);
    try std.testing.expect(std.mem.indexOf(u8, slice, "boom") != null);
}

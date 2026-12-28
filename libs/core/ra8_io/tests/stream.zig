//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_io_stream bind/write/flush and the formatted helpers against a
//! capturing sink (RA8FW-725).

const std = @import("std");
const io = @import("ra8_io");
const st = io.stream;
const Stream = io.log.Stream;
const Iface = io.stream_ram.Iface;

var errors_logged: u32 = 0;
var captured: [64]u8 = undefined;
var captured_len: u32 = 0;
var flushes: u32 = 0;
/// What the sink reports accepting, relative to len: null means all of it.
var accept_override: ?u32 = null;
var sink_status: u16 = st.ok;
var sink_ctx: u8 = 0;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}

fn sinkWrite(ctx: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) callconv(.c) u16 {
    std.debug.assert(ctx == @as(?*anyopaque, &sink_ctx));
    const accepted = accept_override orelse len;
    const kept = @min(accepted, len);
    @memcpy(captured[captured_len..][0..kept], buf.?[0..kept]);
    captured_len += kept;
    out_written.?.* = accepted;
    return sink_status;
}

fn sinkFlush(_: ?*anyopaque) callconv(.c) u16 {
    flushes += 1;
    return sink_status;
}

const full = Iface{ .write = &sinkWrite, .flush = &sinkFlush };
const no_flush = Iface{ .write = &sinkWrite, .flush = null };
const no_write = Iface{ .write = null, .flush = &sinkFlush };

const ra8_io_stream_bind = io.stream.ra8_io_stream_bind;
const ra8_io_stream_write = io.stream.ra8_io_stream_write;
const ra8_io_stream_flush = io.stream.ra8_io_stream_flush;
const ra8_io_stream_putc = io.stream.ra8_io_stream_putc;
const ra8_io_stream_puts = io.stream.ra8_io_stream_puts;
const ra8_io_stream_put_u32 = io.stream.ra8_io_stream_put_u32;
const ra8_io_stream_put_u64 = io.stream.ra8_io_stream_put_u64;
const ra8_io_stream_put_hex = io.stream.ra8_io_stream_put_hex;

fn reset() void {
    errors_logged = 0;
    captured_len = 0;
    flushes = 0;
    accept_override = null;
    sink_status = st.ok;
}

fn bound(iface: *const Iface) !Stream {
    reset();
    var s = Stream{ .iface = null, .ctx = null };
    try std.testing.expectEqual(st.ok, ra8_io_stream_bind(&s, iface, &sink_ctx));
    return s;
}

fn out() []const u8 {
    return captured[0..captured_len];
}

test "bind rejects null arguments and a vtable without write" {
    installTestHooks();
    reset();
    var s = Stream{ .iface = null, .ctx = null };
    try std.testing.expectEqual(st.err_null_ptr, ra8_io_stream_bind(null, &full, &sink_ctx));
    try std.testing.expectEqual(st.err_null_ptr, ra8_io_stream_bind(&s, null, &sink_ctx));
    try std.testing.expectEqual(st.err_null_ptr, ra8_io_stream_bind(&s, &full, null));
    try std.testing.expectEqual(st.err_invalid_arg, ra8_io_stream_bind(&s, &no_write, &sink_ctx));
    try std.testing.expect(s.iface == null);
    try std.testing.expectEqual(@as(u32, 0), errors_logged);
}

test "bind stores the vtable and context" {
    installTestHooks();
    const s = try bound(&full);
    try std.testing.expect(s.iface == @as(?*const io.stream_ram.Iface, &full));
    try std.testing.expect(s.ctx == @as(?*anyopaque, &sink_ctx));
}

test "every entry point rejects a null or unbound handle" {
    installTestHooks();
    reset();
    var s = Stream{ .iface = null, .ctx = null };
    const handles = [_]?*Stream{ null, &s };
    const want = [_]u16{ st.err_null_ptr, st.err_not_initialized };
    for (handles, want) |h, w| {
        try std.testing.expectEqual(w, ra8_io_stream_write(h, "a", 1, null));
        try std.testing.expectEqual(w, ra8_io_stream_flush(h));
        try std.testing.expectEqual(w, ra8_io_stream_putc(h, 'a'));
        try std.testing.expectEqual(w, ra8_io_stream_puts(h, "a"));
        try std.testing.expectEqual(w, ra8_io_stream_put_u32(h, 1));
        try std.testing.expectEqual(w, ra8_io_stream_put_u64(h, 1));
        try std.testing.expectEqual(w, ra8_io_stream_put_hex(h, 1, 1));
    }
    try std.testing.expectEqual(@as(u32, 0), errors_logged);
}

test "write forwards bytes and reports the accepted count" {
    installTestHooks();
    var s = try bound(&full);
    var n: u32 = 99;
    try std.testing.expectEqual(st.ok, ra8_io_stream_write(&s, "abc", 3, &n));
    try std.testing.expectEqual(@as(u32, 3), n);
    try std.testing.expectEqualSlices(u8, "abc", out());
    try std.testing.expectEqual(st.ok, ra8_io_stream_write(&s, "d", 1, null));
}

test "write logs and rejects a null buffer" {
    installTestHooks();
    var s = try bound(&full);
    try std.testing.expectEqual(st.err_null_ptr, ra8_io_stream_write(&s, null, 1, null));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
}

test "a short accept is a protocol error that still publishes the count" {
    installTestHooks();
    var s = try bound(&full);
    accept_override = 2;
    var n: u32 = 0;
    try std.testing.expectEqual(st.err_protocol_error, ra8_io_stream_write(&s, "abc", 3, &n));
    try std.testing.expectEqual(@as(u32, 2), n);
}

test "an over-accept is a protocol error and publishes nothing" {
    installTestHooks();
    var s = try bound(&full);
    accept_override = 4;
    var n: u32 = 7;
    try std.testing.expectEqual(st.err_protocol_error, ra8_io_stream_write(&s, "abc", 3, &n));
    try std.testing.expectEqual(@as(u32, 7), n);
}

test "a sink error passes through with the accepted count" {
    installTestHooks();
    var s = try bound(&full);
    sink_status = 0x10A;
    accept_override = 1;
    var n: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0x10A), ra8_io_stream_write(&s, "abc", 3, &n));
    try std.testing.expectEqual(@as(u32, 1), n);
}

test "flush calls the sink, or succeeds when it has none" {
    installTestHooks();
    var s = try bound(&full);
    try std.testing.expectEqual(st.ok, ra8_io_stream_flush(&s));
    try std.testing.expectEqual(@as(u32, 1), flushes);
    var t = try bound(&no_flush);
    try std.testing.expectEqual(st.ok, ra8_io_stream_flush(&t));
    try std.testing.expectEqual(@as(u32, 0), flushes);
}

test "putc and puts write the bytes" {
    installTestHooks();
    var s = try bound(&full);
    try std.testing.expectEqual(st.ok, ra8_io_stream_putc(&s, 'x'));
    try std.testing.expectEqual(st.ok, ra8_io_stream_puts(&s, "yz"));
    try std.testing.expectEqual(st.ok, ra8_io_stream_puts(&s, ""));
    try std.testing.expectEqualSlices(u8, "xyz", out());
}

test "puts logs a null string and rejects an unterminated one" {
    installTestHooks();
    var s = try bound(&full);
    try std.testing.expectEqual(st.err_null_ptr, ra8_io_stream_puts(&s, null));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
    const long = try std.testing.allocator.alloc(u8, st.puts_max + 1);
    defer std.testing.allocator.free(long);
    @memset(long, 'a');
    long[st.puts_max] = 0;
    try std.testing.expectEqual(st.err_invalid_size, ra8_io_stream_puts(&s, long.ptr));
}

test "put_u32 and put_u64 render decimal" {
    installTestHooks();
    var s = try bound(&full);
    try std.testing.expectEqual(st.ok, ra8_io_stream_put_u32(&s, 0));
    try std.testing.expectEqual(st.ok, ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(st.ok, ra8_io_stream_put_u32(&s, std.math.maxInt(u32)));
    try std.testing.expectEqual(st.ok, ra8_io_stream_putc(&s, ' '));
    try std.testing.expectEqual(st.ok, ra8_io_stream_put_u64(&s, std.math.maxInt(u64)));
    try std.testing.expectEqualSlices(u8, "0 4294967295 18446744073709551615", out());
}

test "put_hex renders lowercase with zero padding" {
    installTestHooks();
    var s = try bound(&full);
    try std.testing.expectEqual(st.ok, ra8_io_stream_put_hex(&s, 0xAB, 1));
    try std.testing.expectEqual(st.ok, ra8_io_stream_put_hex(&s, 0xAB, 4));
    try std.testing.expectEqual(st.ok, ra8_io_stream_put_hex(&s, 0xDEADBEEF, 8));
    try std.testing.expectEqualSlices(u8, "ab00abdeadbeef", out());
}

test "put_hex rejects zero and over-wide min_digits" {
    installTestHooks();
    var s = try bound(&full);
    try std.testing.expectEqual(st.err_invalid_arg, ra8_io_stream_put_hex(&s, 1, 0));
    try std.testing.expectEqual(st.err_invalid_arg, ra8_io_stream_put_hex(&s, 1, 9));
    try std.testing.expectEqual(@as(u32, 0), captured_len);
}

// The log unit in the same archive needs these to link; unused here.
fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
test "stream exports refuse null/unbound handles and handle hex/u64 boundaries without trapping" {
    installTestHooks();
    reset();
    var unbound: Stream = .{};
    var out_written: u32 = 99;
    const sample = "ok";
    try std.testing.expectEqual(st.err_null_ptr, ra8_io_stream_write(null, sample, 2, &out_written));
    try std.testing.expectEqual(st.err_not_initialized, ra8_io_stream_write(&unbound, sample, 2, &out_written));
    try std.testing.expectEqual(st.err_null_ptr, ra8_io_stream_flush(null));
    try std.testing.expectEqual(st.err_not_initialized, ra8_io_stream_flush(&unbound));

    var s: Stream = .{};
    try std.testing.expectEqual(st.ok, ra8_io_stream_bind(&s, &full, &sink_ctx));
    try std.testing.expectEqual(st.err_invalid_arg, ra8_io_stream_put_hex(&s, 0x1234, 0));
    try std.testing.expectEqual(st.err_invalid_arg, ra8_io_stream_put_hex(&s, 0x1234, st.hex_max_digits + 1));
    try std.testing.expectEqual(st.ok, ra8_io_stream_put_u64(&s, std.math.maxInt(u64)));
    try std.testing.expectEqualStrings("18446744073709551615", captured[0..captured_len]);

    captured_len = 0;
    try std.testing.expectEqual(st.ok, ra8_io_stream_put_hex(&s, 0xA5, 8));
    try std.testing.expectEqualStrings("000000a5", captured[0..captured_len]);
}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
}

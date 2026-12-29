//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_stream` and ra8_io_stream_bind from
//! `ra8_io` (RA8FW-725): validates the handle, forwards
//! through the bound sink vtable, and renders the no-varargs formatted
//! helpers into small stack buffers. Replaces ra8_io_stream, which is
//! deleted.

const io_hooks = @import("io_hooks.zig");
pub const Stream = @import("ra8_io_log.zig").Stream;
pub const Iface = @import("ra8_io_stream_ram.zig").Iface;

const tag = "ra8_io_stream";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_size: u16 = 0x105;
pub const err_not_initialized: u16 = 0x10F;
pub const err_protocol_error: u16 = 0x406;
pub const err_null_ptr: u16 = 0x504;

/// Bounded scan limit for ra8_io_stream_puts.
pub const puts_max: u32 = 65535;
/// Widest min_digits ra8_io_stream_put_hex accepts.
pub const hex_max_digits: u8 = 8;

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

const BoundStream = struct {
    stream: *Stream,
    vtable: *const Iface,
};

/// The bound handle and vtable, or the error a NULL or unbound handle gets.
fn resolveStream(s: ?*Stream) error{ Null, Unbound }!BoundStream {
    const stream = s orelse return error.Null;
    const vtable = stream.iface orelse return error.Unbound;
    return .{ .stream = stream, .vtable = vtable };
}

fn validate(s: ?*Stream) u16 {
    _ = resolveStream(s) catch |e| return switch (e) {
        error.Null => err_null_ptr,
        error.Unbound => err_not_initialized,
    };
    return ok;
}

pub fn ra8_io_stream_bind(stream: ?*Stream, iface: ?*const Iface, context: ?*anyopaque) u16 {
    const s = stream orelse return err_null_ptr;
    const vtable = iface orelse return err_null_ptr;
    if (context == null) return err_null_ptr;
    if (vtable.write == null) return err_invalid_arg;
    s.* = .{ .iface = vtable, .ctx = context };
    return ok;
}

pub fn ra8_io_stream_write(s: ?*Stream, buf: ?[*]const u8, len: u32, out_written: ?*u32) u16 {
    const bound = resolveStream(s) catch |e| return switch (e) {
        error.Null => err_null_ptr,
        error.Unbound => err_not_initialized,
    };
    const src = buf orelse return nullPtr("buf must not be nullptr");
    const write = bound.vtable.write orelse return nullPtr("sink write op missing");
    var accepted: u32 = 0;
    const rc = write(bound.stream.ctx, src, len, &accepted);
    if (accepted > len) return err_protocol_error;
    if (out_written) |out| out.* = accepted;
    if (rc == ok and accepted != len) return err_protocol_error;
    return rc;
}

pub fn ra8_io_stream_flush(s: ?*Stream) u16 {
    const bound = resolveStream(s) catch |e| return switch (e) {
        error.Null => err_null_ptr,
        error.Unbound => err_not_initialized,
    };
    const flush = bound.vtable.flush orelse return ok;
    return flush(bound.stream.ctx);
}

pub fn ra8_io_stream_putc(s: ?*Stream, c: u8) u16 {
    const v = validate(s);
    if (v != ok) return v;
    const one = [1]u8{c};
    return ra8_io_stream_write(s, &one, 1, null);
}

pub fn ra8_io_stream_puts(s: ?*Stream, str: ?[*]const u8) u16 {
    const v = validate(s);
    if (v != ok) return v;
    const text = str orelse return nullPtr("str must not be nullptr");
    var len: u32 = 0;
    while (len < puts_max) : (len += 1) {
        if (text[len] == 0) return ra8_io_stream_write(s, text, len, null);
    }
    return err_invalid_size;
}

/// Renders `value` in `base`, most significant digit first, padded with
/// '0' up to `min_digits`, and writes the digits to `s`.
fn putDigits(s: ?*Stream, value: u64, base: u8, min_digits: u8) u16 {
    if (base < 2 or base > 16) return err_invalid_arg;
    const digits = "0123456789abcdef";
    var reversed: [20]u8 = undefined;
    var n: u32 = 0;
    var rest = value;
    while (n < reversed.len) {
        reversed[n] = digits[@intCast(rest % base)];
        rest /= base;
        n += 1;
        if (rest == 0) break;
    }
    const pad_to: u32 = @min(@as(u32, min_digits), @as(u32, reversed.len));
    while (n < pad_to) : (n += 1) reversed[n] = '0';
    var out: [20]u8 = undefined;
    for (0..n) |i| out[i] = reversed[n - 1 - i];
    return ra8_io_stream_write(s, &out, n, null);
}

pub fn ra8_io_stream_put_u32(s: ?*Stream, value: u32) u16 {
    const v = validate(s);
    if (v != ok) return v;
    return putDigits(s, value, 10, 1);
}

pub fn ra8_io_stream_put_u64(s: ?*Stream, value: u64) u16 {
    const v = validate(s);
    if (v != ok) return v;
    return putDigits(s, value, 10, 1);
}

pub fn ra8_io_stream_put_hex(s: ?*Stream, value: u32, min_digits: u8) u16 {
    const v = validate(s);
    if (v != ok) return v;
    if (min_digits == 0 or min_digits > hex_max_digits) return err_invalid_arg;
    return putDigits(s, value, 16, min_digits);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_stream bind/write/flush and the formatted helpers against a
    // capturing sink (RA8FW-725).

    const std = @import("std");
    const io = @import("test_root.zig");
    const st = io.stream;
    const ut_Stream = io.log.Stream;
    const ut_Iface = io.stream_ram.Iface;

    var errors_logged: u32 = 0;
    var captured: [64]u8 = undefined;
    var captured_len: u32 = 0;
    var flushes: u32 = 0;
    /// What the sink reports accepting, relative to len: null means all of it.
    var accept_override: ?u32 = null;
    var sink_status: u16 = st.ok;
    var sink_ctx: u8 = 0;

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }

    fn sinkWrite(ctx: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) u16 {
        std.debug.assert(ctx == @as(?*anyopaque, &sink_ctx));
        const accepted = accept_override orelse len;
        const kept = @min(accepted, len);
        @memcpy(captured[captured_len..][0..kept], buf.?[0..kept]);
        captured_len += kept;
        out_written.?.* = accepted;
        return sink_status;
    }

    fn sinkFlush(_: ?*anyopaque) u16 {
        flushes += 1;
        return sink_status;
    }

    const full = ut_Iface{ .write = &sinkWrite, .flush = &sinkFlush };
    const no_flush = ut_Iface{ .write = &sinkWrite, .flush = null };
    const no_write = ut_Iface{ .write = null, .flush = &sinkFlush };

    const ut_ra8_io_stream_bind = io.stream.ra8_io_stream_bind;
    const ut_ra8_io_stream_write = io.stream.ra8_io_stream_write;
    const ut_ra8_io_stream_flush = io.stream.ra8_io_stream_flush;
    const ut_ra8_io_stream_putc = io.stream.ra8_io_stream_putc;
    const ut_ra8_io_stream_puts = io.stream.ra8_io_stream_puts;
    const ut_ra8_io_stream_put_u32 = io.stream.ra8_io_stream_put_u32;
    const ut_ra8_io_stream_put_u64 = io.stream.ra8_io_stream_put_u64;
    const ut_ra8_io_stream_put_hex = io.stream.ra8_io_stream_put_hex;

    fn reset() void {
        errors_logged = 0;
        captured_len = 0;
        flushes = 0;
        accept_override = null;
        sink_status = st.ok;
    }

    fn bound(iface: *const ut_Iface) !ut_Stream {
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_bind(&s, iface, &sink_ctx));
        return s;
    }

    fn out() []const u8 {
        return captured[0..captured_len];
    }

    test "bind rejects null arguments and a vtable without write" {
        installTestHooks();
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        try std.testing.expectEqual(st.err_null_ptr, ut_ra8_io_stream_bind(null, &full, &sink_ctx));
        try std.testing.expectEqual(st.err_null_ptr, ut_ra8_io_stream_bind(&s, null, &sink_ctx));
        try std.testing.expectEqual(st.err_null_ptr, ut_ra8_io_stream_bind(&s, &full, null));
        try std.testing.expectEqual(st.err_invalid_arg, ut_ra8_io_stream_bind(&s, &no_write, &sink_ctx));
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
        var s = ut_Stream{ .iface = null, .ctx = null };
        const handles = [_]?*ut_Stream{ null, &s };
        const want = [_]u16{ st.err_null_ptr, st.err_not_initialized };
        for (handles, want) |h, w| {
            try std.testing.expectEqual(w, ut_ra8_io_stream_write(h, "a", 1, null));
            try std.testing.expectEqual(w, ut_ra8_io_stream_flush(h));
            try std.testing.expectEqual(w, ut_ra8_io_stream_putc(h, 'a'));
            try std.testing.expectEqual(w, ut_ra8_io_stream_puts(h, "a"));
            try std.testing.expectEqual(w, ut_ra8_io_stream_put_u32(h, 1));
            try std.testing.expectEqual(w, ut_ra8_io_stream_put_u64(h, 1));
            try std.testing.expectEqual(w, ut_ra8_io_stream_put_hex(h, 1, 1));
        }
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "write forwards bytes and reports the accepted count" {
        installTestHooks();
        var s = try bound(&full);
        var n: u32 = 99;
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_write(&s, "abc", 3, &n));
        try std.testing.expectEqual(@as(u32, 3), n);
        try std.testing.expectEqualSlices(u8, "abc", out());
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_write(&s, "d", 1, null));
    }

    test "write logs and rejects a null buffer" {
        installTestHooks();
        var s = try bound(&full);
        try std.testing.expectEqual(st.err_null_ptr, ut_ra8_io_stream_write(&s, null, 1, null));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "a short accept is a protocol error that still publishes the count" {
        installTestHooks();
        var s = try bound(&full);
        accept_override = 2;
        var n: u32 = 0;
        try std.testing.expectEqual(st.err_protocol_error, ut_ra8_io_stream_write(&s, "abc", 3, &n));
        try std.testing.expectEqual(@as(u32, 2), n);
    }

    test "an over-accept is a protocol error and publishes nothing" {
        installTestHooks();
        var s = try bound(&full);
        accept_override = 4;
        var n: u32 = 7;
        try std.testing.expectEqual(st.err_protocol_error, ut_ra8_io_stream_write(&s, "abc", 3, &n));
        try std.testing.expectEqual(@as(u32, 7), n);
    }

    test "a sink error passes through with the accepted count" {
        installTestHooks();
        var s = try bound(&full);
        sink_status = 0x10A;
        accept_override = 1;
        var n: u32 = 0;
        try std.testing.expectEqual(@as(u16, 0x10A), ut_ra8_io_stream_write(&s, "abc", 3, &n));
        try std.testing.expectEqual(@as(u32, 1), n);
    }

    test "flush calls the sink, or succeeds when it has none" {
        installTestHooks();
        var s = try bound(&full);
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_flush(&s));
        try std.testing.expectEqual(@as(u32, 1), flushes);
        var t = try bound(&no_flush);
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_flush(&t));
        try std.testing.expectEqual(@as(u32, 0), flushes);
    }

    test "putc and puts write the bytes" {
        installTestHooks();
        var s = try bound(&full);
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_putc(&s, 'x'));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_puts(&s, "yz"));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_puts(&s, ""));
        try std.testing.expectEqualSlices(u8, "xyz", out());
    }

    test "puts logs a null string and rejects an unterminated one" {
        installTestHooks();
        var s = try bound(&full);
        try std.testing.expectEqual(st.err_null_ptr, ut_ra8_io_stream_puts(&s, null));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
        const long = try std.testing.allocator.alloc(u8, st.puts_max + 1);
        defer std.testing.allocator.free(long);
        @memset(long, 'a');
        long[st.puts_max] = 0;
        try std.testing.expectEqual(st.err_invalid_size, ut_ra8_io_stream_puts(&s, long.ptr));
    }

    test "put_u32 and put_u64 render decimal" {
        installTestHooks();
        var s = try bound(&full);
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_put_u32(&s, 0));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_putc(&s, ' '));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_put_u32(&s, std.math.maxInt(u32)));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_putc(&s, ' '));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_put_u64(&s, std.math.maxInt(u64)));
        try std.testing.expectEqualSlices(u8, "0 4294967295 18446744073709551615", out());
    }

    test "put_hex renders lowercase with zero padding" {
        installTestHooks();
        var s = try bound(&full);
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_put_hex(&s, 0xAB, 1));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_put_hex(&s, 0xAB, 4));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_put_hex(&s, 0xDEADBEEF, 8));
        try std.testing.expectEqualSlices(u8, "ab00abdeadbeef", out());
    }

    test "put_hex rejects zero and over-wide min_digits" {
        installTestHooks();
        var s = try bound(&full);
        try std.testing.expectEqual(st.err_invalid_arg, ut_ra8_io_stream_put_hex(&s, 1, 0));
        try std.testing.expectEqual(st.err_invalid_arg, ut_ra8_io_stream_put_hex(&s, 1, 9));
        try std.testing.expectEqual(@as(u32, 0), captured_len);
    }

    // The log unit in the same archive needs these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    test "stream exports refuse null/unbound handles and handle hex/u64 boundaries without trapping" {
        installTestHooks();
        reset();
        var unbound: ut_Stream = .{};
        var out_written: u32 = 99;
        const sample = "ok";
        try std.testing.expectEqual(st.err_null_ptr, ut_ra8_io_stream_write(null, sample, 2, &out_written));
        try std.testing.expectEqual(st.err_not_initialized, ut_ra8_io_stream_write(&unbound, sample, 2, &out_written));
        try std.testing.expectEqual(st.err_null_ptr, ut_ra8_io_stream_flush(null));
        try std.testing.expectEqual(st.err_not_initialized, ut_ra8_io_stream_flush(&unbound));

        var s: ut_Stream = .{};
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_bind(&s, &full, &sink_ctx));
        try std.testing.expectEqual(st.err_invalid_arg, ut_ra8_io_stream_put_hex(&s, 0x1234, 0));
        try std.testing.expectEqual(st.err_invalid_arg, ut_ra8_io_stream_put_hex(&s, 0x1234, st.hex_max_digits + 1));
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_put_u64(&s, std.math.maxInt(u64)));
        try std.testing.expectEqualStrings("18446744073709551615", captured[0..captured_len]);

        captured_len = 0;
        try std.testing.expectEqual(st.ok, ut_ra8_io_stream_put_hex(&s, 0xA5, 8));
        try std.testing.expectEqualStrings("000000a5", captured[0..captured_len]);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

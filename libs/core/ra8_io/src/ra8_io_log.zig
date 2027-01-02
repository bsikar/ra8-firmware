//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_log` (RA8FW-654): forwards `ra8_log` bytes into a
//! bound ra8_io stream. fw_core
//! owns the sink callback type; this side implements it.

const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");
const io_stream = @import("ra8_io_stream.zig");

const tag = "ra8_io_log";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = io_err.ok;
pub const err_not_initialized: u16 = io_err.not_initialized;
pub const err_null_ptr: u16 = io_err.null_ptr;

pub const Stream = @import("ra8_io_types.zig").stream.Stream;

/// ::ra8_log_byte_sink_fn_t.
pub const ByteSink = *const fn (ctx: ?*anyopaque, byte: u8) void;

fn ra8_log_set_byte_sink(s: ?ByteSink, c: ?*anyopaque) void {
    io_hooks.log.set_byte_sink(s, c);
}

/// Best-effort byte sink: a write error is dropped so a failing log
/// destination never reaches the logging call site.
fn logByte(ctx: ?*anyopaque, byte: u8) void {
    const stream: *Stream = @ptrCast(@alignCast(ctx orelse return));
    const one = [1]u8{byte};
    _ = io_stream.ra8_io_stream_write(stream, &one, 1, null);
}

pub const sink: ByteSink = &logByte;

pub fn ra8_io_log_attach(s: ?*Stream) u16 {
    const stream = s orelse {
        io_log.emitError(tag, "s must not be nullptr");
        return err_null_ptr;
    };
    if (stream.iface == null) return err_not_initialized;
    ra8_log_set_byte_sink(sink, stream);
    return ok;
}

pub fn ra8_io_log_detach() void {
    ra8_log_set_byte_sink(null, null);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_log_attach/detach against fake ra8_log entry points and a capturing
    // sink behind the real ra8_io_stream_write (RA8FW-654).

    const std = @import("std");
    const io = @import("test_root.zig");
    const log = io.log;

    var installed_sink: ?log.ByteSink = null;
    var installed_ctx: ?*anyopaque = null;
    var errors_logged: u32 = 0;
    var written: [8]u8 = undefined;
    var written_len: usize = 0;
    var write_status: u16 = log.ok;

    fn ut_ra8_log_set_byte_sink(byte_sink: ?log.ByteSink, ctx: ?*anyopaque) void {
        installed_sink = byte_sink;
        installed_ctx = ctx;
    }

    fn ut_ra8_log_emit_error(_: []const u8, _: []const u8) void {
        errors_logged += 1;
    }

    const ut_ra8_io_log_attach = io.log.ra8_io_log_attach;
    const ut_ra8_io_log_detach = io.log.ra8_io_log_detach;

    /// Capturing sink bound through the real ra8_io_stream_write.
    fn captureWrite(_: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) u16 {
        for (buf.?[0..len]) |byte| {
            written[written_len] = byte;
            written_len += 1;
        }
        if (out_written) |out| out.* = len;
        return write_status;
    }

    const vtable = io.stream_ram.Iface{ .write = &captureWrite, .flush = null };
    var sink_ctx: u8 = 0;

    fn reset() void {
        installed_sink = null;
        installed_ctx = null;
        errors_logged = 0;
        written_len = 0;
        write_status = log.ok;
    }

    test "attach rejects a null stream and logs once" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(log.err_null_ptr, ut_ra8_io_log_attach(null));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
        try std.testing.expect(installed_sink == null);
    }

    test "attach rejects an unbound stream" {
        installTestHooks();
        reset();
        var s = log.Stream{ .iface = null, .ctx = null };
        try std.testing.expectEqual(log.err_not_initialized, ut_ra8_io_log_attach(&s));
        try std.testing.expect(installed_sink == null);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "attach installs the sink with the stream as its context" {
        installTestHooks();
        reset();
        var s = log.Stream{ .iface = &vtable, .ctx = &sink_ctx };
        try std.testing.expectEqual(log.ok, ut_ra8_io_log_attach(&s));
        try std.testing.expect(installed_sink == log.sink);
        try std.testing.expect(installed_ctx == @as(?*anyopaque, &s));
    }

    test "the sink forwards each byte to the stream" {
        installTestHooks();
        reset();
        var s = log.Stream{ .iface = &vtable, .ctx = &sink_ctx };
        _ = ut_ra8_io_log_attach(&s);
        installed_sink.?(installed_ctx, 'o');
        installed_sink.?(installed_ctx, 'k');
        try std.testing.expectEqualSlices(u8, "ok", written[0..written_len]);
    }

    test "the sink ignores a stream write error" {
        installTestHooks();
        reset();
        var s = log.Stream{ .iface = &vtable, .ctx = &sink_ctx };
        _ = ut_ra8_io_log_attach(&s);
        write_status = err_io;
        installed_sink.?(installed_ctx, 'x');
        try std.testing.expectEqual(@as(usize, 1), written_len);
    }

    test "the sink drops a byte with no context" {
        installTestHooks();
        reset();
        log.sink(null, 'x');
        try std.testing.expectEqual(@as(usize, 0), written_len);
    }

    test "detach clears the sink" {
        installTestHooks();
        reset();
        var s = log.Stream{ .iface = &vtable, .ctx = &sink_ctx };
        _ = ut_ra8_io_log_attach(&s);
        ut_ra8_io_log_detach();
        try std.testing.expect(installed_sink == null);
        try std.testing.expect(installed_ctx == null);
    }

    const err_io: u16 = io_err.no_data;

    fn installTestHooks() void {
        io.hooks.log.set_byte_sink = ut_ra8_log_set_byte_sink;
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
    }
};

pub const attach = ra8_io_log_attach;
pub const detach = ra8_io_log_detach;

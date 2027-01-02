//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_stream_ram` (RA8FW-698): a stream backend that
//! captures written bytes into a caller-owned buffer. Replaces
//! ra8_io_stream_ram, which is deleted. The vtable is bound through
//! ra8_io_stream_bind in ra8_io_stream.zig.

const io_stream = @import("ra8_io_stream.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");

const Stream = @import("ra8_io_log.zig").Stream;

const tag = "ra8_io_stream_ram";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = io_err.ok;
pub const err_no_mem: u16 = io_err.no_mem;
pub const err_invalid_size: u16 = io_err.invalid_size;
pub const err_null_ptr: u16 = io_err.null_ptr;

/// ::ra8_io_stream_ram_state_t: buffer, capacity, bytes captured.
pub const State = struct {
    buf: ?[*]u8 = null,
    cap: u32 = 0,
    len: u32 = 0,
};

const stream_if = @import("ra8_io_types.zig").stream;

const WriteFn = stream_if.WriteFn;
pub const Iface = stream_if.Iface;

/// Accepts what fits; a short write publishes the accepted count and
/// returns err_no_mem, as the C backend did.
fn ramWrite(ctx: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) u16 {
    const raw = ctx orelse return io_log.nullPtr(tag, "ctx must not be nullptr");
    const src = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    const st: *State = @ptrCast(@alignCast(raw));
    if (st.len > st.cap) return err_invalid_size;
    const room = st.cap - st.len;
    const fits = len <= room;
    const accepted = if (fits) len else room;
    if (accepted != 0) {
        const dst = st.buf orelse return io_log.nullPtr(tag, "state.buf must not be nullptr");
        @memcpy(dst[st.len..][0..accepted], src[0..accepted]);
    }
    st.len += accepted;
    if (out_written) |out| out.* = accepted;
    return if (fits) ok else err_no_mem;
}

pub const iface = Iface{ .write = &ramWrite, .flush = null };

pub fn ra8_io_stream_ram_init(s: ?*Stream, state: ?*State, buf: ?[*]u8, cap: u32) u16 {
    const stream = s orelse return io_log.nullPtr(tag, "s must not be nullptr");
    const st = state orelse return io_log.nullPtr(tag, "state must not be nullptr");
    const mem = buf orelse return io_log.nullPtr(tag, "buf must not be nullptr");
    if (cap == 0) return err_invalid_size;
    st.* = .{ .buf = mem, .cap = cap, .len = 0 };
    return io_stream.ra8_io_stream_bind(stream, &iface, st);
}

pub fn ra8_io_stream_ram_used(state: ?*const State, out_used: ?*u32) u16 {
    const st = state orelse return io_log.nullPtr(tag, "state must not be nullptr");
    const out = out_used orelse return io_log.nullPtr(tag, "out_used must not be nullptr");
    out.* = st.len;
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_stream_ram_init/used and the bound write against fake ra8_log entry points and
    // the real ra8_io_stream_bind (RA8FW-698).

    const std = @import("std");
    const io = @import("test_root.zig");
    const ram = io.stream_ram;
    const ut_Stream = io.log.Stream;

    var errors_logged: u32 = 0;
    var bound_iface: ?*const ram.Iface = null;
    var bound_ctx: ?*anyopaque = null;

    fn ut_ra8_log_emit_error(_: []const u8, _: []const u8) void {
        errors_logged += 1;
    }

    // The log unit in the same archive needs these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}

    const ut_ra8_io_stream_ram_init = io.stream_ram.ra8_io_stream_ram_init;
    const ut_ra8_io_stream_ram_used = io.stream_ram.ra8_io_stream_ram_used;

    fn reset() void {
        errors_logged = 0;
        bound_iface = null;
        bound_ctx = null;
    }

    /// Reads back what the real ra8_io_stream_bind stored in the handle.
    fn capture(s: *const ut_Stream) void {
        bound_iface = @ptrCast(@alignCast(s.iface));
        bound_ctx = s.ctx;
    }

    fn write(bytes: []const u8, out: ?*u32) u16 {
        return bound_iface.?.write.?(bound_ctx, bytes.ptr, @intCast(bytes.len), out);
    }

    test "init rejects each null argument and logs once per call" {
        installTestHooks();
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        var st: ram.State = undefined;
        var buf: [4]u8 = undefined;
        try std.testing.expectEqual(ram.err_null_ptr, ut_ra8_io_stream_ram_init(null, &st, &buf, 4));
        try std.testing.expectEqual(ram.err_null_ptr, ut_ra8_io_stream_ram_init(&s, null, &buf, 4));
        capture(&s);
        try std.testing.expectEqual(ram.err_null_ptr, ut_ra8_io_stream_ram_init(&s, &st, null, 4));
        capture(&s);
        try std.testing.expectEqual(@as(u32, 3), errors_logged);
        try std.testing.expect(bound_iface == null);
    }

    test "init rejects a zero capacity without logging" {
        installTestHooks();
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        var st: ram.State = undefined;
        var buf: [4]u8 = undefined;
        try std.testing.expectEqual(ram.err_invalid_size, ut_ra8_io_stream_ram_init(&s, &st, &buf, 0));
        capture(&s);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "init binds the ram vtable with the state as context" {
        installTestHooks();
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        var st: ram.State = undefined;
        var buf: [4]u8 = undefined;
        try std.testing.expectEqual(ram.ok, ut_ra8_io_stream_ram_init(&s, &st, &buf, 4));
        capture(&s);
        try std.testing.expect(bound_iface == &ram.iface);
        try std.testing.expect(bound_ctx == @as(?*anyopaque, &st));
        try std.testing.expect(ram.iface.flush == null);
        try std.testing.expectEqual(@as(u32, 0), st.len);
    }

    test "writes append and used reports the count" {
        installTestHooks();
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        var st: ram.State = undefined;
        var buf: [8]u8 = undefined;
        _ = ut_ra8_io_stream_ram_init(&s, &st, &buf, 8);
        capture(&s);
        var n: u32 = 0;
        try std.testing.expectEqual(ram.ok, write("ab", &n));
        try std.testing.expectEqual(ram.ok, write("cd", null));
        var used_bytes: u32 = 0;
        try std.testing.expectEqual(ram.ok, ut_ra8_io_stream_ram_used(&st, &used_bytes));
        try std.testing.expectEqual(@as(u32, 2), n);
        try std.testing.expectEqual(@as(u32, 4), used_bytes);
        try std.testing.expectEqualSlices(u8, "abcd", buf[0..4]);
    }

    test "a write past capacity keeps what fits and returns no_mem" {
        installTestHooks();
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        var st: ram.State = undefined;
        var buf: [3]u8 = undefined;
        _ = ut_ra8_io_stream_ram_init(&s, &st, &buf, 3);
        capture(&s);
        var n: u32 = 99;
        try std.testing.expectEqual(ram.err_no_mem, write("wxyz", &n));
        try std.testing.expectEqual(@as(u32, 3), n);
        try std.testing.expectEqualSlices(u8, "wxy", &buf);
        try std.testing.expectEqual(ram.err_no_mem, write("q", &n));
        try std.testing.expectEqual(@as(u32, 0), n);
    }

    test "write rejects a null context or buffer" {
        installTestHooks();
        reset();
        var st = ram.State{ .buf = null, .cap = 0, .len = 0 };
        try std.testing.expectEqual(ram.err_null_ptr, ram.iface.write.?(null, "a", 1, null));
        try std.testing.expectEqual(ram.err_null_ptr, ram.iface.write.?(&st, null, 1, null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    test "used rejects null arguments" {
        installTestHooks();
        reset();
        const st = ram.State{ .buf = null, .cap = 0, .len = 0 };
        var used_bytes: u32 = 0;
        try std.testing.expectEqual(ram.err_null_ptr, ut_ra8_io_stream_ram_used(null, &used_bytes));
        try std.testing.expectEqual(ram.err_null_ptr, ut_ra8_io_stream_ram_used(&st, null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

pub const init = ra8_io_stream_ram_init;
pub const used = ra8_io_stream_ram_used;

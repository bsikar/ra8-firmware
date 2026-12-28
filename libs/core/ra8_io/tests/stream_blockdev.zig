//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The stream-over-block-device sink (RA8FW-720) writing through the real
//! block-device front end (RA8FW-723) into a capturing backend: init
//! validation, sector gathering across writes, a write error mid-stream, and
//! zero-padded flush.

const std = @import("std");
const io = @import("ra8_io");
const sbd = io.stream_blockdev;
const State = sbd.State;
const Stream = io.log.Stream;
const Iface = io.stream_ram.Iface;

const err_io: u16 = 0x401;

var errors_logged: u32 = 0;
var bound_iface: ?*const Iface = null;
var bound_ctx: ?*anyopaque = null;
var writes: u32 = 0;
var last_lba: u32 = 0;
var last_sector: [512]u8 = undefined;
var fail_on_write: u32 = 0;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}
fn captureWrite(_: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) u16 {
    writes += 1;
    if (fail_on_write == writes) return err_io;
    std.debug.assert(count == 1);
    last_lba = lba;
    @memcpy(&last_sector, buf.?[0..512]);
    return 0;
}
const capture_iface: io.blockdev.Iface = .{
    .read = null,
    .write = captureWrite,
    .erase = null,
    .get_caps = null,
    .sync = null,
};
// The other units in the same archive need these to link; unused here.
// The other units in the same archive need these to link; unused here.
fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
var fake_bd: io.blockdev.Device = .{ .iface = &capture_iface, .ctx = null };

fn reset() void {
    errors_logged = 0;
    bound_iface = null;
    bound_ctx = null;
    writes = 0;
    last_lba = 0;
    fail_on_write = 0;
}

// The real ra8_io_stream_bind (RA8FW-725) fills the Stream; read the bound
// sink back from it.
fn capture(s: *const Stream) void {
    bound_iface = @ptrCast(@alignCast(s.iface));
    bound_ctx = s.ctx;
}

fn bindFresh(st: *State, s: *Stream, lba: u32) !void {
    reset();
    try std.testing.expectEqual(sbd.ok, sbd.ra8_io_stream_blockdev_init(s, st, &fake_bd, lba));
    capture(s);
}

fn write(buf: []const u8, out: ?*u32) u16 {
    return bound_iface.?.write.?(bound_ctx, buf.ptr, @intCast(buf.len), out);
}

test "state matches the C layout" {
    installTestHooks();
    try std.testing.expectEqual(@sizeOf(usize) + 8 + 512, @sizeOf(State));
    try std.testing.expectEqual(@sizeOf(usize), @offsetOf(State, "lba"));
    try std.testing.expectEqual(@sizeOf(usize) + 8, @offsetOf(State, "sector"));
}

test "init rejects null arguments and logs" {
    installTestHooks();
    reset();
    var st: State = undefined;
    var s: Stream = .{ .iface = null, .ctx = null };
    try std.testing.expectEqual(sbd.err_null_ptr, sbd.ra8_io_stream_blockdev_init(null, &st, &fake_bd, 0));
    try std.testing.expectEqual(sbd.err_null_ptr, sbd.ra8_io_stream_blockdev_init(&s, null, &fake_bd, 0));
    capture(&s);
    try std.testing.expectEqual(sbd.err_null_ptr, sbd.ra8_io_stream_blockdev_init(&s, &st, null, 0));
    capture(&s);
    try std.testing.expectEqual(@as(u32, 3), errors_logged);
    try std.testing.expect(bound_iface == null);
}

test "init records the device and start LBA and binds the sink" {
    installTestHooks();
    var st: State = undefined;
    st.fill = 77;
    var s: Stream = .{ .iface = null, .ctx = null };
    try bindFresh(&st, &s, 40);
    try std.testing.expectEqual(@as(u32, 40), st.lba);
    try std.testing.expectEqual(@as(u32, 0), st.fill);
    try std.testing.expect(bound_ctx == @as(?*anyopaque, @ptrCast(&st)));
    try std.testing.expect(bound_iface.?.flush != null);
}

test "bytes gather into sectors across writes" {
    installTestHooks();
    var st: State = undefined;
    var s: Stream = .{ .iface = null, .ctx = null };
    try bindFresh(&st, &s, 7);
    var a: [300]u8 = undefined;
    @memset(&a, 0xAA);
    var out: u32 = 0;
    try std.testing.expectEqual(sbd.ok, write(&a, &out));
    try std.testing.expectEqual(@as(u32, 300), out);
    try std.testing.expectEqual(@as(u32, 0), writes);
    var b: [300]u8 = undefined;
    @memset(&b, 0xBB);
    try std.testing.expectEqual(sbd.ok, write(&b, null));
    try std.testing.expectEqual(@as(u32, 1), writes);
    try std.testing.expectEqual(@as(u32, 7), last_lba);
    try std.testing.expectEqual(@as(u8, 0xAA), last_sector[299]);
    try std.testing.expectEqual(@as(u8, 0xBB), last_sector[300]);
    try std.testing.expectEqual(@as(u32, 8), st.lba);
    try std.testing.expectEqual(@as(u32, 88), st.fill);
}

test "a device error mid-write reports the bytes taken so far" {
    installTestHooks();
    var st: State = undefined;
    var s: Stream = .{ .iface = null, .ctx = null };
    try bindFresh(&st, &s, 0);
    fail_on_write = 2;
    var buf: [1200]u8 = undefined;
    @memset(&buf, 1);
    var out: u32 = 0;
    try std.testing.expectEqual(err_io, write(&buf, &out));
    try std.testing.expectEqual(@as(u32, 1024), out);
    try std.testing.expectEqual(@as(u32, 1), st.lba);
    try std.testing.expectEqual(@as(u32, 512), st.fill);
}

test "flush pads the partial sector with zeros and is a no-op when empty" {
    installTestHooks();
    var st: State = undefined;
    var s: Stream = .{ .iface = null, .ctx = null };
    try bindFresh(&st, &s, 3);
    const flush = bound_iface.?.flush.?;
    try std.testing.expectEqual(sbd.ok, flush(bound_ctx));
    try std.testing.expectEqual(@as(u32, 0), writes);
    @memset(&st.sector, 0xFF);
    try std.testing.expectEqual(sbd.ok, write("hi", null));
    try std.testing.expectEqual(sbd.ok, flush(bound_ctx));
    try std.testing.expectEqual(@as(u32, 1), writes);
    try std.testing.expectEqual(@as(u32, 3), last_lba);
    try std.testing.expectEqualSlices(u8, "hi", last_sector[0..2]);
    try std.testing.expectEqual(@as(u8, 0), last_sector[2]);
    try std.testing.expectEqual(@as(u8, 0), last_sector[511]);
    try std.testing.expectEqual(@as(u32, 0), st.fill);
}

test "null ctx or buffer logs and returns null_ptr" {
    installTestHooks();
    reset();
    const it = sbd.iface;
    var b = [_]u8{1};
    var st: State = undefined;
    try std.testing.expectEqual(sbd.err_null_ptr, it.write.?(null, &b, 1, null));
    try std.testing.expectEqual(sbd.err_null_ptr, it.write.?(&st, null, 1, null));
    try std.testing.expectEqual(sbd.err_null_ptr, it.flush.?(null));
    try std.testing.expectEqual(@as(u32, 3), errors_logged);
}

test "corrupted fill beyond sector_bytes fails cleanly with invalid_size" {
    installTestHooks();
    var st: State = undefined;
    var s: Stream = .{ .iface = null, .ctx = null };
    try bindFresh(&st, &s, 0);
    st.fill = sbd.sector_bytes + 1;
    try std.testing.expectEqual(sbd.err_invalid_size, write("x", null));
    try std.testing.expectEqual(sbd.err_invalid_size, bound_iface.?.flush.?(bound_ctx));
    try std.testing.expectEqual(@as(u32, 0), writes);
}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
}

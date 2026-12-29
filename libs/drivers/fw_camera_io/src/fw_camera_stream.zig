//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig streaming bridge for `fw_camera_io`. Encodes one frame through
//! `fw_camera` and writes the result to a `fw_if.stream.Stream` sink.

const core = @import("internal/root.zig");
const stream_if = @import("fw_if").stream;
const fw_camera = @import("fw_camera");

pub const Buffer = core.Buffer;
pub const Frame = core.Frame;
pub const Format = core.Format;
pub const err = core.err;
pub const Stream = stream_if.Stream;
pub const StreamIface = stream_if.Iface;

pub const EncodeFn = *const fn (
    codec: ?*anyopaque,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    out_frame: ?*Frame,
) u16;

fn defaultEncode(
    codec: ?*anyopaque,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    out_frame: ?*Frame,
) u16 {
    return fw_camera.fw_camera_codec_encode(
        @ptrCast(@alignCast(codec)),
        @ptrCast(@alignCast(input)),
        @ptrCast(@alignCast(output_buffer)),
        @ptrCast(out_frame),
    );
}

var encode_hook: EncodeFn = defaultEncode;

/// Override the codec encode function (used by unit tests to inject a stub).
pub fn setEncodeHook(hook: ?EncodeFn) void {
    encode_hook = hook orelse defaultEncode;
}

/// Encode one frame, then write the whole result to the sink in a single
/// bounded operation.
pub fn fw_camera_codec_encode_to_stream(
    codec: ?*anyopaque,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    stream: ?*const Stream,
    out_written: ?*u32,
) u16 {
    if (stream == null) return core.err.null_ptr;
    if (out_written) |slot| slot.* = 0;

    var encoded: Frame = .{};
    const codec_err = encode_hook(codec, input, output_buffer, &encoded);
    if (codec_err != core.err.ok) return codec_err;

    var written: u32 = 0;
    const stream_err = stream_if.dispatchWrite(stream, encoded.data, encoded.bytes, &written);
    if (out_written) |slot| slot.* = written;
    return core.writeOutcome(stream_err, written, encoded.bytes);
}

test "a whole frame through both seams is ok and reports its count" {
    seam = .{ .frame = framed(payload.len) };
    var written: u32 = 0xDEAD;
    try std.testing.expectEqual(@as(u16, 0), call(&written));
    try std.testing.expectEqual(@as(u32, payload.len), written);
    try std.testing.expectEqual(@as(u32, payload.len), seam.saw_len);
    try std.testing.expect(seam.saw_ptr == @as([*]const u8, &payload));
}

test "a null sink returns null_ptr and leaves the counter untouched" {
    seam = .{ .frame = framed(payload.len) };
    var written: u32 = 0xDEAD;
    const rc = bridge.fw_camera_codec_encode_to_stream(null, null, null, null, &written);
    try std.testing.expectEqual(@as(u16, 0x504), rc);
    try std.testing.expectEqual(@as(u32, 0xDEAD), written);
    try std.testing.expectEqual(@as(u32, 0), seam.codec_calls);
    try std.testing.expect(!seam.saw_write);
}

test "a codec fault is forwarded verbatim, never reaches the sink, and zeroes the counter" {
    seam = .{ .encode_err = 0x207 };
    var written: u32 = 0xDEAD;
    try std.testing.expectEqual(@as(u16, 0x207), call(&written));
    try std.testing.expectEqual(@as(u32, 0), written);
    try std.testing.expect(!seam.saw_write);
}

test "a sink error wins, and the counter still reports what it took" {
    seam = .{ .frame = framed(payload.len), .write_err = 0x301, .accept = 3 };
    var written: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0x301), call(&written));
    try std.testing.expectEqual(@as(u32, 3), written);
}

test "a nominally successful short write becomes invalid_size" {
    seam = .{ .frame = framed(payload.len), .accept = 3 };
    var written: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0x105), call(&written));
    try std.testing.expectEqual(@as(u32, 3), written);
}

test "a zero-byte frame is forwarded as a zero-length request, null pointer included" {
    seam = .{ .frame = .{ .data = null, .bytes = 0 } };
    try std.testing.expectEqual(@as(u16, 0), call(null));
    try std.testing.expect(seam.saw_write);
    try std.testing.expect(seam.saw_ptr == null);
    try std.testing.expectEqual(@as(u32, 0), seam.saw_len);
}

test "a null out_written is accepted on every path" {
    seam = .{ .frame = framed(payload.len) };
    try std.testing.expectEqual(@as(u16, 0), call(null));
    seam = .{ .encode_err = 0x207 };
    try std.testing.expectEqual(@as(u16, 0x207), call(null));
    seam = .{ .frame = framed(payload.len), .accept = 1 };
    try std.testing.expectEqual(@as(u16, 0x105), call(null));
}

const std = @import("std");
const bridge = @This();

/// What the fake codec publishes and what the fake sink does, rewritten per
/// test. A single instance because the seams are link-time symbols.
const Seam = struct {
    encode_err: u16 = 0,
    frame: Frame = .{},
    write_err: u16 = 0,
    /// Bytes the sink claims to have accepted, or null to accept everything.
    accept: ?u32 = null,

    saw_write: bool = false,
    saw_ptr: ?[*]const u8 = null,
    saw_len: u32 = 0,
    codec_calls: u32 = 0,
};

var seam: Seam = .{};

fn fakeCodecEncode(
    codec: ?*anyopaque,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    out_frame: ?*Frame,
) u16 {
    _ = codec;
    _ = input;
    _ = output_buffer;
    seam.codec_calls += 1;
    if (seam.encode_err != 0) return seam.encode_err;
    if (out_frame) |slot| slot.* = seam.frame;
    return 0;
}

fn sinkWrite(
    ctx: ?*anyopaque,
    buf: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) u16 {
    _ = ctx;
    seam.saw_write = true;
    seam.saw_ptr = buf;
    seam.saw_len = len;
    if (out_written) |slot| slot.* = seam.accept orelse len;
    return seam.write_err;
}

const sink_iface: bridge.StreamIface = .{ .write = &sinkWrite, .flush = null };
var sink_handle: u32 = 0;
const sink_stream: bridge.Stream = .{ .iface = &sink_iface, .ctx = &sink_handle };
const sink: *const bridge.Stream = &sink_stream;

fn call(out_written: ?*u32) u16 {
    bridge.setEncodeHook(fakeCodecEncode);
    return bridge.fw_camera_codec_encode_to_stream(null, null, null, sink, out_written);
}

const payload = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };

fn framed(bytes: u32) Frame {
    return .{ .data = &payload, .bytes = bytes, .width = 2, .height = 2 };
}

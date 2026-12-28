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

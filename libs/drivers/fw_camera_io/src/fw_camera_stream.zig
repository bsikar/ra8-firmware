//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exported API for `fw_camera_stream`. Holds the library's only
//! exported symbol and forwards stream writes through the portable
//! `fw_if.stream` vtable seam (`ra8_io_stream_t`).

const core = @import("internal/root.zig");
const stream_if = @import("fw_if").stream;

pub const Buffer = core.Buffer;
pub const Frame = core.Frame;
pub const Stream = stream_if.Stream;
pub const StreamIface = stream_if.Iface;

const fw_camera = @import("fw_camera");

/// `fw_camera_codec_encode_to_stream`: encode one frame, then write the
/// whole result to the sink in a single bounded operation.
pub export fn fw_camera_codec_encode_to_stream(
    codec: ?*anyopaque,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    stream: ?*const Stream,
    out_written: ?*u32,
) callconv(.c) u16 {
    if (stream == null) return core.err.null_ptr;
    if (out_written) |slot| slot.* = 0;

    var encoded: Frame = .{};
    const codec_err = fw_camera.fw_camera_codec_encode(
        @ptrCast(@alignCast(codec)),
        @ptrCast(@alignCast(input)),
        @ptrCast(@alignCast(output_buffer)),
        @ptrCast(&encoded),
    );
    if (codec_err != core.err.ok) return codec_err;

    var written: u32 = 0;
    const stream_err = stream_if.dispatchWrite(stream, encoded.data, encoded.bytes, &written);
    if (out_written) |slot| slot.* = written;
    return core.writeOutcome(stream_err, written, encoded.bytes);
}

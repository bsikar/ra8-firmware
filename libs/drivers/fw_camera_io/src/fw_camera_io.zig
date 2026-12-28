//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module root for `fw_camera_io`.

const stream = @import("fw_camera_stream.zig");
const core = @import("internal/root.zig");

pub const Buffer = stream.Buffer;
pub const Frame = stream.Frame;
pub const Format = stream.Format;
pub const Stream = stream.Stream;
pub const StreamIface = stream.StreamIface;
pub const err = core.err;

pub fn fw_camera_codec_encode_to_stream(
    codec: ?*anyopaque,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    sink: ?*anyopaque,
    out_written: ?*u32,
) u16 {
    return stream.fw_camera_codec_encode_to_stream(
        codec,
        input,
        output_buffer,
        @ptrCast(@alignCast(sink)),
        out_written,
    );
}

test "fw_camera_io re-exports error codes and buffer layout" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(u16, 0), err.ok);
    try testing.expectEqual(@as(u16, 0x504), err.null_ptr);
    try testing.expectEqual(@sizeOf(core.Buffer), @sizeOf(Buffer));
    try testing.expectEqual(@sizeOf(core.Frame), @sizeOf(Frame));
}

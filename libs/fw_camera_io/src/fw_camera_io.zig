//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig ABI module for `fw_camera_io` (`fw_camera_codec_encode_to_stream`).

const core = @import("internal/root.zig");

pub const Buffer = core.Buffer;
pub const Frame = core.Frame;
pub const Format = core.Format;
pub const err = core.err;

pub extern fn fw_camera_codec_encode_to_stream(
    codec: ?*anyopaque,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    stream: ?*anyopaque,
    out_written: ?*u32,
) callconv(.c) u16;

test "fw_camera_io re-exports ABI error codes and buffer layout" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(u16, 0), err.ok);
    try testing.expectEqual(@as(u16, 0x504), err.null_ptr);
    try testing.expectEqual(@sizeOf(core.Buffer), @sizeOf(Buffer));
    try testing.expectEqual(@sizeOf(core.Frame), @sizeOf(Frame));
}

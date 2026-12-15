//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig ABI module for `ra8_camera_io` (`ra8_camera_codec_encode_to_stream`).

const core = @import("internal/root.zig");

pub const Buffer = core.Buffer;
pub const Frame = core.Frame;
pub const Format = core.Format;
pub const err = core.err;

pub extern fn ra8_camera_codec_encode_to_stream(
    codec: ?*anyopaque,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    stream: ?*anyopaque,
    out_written: ?*u32,
) callconv(.c) u16;

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static-archive link-time export kept solely for untouched `libs/drivers/fw_camera`
//! (`codec_jpeg_sw.zig` + `tests/backends.zig` recording fake). Not imported by
//! the pure-Zig `fw_jpeg` module (`root.zig`) so test fakes never collide.

const enc = @import("jpeg_encode.zig");

pub export fn fw_jpeg_sw_encode(
    rgb_buf: ?[*]const u8,
    width: u16,
    height: u16,
    quality: u8,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_len: ?*u32,
) callconv(.c) u16 {
    return enc.encodeCode(rgb_buf, width, height, quality, out_buf, out_buf_len, out_len);
}

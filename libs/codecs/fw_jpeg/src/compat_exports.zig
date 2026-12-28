//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI link-time compatibility export for `fw_jpeg`.
//! Kept until W5B/W5C migrates `libs/drivers/fw_camera` and
//! `tests/support/zig/{graphics_api,fuzz_bench_api}.zig` to call
//! `@import("fw_jpeg").encode` / `encodeCode` directly and drops
//! `staticLib("fw_jpeg")` from `build/workspace/custom_pkgs.zig`.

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

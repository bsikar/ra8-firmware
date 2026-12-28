//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI link-time compatibility exports for `fw_compress`.
//! Kept until W5C migrates `libs/core/ra8_io/src/ra8_vfs_compress.zig` and
//! `libs/core/ra8_io/teststub/vfs_compress_test_stubs.zig` to call
//! `@import("fw_compress").compressRawAbi` / `decompressRawAbi` directly and
//! drops `staticLib("fw_compress")` from `build/workspace/codec_pkgs.zig`.

const impl = @import("compress.zig");
const Ra8Err = impl.Ra8Err;

pub export fn fw_compress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) Ra8Err {
    return impl.compressRawAbi(src, src_len, out, out_cap, scratch, scratch_len, out_len);
}

pub export fn ra8_decompress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) Ra8Err {
    return impl.decompressRawAbi(src, src_len, out, out_cap, out_len);
}

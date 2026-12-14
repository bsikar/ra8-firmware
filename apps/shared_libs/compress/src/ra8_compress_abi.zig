//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI membrane for `ra8_compress`, delegating to `compress.zig`.

const impl = @import("compress.zig");

pub const ra8_err_t = impl.ra8_err_t;
pub const k_ra8_ok = impl.k_ra8_ok;
pub const k_ra8_fail = impl.k_ra8_fail;
pub const k_ra8_err_no_mem = impl.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_size = impl.k_ra8_err_invalid_size;
pub const k_ra8_err_null_ptr = impl.k_ra8_err_null_ptr;
pub const k_ra8_compress_scratch_bytes = impl.k_ra8_compress_scratch_bytes;
pub const TdeflCompressor = impl.TdeflCompressor;

pub export fn ra8_compress_scratch_size() callconv(.c) u32 {
    return impl.ra8_compress_scratch_size();
}

pub export fn ra8_compress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    return impl.ra8_compress(src, src_len, out, out_cap, scratch, scratch_len, out_len);
}

pub export fn ra8_compress_zlib(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    return impl.ra8_compress_zlib(src, src_len, out, out_cap, scratch, scratch_len, out_len);
}

pub export fn ra8_decompress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    return impl.ra8_decompress(src, src_len, out, out_cap, out_len);
}

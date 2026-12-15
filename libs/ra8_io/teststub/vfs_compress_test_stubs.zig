//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test stand-ins for the seams `ra8_vfs_compress_abi.zig` links: a RAM-backed
//! VFS/fs pair and a reversible codec stub. The real codec has its own package
//! tests (RA8FW-1155); the real `ra8_io` fabric is exercised by the stub-driver
//! link and the host apps. Freestanding-safe (no libc headers).

const std = @import("std");

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
const k_ra8_err_invalid_size: ra8_err_t = 0x105;
const k_ra8_err_not_found: ra8_err_t = 0x106;
const k_ra8_err_null_ptr: ra8_err_t = 0x504;

// ra8_fs_types.h: k_ra8_fs_mode_read = 0, k_ra8_fs_mode_write = 1.
const k_ra8_fs_mode_write: c_int = 1;

var ram: [256]u8 = @splat(0);
var ram_len: u32 = 0;
var write_calls: u32 = 0;
var open_write_calls: u32 = 0;

export fn ra8_io_vfs_open(path: ?[*:0]const u8, mode: c_int, out_file: ?*?[*]?*anyopaque) callconv(.c) ra8_err_t {
    const p = path orelse return k_ra8_err_null_ptr;
    const out = out_file orelse return k_ra8_err_null_ptr;
    // Refuse "absent:/..." like a missing mount (k_ra8_err_not_found).
    if (p[0] == 'a' and p[1] == 'b' and p[2] == 's') {
        return k_ra8_err_not_found;
    }
    if (mode == k_ra8_fs_mode_write) {
        open_write_calls += 1;
    }
    out.* = @ptrFromInt(0x1000);
    return k_ra8_ok;
}

export fn ra8_fs_write(file: ?*anyopaque, buf: ?[*]const u8, len: c_uint) callconv(.c) ra8_err_t {
    _ = file;
    const b = buf orelse return k_ra8_err_null_ptr;
    const n: usize = @min(@as(usize, len), ram.len);
    @memcpy(ram[0..n], b[0..n]);
    ram_len = @intCast(n);
    write_calls += 1;
    return k_ra8_ok;
}

export fn ra8_fs_read(file: ?*anyopaque, buf: ?[*]u8, max_len: c_uint, got_len: ?*c_uint) callconv(.c) ra8_err_t {
    _ = file;
    const b = buf orelse return k_ra8_err_null_ptr;
    const got = got_len orelse return k_ra8_err_null_ptr;
    const n: usize = @min(@as(usize, ram_len), @as(usize, max_len));
    @memcpy(b[0..n], ram[0..n]);
    got.* = @intCast(n);
    return k_ra8_ok;
}

export fn ra8_fs_close(file: ?*anyopaque) callconv(.c) ra8_err_t {
    _ = file;
    return k_ra8_ok;
}

// Reversible codec stub: "RAW^" + XOR 0x5A of the payload.
export fn ra8_compress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    _ = scratch;
    _ = scratch_len;
    const s = src orelse return k_ra8_err_null_ptr;
    const o = out orelse return k_ra8_err_null_ptr;
    const ol = out_len orelse return k_ra8_err_null_ptr;
    if (@as(u64, src_len) + 4 > out_cap) {
        return k_ra8_err_invalid_size;
    }
    o[0] = 'R';
    o[1] = 'A';
    o[2] = 'W';
    o[3] = '^';
    for (0..src_len) |i| {
        o[4 + i] = s[i] ^ 0x5A;
    }
    ol.* = src_len + 4;
    return k_ra8_ok;
}

export fn ra8_decompress(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) ra8_err_t {
    const s = src orelse return k_ra8_err_null_ptr;
    const o = out orelse return k_ra8_err_null_ptr;
    const ol = out_len orelse return k_ra8_err_null_ptr;
    if (src_len < 4) {
        return k_ra8_err_invalid_arg;
    }
    const n = src_len - 4;
    if (n > out_cap) {
        return k_ra8_err_invalid_size;
    }
    for (0..n) |i| {
        o[i] = s[4 + i] ^ 0x5A;
    }
    ol.* = n;
    return k_ra8_ok;
}

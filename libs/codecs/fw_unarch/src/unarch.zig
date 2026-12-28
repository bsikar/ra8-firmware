//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig package root for `libs/codecs/fw_unarch`.

const std = @import("std");
const fw_core = @import("fw_core");
const io = @import("unarch_io.zig");
const tar = @import("unarch_tar.zig");
const tar_fields = @import("unarch_tar_fields.zig");
const gzip = @import("unarch_gzip.zig");

pub const err = fw_core.err;
pub const Limits = fw_core.decomp.Limits;
pub const Budget = fw_core.decomp.Budget;

pub const k_ra8_tar_type_file: u8 = tar_fields.k_ra8_tar_type_file;
pub const k_ra8_tar_type_dir: u8 = tar_fields.k_ra8_tar_type_dir;
pub const k_ra8_tar_type_pax: u8 = tar_fields.k_ra8_tar_type_pax;
pub const k_ra8_tar_type_meta: u8 = tar_fields.k_ra8_tar_type_meta;
pub const k_ra8_tar_type_longname: u8 = tar_fields.k_ra8_tar_type_longname;
pub const k_ra8_tar_type_other: u8 = tar_fields.k_ra8_tar_type_other;

pub const k_unarch_xz_state_reserve: u32 = 64 * 1024;

pub const Mem = io.UnarchMem;
pub const ReadFn = tar.unarch_read_fn;
pub const Tar = tar.UnarchTar;
pub const TarEntry = tar.UnarchTarEntry;

pub const XzStream = extern struct {
    dec: ?*anyopaque = null,
    live: bool = false,
};

pub const c_abi = struct {
    pub const unarch_mem_read = io.unarch_mem_read;
    pub const unarch_tar_probe = tar.unarch_tar_probe;
    pub const unarch_tar_open = tar.unarch_tar_open;
    pub const unarch_tar_next = tar.unarch_tar_next;
    pub const unarch_tar_read = tar.unarch_tar_read;
    pub const priv_unarch_tar_num = tar_fields.priv_unarch_tar_num;
    pub const priv_unarch_tar_block_zero = tar_fields.priv_unarch_tar_block_zero;
    pub const priv_unarch_tar_checksum_ok = tar_fields.priv_unarch_tar_checksum_ok;
    pub const priv_unarch_tar_magic_ok = tar_fields.priv_unarch_tar_magic_ok;
    pub const priv_unarch_tar_classify = tar_fields.priv_unarch_tar_classify;
    pub const priv_unarch_tar_pax_parse = tar_fields.priv_unarch_tar_pax_parse;
    pub const unarch_gzip_magic = gzip.unarch_gzip_magic;
    pub const unarch_gzip_unwrap = gzip.unarch_gzip_unwrap;

    // XZ and XZ-pool stay extern until build/workspace/codec_pkgs.zig passes
    // `fw_xz` and `fw_imgdec` imports to the `fw_unarch` module.
    pub extern fn unarch_xz_magic(head: ?[*]const u8, head_len: usize) callconv(.c) bool;
    pub extern fn unarch_xz_unwrap(read: ?ReadFn, ctx: ?*anyopaque, size: u64, out: ?[*]u8, out_cap: usize, scratch: ?*anyopaque, scratch_len: u32, limits: ?*const Limits, out_len: ?*usize) callconv(.c) u16;
    pub extern fn unarch_xz_stream_begin(xs: ?*XzStream, scratch: ?*anyopaque, scratch_len: u32) callconv(.c) u16;
    pub extern fn unarch_xz_stream_run(xs: ?*XzStream, in_buf: ?[*]const u8, in_len: usize, in_used: ?*usize, out_buf: ?[*]u8, out_cap: usize, out_used: ?*usize, end: ?*bool) callconv(.c) u16;
    pub extern fn unarch_xz_stream_end(xs: ?*XzStream) callconv(.c) void;
    pub extern fn unarch_xz_pool_install(base: ?*anyopaque, len: usize) callconv(.c) u16;
    pub extern fn unarch_xz_pool_reset() callconv(.c) void;
    pub extern fn unarch_xz_pool_alloc(size: u32) callconv(.c) ?*anyopaque;
    pub extern fn unarch_xz_pool_used() callconv(.c) u32;
};

pub fn memRead(ctx: ?*const anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    return io.unarch_mem_read(ctx, offset, buf, len);
}
pub fn tarProbe(head: []const u8) bool {
    return tar.unarch_tar_probe(head.ptr, head.len);
}
pub fn tarOpen(t: *Tar, read: ReadFn, ctx: ?*anyopaque, size: u64, limits: ?*const Limits) u16 {
    return tar.unarch_tar_open(t, read, ctx, size, limits);
}
pub fn tarNext(t: *Tar, cursor: u64, name_buf: []u8, out_entry: *TarEntry) u16 {
    const cap: u16 = @intCast(@min(name_buf.len, std.math.maxInt(u16)));
    return tar.unarch_tar_next(t, cursor, name_buf.ptr, cap, out_entry);
}
pub fn tarRead(t: *Tar, entry: *const TarEntry, out: []u8, out_len: *usize) u16 {
    return tar.unarch_tar_read(t, entry, out.ptr, out.len, out_len);
}
pub fn gzipMagic(head: []const u8) bool {
    return gzip.unarch_gzip_magic(head.ptr, head.len);
}
pub fn gzipUnwrap(read: ReadFn, ctx: ?*anyopaque, size: u64, out: []u8, limits: ?*const Limits, out_len: *usize) u16 {
    return gzip.unarch_gzip_unwrap(read, ctx, size, out.ptr, out.len, limits, out_len);
}
pub fn xzMagic(head: []const u8) bool {
    return c_abi.unarch_xz_magic(head.ptr, head.len);
}
pub fn xzUnwrap(read: ReadFn, ctx: ?*anyopaque, size: u64, out: []u8, scratch: ?*anyopaque, scratch_len: u32, limits: ?*const Limits, out_len: *usize) u16 {
    return c_abi.unarch_xz_unwrap(read, ctx, size, out.ptr, out.len, scratch, scratch_len, limits, out_len);
}
pub fn xzPoolInstall(base: []u8) u16 {
    return c_abi.unarch_xz_pool_install(base.ptr, base.len);
}
pub fn xzPoolReset() void {
    c_abi.unarch_xz_pool_reset();
}
pub fn xzPoolUsed() u32 {
    return c_abi.unarch_xz_pool_used();
}

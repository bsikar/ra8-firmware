//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package root for `libs/codecs/fw_unarch`.

const std = @import("std");
const fw_core = @import("fw_core");
pub const deflate = @import("fw_deflate");
pub const io = @import("unarch_io.zig");
pub const tar = @import("unarch_tar.zig");
pub const tar_fields = @import("unarch_tar_fields.zig");
pub const gzip = @import("unarch_gzip.zig");
pub const xz = @import("unarch_xz.zig");
pub const xz_pool = @import("unarch_xz_pool.zig");

pub const err = fw_core.err;
pub const Limits = fw_core.decomp.Limits;
pub const Budget = fw_core.decomp.Budget;

pub const tar_type_file: u8 = tar_fields.tar_type_file;
pub const tar_type_dir: u8 = tar_fields.tar_type_dir;
pub const tar_type_pax: u8 = tar_fields.tar_type_pax;
pub const tar_type_meta: u8 = tar_fields.tar_type_meta;
pub const tar_type_longname: u8 = tar_fields.tar_type_longname;
pub const tar_type_other: u8 = tar_fields.tar_type_other;

pub const xz_state_reserve: u32 = xz.state_reserve;

pub const Mem = io.UnarchMem;
pub const ReadFn = io.ReadFn;
pub const Tar = tar.UnarchTar;
pub const TarEntry = tar.UnarchTarEntry;
pub const XzStream = xz.UnarchXzStream;

pub const c_abi = struct {
    pub const unarch_mem_read = io.memRead;
    pub const unarch_tar_probe = tar.probe;
    pub const unarch_tar_open = tar.open;
    pub const unarch_tar_next = tar.tarNext;
    pub const unarch_tar_read = tar.tarRead;
    pub const unarch_gzip_magic = gzip.magic;
    pub const unarch_gzip_unwrap = gzip.unwrap;
    pub const unarch_xz_magic = xz.magic;
    pub const unarch_xz_unwrap = xz.unwrap;
    pub const unarch_xz_stream_begin = xz.streamBegin;
    pub const unarch_xz_stream_run = xz.streamRun;
    pub const unarch_xz_stream_end = xz.streamEnd;
    pub const unarch_xz_pool_install = xz_pool.install;
    pub const unarch_xz_pool_reset = xz_pool.reset;
    pub const unarch_xz_pool_alloc = xz_pool.alloc;
    pub const unarch_xz_pool_used = xz_pool.used;
};

pub fn memRead(ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) usize {
    return io.memRead(ctx, offset, buf, len);
}
pub fn tarProbe(head: []const u8) bool {
    return tar.probe(head.ptr, head.len);
}
pub fn tarOpen(t: *Tar, read: ReadFn, ctx: ?*anyopaque, size: u64, limits: ?*const Limits) u16 {
    return tar.open(t, read, ctx, size, limits);
}
pub fn tarNext(t: *Tar, cursor: u64, name_buf: []u8, out_entry: *TarEntry) u16 {
    const cap: u16 = @intCast(@min(name_buf.len, std.math.maxInt(u16)));
    return tar.tarNext(t, cursor, name_buf.ptr, cap, out_entry);
}
pub fn tarRead(t: *Tar, entry: *const TarEntry, out: []u8, out_len: *usize) u16 {
    return tar.tarRead(t, entry, out.ptr, out.len, out_len);
}
pub fn gzipMagic(head: []const u8) bool {
    return gzip.magic(head.ptr, head.len);
}
pub fn gzipUnwrap(read: ReadFn, ctx: ?*anyopaque, size: u64, out: []u8, limits: ?*const Limits, out_len: *usize) u16 {
    return gzip.unwrap(read, ctx, size, out.ptr, out.len, limits, out_len);
}
pub fn xzMagic(head: []const u8) bool {
    return xz.magic(head.ptr, head.len);
}
pub fn xzUnwrap(read: ReadFn, ctx: ?*anyopaque, size: u64, out: []u8, scratch: ?*anyopaque, scratch_len: u32, limits: ?*const Limits, out_len: *usize) u16 {
    return xz.unwrap(read, ctx, size, out.ptr, out.len, scratch, scratch_len, limits, out_len);
}
pub fn xzPoolInstall(base: []u8) u16 {
    return xz_pool.install(base.ptr, base.len);
}
pub fn xzPoolReset() void {
    xz_pool.reset();
}
pub fn xzPoolUsed() u32 {
    return xz_pool.used();
}

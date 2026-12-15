//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig package root for `apps/shared_libs/fw_unarch`.

const fw_core = @import("fw_core");

pub const Limits = fw_core.decomp.Limits;
pub const Budget = fw_core.decomp.Budget;

pub const Mem = extern struct {
    base: ?[*]const u8,
    len: usize,
};

pub const ReadFn = *const fn (ctx: ?*anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;

pub const Tar = extern struct {
    read: ?ReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
    budget: Budget = .{},
    live: bool = false,
};

pub const TarEntry = extern struct {
    data_off: u64 = 0,
    size: u64 = 0,
    next_off: u64 = 0,
    name_len: u16 = 0,
    is_file: u8 = 0,
    is_dir: u8 = 0,
};

extern fn unarch_mem_read(ctx: ?*const anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;
extern fn unarch_tar_probe(head: ?[*]const u8, head_len: usize) callconv(.c) bool;
extern fn unarch_tar_open(t: ?*Tar, read: ?ReadFn, ctx: ?*anyopaque, size: u64, limits: ?*const Limits) callconv(.c) u16;
extern fn unarch_tar_next(t: ?*Tar, cursor: u64, name_buf: ?[*]u8, name_cap: u16, out_entry: ?*TarEntry) callconv(.c) u16;
extern fn unarch_tar_read(t: ?*Tar, entry: ?*const TarEntry, out: ?[*]u8, out_cap: usize, out_len: ?*usize) callconv(.c) u16;
extern fn unarch_gzip_magic(head: ?[*]const u8, head_len: usize) callconv(.c) bool;
extern fn unarch_gzip_unwrap(read: ?ReadFn, ctx: ?*anyopaque, size: u64, out: ?[*]u8, out_cap: usize, limits: ?*const Limits, out_len: ?*usize) callconv(.c) u16;
extern fn unarch_xz_magic(head: ?[*]const u8, head_len: usize) callconv(.c) bool;
extern fn unarch_xz_unwrap(read: ?ReadFn, ctx: ?*anyopaque, size: u64, out: ?[*]u8, out_cap: usize, scratch: ?*anyopaque, scratch_len: u32, limits: ?*const Limits, out_len: ?*usize) callconv(.c) u16;
extern fn unarch_xz_pool_install(base: ?*anyopaque, len: usize) callconv(.c) u16;
extern fn unarch_xz_pool_reset() callconv(.c) void;
extern fn unarch_xz_pool_used() callconv(.c) u32;

pub fn memRead(ctx: ?*const anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize {
    return unarch_mem_read(ctx, offset, buf, len);
}
pub fn tarProbe(head: []const u8) bool {
    return unarch_tar_probe(head.ptr, head.len);
}
pub fn tarOpen(t: *Tar, read: ReadFn, ctx: ?*anyopaque, size: u64, limits: ?*const Limits) u16 {
    return unarch_tar_open(t, read, ctx, size, limits);
}
pub fn tarNext(t: *Tar, cursor: u64, name_buf: []u8, out_entry: *TarEntry) u16 {
    return unarch_tar_next(t, cursor, name_buf.ptr, @intCast(name_buf.len), out_entry);
}
pub fn tarRead(t: *Tar, entry: *const TarEntry, out: []u8, out_len: *usize) u16 {
    return unarch_tar_read(t, entry, out.ptr, out.len, out_len);
}
pub fn gzipMagic(head: []const u8) bool {
    return unarch_gzip_magic(head.ptr, head.len);
}
pub fn gzipUnwrap(read: ReadFn, ctx: ?*anyopaque, size: u64, out: []u8, limits: ?*const Limits, out_len: *usize) u16 {
    return unarch_gzip_unwrap(read, ctx, size, out.ptr, out.len, limits, out_len);
}
pub fn xzMagic(head: []const u8) bool {
    return unarch_xz_magic(head.ptr, head.len);
}
pub fn xzUnwrap(read: ReadFn, ctx: ?*anyopaque, size: u64, out: []u8, scratch: ?*anyopaque, scratch_len: u32, limits: ?*const Limits, out_len: *usize) u16 {
    return unarch_xz_unwrap(read, ctx, size, out.ptr, out.len, scratch, scratch_len, limits, out_len);
}
pub fn xzPoolInstall(base: []u8) u16 {
    return unarch_xz_pool_install(base.ptr, base.len);
}
pub fn xzPoolReset() void {
    unarch_xz_pool_reset();
}
pub fn xzPoolUsed() u32 {
    return unarch_xz_pool_used();
}

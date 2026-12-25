//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig package root for `apps/shared_libs/fw_unarch`.

const std = @import("std");
const fw_core = @import("fw_core");

pub const err = fw_core.err;
pub const Limits = fw_core.decomp.Limits;
pub const Budget = fw_core.decomp.Budget;

pub const k_ra8_tar_type_file: u8 = 0;
pub const k_ra8_tar_type_dir: u8 = 1;
pub const k_ra8_tar_type_pax: u8 = 2;
pub const k_ra8_tar_type_meta: u8 = 3;
pub const k_ra8_tar_type_longname: u8 = 4;
pub const k_ra8_tar_type_other: u8 = 5;

pub const k_unarch_xz_state_reserve: u32 = 64 * 1024;

pub const Mem = extern struct {
    base: ?[*]const u8 = null,
    len: usize = 0,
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

pub const XzStream = extern struct {
    dec: ?*anyopaque = null,
    live: bool = false,
};

pub const c_abi = struct {
    pub extern fn unarch_mem_read(ctx: ?*const anyopaque, offset: u64, buf: ?*anyopaque, len: usize) callconv(.c) usize;
    pub extern fn unarch_tar_probe(head: ?[*]const u8, head_len: usize) callconv(.c) bool;
    pub extern fn unarch_tar_open(t: ?*Tar, read: ?ReadFn, ctx: ?*anyopaque, size: u64, limits: ?*const Limits) callconv(.c) u16;
    pub extern fn unarch_tar_next(t: ?*Tar, cursor: u64, name_buf: ?[*]u8, name_cap: u16, out_entry: ?*TarEntry) callconv(.c) u16;
    pub extern fn unarch_tar_read(t: ?*Tar, entry: ?*const TarEntry, out: ?[*]u8, out_cap: usize, out_len: ?*usize) callconv(.c) u16;
    pub extern fn priv_unarch_tar_num(field: ?[*]const u8, len: usize, out: ?*u64) callconv(.c) u16;
    pub extern fn priv_unarch_tar_block_zero(block: ?[*]const u8) callconv(.c) bool;
    pub extern fn priv_unarch_tar_checksum_ok(block: ?[*]const u8) callconv(.c) bool;
    pub extern fn priv_unarch_tar_magic_ok(block: ?[*]const u8) callconv(.c) bool;
    pub extern fn priv_unarch_tar_classify(typeflag: u8) callconv(.c) u8;
    pub extern fn priv_unarch_tar_pax_parse(data: ?[*]const u8, len: usize, name_buf: ?[*]u8, name_cap: u16, name_len: ?*u16, have_path: ?*bool, size_ovr: ?*u64, have_size: ?*bool) callconv(.c) u16;
    pub extern fn unarch_gzip_magic(head: ?[*]const u8, head_len: usize) callconv(.c) bool;
    pub extern fn unarch_gzip_unwrap(read: ?ReadFn, ctx: ?*anyopaque, size: u64, out: ?[*]u8, out_cap: usize, limits: ?*const Limits, out_len: ?*usize) callconv(.c) u16;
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
    return c_abi.unarch_mem_read(ctx, offset, buf, len);
}
pub fn tarProbe(head: []const u8) bool {
    return c_abi.unarch_tar_probe(head.ptr, head.len);
}
pub fn tarOpen(t: *Tar, read: ReadFn, ctx: ?*anyopaque, size: u64, limits: ?*const Limits) u16 {
    return c_abi.unarch_tar_open(t, read, ctx, size, limits);
}
pub fn tarNext(t: *Tar, cursor: u64, name_buf: []u8, out_entry: *TarEntry) u16 {
    const cap: u16 = @intCast(@min(name_buf.len, std.math.maxInt(u16)));
    return c_abi.unarch_tar_next(t, cursor, name_buf.ptr, cap, out_entry);
}
pub fn tarRead(t: *Tar, entry: *const TarEntry, out: []u8, out_len: *usize) u16 {
    return c_abi.unarch_tar_read(t, entry, out.ptr, out.len, out_len);
}
pub fn gzipMagic(head: []const u8) bool {
    return c_abi.unarch_gzip_magic(head.ptr, head.len);
}
pub fn gzipUnwrap(read: ReadFn, ctx: ?*anyopaque, size: u64, out: []u8, limits: ?*const Limits, out_len: *usize) u16 {
    return c_abi.unarch_gzip_unwrap(read, ctx, size, out.ptr, out.len, limits, out_len);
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

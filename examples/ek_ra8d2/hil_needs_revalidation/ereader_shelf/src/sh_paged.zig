//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Demand-paged .rabook backing: chunk reader, page cache, and source bind.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");
const sd = @import("sh_sd.zig");

const k_shp_frame_bytes: usize = 64 * 1024;
const k_shp_frame_count: usize = 384;
const k_shp_bucket_count: usize = 512;
const k_shp_table_entries: usize = 1025;
const k_shp_staging_bytes: usize = 72 * 1024;

var s_shp_frames: [k_shp_frame_count * k_shp_frame_bytes]u8 align(8) linksection(".sdram_data") = undefined;
var s_shp_staging: [k_shp_staging_bytes]u8 align(8) linksection(".sdram_data") = undefined;

var s_shp_table: [k_shp_table_entries]u64 = @splat(0);
var s_shp_meta: [k_shp_frame_count]sh.Ra8VmemFrame = @splat(.{});
var s_shp_keys: [k_shp_frame_count]sh.Ra8VmemKey = @splat(.{});
var s_shp_buckets: [k_shp_bucket_count]i32 = @splat(0);

var s_shp_rd: sh.BookChunked = .{};
var s_shp_obj: sh.Ra8VsourceObj = .{};
var s_shp_vs: sh.Ra8Vsource = .{};
var s_shp_vm: sh.Ra8Vmem = .{};

const ShPagedMram = extern struct {
    data: [*]const u8 = undefined,
    len: u64 = 0,
};

var s_shp_mram: ShPagedMram = .{};

inline fn ra8_vsource_init(vs: *sh.Ra8Vsource, objs: [*]sh.Ra8VsourceObj, cap: u32) u32 {
    const Abi = struct {
        extern fn ra8_vsource_init(vs: *sh.Ra8Vsource, objs: [*]sh.Ra8VsourceObj, cap: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_vsource_init(vs, objs, cap));
}
extern fn ra8_vsource_add_paged(
    vs: *sh.Ra8Vsource,
    read: sh.Ra8VmemReadFn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: *u32,
) callconv(.c) u32;
fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, buf: [*]u8, len: u32) callconv(.c) u32 {
    const Abi = struct {
        extern fn ra8_vsource_loader(ctx: ?*anyopaque, object_id: u32, offset: u64, buf: [*]u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_vsource_loader(ctx, object_id, offset, buf, len));
}
inline fn fw_vmem_init(vm: *sh.Ra8Vmem, cfg: *const sh.Ra8VmemCfg) u32 {
    const Abi = struct {
        extern fn fw_vmem_init(vm: *sh.Ra8Vmem, cfg: *const sh.Ra8VmemCfg) callconv(.c) u16;
    };
    return @intCast(Abi.fw_vmem_init(vm, cfg));
}
inline fn book_src_paged(src: *sh.BookSrc, vm: *sh.Ra8Vmem, object_id: u32, frame_bytes: u32, size: u32) u32 {
    const Abi = struct {
        extern fn book_src_paged(src: *sh.BookSrc, vm: *sh.Ra8Vmem, object_id: u32, frame_bytes: u32, size: u32) callconv(.c) u16;
    };
    return @intCast(Abi.book_src_paged(src, vm, object_id, frame_bytes, size));
}
extern fn book_chunked_open(
    rd: *sh.BookChunked,
    file_read: sh.Ra8VmemReadFn,
    file_ctx: ?*anyopaque,
    file_len: u64,
    inflate_cb: sh.BookInflateFn,
    table: [*]u64,
    table_cap_entries: u32,
    staging: [*]u8,
    staging_cap: u32,
) callconv(.c) u32;
fn bookChunkedRead(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: u32) callconv(.c) u32 {
    const Abi = struct {
        extern fn book_chunked_read(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.book_chunked_read(ctx, offset, buf, len));
}

fn shPagedMramRead(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: u32) callconv(.c) u32 {
    const m: *const ShPagedMram = @ptrCast(@alignCast(ctx orelse return sh.k_ra8_err_null_ptr));
    if (offset + @as(u64, len) > m.len) {
        return sh.k_ra8_err_out_of_range;
    }
    sh.cBytesCopy(buf, m.data + @as(usize, @intCast(offset)), @intCast(len));
    return sh.k_ra8_ok;
}

fn shPagedExtentOk(off: u32, count: u32, elem: u32, total: u32) bool {
    const end = @as(u64, off) + @as(u64, count) * @as(u64, elem);
    if (off > total) return false;
    return end <= @as(u64, total);
}

fn shPagedHdrOk(hdr: *const sh.BookHeader, inflated_total: u64) bool {
    const magic = [8]u8{ 'R', 'A', 'B', 'O', 'O', 'K', '1', 0 };
    if (!sh.std.mem.eql(u8, &hdr.magic, &magic)) return false;
    if (hdr.format_version != sh.k_book_format_version) return false;
    if (@as(u64, hdr.total_size) != inflated_total) return false;
    if (hdr.total_size < @sizeOf(sh.BookHeader)) return false;
    const extents = [_]struct { off: u32, count: u32, elem: u32 }{
        .{ .off = hdr.chapter_off, .count = hdr.chapter_count, .elem = @sizeOf(sh.BookChapter) },
        .{ .off = hdr.node_off, .count = hdr.node_count, .elem = 24 },
        .{ .off = hdr.attr_off, .count = hdr.attr_count, .elem = 8 },
        .{ .off = hdr.stylesheet_off, .count = hdr.stylesheet_count, .elem = 8 },
        .{ .off = hdr.image_off, .count = hdr.image_count, .elem = @sizeOf(sh.BookImage) },
        .{ .off = hdr.string_off, .count = hdr.string_size, .elem = 1 },
        .{ .off = hdr.image_pool_off, .count = hdr.image_pool_size, .elem = 1 },
    };
    for (extents) |e| {
        if (!shPagedExtentOk(e.off, e.count, e.elem, hdr.total_size)) return false;
    }
    return true;
}

fn shPagedBind() bool {
    if (ra8_vsource_init(&s_shp_vs, @ptrCast(&s_shp_obj), 1) != sh.k_ra8_ok) return false;
    var oid: u32 = 0;
    if (ra8_vsource_add_paged(&s_shp_vs, bookChunkedRead, &s_shp_rd, 0, s_shp_rd.inflated_total, &oid) != sh.k_ra8_ok) {
        return false;
    }
    const cfg: sh.Ra8VmemCfg = .{
        .frame_mem = &s_shp_frames,
        .frame_bytes = k_shp_frame_bytes,
        .frame_count = k_shp_frame_count,
        .meta = &s_shp_meta,
        .keys = &s_shp_keys,
        .buckets = &s_shp_buckets,
        .bucket_count = k_shp_bucket_count,
        .loader = ra8_vsource_loader,
        .loader_ctx = &s_shp_vs,
    };
    s_shp_vm = .{};
    if (fw_vmem_init(&s_shp_vm, &cfg) != sh.k_ra8_ok) return false;
    if (book_src_paged(&sh.g_sh.book_src, &s_shp_vm, oid, k_shp_frame_bytes, @intCast(s_shp_rd.inflated_total)) != sh.k_ra8_ok) {
        return false;
    }
    return shPagedHdrOk(&sh.g_sh.book_src.hdr, s_shp_rd.inflated_total);
}

pub fn shPagedOpen(file_read: sh.Ra8VmemReadFn, file_ctx: ?*anyopaque, file_len: u64) bool {
    sh.g_sh.book_src = .{};
    s_shp_rd = .{};
    if (file_len == 0) {
        shPagedClose();
        return false;
    }
    if (book_chunked_open(
        &s_shp_rd,
        file_read,
        file_ctx,
        file_len,
        sh.shInflate,
        &s_shp_table,
        k_shp_table_entries,
        &s_shp_staging,
        k_shp_staging_bytes,
    ) != sh.k_ra8_ok) {
        shPagedClose();
        return false;
    }
    if (s_shp_rd.chunk_bytes != k_shp_frame_bytes or s_shp_rd.inflated_total > 0xFFFFFFFF) {
        shPagedClose();
        return false;
    }
    if (!shPagedBind()) {
        shPagedClose();
        return false;
    }
    return true;
}

pub fn shPagedOpenMram(blob: ?[*]const u8, blob_len: u32) bool {
    const b = blob orelse return false;
    if (blob_len == 0) return false;
    s_shp_mram = .{ .data = b, .len = blob_len };
    return shPagedOpen(shPagedMramRead, &s_shp_mram, blob_len);
}

pub fn shPagedClose() void {
    sh.g_sh.book_src = .{};
    s_shp_rd = .{};
    s_shp_mram = .{};
    sd.shSdBookClose();
}

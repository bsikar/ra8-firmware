//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical RABOOK1 serialization and finalization (`fw_rabook_finalize`,
//! `fw_rabook_finalize_stream`). Both memory and streaming sinks share the same
//! emission path so output blobs are byte-identical.

const std = @import("std");
const t = @import("rabook_types");

const s_tag: [*:0]const u8 = "fw_rabook_finalize";
const k_crc_init: u32 = 0xFFFFFFFF;
const k_crc_poly: u32 = 0xEDB88320;
const k_segment_count: usize = 6;

const Layout = struct {
    off_chap: u32,
    off_node: u32,
    off_attr: u32,
    off_style: u32,
    off_image: u32,
    off_string: u32,
    off_pool: u32,
    total: u32,
};

const Segment = struct {
    data: ?[*]const u8,
    len: u32,
};

const MemorySink = struct {
    data: [*]u8,
    cap: u32,
    used: u32 = 0,
};

fn crcUpdate(crc: u32, data_opt: ?[*]const u8, len: u32) u32 {
    if (len == 0) return crc;
    const data = data_opt orelse return crc;
    var running = crc;
    for (data[0..len]) |byte| {
        running ^= byte;
        for (0..8) |_| {
            const lsb = running & 1;
            const mask = 0 -% lsb;
            running = (running >> 1) ^ (k_crc_poly & mask);
        }
    }
    return running;
}

fn computeLayout(ctx: *const t.Ctx) ?Layout {
    const chap_bytes = @as(u64, ctx.chapter_count) * t.k_book_sizeof_chapter;
    const node_bytes = @as(u64, ctx.node_count) * t.k_book_sizeof_node;
    const attr_bytes = @as(u64, ctx.attr_count) * t.k_book_sizeof_attr;
    const style_bytes = @as(u64, ctx.stylesheet_count) * t.k_book_sizeof_stylesheet;
    const image_bytes = @as(u64, ctx.image_count) * t.k_book_sizeof_image;

    const off_chap: u64 = t.k_book_sizeof_header;
    const off_node = off_chap + chap_bytes;
    const off_attr = off_node + node_bytes;
    const off_style = off_attr + attr_bytes;
    const off_image = off_style + style_bytes;
    const off_string = off_image + image_bytes;
    const off_pool = off_string + @as(u64, ctx.string_size);
    const total = off_pool + @as(u64, ctx.image_pool_size);

    if (total > std.math.maxInt(u32)) {
        t.logError(s_tag, "finalize: layout overflows 32-bit offsets");
        return null;
    }

    return .{
        .off_chap = @intCast(off_chap),
        .off_node = @intCast(off_node),
        .off_attr = @intCast(off_attr),
        .off_style = @intCast(off_style),
        .off_image = @intCast(off_image),
        .off_string = @intCast(off_string),
        .off_pool = @intCast(off_pool),
        .total = @intCast(total),
    };
}

fn buildSegments(ctx: *const t.Ctx, lay: Layout) [k_segment_count]Segment {
    return .{
        .{ .data = @ptrCast(ctx.buf.chapters), .len = lay.off_node - lay.off_chap },
        .{ .data = @ptrCast(ctx.buf.nodes), .len = lay.off_attr - lay.off_node },
        .{ .data = @ptrCast(ctx.buf.attrs), .len = lay.off_style - lay.off_attr },
        .{ .data = @ptrCast(ctx.buf.stylesheets), .len = lay.off_image - lay.off_style },
        .{ .data = @ptrCast(ctx.buf.images), .len = lay.off_string - lay.off_image },
        .{ .data = @ptrCast(ctx.buf.string_pool), .len = ctx.string_size },
    };
}

fn readExact(
    read_fn: t.ImageReadFn,
    read_ctx: ?*anyopaque,
    offset: u32,
    dst: [*]u8,
    len: u32,
) t.ra8_err_t {
    var got: u32 = 0;
    const err = read_fn(read_ctx, offset, dst, len, &got);
    if (err != t.k_ra8_ok) return err;
    return if (got == len) t.k_ra8_ok else t.k_ra8_err_invalid_size;
}

fn writeExact(
    write_fn: t.WriteFn,
    write_ctx: ?*anyopaque,
    src_opt: ?[*]const u8,
    len: u32,
) t.ra8_err_t {
    if (len == 0) return t.k_ra8_ok;
    const src = src_opt orelse return t.k_ra8_err_null_ptr;
    var wrote: u32 = 0;
    const err = write_fn(write_ctx, src, len, &wrote);
    if (err != t.k_ra8_ok) return err;
    return if (wrote == len) t.k_ra8_ok else t.k_ra8_err_invalid_size;
}

fn crcImagePool(
    ctx: *const t.Ctx,
    read_opt: ?t.ImageReadFn,
    read_ctx: ?*anyopaque,
    scratch_opt: ?[*]u8,
    scratch_cap: u32,
    crc: *u32,
) t.ra8_err_t {
    if (ctx.image_pool_size == 0) return t.k_ra8_ok;
    if (ctx.image_pool_mode != t.k_rabook_pool_external) {
        crc.* = crcUpdate(crc.*, ctx.buf.image_pool, ctx.image_pool_size);
        return t.k_ra8_ok;
    }
    const read_fn = read_opt orelse return t.k_ra8_err_null_ptr;
    const scratch = scratch_opt orelse return t.k_ra8_err_null_ptr;
    var offset: u32 = 0;
    while (offset < ctx.image_pool_size) {
        const span = @min(ctx.image_pool_size - offset, scratch_cap);
        const err = readExact(read_fn, read_ctx, offset, scratch, span);
        if (err != t.k_ra8_ok) return err;
        crc.* = crcUpdate(crc.*, scratch, span);
        offset += span;
    }
    return t.k_ra8_ok;
}

fn makeHeader(ctx: *const t.Ctx, lay: Layout, crc: u32) t.BookHeader {
    var hdr = t.BookHeader{};
    @memcpy(hdr.magic[0..7], "RABOOK1");
    hdr.magic[7] = 0;
    hdr.format_version = t.k_book_format_version;
    hdr.total_size = lay.total;
    hdr.flags = ctx.flags;
    hdr.title_off = ctx.title_off;
    hdr.author_off = ctx.author_off;
    hdr.language_off = ctx.language_off;
    hdr.identifier_off = ctx.identifier_off;
    hdr.cover_image_index = ctx.cover_image_index;
    hdr.chapter_count = ctx.chapter_count;
    hdr.chapter_off = lay.off_chap;
    hdr.node_count = ctx.node_count;
    hdr.node_off = lay.off_node;
    hdr.attr_count = ctx.attr_count;
    hdr.attr_off = lay.off_attr;
    hdr.stylesheet_count = ctx.stylesheet_count;
    hdr.stylesheet_off = lay.off_style;
    hdr.image_count = ctx.image_count;
    hdr.image_off = lay.off_image;
    hdr.string_off = lay.off_string;
    hdr.string_size = ctx.string_size;
    hdr.image_pool_off = lay.off_pool;
    hdr.image_pool_size = ctx.image_pool_size;
    hdr.crc32_val = crc;
    return hdr;
}

fn writeImagePool(
    ctx: *const t.Ctx,
    read_opt: ?t.ImageReadFn,
    read_ctx: ?*anyopaque,
    write_fn: t.WriteFn,
    write_ctx: ?*anyopaque,
    scratch_opt: ?[*]u8,
    scratch_cap: u32,
) t.ra8_err_t {
    if (ctx.image_pool_size == 0) return t.k_ra8_ok;
    if (ctx.image_pool_mode != t.k_rabook_pool_external) {
        return writeExact(write_fn, write_ctx, ctx.buf.image_pool, ctx.image_pool_size);
    }
    const read_fn = read_opt orelse return t.k_ra8_err_null_ptr;
    const scratch = scratch_opt orelse return t.k_ra8_err_null_ptr;
    var offset: u32 = 0;
    while (offset < ctx.image_pool_size) {
        const span = @min(ctx.image_pool_size - offset, scratch_cap);
        var err = readExact(read_fn, read_ctx, offset, scratch, span);
        if (err == t.k_ra8_ok) {
            err = writeExact(write_fn, write_ctx, scratch, span);
        }
        if (err != t.k_ra8_ok) return err;
        offset += span;
    }
    return t.k_ra8_ok;
}

fn validateStreamArgs(
    ctx_opt: ?*const t.Ctx,
    image_read: ?t.ImageReadFn,
    write_opt: ?t.WriteFn,
    scratch: ?[*]const u8,
    scratch_cap: u32,
    out_len_opt: ?*const u32,
) t.ra8_err_t {
    const ctx = ctx_opt orelse {
        t.logError(s_tag, "ctx is NULL");
        return t.k_ra8_err_null_ptr;
    };
    if (write_opt == null) {
        t.logError(s_tag, "write is NULL");
        return t.k_ra8_err_null_ptr;
    }
    if (out_len_opt == null) {
        t.logError(s_tag, "out_len is NULL");
        return t.k_ra8_err_null_ptr;
    }
    if (ctx.failed) return t.k_ra8_err_no_mem;
    const external = ctx.image_pool_size != 0 and ctx.image_pool_mode == t.k_rabook_pool_external;
    if (external) {
        if (image_read == null or scratch == null) return t.k_ra8_err_null_ptr;
        if (scratch_cap == 0) return t.k_ra8_err_invalid_size;
    }
    return t.k_ra8_ok;
}

fn memoryWrite(
    opaque_opt: ?*anyopaque,
    src_opt: ?[*]const u8,
    requested: u32,
    out_written_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    const sink: *MemorySink = @ptrCast(@alignCast(opaque_opt orelse return t.k_ra8_err_null_ptr));
    const out_written = out_written_opt orelse return t.k_ra8_err_null_ptr;
    out_written.* = 0;
    if (sink.used > sink.cap or requested > (sink.cap - sink.used)) {
        return t.k_ra8_err_invalid_size;
    }
    if (requested > 0) {
        const src = src_opt orelse return t.k_ra8_err_null_ptr;
        @memcpy(sink.data[sink.used .. sink.used + requested], src[0..requested]);
        sink.used += requested;
    }
    out_written.* = requested;
    return t.k_ra8_ok;
}

/// Stream a canonical flat RABOOK1 blob without requiring a full output arena.
pub fn fw_rabook_finalize_stream(
    ctx_opt: ?*const t.Ctx,
    image_read: ?t.ImageReadFn,
    image_ctx: ?*anyopaque,
    write_opt: ?t.WriteFn,
    write_ctx: ?*anyopaque,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_len_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    const arg_err = validateStreamArgs(ctx_opt, image_read, write_opt, scratch, scratch_cap, out_len_opt);
    if (arg_err != t.k_ra8_ok) return arg_err;

    const ctx = ctx_opt.?;
    const write_fn = write_opt.?;
    const out_len = out_len_opt.?;

    const lay = computeLayout(ctx) orelse return t.k_ra8_err_invalid_size;
    const segs = buildSegments(ctx, lay);

    var crc = k_crc_init;
    for (segs) |seg| {
        crc = crcUpdate(crc, seg.data, seg.len);
    }
    const crc_err = crcImagePool(ctx, image_read, image_ctx, scratch, scratch_cap, &crc);
    if (crc_err != t.k_ra8_ok) return crc_err;
    crc ^= k_crc_init;

    const hdr = makeHeader(ctx, lay, crc);
    var err = writeExact(write_fn, write_ctx, @ptrCast(&hdr), @sizeOf(t.BookHeader));
    for (segs) |seg| {
        if (err != t.k_ra8_ok) break;
        err = writeExact(write_fn, write_ctx, seg.data, seg.len);
    }
    if (err != t.k_ra8_ok) return err;

    err = writeImagePool(ctx, image_read, image_ctx, write_fn, write_ctx, scratch, scratch_cap);
    if (err != t.k_ra8_ok) return err;

    out_len.* = lay.total;
    return t.k_ra8_ok;
}

/// Emit the canonical RABOOK1 blob into the builder's `buf.out` arena.
pub fn fw_rabook_finalize(
    ctx_opt: ?*t.Ctx,
    out_blob_opt: ?*?[*]const u8,
    out_len_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse {
        t.logError(s_tag, "ctx is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const out_blob = out_blob_opt orelse {
        t.logError(s_tag, "out_blob is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const out_len = out_len_opt orelse {
        t.logError(s_tag, "out_len is NULL");
        return t.k_ra8_err_null_ptr;
    };
    if (ctx.failed) {
        t.logError(s_tag, "finalize after a builder overflow");
        return t.k_ra8_err_no_mem;
    }
    const lay = computeLayout(ctx) orelse return t.k_ra8_err_invalid_size;
    if (lay.total > ctx.buf.out_cap) return t.k_ra8_err_invalid_size;

    const out_buf = ctx.buf.out orelse return t.k_ra8_err_null_ptr;
    var sink = MemorySink{ .data = out_buf, .cap = ctx.buf.out_cap };
    var len: u32 = 0;
    const err = fw_rabook_finalize_stream(ctx, null, null, memoryWrite, &sink, null, 0, &len);
    if (err != t.k_ra8_ok) return err;

    out_blob.* = out_buf;
    out_len.* = len;
    return t.k_ra8_ok;
}

test "fw_rabook_finalize: rejects null args and failed builder context" {
    const testing = std.testing;
    var blob: ?[*]const u8 = null;
    var out_len: u32 = 0;
    try testing.expectEqual(t.k_ra8_err_null_ptr, fw_rabook_finalize(null, &blob, &out_len));

    var failed_ctx: t.Ctx = .{ .failed = true };
    try testing.expectEqual(t.k_ra8_err_no_mem, fw_rabook_finalize(&failed_ctx, &blob, &out_len));
}

test "fw_rabook_finalize: emits valid RABOOK1 magic header and version into output buffer" {
    const testing = std.testing;
    const compile = @import("rabook_compile.zig");
    var nodes: [4]t.BookNode = undefined;
    var attrs: [4]t.BookAttr = undefined;
    var chapters: [2]t.BookChapter = undefined;
    var styles: [2]t.BookStylesheet = undefined;
    var images: [2]t.BookImage = undefined;
    var strings: [64]u8 = undefined;
    var img_pool: [8]u8 = undefined;
    var out_buf: [512]u8 = undefined;
    const bufs = t.Buffers{
        .nodes = &nodes,
        .node_cap = nodes.len,
        .attrs = &attrs,
        .attr_cap = attrs.len,
        .chapters = &chapters,
        .chapter_cap = chapters.len,
        .stylesheets = &styles,
        .stylesheet_cap = styles.len,
        .images = &images,
        .image_cap = images.len,
        .string_pool = &strings,
        .string_cap = strings.len,
        .image_pool = &img_pool,
        .image_pool_cap = img_pool.len,
        .out = &out_buf,
        .out_cap = out_buf.len,
    };
    var ctx: t.Ctx = .{};
    try testing.expectEqual(t.k_ra8_ok, compile.rabook_compile_init(&ctx, &bufs));
    const root = compile.fw_rabook_add_element(&ctx, compile.fw_rabook_intern(&ctx, "body"), null, 0);
    try testing.expectEqual(t.k_ra8_ok, compile.fw_rabook_add_chapter(&ctx, compile.fw_rabook_intern(&ctx, "T"), compile.fw_rabook_intern(&ctx, "t.xhtml"), root));

    var blob: ?[*]const u8 = null;
    var out_len: u32 = 0;
    try testing.expectEqual(t.k_ra8_ok, fw_rabook_finalize(&ctx, &blob, &out_len));
    try testing.expect(blob != null);
    try testing.expect(out_len >= t.k_book_sizeof_header);
    try testing.expectEqualStrings("RABOOK1\x00", blob.?[0..8]);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RABOOK1 builder implementation (see `rabook_compile.h`). Zero-heap arena
//! builder that appends into caller-provided buffers and latches capacity
//! overflow via a sticky `failed` flag.

const std = @import("std");
const t = @import("rabook_types");

const s_tag: [*:0]const u8 = "rabook_compile";

fn checkBufferMembers(buf: ?*const t.Buffers) t.ra8_err_t {
    const b = buf orelse {
        t.logError(s_tag, "buf is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const checks = [_]struct { present: bool, name: [*:0]const u8 }{
        .{ .present = b.chapters != null, .name = "buf->chapters" },
        .{ .present = b.nodes != null, .name = "buf->nodes" },
        .{ .present = b.attrs != null, .name = "buf->attrs" },
        .{ .present = b.stylesheets != null, .name = "buf->stylesheets" },
        .{ .present = b.images != null, .name = "buf->images" },
        .{ .present = b.string_pool != null, .name = "buf->string_pool" },
        .{ .present = b.image_pool != null, .name = "buf->image_pool" },
        .{ .present = b.out != null, .name = "buf->out" },
    };
    for (checks) |c| {
        if (!c.present) {
            t.logError(s_tag, c.name);
            return t.k_ra8_err_null_ptr;
        }
    }
    return t.k_ra8_ok;
}

fn appendAttrs(ctx: *t.Ctx, attrs: [*]const t.BookAttr, attr_count: u16) u32 {
    if (attr_count == 0) return t.k_book_nil;
    const dst = ctx.buf.attrs orelse return t.k_book_nil;
    const first_attr = ctx.attr_count;
    for (0..attr_count) |i| {
        dst[ctx.attr_count] = attrs[i];
        ctx.attr_count += 1;
    }
    return first_attr;
}

fn appendImageDescriptor(
    ctx: *t.Ctx,
    id_off: u32,
    width: u16,
    height: u16,
    format: u8,
    pixel_format: u8,
    data_off: u32,
    data_size: u32,
) u32 {
    const images = ctx.buf.images orelse return t.k_book_nil;
    const idx = ctx.image_count;
    images[idx] = .{
        .id_off = id_off,
        .width = width,
        .height = height,
        .format = format,
        .pixel_format = pixel_format,
        .reserved2 = 0,
        .data_off = data_off,
        .data_size = data_size,
        .raw_size = data_size,
    };
    ctx.image_count += 1;
    return idx;
}

/// Initialise a RABOOK1 builder context over caller-owned arenas.
pub fn rabook_compile_init(ctx_opt: ?*t.Ctx, buf_opt: ?*const t.Buffers) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse {
        t.logError(s_tag, "ctx is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const buf_err = checkBufferMembers(buf_opt);
    if (buf_err != t.k_ra8_ok) return buf_err;

    ctx.* = .{
        .buf = buf_opt.?.*,
        .cover_image_index = t.k_book_nil,
    };
    // Reserve offset 0 for "" to match desktop StringPool.__init__.
    _ = fw_rabook_intern(ctx, "");
    return t.k_ra8_ok;
}

/// Intern or deduplicate a NUL-terminated string in the builder string pool.
pub fn fw_rabook_intern(ctx_opt: ?*t.Ctx, str_opt: ?[*:0]const u8) callconv(.c) u32 {
    const ctx = ctx_opt orelse return t.k_book_nil;
    const str_ptr = str_opt orelse {
        ctx.failed = true;
        return t.k_book_nil;
    };
    if (ctx.failed) return t.k_book_nil;
    const pool = ctx.buf.string_pool orelse {
        ctx.failed = true;
        return t.k_book_nil;
    };

    const str = std.mem.span(str_ptr);
    var scan: u32 = 0;
    while (scan < ctx.string_size) {
        const cand_ptr: [*:0]const u8 = @ptrCast(pool + scan);
        const cand = std.mem.span(cand_ptr);
        if (std.mem.eql(u8, cand, str)) return scan;
        scan += @as(u32, @intCast(cand.len)) + 1;
    }

    if (str.len > std.math.maxInt(u32) - 1) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    const need: u32 = @as(u32, @intCast(str.len)) + 1;
    if (ctx.string_size > ctx.buf.string_cap or need > (ctx.buf.string_cap - ctx.string_size)) {
        ctx.failed = true;
        return t.k_book_nil;
    }

    const off = ctx.string_size;
    if (str.len > 0) {
        @memcpy(pool[off .. off + str.len], str);
    }
    pool[off + str.len] = 0;
    ctx.string_size += need;
    return off;
}

/// Append an element node with optional contiguous attribute records.
pub fn fw_rabook_add_element(
    ctx_opt: ?*t.Ctx,
    name_off: u32,
    attrs_opt: ?[*]const t.BookAttr,
    attr_count: u16,
) callconv(.c) u32 {
    const ctx = ctx_opt orelse return t.k_book_nil;
    if (ctx.failed) return t.k_book_nil;
    if (attr_count != 0 and attrs_opt == null) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    if (ctx.node_count >= ctx.buf.node_cap) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    if (ctx.attr_count > ctx.buf.attr_cap or @as(u32, attr_count) > (ctx.buf.attr_cap - ctx.attr_count)) {
        ctx.failed = true;
        return t.k_book_nil;
    }

    const first_attr = if (attr_count != 0) appendAttrs(ctx, attrs_opt.?, attr_count) else t.k_book_nil;
    const nodes = ctx.buf.nodes orelse {
        ctx.failed = true;
        return t.k_book_nil;
    };
    const idx = ctx.node_count;
    nodes[idx] = .{
        .kind = t.k_book_node_element,
        .reserved = 0,
        .attr_count = attr_count,
        .name_off = name_off,
        .text_off = 0,
        .first_attr = first_attr,
        .first_child = t.k_book_nil,
        .next_sibling = t.k_book_nil,
    };
    ctx.node_count += 1;
    return idx;
}

/// Append a text leaf node referencing an interned string offset.
pub fn fw_rabook_add_text(ctx_opt: ?*t.Ctx, text_off: u32) callconv(.c) u32 {
    const ctx = ctx_opt orelse return t.k_book_nil;
    if (ctx.failed) return t.k_book_nil;
    if (ctx.node_count >= ctx.buf.node_cap) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    const nodes = ctx.buf.nodes orelse {
        ctx.failed = true;
        return t.k_book_nil;
    };
    const idx = ctx.node_count;
    nodes[idx] = .{
        .kind = t.k_book_node_text,
        .reserved = 0,
        .attr_count = 0,
        .name_off = 0,
        .text_off = text_off,
        .first_attr = t.k_book_nil,
        .first_child = t.k_book_nil,
        .next_sibling = t.k_book_nil,
    };
    ctx.node_count += 1;
    return idx;
}

/// Link `child` as `parent`'s `first_child`.
pub fn fw_rabook_link_child(ctx_opt: ?*t.Ctx, parent: u32, child: u32) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse {
        t.logError(s_tag, "ctx is NULL");
        return t.k_ra8_err_null_ptr;
    };
    if (parent >= ctx.node_count) {
        t.logError(s_tag, "link_child parent out of range");
        return t.k_ra8_err_invalid_arg;
    }
    if (child >= ctx.node_count) {
        t.logError(s_tag, "link_child child out of range");
        return t.k_ra8_err_invalid_arg;
    }
    ctx.buf.nodes.?[parent].first_child = child;
    return t.k_ra8_ok;
}

/// Link `next_sibling` as `previous_node`'s `next_sibling`.
pub fn fw_rabook_link_sibling(
    ctx_opt: ?*t.Ctx,
    previous_node: u32,
    next_sibling: u32,
) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse {
        t.logError(s_tag, "ctx is NULL");
        return t.k_ra8_err_null_ptr;
    };
    if (previous_node >= ctx.node_count) {
        t.logError(s_tag, "link_sibling node out of range");
        return t.k_ra8_err_invalid_arg;
    }
    if (next_sibling >= ctx.node_count) {
        t.logError(s_tag, "link_sibling sibling out of range");
        return t.k_ra8_err_invalid_arg;
    }
    ctx.buf.nodes.?[previous_node].next_sibling = next_sibling;
    return t.k_ra8_ok;
}

/// Append a chapter descriptor pointing at its root DOM node.
pub fn fw_rabook_add_chapter(
    ctx_opt: ?*t.Ctx,
    title_off: u32,
    href_off: u32,
    root_node: u32,
) callconv(.c) u32 {
    const ctx = ctx_opt orelse return t.k_book_nil;
    if (ctx.failed) return t.k_book_nil;
    if (ctx.chapter_count >= ctx.buf.chapter_cap) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    const chapters = ctx.buf.chapters orelse {
        ctx.failed = true;
        return t.k_book_nil;
    };
    const idx = ctx.chapter_count;
    chapters[idx] = .{
        .title_off = title_off,
        .href_off = href_off,
        .root_node = root_node,
    };
    ctx.chapter_count += 1;
    return idx;
}

/// Append an image descriptor and copy its payload into `buf.image_pool`.
pub fn fw_rabook_add_image(
    ctx_opt: ?*t.Ctx,
    id_off: u32,
    width: u16,
    height: u16,
    format: u8,
    pixel_format: u8,
    data_opt: ?[*]const u8,
    data_size: u32,
) callconv(.c) u32 {
    const ctx = ctx_opt orelse return t.k_book_nil;
    if (ctx.failed) return t.k_book_nil;
    if (data_size != 0) {
        if (ctx.image_pool_mode == t.k_rabook_pool_external or data_opt == null) {
            ctx.failed = true;
            return t.k_book_nil;
        }
    }
    if (ctx.image_count >= ctx.buf.image_cap) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    if (ctx.image_pool_size > ctx.buf.image_pool_cap or data_size > (ctx.buf.image_pool_cap - ctx.image_pool_size)) {
        ctx.failed = true;
        return t.k_book_nil;
    }

    const data_off = ctx.image_pool_size;
    if (data_size != 0) {
        const pool = ctx.buf.image_pool orelse {
            ctx.failed = true;
            return t.k_book_nil;
        };
        ctx.image_pool_mode = t.k_rabook_pool_internal;
        @memcpy(pool[data_off .. data_off + data_size], data_opt.?[0..data_size]);
        ctx.image_pool_size += data_size;
    }

    return appendImageDescriptor(ctx, id_off, width, height, format, pixel_format, data_off, data_size);
}

/// Reserve an external image-pool span and append its image descriptor.
pub fn fw_rabook_add_image_external(
    ctx_opt: ?*t.Ctx,
    id_off: u32,
    width: u16,
    height: u16,
    format: u8,
    pixel_format: u8,
    data_size: u32,
    out_data_off_opt: ?*u32,
) callconv(.c) u32 {
    const ctx = ctx_opt orelse return t.k_book_nil;
    const out_data_off = out_data_off_opt orelse {
        ctx.failed = true;
        return t.k_book_nil;
    };
    if (ctx.failed) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    if (data_size != 0 and ctx.image_pool_mode == t.k_rabook_pool_internal) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    if (ctx.image_count >= ctx.buf.image_cap) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    if (data_size > (std.math.maxInt(u32) - ctx.image_pool_size)) {
        ctx.failed = true;
        return t.k_book_nil;
    }

    const data_off = ctx.image_pool_size;
    if (data_size != 0) {
        ctx.image_pool_mode = t.k_rabook_pool_external;
        ctx.image_pool_size += data_size;
    }
    out_data_off.* = data_off;
    return appendImageDescriptor(ctx, id_off, width, height, format, pixel_format, data_off, data_size);
}

/// Append a stylesheet record.
pub fn fw_rabook_add_stylesheet(
    ctx_opt: ?*t.Ctx,
    source_off: u32,
    scope_chapter: u32,
) callconv(.c) u32 {
    const ctx = ctx_opt orelse return t.k_book_nil;
    if (ctx.failed) return t.k_book_nil;
    if (ctx.stylesheet_count >= ctx.buf.stylesheet_cap) {
        ctx.failed = true;
        return t.k_book_nil;
    }
    const sheets = ctx.buf.stylesheets orelse {
        ctx.failed = true;
        return t.k_book_nil;
    };
    const idx = ctx.stylesheet_count;
    sheets[idx] = .{
        .source_off = source_off,
        .scope_chapter = scope_chapter,
    };
    ctx.stylesheet_count += 1;
    return idx;
}

/// Record header metadata string offsets and cover image index.
pub fn fw_rabook_set_metadata(
    ctx_opt: ?*t.Ctx,
    title_off: u32,
    author_off: u32,
    language_off: u32,
    identifier_off: u32,
    cover_image_index: u32,
) callconv(.c) t.ra8_err_t {
    const ctx = ctx_opt orelse {
        t.logError(s_tag, "ctx is NULL");
        return t.k_ra8_err_null_ptr;
    };
    if (ctx.failed) {
        t.logError(s_tag, "set_metadata after a builder overflow");
        return t.k_ra8_err_no_mem;
    }
    ctx.title_off = title_off;
    ctx.author_off = author_off;
    ctx.language_off = language_off;
    ctx.identifier_off = identifier_off;
    ctx.cover_image_index = cover_image_index;
    return t.k_ra8_ok;
}

test "rabook_compile: init, string interning dedup, and sticky overflow latch" {
    const testing = std.testing;
    var nodes: [4]t.BookNode = undefined;
    var attrs: [4]t.BookAttr = undefined;
    var chapters: [2]t.BookChapter = undefined;
    var styles: [2]t.BookStylesheet = undefined;
    var images: [2]t.BookImage = undefined;
    var strings: [16]u8 = undefined;
    var img_pool: [8]u8 = undefined;
    var out_buf: [256]u8 = undefined;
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
    try testing.expectEqual(t.k_ra8_err_null_ptr, rabook_compile_init(null, &bufs));
    try testing.expectEqual(t.k_ra8_ok, rabook_compile_init(&ctx, &bufs));
    try testing.expectEqual(@as(u32, 0), fw_rabook_intern(&ctx, ""));

    const off1 = fw_rabook_intern(&ctx, "hello");
    const off2 = fw_rabook_intern(&ctx, "hello");
    try testing.expect(off1 > 0);
    try testing.expectEqual(off1, off2);

    // Exhaust 16-byte string arena and verify sticky failed latch.
    _ = fw_rabook_intern(&ctx, "0123456789abcdef");
    try testing.expect(ctx.failed);
}

test "rabook_compile: element, text, child/sibling links, and chapter registration" {
    const testing = std.testing;
    var nodes: [8]t.BookNode = undefined;
    var attrs: [4]t.BookAttr = undefined;
    var chapters: [2]t.BookChapter = undefined;
    var styles: [2]t.BookStylesheet = undefined;
    var images: [2]t.BookImage = undefined;
    var strings: [64]u8 = undefined;
    var img_pool: [8]u8 = undefined;
    var out_buf: [256]u8 = undefined;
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
    try testing.expectEqual(t.k_ra8_ok, rabook_compile_init(&ctx, &bufs));
    const p_tag = fw_rabook_intern(&ctx, "p");
    const txt_off = fw_rabook_intern(&ctx, "hi");
    const root = fw_rabook_add_element(&ctx, p_tag, null, 0);
    const child = fw_rabook_add_text(&ctx, txt_off);
    try testing.expectEqual(t.k_ra8_ok, fw_rabook_link_child(&ctx, root, child));
    try testing.expectEqual(child, nodes[root].first_child);
    try testing.expectEqual(t.k_ra8_ok, fw_rabook_add_chapter(&ctx, fw_rabook_intern(&ctx, "Ch1"), fw_rabook_intern(&ctx, "c1.xhtml"), root));
    try testing.expectEqual(@as(u32, 1), ctx.chapter_count);
}

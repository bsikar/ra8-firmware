//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Strict callback-driven validation of a RABOOK1 flat blob (RA8FW-1248).
//! Ported 1:1 from apps/shared_libs/fw_book/src/book_stream.c, deleted in the
//! same commit: the canonical wire-header and string-envelope passes come
//! from the wire module, and this file coordinates every semantic table
//! pass (metadata, chapters, DOM nodes and their forward links, attributes,
//! stylesheets, images and pool tiling) plus the body CRC, all through the
//! bounded caller scratch. Validation neither maps the source nor
//! allocates memory.
//!
//! The five C ABI symbols (book_validate_stream_strict and the four
//! `priv_book_stream_validate_*` seams are exported from `libfw_book.a` for
//! host test suites and `book_chunked_validate.zig`.

const std = @import("std");
pub const wire = @import("book_stream_wire.zig");
pub const book = @import("book.zig");

// ---- ra8_err_t (libs/fw_core/inc/ra8_err.h, enum : uint16_t) --------------
const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
const k_ra8_err_invalid_size: ra8_err_t = 0x105;
const k_ra8_err_range_check_failed: ra8_err_t = 0x503;
const k_ra8_err_null_ptr: ra8_err_t = 0x504;

/// Byte length of one record (inc/book.h) and the fixed 100-byte header.
const k_book_sizeof_header: u32 = 100;
const k_book_sizeof_chapter: u32 = 12;
const k_book_sizeof_node: u32 = 24;
const k_book_sizeof_attr: u32 = 8;
const k_book_sizeof_stylesheet: u32 = 8;
const k_book_sizeof_image: u32 = 24;

/// Absent index / "applies to all chapters" (inc/book.h).
const k_book_nil: u32 = 0xFFFFFFFF;
const k_book_node_element: u8 = 0;
const k_book_node_text: u8 = 1;
const k_book_image_gray4: u8 = 0;
const k_book_image_svg: u8 = 1;
const k_book_pixfmt_gray4: u8 = 0;
const k_book_pixfmt_gray8: u8 = 1;

/// Wire offsets inside a 24-byte DOM node record
/// (src/book_stream_internal.h).
const k_stream_node_kind: usize = 0;
const k_stream_node_reserved: usize = 1;
const k_stream_node_attr_count: usize = 2;
const k_stream_node_name: usize = 4;
const k_stream_node_text: usize = 8;
const k_stream_node_first_attr: usize = 12;
const k_stream_node_first_child: usize = 16;
const k_stream_node_next_sibling: usize = 20;

/// Wire offsets inside a 24-byte image descriptor
/// (src/book_stream_internal.h).
const k_stream_image_id: usize = 0;
const k_stream_image_width: usize = 4;
const k_stream_image_height: usize = 6;
const k_stream_image_format: usize = 8;
const k_stream_image_pixfmt: usize = 9;
const k_stream_image_reserved: usize = 10;
const k_stream_image_data_off: usize = 12;
const k_stream_image_data_size: usize = 16;
const k_stream_image_raw_size: usize = 20;

const BookHeader = wire.BookHeader;
const StreamValidate = wire.StreamValidate;

/// `ra8_vsource_read_fn` (libs/fw_mem/inc/ra8_vsource.h): the exact-read
/// seam the strict validator streams through.
const VsourceReadFn = *const fn (?*anyopaque, u64, [*]u8, u32) callconv(.c) ra8_err_t;

/// The shared incremental CRC-32/ISO-HDLC from book.c, which stays C as the
/// shared header parser (inc/book.h pins the 0xCBF43926 check value).
/// Decode one little-endian 16-bit field from two bytes.
fn le16(raw: []const u8) u16 {
    return @as(u16, raw[0]) | (@as(u16, raw[1]) << 8);
}

/// Decode one little-endian 32-bit field from four bytes.
fn le32(raw: []const u8) u32 {
    return @as(u32, raw[0]) | (@as(u32, raw[1]) << 8) |
        (@as(u32, raw[2]) << 16) | (@as(u32, raw[3]) << 24);
}

/// Validate the four metadata strings and optional cover index: every
/// metadata string boundary, and any non-nil cover reference must select
/// an existing image descriptor.
pub fn priv_book_stream_validate_metadata(
    ctx: *const StreamValidate,
) callconv(.c) ra8_err_t {
    const refs = [4]u32{
        ctx.hdr.title_off,
        ctx.hdr.author_off,
        ctx.hdr.language_off,
        ctx.hdr.identifier_off,
    };
    for (refs) |ref| {
        const err = wire.priv_book_stream_string_ref(ctx, ref);
        if (err != k_ra8_ok) {
            return err;
        }
    }
    if ((ctx.hdr.cover_image_index != k_book_nil) and
        (ctx.hdr.cover_image_index >= ctx.hdr.image_count))
    {
        return k_ra8_err_invalid_arg;
    }
    return k_ra8_ok;
}

/// Validate every chapter string and root-node index: canonical title/id
/// strings, an element root with no sibling, and unique ownership of every
/// chapter root in the scratch bitset.
fn validateChapters(ctx: *const StreamValidate) ra8_err_t {
    var rec: [k_book_sizeof_chapter]u8 = @splat(0);
    var i: u32 = 0;
    while (i < ctx.hdr.chapter_count) : (i += 1) {
        const off = @as(u64, ctx.hdr.chapter_off) +
            (@as(u64, i) * @as(u64, k_book_sizeof_chapter));
        var err = wire.priv_book_stream_read(ctx, off, &rec, k_book_sizeof_chapter);
        if (err != k_ra8_ok) {
            return err;
        }
        err = wire.priv_book_stream_string_ref(ctx, le32(rec[0..4]));
        if (err == k_ra8_ok) {
            err = wire.priv_book_stream_nonempty_string_ref(ctx, le32(rec[4..8]));
        }
        const root = le32(rec[8..12]);
        if ((err == k_ra8_ok) and (root >= ctx.hdr.node_count)) {
            err = k_ra8_err_invalid_arg;
        }
        if (err == k_ra8_ok) {
            var node: [k_book_sizeof_node]u8 = @splat(0);
            err = wire.priv_book_stream_read(
                ctx,
                @as(u64, ctx.hdr.node_off) +
                    (@as(u64, root) * @as(u64, k_book_sizeof_node)),
                &node,
                k_book_sizeof_node,
            );
            if ((err == k_ra8_ok) and
                ((node[k_stream_node_kind] != k_book_node_element) or
                    (le32(node[k_stream_node_next_sibling..][0..4]) != k_book_nil)))
            {
                err = k_ra8_err_invalid_arg;
            }
        }
        if (err == k_ra8_ok) {
            const byte = root / 8;
            const mask = @as(u8, 1) << @intCast(root % 8);
            if ((ctx.scratch.?[byte] & mask) != 0) {
                err = k_ra8_err_invalid_arg;
            } else {
                ctx.scratch.?[byte] |= mask;
            }
        }
        if (err != k_ra8_ok) {
            return err;
        }
    }
    return k_ra8_ok;
}

/// Validate one optional forward node link: nil is absent, and otherwise
/// the target must be both in range and greater than the owner, which
/// excludes cycles.
fn forwardLink(link: u32, current: u32, count: u32) ra8_err_t {
    if (link == k_book_nil) {
        return k_ra8_ok;
    }
    if ((link <= current) or (link >= count)) {
        return k_ra8_err_invalid_arg;
    }
    return k_ra8_ok;
}

/// Record one unique incoming node reference in the caller bitset: validate
/// forward-link geometry before testing and setting the corresponding
/// ownership bit; duplicate parents fail closed.
fn markForwardLink(ctx: *const StreamValidate, link: u32, current: u32) ra8_err_t {
    const err = forwardLink(link, current, ctx.hdr.node_count);
    if ((err != k_ra8_ok) or (link == k_book_nil)) {
        return err;
    }
    const byte = link / 8;
    const mask = @as(u8, 1) << @intCast(link % 8);
    if ((ctx.scratch.?[byte] & mask) != 0) {
        return k_ra8_err_invalid_arg;
    }
    ctx.scratch.?[byte] |= mask;
    return k_ra8_ok;
}

/// Validate one element node and advance canonical attribute ownership:
/// element-only fields, a non-empty name, and either no attributes or the
/// exact next contiguous attribute-table span.
pub fn priv_book_stream_validate_element(
    ctx: *const StreamValidate,
    rec: [*]const u8,
    attr_cursor: *u32,
) callconv(.c) ra8_err_t {
    if (le32(rec[k_stream_node_text..][0..4]) != 0) {
        return k_ra8_err_invalid_arg;
    }
    const err = wire.priv_book_stream_nonempty_string_ref(
        ctx,
        le32(rec[k_stream_node_name..][0..4]),
    );
    if (err != k_ra8_ok) {
        return err;
    }
    const first = le32(rec[k_stream_node_first_attr..][0..4]);
    const count = le16(rec[k_stream_node_attr_count..][0..2]);
    if (count == 0) {
        return if (first == k_book_nil) k_ra8_ok else k_ra8_err_invalid_arg;
    }
    if ((first != attr_cursor.*) or (count > (ctx.hdr.attr_count - attr_cursor.*))) {
        return k_ra8_err_invalid_arg;
    }
    attr_cursor.* += count;
    return k_ra8_ok;
}

/// Validate one text-node invariant set: reject element-only fields on text
/// records, then validate the text string boundary through the shared
/// string-pool contract.
pub fn priv_book_stream_validate_text(
    ctx: *const StreamValidate,
    rec: [*]const u8,
) callconv(.c) ra8_err_t {
    if ((le16(rec[k_stream_node_attr_count..][0..2]) != 0) or
        (le32(rec[k_stream_node_name..][0..4]) != 0) or
        (le32(rec[k_stream_node_first_attr..][0..4]) != k_book_nil) or
        (le32(rec[k_stream_node_first_child..][0..4]) != k_book_nil))
    {
        return k_ra8_err_invalid_arg;
    }
    return wire.priv_book_stream_string_ref(ctx, le32(rec[k_stream_node_text..][0..4]));
}

/// Validate one node record's fields and mark its forward links: dispatch
/// to the kind-specific validator (element or text), then mark the node's
/// child and sibling links so the ownership-coverage pass can prove every
/// node was reached exactly once.
fn validateOneNode(
    ctx: *const StreamValidate,
    rec: []const u8,
    attr_cursor: *u32,
    index: u32,
) ra8_err_t {
    var err = if (rec[k_stream_node_kind] == k_book_node_element)
        priv_book_stream_validate_element(ctx, rec.ptr, attr_cursor)
    else if (rec[k_stream_node_kind] == k_book_node_text)
        priv_book_stream_validate_text(ctx, rec.ptr)
    else
        k_ra8_err_invalid_arg;
    if (err == k_ra8_ok) {
        err = markForwardLink(ctx, le32(rec[k_stream_node_first_child..][0..4]), index);
    }
    if (err == k_ra8_ok) {
        err = markForwardLink(ctx, le32(rec[k_stream_node_next_sibling..][0..4]), index);
    }
    return err;
}

/// Validate every DOM node and exact attribute ownership: walk nodes once,
/// validate kind-specific fields, mark unique forward edges, and finally
/// require every node and attribute owned. Forward links make cycles
/// impossible without recursion or a visited set.
fn validateNodes(ctx: *const StreamValidate) ra8_err_t {
    var rec: [k_book_sizeof_node]u8 = @splat(0);
    var attr_cursor: u32 = 0;
    var i: u32 = 0;
    while (i < ctx.hdr.node_count) : (i += 1) {
        const off = @as(u64, ctx.hdr.node_off) +
            (@as(u64, i) * @as(u64, k_book_sizeof_node));
        var err = wire.priv_book_stream_read(ctx, off, &rec, k_book_sizeof_node);
        if (err != k_ra8_ok) {
            return err;
        }
        if (rec[k_stream_node_reserved] != 0) {
            return k_ra8_err_invalid_arg;
        }
        err = validateOneNode(ctx, &rec, &attr_cursor, i);
        if (err != k_ra8_ok) {
            return err;
        }
    }
    if (attr_cursor != ctx.hdr.attr_count) {
        return k_ra8_err_invalid_arg;
    }
    i = 0;
    while (i < ctx.hdr.node_count) : (i += 1) {
        const mask = @as(u8, 1) << @intCast(i % 8);
        if ((ctx.scratch.?[i / 8] & mask) == 0) {
            return k_ra8_err_invalid_arg;
        }
    }
    return k_ra8_ok;
}

/// Validate every attribute name/value string reference: each fixed-size
/// attribute record carries a non-empty name and an empty or non-empty
/// value at a valid boundary.
fn validateAttrs(ctx: *const StreamValidate) ra8_err_t {
    var rec: [k_book_sizeof_attr]u8 = @splat(0);
    var i: u32 = 0;
    while (i < ctx.hdr.attr_count) : (i += 1) {
        var err = wire.priv_book_stream_read(
            ctx,
            @as(u64, ctx.hdr.attr_off) + (@as(u64, i) * @as(u64, k_book_sizeof_attr)),
            &rec,
            k_book_sizeof_attr,
        );
        if (err == k_ra8_ok) {
            err = wire.priv_book_stream_nonempty_string_ref(ctx, le32(rec[0..4]));
        }
        if (err == k_ra8_ok) {
            err = wire.priv_book_stream_string_ref(ctx, le32(rec[4..8]));
        }
        if (err != k_ra8_ok) {
            return err;
        }
    }
    return k_ra8_ok;
}

/// Validate every stylesheet source and scope: each stylesheet source
/// string, with only nil or an existing chapter index as its optional
/// scope.
pub fn priv_book_stream_validate_styles(
    ctx: *const StreamValidate,
) callconv(.c) ra8_err_t {
    var rec: [k_book_sizeof_stylesheet]u8 = @splat(0);
    var i: u32 = 0;
    while (i < ctx.hdr.stylesheet_count) : (i += 1) {
        var err = wire.priv_book_stream_read(
            ctx,
            @as(u64, ctx.hdr.stylesheet_off) +
                (@as(u64, i) * @as(u64, k_book_sizeof_stylesheet)),
            &rec,
            k_book_sizeof_stylesheet,
        );
        if (err == k_ra8_ok) {
            err = wire.priv_book_stream_string_ref(ctx, le32(rec[0..4]));
        }
        const scope = le32(rec[4..8]);
        if ((err == k_ra8_ok) and (scope != k_book_nil) and
            (scope >= ctx.hdr.chapter_count))
        {
            err = k_ra8_err_invalid_arg;
        }
        if (err != k_ra8_ok) {
            return err;
        }
    }
    return k_ra8_ok;
}

/// Validate one raster image's dimensions, depth, and exact byte count:
/// non-zero dimensions, a supported gray depth, and exact packed-pixel
/// data and raw lengths computed with 64-bit arithmetic.
fn validateRaster(rec: []const u8) ra8_err_t {
    const width: u32 = le16(rec[k_stream_image_width..][0..2]);
    const height: u32 = le16(rec[k_stream_image_height..][0..2]);
    const pixfmt = rec[k_stream_image_pixfmt];
    if ((width == 0) or (height == 0) or
        ((pixfmt != k_book_pixfmt_gray4) and (pixfmt != k_book_pixfmt_gray8)))
    {
        return k_ra8_err_invalid_arg;
    }
    const pixels = @as(u64, width) * @as(u64, height);
    const expect = if (pixfmt == k_book_pixfmt_gray4) ((pixels + 1) / 2) else pixels;
    // mcdc-deactivated: validateRaster overflow backstop; width and height
    // are decoded from 16-bit wire fields, so `pixels` is at most
    // 65535*65535 == 0xFFFE0001 and `expect` (pixels, or half of it for
    // gray4) can never exceed UINT32_MAX -- the first condition is provably
    // constant-false and no input can flip it.
    if ((expect > std.math.maxInt(u32)) or
        (@as(u64, le32(rec[k_stream_image_data_size..][0..4])) != expect) or
        (@as(u64, le32(rec[k_stream_image_raw_size..][0..4])) != expect))
    {
        return k_ra8_err_invalid_size;
    }
    return k_ra8_ok;
}

/// Validate one SVG image's zero extent/depth and raw-storage length:
/// the SVG sentinel geometry, plus a non-empty stored source whose encoded
/// and raw byte lengths are identical.
fn validateSvg(rec: []const u8) ra8_err_t {
    if ((le16(rec[k_stream_image_width..][0..2]) != 0) or
        (le16(rec[k_stream_image_height..][0..2]) != 0) or
        (rec[k_stream_image_pixfmt] != k_book_pixfmt_gray4))
    {
        return k_ra8_err_invalid_arg;
    }
    const data_size = le32(rec[k_stream_image_data_size..][0..4]);
    return if ((data_size != 0) and
        (data_size == le32(rec[k_stream_image_raw_size..][0..4])))
        k_ra8_ok
    else
        k_ra8_err_invalid_arg;
}

/// Validate every image descriptor and exact gap-free pool tiling: IDs and
/// format semantics first, then a pool cursor that rejects gaps, overlap,
/// and trailing unowned image bytes.
fn validateImages(ctx: *const StreamValidate) ra8_err_t {
    var rec: [k_book_sizeof_image]u8 = @splat(0);
    var pool_cursor: u32 = 0;
    var i: u32 = 0;
    while (i < ctx.hdr.image_count) : (i += 1) {
        var err = wire.priv_book_stream_read(
            ctx,
            @as(u64, ctx.hdr.image_off) + (@as(u64, i) * @as(u64, k_book_sizeof_image)),
            &rec,
            k_book_sizeof_image,
        );
        if (err == k_ra8_ok) {
            err = wire.priv_book_stream_nonempty_string_ref(
                ctx,
                le32(rec[k_stream_image_id..][0..4]),
            );
        }
        if ((err == k_ra8_ok) and (le16(rec[k_stream_image_reserved..][0..2]) != 0)) {
            err = k_ra8_err_invalid_arg;
        }
        if (err == k_ra8_ok) {
            if (rec[k_stream_image_format] == k_book_image_gray4) {
                err = validateRaster(&rec);
            } else if (rec[k_stream_image_format] == k_book_image_svg) {
                err = validateSvg(&rec);
            } else {
                err = k_ra8_err_invalid_arg;
            }
        }
        const data_off = le32(rec[k_stream_image_data_off..][0..4]);
        const data_size = le32(rec[k_stream_image_data_size..][0..4]);
        if ((err == k_ra8_ok) and
            ((data_off != pool_cursor) or
                (data_size > (ctx.hdr.image_pool_size - pool_cursor))))
        {
            err = k_ra8_err_invalid_size;
        }
        if (err != k_ra8_ok) {
            return err;
        }
        pool_cursor += data_size;
    }
    return if (pool_cursor == ctx.hdr.image_pool_size) k_ra8_ok else k_ra8_err_invalid_size;
}

/// Hash every body byte through the caller transfer buffer: read the body
/// in scratch-sized exact spans and extend the shared CRC convention
/// without retaining the complete source.
fn validateCrc(ctx: *const StreamValidate) ra8_err_t {
    var at: u64 = k_book_sizeof_header;
    var crc: u32 = 0;
    while (at < ctx.hdr.total_size) {
        const remain = @as(u64, ctx.hdr.total_size) - at;
        var span: u32 = ctx.scratch_cap;
        if (remain < @as(u64, span)) {
            span = @intCast(remain);
        }
        const err = wire.priv_book_stream_read(ctx, at, ctx.scratch.?, span);
        if (err != k_ra8_ok) {
            return err;
        }
        crc = book.priv_book_crc32_extend(crc, ctx.scratch.?, span);
        at += span;
    }
    return if (crc == ctx.hdr.crc32_val) k_ra8_ok else k_ra8_err_range_check_failed;
}

/// Run the strict passes after public argument validation: decode the
/// header, validate canonical layout and each semantic table in dependency
/// order, then verify the body CRC last. Failure returns immediately
/// without publishing an output header.
fn validateBody(ctx: *StreamValidate) ra8_err_t {
    var err = wire.priv_book_stream_read_validate_header(ctx);
    if (err == k_ra8_ok) {
        err = wire.priv_book_stream_validate_string_envelope(ctx);
    }
    if (err == k_ra8_ok) {
        err = priv_book_stream_validate_metadata(ctx);
    }
    if (err == k_ra8_ok) {
        const mark_bytes = (ctx.hdr.node_count / 8) +
            @intFromBool(ctx.hdr.node_count % 8 != 0);
        @memset(ctx.scratch.?[0..mark_bytes], 0);
    }
    if (err == k_ra8_ok) {
        err = validateChapters(ctx);
    }
    if (err == k_ra8_ok) {
        err = validateNodes(ctx);
    }
    if (err == k_ra8_ok) {
        err = validateAttrs(ctx);
    }
    if (err == k_ra8_ok) {
        err = priv_book_stream_validate_styles(ctx);
    }
    if (err == k_ra8_ok) {
        err = validateImages(ctx);
    }
    if (err == k_ra8_ok) {
        err = validateCrc(ctx);
    }
    return err;
}

/// The strict RABOOK1 validator over a flat blob: argument gates first,
/// then the full semantic pass chain over a callback-driven exact-read
/// source with the caller's bounded scratch for transfer and the DOM
/// ownership map.
pub fn book_validate_stream_strict(
    read: ?VsourceReadFn,
    read_ctx: ?*anyopaque,
    source_size: u64,
    scratch: ?[*]u8,
    scratch_cap: u32,
    out_header: ?*BookHeader,
) callconv(.c) ra8_err_t {
    const header = out_header orelse return k_ra8_err_null_ptr;
    header.* = std.mem.zeroes(BookHeader);
    const read_fn = read orelse return k_ra8_err_null_ptr;
    const scratch_ptr = scratch orelse return k_ra8_err_null_ptr;
    if ((source_size < k_book_sizeof_header) or (scratch_cap == 0)) {
        return k_ra8_err_invalid_size;
    }
    var ctx = StreamValidate{
        .read = read_fn,
        .read_ctx = read_ctx,
        .source_size = source_size,
        .scratch = scratch_ptr,
        .scratch_cap = scratch_cap,
        .hdr = std.mem.zeroes(BookHeader),
    };
    const err = validateBody(&ctx);
    if (err == k_ra8_ok) {
        header.* = ctx.hdr;
    }
    return err;
}

// --- tests ---

const test_sut = @This();

const k_stream_hdr_crc: usize = 96;

/// The shared incremental CRC-32/ISO-HDLC from book.c, which stays C; the
/// test module links no C archive, so the stub mirrors book.c's algorithm
/// (reflected 0xEDB88320, init and final XOR 0xFFFFFFFF, check value
/// 0xCBF43926 over "123456789").
// ---- Built-in-memory RABOOK1 blobs ----------------------------------------

/// The interned-string pool every blob shares: offset 0 is the empty-string
/// sentinel, offset 1 names the non-empty string "name", and offsets 6 and
/// 7 name empty strings at valid boundaries.
const k_strings = [8]u8{ 0, 'n', 'a', 'm', 'e', 0, 0, 0 };
const k_string_name: u32 = 1;
const k_string_empty_tail: u32 = 6;

const k_stream_hdr_version: usize = 8;
const k_stream_hdr_total: usize = 12;
const k_stream_hdr_flags: usize = 16;
const k_stream_hdr_title: usize = 20;
const k_stream_hdr_author: usize = 24;
const k_stream_hdr_language: usize = 28;
const k_stream_hdr_identifier: usize = 32;
const k_stream_hdr_cover: usize = 36;
const k_stream_hdr_chapter_count: usize = 40;
const k_stream_hdr_chapter_off: usize = 44;
const k_stream_hdr_node_count: usize = 48;
const k_stream_hdr_node_off: usize = 52;
const k_stream_hdr_attr_count: usize = 56;
const k_stream_hdr_attr_off: usize = 60;
const k_stream_hdr_style_count: usize = 64;
const k_stream_hdr_style_off: usize = 68;
const k_stream_hdr_image_count: usize = 72;
const k_stream_hdr_image_off: usize = 76;
const k_stream_hdr_string_off: usize = 80;
const k_stream_hdr_string_size: usize = 84;
const k_stream_hdr_pool_off: usize = 88;
const k_stream_hdr_pool_size: usize = 92;

const Blob = struct {
    bytes: [4096]u8 = @splat(0),
    len: usize = 0,

    fn put(self: *Blob, raw: []const u8) void {
        @memcpy(self.bytes[self.len..][0..raw.len], raw);
        self.len += raw.len;
    }

    fn setU8(self: *Blob, off: usize, v: u8) void {
        self.bytes[off] = v;
    }

    fn setU16(self: *Blob, off: usize, v: u16) void {
        std.mem.writeInt(u16, self.bytes[off..][0..2], v, .little);
    }

    fn setU32(self: *Blob, off: usize, v: u32) void {
        std.mem.writeInt(u32, self.bytes[off..][0..4], v, .little);
    }

    /// Recompute the body CRC after any table or metadata patch.
    fn fixCrc(self: *Blob) void {
        self.setU32(k_stream_hdr_crc, crc32(self.bytes[100..self.len]));
    }
};

fn crc32(data: []const u8) u32 {
    return test_sut.book.priv_book_crc32_extend(0, data.ptr, data.len);
}

fn chapterRec(title: u32, id: u32, root: u32) [12]u8 {
    var rec: [12]u8 = @splat(0);
    std.mem.writeInt(u32, rec[0..4], title, .little);
    std.mem.writeInt(u32, rec[4..8], id, .little);
    std.mem.writeInt(u32, rec[8..12], root, .little);
    return rec;
}

fn nodeElement(
    name: u32,
    text: u32,
    first_attr: u32,
    attr_count: u16,
    first_child: u32,
    next_sibling: u32,
) [24]u8 {
    var rec: [24]u8 = @splat(0);
    rec[0] = 0; // k_book_node_element
    rec[1] = 0;
    std.mem.writeInt(u16, rec[2..4], attr_count, .little);
    std.mem.writeInt(u32, rec[4..8], name, .little);
    std.mem.writeInt(u32, rec[8..12], text, .little);
    std.mem.writeInt(u32, rec[12..16], first_attr, .little);
    std.mem.writeInt(u32, rec[16..20], first_child, .little);
    std.mem.writeInt(u32, rec[20..24], next_sibling, .little);
    return rec;
}

fn nodeText(text: u32) [24]u8 {
    var rec: [24]u8 = @splat(0);
    rec[0] = 1; // k_book_node_text
    std.mem.writeInt(u32, rec[8..12], text, .little);
    std.mem.writeInt(u32, rec[12..16], k_book_nil, .little); // first_attr
    std.mem.writeInt(u32, rec[16..20], k_book_nil, .little); // first_child
    std.mem.writeInt(u32, rec[20..24], k_book_nil, .little); // next_sibling
    return rec;
}

fn attrRec(name: u32, value: u32) [8]u8 {
    var rec: [8]u8 = @splat(0);
    std.mem.writeInt(u32, rec[0..4], name, .little);
    std.mem.writeInt(u32, rec[4..8], value, .little);
    return rec;
}

fn styleRec(src: u32, scope: u32) [8]u8 {
    var rec: [8]u8 = @splat(0);
    std.mem.writeInt(u32, rec[0..4], src, .little);
    std.mem.writeInt(u32, rec[4..8], scope, .little);
    return rec;
}

fn rasterRec(id: u32, w: u16, h: u16, data_off: u32, data_size: u32) [24]u8 {
    var rec: [24]u8 = @splat(0);
    std.mem.writeInt(u32, rec[0..4], id, .little);
    std.mem.writeInt(u16, rec[4..6], w, .little);
    std.mem.writeInt(u16, rec[6..8], h, .little);
    rec[8] = 0; // k_book_image_gray4
    rec[9] = 0; // k_book_pixfmt_gray4
    rec[10] = 0;
    rec[11] = 0;
    std.mem.writeInt(u32, rec[12..16], data_off, .little);
    std.mem.writeInt(u32, rec[16..20], data_size, .little);
    std.mem.writeInt(u32, rec[20..24], data_size, .little);
    return rec;
}

fn svgRec(id: u32, size: u32) [24]u8 {
    var rec: [24]u8 = @splat(0);
    std.mem.writeInt(u32, rec[0..4], id, .little);
    rec[8] = 1; // k_book_image_svg
    rec[9] = 0;
    std.mem.writeInt(u32, rec[12..16], 0, .little); // data_off tiles from zero
    std.mem.writeInt(u32, rec[16..20], size, .little);
    std.mem.writeInt(u32, rec[20..24], size, .little);
    return rec;
}

/// Assemble a canonical blob: header, then the gap-free table order
/// (chapters, nodes, attrs, stylesheets, images, strings, image pool),
/// then the CRC over everything after the header.
fn buildBlob(
    title: u32,
    author: u32,
    language: u32,
    identifier: u32,
    cover: u32,
    chapters: []const [12]u8,
    nodes: []const [24]u8,
    attrs: []const [8]u8,
    styles: []const [8]u8,
    images: []const [24]u8,
    strings: []const u8,
    pool: []const u8,
    blob: *Blob,
) void {
    blob.* = .{};
    blob.len = 100; // the fixed header is zeroed but reserved up front
    @memcpy(blob.bytes[0..8], "RABOOK1\x00"); // the magic is written in place
    var cursor: usize = 100;
    const chapter_off = cursor;
    cursor += chapters.len * 12;
    const node_off = cursor;
    cursor += nodes.len * 24;
    const attr_off = cursor;
    cursor += attrs.len * 8;
    const style_off = cursor;
    cursor += styles.len * 8;
    const image_off = cursor;
    cursor += images.len * 24;
    const string_off = cursor;
    cursor += strings.len;
    const pool_off = cursor;
    cursor += pool.len;

    blob.setU32(k_stream_hdr_version, 1);
    blob.setU32(k_stream_hdr_total, @intCast(cursor));
    blob.setU32(k_stream_hdr_flags, 0);
    blob.setU32(k_stream_hdr_title, title);
    blob.setU32(k_stream_hdr_author, author);
    blob.setU32(k_stream_hdr_language, language);
    blob.setU32(k_stream_hdr_identifier, identifier);
    blob.setU32(k_stream_hdr_cover, cover);
    blob.setU32(k_stream_hdr_chapter_count, @intCast(chapters.len));
    blob.setU32(k_stream_hdr_chapter_off, @intCast(chapter_off));
    blob.setU32(k_stream_hdr_node_count, @intCast(nodes.len));
    blob.setU32(k_stream_hdr_node_off, @intCast(node_off));
    blob.setU32(k_stream_hdr_attr_count, @intCast(attrs.len));
    blob.setU32(k_stream_hdr_attr_off, @intCast(attr_off));
    blob.setU32(k_stream_hdr_style_count, @intCast(styles.len));
    blob.setU32(k_stream_hdr_style_off, @intCast(style_off));
    blob.setU32(k_stream_hdr_image_count, @intCast(images.len));
    blob.setU32(k_stream_hdr_image_off, @intCast(image_off));
    blob.setU32(k_stream_hdr_string_off, @intCast(string_off));
    blob.setU32(k_stream_hdr_string_size, @intCast(strings.len));
    blob.setU32(k_stream_hdr_pool_off, @intCast(pool_off));
    blob.setU32(k_stream_hdr_pool_size, @intCast(pool.len));
    for (chapters) |rec| blob.put(&rec);
    for (nodes) |rec| blob.put(&rec);
    for (attrs) |rec| blob.put(&rec);
    for (styles) |rec| blob.put(&rec);
    for (images) |rec| blob.put(&rec);
    blob.put(strings);
    blob.put(pool);
    blob.fixCrc();
}

/// The minimal valid book: one chapter whose root is one element node, an
/// empty string tail, and no attributes, stylesheets, or images.
fn buildMinimal(blob: *Blob) void {
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &.{},
        &.{},
        &k_strings,
        &.{},
        blob,
    );
}

fn memRead(ctx: ?*anyopaque, off: u64, dst: [*]u8, len: u32) callconv(.c) u16 {
    const blob: *const Blob = @ptrCast(@alignCast(ctx.?));
    if ((off + len) > blob.len) {
        return k_ra8_err_invalid_size;
    }
    @memcpy(dst[0..len], blob.bytes[off..][0..len]);
    return k_ra8_ok;
}

const Harness = struct {
    blob: Blob = .{},
    scratch: [64]u8 = @splat(0),
    hdr: wire.BookHeader = std.mem.zeroes(wire.BookHeader),
};

fn strictRun(h: *Harness) u16 {
    return test_sut.book_validate_stream_strict(
        memRead,
        &h.blob,
        h.blob.len,
        &h.scratch,
        h.scratch.len,
        &h.hdr,
    );
}

// ---- Tests ----------------------------------------------------------------

test "valid minimal book validates and decodes" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    try std.testing.expectEqual(k_ra8_ok, strictRun(&h));
    try std.testing.expectEqual(@as(u32, 1), h.hdr.chapter_count);
    try std.testing.expectEqual(@as(u32, 1), h.hdr.node_count);
    try std.testing.expectEqual(@as(u32, 144), h.hdr.total_size);
    try std.testing.expectEqualStrings("RABOOK1\x00", &h.hdr.magic);
}

test "null argument gates fail closed in documented order" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        test_sut.book_validate_stream_strict(memRead, &h.blob, h.blob.len, &h.scratch, h.scratch.len, null),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        test_sut.book_validate_stream_strict(null, &h.blob, h.blob.len, &h.scratch, h.scratch.len, &h.hdr),
    );
    try std.testing.expectEqual(
        k_ra8_err_null_ptr,
        test_sut.book_validate_stream_strict(memRead, &h.blob, h.blob.len, null, h.scratch.len, &h.hdr),
    );
}

test "short source and zero scratch cap fail closed" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        test_sut.book_validate_stream_strict(memRead, &h.blob, 99, &h.scratch, h.scratch.len, &h.hdr),
    );
    try std.testing.expectEqual(
        k_ra8_err_invalid_size,
        test_sut.book_validate_stream_strict(memRead, &h.blob, h.blob.len, &h.scratch, 0, &h.hdr),
    );
}

test "failed validation leaves the output header zeroed" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    h.blob.setU8(0, 'X'); // corrupt the magic
    h.blob.setU32(k_stream_hdr_total, 999); // and keep the CRC stale
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));
    try std.testing.expectEqual(@as(u32, 0), h.hdr.total_size);
}

test "chapter strings and root geometry gate" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    h.blob.setU32(100, k_string_empty_tail); // title -> empty tail is fine...
    h.blob.setU32(96 + 0, crc32(h.blob.bytes[100..h.blob.len]));
    try std.testing.expectEqual(k_ra8_ok, strictRun(&h));

    var bad: Harness = .{};
    buildMinimal(&bad.blob);
    bad.blob.setU32(100 + 4, 0); // chapter id -> empty string
    bad.blob.setU32(k_stream_hdr_crc, crc32(bad.blob.bytes[100..bad.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&bad));

    var oob: Harness = .{};
    buildMinimal(&oob.blob);
    oob.blob.setU32(100 + 8, 1); // root beyond node_count
    oob.blob.setU32(k_stream_hdr_crc, crc32(oob.blob.bytes[100..oob.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&oob));
}

test "chapter root must be a sibling-free element" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    h.blob.setU8(112 + 0, 1); // root is a text node
    h.blob.setU32(k_stream_hdr_crc, crc32(h.blob.bytes[100..h.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));

    var sib: Harness = .{};
    buildMinimal(&sib.blob);
    sib.blob.setU32(112 + 20, 0); // root has a next_sibling link
    sib.blob.setU32(k_stream_hdr_crc, crc32(sib.blob.bytes[100..sib.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&sib));
}

test "duplicate chapter roots fail the ownership bitset" {
    var h: Harness = .{};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{ chapterRec(k_string_name, k_string_name, 0), chapterRec(k_string_name, k_string_name, 0) },
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &.{},
        &.{},
        &k_strings,
        &.{},
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));
}

test "node reserved field must be zero" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    h.blob.setU8(112 + 1, 7);
    h.blob.setU32(k_stream_hdr_crc, crc32(h.blob.bytes[100..h.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));
}

test "element-only fields gate text on elements" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    h.blob.setU32(112 + 8, k_string_name); // element with a text run
    h.blob.setU32(k_stream_hdr_crc, crc32(h.blob.bytes[100..h.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));
}

test "element attribute span must sit at the canonical cursor" {
    var h: Harness = .{};
    const attrs = [_][8]u8{attrRec(k_string_name, k_string_empty_tail)};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, 1, 1, k_book_nil, k_book_nil)}, // first != cursor
        &attrs,
        &.{},
        &.{},
        &k_strings,
        &.{},
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));

    var none: Harness = .{};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &attrs, // one attr nobody consumes
        &.{},
        &.{},
        &k_strings,
        &.{},
        &none.blob,
    );
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&none));
}

test "element count zero requires nil first attribute" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    h.blob.setU32(112 + 12, 0); // attr_count 0 but first_attr = 0
    h.blob.setU32(k_stream_hdr_crc, crc32(h.blob.bytes[100..h.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));
}

test "text nodes reject element-only fields" {
    var h: Harness = .{};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{
            nodeElement(k_string_name, 0, k_book_nil, 0, 1, k_book_nil),
            nodeText(k_string_name),
        },
        &.{},
        &.{},
        &.{},
        &k_strings,
        &.{},
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_ok, strictRun(&h));

    var named: Harness = .{};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{
            nodeElement(k_string_name, 0, k_book_nil, 0, 1, k_book_nil),
            nodeText(k_string_empty_tail),
        },
        &.{},
        &.{},
        &.{},
        &k_strings,
        &.{},
        &named.blob,
    );
    named.blob.setU32(112 + 24 + 4, k_string_name); // text node with a name
    named.blob.setU32(k_stream_hdr_crc, crc32(named.blob.bytes[100..named.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&named));
}

test "uncovered node fails the ownership pass" {
    var h: Harness = .{};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{
            nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil),
            nodeText(k_string_name),
        },
        &.{},
        &.{},
        &.{},
        &k_strings,
        &.{},
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));
}

test "forward links must go strictly forward and stay unique" {
    var back: Harness = .{};
    buildMinimal(&back.blob);
    back.blob.setU32(112 + 16, 0); // first_child links to itself
    back.blob.setU32(k_stream_hdr_crc, crc32(back.blob.bytes[100..back.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&back));

    var dup: Harness = .{};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{ chapterRec(k_string_name, k_string_name, 0), chapterRec(k_string_name, k_string_name, 1) },
        &.{
            nodeElement(k_string_name, 0, k_book_nil, 0, 2, k_book_nil),
            nodeElement(k_string_name, 0, k_book_nil, 0, 2, k_book_nil),
            nodeText(k_string_name),
        },
        &.{},
        &.{},
        &.{},
        &k_strings,
        &.{},
        &dup.blob,
    );
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&dup));
}

test "attribute records require non-empty names" {
    var h: Harness = .{};
    const attrs = [_][8]u8{attrRec(0, k_string_empty_tail)};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, 0, 1, k_book_nil, k_book_nil)},
        &attrs,
        &.{},
        &.{},
        &k_strings,
        &.{},
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));
}

test "stylesheet scopes bound to existing chapters" {
    var h: Harness = .{};
    const styles = [_][8]u8{styleRec(k_string_name, 1)}; // scope == chapter_count
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &styles,
        &.{},
        &k_strings,
        &.{},
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&h));

    var ok: Harness = .{};
    const scoped = [_][8]u8{styleRec(k_string_name, k_book_nil)};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &scoped,
        &.{},
        &k_strings,
        &.{},
        &ok.blob,
    );
    try std.testing.expectEqual(k_ra8_ok, strictRun(&ok));
}

test "raster images carry exact packed-pixel geometry" {
    var h: Harness = .{};
    const images = [_][24]u8{rasterRec(k_string_name, 2, 2, 0, 2)};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &.{},
        &images,
        &k_strings,
        &.{ 0xAA, 0xBB },
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_ok, strictRun(&h));

    var wide: Harness = .{};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &.{},
        &images,
        &k_strings,
        &.{ 0xAA, 0xBB },
        &wide.blob,
    );
    wide.blob.setU16(wide.blob.len - 2 - 8 - 24 + 4, 0); // width 0
    wide.blob.setU32(k_stream_hdr_crc, crc32(wide.blob.bytes[100..wide.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, strictRun(&wide));
}

test "svg images carry zero geometry and raw-storage parity" {
    var h: Harness = .{};
    const images = [_][24]u8{svgRec(k_string_name, 3)};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &.{},
        &images,
        &k_strings,
        &.{ '<', 's', 'v' },
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_ok, strictRun(&h));

    var gap: Harness = .{};
    const tilted = [_][24]u8{svgRec(k_string_name, 3)};
    buildBlob(
        k_string_name,
        k_string_name,
        0,
        k_string_empty_tail,
        k_book_nil,
        &.{chapterRec(k_string_name, k_string_name, 0)},
        &.{nodeElement(k_string_name, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &.{},
        &tilted,
        &k_strings,
        &.{ '<', 's', 'v' },
        &gap.blob,
    );
    gap.blob.setU32(gap.blob.len - 3 - 8 - 24 + 12, 1); // data_off 1 leaves a pool gap
    gap.blob.setU32(k_stream_hdr_crc, crc32(gap.blob.bytes[100..gap.blob.len]));
    try std.testing.expectEqual(k_ra8_err_invalid_size, strictRun(&gap));
}

test "body CRC failure reports range_check_failed" {
    var h: Harness = .{};
    buildMinimal(&h.blob);
    h.blob.setU32(k_stream_hdr_crc, crc32(h.blob.bytes[100..h.blob.len]) ^ 1);
    try std.testing.expectEqual(k_ra8_err_range_check_failed, strictRun(&h));
}

test "empty string pool fails the envelope pass" {
    var h: Harness = .{};
    buildBlob(
        0,
        0,
        0,
        0,
        k_book_nil,
        &.{chapterRec(0, 0, 0)},
        &.{nodeElement(0, 0, k_book_nil, 0, k_book_nil, k_book_nil)},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &h.blob,
    );
    try std.testing.expectEqual(k_ra8_err_invalid_size, strictRun(&h));
}

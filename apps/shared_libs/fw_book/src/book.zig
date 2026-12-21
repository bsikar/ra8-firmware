//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Resident `.rabook` container: integrity/bounds validation and open
//! (RA8FW-1251). Ported 1:1 from apps/shared_libs/fw_book/src/book.c, deleted
//! in the same commit -- this was the last C translation unit in the book
//! package, so the package is now pure Zig. Walking a validated blob is
//! pure offset arithmetic and lives in the header accessors each ported
//! TU mirrors; the only non-inline part was integrity work: the CRC-32
//! trailer check, the overflow-safe table-extent checks, and the "RBKC"
//! chunk-container open (parse, inflate, validate, publish).
//!
//! Five C ABI symbols stay exported (book_validate, book_open,
//! priv_book_crc32_extend, priv_book_container_header_fields,
//! priv_book_container_table_entry) for the C test suites and every C
//! caller. priv_book_crc32_extend and the two container-header seams are
//! the shared seams book_stream.zig and book_chunked.zig externed while
//! this TU was in C; they now resolve inside the Zig archive.

const std = @import("std");
pub const wire = @import("book_stream_wire.zig");

// ---- ra8_err_t (`fw_core` error codes) --------------
const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
const k_ra8_err_invalid_size: ra8_err_t = 0x105;
const k_ra8_err_range_check_failed: ra8_err_t = 0x503;
const k_ra8_err_null_ptr: ra8_err_t = 0x504;

/// Fixed byte lengths.
const k_book_sizeof_header: u32 = 100;
const k_book_sizeof_chapter: u32 = 12;
const k_book_sizeof_node: u32 = 24;
const k_book_sizeof_attr: u32 = 8;
const k_book_sizeof_stylesheet: u32 = 8;
const k_book_sizeof_image: u32 = 24;
const k_book_container_magic_len: u32 = 4;
const k_book_container_header_len: u32 = 24;
const k_book_container_entry_len: u32 = 8;

/// "RBKC" container header field offsets (book_internal.h).
const k_book_cont_off_chunk_bytes: u32 = 4;
const k_book_cont_off_total: u32 = 8;
const k_book_cont_off_count: u32 = 16;
const k_book_cont_off_reserved: u32 = 20;

/// Blob feature gates.
const k_book_format_version: u32 = 1;
const k_book_flag_mask_known: u32 = 0x00000001;
const k_book_pixfmt_gray8: u8 = 1;

/// Log tag for validation diagnostics (book.c's s_tag_book).
const s_tag_book = "book";

/// Reflected CRC-32/ISO-HDLC constants (book.c's book_crc_const_t); matches
/// Python zlib.crc32 so a blob produced by tools/epub_compile verifies
/// bit-for-bit on device.
const k_book_crc_init: u32 = 0xFFFFFFFF;
const k_book_crc_poly: u32 = 0xEDB88320;

/// Host-order mirror of `book_image_t`.
const BookImage = extern struct {
    id_off: u32,
    width: u16,
    height: u16,
    format: u8,
    pixel_format: u8,
    reserved2: u16,
    data_off: u32,
    data_size: u32,
    raw_size: u32,

    comptime {
        if (@sizeOf(@This()) != k_book_sizeof_image) {
            @compileError("book_image_t layout drift");
        }
    }
};

/// Caller-supplied DEFLATE inflater (book.h's book_inflate_fn).
pub const InflateFn = *const fn (?*const anyopaque, usize, ?*anyopaque, usize, *usize) callconv(.c) ra8_err_t;

// ---- CRC-32 ----------------------------------------------------------------

/// Extend a reflected CRC-32 over one byte span (book.c priv_book_crc32_extend).
/// Seeds with `crc ^ k_book_crc_init`, folds each byte through the reflected
/// polynomial, XORs the final value with k_book_crc_init again. Check value
/// over "123456789" is 0xCBF43926.
pub fn priv_book_crc32_extend(crc: u32, data: [*]const u8, len: usize) callconv(.c) u32 {
    var state: u32 = crc ^ k_book_crc_init;
    var i: usize = 0;
    while (i < len) : (i += 1) {
        state ^= data[i];
        var bit: u8 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = if ((state & 1) != 0) k_book_crc_init else 0;
            state = (state >> 1) ^ (k_book_crc_poly & mask);
        }
    }
    return state ^ k_book_crc_init;
}

/// CRC-32/ISO-HDLC over one resident byte span (book.c internal_crc32).
fn internalCrc32(data: []const u8) u32 {
    return priv_book_crc32_extend(0, data.ptr, data.len);
}

// ---- Resident blob validation ----------------------------------------------

/// Overflow-safe extent check (book.c internal_table_fits): true when the
/// half-open range [off, off + count * elem) lies within `total` bytes. Both
/// the start offset and the computed end are promoted to 64-bit before
/// comparison so no 32-bit arithmetic can wrap on adversarial blob fields.
fn internalTableFits(off: u32, count: u32, elem: u32, total: u32) bool {
    const end: u64 = @as(u64, off) + (@as(u64, count) * @as(u64, elem));
    return (off <= total) and (end <= @as(u64, total));
}

/// Whether every image descriptor declares a pixel format this build knows
/// (book.c internal_image_pixfmts_known): fail-closed on an unknown depth
/// rather than feed it to the wrong blit.
fn internalImagePixfmtsKnown(base: [*]const u8, hdr: wire.BookHeader) bool {
    var known = true;
    var i: u32 = 0;
    while (i < hdr.image_count) : (i += 1) { // bound: validated image_count
        var img: BookImage = undefined;
        const off: usize = @as(usize, hdr.image_off) + @as(usize, i) * @sizeOf(BookImage);
        @memcpy(std.mem.asBytes(&img), base[off .. off + @sizeOf(BookImage)]);
        if (img.pixel_format > k_book_pixfmt_gray8) {
            known = false;
        }
    }
    return known;
}

/// Whether the header's magic field equals the "RABOOK1" tag (book.c
/// internal_magic_ok): all 8 bytes (7 chars + NUL).
fn internalMagicOk(hdr: *const wire.BookHeader) bool {
    const expect = "RABOOK1\x00";
    for (expect, 0..) |c, i| {
        if (hdr.magic[i] != c) {
            return false;
        }
    }
    return true;
}

/// Validate a resident `.rabook` blob (book.c book_validate): magic, layout
/// revision, known feature bits, header extent, every table's bounds
/// (64-bit-safe), known pixel depths, and the CRC-32 trailer.
pub fn book_validate(base: ?*const anyopaque, size: usize) callconv(.c) ra8_err_t {
    if (base == null) return k_ra8_err_null_ptr; // validate: null base

    if (size < k_book_sizeof_header) {
        return k_ra8_err_invalid_size;
    }

    var hdr_copy: wire.BookHeader = undefined;
    const raw_base: [*]const u8 = @ptrCast(base.?);
    @memcpy(std.mem.asBytes(&hdr_copy), raw_base[0..k_book_sizeof_header]);
    const hdr = &hdr_copy;

    if (!internalMagicOk(hdr)) {
        return k_ra8_err_invalid_arg;
    }
    if (hdr.format_version != k_book_format_version) {
        return k_ra8_err_invalid_arg;
    }
    // Unknown feature bits mean the blob relies on a presentation semantic
    // this firmware does not implement -- refuse it rather than silently
    // mis-render it.
    if ((hdr.flags & ~k_book_flag_mask_known) != 0) {
        return k_ra8_err_invalid_arg;
    }

    const total: u32 = hdr.total_size;
    if ((total < k_book_sizeof_header) or (@as(usize, total) > size)) {
        return k_ra8_err_invalid_size;
    }

    const tables_ok =
        internalTableFits(hdr.chapter_off, hdr.chapter_count, k_book_sizeof_chapter, total) and
        internalTableFits(hdr.node_off, hdr.node_count, k_book_sizeof_node, total) and
        internalTableFits(hdr.attr_off, hdr.attr_count, k_book_sizeof_attr, total) and
        internalTableFits(hdr.stylesheet_off, hdr.stylesheet_count, k_book_sizeof_stylesheet, total) and
        internalTableFits(hdr.image_off, hdr.image_count, k_book_sizeof_image, total) and
        internalTableFits(hdr.string_off, hdr.string_size, 1, total) and
        internalTableFits(hdr.image_pool_off, hdr.image_pool_size, 1, total);
    if (!tables_ok) {
        return k_ra8_err_invalid_size;
    }

    // Every image descriptor must name a pixel depth this build can unpack;
    // an unknown depth is refused (fail-closed) rather than fed to the wrong
    // blit.
    const bytes: [*]const u8 = @ptrCast(base.?);
    if (!internalImagePixfmtsKnown(bytes, hdr.*)) {
        return k_ra8_err_invalid_arg;
    }

    const body_len: usize = @as(usize, total) - k_book_sizeof_header;
    if (internalCrc32(bytes[k_book_sizeof_header..][0..body_len]) != hdr.crc32_val) {
        return k_ra8_err_range_check_failed;
    }

    return k_ra8_ok;
}

// ---- "RBKC" container open --------------------------------------------------

/// Parse + validate the fixed 24-byte "RBKC" container header (book.c
/// priv_book_container_header_fields): magic, non-zero chunk size and
/// inflated total, zero reserved word, and chunk count equal to
/// ceil(total / chunk_bytes). Field decoding is memcpy-style so the header
/// buffer needs no alignment; the format is documented little-endian and the
/// target is LE, matching the memcpy semantics on device.
pub fn priv_book_container_header_fields(
    hdr_in: ?[*]const u8,
    out_chunk_bytes: ?*u32,
    out_total: ?*u64,
    out_count: ?*u32,
) callconv(.c) ra8_err_t {
    if (hdr_in == null) return k_ra8_err_null_ptr; // hdr fields: null hdr
    if (out_chunk_bytes == null) return k_ra8_err_null_ptr; // hdr fields: null out
    if (out_total == null) return k_ra8_err_null_ptr; // hdr fields: null out_total
    if (out_count == null) return k_ra8_err_null_ptr; // hdr fields: null out_count
    const hdr = hdr_in.?;

    const cmagic = [4]u8{ 'R', 'B', 'K', 'C' };
    var i: u32 = 0;
    while (i < k_book_container_magic_len) : (i += 1) {
        if (hdr[i] != cmagic[i]) {
            return k_ra8_err_invalid_arg;
        }
    }

    const chunk_bytes = std.mem.readInt(u32, hdr[k_book_cont_off_chunk_bytes..][0..4], .little);
    const total = std.mem.readInt(u64, hdr[k_book_cont_off_total..][0..8], .little);
    const count = std.mem.readInt(u32, hdr[k_book_cont_off_count..][0..4], .little);
    const reserved = std.mem.readInt(u32, hdr[k_book_cont_off_reserved..][0..4], .little);
    if ((chunk_bytes == 0) or (total == 0) or (reserved != 0)) {
        return k_ra8_err_invalid_arg;
    }

    const want_count: u64 = ((total - 1) / @as(u64, chunk_bytes)) + 1;
    if (@as(u64, count) != want_count) {
        return k_ra8_err_invalid_arg;
    }

    out_chunk_bytes.?.* = chunk_bytes;
    out_total.?.* = total;
    out_count.?.* = count;
    return k_ra8_ok;
}

/// Unaligned-safe chunk-table load (book.c priv_book_container_table_entry):
/// entry `idx` is the uint64 LE offset at `table + idx * 8`.
pub fn priv_book_container_table_entry(table: [*]const u8, idx: u32) callconv(.c) u64 {
    return std.mem.readInt(u64, table[@as(usize, idx) * k_book_container_entry_len ..][0..8], .little);
}

/// Parsed, bounds-checked view of a resident "RBKC" container file (book.c's
/// book_container_view_t): every pointer aims into the caller's file buffer
/// and every extent was verified against file_len, so the inflate loop can
/// trust it without re-checking.
const ContainerView = struct {
    table: [*]const u8, // first chunk-table byte (unaligned)
    payload: [*]const u8, // first byte of the chunk zlib streams
    total: u64, // flat-blob inflated total in bytes
    payload_len: u64, // concatenated stream bytes in the file
    chunk_bytes: u32, // inflated bytes per chunk (last short)
    chunk_count: u32, // number of chunks
};

/// Parse + bounds-check a resident "RBKC" container against its file (book.c
/// internal_container_view): header via the shared seam, header + chunk table
/// fit inside file_len, inflated total fits scratch_cap, then one walk of the
/// chunk table requiring offset[0] == 0, strict monotonic growth, and
/// offset[chunk_count] == payload_len.
fn internalContainerView(
    bytes: [*]const u8,
    file_len: usize,
    scratch_cap: usize,
    view: *ContainerView,
) ra8_err_t {
    if (file_len < k_book_container_header_len) {
        return k_ra8_err_invalid_size;
    }

    const err = priv_book_container_header_fields(
        bytes,
        &view.chunk_bytes,
        &view.total,
        &view.chunk_count,
    );
    if (err != k_ra8_ok) {
        return err;
    }

    const entries: u64 = @as(u64, view.chunk_count) + 1;
    const table_bytes: u64 = entries * k_book_container_entry_len;
    if (@as(u64, file_len) < @as(u64, k_book_container_header_len) + table_bytes) {
        return k_ra8_err_invalid_size;
    }
    if (@as(u64, scratch_cap) < view.total) {
        return k_ra8_err_invalid_size;
    }

    view.table = bytes + k_book_container_header_len;
    view.payload = view.table + @as(usize, @intCast(table_bytes));
    view.payload_len = @as(u64, file_len) - k_book_container_header_len - table_bytes;

    var prev = priv_book_container_table_entry(view.table, 0);
    if (prev != 0) {
        return k_ra8_err_invalid_arg;
    }
    var i: u64 = 1;
    while (i <= @as(u64, view.chunk_count)) : (i += 1) { // bound: validated chunk_count
        const cur = priv_book_container_table_entry(view.table, @intCast(i));
        if (cur <= prev) {
            return k_ra8_err_invalid_arg;
        }
        prev = cur;
    }
    if (prev != view.payload_len) {
        return k_ra8_err_invalid_arg;
    }
    return k_ra8_ok;
}

/// Inflate every chunk of a validated container view into `scratch` (book.c
/// internal_inflate_chunks): chunk i's stream occupies
/// [payload + offset[i], payload + offset[i+1]) and must inflate to exactly
/// min(chunk_bytes, total - i * chunk_bytes), written at scratch + i * chunk_bytes.
/// A produced-length mismatch on any chunk aborts.
fn internalInflateChunks(view: *const ContainerView, inflate: InflateFn, scratch: [*]u8) ra8_err_t {
    var i: u32 = 0;
    while (i < view.chunk_count) : (i += 1) { // bound: validated chunk_count
        const off = priv_book_container_table_entry(view.table, i);
        const next = priv_book_container_table_entry(view.table, i + 1);
        const dst_off: u64 = @as(u64, i) * @as(u64, view.chunk_bytes);
        var expected: u64 = view.total - dst_off;
        if (expected > @as(u64, view.chunk_bytes)) {
            expected = view.chunk_bytes;
        }

        var produced: usize = 0;
        const err = inflate(
            view.payload + @as(usize, @intCast(off)),
            @intCast(next - off),
            scratch + @as(usize, @intCast(dst_off)),
            @intCast(expected),
            &produced,
        );
        if (err != k_ra8_ok) {
            return err;
        }
        if (produced != @as(usize, @intCast(expected))) {
            return k_ra8_err_invalid_size;
        }
    }
    return k_ra8_ok;
}

/// Parse, inflate, validate, and publish an already-guarded open (book.c
/// internal_open_body).
fn internalOpenBody(
    bytes: [*]const u8,
    file_len: usize,
    inflate: InflateFn,
    scratch: [*]u8,
    scratch_cap: usize,
    out_base: *?*const anyopaque,
    out_size: *usize,
) ra8_err_t {
    var view = ContainerView{
        .table = undefined,
        .payload = undefined,
        .total = 0,
        .payload_len = 0,
        .chunk_bytes = 0,
        .chunk_count = 0,
    };

    var err = internalContainerView(bytes, file_len, scratch_cap, &view);
    if (err != k_ra8_ok) {
        return err;
    }
    err = internalInflateChunks(&view, inflate, scratch);
    if (err != k_ra8_ok) {
        return err;
    }
    err = book_validate(@ptrCast(scratch), @intCast(view.total));
    if (err != k_ra8_ok) {
        return err;
    }
    out_base.* = @ptrCast(scratch);
    out_size.* = @intCast(view.total);
    return k_ra8_ok;
}

/// Open a resident "RBKC" container file into `scratch` and validate the
/// reassembled blob (book.c book_open).
pub fn book_open(
    file: ?*const anyopaque,
    file_len: usize,
    inflate: ?InflateFn,
    scratch: ?*anyopaque,
    scratch_cap: usize,
    out_base: ?*?*const anyopaque,
    out_size: ?*usize,
) callconv(.c) ra8_err_t {
    if (file == null) return k_ra8_err_null_ptr; // open: null file
    if (inflate == null) return k_ra8_err_null_ptr; // open: null inflate
    if (scratch == null) return k_ra8_err_null_ptr; // open: null scratch
    if (out_base == null) return k_ra8_err_null_ptr; // open: null out_base
    if (out_size == null) return k_ra8_err_null_ptr; // open: null out_size

    return internalOpenBody(
        @ptrCast(file.?),
        file_len,
        inflate.?,
        @ptrCast(scratch.?),
        scratch_cap,
        out_base.?,
        out_size.?,
    );
}

// ---- Test hooks (book_test.zig drives the internal geometry directly) ------

pub const BookImageForTest = BookImage;
pub const TestView = ContainerView;

pub fn testableTableFits(off: u32, count: u32, elem: u32, total: u32) bool {
    return internalTableFits(off, count, elem, total);
}

pub fn testableView(bytes: [*]const u8, file_len: usize, scratch_cap: usize, view: *ContainerView) ra8_err_t {
    return internalContainerView(bytes, file_len, scratch_cap, view);
}

pub fn testableInflate(view: *const ContainerView, inflate: InflateFn, scratch: [*]u8) ra8_err_t {
    return internalInflateChunks(view, inflate, scratch);
}

const test_sut = @This();

const k_blob_total: u32 = 256;
const k_string_off: u32 = 100;
const k_string_size: u32 = 40;
const k_pool_off: u32 = 140;

/// A minimal valid 256-byte `.rabook` blob: header + a 40-byte string pool,
/// every table count 0. `flags` and `pixel_format` let callers inject faults.
const BlobSpec = struct {
    flags: u32 = 0,
    format_version: u32 = 1,
    pixel_format: u8 = 1, // k_book_pixfmt_gray8
    with_image: bool = false,
    total: u32 = k_blob_total,
    corrupt_crc: bool = false,
    string_off: u32 = k_string_off,
    string_size: u32 = k_string_size,
};

/// Build a valid blob into `buf` (len >= 256) and return the body CRC.
fn makeBlob(buf: []u8, spec: BlobSpec) u32 {
    const total = spec.total;
    for (buf[0..total]) |*b| {
        b.* = 0;
    }
    var hdr = std.mem.zeroes(wire.BookHeader);
    hdr.magic = "RABOOK1\x00".*;
    hdr.format_version = spec.format_version;
    hdr.total_size = total;
    hdr.flags = spec.flags;
    hdr.string_off = spec.string_off;
    hdr.string_size = spec.string_size;
    hdr.image_pool_off = k_pool_off;
    hdr.image_pool_size = 0;

    if (spec.with_image) {
        hdr.image_off = k_pool_off;
        hdr.image_count = 1;
    }

    // Body pattern: string pool bytes plus filler.
    for (buf[@min(k_string_off, total)..total], 0..) |*b, i| {
        b.* = @truncate(i * 7 + 3);
    }
    if (spec.with_image) {
        var img = std.mem.zeroes(test_sut.BookImageForTest);
        img.pixel_format = spec.pixel_format;
        @memcpy(buf[k_pool_off..][0..24], std.mem.asBytes(&img));
    }
    buf[k_string_off] = 'b';
    buf[k_string_off + 1] = 'o';
    buf[k_string_off + 2] = 'o';
    buf[k_string_off + 3] = 'k';

    @memcpy(buf[0..100], std.mem.asBytes(&hdr));
    const body_len: usize = total - 100;
    var crc = test_sut.priv_book_crc32_extend(0, buf[100..].ptr, body_len);
    if (spec.corrupt_crc) {
        crc ^= 1;
    }
    @memcpy(buf[96..100], std.mem.asBytes(&crc));
    return crc;
}

/// Byte-copy stand-in inflater: "compressed" chunks are raw slices.
fn fakeInflate(
    src: ?*const anyopaque,
    src_len: usize,
    dst: ?*anyopaque,
    dst_cap: usize,
    out_len: *usize,
) callconv(.c) u16 {
    const n = @min(src_len, dst_cap);
    const s: [*]const u8 = @ptrCast(src.?);
    const d: [*]u8 = @ptrCast(dst.?);
    @memcpy(d[0..n], s[0..n]);
    out_len.* = n;
    return k_ra8_ok;
}

/// Stand-in inflater that always inflates one byte short (wrong-span guard).
fn fakeInflateShort(
    src: ?*const anyopaque,
    src_len: usize,
    dst: ?*anyopaque,
    dst_cap: usize,
    out_len: *usize,
) callconv(.c) u16 {
    const n = @min(src_len, dst_cap) - 1;
    const s: [*]const u8 = @ptrCast(src.?);
    const d: [*]u8 = @ptrCast(dst.?);
    @memcpy(d[0..n], s[0..n]);
    out_len.* = n;
    return k_ra8_ok;
}

/// Stand-in inflater that fails outright (error propagation).
fn fakeInflateError(
    src: ?*const anyopaque,
    src_len: usize,
    dst: ?*anyopaque,
    dst_cap: usize,
    out_len: *usize,
) callconv(.c) u16 {
    _ = src;
    _ = src_len;
    _ = dst;
    _ = dst_cap;
    _ = out_len;
    return k_ra8_err_invalid_arg;
}

/// Pack an "RBKC" container around `blob` with `chunk_bytes`-byte raw chunks.
/// `table_overrides` rewrites table entries after the standard build.
fn makeContainer(buf: []u8, blob: []const u8, chunk_bytes: u32) usize {
    const n_chunks = (blob.len + chunk_bytes - 1) / chunk_bytes;
    const table_len = (n_chunks + 1) * 8;
    const file_len = 24 + table_len + blob.len;

    @memcpy(buf[0..4], "RBKC");
    std.mem.writeInt(u32, buf[4..8], chunk_bytes, .little);
    std.mem.writeInt(u64, buf[8..16], blob.len, .little);
    std.mem.writeInt(u32, buf[16..20], @intCast(n_chunks), .little);
    std.mem.writeInt(u32, buf[20..24], 0, .little);

    var off: u64 = 0;
    var i: usize = 0;
    while (i <= n_chunks) : (i += 1) {
        std.mem.writeInt(u64, buf[24 + i * 8 ..][0..8], off, .little);
        off = @min(off + chunk_bytes, @as(u64, blob.len));
    }
    @memcpy(buf[24 + table_len ..][0..blob.len], blob);
    return file_len;
}

// ---- CRC-32 -----------------------------------------------------------------

test "crc32 check value 123456789 is 0xCBF43926" {
    const data = "123456789";
    try std.testing.expectEqual(@as(u32, 0xCBF43926), test_sut.priv_book_crc32_extend(0, data.ptr, data.len));
}

test "crc32 empty first span is zero" {
    const data = "x";
    try std.testing.expectEqual(@as(u32, 0), test_sut.priv_book_crc32_extend(0, data.ptr, 0));
}

test "crc32 chains incrementally like zlib.crc32" {
    const full = "the quick brown fox";
    const whole = test_sut.priv_book_crc32_extend(0, full.ptr, full.len);
    const split = test_sut.priv_book_crc32_extend(test_sut.priv_book_crc32_extend(0, full.ptr, 4), full.ptr + 4, full.len - 4);
    try std.testing.expectEqual(whole, split);
}

// ---- Extent checks ----------------------------------------------------------

test "table_fits accepts exact fit and empty table" {
    try std.testing.expect(test_sut.testableTableFits(0, 0, 24, 0));
    try std.testing.expect(test_sut.testableTableFits(4, 4, 24, 100));
    try std.testing.expect(test_sut.testableTableFits(0, 0, 1, 5));
}

test "table_fits rejects overflow past total" {
    try std.testing.expect(!test_sut.testableTableFits(8, 0xFFFFFFFF, 2, 100));
    try std.testing.expect(!test_sut.testableTableFits(101, 0, 1, 100));
    try std.testing.expect(!test_sut.testableTableFits(8, 12, 24, 100));
}

// ---- Resident blob validation ----------------------------------------------

fn validateBlob(buf: []u8, spec: BlobSpec) u16 {
    _ = makeBlob(buf, spec);
    return test_sut.book_validate(@ptrCast(buf.ptr), spec.total);
}

test "validate accepts a well-formed blob" {
    var buf: [k_blob_total]u8 = undefined;
    try std.testing.expectEqual(k_ra8_ok, validateBlob(&buf, .{}));
}

test "validate null base reports null_ptr" {
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_validate(null, 256));
}

test "validate short buffer reports invalid_size" {
    var buf: [99]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.book_validate(@ptrCast(&buf), 99));
}

test "validate rejects bad magic, version and unknown feature bits" {
    var buf: [k_blob_total]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, validateBlob(&buf, .{ .format_version = 2 }));

    buf[0] = 'X';
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.book_validate(@ptrCast(&buf), k_blob_total));

    try std.testing.expectEqual(k_ra8_err_invalid_arg, validateBlob(&buf, .{ .flags = 0x2 }));
}

test "validate rejects a total_size larger than the buffer" {
    var buf: [k_blob_total]u8 = undefined;
    _ = makeBlob(&buf, .{});
    std.mem.writeInt(u32, buf[12..16], k_blob_total + 1, .little);
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.book_validate(@ptrCast(&buf), k_blob_total));
    try std.testing.expectEqual(k_ra8_err_invalid_size, validateBlob(&buf, .{ .string_off = 300 }));
}

test "validate rejects an unknown pixel depth" {
    var buf: [k_blob_total]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, validateBlob(&buf, .{ .with_image = true, .pixel_format = 2 }));
}

test "validate rejects a corrupted CRC trailer" {
    var buf: [k_blob_total]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_range_check_failed, validateBlob(&buf, .{ .corrupt_crc = true }));
}

// ---- Container header seams --------------------------------------------------

test "container header fields parse a good header" {
    var blob: [64]u8 = undefined;
    for (&blob, 0..) |*b, i| {
        b.* = @truncate(i);
    }
    var file: [128]u8 = undefined;
    _ = makeContainer(&file, &blob, 64);
    var chunk_bytes: u32 = 0;
    var total: u64 = 0;
    var count: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, test_sut.priv_book_container_header_fields(&file, &chunk_bytes, &total, &count));
    try std.testing.expectEqual(@as(u32, 64), chunk_bytes);
    try std.testing.expectEqual(@as(u64, 64), total);
    try std.testing.expectEqual(@as(u32, 1), count);
}

test "container header fields reject magic, zero fields, reserved and count mismatch" {
    var hdr: [32]u8 = undefined;
    _ = makeContainer(&hdr, "", 64);
    var chunk_bytes: u32 = 0;
    var total: u64 = 0;
    var count: u32 = 0;

    hdr[0] = 'X';
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.priv_book_container_header_fields(&hdr, &chunk_bytes, &total, &count));
    _ = makeContainer(&hdr, "", 64);
    std.mem.writeInt(u32, hdr[4..8], 0, .little);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.priv_book_container_header_fields(&hdr, &chunk_bytes, &total, &count));
    _ = makeContainer(&hdr, "", 64);
    std.mem.writeInt(u32, hdr[20..24], 7, .little);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.priv_book_container_header_fields(&hdr, &chunk_bytes, &total, &count));
    _ = makeContainer(&hdr, "", 64);
    std.mem.writeInt(u32, hdr[16..20], 9, .little);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.priv_book_container_header_fields(&hdr, &chunk_bytes, &total, &count));

    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.priv_book_container_header_fields(null, &chunk_bytes, &total, &count));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.priv_book_container_header_fields(&hdr, null, &total, &count));
}

test "container table entry reads unaligned little-endian u64" {
    var table: [16]u8 = undefined;
    for (&table, 0..) |*b, i| {
        b.* = @truncate(i + 1);
    }
    try std.testing.expectEqual(@as(u64, 0x100F0E0D0C0B0A09), test_sut.priv_book_container_table_entry(&table, 1));
}

// ---- Container view + inflate + open -----------------------------------------

test "container view rejects short file, small scratch and bad table shape" {
    var blob: [k_blob_total]u8 = undefined;
    _ = makeBlob(&blob, .{});
    var file: [512]u8 = undefined;
    const file_len = makeContainer(&file, &blob, 64);

    var view: test_sut.TestView = undefined;
    try std.testing.expectEqual(k_ra8_ok, test_sut.testableView(&file, file_len, 256, &view));

    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.testableView(&file, 23, 256, &view));
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.testableView(&file, file_len, 255, &view));

    var bad = file;
    std.mem.writeInt(u64, bad[24..32], 8, .little);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.testableView(&bad, file_len, 256, &view));

    bad = file;
    std.mem.writeInt(u64, bad[32..40], 0, .little);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.testableView(&bad, file_len, 256, &view));

    bad = file;
    std.mem.writeInt(u64, bad[24 + 4 * 8 ..][0..8], 255, .little);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.testableView(&bad, file_len, 256, &view));
}

test "inflate chunks reject a chunk inflated to the wrong span" {
    var blob: [k_blob_total]u8 = undefined;
    _ = makeBlob(&blob, .{});
    var file: [512]u8 = undefined;
    const file_len = makeContainer(&file, &blob, 64);
    var view: test_sut.TestView = undefined;
    try std.testing.expectEqual(k_ra8_ok, test_sut.testableView(&file, file_len, 256, &view));

    var scratch: [256]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.testableInflate(&view, fakeInflateShort, &scratch));
}

test "inflate chunks propagate the inflater's error" {
    var blob: [k_blob_total]u8 = undefined;
    _ = makeBlob(&blob, .{});
    var file: [512]u8 = undefined;
    const file_len = makeContainer(&file, &blob, 64);
    var view: test_sut.TestView = undefined;
    try std.testing.expectEqual(k_ra8_ok, test_sut.testableView(&file, file_len, 256, &view));

    var scratch: [256]u8 = undefined;
    try std.testing.expectEqual(k_ra8_err_invalid_arg, test_sut.testableInflate(&view, fakeInflateError, &scratch));
}

test "book_open round-trips a container into a validated blob" {
    var blob: [k_blob_total]u8 = undefined;
    _ = makeBlob(&blob, .{});
    var file: [512]u8 = undefined;
    const file_len = makeContainer(&file, &blob, 64);

    var scratch: [256]u8 align(8) = undefined;
    var out_base: ?*const anyopaque = null;
    var out_size: usize = 0;
    try std.testing.expectEqual(k_ra8_ok, test_sut.book_open(@ptrCast(&file), file_len, fakeInflate, &scratch, scratch.len, &out_base, &out_size));
    try std.testing.expectEqual(@as(usize, 256), out_size);
    try std.testing.expectEqual(@intFromPtr(&scratch), @intFromPtr(out_base.?));
    try std.testing.expectEqualSlices(u8, &blob, scratch[0..out_size]);
}

test "book_open null gates" {
    var file: [512]u8 = undefined;
    var scratch: [256]u8 = undefined;
    var out_base: ?*const anyopaque = null;
    var out_size: usize = 0;
    const f = file[0..1].ptr;
    const s = scratch[0..1].ptr;

    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_open(null, 512, fakeInflate, &scratch, 256, &out_base, &out_size));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_open(f, 512, null, &scratch, 256, &out_base, &out_size));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_open(f, 512, fakeInflate, null, 256, &out_base, &out_size));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_open(f, 512, fakeInflate, &scratch, 256, null, &out_size));
    try std.testing.expectEqual(k_ra8_err_null_ptr, test_sut.book_open(f, 512, fakeInflate, &scratch, 256, &out_base, null));
    _ = s;
}

test "book_open rejects a scratch smaller than the inflated total" {
    var blob: [k_blob_total]u8 = undefined;
    _ = makeBlob(&blob, .{});
    var file: [512]u8 = undefined;
    const file_len = makeContainer(&file, &blob, 64);
    var scratch: [255]u8 = undefined;
    var out_base: ?*const anyopaque = null;
    var out_size: usize = 0;
    try std.testing.expectEqual(k_ra8_err_invalid_size, test_sut.book_open(@ptrCast(&file), file_len, fakeInflate, &scratch, scratch.len, &out_base, &out_size));
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_book/tests/src/test_book_image_rect.c`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_book = @import("fw_book");

const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
const k_ra8_err_range_check_failed = fw_core.err.k_ra8_err_range_check_failed;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
const k_ra8_err_hw_timeout = fw_core.err.k_ra8_err_hw_timeout;
const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
const fw_mem = @import("fw_mem");

const k_img0_w: u16 = 5;
const k_img0_h: u16 = 3;
const k_img0_bytes: u32 = 8;
const k_img1_w: u16 = 600;
const k_img1_h: u16 = 2;
const k_img1_off: u32 = 8;
const k_img2_w: u16 = 80;
const k_img2_h: u16 = 3;
const k_img2_off: u32 = 608;
const k_img2_bytes: u32 = 240;
const k_img2_sub_w: u32 = 70;
const k_pool_cap: u32 = 1024;
const k_strings_cap: u32 = 32;
const k_out_cap: usize = 1300;

const k_nib_mask: u8 = 0x0F;
const k_nib_lo: u8 = 0x0F;
const k_nib_hi: u8 = 0xF0;
const k_nib_sh: u3 = 4;

const k_fill_poison_a: u8 = 0xAA;
const k_fill_poison_b: u8 = 0x55;

const k_crc32_init: u32 = 0xFFFFFFFF;
const k_crc32_poly_reflected: u32 = 0xEDB88320;

const k_g8_mul: u32 = 37;
const k_g8_bias: u32 = 5;
const k_g8_byte: u32 = 256;

const k_ib_frame_bytes: u32 = 64;
const k_ib_frame_count: u32 = 8;
const k_ib_buckets: u32 = 16;

const IBook = extern struct {
    hdr: fw_book.BookHeader,
    chapters: [1]fw_book.BookChapter,
    nodes: [1]fw_book.BookNode,
    images: [3]fw_book.BookImage,
    strings: [k_strings_cap]u8,
    pool: [k_pool_cap]u8,
};

var s_ibook_bytes: ?[*]const u8 = null;
var s_ibook_len: u32 = 0;
var s_ibook_fault_armed: bool = false;
var s_ibook_fault_off: u32 = 0;

var s_ib_frames: [k_ib_frame_count * k_ib_frame_bytes]u8 = @splat(0);
var s_ib_meta: [k_ib_frame_count]fw_mem.keycache.Cell = std.mem.zeroes([k_ib_frame_count]fw_mem.keycache.Cell);
var s_ib_keys: [k_ib_frame_count]fw_mem.vmem.Key = std.mem.zeroes([k_ib_frame_count]fw_mem.vmem.Key);
var s_ib_buckets: [k_ib_buckets]i32 = @splat(0);

fn ibookCrc32(data: []const u8) u32 {
    var crc: u32 = k_crc32_init;
    for (data) |byte| {
        crc ^= byte;
        for (0..8) |_| {
            const mask: u32 = if ((crc & 1) != 0) std.math.maxInt(u32) else 0;
            crc = (crc >> 1) ^ (k_crc32_poly_reflected & mask);
        }
    }
    return crc ^ k_crc32_init;
}

fn ibookNib(w: u32, px: u32, py: u32) u8 {
    return @intCast(((py * w) + px) & k_nib_mask);
}

fn ibookExpectG8(w: u32, px: u32, py: u32) u8 {
    const nib = ibookNib(w, px, py);
    return (nib << k_nib_sh) | nib;
}

fn ibookPack(pool: []u8, data_off: u32, w: u32, h: u32) void {
    for (0..h) |py| {
        for (0..w) |px| {
            const flat: u32 = @intCast(py * w + px);
            const nib = ibookNib(w, @intCast(px), @intCast(py));
            const b = &pool[data_off + (flat >> 1)];
            if ((flat & 1) == 0) {
                b.* = (b.* & k_nib_lo) | (nib << k_nib_sh);
            } else {
                b.* = (b.* & k_nib_hi) | nib;
            }
        }
    }
}

fn ibookG8(w: u32, px: u32, py: u32) u8 {
    const flat = (py * w) + px;
    return @intCast(((flat * k_g8_mul) + k_g8_bias) % k_g8_byte);
}

fn ibookPackGray8(pool: []u8, data_off: u32, w: u32, h: u32) void {
    for (0..h) |py| {
        for (0..w) |px| {
            pool[data_off + py * w + px] = ibookG8(w, @intCast(px), @intCast(py));
        }
    }
}

fn ibookImg(w: u16, h: u16, data_off: u32, data_size: u32) fw_book.BookImage {
    var img = std.mem.zeroes(fw_book.BookImage);
    img.width = w;
    img.height = h;
    img.format = @intCast(fw_book.k_book_image_gray4);
    img.pixel_format = @intCast(fw_book.k_book_pixfmt_gray4);
    img.data_off = data_off;
    img.data_size = data_size;
    img.raw_size = data_size;
    return img;
}

fn ibookImgGray8(w: u16, h: u16, data_off: u32, data_size: u32) fw_book.BookImage {
    var img = std.mem.zeroes(fw_book.BookImage);
    img.width = w;
    img.height = h;
    img.format = @intCast(fw_book.k_book_image_gray4);
    img.pixel_format = @intCast(fw_book.k_book_pixfmt_gray8);
    img.data_off = data_off;
    img.data_size = data_size;
    img.raw_size = data_size;
    return img;
}

fn ibookSetup(b: *IBook) void {
    b.* = std.mem.zeroes(IBook);
    @memcpy(&b.hdr.magic, "RABOOK1\x00");
    b.hdr.format_version = fw_book.k_book_format_version;
    b.hdr.total_size = @sizeOf(IBook);
    b.hdr.chapter_count = 1;
    b.hdr.chapter_off = @offsetOf(IBook, "chapters");
    b.hdr.node_count = 1;
    b.hdr.node_off = @offsetOf(IBook, "nodes");
    b.hdr.attr_count = 0;
    b.hdr.attr_off = @offsetOf(IBook, "strings");
    b.hdr.stylesheet_count = 0;
    b.hdr.stylesheet_off = @offsetOf(IBook, "strings");
    b.hdr.image_count = 3;
    b.hdr.image_off = @offsetOf(IBook, "images");
    b.hdr.string_off = @offsetOf(IBook, "strings");
    b.hdr.string_size = b.strings.len;
    b.hdr.image_pool_off = @offsetOf(IBook, "pool");
    b.hdr.image_pool_size = b.pool.len;
    b.hdr.cover_image_index = fw_book.k_book_nil;

    b.chapters[0].root_node = 0;
    b.nodes[0].kind = fw_book.k_book_node_text;
    b.nodes[0].text_off = 0;
    b.nodes[0].first_child = fw_book.k_book_nil;
    b.nodes[0].next_sibling = fw_book.k_book_nil;

    b.images[0] = ibookImg(k_img0_w, k_img0_h, 0, k_img0_bytes);
    b.images[1] = ibookImg(k_img1_w, k_img1_h, k_img1_off, (@as(u32, k_img1_w) * k_img1_h) / 2);
    b.images[2] = ibookImgGray8(k_img2_w, k_img2_h, k_img2_off, k_img2_bytes);
    ibookPack(&b.pool, 0, k_img0_w, k_img0_h);
    ibookPack(&b.pool, k_img1_off, k_img1_w, k_img1_h);
    ibookPackGray8(&b.pool, k_img2_off, k_img2_w, k_img2_h);

    const bytes = std.mem.asBytes(b);
    b.hdr.crc32_val = ibookCrc32(bytes[@sizeOf(fw_book.BookHeader)..]);
}

fn ibookRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) ra8_err_t {
    _ = ctx;
    if (s_ibook_fault_armed and offset >= s_ibook_fault_off) {
        return k_ra8_err_validation_failed;
    }
    if (offset + len > s_ibook_len) {
        return k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], s_ibook_bytes.?[off..][0..len]);
    return k_ra8_ok;
}

fn ibookBindPaged(
    psrc: *fw_book.BookSrc,
    vs: *fw_mem.vsource.Registry,
    objs: []fw_mem.vsource.Obj,
    vm: *fw_mem.vmem.State,
) !void {
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.init(vs, objs).code());
    var oid: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.addPaged(vs, ibookRead, null, 0, s_ibook_len, &oid).code());

    const cfg: fw_mem.vmem.Cfg = .{
        .frame_mem = &s_ib_frames,
        .frame_bytes = k_ib_frame_bytes,
        .frame_count = k_ib_frame_count,
        .meta = &s_ib_meta,
        .keys = &s_ib_keys,
        .buckets = &s_ib_buckets,
        .bucket_count = k_ib_buckets,
        .loader = fw_mem.vsourceLoader,
        .loader_ctx = vs,
    };
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.init(vm, &cfg).code());
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_paged(psrc, vm, oid, k_ib_frame_bytes, s_ibook_len));
}

fn verifyRect(iw: u32, x: u32, y: u32, w: u32, h: u32, out: []const u8, stride: u32) !void {
    for (0..h) |r| {
        for (0..w) |col| {
            try std.testing.expectEqual(
                ibookExpectG8(iw, x + @as(u32, @intCast(col)), y + @as(u32, @intCast(r))),
                out[r * stride + col],
            );
        }
    }
}

fn verifyRectG8(iw: u32, x: u32, y: u32, w: u32, h: u32, out: []const u8, stride: u32) !void {
    for (0..h) |r| {
        for (0..w) |col| {
            try std.testing.expectEqual(
                ibookG8(iw, x + @as(u32, @intCast(col)), y + @as(u32, @intCast(r))),
                out[r * stride + col],
            );
        }
    }
}

fn rectBoth(
    rsrc: *const fw_book.BookSrc,
    psrc: *const fw_book.BookSrc,
    img: *const fw_book.BookImage,
    iw: u32,
    x: u32,
    y: u32,
    w: u32,
    h: u32,
) !void {
    var s_out_r: [k_out_cap]u8 = @splat(k_fill_poison_a);
    var s_out_p: [k_out_cap]u8 = @splat(k_fill_poison_b);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(rsrc, img, x, y, w, h, &s_out_r, w));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(psrc, img, x, y, w, h, &s_out_p, w));
    try verifyRect(iw, x, y, w, h, &s_out_r, w);
    const n = @as(usize, w) * @as(usize, h);
    try std.testing.expectEqualSlices(u8, s_out_r[0..n], s_out_p[0..n]);
}

test "book_src_image descriptor read" {
    var s_book: IBook = undefined;
    ibookSetup(&s_book);
    s_ibook_bytes = @ptrCast(&s_book);
    s_ibook_len = @sizeOf(IBook);
    s_ibook_fault_armed = false;

    try std.testing.expectEqual(k_ra8_ok, fw_book.book_validate(&s_book, @sizeOf(IBook)));

    var rsrc = std.mem.zeroes(fw_book.BookSrc);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &s_book, @sizeOf(IBook)));

    var img = std.mem.zeroes(fw_book.BookImage);
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_image(null, 0, &img));
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_image(&rsrc, 0, null));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fw_book.book_src_image(&rsrc, 3, &img));

    const inl = fw_book.book_images(&s_book);
    for (0..s_book.hdr.image_count) |i| {
        var got = std.mem.zeroes(fw_book.BookImage);
        try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image(&rsrc, @intCast(i), &got));
        try std.testing.expectEqualSlices(u8, std.mem.asBytes(&inl[i]), std.mem.asBytes(&got));
    }

    var objs: [1]fw_mem.vsource.Obj = undefined;
    var vs = std.mem.zeroes(fw_mem.vsource.Registry);
    var vm = std.mem.zeroes(fw_mem.vmem.State);
    var psrc = std.mem.zeroes(fw_book.BookSrc);
    try ibookBindPaged(&psrc, &vs, &objs, &vm);
    for (0..s_book.hdr.image_count) |i| {
        var got = std.mem.zeroes(fw_book.BookImage);
        try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image(&psrc, @intCast(i), &got));
        try std.testing.expectEqualSlices(u8, std.mem.asBytes(&inl[i]), std.mem.asBytes(&got));
    }
}

test "book_src_image_rect unpack matches" {
    var s_book: IBook = undefined;
    ibookSetup(&s_book);
    s_ibook_bytes = @ptrCast(&s_book);
    s_ibook_len = @sizeOf(IBook);
    s_ibook_fault_armed = false;

    var rsrc = std.mem.zeroes(fw_book.BookSrc);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &s_book, @sizeOf(IBook)));
    var objs: [1]fw_mem.vsource.Obj = undefined;
    var vs = std.mem.zeroes(fw_mem.vsource.Registry);
    var vm = std.mem.zeroes(fw_mem.vmem.State);
    var psrc = std.mem.zeroes(fw_book.BookSrc);
    try ibookBindPaged(&psrc, &vs, &objs, &vm);

    var img0 = std.mem.zeroes(fw_book.BookImage);
    var img1 = std.mem.zeroes(fw_book.BookImage);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image(&rsrc, 0, &img0));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image(&rsrc, 1, &img1));

    try rectBoth(&rsrc, &psrc, &img0, k_img0_w, 0, 0, k_img0_w, k_img0_h);
    try rectBoth(&rsrc, &psrc, &img1, k_img1_w, 0, 0, k_img1_w, k_img1_h);

    var s_out: [k_out_cap]u8 = @splat(k_fill_poison_a);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(&rsrc, &img0, 1, 1, 3, 2, &s_out, k_img0_w));
    try verifyRect(k_img0_w, 1, 1, 3, 2, &s_out, k_img0_w);

    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, &hits, &miss, &evic).code());
    try std.testing.expect(miss > 0);
    try std.testing.expect(evic > 0);
}

test "book_src_image_rect bound guards (MC/DC)" {
    var s_book: IBook = undefined;
    ibookSetup(&s_book);
    s_ibook_bytes = @ptrCast(&s_book);
    s_ibook_len = @sizeOf(IBook);
    s_ibook_fault_armed = false;

    var rsrc = std.mem.zeroes(fw_book.BookSrc);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &s_book, @sizeOf(IBook)));
    var img = std.mem.zeroes(fw_book.BookImage);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image(&rsrc, 0, &img));

    var s_out: [k_out_cap]u8 = @splat(0);

    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_image_rect(null, &img, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w));
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_image_rect(&rsrc, null, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w));
    try std.testing.expectEqual(k_ra8_err_null_ptr, fw_book.book_src_image_rect(&rsrc, &img, 0, 0, k_img0_w, k_img0_h, null, k_img0_w));

    var svg = img;
    svg.format = @intCast(fw_book.k_book_image_svg);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fw_book.book_src_image_rect(&rsrc, &svg, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w));

    var g8 = img;
    g8.pixel_format = @intCast(fw_book.k_book_pixfmt_gray8);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(&rsrc, &g8, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w));

    var unk = img;
    unk.pixel_format = @intCast(fw_book.k_book_pixfmt_gray8 + 1);
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fw_book.book_src_image_rect(&rsrc, &unk, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w));

    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(&rsrc, &img, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fw_book.book_src_image_rect(&rsrc, &img, 0, 0, 0, k_img0_h, &s_out, k_img0_w));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fw_book.book_src_image_rect(&rsrc, &img, 0, 0, k_img0_w, 0, &s_out, k_img0_w));
    try std.testing.expectEqual(k_ra8_err_invalid_arg, fw_book.book_src_image_rect(&rsrc, &img, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w - 1));

    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(&rsrc, &img, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w));
    try std.testing.expectEqual(k_ra8_err_out_of_range, fw_book.book_src_image_rect(&rsrc, &img, 1, 0, k_img0_w, k_img0_h, &s_out, k_img0_w));
    try std.testing.expectEqual(k_ra8_err_out_of_range, fw_book.book_src_image_rect(&rsrc, &img, 0, 1, k_img0_w, k_img0_h, &s_out, k_img0_w));
}

test "book_src_image_rect gray8 full-resolution read" {
    var s_book: IBook = undefined;
    ibookSetup(&s_book);
    s_ibook_bytes = @ptrCast(&s_book);
    s_ibook_len = @sizeOf(IBook);
    s_ibook_fault_armed = false;

    try std.testing.expectEqual(k_ra8_ok, fw_book.book_validate(&s_book, @sizeOf(IBook)));

    var rsrc = std.mem.zeroes(fw_book.BookSrc);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &s_book, @sizeOf(IBook)));
    var objs: [1]fw_mem.vsource.Obj = undefined;
    var vs = std.mem.zeroes(fw_mem.vsource.Registry);
    var vm = std.mem.zeroes(fw_mem.vmem.State);
    var psrc = std.mem.zeroes(fw_book.BookSrc);
    try ibookBindPaged(&psrc, &vs, &objs, &vm);

    var img2 = std.mem.zeroes(fw_book.BookImage);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image(&rsrc, 2, &img2));
    try std.testing.expectEqual(@as(u8, @intCast(fw_book.k_book_image_gray4)), img2.format);
    try std.testing.expectEqual(@as(u8, @intCast(fw_book.k_book_pixfmt_gray8)), fw_book.book_image_pixfmt(&img2));
    try std.testing.expectEqual(@as(u32, k_img2_w) * k_img2_h, img2.raw_size);

    var s_out_r: [k_out_cap]u8 = @splat(k_fill_poison_a);
    var s_out_p: [k_out_cap]u8 = @splat(k_fill_poison_b);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(&rsrc, &img2, 0, 0, k_img2_w, k_img2_h, &s_out_r, k_img2_w));
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(&psrc, &img2, 0, 0, k_img2_w, k_img2_h, &s_out_p, k_img2_w));
    try verifyRectG8(k_img2_w, 0, 0, k_img2_w, k_img2_h, &s_out_r, k_img2_w);
    const n = @as(usize, k_img2_w) * k_img2_h;
    try std.testing.expectEqualSlices(u8, s_out_r[0..n], s_out_p[0..n]);

    const v0 = ibookG8(k_img2_w, 0, 0);
    try std.testing.expectEqual(v0, s_out_r[0]);
    try std.testing.expect((v0 % 17) != 0);

    var s_out: [k_out_cap]u8 = @splat(k_fill_poison_a);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image_rect(&rsrc, &img2, 3, 1, k_img2_sub_w, 2, &s_out, k_img2_w));
    try verifyRectG8(k_img2_w, 3, 1, k_img2_sub_w, 2, &s_out, k_img2_w);
}

test "book_src_image_rect fault propagation" {
    var s_book: IBook = undefined;
    ibookSetup(&s_book);
    s_ibook_bytes = @ptrCast(&s_book);
    s_ibook_len = @sizeOf(IBook);
    s_ibook_fault_armed = false;

    var rsrc = std.mem.zeroes(fw_book.BookSrc);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_resident(&rsrc, &s_book, @sizeOf(IBook)));

    var s_out: [k_out_cap]u8 = @splat(0);
    var past = std.mem.zeroes(fw_book.BookImage);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image(&rsrc, 0, &past));
    past.data_off = s_book.pool.len;
    try std.testing.expectEqual(k_ra8_err_out_of_range, fw_book.book_src_image_rect(&rsrc, &past, 0, 0, k_img0_w, 1, &s_out, k_img0_w));

    var objs: [1]fw_mem.vsource.Obj = undefined;
    var vs = std.mem.zeroes(fw_mem.vsource.Registry);
    var vm = std.mem.zeroes(fw_mem.vmem.State);
    var psrc = std.mem.zeroes(fw_book.BookSrc);
    try ibookBindPaged(&psrc, &vs, &objs, &vm);

    var img0 = std.mem.zeroes(fw_book.BookImage);
    try std.testing.expectEqual(k_ra8_ok, fw_book.book_src_image(&psrc, 0, &img0));

    s_ibook_fault_off = k_ib_frame_bytes * 2;
    s_ibook_fault_armed = true;
    const e = fw_book.book_src_image_rect(&psrc, &img0, 0, 0, k_img0_w, k_img0_h, &s_out, k_img0_w);
    try std.testing.expect(e != k_ra8_ok);
    s_ibook_fault_armed = false;
}

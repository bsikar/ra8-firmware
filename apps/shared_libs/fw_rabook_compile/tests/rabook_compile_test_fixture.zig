//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig RABOOK1 compiler test fixture (types, arenas, populate, verify).

const std = @import("std");
const t = @import("fw_rabook_compile").t;

pub const k_ra8_test_rabook_chapter_cap: u32 = 8;
pub const k_ra8_test_rabook_node_cap: u32 = 64;
pub const k_ra8_test_rabook_attr_cap: u32 = 32;
pub const k_ra8_test_rabook_style_cap: u32 = 4;
pub const k_ra8_test_rabook_image_cap: u32 = 8;
pub const k_ra8_test_rabook_string_cap: u32 = 1024;
pub const k_ra8_test_rabook_imgpool_cap: u32 = 256;
pub const k_ra8_test_rabook_out_cap: u32 = 4096;

pub const k_ra8_test_rabook_img_w: u16 = 2;
pub const k_ra8_test_rabook_img_h: u16 = 2;

pub const ra8_test_rabook_fixture_t = extern struct {
    chapters: [k_ra8_test_rabook_chapter_cap]t.BookChapter = undefined,
    nodes: [k_ra8_test_rabook_node_cap]t.BookNode = undefined,
    attrs: [k_ra8_test_rabook_attr_cap]t.BookAttr = undefined,
    styles: [k_ra8_test_rabook_style_cap]t.BookStylesheet = undefined,
    images: [k_ra8_test_rabook_image_cap]t.BookImage = undefined,
    strpool: [k_ra8_test_rabook_string_cap]u8 = @splat(0),
    imgpool: [k_ra8_test_rabook_imgpool_cap]u8 = @splat(0),
    out: [k_ra8_test_rabook_out_cap]u8 = @splat(0),
    stream_out: [k_ra8_test_rabook_out_cap]u8 = @splat(0),
    expected: [k_ra8_test_rabook_out_cap]u8 = @splat(0),
    external_pool: [k_ra8_test_rabook_imgpool_cap]u8 = @splat(0),
};

pub const ra8_test_rabook_roundtrip_t = extern struct {
    blob: ?*const anyopaque = null,
    blob_len: u32 = 0,
    body_idx: u32 = 0,
    p_idx: u32 = 0,
    text_idx: u32 = 0,
    img_idx: u32 = 0,
    body_name: u32 = 0,
};

extern fn rabook_compile_init(ctx: *t.Ctx, buf: *const t.Buffers) callconv(.c) t.ra8_err_t;
extern fn fw_rabook_intern(ctx: *t.Ctx, str: [*:0]const u8) callconv(.c) u32;
extern fn fw_rabook_add_element(ctx: *t.Ctx, name_off: u32, attrs: ?[*]const t.BookAttr, attr_count: u16) callconv(.c) u32;
extern fn fw_rabook_add_text(ctx: *t.Ctx, text_off: u32) callconv(.c) u32;
extern fn fw_rabook_link_child(ctx: *t.Ctx, parent: u32, child: u32) callconv(.c) t.ra8_err_t;
extern fn fw_rabook_add_chapter(ctx: *t.Ctx, title_off: u32, href_off: u32, root_node: u32) callconv(.c) u32;
extern fn fw_rabook_add_image(ctx: *t.Ctx, id_off: u32, width: u16, height: u16, format: u8, pixel_format: u8, data: ?[*]const u8, data_size: u32) callconv(.c) u32;
extern fn fw_rabook_add_image_external(ctx: *t.Ctx, id_off: u32, width: u16, height: u16, format: u8, pixel_format: u8, data_size: u32, out_data_off: *u32) callconv(.c) u32;
extern fn fw_rabook_add_stylesheet(ctx: *t.Ctx, source_off: u32, scope_chapter: u32) callconv(.c) u32;
extern fn fw_rabook_set_metadata(ctx: *t.Ctx, title_off: u32, author_off: u32, language_off: u32, identifier_off: u32, cover_image_index: u32) callconv(.c) t.ra8_err_t;

fn assertEq(comptime T: type, expected: T, actual: T) void {
    if (expected != actual) @panic("rabook_compile_test_fixture assertion failed");
}

fn assertStrEq(actual: [*:0]const u8, expected: []const u8) void {
    const span = std.mem.span(actual);
    if (!std.mem.eql(u8, span, expected)) @panic("rabook_compile_test_fixture string mismatch");
}

fn bookHeader(base: *const anyopaque) *const t.BookHeader {
    return @ptrCast(@alignCast(base));
}

fn bookAt(base: *const anyopaque, off: u32) [*]const u8 {
    return @as([*]const u8, @ptrCast(base)) + off;
}

fn bookString(base: *const anyopaque, off: u32) [*:0]const u8 {
    return @ptrCast(bookAt(base, bookHeader(base).string_off + off));
}

pub fn ra8_test_rabook_buffers(fixture: *ra8_test_rabook_fixture_t) t.Buffers {
    return .{
        .chapters = &fixture.chapters,
        .chapter_cap = k_ra8_test_rabook_chapter_cap,
        .nodes = &fixture.nodes,
        .node_cap = k_ra8_test_rabook_node_cap,
        .attrs = &fixture.attrs,
        .attr_cap = k_ra8_test_rabook_attr_cap,
        .stylesheets = &fixture.styles,
        .stylesheet_cap = k_ra8_test_rabook_style_cap,
        .images = &fixture.images,
        .image_cap = k_ra8_test_rabook_image_cap,
        .string_pool = &fixture.strpool,
        .string_cap = k_ra8_test_rabook_string_cap,
        .image_pool = &fixture.imgpool,
        .image_pool_cap = k_ra8_test_rabook_imgpool_cap,
        .out = &fixture.out,
        .out_cap = k_ra8_test_rabook_out_cap,
    };
}

pub fn buffersAs(comptime BufsT: type, fixture: *ra8_test_rabook_fixture_t) BufsT {
    comptime std.debug.assert(@sizeOf(BufsT) == @sizeOf(t.Buffers));
    const b = ra8_test_rabook_buffers(fixture);
    return std.mem.bytesAsValue(BufsT, std.mem.asBytes(&b)).*;
}

pub fn ra8_test_rabook_init(fixture: *ra8_test_rabook_fixture_t, ctx_opaque: *anyopaque) void {
    const cx: *t.Ctx = @ptrCast(@alignCast(ctx_opaque));
    const buf = ra8_test_rabook_buffers(fixture);
    assertEq(t.ra8_err_t, t.k_ra8_ok, rabook_compile_init(cx, &buf));
}

fn internalAddCover(
    fixture: *ra8_test_rabook_fixture_t,
    ctx: *t.Ctx,
    external_image_pool: bool,
) u32 {
    const s_img_bytes = [_]u8{ 0xF0, 0x0F };
    const img_href = fw_rabook_intern(ctx, "cover.png");
    if (!external_image_pool) {
        return fw_rabook_add_image(
            ctx,
            img_href,
            k_ra8_test_rabook_img_w,
            k_ra8_test_rabook_img_h,
            t.k_book_image_gray4,
            t.k_book_pixfmt_gray4,
            &s_img_bytes,
            s_img_bytes.len,
        );
    }
    var data_off: u32 = 0;
    const idx = fw_rabook_add_image_external(
        ctx,
        img_href,
        k_ra8_test_rabook_img_w,
        k_ra8_test_rabook_img_h,
        t.k_book_image_gray4,
        t.k_book_pixfmt_gray4,
        s_img_bytes.len,
        &data_off,
    );
    assertEq(u32, 0, data_off);
    @memcpy(fixture.external_pool[data_off..][0..s_img_bytes.len], &s_img_bytes);
    return idx;
}

pub fn ra8_test_rabook_populate(
    fixture: *ra8_test_rabook_fixture_t,
    ctx_opaque: *anyopaque,
    roundtrip: *ra8_test_rabook_roundtrip_t,
    external_image_pool: bool,
) void {
    const cx: *t.Ctx = @ptrCast(@alignCast(ctx_opaque));
    assertEq(u32, 0, fw_rabook_intern(cx, ""));

    const title_off = fw_rabook_intern(cx, "The Title");
    const author_off = fw_rabook_intern(cx, "An Author");
    const lang_off = fw_rabook_intern(cx, "en");
    const id_off = fw_rabook_intern(cx, "urn:isbn:123");

    roundtrip.img_idx = internalAddCover(fixture, cx, external_image_pool);
    assertEq(u32, 0, roundtrip.img_idx);

    const css_off = fw_rabook_intern(cx, "p{margin:0}");
    _ = fw_rabook_add_stylesheet(cx, css_off, t.k_book_nil);

    roundtrip.body_name = fw_rabook_intern(cx, "body");
    const p_name = fw_rabook_intern(cx, "p");
    const class_name = fw_rabook_intern(cx, "class");
    const class_val = fw_rabook_intern(cx, "ch");
    const hello_off = fw_rabook_intern(cx, "Hello");

    const body_attrs = [_]t.BookAttr{
        .{ .name_off = class_name, .value_off = class_val },
    };
    roundtrip.body_idx = fw_rabook_add_element(cx, roundtrip.body_name, &body_attrs, 1);
    roundtrip.p_idx = fw_rabook_add_element(cx, p_name, null, 0);
    roundtrip.text_idx = fw_rabook_add_text(cx, hello_off);
    assertEq(t.ra8_err_t, t.k_ra8_ok, fw_rabook_link_child(cx, roundtrip.body_idx, roundtrip.p_idx));
    assertEq(t.ra8_err_t, t.k_ra8_ok, fw_rabook_link_child(cx, roundtrip.p_idx, roundtrip.text_idx));

    assertEq(
        t.ra8_err_t,
        t.k_ra8_ok,
        fw_rabook_set_metadata(cx, title_off, author_off, lang_off, id_off, roundtrip.img_idx),
    );

    const toc1 = fw_rabook_intern(cx, "Chapter One");
    const href1 = fw_rabook_intern(cx, "ch1.xhtml");
    const ch_idx = fw_rabook_add_chapter(cx, toc1, href1, roundtrip.body_idx);
    assertEq(u32, 0, ch_idx);
}

pub fn ra8_test_rabook_verify(roundtrip: *const ra8_test_rabook_roundtrip_t) void {
    const blob = roundtrip.blob orelse @panic("rabook_compile_test_fixture null blob");
    const hdr = bookHeader(blob);
    assertStrEq(bookString(blob, hdr.title_off), "The Title");
    assertStrEq(bookString(blob, hdr.author_off), "An Author");
    assertStrEq(bookString(blob, hdr.language_off), "en");
    assertStrEq(bookString(blob, hdr.identifier_off), "urn:isbn:123");
    assertEq(u32, 1, hdr.chapter_count);
    assertEq(u32, roundtrip.img_idx, hdr.cover_image_index);

    const chapters: [*]const t.BookChapter = @ptrCast(@alignCast(bookAt(blob, hdr.chapter_off)));
    assertStrEq(bookString(blob, chapters[0].title_off), "Chapter One");
    assertStrEq(bookString(blob, chapters[0].href_off), "ch1.xhtml");
    assertEq(u32, roundtrip.body_idx, chapters[0].root_node);

    const nodes: [*]const t.BookNode = @ptrCast(@alignCast(bookAt(blob, hdr.node_off)));
    const body = &nodes[roundtrip.body_idx];
    assertEq(u8, t.k_book_node_element, body.kind);
    assertStrEq(bookString(blob, body.name_off), "body");
    assertEq(u16, 1, body.attr_count);
    assertEq(u32, roundtrip.p_idx, body.first_child);

    const attrs: [*]const t.BookAttr = @ptrCast(@alignCast(bookAt(blob, hdr.attr_off)));
    const attr0 = &attrs[body.first_attr];
    assertStrEq(bookString(blob, attr0.name_off), "class");
    assertStrEq(bookString(blob, attr0.value_off), "ch");

    const para = &nodes[roundtrip.p_idx];
    assertEq(u32, roundtrip.text_idx, para.first_child);
    const text = &nodes[roundtrip.text_idx];
    assertEq(u8, t.k_book_node_text, text.kind);
    assertStrEq(bookString(blob, text.text_off), "Hello");

    assertEq(u32, 1, hdr.image_count);
    const images: [*]const t.BookImage = @ptrCast(@alignCast(bookAt(blob, hdr.image_off)));
    assertEq(u16, k_ra8_test_rabook_img_w, images[0].width);
    assertEq(u16, k_ra8_test_rabook_img_h, images[0].height);
    assertEq(u8, t.k_book_image_gray4, images[0].format);
    assertEq(u32, 2, images[0].data_size);
    assertEq(u32, 2, images[0].raw_size);
    const image_data = bookAt(blob, hdr.image_pool_off + images[0].data_off);
    assertEq(u8, 0xF0, image_data[0]);
    assertEq(u8, 0x0F, image_data[1]);
    assertEq(u32, 1, hdr.stylesheet_count);
}

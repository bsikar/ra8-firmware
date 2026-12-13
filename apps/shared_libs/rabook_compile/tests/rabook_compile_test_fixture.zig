//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared RABOOK1 compiler fixture implementation exporting the C ABI declared in
//! `rabook_compile_test_fixture.h`.

const std = @import("std");
const c = @import("c");

fn assertEq(comptime T: type, expected: T, actual: T) void {
    if (expected != actual) @panic("rabook_compile_test_fixture assertion failed");
}

fn assertStrEq(actual: [*c]const u8, expected: []const u8) void {
    if (actual == null) @panic("rabook_compile_test_fixture null string");
    const span = std.mem.span(@as([*:0]const u8, @ptrCast(actual)));
    if (!std.mem.eql(u8, span, expected)) @panic("rabook_compile_test_fixture string mismatch");
}

pub export fn ra8_test_rabook_buffers(fixture: ?*c.ra8_test_rabook_fixture_t) callconv(.c) c.ra8_rabook_buffers_t {
    const f = fixture orelse @panic("rabook_compile_test_fixture null fixture");
    return .{
        .chapters = &f.chapters,
        .chapter_cap = c.k_ra8_test_rabook_chapter_cap,
        .nodes = &f.nodes,
        .node_cap = c.k_ra8_test_rabook_node_cap,
        .attrs = &f.attrs,
        .attr_cap = c.k_ra8_test_rabook_attr_cap,
        .stylesheets = &f.styles,
        .stylesheet_cap = c.k_ra8_test_rabook_style_cap,
        .images = &f.images,
        .image_cap = c.k_ra8_test_rabook_image_cap,
        .string_pool = &f.strpool,
        .string_cap = c.k_ra8_test_rabook_string_cap,
        .image_pool = &f.imgpool,
        .image_pool_cap = c.k_ra8_test_rabook_imgpool_cap,
        .out = &f.out,
        .out_cap = c.k_ra8_test_rabook_out_cap,
    };
}

pub export fn ra8_test_rabook_init(fixture: ?*c.ra8_test_rabook_fixture_t, ctx: ?*c.ra8_rabook_ctx_t) callconv(.c) void {
    const cx = ctx orelse @panic("rabook_compile_test_fixture null ctx");
    const buf = ra8_test_rabook_buffers(fixture);
    assertEq(c.ra8_err_t, c.k_ra8_ok, c.rabook_compile_init(cx, &buf));
}

fn internalAddCover(
    fixture: *c.ra8_test_rabook_fixture_t,
    ctx: *c.ra8_rabook_ctx_t,
    external_image_pool: bool,
) u32 {
    const s_img_bytes = [_]u8{ 0xF0, 0x0F };
    const img_href = c.ra8_rabook_intern(ctx, "cover.png");
    if (!external_image_pool) {
        return c.ra8_rabook_add_image(
            ctx,
            img_href,
            c.k_ra8_test_rabook_img_w,
            c.k_ra8_test_rabook_img_h,
            c.k_book_image_gray4,
            c.k_book_pixfmt_gray4,
            &s_img_bytes,
            s_img_bytes.len,
        );
    }
    var data_off: u32 = 0;
    const idx = c.ra8_rabook_add_image_external(
        ctx,
        img_href,
        c.k_ra8_test_rabook_img_w,
        c.k_ra8_test_rabook_img_h,
        c.k_book_image_gray4,
        c.k_book_pixfmt_gray4,
        s_img_bytes.len,
        &data_off,
    );
    assertEq(u32, 0, data_off);
    @memcpy(fixture.external_pool[data_off..][0..s_img_bytes.len], &s_img_bytes);
    return idx;
}

pub export fn ra8_test_rabook_populate(
    fixture: ?*c.ra8_test_rabook_fixture_t,
    ctx: ?*c.ra8_rabook_ctx_t,
    roundtrip: ?*c.ra8_test_rabook_roundtrip_t,
    external_image_pool: bool,
) callconv(.c) void {
    const f = fixture orelse @panic("rabook_compile_test_fixture null fixture");
    const cx = ctx orelse @panic("rabook_compile_test_fixture null ctx");
    const rt = roundtrip orelse @panic("rabook_compile_test_fixture null roundtrip");

    assertEq(u32, 0, c.ra8_rabook_intern(cx, ""));

    const title_off = c.ra8_rabook_intern(cx, "The Title");
    const author_off = c.ra8_rabook_intern(cx, "An Author");
    const lang_off = c.ra8_rabook_intern(cx, "en");
    const id_off = c.ra8_rabook_intern(cx, "urn:isbn:123");

    rt.img_idx = internalAddCover(f, cx, external_image_pool);
    assertEq(u32, 0, rt.img_idx);

    const css_off = c.ra8_rabook_intern(cx, "p{margin:0}");
    _ = c.ra8_rabook_add_stylesheet(cx, css_off, c.k_book_nil);

    rt.body_name = c.ra8_rabook_intern(cx, "body");
    const p_name = c.ra8_rabook_intern(cx, "p");
    const class_name = c.ra8_rabook_intern(cx, "class");
    const class_val = c.ra8_rabook_intern(cx, "ch");
    const hello_off = c.ra8_rabook_intern(cx, "Hello");

    const body_attrs = [_]c.book_attr_t{
        .{ .name_off = class_name, .value_off = class_val },
    };
    rt.body_idx = c.ra8_rabook_add_element(cx, rt.body_name, &body_attrs, 1);
    rt.p_idx = c.ra8_rabook_add_element(cx, p_name, null, 0);
    rt.text_idx = c.ra8_rabook_add_text(cx, hello_off);
    assertEq(c.ra8_err_t, c.k_ra8_ok, c.ra8_rabook_link_child(cx, rt.body_idx, rt.p_idx));
    assertEq(c.ra8_err_t, c.k_ra8_ok, c.ra8_rabook_link_child(cx, rt.p_idx, rt.text_idx));

    assertEq(
        c.ra8_err_t,
        c.k_ra8_ok,
        c.ra8_rabook_set_metadata(cx, title_off, author_off, lang_off, id_off, rt.img_idx),
    );

    const toc1 = c.ra8_rabook_intern(cx, "Chapter One");
    const href1 = c.ra8_rabook_intern(cx, "ch1.xhtml");
    const ch_idx = c.ra8_rabook_add_chapter(cx, toc1, href1, rt.body_idx);
    assertEq(u32, 0, ch_idx);
}

pub export fn ra8_test_rabook_verify(roundtrip: ?*const c.ra8_test_rabook_roundtrip_t) callconv(.c) void {
    const rt = roundtrip orelse @panic("rabook_compile_test_fixture null roundtrip");
    const blob = rt.blob orelse @panic("rabook_compile_test_fixture null blob");

    const hdr = c.book_header(blob);
    assertStrEq(c.book_string(blob, hdr.*.title_off), "The Title");
    assertStrEq(c.book_string(blob, hdr.*.author_off), "An Author");
    assertStrEq(c.book_string(blob, hdr.*.language_off), "en");
    assertStrEq(c.book_string(blob, hdr.*.identifier_off), "urn:isbn:123");
    assertEq(u32, 1, hdr.*.chapter_count);
    assertEq(u32, rt.img_idx, hdr.*.cover_image_index);

    const chapters = c.book_chapters(blob);
    assertStrEq(c.book_string(blob, chapters[0].title_off), "Chapter One");
    assertStrEq(c.book_string(blob, chapters[0].href_off), "ch1.xhtml");
    assertEq(u32, rt.body_idx, chapters[0].root_node);

    const nodes = c.book_nodes(blob);
    const body = &nodes[rt.body_idx];
    assertEq(u8, c.k_book_node_element, body.kind);
    assertStrEq(c.book_node_name(blob, body), "body");
    assertEq(u16, 1, body.attr_count);
    assertEq(u32, rt.p_idx, body.first_child);

    const attrs = c.book_attrs(blob);
    const attr0 = &attrs[body.first_attr];
    assertStrEq(c.book_string(blob, attr0.name_off), "class");
    assertStrEq(c.book_string(blob, attr0.value_off), "ch");

    const para = &nodes[rt.p_idx];
    assertEq(u32, rt.text_idx, para.first_child);
    const text = &nodes[rt.text_idx];
    assertEq(u8, c.k_book_node_text, text.kind);
    assertStrEq(c.book_node_text(blob, text), "Hello");

    assertEq(u32, 1, hdr.*.image_count);
    const images = c.book_images(blob);
    assertEq(u16, c.k_ra8_test_rabook_img_w, images[0].width);
    assertEq(u16, c.k_ra8_test_rabook_img_h, images[0].height);
    assertEq(u8, c.k_book_image_gray4, images[0].format);
    assertEq(u32, 2, images[0].data_size);
    assertEq(u32, 2, images[0].raw_size);
    const image_data = c.book_image_data(blob, &images[0]);
    assertEq(u8, 0xF0, image_data[0]);
    assertEq(u8, 0x0F, image_data[1]);
    assertEq(u32, 1, hdr.*.stylesheet_count);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `rabook_compile` core builder (`inc/rabook_compile.h`).

const t = @import("rabook_types");
const impl = @import("rabook_compile.zig");

pub export fn rabook_compile_init(ctx_opt: ?*t.Ctx, buf_opt: ?*const t.Buffers) callconv(.c) t.ra8_err_t {
    return impl.rabook_compile_init(ctx_opt, buf_opt);
}
pub export fn fw_rabook_intern(ctx_opt: ?*t.Ctx, str_opt: ?[*:0]const u8) callconv(.c) u32 {
    return impl.fw_rabook_intern(ctx_opt, str_opt);
}
pub export fn fw_rabook_add_element(
    ctx_opt: ?*t.Ctx,
    name_off: u32,
    attrs_opt: ?[*]const t.BookAttr,
    attr_count: u16,
) callconv(.c) u32 {
    return impl.fw_rabook_add_element(ctx_opt, name_off, attrs_opt, attr_count);
}
pub export fn fw_rabook_add_text(ctx_opt: ?*t.Ctx, text_off: u32) callconv(.c) u32 {
    return impl.fw_rabook_add_text(ctx_opt, text_off);
}
pub export fn fw_rabook_link_child(ctx_opt: ?*t.Ctx, parent: u32, child: u32) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_link_child(ctx_opt, parent, child);
}
pub export fn fw_rabook_link_sibling(ctx_opt: ?*t.Ctx, previous_node: u32, next_sibling: u32) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_link_sibling(ctx_opt, previous_node, next_sibling);
}
pub export fn fw_rabook_add_chapter(ctx_opt: ?*t.Ctx, title_off: u32, href_off: u32, root_node: u32) callconv(.c) u32 {
    return impl.fw_rabook_add_chapter(ctx_opt, title_off, href_off, root_node);
}
pub export fn fw_rabook_add_image(
    ctx_opt: ?*t.Ctx,
    id_off: u32,
    width: u16,
    height: u16,
    format: u8,
    pixel_format: u8,
    data_opt: ?[*]const u8,
    data_size: u32,
) callconv(.c) u32 {
    return impl.fw_rabook_add_image(ctx_opt, id_off, width, height, format, pixel_format, data_opt, data_size);
}
pub export fn fw_rabook_add_image_external(
    ctx_opt: ?*t.Ctx,
    id_off: u32,
    width: u16,
    height: u16,
    format: u8,
    pixel_format: u8,
    data_size: u32,
    out_data_off_opt: ?*u32,
) callconv(.c) u32 {
    return impl.fw_rabook_add_image_external(ctx_opt, id_off, width, height, format, pixel_format, data_size, out_data_off_opt);
}
pub export fn fw_rabook_add_stylesheet(ctx_opt: ?*t.Ctx, source_off: u32, scope_chapter: u32) callconv(.c) u32 {
    return impl.fw_rabook_add_stylesheet(ctx_opt, source_off, scope_chapter);
}
pub export fn fw_rabook_set_metadata(
    ctx_opt: ?*t.Ctx,
    title_off: u32,
    author_off: u32,
    language_off: u32,
    identifier_off: u32,
    cover_image_index: u32,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_set_metadata(ctx_opt, title_off, author_off, language_off, identifier_off, cover_image_index);
}

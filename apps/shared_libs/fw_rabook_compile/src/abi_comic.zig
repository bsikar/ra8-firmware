//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `fw_rabook_comic_*` (`inc/fw_rabook_comic.h`).

const t = @import("rabook_types");
const impl = @import("fw_rabook_comic.zig");

pub export fn fw_rabook_comic_init(
    comic_opt: ?*impl.Comic,
    ws_opt: ?*const impl.ComicWorkspace,
    image_read_opt: ?t.ImageReadFn,
    image_write_opt: ?t.ComicWriteAtFn,
    image_ctx_opt: ?*anyopaque,
    max_image_edge: u16,
    pixel_format: u8,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_comic_init(comic_opt, ws_opt, image_read_opt, image_write_opt, image_ctx_opt, max_image_edge, pixel_format);
}

pub export fn fw_rabook_comic_add_page(
    comic_opt: ?*impl.Comic,
    page_id_opt: ?[*:0]const u8,
    source_opt: ?[*]const u8,
    source_size: usize,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_comic_add_page(comic_opt, page_id_opt, source_opt, source_size);
}

pub export fn fw_rabook_comic_finish(
    comic_opt: ?*impl.Comic,
    metadata: ?*const impl.ComicMetadata,
    write_opt: ?t.WriteFn,
    write_ctx_opt: ?*anyopaque,
    out_len_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    return impl.fw_rabook_comic_finish(comic_opt, metadata, write_opt, write_ctx_opt, out_len_opt);
}

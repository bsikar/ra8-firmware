//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `fw_rabook_pipeline`.

const t = @import("rabook_types");
const impl = @import("fw_rabook_pipeline.zig");

pub export fn priv_rabook_pipeline_check_common(
    epub_opt: ?*const t.EpubBook,
    bufs_opt: ?*const t.Buffers,
    scr_opt: ?*const t.PipelineScratch,
) callconv(.c) t.ra8_err_t {
    return impl.priv_rabook_pipeline_check_common(epub_opt, bufs_opt, scr_opt);
}

pub export fn rabook_compile_from_epub_to_buffer(
    epub_opt: ?*t.EpubBook,
    bufs_opt: ?*const t.Buffers,
    scr_opt: ?*const t.PipelineScratch,
    out_blob_opt: ?*?[*]const u8,
    out_len_opt: ?*u32,
) callconv(.c) t.ra8_err_t {
    return impl.rabook_compile_from_epub_to_buffer(epub_opt, bufs_opt, scr_opt, out_blob_opt, out_len_opt);
}

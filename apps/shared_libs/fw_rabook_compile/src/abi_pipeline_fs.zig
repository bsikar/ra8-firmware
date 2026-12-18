//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI export for `rabook_compile_from_epub`.

const t = @import("rabook_types");
const impl = @import("fw_rabook_pipeline_fs.zig");

pub export fn rabook_compile_from_epub(
    epub_opt: ?*t.EpubBook,
    buffers_opt: ?*const t.Buffers,
    scratch_opt: ?*const t.PipelineScratch,
    mount_opt: ?*anyopaque,
    out_path_opt: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t {
    return impl.rabook_compile_from_epub(epub_opt, buffers_opt, scratch_opt, mount_opt, out_path_opt);
}

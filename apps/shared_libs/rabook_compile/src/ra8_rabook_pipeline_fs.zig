//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Optional `ra8_fs` publication wrapper for the RABOOK pipeline
//! (`rabook_compile_from_epub`).

const t = @import("rabook_types");
const ra8_fs = @import("ra8_fs");

const s_tag: [*:0]const u8 = "ra8_rabook_pipeline";

extern fn priv_rabook_pipeline_check_common(
    epub: ?*const t.EpubBook,
    bufs: ?*const t.Buffers,
    scr: ?*const t.PipelineScratch,
) callconv(.c) t.ra8_err_t;

extern fn rabook_compile_from_epub_to_buffer(
    epub: ?*t.EpubBook,
    bufs: ?*const t.Buffers,
    scr: ?*const t.PipelineScratch,
    out_blob: *?[*]const u8,
    out_len: *u32,
) callconv(.c) t.ra8_err_t;

inline fn ra8_fs_write_file(handle: *anyopaque, path: [*:0]const u8, data: ?[*]const u8, len: u32) t.ra8_err_t {
    return ra8_fs.abi.ra8_fs_write_file(@ptrCast(handle), path, data, len);
}

/// Compile an open EPUB and write the resulting RABOOK1 blob to `ra8_fs`.
pub export fn rabook_compile_from_epub(
    epub_opt: ?*t.EpubBook,
    buffers_opt: ?*const t.Buffers,
    scratch_opt: ?*const t.PipelineScratch,
    mount_opt: ?*anyopaque,
    out_path_opt: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t {
    var err = priv_rabook_pipeline_check_common(epub_opt, buffers_opt, scratch_opt);
    if (err != t.k_ra8_ok) return err;
    const mount = mount_opt orelse {
        t.logError(s_tag, "mount is NULL");
        return t.k_ra8_err_null_ptr;
    };
    const out_path = out_path_opt orelse {
        t.logError(s_tag, "out_path is NULL");
        return t.k_ra8_err_null_ptr;
    };

    var blob: ?[*]const u8 = null;
    var blob_len: u32 = 0;
    err = rabook_compile_from_epub_to_buffer(epub_opt, buffers_opt, scratch_opt, &blob, &blob_len);
    if (err != t.k_ra8_ok) return err;
    return ra8_fs_write_file(mount, out_path, blob, blob_len);
}

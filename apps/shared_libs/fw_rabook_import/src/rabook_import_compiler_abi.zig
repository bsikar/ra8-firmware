//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `rabook_import_compiler` adapters.

const t = @import("rabook_import_types");
const compiler = @import("rabook_import_compiler.zig");

extern fn rabook_compile_from_epub(
    bk: ?*t.EpubBook,
    bufs: ?*const t.Ra8RabookBuffers,
    scr: ?*const t.Ra8RabookPipelineScratch,
    mount: ?*t.Ra8FsMount,
    out_path: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t;

const impl = compiler.For(rabook_compile_from_epub);

pub export fn rabook_import_compile_adapter(
    compile_ctx: ?*anyopaque,
    mount: ?*t.Ra8FsMount,
    epub_path: ?[*:0]const u8,
    out_path: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t {
    return impl.rabook_import_compile_adapter(compile_ctx, mount, epub_path, out_path);
}

pub export fn rabook_import_compile_adapter_m33(
    compile_ctx: ?*anyopaque,
    mount: ?*t.Ra8FsMount,
    epub_path: ?[*:0]const u8,
    out_path: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t {
    return impl.rabook_import_compile_adapter_m33(compile_ctx, mount, epub_path, out_path);
}

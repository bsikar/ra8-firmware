//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Production adapter binding the import seam to the real compiler (in-core
//! and Cortex-M33 offload with optional in-core fallback).
//! Ported from src/rabook_import_compiler.c behind inc/rabook_import_compiler.h.

const std = @import("std");
const t = @import("rabook_import_types");

const s_tag: [:0]const u8 = "rabook_import_compiler";

const ImportStream = struct {
    file: ?*t.Ra8FsFile = null,
    obj: t.Ra8VsourceObj = .{},
    vsrc: t.Ra8Vsource = .{},
    st: t.Ra8VmemStream = .{},
};

fn internalSourceRead(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?[*]u8,
    len: u32,
) callconv(.c) t.ra8_err_t {
    const c = ctx orelse {
        t.logError(s_tag, "source_read: ctx");
        return t.k_ra8_err_null_ptr;
    };
    const dst = buf orelse {
        t.logError(s_tag, "source_read: buf");
        return t.k_ra8_err_null_ptr;
    };
    if (offset > std.math.maxInt(u32)) return t.k_ra8_err_out_of_range;

    const file: *t.Ra8FsFile = @ptrCast(@alignCast(c));
    var err = t.ra8_fs_seek(file, @intCast(@as(u32, @intCast(offset))));
    if (err != t.k_ra8_ok) return err;
    var got: u32 = 0;
    err = t.ra8_fs_read(file, dst, len, &got);
    if (err != t.k_ra8_ok) return err;
    if (got != len) return t.k_ra8_err_hw_error;
    return t.k_ra8_ok;
}

fn internalCacheBind(
    ctx: *const t.RabookImportCompilerCtx,
    ss: *ImportStream,
    size: u32,
) t.ra8_err_t {
    const cache = ctx.cache orelse {
        t.logError(s_tag, "cache");
        return t.k_ra8_err_null_ptr;
    };
    const file = ss.file orelse {
        t.logError(s_tag, "file");
        return t.k_ra8_err_null_ptr;
    };
    var err = t.ra8_vsource_init(&ss.vsrc, @ptrCast(&ss.obj), 1);
    if (err != t.k_ra8_ok) return err;

    var oid: u32 = 0;
    err = t.ra8_vsource_add_paged(&ss.vsrc, internalSourceRead, file, 0, size, &oid);
    if (err != t.k_ra8_ok) return err;

    const cfg: t.Ra8VmemCfg = .{
        .frame_mem = ctx.cache_frames,
        .frame_bytes = ctx.cache_frame_bytes,
        .frame_count = ctx.cache_frame_count,
        .meta = ctx.cache_meta,
        .keys = ctx.cache_keys,
        .buckets = ctx.cache_buckets,
        .bucket_count = ctx.cache_bucket_count,
        .loader = t.ra8_vsource_loader,
        .loader_ctx = &ss.vsrc,
    };
    cache.* = .{};
    err = t.fw_vmem_init(cache, &cfg);
    if (err != t.k_ra8_ok) return err;
    return t.fw_vmem_stream_init(&ss.st, cache, oid, size);
}

fn internalStreamOpen(
    ctx: *const t.RabookImportCompilerCtx,
    mount: *t.Ra8FsMount,
    epub_path: [*:0]const u8,
    ss: *ImportStream,
) t.ra8_err_t {
    const epub_book = ctx.epub orelse {
        t.logError(s_tag, "epub");
        return t.k_ra8_err_null_ptr;
    };
    var err = t.ra8_fs_open(mount, epub_path, t.k_ra8_fs_mode_read, &ss.file);
    if (err != t.k_ra8_ok) return err;

    var size64: u64 = 0;
    _ = t.ra8_fs_size(ss.file, &size64);
    const size: u32 = if (size64 <= std.math.maxInt(u32)) @intCast(size64) else 0;
    err = internalCacheBind(ctx, ss, size);
    if (err == t.k_ra8_ok) {
        const media: t.EpubStreamMedia = .{
            .read = t.fw_vmem_stream_read,
            .ctx = &ss.st,
            .size = size,
        };
        err = t.epub_open_streamed(&media, epub_path, epub_book);
    }
    if (err != t.k_ra8_ok) {
        _ = t.ra8_fs_close(ss.file);
        ss.file = null;
    }
    return err;
}

pub fn For(comptime compileFromEpub: anytype) type {
    return struct {
        pub fn rabook_import_compile_adapter(
            compile_ctx: ?*anyopaque,
            mount: ?*t.Ra8FsMount,
            epub_path: ?[*:0]const u8,
            out_path: ?[*:0]const u8,
        ) callconv(.c) t.ra8_err_t {
            const cctx = compile_ctx orelse {
                t.logError(s_tag, "compile_ctx");
                return t.k_ra8_err_null_ptr;
            };
            const m = mount orelse {
                t.logError(s_tag, "mount");
                return t.k_ra8_err_null_ptr;
            };
            const epath = epub_path orelse {
                t.logError(s_tag, "epub_path");
                return t.k_ra8_err_null_ptr;
            };
            const opath = out_path orelse {
                t.logError(s_tag, "out_path");
                return t.k_ra8_err_null_ptr;
            };

            const ctx: *const t.RabookImportCompilerCtx = @ptrCast(@alignCast(cctx));
            var ss: ImportStream = .{};
            var err = internalStreamOpen(ctx, m, epath, &ss);
            if (err != t.k_ra8_ok) return err;

            err = compileFromEpub(ctx.epub, ctx.bufs, ctx.scr, m, opath);
            const cerr = t.epub_close(ctx.epub);
            _ = t.ra8_fs_close(ss.file);
            if (err != t.k_ra8_ok) return err;
            return cerr;
        }

        fn internalReadWholeFile(
            mount: *t.Ra8FsMount,
            path: [*:0]const u8,
            buf: ?[*]u8,
            cap: u32,
            out_len: *u32,
        ) t.ra8_err_t {
            var file: ?*t.Ra8FsFile = null;
            var err = t.ra8_fs_open(mount, path, t.k_ra8_fs_mode_read, &file);
            if (err != t.k_ra8_ok) return err;

            var size64: u64 = 0;
            _ = t.ra8_fs_size(file, &size64);
            const size: u32 = if (size64 <= std.math.maxInt(u32)) @intCast(size64) else std.math.maxInt(u32);
            if (size > cap) {
                _ = t.ra8_fs_close(file);
                return t.k_ra8_err_no_mem;
            }
            err = t.ra8_fs_read(file, buf, cap, out_len);
            const cerr = t.ra8_fs_close(file);
            if (err != t.k_ra8_ok) return err;
            return cerr;
        }

        fn internalDispatchAndCache(
            ctx: *const t.RabookImportCompilerM33Ctx,
            epub_len: u32,
            mount: *t.Ra8FsMount,
            out_path: [*:0]const u8,
        ) t.ra8_err_t {
            const dispatch_fn = ctx.dispatch orelse return t.k_ra8_err_null_ptr;
            var blob_len: u32 = 0;
            var err = dispatch_fn(
                ctx.dispatch_ctx,
                ctx.epub_load_buf,
                epub_len,
                ctx.blob_buf,
                ctx.blob_cap,
                &blob_len,
            );
            if (err != t.k_ra8_ok) return err;

            err = t.book_validate(ctx.blob_buf, blob_len);
            if (err != t.k_ra8_ok) return err;
            return t.ra8_fs_write_file(mount, out_path, ctx.blob_buf, blob_len);
        }

        fn internalIsDispatchFailure(err: t.ra8_err_t) bool {
            return (err == t.k_ra8_err_hw_error) or (err == t.k_ra8_err_no_mem);
        }

        fn internalFallbackOrPropagate(
            ctx: *const t.RabookImportCompilerM33Ctx,
            err: t.ra8_err_t,
            mount: *t.Ra8FsMount,
            epub_path: [*:0]const u8,
            out_path: [*:0]const u8,
        ) t.ra8_err_t {
            if (!internalIsDispatchFailure(err)) return err;
            const fb = ctx.fallback orelse return err;
            t.logWarn(s_tag, "M33 offload failed; compiling in-core instead");
            return rabook_import_compile_adapter(@ptrCast(fb), mount, epub_path, out_path);
        }

        fn internalOffloadOrFallback(
            ctx: *const t.RabookImportCompilerM33Ctx,
            epub_len: u32,
            mount: *t.Ra8FsMount,
            epub_path: [*:0]const u8,
            out_path: [*:0]const u8,
        ) t.ra8_err_t {
            const err = internalDispatchAndCache(ctx, epub_len, mount, out_path);
            if (err == t.k_ra8_ok) return t.k_ra8_ok;
            return internalFallbackOrPropagate(ctx, err, mount, epub_path, out_path);
        }

        pub fn rabook_import_compile_adapter_m33(
            compile_ctx: ?*anyopaque,
            mount: ?*t.Ra8FsMount,
            epub_path: ?[*:0]const u8,
            out_path: ?[*:0]const u8,
        ) callconv(.c) t.ra8_err_t {
            const cctx = compile_ctx orelse {
                t.logError(s_tag, "compile_ctx");
                return t.k_ra8_err_null_ptr;
            };
            const m = mount orelse {
                t.logError(s_tag, "mount");
                return t.k_ra8_err_null_ptr;
            };
            const epath = epub_path orelse {
                t.logError(s_tag, "epub_path");
                return t.k_ra8_err_null_ptr;
            };
            const opath = out_path orelse {
                t.logError(s_tag, "out_path");
                return t.k_ra8_err_null_ptr;
            };

            const ctx: *t.RabookImportCompilerM33Ctx = @ptrCast(@alignCast(cctx));
            if (ctx.dispatch == null) {
                t.logError(s_tag, "dispatch");
                return t.k_ra8_err_null_ptr;
            }

            var epub_len: u32 = 0;
            const err = internalReadWholeFile(m, epath, ctx.epub_load_buf, ctx.epub_load_cap, &epub_len);
            if (err != t.k_ra8_ok) {
                return internalFallbackOrPropagate(ctx, err, m, epath, opath);
            }
            return internalOffloadOrFallback(ctx, epub_len, m, epath, opath);
        }
    };
}

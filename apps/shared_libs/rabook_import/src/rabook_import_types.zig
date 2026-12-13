//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared C-ABI struct layouts, constants, and extern declarations for
//! `apps/shared_libs/rabook_import`.

const std = @import("std");

// ---- ra8_err_t (libs/ra8_core/inc/ra8_err.h, C23 enum : uint16_t) ---------

pub const ra8_err_t = u16;
pub const k_ra8_ok: ra8_err_t = 0;
pub const k_ra8_err_no_mem: ra8_err_t = 0x102;
pub const k_ra8_err_invalid_arg: ra8_err_t = 0x103;
pub const k_ra8_err_invalid_size: ra8_err_t = 0x105;
pub const k_ra8_err_hw_error: ra8_err_t = 0x204;
pub const k_ra8_err_out_of_range: ra8_err_t = 0x208;
pub const k_ra8_err_null_ptr: ra8_err_t = 0x504;

pub extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
pub extern fn ra8_log_emit_warn(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;

pub inline fn logError(tag: [:0]const u8, msg: [:0]const u8) void {
    ra8_log_emit_error(tag.ptr, msg.ptr);
}

pub inline fn logWarn(tag: [:0]const u8, msg: [:0]const u8) void {
    ra8_log_emit_warn(tag.ptr, msg.ptr);
}

// ---- Opaque external handles ----------------------------------------------

pub const Ra8FsMount = opaque {};
pub const Ra8FsFile = opaque {};
pub const EpubBook = opaque {};
pub const Ra8RabookBuffers = opaque {};
pub const Ra8RabookPipelineScratch = opaque {};

// ---- ra8_fs.h -------------------------------------------------------------

pub const k_ra8_fs_mode_read: u8 = 0;

pub extern fn ra8_fs_open(
    handle: ?*Ra8FsMount,
    path: ?[*:0]const u8,
    mode: u8,
    out_file: ?*?*Ra8FsFile,
) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_close(file: ?*Ra8FsFile) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_read(
    file: ?*Ra8FsFile,
    buf: ?[*]u8,
    max_len: u32,
    got_len: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_write_file(
    handle: ?*Ra8FsMount,
    path: ?[*:0]const u8,
    data: ?[*]const u8,
    len: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_seek(file: ?*Ra8FsFile, offset_bytes: u64) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_size(file: ?*const Ra8FsFile, out_bytes: ?*u64) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_unlink(handle: ?*const Ra8FsMount, path: ?[*:0]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_fs_rename(
    handle: ?*const Ra8FsMount,
    old_path: ?[*:0]const u8,
    new_path: ?[*:0]const u8,
) callconv(.c) ra8_err_t;

// ---- epub.h / book.h / ra8_rabook_pipeline.h ------------------------------

pub const EpubStreamReadFn = *const fn (?*anyopaque, u64, ?*anyopaque, u32, ?*u32) callconv(.c) ra8_err_t;

pub const EpubStreamMedia = extern struct {
    read: ?EpubStreamReadFn = null,
    ctx: ?*anyopaque = null,
    size: u64 = 0,
};

pub extern fn epub_open_streamed(
    media: ?*const EpubStreamMedia,
    path: ?[*:0]const u8,
    out_book: ?*EpubBook,
) callconv(.c) ra8_err_t;
pub extern fn epub_close(book: ?*EpubBook) callconv(.c) ra8_err_t;
pub extern fn book_validate(blob: ?[*]const u8, size: usize) callconv(.c) ra8_err_t;
pub extern fn rabook_compile_from_epub(
    book: ?*EpubBook,
    bufs: ?*const Ra8RabookBuffers,
    scr: ?*const Ra8RabookPipelineScratch,
    mount: ?*Ra8FsMount,
    out_path: ?[*:0]const u8,
) callconv(.c) ra8_err_t;

// ---- ra8_mem (vsource / keycache / vmem / vmem_stream) --------------------

pub const Ra8VsourceReadFn = *const fn (?*anyopaque, u64, ?[*]u8, u32) callconv(.c) ra8_err_t;

pub const Ra8VsourceObj = extern struct {
    read: ?Ra8VsourceReadFn = null,
    ctx: ?*anyopaque = null,
    xip: ?[*]const u8 = null,
    base: u64 = 0,
    size: u64 = 0,
};

pub const Ra8Vsource = extern struct {
    objs: ?[*]Ra8VsourceObj = null,
    cap: u32 = 0,
    count: u32 = 0,
};

pub const Ra8KeycacheCell = extern struct {
    prev: i32 = 0,
    next: i32 = 0,
    hash_next: i32 = 0,
    pin_count: u16 = 0,
    seg: u8 = 0,
    valid: u8 = 0,
};

pub const Ra8VmemKey = extern struct {
    object_id: u32 = 0,
    offset: u64 = 0,
};

pub const Ra8VmemLoaderFn = *const fn (?*anyopaque, ?*const Ra8VmemKey, ?[*]u8, u32) callconv(.c) ra8_err_t;
pub const Ra8KeycacheHashFn = *const fn (?*const anyopaque, u32, ?*anyopaque) callconv(.c) u32;
pub const Ra8KeycacheRenderFn = *const fn (?*anyopaque, ?*const anyopaque, ?[*]u8, u32, ?*anyopaque) callconv(.c) ra8_err_t;

pub const Ra8VmemCfg = extern struct {
    frame_mem: ?[*]u8 = null,
    frame_bytes: u32 = 0,
    frame_count: u32 = 0,
    meta: ?[*]Ra8KeycacheCell = null,
    keys: ?[*]Ra8VmemKey = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    loader: ?Ra8VmemLoaderFn = null,
    loader_ctx: ?*anyopaque = null,
    protected_pct: u8 = 0,
};

pub const Ra8KeycacheCfg = extern struct {
    cell_mem: ?[*]u8 = null,
    cell_bytes: u32 = 0,
    cell_count: u32 = 0,
    key_mem: ?[*]u8 = null,
    key_bytes: u32 = 0,
    user_mem: ?[*]u8 = null,
    user_bytes: u32 = 0,
    meta: ?[*]Ra8KeycacheCell = null,
    buckets: ?[*]i32 = null,
    bucket_count: u32 = 0,
    render: ?Ra8KeycacheRenderFn = null,
    render_ctx: ?*anyopaque = null,
    evict: u8 = 0,
    protected_pct: u8 = 0,
    hash: ?Ra8KeycacheHashFn = null,
    hash_ctx: ?*anyopaque = null,
};

pub const Ra8Keycache = extern struct {
    cfg: Ra8KeycacheCfg = .{},
    pb_head: i32 = 0,
    pb_tail: i32 = 0,
    pt_head: i32 = 0,
    pt_tail: i32 = 0,
    protected_count: u32 = 0,
    protected_cap: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
};

pub const Ra8Vmem = extern struct {
    cfg: Ra8VmemCfg = .{},
    kc: Ra8Keycache = .{},
    protected_cap: u32 = 0,
};

pub const Ra8VmemStream = extern struct {
    vm: ?*Ra8Vmem = null,
    object_id: u32 = 0,
    frame_bytes: u32 = 0,
    size: u64 = 0,
};

pub extern fn ra8_vsource_init(vs: ?*Ra8Vsource, objs: ?[*]Ra8VsourceObj, cap: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_add_paged(
    vs: ?*Ra8Vsource,
    read: ?Ra8VsourceReadFn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: ?*u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_vsource_loader(
    ctx: ?*anyopaque,
    key: ?*const Ra8VmemKey,
    frame_dst: ?[*]u8,
    frame_bytes: u32,
) callconv(.c) ra8_err_t;
pub extern fn ra8_vmem_init(vm: ?*Ra8Vmem, cfg: ?*const Ra8VmemCfg) callconv(.c) ra8_err_t;
pub extern fn ra8_vmem_stream_init(
    st: ?*Ra8VmemStream,
    vm: ?*Ra8Vmem,
    object_id: u32,
    size: u64,
) callconv(.c) ra8_err_t;
pub extern fn ra8_vmem_stream_read(
    ctx: ?*anyopaque,
    offset: u64,
    buf: ?*anyopaque,
    len: u32,
    out_read: ?*u32,
) callconv(.c) ra8_err_t;

// ---- rabook_import.h / rabook_import_compiler.h / internal.h --------------

pub const k_rabook_import_name_cap: usize = 128;
pub const k_rabook_import_stamp_bytes: usize = 20;
pub const k_rabook_import_stamp_magic: u32 = 0x52424B31;

pub const k_rabook_import_hit: u8 = 0;
pub const k_rabook_import_compiled: u8 = 1;

pub const RabookImportStamp = extern struct {
    magic: u32 = 0,
    format_version: u32 = 0,
    importer_version: u32 = 0,
    source_size: u32 = 0,
    source_crc32: u32 = 0,
};

pub const RabookImportCompileFn = *const fn (
    ?*anyopaque,
    ?*Ra8FsMount,
    ?[*:0]const u8,
    ?[*:0]const u8,
) callconv(.c) ra8_err_t;

pub const RabookImportReadFn = *const fn (
    ?*anyopaque,
    ?[*]u8,
    u32,
    ?*u32,
) callconv(.c) ra8_err_t;

pub const RabookImportCfg = extern struct {
    mount: ?*Ra8FsMount = null,
    compile: ?RabookImportCompileFn = null,
    compile_ctx: ?*anyopaque = null,
    scratch: ?[*]u8 = null,
    scratch_cap: u32 = 0,
    format_version: u32 = 0,
    importer_version: u32 = 0,
};

pub const RabookImportCompilerCtx = extern struct {
    epub: ?*EpubBook = null,
    cache: ?*Ra8Vmem = null,
    cache_frames: ?[*]u8 = null,
    cache_frame_bytes: u32 = 0,
    cache_frame_count: u32 = 0,
    cache_meta: ?[*]Ra8KeycacheCell = null,
    cache_keys: ?[*]Ra8VmemKey = null,
    cache_buckets: ?[*]i32 = null,
    cache_bucket_count: u32 = 0,
    bufs: ?*const Ra8RabookBuffers = null,
    scr: ?*const Ra8RabookPipelineScratch = null,
};

pub const Ra8DualCoreCompileDispatchFn = *const fn (
    ?*anyopaque,
    ?[*]const u8,
    u32,
    ?[*]u8,
    u32,
    ?*u32,
) callconv(.c) ra8_err_t;

pub const RabookImportCompilerM33Ctx = extern struct {
    epub_load_buf: ?[*]u8 = null,
    epub_load_cap: u32 = 0,
    blob_buf: ?[*]u8 = null,
    blob_cap: u32 = 0,
    dispatch: ?Ra8DualCoreCompileDispatchFn = null,
    dispatch_ctx: ?*anyopaque = null,
    fallback: ?*RabookImportCompilerCtx = null,
};

comptime {
    if (@sizeOf(RabookImportStamp) != k_rabook_import_stamp_bytes) {
        @compileError("RabookImportStamp layout mismatch");
    }
}

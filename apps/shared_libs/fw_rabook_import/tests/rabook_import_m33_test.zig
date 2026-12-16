//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for rabook_import_compile_adapter_m33.

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const fw_book = @import("fw_book");
const fw_mem = @import("fw_mem");
const fw_imgdec = @import("fw_imgdec");
const fx = @import("rabook_parity_fixtures");

const FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

extern fn ra8_fs_format(backend: ?*const fw_fs.Backend, opts: ?*const FsFormatOpts) callconv(.c) fw_core.err.ra8_err_t;
const rabook_compile = @import("fw_rabook_compile");
const rabook_import = @import("fw_rabook_import");

const k_t_tamper_mask: u8 = 0xFF;

const k_disk_block_size: u32 = 512;
const k_disk_blocks: u32 = 8192;
const k_epub_load_cap: usize = 4 * 1024;
const k_blob_cap: usize = 16 * 1024;
const k_readback_cap: usize = 16 * 1024;

const k_ic_chapter_cap: usize = 8;
const k_ic_node_cap: usize = 256;
const k_ic_attr_cap: usize = 64;
const k_ic_style_cap: usize = 4;
const k_ic_image_cap: usize = 8;
const k_ic_string_cap: usize = 8 * 1024;
const k_ic_imgpool_cap: usize = 8 * 1024;
const k_ic_out_cap: usize = 16 * 1024;
const k_ic_xhtml_cap: usize = 16 * 1024;
const k_ic_imgraw_cap: usize = 8 * 1024;
const k_ic_arena_cap: usize = 8 * 1024;
const k_ic_gray_cap: usize = 8 * 1024;
const k_ic_css_cap: usize = 16 * 1024;

const k_ic_cache_frame_bytes: usize = 1024;
const k_ic_cache_frames: usize = 8;
const k_ic_cache_buckets: usize = 16;

const MemDisk = struct {
    bytes: ?[*]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};
var s_disk_bytes: [k_disk_blocks * k_disk_block_size]u8 = @splat(0);
var s_readback: [k_readback_cap]u8 = @splat(0);
var s_epub_load: [k_epub_load_cap]u8 = @splat(0);
var s_blob: [k_blob_cap]u8 = @splat(0);

fn internalLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

fn internalMemRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > disk.block_count) return fw_core.err.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(buf[0..len], disk.bytes.?[off..][0..len]);
    return fw_core.err.k_ra8_ok;
}

fn internalMemWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > disk.block_count) return fw_core.err.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(disk.bytes.?[off..][0..len], buf[0..len]);
    return fw_core.err.k_ra8_ok;
}

fn internalMemCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) fw_core.err.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = disk.block_count;
    block_size.* = k_disk_block_size;
    return fw_core.err.k_ra8_ok;
}

fn internalFreshVolumeSeeded(src_path: [*:0]const u8, bytes: [*]const u8, len: u32) !*fw_fs.Mount {
    const backend = fw_fs.Backend{
        .read_block = internalMemRead,
        .write_block = internalMemWrite,
        .get_capacity = internalMemCapacity,
        .ctx = &s_disk,
    };
    @memset(&s_disk_bytes, 0);
    s_disk.block_count = k_disk_blocks;
    s_disk.bytes = &s_disk_bytes;

    var opts = std.mem.zeroes(FsFormatOpts);
    opts.type = fw_fs.fs_type_fat16;
    opts.label = "RABOOK";
    try testing.expectEqual(fw_core.err.k_ra8_ok, ra8_fs_format(&backend, &opts));

    var mount: ?*fw_fs.Mount = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_mount(&backend, &mount));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_write_file(mount, src_path, bytes, len));
    return mount.?;
}

fn internalFreshVolumeWithEpub(src_path: [*:0]const u8) !*fw_fs.Mount {
    const k_dummy_epub = [_]u8{ 'P', 'K', 3, 4 };
    return internalFreshVolumeSeeded(src_path, &k_dummy_epub, k_dummy_epub.len);
}

fn internalTeardown(mount: *fw_fs.Mount) !void {
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_unmount(mount));
    s_disk.bytes = null;
}

fn internalMockDispatchGolden(
    ctx: ?*anyopaque,
    epub: ?[*]const u8,
    epub_len: u32,
    out_buf: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) fw_core.err.ra8_err_t {
    _ = ctx;
    _ = epub;
    _ = epub_len;
    if (out_cap < @as(u32, @intCast(fx.parity_golden.len))) return fw_core.err.k_ra8_err_no_mem;
    @memcpy(out_buf.?[0..@as(u32, @intCast(fx.parity_golden.len))], fx.parity_golden.ptr[0..@as(u32, @intCast(fx.parity_golden.len))]);
    out_len.?.* = @as(u32, @intCast(fx.parity_golden.len));
    return fw_core.err.k_ra8_ok;
}

fn internalMockDispatchCorrupt(
    ctx: ?*anyopaque,
    epub: ?[*]const u8,
    epub_len: u32,
    out_buf: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) fw_core.err.ra8_err_t {
    const err = internalMockDispatchGolden(ctx, epub, epub_len, out_buf, out_cap, out_len);
    if (err != fw_core.err.k_ra8_ok) return err;
    out_buf.?[out_len.?.* - 1] ^= k_t_tamper_mask;
    return fw_core.err.k_ra8_ok;
}

fn internalMockDispatchError(
    ctx: ?*anyopaque,
    epub: ?[*]const u8,
    epub_len: u32,
    out_buf: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) fw_core.err.ra8_err_t {
    _ = ctx;
    _ = epub;
    _ = epub_len;
    _ = out_buf;
    _ = out_cap;
    _ = out_len;
    return fw_core.err.k_ra8_err_hw_error;
}

fn internalMockDispatchOom(
    ctx: ?*anyopaque,
    epub: ?[*]const u8,
    epub_len: u32,
    out_buf: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) fw_core.err.ra8_err_t {
    _ = ctx;
    _ = epub;
    _ = epub_len;
    _ = out_buf;
    _ = out_cap;
    _ = out_len;
    return fw_core.err.k_ra8_err_no_mem;
}

fn internalMockDispatchOther(
    ctx: ?*anyopaque,
    epub: ?[*]const u8,
    epub_len: u32,
    out_buf: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) callconv(.c) fw_core.err.ra8_err_t {
    _ = ctx;
    _ = epub;
    _ = epub_len;
    _ = out_buf;
    _ = out_cap;
    _ = out_len;
    return fw_core.err.k_ra8_err_invalid_arg;
}

const IncoreViewsStorage = struct {
    chapters: [k_ic_chapter_cap]rabook_compile.t.BookChapter = undefined,
    nodes: [k_ic_node_cap]rabook_compile.t.BookNode = undefined,
    attrs: [k_ic_attr_cap]rabook_compile.t.BookAttr = undefined,
    styles: [k_ic_style_cap]rabook_compile.t.BookStylesheet = undefined,
    images: [k_ic_image_cap]rabook_compile.t.BookImage = undefined,
    strpool: [k_ic_string_cap]u8 = undefined,
    imgpool: [k_ic_imgpool_cap]u8 = undefined,
    out: [k_ic_out_cap]u8 = undefined,
    xhtml: [k_ic_xhtml_cap]u8 = undefined,
    xml_workspace: rabook_compile.t.XmlShimWorkspace = undefined,
    image_raw: [k_ic_imgraw_cap]u8 = undefined,
    img_scratch: [k_ic_arena_cap]u8 = undefined,
    gray: [k_ic_gray_cap]u8 = undefined,
    css: [k_ic_css_cap]u8 = undefined,
    arena: fw_imgdec.Scratch = undefined,
};

const IncoreCookieStorage = struct {
    book: rabook_compile.epub_book_t = undefined,
    cache: rabook_import.t.Ra8Vmem = undefined,
    cache_frames: [k_ic_cache_frames * k_ic_cache_frame_bytes]u8 = undefined,
    cache_meta: [k_ic_cache_frames]fw_mem.keycache.Cell = undefined,
    cache_keys: [k_ic_cache_frames]fw_mem.vmem.Key = undefined,
    cache_buckets: [k_ic_cache_buckets]i32 = undefined,
};

var s_ic_bufs: rabook_compile.t.Buffers = std.mem.zeroes(rabook_compile.t.Buffers);
var s_ic_scr: rabook_compile.t.PipelineScratch = std.mem.zeroes(rabook_compile.t.PipelineScratch);
var s_ic_views: IncoreViewsStorage = undefined;
var s_ic_cookie: IncoreCookieStorage = undefined;

fn internalMakeIncoreViews() void {
    s_ic_bufs = std.mem.zeroes(rabook_compile.t.Buffers);
    s_ic_bufs.chapters = @ptrCast(&s_ic_views.chapters);
    s_ic_bufs.chapter_cap = k_ic_chapter_cap;
    s_ic_bufs.nodes = @ptrCast(&s_ic_views.nodes);
    s_ic_bufs.node_cap = k_ic_node_cap;
    s_ic_bufs.attrs = @ptrCast(&s_ic_views.attrs);
    s_ic_bufs.attr_cap = k_ic_attr_cap;
    s_ic_bufs.stylesheets = @ptrCast(&s_ic_views.styles);
    s_ic_bufs.stylesheet_cap = k_ic_style_cap;
    s_ic_bufs.images = @ptrCast(&s_ic_views.images);
    s_ic_bufs.image_cap = k_ic_image_cap;
    s_ic_bufs.string_pool = &s_ic_views.strpool;
    s_ic_bufs.string_cap = k_ic_string_cap;
    s_ic_bufs.image_pool = &s_ic_views.imgpool;
    s_ic_bufs.image_pool_cap = k_ic_imgpool_cap;
    s_ic_bufs.out = &s_ic_views.out;
    s_ic_bufs.out_cap = k_ic_out_cap;

    s_ic_views.arena = std.mem.zeroes(fw_imgdec.Scratch);
    s_ic_views.arena.base = &s_ic_views.img_scratch;
    s_ic_views.arena.cap = s_ic_views.img_scratch.len;

    s_ic_scr = std.mem.zeroes(rabook_compile.t.PipelineScratch);
    s_ic_scr.xhtml = &s_ic_views.xhtml;
    s_ic_scr.xhtml_cap = s_ic_views.xhtml.len;
    s_ic_scr.image_raw = &s_ic_views.image_raw;
    s_ic_scr.image_cap = s_ic_views.image_raw.len;
    s_ic_scr.img_arena = @ptrCast(&s_ic_views.arena);
    s_ic_scr.gray = &s_ic_views.gray;
    s_ic_scr.gray_cap = k_ic_gray_cap;
    s_ic_scr.css = &s_ic_views.css;
    s_ic_scr.css_cap = s_ic_views.css.len;
    s_ic_scr.xml_workspace = @ptrCast(&s_ic_views.xml_workspace);
}

fn internalMakeIncoreCtx(ctx: *rabook_import.t.RabookImportCompilerCtx) void {
    s_ic_cookie.book = std.mem.zeroes(rabook_compile.epub_book_t);
    internalMakeIncoreViews();
    ctx.* = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    ctx.epub = @ptrCast(&s_ic_cookie.book);
    ctx.cache = @ptrCast(&s_ic_cookie.cache);
    ctx.cache_frames = &s_ic_cookie.cache_frames;
    ctx.cache_frame_bytes = k_ic_cache_frame_bytes;
    ctx.cache_frame_count = k_ic_cache_frames;
    ctx.cache_meta = @ptrCast(&s_ic_cookie.cache_meta);
    ctx.cache_keys = @ptrCast(&s_ic_cookie.cache_keys);
    ctx.cache_buckets = &s_ic_cookie.cache_buckets;
    ctx.cache_bucket_count = k_ic_cache_buckets;
    ctx.bufs = @ptrCast(&s_ic_bufs);
    ctx.scr = @ptrCast(&s_ic_scr);
}

fn internalAssertOutputIsGolden(mount: *fw_fs.Mount, path: [*:0]const u8) !void {
    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, path, fw_fs.mode_read, &file));
    var got: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &s_readback, s_readback.len, &got));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));
    try testing.expectEqual(@as(u32, @as(u32, @intCast(fx.parity_golden.len))), got);
    try testing.expectEqualSlices(u8, fx.parity_golden.ptr[0..@as(u32, @intCast(fx.parity_golden.len))], s_readback[0..got]);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_readback, got));
}

fn internalMakeCookie(ctx: *rabook_import.t.RabookImportCompilerM33Ctx, dispatch: rabook_import.t.Ra8DualCoreCompileDispatchFn) void {
    ctx.* = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    ctx.epub_load_buf = &s_epub_load;
    ctx.epub_load_cap = k_epub_load_cap;
    ctx.blob_buf = &s_blob;
    ctx.blob_cap = k_blob_cap;
    ctx.dispatch = dispatch;
    ctx.dispatch_ctx = null;
}

test "rabook_import_m33: golden dispatch -> validated .rabook written" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeWithEpub("SRC.EPB");

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchGolden);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));

    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file));
    var got: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &s_readback, s_readback.len, &got));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));

    try testing.expectEqual(@as(u32, @as(u32, @intCast(fx.parity_golden.len))), got);
    try testing.expectEqualSlices(u8, fx.parity_golden.ptr[0..@as(u32, @intCast(fx.parity_golden.len))], s_readback[0..got]);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_book.book_validate(&s_readback, got));

    try internalTeardown(mount);
}

test "rabook_import_m33: corrupt blob -> rejected, no output" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeWithEpub("SRC.EPB");

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchCorrupt);
    try testing.expect(rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB") != fw_core.err.k_ra8_ok);

    var file: ?*fw_fs.File = null;
    try testing.expect(fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file) != fw_core.err.k_ra8_ok);

    try internalTeardown(mount);
}

test "rabook_import_m33: dispatch error -> propagated, no output" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeWithEpub("SRC.EPB");

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchError);
    try testing.expectEqual(fw_core.err.k_ra8_err_hw_error, rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));

    var file: ?*fw_fs.File = null;
    try testing.expect(fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file) != fw_core.err.k_ra8_ok);

    try internalTeardown(mount);
}

test "rabook_import_m33: null guards" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeWithEpub("SRC.EPB");

    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_compile_adapter_m33(null, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchGolden);
    ctx.dispatch = null;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));

    try internalTeardown(mount);
}

test "rabook_import_m33: missing source -> read error, no output" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeWithEpub("SRC.EPB");

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchGolden);
    try testing.expect(rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "NOPE.EPB", "OUT.RAB") != fw_core.err.k_ra8_ok);

    var file: ?*fw_fs.File = null;
    try testing.expect(fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file) != fw_core.err.k_ra8_ok);

    try internalTeardown(mount);
}

test "rabook_import_m33: hw_error offload -> in-core fallback -> golden" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeSeeded("SRC.EPB", fx.parity_epub.ptr, @as(u32, @intCast(fx.parity_epub.len)));

    var incore = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeIncoreCtx(&incore);

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchError);
    ctx.fallback = &incore;

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));
    try internalAssertOutputIsGolden(mount, "OUT.RAB");

    try internalTeardown(mount);
}

test "rabook_import_m33: no_mem offload -> in-core fallback -> golden" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeSeeded("SRC.EPB", fx.parity_epub.ptr, @as(u32, @intCast(fx.parity_epub.len)));

    var incore = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeIncoreCtx(&incore);

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchOom);
    ctx.fallback = &incore;

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));
    try internalAssertOutputIsGolden(mount, "OUT.RAB");

    try internalTeardown(mount);
}

test "rabook_import_m33: oversize source -> overflow -> streamed fallback" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeSeeded("SRC.EPB", fx.parity_epub.ptr, @as(u32, @intCast(fx.parity_epub.len)));

    var incore = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeIncoreCtx(&incore);

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchCorrupt);
    ctx.epub_load_cap = @as(u32, @intCast(fx.parity_epub.len)) - 1;
    ctx.fallback = &incore;

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));
    try internalAssertOutputIsGolden(mount, "OUT.RAB");

    try internalTeardown(mount);
}

test "rabook_import_m33: clean offload -> M33 result used, no fallback" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeWithEpub("SRC.EPB");

    var poison = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeIncoreCtx(&poison);
    poison.epub = null;

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchGolden);
    ctx.fallback = &poison;

    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));
    try internalAssertOutputIsGolden(mount, "OUT.RAB");

    try internalTeardown(mount);
}

test "rabook_import_m33: non-offload error -> propagated, no fallback" {
    fw_core.log.setByteSink(@ptrCast(&internalLogSink), null);
    const mount = try internalFreshVolumeWithEpub("SRC.EPB");

    var incore = std.mem.zeroes(rabook_import.t.RabookImportCompilerCtx);
    internalMakeIncoreCtx(&incore);

    var ctx = std.mem.zeroes(rabook_import.t.RabookImportCompilerM33Ctx);
    internalMakeCookie(&ctx, internalMockDispatchOther);
    ctx.fallback = &incore;

    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_arg, rabook_import.rabook_import_compile_adapter_m33(&ctx, @ptrCast(mount), "SRC.EPB", "OUT.RAB"));

    var file: ?*fw_fs.File = null;
    try testing.expect(fw_fs.abi.ra8_fs_open(mount, "OUT.RAB", fw_fs.mode_read, &file) != fw_core.err.k_ra8_ok);

    try internalTeardown(mount);
}

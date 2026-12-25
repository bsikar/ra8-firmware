//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tests for the on-import EPUB -> .rabook cache manager.

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");

const FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

extern fn ra8_fs_format(backend: ?*const fw_fs.Backend, opts: ?*const FsFormatOpts) callconv(.c) fw_core.err.ra8_err_t;
const rabook_import = @import("fw_rabook_import");

const k_mz_true: c_int = 1;
const k_mz_no_compression: c_uint = 0;
const k_mz_default_compression: c_uint = @bitCast(@as(c_int, -1));

const MzZipArchive = extern struct {
    m_archive_size: u64,
    m_central_directory_file_ofs: u64,
    m_total_files: c_uint,
    m_zip_mode: c_int,
    m_zip_type: c_int,
    m_last_error: c_int,
    m_file_offset_alignment: u64,
    m_pAlloc: ?*const anyopaque,
    m_pFree: ?*const anyopaque,
    m_pRealloc: ?*const anyopaque,
    m_pAlloc_opaque: ?*anyopaque,
    m_pRead: ?*const anyopaque,
    m_pWrite: ?*const anyopaque,
    m_pNeeds_keepalive: ?*const anyopaque,
    m_pIO_opaque: ?*anyopaque,
    m_pState: ?*anyopaque,
};

extern fn fw_zip_writer_init_heap(pZip: *MzZipArchive, size_to_reserve_at_beginning: usize, initial_allocation_size: usize) callconv(.c) c_int;
extern fn fw_zip_writer_add_mem(pZip: *MzZipArchive, pArchive_name: [*:0]const u8, pBuf: *const anyopaque, buf_size: usize, level_and_flags: c_uint) callconv(.c) c_int;
extern fn fw_zip_writer_finalize_heap_archive(pZip: *MzZipArchive, ppBuf: *?*anyopaque, pSize: *usize) callconv(.c) c_int;
extern fn fw_zip_writer_end(pZip: *MzZipArchive) callconv(.c) c_int;
extern fn fw_deflate_free(p: ?*anyopaque) callconv(.c) void;

const k_disk_block_size: u32 = 512;
const k_disk_blocks: u32 = 8192;
const k_epub_cap: usize = 8 * 1024;
const k_scratch_cap: usize = 512;
const k_path_cap: usize = 16;
const k_read_cap: usize = 8 * 1024;
const k_spy_len: usize = 8;

const k_test_format_version: u32 = 1;
const k_importer_version_a: u32 = 1;
const k_importer_version_b: u32 = 2;
const k_spy_idx_seq: usize = 7;
const k_spy_hdr_len: usize = 6;

const MemDisk = struct {
    bytes: ?[*]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};
var s_disk_bytes: [k_disk_blocks * k_disk_block_size]u8 = @splat(0);
var s_epub: [k_epub_cap]u8 = @splat(0);
var s_epub_len: usize = 0;
var s_compile_calls: i32 = 0;
var s_last_payload: [k_spy_len]u8 = @splat(0);
var s_scratch: [k_scratch_cap]u8 = @splat(0);

fn internalTestLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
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

fn internalSpyCompile(ctx: ?*anyopaque, mount_raw: ?*rabook_import.t.Ra8FsMount, epub_path: ?[*:0]const u8, out_path: ?[*:0]const u8) callconv(.c) fw_core.err.ra8_err_t {
    const mount: ?*fw_fs.Mount = @ptrCast(@alignCast(mount_raw));
    _ = ctx;
    _ = epub_path;
    s_compile_calls += 1;
    var payload: [k_spy_len]u8 = @splat(0);
    @memcpy(payload[0..k_spy_hdr_len], "RBKSPY");
    payload[k_spy_idx_seq] = @intCast(s_compile_calls);
    @memcpy(&s_last_payload, &payload);
    return fw_fs.abi.ra8_fs_write_file(mount, out_path, &payload, payload.len);
}

fn internalSpyCompileFail(ctx: ?*anyopaque, mount: ?*rabook_import.t.Ra8FsMount, epub_path: ?[*:0]const u8, out_path: ?[*:0]const u8) callconv(.c) fw_core.err.ra8_err_t {
    _ = ctx;
    _ = mount;
    _ = epub_path;
    _ = out_path;
    s_compile_calls += 1;
    return fw_core.err.k_ra8_err_hw_error;
}

fn internalBuildEpub(body: []const u8) !void {
    const mimetype = "application/epub+zip";
    const container =
        "<?xml version=\"1.0\"?><container version=\"1.0\" " ++
        "xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles>" ++
        "<rootfile full-path=\"OEBPS/content.opf\" " ++
        "media-type=\"application/oebps-package+xml\"/></rootfiles></container>";
    const opf =
        "<?xml version=\"1.0\"?><package xmlns=\"http://www.idpf.org/2007/opf\" version=\"3.0\" " ++
        "unique-identifier=\"id\"><metadata xmlns:dc=\"http://purl.org/dc/elements/1.1/\">" ++
        "<dc:title>Tiny</dc:title><dc:identifier id=\"id\">urn:test:1</dc:identifier></metadata>" ++
        "<manifest><item id=\"c1\" href=\"c1.xhtml\" media-type=\"application/xhtml+xml\"/></manifest>" ++
        "<spine><itemref idref=\"c1\"/></spine></package>";
    var zip = std.mem.zeroes(MzZipArchive);
    try testing.expectEqual(k_mz_true, fw_zip_writer_init_heap(&zip, 0, k_epub_cap));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "mimetype", mimetype.ptr, mimetype.len, k_mz_no_compression));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "META-INF/container.xml", container.ptr, container.len, k_mz_default_compression));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "OEBPS/content.opf", opf.ptr, opf.len, k_mz_default_compression));
    try testing.expectEqual(k_mz_true, fw_zip_writer_add_mem(&zip, "OEBPS/c1.xhtml", body.ptr, body.len, k_mz_default_compression));

    var heap: ?*anyopaque = null;
    var hsz: usize = 0;
    try testing.expectEqual(k_mz_true, fw_zip_writer_finalize_heap_archive(&zip, &heap, &hsz));
    try testing.expect(heap != null and hsz > 0 and hsz <= s_epub.len);
    const src: [*]const u8 = @ptrCast(heap.?);
    @memcpy(s_epub[0..hsz], src[0..hsz]);
    s_epub_len = hsz;
    fw_deflate_free(heap);
    _ = fw_zip_writer_end(&zip);
}

const s_backend = fw_fs.Backend{
    .read_block = internalMemRead,
    .write_block = internalMemWrite,
    .get_capacity = internalMemCapacity,
    .ctx = &s_disk,
};

fn internalFreshVolume() !*fw_fs.Mount {
    @memset(&s_disk_bytes, 0);
    s_disk.block_count = k_disk_blocks;
    s_disk.bytes = &s_disk_bytes;

    var opts = std.mem.zeroes(FsFormatOpts);
    opts.type = fw_fs.fs_type_fat16;
    opts.label = "RABOOK";
    try testing.expectEqual(fw_core.err.k_ra8_ok, ra8_fs_format(&s_backend, &opts));

    var mount: ?*fw_fs.Mount = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_mount(&s_backend, &mount));
    return mount.?;
}

fn internalPutSource(mount: *fw_fs.Mount, path: [*:0]const u8) !void {
    _ = fw_fs.abi.ra8_fs_unlink(mount, path);
    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, path, fw_fs.mode_write, &file));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_write(file, &s_epub, @intCast(s_epub_len)));
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));
}

fn internalAssertCacheBytes(mount: *fw_fs.Mount, path: [*:0]const u8, want: []const u8) !void {
    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, path, fw_fs.mode_read, &file));
    var size: u64 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_size(file, &size));
    try testing.expectEqual(@as(u64, want.len), size);
    var got_buf: [k_read_cap]u8 = undefined;
    var got: u32 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &got_buf, got_buf.len, &got));
    try testing.expectEqual(@as(u32, @intCast(want.len)), got);
    try testing.expectEqualSlices(u8, want, got_buf[0..got]);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));
}

fn internalReadStampFixture(mount: *fw_fs.Mount, stamp: *rabook_import.t.RabookImportStamp) !void {
    var file: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, "BOOK.rabook.mrk", fw_fs.mode_read, &file));
    var got: u32 = 0;
    const dst: [*]u8 = @ptrCast(stamp);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_read(file, dst, @sizeOf(rabook_import.t.RabookImportStamp), &got));
    try testing.expectEqual(@as(u32, @sizeOf(rabook_import.t.RabookImportStamp)), got);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(file));
}

fn internalAssertStaleStampRecompiled(
    mount: *fw_fs.Mount,
    cfg: *const rabook_import.t.RabookImportCfg,
    stamp: *const rabook_import.t.RabookImportStamp,
    expected_calls: i32,
) !void {
    const src: [*]const u8 = @ptrCast(stamp);
    try testing.expectEqual(
        fw_core.err.k_ra8_ok,
        fw_fs.abi.ra8_fs_write_file(mount, "BOOK.rabook.mrk", src, @sizeOf(rabook_import.t.RabookImportStamp)),
    );
    var out: u8 = rabook_import.t.k_rabook_import_hit;
    var path: [k_path_cap]u8 = @splat(0);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(cfg, "BOOK.EPB", &path, path.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_compiled, out);
    try testing.expectEqual(expected_calls, s_compile_calls);
}

fn internalMakeCfg(
    mount: *fw_fs.Mount,
    importer_version: u32,
    compile: rabook_import.t.RabookImportCompileFn,
) rabook_import.t.RabookImportCfg {
    var cfg = std.mem.zeroes(rabook_import.t.RabookImportCfg);
    cfg.mount = @ptrCast(mount);
    cfg.compile = compile;
    cfg.compile_ctx = null;
    cfg.scratch = &s_scratch;
    cfg.scratch_cap = s_scratch.len;
    cfg.format_version = k_test_format_version;
    cfg.importer_version = importer_version;
    return cfg;
}

fn internalTeardown(mount: *fw_fs.Mount) !void {
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_unmount(mount));
    s_disk.bytes = null;
}

test "rabook_import: miss -> compile -> cache -> hit" {
    fw_core.log.setByteSink(@ptrCast(&internalTestLogSink), null);
    try internalBuildEpub("<html><body><p>Hello there.</p></body></html>");
    const mount = try internalFreshVolume();
    try internalPutSource(mount, "BOOK.EPB");

    const cfg = internalMakeCfg(mount, k_importer_version_a, internalSpyCompile);
    var out: u8 = rabook_import.t.k_rabook_import_hit;
    s_compile_calls = 0;

    var path1: [k_path_cap]u8 = @splat(0);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(&cfg, "BOOK.EPB", &path1, path1.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_compiled, out);
    try testing.expectEqual(@as(i32, 1), s_compile_calls);
    const p1_z: [*:0]const u8 = @ptrCast(&path1);
    try testing.expectEqualStrings("BOOK.rabook", std.mem.span(p1_z));
    var v1: [k_spy_len]u8 = undefined;
    @memcpy(&v1, &s_last_payload);
    try internalAssertCacheBytes(mount, p1_z, &v1);

    var path2: [k_path_cap]u8 = @splat(0);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(&cfg, "BOOK.EPB", &path2, path2.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_hit, out);
    try testing.expectEqual(@as(i32, 1), s_compile_calls);
    const p2_z: [*:0]const u8 = @ptrCast(&path2);
    try testing.expectEqualStrings(std.mem.span(p1_z), std.mem.span(p2_z));
    try internalAssertCacheBytes(mount, p2_z, &v1);

    try internalTeardown(mount);
}

test "rabook_import: bumped version re-derives" {
    fw_core.log.setByteSink(@ptrCast(&internalTestLogSink), null);
    try internalBuildEpub("<html><body><p>Versioned.</p></body></html>");
    const mount = try internalFreshVolume();
    try internalPutSource(mount, "BOOK.EPB");
    s_compile_calls = 0;

    var out: u8 = rabook_import.t.k_rabook_import_hit;
    var path: [k_path_cap]u8 = @splat(0);

    const cfg_a = internalMakeCfg(mount, k_importer_version_a, internalSpyCompile);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(&cfg_a, "BOOK.EPB", &path, path.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_compiled, out);
    try testing.expectEqual(@as(i32, 1), s_compile_calls);

    const cfg_b = internalMakeCfg(mount, k_importer_version_b, internalSpyCompile);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(&cfg_b, "BOOK.EPB", &path, path.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_compiled, out);
    try testing.expectEqual(@as(i32, 2), s_compile_calls);
    var v2: [k_spy_len]u8 = undefined;
    @memcpy(&v2, &s_last_payload);
    try internalAssertCacheBytes(mount, @ptrCast(&path), &v2);

    try internalTeardown(mount);
}

test "rabook_import: changed content -> same name, re-derived" {
    fw_core.log.setByteSink(@ptrCast(&internalTestLogSink), null);
    const mount = try internalFreshVolume();
    s_compile_calls = 0;

    const cfg = internalMakeCfg(mount, k_importer_version_a, internalSpyCompile);
    var out: u8 = rabook_import.t.k_rabook_import_hit;

    try internalBuildEpub("<html><body><p>First edition.</p></body></html>");
    try internalPutSource(mount, "BOOK.EPB");
    var path_a: [k_path_cap]u8 = @splat(0);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(&cfg, "BOOK.EPB", &path_a, path_a.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_compiled, out);
    try testing.expectEqual(@as(i32, 1), s_compile_calls);

    try internalBuildEpub("<html><body><p>Second, longer edition with more text.</p></body></html>");
    try internalPutSource(mount, "BOOK.EPB");
    var path_b: [k_path_cap]u8 = @splat(0);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(&cfg, "BOOK.EPB", &path_b, path_b.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_compiled, out);
    try testing.expectEqual(@as(i32, 2), s_compile_calls);
    const pa_z: [*:0]const u8 = @ptrCast(&path_a);
    const pb_z: [*:0]const u8 = @ptrCast(&path_b);
    try testing.expectEqualStrings(std.mem.span(pa_z), std.mem.span(pb_z));
    var v2: [k_spy_len]u8 = undefined;
    @memcpy(&v2, &s_last_payload);
    try internalAssertCacheBytes(mount, pb_z, &v2);

    try internalTeardown(mount);
}

test "rabook_import: every stale stamp field re-derives" {
    fw_core.log.setByteSink(@ptrCast(&internalTestLogSink), null);
    try internalBuildEpub("<html><body><p>Stable stamp source.</p></body></html>");
    const mount = try internalFreshVolume();
    try internalPutSource(mount, "BOOK.EPB");
    const cfg = internalMakeCfg(mount, k_importer_version_a, internalSpyCompile);
    var out: u8 = rabook_import.t.k_rabook_import_hit;
    var path: [k_path_cap]u8 = @splat(0);
    s_compile_calls = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(&cfg, "BOOK.EPB", &path, path.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_compiled, out);
    try testing.expectEqual(@as(i32, 1), s_compile_calls);

    var canonical = std.mem.zeroes(rabook_import.t.RabookImportStamp);
    try internalReadStampFixture(mount, &canonical);

    var stale = canonical;
    stale.magic ^= 1;
    try internalAssertStaleStampRecompiled(mount, &cfg, &stale, 2);

    stale = canonical;
    stale.format_version ^= 1;
    try internalAssertStaleStampRecompiled(mount, &cfg, &stale, 3);

    stale = canonical;
    stale.importer_version ^= 1;
    try internalAssertStaleStampRecompiled(mount, &cfg, &stale, 4);

    stale = canonical;
    stale.source_size ^= 1;
    try internalAssertStaleStampRecompiled(mount, &cfg, &stale, 5);

    stale = canonical;
    stale.source_crc32 ^= 1;
    try internalAssertStaleStampRecompiled(mount, &cfg, &stale, 6);

    try internalTeardown(mount);
}

test "rabook_import: compile error leaves no cache" {
    fw_core.log.setByteSink(@ptrCast(&internalTestLogSink), null);
    try internalBuildEpub("<html><body><p>Doomed compile.</p></body></html>");
    const mount = try internalFreshVolume();
    try internalPutSource(mount, "BOOK.EPB");
    s_compile_calls = 0;

    var out: u8 = rabook_import.t.k_rabook_import_hit;
    var path: [k_path_cap]u8 = @splat(0);

    const cfg_fail = internalMakeCfg(mount, k_importer_version_a, internalSpyCompileFail);
    try testing.expectEqual(fw_core.err.k_ra8_err_hw_error, rabook_import.rabook_import_open(&cfg_fail, "BOOK.EPB", &path, path.len, &out));
    try testing.expectEqual(@as(i32, 1), s_compile_calls);

    var src: ?*fw_fs.File = null;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, "BOOK.EPB", fw_fs.mode_read, &src));
    var src_size: u64 = 0;
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_size(src, &src_size));
    try testing.expectEqual(@as(u64, s_epub_len), src_size);
    try testing.expectEqual(fw_core.err.k_ra8_ok, fw_fs.abi.ra8_fs_close(src));

    const cfg_ok = internalMakeCfg(mount, k_importer_version_a, internalSpyCompile);
    try testing.expectEqual(fw_core.err.k_ra8_ok, rabook_import.rabook_import_open(&cfg_ok, "BOOK.EPB", &path, path.len, &out));
    try testing.expectEqual(rabook_import.t.k_rabook_import_compiled, out);
    try testing.expectEqual(@as(i32, 2), s_compile_calls);

    try internalTeardown(mount);
}

test "rabook_import: NULL + capacity guards" {
    fw_core.log.setByteSink(@ptrCast(&internalTestLogSink), null);
    try internalBuildEpub("<html><body><p>Guarded.</p></body></html>");
    const mount = try internalFreshVolume();
    try internalPutSource(mount, "BOOK.EPB");
    s_compile_calls = 0;

    const cfg = internalMakeCfg(mount, k_importer_version_a, internalSpyCompile);
    var out: u8 = rabook_import.t.k_rabook_import_hit;
    var path: [k_path_cap]u8 = @splat(0);

    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_open(null, "BOOK.EPB", &path, path.len, &out));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_open(&cfg, null, &path, path.len, &out));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_open(&cfg, "BOOK.EPB", null, path.len, &out));
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_open(&cfg, "BOOK.EPB", &path, path.len, null));

    var bad = cfg;
    bad.mount = null;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_open(&bad, "BOOK.EPB", &path, path.len, &out));
    bad = cfg;
    bad.compile = null;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_open(&bad, "BOOK.EPB", &path, path.len, &out));
    bad = cfg;
    bad.scratch = null;
    try testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, rabook_import.rabook_import_open(&bad, "BOOK.EPB", &path, path.len, &out));

    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rabook_import.rabook_import_open(&cfg, "BOOK.EPB", &path, 1, &out));
    try testing.expect(rabook_import.rabook_import_open(&cfg, "NOPE.EPB", &path, path.len, &out) != fw_core.err.k_ra8_ok);
    try testing.expectEqual(@as(i32, 0), s_compile_calls);

    try internalTeardown(mount);
}

test "rabook_import: name derivation edges" {
    fw_core.log.setByteSink(@ptrCast(&internalTestLogSink), null);
    try internalBuildEpub("<html><body><p>Edge.</p></body></html>");
    const mount = try internalFreshVolume();
    try internalPutSource(mount, "BOOK.EPB");
    s_compile_calls = 0;

    const cfg = internalMakeCfg(mount, k_importer_version_a, internalSpyCompile);
    var out: u8 = rabook_import.t.k_rabook_import_hit;
    var path: [k_path_cap]u8 = @splat(0);

    try testing.expect(rabook_import.rabook_import_open(&cfg, "sub/BOOK.EPB", &path, path.len, &out) != fw_core.err.k_ra8_ok);
    try testing.expectEqual(@as(i32, 0), s_compile_calls);

    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_arg, rabook_import.rabook_import_open(&cfg, "sub/", &path, path.len, &out));

    const k_long =
        "this_source_basename_is_deliberately_far_longer_than_the_bounded_128_byte_" ++
        "cache_name_buffer_so_the_derivation_must_refuse_it_rather_than_truncate.epub";
    try testing.expectEqual(fw_core.err.k_ra8_err_invalid_size, rabook_import.rabook_import_open(&cfg, k_long, &path, path.len, &out));
    try testing.expectEqual(@as(i32, 0), s_compile_calls);

    try internalTeardown(mount);
}

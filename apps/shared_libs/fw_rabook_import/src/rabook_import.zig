//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! On-import EPUB -> .rabook compile-and-cache manager.
//! Pure-Zig implementation. and
//! rabook_import_internal.

const std = @import("std");
const t = @import("rabook_import_types");

const s_tag: [:0]const u8 = "rabook_import";

const k_crc32_poly: u32 = 0xEDB88320;
const k_crc32_seed: u32 = 0xFFFFFFFF;
const k_crc32_bits: u8 = 8;
const k_import_max_chunks: u32 = 131072;

fn internalCrc32Block(crc: u32, data: ?[*]const u8, len: u32) u32 {
    const bytes = data orelse return crc;
    if (len == 0) return crc;
    var running = crc;
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        running ^= bytes[i];
        var b: u8 = 0;
        while (b < k_crc32_bits) : (b += 1) {
            const lsb = (running & 1) != 0;
            running >>= 1;
            if (lsb) running ^= k_crc32_poly;
        }
    }
    return running;
}

fn internalCrcStreamReadChunk(
    read_fn: t.RabookImportReadFn,
    read_ctx: ?*anyopaque,
    expected_size: u64,
    buf: [*]u8,
    cap: u32,
    crc: *u32,
    total: *u32,
) t.ra8_err_t {
    const remain = expected_size - @as(u64, total.*);
    const request: u32 = if (remain < @as(u64, cap)) @intCast(remain) else cap;
    var got: u32 = 0;
    const err = read_fn(read_ctx, buf, request, &got);
    if (err != t.k_ra8_ok) return err;
    if (got == 0 or got > request) return t.k_ra8_err_invalid_size;
    crc.* = internalCrc32Block(crc.*, buf, got);
    total.* += got;
    return t.k_ra8_ok;
}

fn internalCrcStreamValidateArgs(
    read_fn: ?t.RabookImportReadFn,
    buf: ?[*]const u8,
    out_size: ?*const u32,
    out_crc: ?*const u32,
    expected_size: u64,
    cap: u32,
    max_reads: u32,
) t.ra8_err_t {
    if (read_fn == null) {
        t.logError(s_tag, "read_fn is NULL");
        return t.k_ra8_err_null_ptr;
    }
    if (buf == null) {
        t.logError(s_tag, "buf");
        return t.k_ra8_err_null_ptr;
    }
    if (out_size == null) {
        t.logError(s_tag, "out_size");
        return t.k_ra8_err_null_ptr;
    }
    if (out_crc == null) {
        t.logError(s_tag, "out_crc");
        return t.k_ra8_err_null_ptr;
    }
    if (cap == 0 or expected_size > std.math.maxInt(u32)) {
        return t.k_ra8_err_invalid_size;
    }
    const rem: u64 = if ((expected_size % @as(u64, cap)) != 0) 1 else 0;
    const required_reads = (expected_size / @as(u64, cap)) + rem;
    if (required_reads > @as(u64, max_reads)) {
        return t.k_ra8_err_invalid_size;
    }
    return t.k_ra8_ok;
}

fn priv_rabook_import_crc_stream(
    read_fn: ?t.RabookImportReadFn,
    read_ctx: ?*anyopaque,
    expected_size: u64,
    buf: ?[*]u8,
    cap: u32,
    max_reads: u32,
    out_size: ?*u32,
    out_crc: ?*u32,
) callconv(.c) t.ra8_err_t {
    const arg_err = internalCrcStreamValidateArgs(
        read_fn,
        buf,
        out_size,
        out_crc,
        expected_size,
        cap,
        max_reads,
    );
    if (arg_err != t.k_ra8_ok) return arg_err;

    const rfn = read_fn.?;
    const scratch = buf.?;
    const sz_ptr = out_size.?;
    const crc_ptr = out_crc.?;

    var crc: u32 = k_crc32_seed;
    var total: u32 = 0;
    var i: u32 = 0;
    while (i < max_reads and @as(u64, total) < expected_size) : (i += 1) {
        const err = internalCrcStreamReadChunk(
            rfn,
            read_ctx,
            expected_size,
            scratch,
            cap,
            &crc,
            &total,
        );
        if (err != t.k_ra8_ok) return err;
    }
    if (@as(u64, total) != expected_size) return t.k_ra8_err_invalid_size;

    var extra: u32 = 0;
    const err = rfn(read_ctx, scratch, 1, &extra);
    if (err != t.k_ra8_ok) return err;
    if (extra != 0) return t.k_ra8_err_invalid_size;

    sz_ptr.* = total;
    crc_ptr.* = crc ^ k_crc32_seed;
    return t.k_ra8_ok;
}

pub fn rabook_import_crc_stream_test(
    read_fn: ?t.RabookImportReadFn,
    read_ctx: ?*anyopaque,
    expected_size: u64,
    buf: ?[*]u8,
    cap: u32,
    max_reads: u32,
    out_size: ?*u32,
    out_crc: ?*u32,
) callconv(.c) t.ra8_err_t {
    return priv_rabook_import_crc_stream(
        read_fn,
        read_ctx,
        expected_size,
        buf,
        cap,
        max_reads,
        out_size,
        out_crc,
    );
}

fn internalImportFsRead(
    ctx: ?*anyopaque,
    buf: ?[*]u8,
    requested: u32,
    out_read: ?*u32,
) callconv(.c) t.ra8_err_t {
    const file: ?*t.Ra8FsFile = @ptrCast(@alignCast(ctx));
    return t.ra8_fs_read(file, buf, requested, out_read);
}

fn internalCrcStream(
    file: ?*t.Ra8FsFile,
    buf: ?[*]u8,
    cap: u32,
    out_size: *u32,
    out_crc: *u32,
) t.ra8_err_t {
    const f = file orelse {
        t.logError(s_tag, "file");
        return t.k_ra8_err_null_ptr;
    };
    const b = buf orelse {
        t.logError(s_tag, "buf");
        return t.k_ra8_err_null_ptr;
    };
    var expected_size: u64 = 0;
    const err = t.ra8_fs_size(f, &expected_size);
    if (err != t.k_ra8_ok) return err;
    return priv_rabook_import_crc_stream(
        internalImportFsRead,
        f,
        expected_size,
        b,
        cap,
        k_import_max_chunks,
        out_size,
        out_crc,
    );
}

fn internalComputeSourceKey(
    mount: ?*t.Ra8FsMount,
    epub_path: [*:0]const u8,
    buf: ?[*]u8,
    cap: u32,
    out_size: *u32,
    out_crc: *u32,
) t.ra8_err_t {
    if (cap == 0) return t.k_ra8_err_invalid_size;
    var file: ?*t.Ra8FsFile = null;
    var err = t.ra8_fs_open(mount, epub_path, t.k_ra8_fs_mode_read, &file);
    if (err != t.k_ra8_ok) return err;
    err = internalCrcStream(file, buf, cap, out_size, out_crc);
    const cerr = t.ra8_fs_close(file);
    if (err != t.k_ra8_ok) return err;
    return cerr;
}

fn internalDeriveStem(epub_path: [*:0]const u8, out: [*]u8, cap: usize) t.ra8_err_t {
    var start: usize = 0;
    var i: usize = 0;
    while (epub_path[i] != 0) : (i += 1) {
        if (epub_path[i] == '/') start = i + 1;
    }
    var len: usize = i - start;
    var j: usize = len;
    while (j > 1) : (j -= 1) {
        if (epub_path[start + j - 1] == '.') {
            len = j - 1;
            break;
        }
    }
    if (len == 0) return t.k_ra8_err_invalid_arg;
    if (len >= cap) return t.k_ra8_err_invalid_size;
    @memcpy(out[0..len], epub_path[start..][0..len]);
    out[len] = 0;
    return t.k_ra8_ok;
}

fn internalMakeName(
    stem: [*:0]const u8,
    suffix: []const u8,
    out: [*]u8,
    cap: usize,
) t.ra8_err_t {
    const sn = std.mem.len(stem);
    if ((sn + suffix.len + 1) > cap) return t.k_ra8_err_invalid_size;
    @memcpy(out[0..sn], stem[0..sn]);
    @memcpy(out[sn..][0..suffix.len], suffix);
    out[sn + suffix.len] = 0;
    return t.k_ra8_ok;
}

fn internalDeriveNames(
    stem: [*:0]const u8,
    cache_name: *[t.k_rabook_import_name_cap]u8,
    tmp_name: *[t.k_rabook_import_name_cap]u8,
    mark_name: *[t.k_rabook_import_name_cap]u8,
) t.ra8_err_t {
    var err = internalMakeName(stem, ".rabook", cache_name, t.k_rabook_import_name_cap);
    if (err != t.k_ra8_ok) return err;
    err = internalMakeName(stem, ".rabook.tmp", tmp_name, t.k_rabook_import_name_cap);
    if (err != t.k_ra8_ok) return err;
    return internalMakeName(stem, ".rabook.mrk", mark_name, t.k_rabook_import_name_cap);
}

fn internalFileExists(mount: ?*t.Ra8FsMount, path: [*:0]const u8) bool {
    const m = mount orelse return false;
    var file: ?*t.Ra8FsFile = null;
    if (t.ra8_fs_open(m, path, t.k_ra8_fs_mode_read, &file) != t.k_ra8_ok) return false;
    _ = t.ra8_fs_close(file);
    return true;
}

fn internalReadStamp(
    mount: *t.Ra8FsMount,
    path: [*:0]const u8,
    out: *t.RabookImportStamp,
) t.ra8_err_t {
    var file: ?*t.Ra8FsFile = null;
    var err = t.ra8_fs_open(mount, path, t.k_ra8_fs_mode_read, &file);
    if (err != t.k_ra8_ok) return err;
    var got: u32 = 0;
    err = t.ra8_fs_read(file, @ptrCast(out), @sizeOf(t.RabookImportStamp), &got);
    const cerr = t.ra8_fs_close(file);
    if (err != t.k_ra8_ok) return err;
    if (got != @sizeOf(t.RabookImportStamp)) return t.k_ra8_err_invalid_size;
    return cerr;
}

fn internalCacheIsFresh(
    mount: *t.Ra8FsMount,
    mark_path: [*:0]const u8,
    want: *const t.RabookImportStamp,
) bool {
    var got: t.RabookImportStamp = .{};
    if (internalReadStamp(mount, mark_path, &got) != t.k_ra8_ok) return false;
    return (got.magic == want.magic) and
        (got.format_version == want.format_version) and
        (got.importer_version == want.importer_version) and
        (got.source_size == want.source_size) and
        (got.source_crc32 == want.source_crc32);
}

fn internalWriteStamp(
    mount: *t.Ra8FsMount,
    path: [*:0]const u8,
    stamp: *const t.RabookImportStamp,
) t.ra8_err_t {
    _ = t.ra8_fs_unlink(mount, path);
    return t.ra8_fs_write_file(mount, path, @ptrCast(stamp), @sizeOf(t.RabookImportStamp));
}

fn internalAtomicReplace(
    mount: *t.Ra8FsMount,
    tmp_path: [*:0]const u8,
    dst_path: [*:0]const u8,
) t.ra8_err_t {
    _ = t.ra8_fs_unlink(mount, dst_path);
    return t.ra8_fs_rename(mount, tmp_path, dst_path);
}

fn internalCopyName(dst: [*]u8, cap: u32, src: [*:0]const u8) t.ra8_err_t {
    var i: u32 = 0;
    while (i < cap) : (i += 1) {
        dst[i] = src[i];
        if (src[i] == 0) return t.k_ra8_ok;
    }
    return t.k_ra8_err_invalid_size;
}

fn internalCompileAndCache(
    cfg: *const t.RabookImportCfg,
    mount: *t.Ra8FsMount,
    epub_path: [*:0]const u8,
    cache_name: [*:0]const u8,
    tmp_name: [*:0]const u8,
    mark_name: [*:0]const u8,
    want: *const t.RabookImportStamp,
) t.ra8_err_t {
    const compile_fn = cfg.compile orelse {
        t.logError(s_tag, "cfg->compile");
        return t.k_ra8_err_null_ptr;
    };
    _ = t.ra8_fs_unlink(mount, tmp_name);
    var err = compile_fn(cfg.compile_ctx, mount, epub_path, tmp_name);
    if (err != t.k_ra8_ok) {
        t.logError(s_tag, "compile seam failed");
        return err;
    }
    err = internalAtomicReplace(mount, tmp_name, cache_name);
    if (err != t.k_ra8_ok) return err;
    return internalWriteStamp(mount, mark_name, want);
}

pub fn rabook_import_open(
    cfg: ?*const t.RabookImportCfg,
    epub_path: ?[*:0]const u8,
    out_cache_path: ?[*]u8,
    cache_path_cap: u32,
    out_outcome: ?*u8,
) callconv(.c) t.ra8_err_t {
    const c = cfg orelse {
        t.logError(s_tag, "cfg");
        return t.k_ra8_err_null_ptr;
    };
    const epath = epub_path orelse {
        t.logError(s_tag, "epub_path");
        return t.k_ra8_err_null_ptr;
    };
    const ocp = out_cache_path orelse {
        t.logError(s_tag, "out_cache_path");
        return t.k_ra8_err_null_ptr;
    };
    const outcome = out_outcome orelse {
        t.logError(s_tag, "out_outcome");
        return t.k_ra8_err_null_ptr;
    };
    const mount = c.mount orelse {
        t.logError(s_tag, "cfg->mount");
        return t.k_ra8_err_null_ptr;
    };
    if (cache_path_cap == 0) return t.k_ra8_err_invalid_size;

    var stem: [t.k_rabook_import_name_cap]u8 = undefined;
    var err = internalDeriveStem(epath, &stem, t.k_rabook_import_name_cap);
    if (err != t.k_ra8_ok) return err;

    var cache_name: [t.k_rabook_import_name_cap]u8 = undefined;
    var tmp_name: [t.k_rabook_import_name_cap]u8 = undefined;
    var mark_name: [t.k_rabook_import_name_cap]u8 = undefined;
    const stem_z: [*:0]const u8 = @ptrCast(&stem);
    err = internalDeriveNames(stem_z, &cache_name, &tmp_name, &mark_name);
    if (err != t.k_ra8_ok) return err;

    const cache_z: [*:0]const u8 = @ptrCast(&cache_name);
    const tmp_z: [*:0]const u8 = @ptrCast(&tmp_name);
    const mark_z: [*:0]const u8 = @ptrCast(&mark_name);
    if ((std.mem.len(cache_z) + 1) > cache_path_cap) return t.k_ra8_err_invalid_size;

    var src_size: u32 = 0;
    var src_crc: u32 = 0;
    err = internalComputeSourceKey(mount, epath, c.scratch, c.scratch_cap, &src_size, &src_crc);
    if (err != t.k_ra8_ok) return err;

    const want: t.RabookImportStamp = .{
        .magic = t.k_rabook_import_stamp_magic,
        .format_version = c.format_version,
        .importer_version = c.importer_version,
        .source_size = src_size,
        .source_crc32 = src_crc,
    };

    if (internalCacheIsFresh(mount, mark_z, &want) and internalFileExists(mount, cache_z)) {
        outcome.* = t.k_rabook_import_hit;
        return internalCopyName(ocp, cache_path_cap, cache_z);
    }

    err = internalCompileAndCache(c, mount, epath, cache_z, tmp_z, mark_z, &want);
    if (err != t.k_ra8_ok) return err;
    outcome.* = t.k_rabook_import_compiled;
    return internalCopyName(ocp, cache_path_cap, cache_z);
}

test "rabook_import: internalCrc32Block matches IEEE 802.3 CRC-32 check value" {
    const testing = std.testing;
    const vec = "123456789";
    const full = internalCrc32Block(k_crc32_seed, vec.ptr, vec.len) ^ k_crc32_seed;
    try testing.expectEqual(@as(u32, 0xCBF43926), full);

    var inc = internalCrc32Block(k_crc32_seed, vec[0..4].ptr, 4);
    inc = internalCrc32Block(inc, vec[4..].ptr, 5);
    try testing.expectEqual(@as(u32, 0xCBF43926), inc ^ k_crc32_seed);
    try testing.expectEqual(k_crc32_seed, internalCrc32Block(k_crc32_seed, null, 4));
    try testing.expectEqual(k_crc32_seed, internalCrc32Block(k_crc32_seed, vec.ptr, 0));
}

test "rabook_import: internalCrcStreamValidateArgs enforces null, cap, and max_reads bounds" {
    const testing = std.testing;
    const Dummy = struct {
        fn read(_: ?*anyopaque, _: ?[*]u8, _: u32, _: ?*u32) callconv(.c) t.ra8_err_t {
            return t.k_ra8_ok;
        }
    };
    var buf: [8]u8 = undefined;
    var out_sz: u32 = 0;
    var out_crc: u32 = 0;

    try testing.expectEqual(t.k_ra8_err_null_ptr, internalCrcStreamValidateArgs(null, &buf, &out_sz, &out_crc, 8, 4, 2));
    try testing.expectEqual(t.k_ra8_err_null_ptr, internalCrcStreamValidateArgs(Dummy.read, null, &out_sz, &out_crc, 8, 4, 2));
    try testing.expectEqual(t.k_ra8_err_null_ptr, internalCrcStreamValidateArgs(Dummy.read, &buf, null, &out_crc, 8, 4, 2));
    try testing.expectEqual(t.k_ra8_err_null_ptr, internalCrcStreamValidateArgs(Dummy.read, &buf, &out_sz, null, 8, 4, 2));
    try testing.expectEqual(t.k_ra8_err_invalid_size, internalCrcStreamValidateArgs(Dummy.read, &buf, &out_sz, &out_crc, 8, 0, 2));
    try testing.expectEqual(t.k_ra8_err_invalid_size, internalCrcStreamValidateArgs(Dummy.read, &buf, &out_sz, &out_crc, 9, 4, 2));
    try testing.expectEqual(t.k_ra8_ok, internalCrcStreamValidateArgs(Dummy.read, &buf, &out_sz, &out_crc, 9, 4, 3));
}

test "rabook_import: priv_rabook_import_crc_stream hashes multi-chunk stream and rejects short EOF" {
    const testing = std.testing;
    const Feed = struct {
        data: []const u8,
        pos: usize = 0,
        fn read(ctx: ?*anyopaque, dst: ?[*]u8, cap: u32, got: ?*u32) callconv(.c) t.ra8_err_t {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            const rem = self.data.len - self.pos;
            const take = @min(@as(usize, cap), rem);
            if (take > 0) @memcpy(dst.?[0..take], self.data[self.pos .. self.pos + take]);
            self.pos += take;
            got.?.* = @intCast(take);
            return t.k_ra8_ok;
        }
    };
    var scratch: [3]u8 = undefined;
    var out_sz: u32 = 0;
    var out_crc: u32 = 0;

    var ok_feed = Feed{ .data = "123456789" };
    try testing.expectEqual(
        t.k_ra8_ok,
        priv_rabook_import_crc_stream(Feed.read, &ok_feed, 9, &scratch, 3, 3, &out_sz, &out_crc),
    );
    try testing.expectEqual(@as(u32, 9), out_sz);
    try testing.expectEqual(@as(u32, 0xCBF43926), out_crc);

    var short_feed = Feed{ .data = "1234" };
    try testing.expectEqual(
        t.k_ra8_err_invalid_size,
        priv_rabook_import_crc_stream(Feed.read, &short_feed, 9, &scratch, 3, 4, &out_sz, &out_crc),
    );
}

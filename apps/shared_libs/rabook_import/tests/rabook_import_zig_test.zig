//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig unit tests for `apps/shared_libs/rabook_import`.

const std = @import("std");
const t = @import("rabook_import_types");

export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}
export fn ra8_log_emit_warn(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}

// Stubs for symbols reachable via rabook_import_compiler when not invoked
// through the host C suites (tests/ handles full integration against real
// ra8_fs / ra8_vmem / epub / rabook_compile / book).
export fn ra8_fs_open(
    _: ?*t.Ra8FsMount,
    _: ?[*:0]const u8,
    _: u8,
    _: ?*?*t.Ra8FsFile,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_invalid_arg;
}
export fn ra8_fs_close(_: ?*t.Ra8FsFile) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_fs_read(_: ?*t.Ra8FsFile, _: ?[*]u8, _: u32, _: ?*u32) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_fs_write_file(
    _: ?*t.Ra8FsMount,
    _: ?[*:0]const u8,
    _: ?[*]const u8,
    _: u32,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_fs_seek(_: ?*t.Ra8FsFile, _: u64) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_fs_size(_: ?*const t.Ra8FsFile, _: ?*u64) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_fs_unlink(_: ?*const t.Ra8FsMount, _: ?[*:0]const u8) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_fs_rename(
    _: ?*const t.Ra8FsMount,
    _: ?[*:0]const u8,
    _: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn epub_open_streamed(
    _: ?*const t.EpubStreamMedia,
    _: ?[*:0]const u8,
    _: ?*t.EpubBook,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_err_invalid_arg;
}
export fn epub_close(_: ?*t.EpubBook) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn book_validate(_: ?[*]const u8, _: usize) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn rabook_compile_from_epub(
    _: ?*t.EpubBook,
    _: ?*const t.Ra8RabookBuffers,
    _: ?*const t.Ra8RabookPipelineScratch,
    _: ?*t.Ra8FsMount,
    _: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_vsource_init(_: ?*t.Ra8Vsource, _: ?[*]t.Ra8VsourceObj, _: u32) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_vsource_add_paged(
    _: ?*t.Ra8Vsource,
    _: ?t.Ra8VsourceReadFn,
    _: ?*anyopaque,
    _: u64,
    _: u64,
    _: ?*u32,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_vsource_loader(
    _: ?*anyopaque,
    _: ?*const t.Ra8VmemKey,
    _: ?[*]u8,
    _: u32,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_vmem_init(_: ?*t.Ra8Vmem, _: ?*const t.Ra8VmemCfg) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_vmem_stream_init(
    _: ?*t.Ra8VmemStream,
    _: ?*t.Ra8Vmem,
    _: u32,
    _: u64,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}
export fn ra8_vmem_stream_read(
    _: ?*anyopaque,
    _: u64,
    _: ?*anyopaque,
    _: u32,
    _: ?*u32,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

extern fn rabook_import_crc_stream_test(
    read_fn: ?t.RabookImportReadFn,
    read_ctx: ?*anyopaque,
    expected_size: u64,
    buf: ?[*]u8,
    cap: u32,
    max_reads: u32,
    out_size: ?*u32,
    out_crc: ?*u32,
) callconv(.c) t.ra8_err_t;
extern fn rabook_import_open(
    cfg: ?*const t.RabookImportCfg,
    epub_path: ?[*:0]const u8,
    out_cache_path: ?[*]u8,
    cache_path_cap: u32,
    out_outcome: ?*u8,
) callconv(.c) t.ra8_err_t;
extern fn rabook_import_compile_adapter(
    compile_ctx: ?*anyopaque,
    mount: ?*t.Ra8FsMount,
    epub_path: ?[*:0]const u8,
    out_path: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t;
extern fn rabook_import_compile_adapter_m33(
    compile_ctx: ?*anyopaque,
    mount: ?*t.Ra8FsMount,
    epub_path: ?[*:0]const u8,
    out_path: ?[*:0]const u8,
) callconv(.c) t.ra8_err_t;

const StreamCtx = struct {
    data: []const u8,
    pos: usize = 0,
    max_chunk: u32 = 4,
};

fn memStreamRead(ctx: ?*anyopaque, buf: ?[*]u8, requested: u32, out_read: ?*u32) callconv(.c) t.ra8_err_t {
    const s: *StreamCtx = @ptrCast(@alignCast(ctx orelse return t.k_ra8_err_null_ptr));
    const dst = buf orelse return t.k_ra8_err_null_ptr;
    const got_ptr = out_read orelse return t.k_ra8_err_null_ptr;
    const avail = s.data.len - s.pos;
    const n: usize = @min(@min(avail, requested), s.max_chunk);
    if (n > 0) @memcpy(dst[0..n], s.data[s.pos..][0..n]);
    s.pos += n;
    got_ptr.* = @intCast(n);
    return t.k_ra8_ok;
}

fn dummyCompile(_: ?*anyopaque, _: ?*t.Ra8FsMount, _: ?[*:0]const u8, _: ?[*:0]const u8) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

fn dummyDispatch(
    _: ?*anyopaque,
    _: ?[*]const u8,
    _: u32,
    _: ?[*]u8,
    _: u32,
    _: ?*u32,
) callconv(.c) t.ra8_err_t {
    return t.k_ra8_ok;
}

test "rabook_import_crc_stream_test computes IEEE CRC-32 across chunks" {
    const payload = "123456789";
    var s: StreamCtx = .{ .data = payload, .max_chunk = 3 };
    var scratch: [4]u8 = @splat(0);
    var out_sz: u32 = 0;
    var out_crc: u32 = 0;
    try std.testing.expectEqual(
        t.k_ra8_ok,
        rabook_import_crc_stream_test(memStreamRead, &s, payload.len, &scratch, scratch.len, 8, &out_sz, &out_crc),
    );
    try std.testing.expectEqual(@as(u32, 9), out_sz);
    try std.testing.expectEqual(@as(u32, 0xCBF43926), out_crc);
}

test "rabook_import_crc_stream_test rejects invalid args and short streams" {
    var s: StreamCtx = .{ .data = "abc" };
    var scratch: [4]u8 = @splat(0);
    var out_sz: u32 = 99;
    var out_crc: u32 = 77;
    try std.testing.expectEqual(
        t.k_ra8_err_null_ptr,
        rabook_import_crc_stream_test(null, &s, 3, &scratch, 4, 4, &out_sz, &out_crc),
    );
    try std.testing.expectEqual(
        t.k_ra8_err_invalid_size,
        rabook_import_crc_stream_test(memStreamRead, &s, 3, &scratch, 0, 4, &out_sz, &out_crc),
    );
    // Expected 5 bytes from a 3-byte stream -> short read (got == 0 before expected_size).
    try std.testing.expectEqual(
        t.k_ra8_err_invalid_size,
        rabook_import_crc_stream_test(memStreamRead, &s, 5, &scratch, 4, 4, &out_sz, &out_crc),
    );
    try std.testing.expectEqual(@as(u32, 99), out_sz);
    try std.testing.expectEqual(@as(u32, 77), out_crc);
}

test "rabook_import_open validates pointers, stem, and buffer bounds" {
    var dummy_mount: u8 = 0;
    var scratch: [16]u8 = @splat(0);
    const cfg: t.RabookImportCfg = .{
        .mount = @ptrCast(&dummy_mount),
        .compile = dummyCompile,
        .scratch = &scratch,
        .scratch_cap = scratch.len,
        .format_version = 1,
        .importer_version = 1,
    };
    var out_path: [32]u8 = @splat(0);
    var outcome: u8 = 0;
    try std.testing.expectEqual(
        t.k_ra8_err_null_ptr,
        rabook_import_open(null, "a.epub", &out_path, out_path.len, &outcome),
    );
    try std.testing.expectEqual(
        t.k_ra8_err_invalid_size,
        rabook_import_open(&cfg, "a.epub", &out_path, 0, &outcome),
    );
    try std.testing.expectEqual(
        t.k_ra8_err_invalid_arg,
        rabook_import_open(&cfg, "/", &out_path, out_path.len, &outcome),
    );
    try std.testing.expectEqual(
        t.k_ra8_err_invalid_size,
        rabook_import_open(&cfg, "book.epub", &out_path, 4, &outcome),
    );
}

test "rabook_import_compile_adapter and m33 adapter validate required pointers" {
    var dummy_mount: u8 = 0;
    var ctx: t.RabookImportCompilerCtx = .{};
    var m33: t.RabookImportCompilerM33Ctx = .{ .dispatch = dummyDispatch };
    try std.testing.expectEqual(
        t.k_ra8_err_null_ptr,
        rabook_import_compile_adapter(null, @ptrCast(&dummy_mount), "a.epub", "a.tmp"),
    );
    try std.testing.expectEqual(
        t.k_ra8_err_null_ptr,
        rabook_import_compile_adapter(&ctx, null, "a.epub", "a.tmp"),
    );
    try std.testing.expectEqual(
        t.k_ra8_err_null_ptr,
        rabook_import_compile_adapter_m33(null, @ptrCast(&dummy_mount), "a.epub", "a.tmp"),
    );
    m33.dispatch = null;
    try std.testing.expectEqual(
        t.k_ra8_err_null_ptr,
        rabook_import_compile_adapter_m33(&m33, @ptrCast(&dummy_mount), "a.epub", "a.tmp"),
    );
}

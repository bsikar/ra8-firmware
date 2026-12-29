//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Transparent whole-file compress-on-write / decompress-on-read over the
//! ra8_io VFS (RA8FW-1195) behind the
//! unchanged C headers in inc/.
//!
//! The layer composes the buffer-to-buffer codec (fw_compress /
//! ra8_decompress, Zig since RA8FW-1155) with the VFS file ops
//! (ra8_io_vfs_open + ra8_fs_write / ra8_fs_read + ra8_fs_close), which stay
//! ABI: `extern` decls resolve to whatever library the image links (the
//! ra8_io fabric). Every buffer is caller-provided, so the allocator is never
//! touched. The test step links teststub/vfs_compress_test_stubs.zig, stand-ins
//! for the VFS seam (a RAM-backed file) and a reversible codec stub; the real
//! codec has its own package tests (RA8FW-1155).

const std = @import("std");

const io_err = @import("err.zig");
const vfs_mod = @import("ra8_io_vfs.zig");

pub const Ra8Err = io_err.Err;
pub const ra8_ok: Ra8Err = io_err.ok;
pub const ra8_err_invalid_size: Ra8Err = io_err.invalid_size;
pub const ra8_err_null_ptr: Ra8Err = io_err.null_ptr;

const fw_fs = @import("fw_fs");
const compress = @import("fw_compress");

const ra8_fs_mode_read: u8 = fw_fs.mode_read;
const ra8_fs_mode_write: u8 = fw_fs.mode_write;
const FsFile = fw_fs.File;

pub const Hooks = struct {
    vfs_open: *const fn (?[*:0]const u8, u8, ?*?*FsFile) Ra8Err = defaultVfsOpen,
    fs_close: *const fn (?*FsFile) Ra8Err = defaultFsClose,
    fs_read: *const fn (?*FsFile, ?[*]u8, u32, ?*u32) Ra8Err = defaultFsRead,
    fs_write: *const fn (?*FsFile, ?[*]const u8, u32) Ra8Err = defaultFsWrite,
    compress_fn: *const fn (?[*]const u8, u32, ?[*]u8, u32, ?*anyopaque, u32, ?*u32) Ra8Err = defaultCompress,
    decompress_fn: *const fn (?[*]const u8, u32, ?[*]u8, u32, ?*u32) Ra8Err = defaultDecompress,

    fn defaultVfsOpen(path: ?[*:0]const u8, mode: u8, out_file: ?*?*FsFile) Ra8Err {
        return vfs_mod.ra8_io_vfs_open(path, mode, @ptrCast(out_file));
    }
    fn defaultFsClose(file: ?*FsFile) Ra8Err {
        return fw_fs.abi.ra8_fs_close(file);
    }
    fn defaultFsRead(file: ?*FsFile, buf: ?[*]u8, max_len: u32, got_len: ?*u32) Ra8Err {
        return fw_fs.abi.ra8_fs_read(file, buf, max_len, got_len);
    }
    fn defaultFsWrite(file: ?*FsFile, buf: ?[*]const u8, len: u32) Ra8Err {
        return fw_fs.abi.ra8_fs_write(file, buf, len);
    }
    fn defaultCompress(src: ?[*]const u8, src_len: u32, out: ?[*]u8, out_cap: u32, scratch: ?*anyopaque, scratch_len: u32, out_len: ?*u32) Ra8Err {
        const src_ptr = src orelse return ra8_err_null_ptr;
        const out_ptr = out orelse return ra8_err_null_ptr;
        const scratch_ptr = scratch orelse return ra8_err_null_ptr;
        const out_len_ptr = out_len orelse return ra8_err_null_ptr;
        const scratch_bytes: [*]u8 = @ptrCast(scratch_ptr);
        const written = compress.compress(src_ptr[0..src_len], out_ptr[0..out_cap], scratch_bytes[0..scratch_len]) catch |e| return compress.toErrCode(e);
        out_len_ptr.* = @intCast(written);
        return ra8_ok;
    }
    fn defaultDecompress(src: ?[*]const u8, src_len: u32, out: ?[*]u8, out_cap: u32, out_len: ?*u32) Ra8Err {
        const src_ptr = src orelse return ra8_err_null_ptr;
        const out_ptr = out orelse return ra8_err_null_ptr;
        const out_len_ptr = out_len orelse return ra8_err_null_ptr;
        const written = compress.decompress(src_ptr[0..src_len], out_ptr[0..out_cap]) catch |e| return compress.toErrCode(e);
        out_len_ptr.* = @intCast(written);
        return ra8_ok;
    }
};

pub var hooks: Hooks = .{};

pub fn setHooks(next: Hooks) void {
    hooks = next;
}

pub fn resetHooks() void {
    hooks = .{};
}

inline fn ra8_io_vfs_open(path: ?[*:0]const u8, mode: u8, out_file: ?*?*FsFile) Ra8Err {
    return hooks.vfs_open(path, mode, out_file);
}
inline fn ra8_fs_close(file: ?*FsFile) Ra8Err {
    return hooks.fs_close(file);
}
inline fn ra8_fs_read(file: ?*FsFile, buf: ?[*]u8, max_len: u32, got_len: ?*u32) Ra8Err {
    return hooks.fs_read(file, buf, max_len, got_len);
}
inline fn ra8_fs_write(file: ?*FsFile, buf: ?[*]const u8, len: u32) Ra8Err {
    return hooks.fs_write(file, buf, len);
}
inline fn fw_compress(src: ?[*]const u8, src_len: u32, out: ?[*]u8, out_cap: u32, scratch: ?*anyopaque, scratch_len: u32, out_len: ?*u32) Ra8Err {
    return hooks.compress_fn(src, src_len, out, out_cap, scratch, scratch_len, out_len);
}
inline fn ra8_decompress(src: ?[*]const u8, src_len: u32, out: ?[*]u8, out_cap: u32, out_len: ?*u32) Ra8Err {
    return hooks.decompress_fn(src, src_len, out, out_cap, out_len);
}

/// ra8_vfs_compress: `[[nodiscard]] Ra8Err ra8_vfs_compress_write(...)`.
/// Validate, compress into the caller blob, stream the blob to the file.
pub fn ra8_vfs_compress_write(
    path: ?[*:0]const u8,
    src: ?[*]const u8,
    src_len: u32,
    scratch: ?*anyopaque,
    scratch_len: u32,
    blob_buf: ?[*]u8,
    blob_cap: u32,
    out_blob_len: ?*u32,
) Ra8Err {
    const p = path orelse return ra8_err_null_ptr;
    const src_ptr = src orelse return ra8_err_null_ptr;
    const scratch_ptr = scratch orelse return ra8_err_null_ptr;
    const blob_ptr = blob_buf orelse return ra8_err_null_ptr;
    const out_len_ptr = out_blob_len orelse return ra8_err_null_ptr;

    var blob_len: u32 = 0;
    const cerr = fw_compress(src_ptr, src_len, blob_ptr, blob_cap, scratch_ptr, scratch_len, &blob_len);
    if (cerr != ra8_ok) {
        return cerr;
    }
    if (blob_len > blob_cap) {
        return ra8_err_invalid_size;
    }
    const werr = store_blob(p, blob_ptr, blob_len);
    if (werr != ra8_ok) {
        return werr;
    }
    out_len_ptr.* = blob_len;
    return ra8_ok;
}

/// ra8_vfs_compress: `[[nodiscard]] Ra8Err ra8_vfs_compress_read(...)`.
/// Pull the whole blob off the file, inflate it into the caller output.
pub fn ra8_vfs_compress_read(
    path: ?[*:0]const u8,
    blob_buf: ?[*]u8,
    blob_cap: u32,
    out: ?[*]u8,
    out_cap: u32,
    out_len: ?*u32,
) Ra8Err {
    const p = path orelse return ra8_err_null_ptr;
    const blob_ptr = blob_buf orelse return ra8_err_null_ptr;
    const out_ptr = out orelse return ra8_err_null_ptr;
    const out_len_ptr = out_len orelse return ra8_err_null_ptr;

    var blob_len: u32 = 0;
    const lerr = load_blob(p, blob_ptr, blob_cap, &blob_len);
    if (lerr != ra8_ok) {
        return lerr;
    }
    return ra8_decompress(blob_ptr, blob_len, out_ptr, out_cap, out_len_ptr);
}

/// Open `path` for write, stream the whole blob, close. The write and close
/// error codes are captured separately so the file is always closed even when
/// the write fails; the write error takes precedence over the close error.
fn store_blob(path: [*:0]const u8, blob: [*]const u8, blob_len: u32) Ra8Err {
    var f: ?*FsFile = null;
    const oerr = ra8_io_vfs_open(path, ra8_fs_mode_write, &f);
    if (oerr != ra8_ok) {
        return oerr;
    }
    const file = f orelse return ra8_err_null_ptr;
    const werr = ra8_fs_write(file, blob, blob_len);
    const cerr = ra8_fs_close(file);
    if (werr != ra8_ok) {
        return werr;
    }
    return cerr;
}

/// Open `path` for read, copy up to `blob_cap` bytes, close. Same
/// close-always discipline. Because ra8_fs_read caps the copy at blob_cap, a
/// blob that fills the buffer exactly cannot be told from a truncated larger
/// file, so a full-buffer read is rejected as invalid_size.
fn load_blob(path: [*:0]const u8, blob_buf: [*]u8, blob_cap: u32, out_blob_len: *u32) Ra8Err {
    var f: ?*FsFile = null;
    const oerr = ra8_io_vfs_open(path, ra8_fs_mode_read, &f);
    if (oerr != ra8_ok) {
        return oerr;
    }
    const file = f orelse return ra8_err_null_ptr;
    var blob_len: u32 = 0;
    const rerr = ra8_fs_read(file, blob_buf, blob_cap, &blob_len);
    const cerr = ra8_fs_close(file);
    if (rerr != ra8_ok) {
        return rerr;
    }
    if (cerr != ra8_ok) {
        return cerr;
    }
    if (blob_len >= blob_cap) {
        return ra8_err_invalid_size;
    }
    out_blob_len.* = blob_len;
    return ra8_ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const vfs = @import("ra8_vfs_compress.zig");
    const stubs = @import("vfs_stubs");
    fn stubOpen(path: ?[*:0]const u8, mode: u8, out_file: ?*?*FsFile) Ra8Err {
        return stubs.vfsOpen(path, mode, @ptrCast(out_file));
    }
    fn stubClose(file: ?*FsFile) Ra8Err {
        return stubs.fsClose(@ptrCast(file));
    }
    fn stubRead(file: ?*FsFile, buf: ?[*]u8, max_len: u32, got_len: ?*u32) Ra8Err {
        return stubs.fsRead(@ptrCast(file), buf, max_len, got_len);
    }
    fn stubWrite(file: ?*FsFile, buf: ?[*]const u8, len: u32) Ra8Err {
        return stubs.fsWrite(@ptrCast(file), buf, len);
    }
    fn installStubs() void {
        stubs.reset();
        vfs.setHooks(.{
            .vfs_open = stubOpen,
            .fs_close = stubClose,
            .fs_read = stubRead,
            .fs_write = stubWrite,
            .compress_fn = stubs.compressFn,
            .decompress_fn = stubs.decompressFn,
        });
    }

    test "write rejects null pointers" {
        installStubs();
        var blob: [16]u8 = undefined;
        var scratch: [8]u8 = undefined;
        var out_len: u32 = 0;
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_write(null, &blob, 1, &scratch, 8, &blob, 16, &out_len));
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_write("ram:/a", null, 1, &scratch, 8, &blob, 16, &out_len));
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_write("ram:/a", &blob, 1, null, 8, &blob, 16, &out_len));
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_write("ram:/a", &blob, 1, &scratch, 8, null, 16, &out_len));
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_write("ram:/a", &blob, 1, &scratch, 8, &blob, 16, null));
    }

    test "read rejects null pointers" {
        installStubs();
        var blob: [16]u8 = undefined;
        var out: [16]u8 = undefined;
        var out_len: u32 = 0;
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_read(null, &blob, 16, &out, 16, &out_len));
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_read("ram:/a", null, 16, &out, 16, &out_len));
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_read("ram:/a", &blob, 16, null, 16, &out_len));
        try std.testing.expectEqual(vfs.ra8_err_null_ptr, vfs.ra8_vfs_compress_read("ram:/a", &blob, 16, &out, 16, null));
    }

    test "round trip through the stubbed VFS" {
        installStubs();
        var payload: [24]u8 = undefined;
        for (&payload, 0..) |*b, i| b.* = @intCast(i * 7 + 1);
        var blob: [64]u8 = undefined;
        var scratch: [8]u8 = undefined;
        var blob_len: u32 = 0;
        var restored: [32]u8 = undefined;
        var out_len: u32 = 0;

        try std.testing.expectEqual(vfs.ra8_ok, vfs.ra8_vfs_compress_write("ram:/STORY.RBK", &payload, payload.len, &scratch, scratch.len, &blob, blob.len, &blob_len));
        try std.testing.expectEqual(@as(u32, payload.len + 4), blob_len);
        try std.testing.expectEqual(vfs.ra8_ok, vfs.ra8_vfs_compress_read("ram:/STORY.RBK", &blob, blob.len, &restored, restored.len, &out_len));
        try std.testing.expectEqual(payload.len, out_len);
        try std.testing.expectEqualSlices(u8, &payload, restored[0..out_len]);
    }

    test "blob filling blob_cap exactly is refused as invalid_size" {
        installStubs();
        var payload: [16]u8 = undefined;
        @memset(&payload, 0x42);
        var blob: [24]u8 = undefined;
        var scratch: [8]u8 = undefined;
        var blob_len: u32 = 0;
        var out: [16]u8 = undefined;
        var out_len: u32 = 0;
        // The stub codec writes 20 bytes for this payload; a read whose blob_cap
        // equals the on-disk size hits the truncation refusal.
        try std.testing.expectEqual(vfs.ra8_ok, vfs.ra8_vfs_compress_write("ram:/FULL", &payload, payload.len, &scratch, scratch.len, &blob, blob.len, &blob_len));
        try std.testing.expectEqual(@as(u32, 20), blob_len);
        try std.testing.expectEqual(vfs.ra8_err_invalid_size, vfs.ra8_vfs_compress_read("ram:/FULL", &blob, blob_len, &out, out.len, &out_len));
    }

    test "missing mount propagates not_found" {
        installStubs();
        var payload: [4]u8 = .{ 1, 2, 3, 4 };
        var blob: [32]u8 = undefined;
        var scratch: [8]u8 = undefined;
        var blob_len: u32 = 0;
        var out: [32]u8 = undefined;
        var out_len: u32 = 0;
        // The stub VFS refuses "absent:/..." with ra8_err_not_found (0x106).
        try std.testing.expectEqual(io_err.not_found, vfs.ra8_vfs_compress_write("absent:/X", &payload, payload.len, &scratch, scratch.len, &blob, blob.len, &blob_len));
        try std.testing.expectEqual(io_err.not_found, vfs.ra8_vfs_compress_read("absent:/X", &blob, blob.len, &out, out.len, &out_len));
    }

    test "zero-length payload round trips and zero blob_cap read is refused" {
        installStubs();
        var empty_src: [1]u8 = .{0};
        var blob: [16]u8 = @splat(0);
        var scratch: [8]u8 = @splat(0);
        var blob_len: u32 = 99;
        var out: [8]u8 = @splat(0);
        var out_len: u32 = 99;

        try std.testing.expectEqual(vfs.ra8_ok, vfs.ra8_vfs_compress_write("ram:/EMPTY", &empty_src, 0, &scratch, scratch.len, &blob, blob.len, &blob_len));
        try std.testing.expectEqual(@as(u32, 4), blob_len);
        try std.testing.expectEqual(vfs.ra8_err_invalid_size, vfs.ra8_vfs_compress_read("ram:/EMPTY", &blob, 0, &out, out.len, &out_len));
        try std.testing.expectEqual(vfs.ra8_ok, vfs.ra8_vfs_compress_read("ram:/EMPTY", &blob, blob.len, &out, out.len, &out_len));
        try std.testing.expectEqual(@as(u32, 0), out_len);
    }
};

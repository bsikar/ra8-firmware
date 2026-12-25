//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tool that streams compiled `.rabook` books into an atomic FAT32 image.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const books = @import("mkbookimg_books.zig");

const err = fw_core.err;

pub const k_block_size: u32 = 512;
pub const k_img_sectors: u32 = 131072;
pub const k_max_books: usize = 32;
pub const k_stream_chunk_bytes: usize = 16 * 1024;
pub const k_host_path_cap: usize = 4096;
pub const k_host_name_cap: usize = 256;
const k_temp_create_attempts: u32 = 128;
const k_output_create_mode: std.c.mode_t = 0o666;
const k_eintr: c_int = @backingInt(std.c.E.INTR);
const k_eexist: c_int = @backingInt(std.c.E.EXIST);

pub const Disk = struct {
    block_count: u64,
    block_size: u32,
    fd: c_int,
    io_failed: bool = false,
};

const Output = struct {
    final_name: [k_host_name_cap]u8 = @splat(0),
    temp_name: [k_host_name_cap]u8 = @splat(0),
    directory_fd: c_int = -1,
    image_fd: c_int = -1,
    temp_exists: bool = false,
};

pub fn diag(text: []const u8) void {
    var offset: usize = 0;
    while (offset < text.len) {
        const n = std.c.write(std.c.STDERR_FILENO, text.ptr + offset, text.len - offset);
        if (n < 0 and std.c._errno().* == k_eintr) continue;
        if (n <= 0) return;
        offset += @intCast(n);
    }
}

pub fn diagU64(value: u64) void {
    var buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "{d}", .{value}) catch return;
    diag(s);
}

pub fn preadExact(fd: c_int, offset: u64, bytes: [*]u8, length: usize) bool {
    const max_i64: u64 = @intCast(std.math.maxInt(i64));
    if (offset > max_i64 or length > (max_i64 - offset)) return false;
    var done: usize = 0;
    while (done < length) {
        const req = @min(length - done, @as(usize, @intCast(std.math.maxInt(isize))));
        const got = std.c.pread(fd, bytes + done, req, @intCast(offset + done));
        if (got < 0 and std.c._errno().* == k_eintr) continue;
        if (got <= 0) return false;
        done += @intCast(got);
    }
    return true;
}

fn pwriteExact(fd: c_int, offset: u64, bytes: [*]const u8, length: usize) bool {
    const max_i64: u64 = @intCast(std.math.maxInt(i64));
    if (offset > max_i64 or length > (max_i64 - offset)) return false;
    var done: usize = 0;
    while (done < length) {
        const req = @min(length - done, @as(usize, @intCast(std.math.maxInt(isize))));
        const put = std.c.pwrite(fd, bytes + done, req, @intCast(offset + done));
        if (put < 0 and std.c._errno().* == k_eintr) continue;
        if (put <= 0) return false;
        done += @intCast(put);
    }
    return true;
}

fn blockRange(disk: *const Disk, lba: u64, count: u32, out_offset: *u64, out_bytes: *usize) bool {
    if (lba > disk.block_count or @as(u64, count) > (disk.block_count - lba) or
        disk.block_size == 0 or lba > (std.math.maxInt(u64) / @as(u64, disk.block_size)) or @as(usize, count) > (std.math.maxInt(usize) / @as(usize, disk.block_size)))
    {
        return false;
    }
    const offset = lba * @as(u64, disk.block_size);
    const bytes = @as(usize, count) * @as(usize, disk.block_size);
    const max_i64: u64 = @intCast(std.math.maxInt(i64));
    if (offset > max_i64 or bytes > (max_i64 - offset)) return false;
    out_offset.* = offset;
    out_bytes.* = bytes;
    return true;
}

fn diskRead(ctx: ?*anyopaque, lba: u64, count: u32, buffer: [*]u8) callconv(.c) err.ra8_err_t {
    const disk: *Disk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_out_of_range));
    if (disk.io_failed) return err.k_ra8_err_out_of_range;
    var offset: u64 = 0;
    var bytes: usize = 0;
    if (!blockRange(disk, lba, count, &offset, &bytes)) return err.k_ra8_err_out_of_range;
    if (!preadExact(disk.fd, offset, buffer, bytes)) {
        disk.io_failed = true;
        return err.k_ra8_fail;
    }
    return err.k_ra8_ok;
}

fn diskWrite(ctx: ?*anyopaque, lba: u64, count: u32, buffer: [*]const u8) callconv(.c) err.ra8_err_t {
    const disk: *Disk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_out_of_range));
    if (disk.io_failed) return err.k_ra8_err_out_of_range;
    var offset: u64 = 0;
    var bytes: usize = 0;
    if (!blockRange(disk, lba, count, &offset, &bytes)) return err.k_ra8_err_out_of_range;
    if (!pwriteExact(disk.fd, offset, buffer, bytes)) {
        disk.io_failed = true;
        return err.k_ra8_fail;
    }
    return err.k_ra8_ok;
}

fn diskCapacity(ctx: ?*anyopaque, block_count: *u64, block_size: *u32) callconv(.c) err.ra8_err_t {
    const disk: *const Disk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    block_count.* = disk.block_count;
    block_size.* = disk.block_size;
    return err.k_ra8_ok;
}

fn splitOutput(path: []const u8, parent: *[k_host_path_cap]u8, leaf: *[k_host_name_cap]u8) bool {
    if (path.len == 0 or path.len >= k_host_path_cap) return false;
    const slash_idx = std.mem.lastIndexOfScalar(u8, path, '/');
    const parent_slice: []const u8 = if (slash_idx) |idx| (if (idx == 0) "/" else path[0..idx]) else ".";
    const leaf_slice: []const u8 = if (slash_idx) |idx| path[idx + 1 ..] else path;
    if (leaf_slice.len == 0 or leaf_slice.len >= k_host_name_cap or parent_slice.len >= k_host_path_cap) return false;
    if (std.mem.eql(u8, leaf_slice, ".") or std.mem.eql(u8, leaf_slice, "..")) return false;
    @memcpy(parent[0..parent_slice.len], parent_slice);
    parent[parent_slice.len] = 0;
    @memcpy(leaf[0..leaf_slice.len], leaf_slice);
    leaf[leaf_slice.len] = 0;
    return true;
}

fn outputBegin(path: []const u8, output: *Output) bool {
    output.* = .{};
    var parent: [k_host_path_cap]u8 = @splat(0);
    if (!splitOutput(path, &parent, &output.final_name)) return false;

    const dir_flags: std.c.O = .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true, .NOFOLLOW = true };
    output.directory_fd = std.c.open(@ptrCast(&parent), dir_flags);
    if (output.directory_fd < 0) return false;

    const pid: u64 = @intCast(std.c.getpid());
    const file_flags: std.c.O = .{ .ACCMODE = .RDWR, .CREAT = true, .EXCL = true, .CLOEXEC = true, .NOFOLLOW = true };
    var attempt: u32 = 0;
    while (attempt < k_temp_create_attempts) : (attempt += 1) {
        const written = std.fmt.bufPrint(&output.temp_name, ".mkbookimg.tmp.{d}.{d}", .{ pid, attempt }) catch break;
        if (written.len >= k_host_name_cap) break;
        output.temp_name[written.len] = 0;
        output.image_fd = std.c.openat(output.directory_fd, @ptrCast(&output.temp_name), file_flags, k_output_create_mode);
        if (output.image_fd >= 0 or std.c._errno().* != k_eexist) break;
    }
    if (output.image_fd < 0) {
        _ = std.c.close(output.directory_fd);
        output.directory_fd = -1;
        return false;
    }
    output.temp_exists = true;
    const bytes: u64 = @as(u64, k_img_sectors) * @as(u64, k_block_size);
    if (std.c.ftruncate(output.image_fd, @intCast(bytes)) != 0) {
        outputAbort(output);
        return false;
    }
    return true;
}

fn outputAbort(output: *Output) void {
    if (output.image_fd >= 0) {
        _ = std.c.close(output.image_fd);
        output.image_fd = -1;
    }
    if (output.temp_exists and output.directory_fd >= 0) {
        _ = std.c.unlinkat(output.directory_fd, @ptrCast(&output.temp_name), 0);
        output.temp_exists = false;
    }
    if (output.directory_fd >= 0) {
        _ = std.c.close(output.directory_fd);
        output.directory_fd = -1;
    }
}

fn outputCommit(output: *Output) bool {
    var ok = std.c.fsync(output.image_fd) == 0;
    if (std.c.close(output.image_fd) != 0) ok = false;
    output.image_fd = -1;
    if (ok and std.c.renameat(output.directory_fd, @ptrCast(&output.temp_name), output.directory_fd, @ptrCast(&output.final_name)) == 0) {
        output.temp_exists = false;
        if (std.c.fsync(output.directory_fd) != 0) ok = false;
    } else {
        ok = false;
    }
    if (output.temp_exists) {
        _ = std.c.unlinkat(output.directory_fd, @ptrCast(&output.temp_name), 0);
        output.temp_exists = false;
    }
    if (std.c.close(output.directory_fd) != 0) ok = false;
    output.directory_fd = -1;
    return ok;
}

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len < 3) {
        diag("usage: mkbookimg <out.img> <book1.rabook> [book2.rabook ...]\n");
        return 2;
    }
    const book_count = args.len - 2;
    if (book_count > k_max_books) {
        diag("mkbookimg: too many books (max 32)\n");
        return 2;
    }

    var output: Output = .{};
    if (!outputBegin(args[1], &output)) {
        diag("mkbookimg: cannot create a safe sibling temporary for ");
        diag(args[1]);
        diag("\n");
        return 1;
    }

    var disk = Disk{
        .block_count = k_img_sectors,
        .block_size = k_block_size,
        .fd = output.image_fd,
    };
    const backend = fw_fs.Backend{
        .read_block = diskRead,
        .write_block = diskWrite,
        .get_capacity = diskCapacity,
        .ctx = &disk,
    };
    var ok = books.buildImage(&backend, args[2..], &disk);
    if (ok) {
        ok = outputCommit(&output);
    } else {
        outputAbort(&output);
    }
    if (!ok) {
        diag("mkbookimg: image generation failed; destination preserved\n");
        return 1;
    }
    diag("mkbookimg: wrote ");
    diag(args[1]);
    diag(" (");
    diagU64(book_count);
    diag(" book(s), 64 MiB FAT32)\n");
    return 0;
}

test "mkbookimg FAT32 geometry constants and Output defaults stay locked" {
    const testing = std.testing;
    try testing.expectEqual(@as(u32, 512), k_block_size);
    try testing.expectEqual(@as(u32, 131072), k_img_sectors);
    try testing.expect(k_max_books >= 16);
    try testing.expectEqual(@as(usize, 0), k_stream_chunk_bytes % k_block_size);
    const out: Output = .{};
    try testing.expectEqual(@as(c_int, -1), out.directory_fd);
    try testing.expectEqual(@as(c_int, -1), out.image_fd);
    try testing.expect(!out.temp_exists);
}

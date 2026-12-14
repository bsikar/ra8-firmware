//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host tool that streams compiled `.rabook` books into an atomic FAT32 image.

const std = @import("std");
const c = @import("c");
const books = @import("mkbookimg_books.zig");

pub const Disk = struct {
    block_count: u64,
    block_size: u32,
    fd: c_int,
    io_failed: bool = false,
};

const Output = struct {
    final_name: [c.k_host_name_cap]u8 = @splat(0),
    temp_name: [c.k_host_name_cap]u8 = @splat(0),
    directory_fd: c_int = -1,
    image_fd: c_int = -1,
    temp_exists: bool = false,
};

pub fn diag(text: []const u8) void {
    var offset: usize = 0;
    while (offset < text.len) {
        const n = c.write(c.STDERR_FILENO, text.ptr + offset, text.len - offset);
        if (n < 0 and c.__errno_location().* == c.EINTR) continue;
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
        const got = c.pread(fd, bytes + done, req, @intCast(offset + done));
        if (got < 0 and c.__errno_location().* == c.EINTR) continue;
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
        const put = c.pwrite(fd, bytes + done, req, @intCast(offset + done));
        if (put < 0 and c.__errno_location().* == c.EINTR) continue;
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

fn diskRead(ctx: ?*anyopaque, lba: u64, count: u32, buffer: [*c]u8) callconv(.c) c.ra8_err_t {
    const disk: *Disk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_out_of_range));
    if (buffer == null or disk.io_failed) return c.k_ra8_err_out_of_range;
    var offset: u64 = 0;
    var bytes: usize = 0;
    if (!blockRange(disk, lba, count, &offset, &bytes)) return c.k_ra8_err_out_of_range;
    if (!preadExact(disk.fd, offset, buffer, bytes)) {
        disk.io_failed = true;
        return c.k_ra8_fail;
    }
    return c.k_ra8_ok;
}

fn diskWrite(ctx: ?*anyopaque, lba: u64, count: u32, buffer: [*c]const u8) callconv(.c) c.ra8_err_t {
    const disk: *Disk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_out_of_range));
    if (buffer == null or disk.io_failed) return c.k_ra8_err_out_of_range;
    var offset: u64 = 0;
    var bytes: usize = 0;
    if (!blockRange(disk, lba, count, &offset, &bytes)) return c.k_ra8_err_out_of_range;
    if (!pwriteExact(disk.fd, offset, buffer, bytes)) {
        disk.io_failed = true;
        return c.k_ra8_fail;
    }
    return c.k_ra8_ok;
}

fn diskCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const disk: *const Disk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    if (block_count == null or block_size == null) return c.k_ra8_err_null_ptr;
    block_count.* = disk.block_count;
    block_size.* = disk.block_size;
    return c.k_ra8_ok;
}

fn splitOutput(path: []const u8, parent: *[c.k_host_path_cap]u8, leaf: *[c.k_host_name_cap]u8) bool {
    if (path.len == 0 or path.len >= c.k_host_path_cap) return false;
    const slash_idx = std.mem.lastIndexOfScalar(u8, path, '/');
    const parent_slice: []const u8 = if (slash_idx) |idx| (if (idx == 0) "/" else path[0..idx]) else ".";
    const leaf_slice: []const u8 = if (slash_idx) |idx| path[idx + 1 ..] else path;
    if (leaf_slice.len == 0 or leaf_slice.len >= c.k_host_name_cap or parent_slice.len >= c.k_host_path_cap) return false;
    if (std.mem.eql(u8, leaf_slice, ".") or std.mem.eql(u8, leaf_slice, "..")) return false;
    @memcpy(parent[0..parent_slice.len], parent_slice);
    parent[parent_slice.len] = 0;
    @memcpy(leaf[0..leaf_slice.len], leaf_slice);
    leaf[leaf_slice.len] = 0;
    return true;
}

fn outputBegin(path: []const u8, output: *Output) bool {
    output.* = .{};
    var parent: [c.k_host_path_cap]u8 = @splat(0);
    if (!splitOutput(path, &parent, &output.final_name)) return false;

    output.directory_fd = c.open(&parent, c.O_RDONLY | c.O_DIRECTORY | c.O_CLOEXEC | c.O_NOFOLLOW);
    if (output.directory_fd < 0) return false;

    const pid: u64 = @intCast(c.getpid());
    const file_flags: c_int = c.O_RDWR | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC | c.O_NOFOLLOW;
    var attempt: u32 = 0;
    while (attempt < c.k_temp_create_attempts) : (attempt += 1) {
        const written = std.fmt.bufPrint(&output.temp_name, ".mkbookimg.tmp.{d}.{d}", .{ pid, attempt }) catch break;
        if (written.len >= c.k_host_name_cap) break;
        output.temp_name[written.len] = 0;
        output.image_fd = c.openat(output.directory_fd, &output.temp_name, file_flags, @as(c.mode_t, c.k_output_create_mode));
        if (output.image_fd >= 0 or c.__errno_location().* != c.EEXIST) break;
    }
    if (output.image_fd < 0) {
        _ = c.close(output.directory_fd);
        output.directory_fd = -1;
        return false;
    }
    output.temp_exists = true;
    const bytes: u64 = @as(u64, c.k_img_sectors) * @as(u64, c.k_block_size);
    if (c.ftruncate(output.image_fd, @intCast(bytes)) != 0) {
        _ = c.close(output.image_fd);
        output.image_fd = -1;
        _ = c.unlinkat(output.directory_fd, &output.temp_name, 0);
        output.temp_exists = false;
        _ = c.close(output.directory_fd);
        output.directory_fd = -1;
        return false;
    }
    return true;
}

fn outputAbort(output: *Output) void {
    if (output.image_fd >= 0) {
        _ = c.close(output.image_fd);
        output.image_fd = -1;
    }
    if (output.temp_exists and output.directory_fd >= 0) {
        _ = c.unlinkat(output.directory_fd, &output.temp_name, 0);
        output.temp_exists = false;
    }
    if (output.directory_fd >= 0) {
        _ = c.close(output.directory_fd);
        output.directory_fd = -1;
    }
}

fn outputCommit(output: *Output) bool {
    var ok = c.fsync(output.image_fd) == 0;
    if (c.close(output.image_fd) != 0) ok = false;
    output.image_fd = -1;
    if (ok and c.renameat(output.directory_fd, &output.temp_name, output.directory_fd, &output.final_name) == 0) {
        output.temp_exists = false;
        if (c.fsync(output.directory_fd) != 0) ok = false;
    } else {
        ok = false;
    }
    if (output.temp_exists) {
        _ = c.unlinkat(output.directory_fd, &output.temp_name, 0);
        output.temp_exists = false;
    }
    if (c.close(output.directory_fd) != 0) ok = false;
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
    if (book_count > c.k_max_books) {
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
        .block_count = c.k_img_sectors,
        .block_size = c.k_block_size,
        .fd = output.image_fd,
    };
    const backend = c.ra8_fs_backend_t{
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

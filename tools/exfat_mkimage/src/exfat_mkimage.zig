//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build an atomic deterministic exFAT showcase image through `fw_fs`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");

const err = fw_core.err;

const FormatOpts = extern struct {
    type: u8,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

extern fn ra8_fs_format(backend: *const fw_fs.Backend, opts: *const FormatOpts) callconv(.c) err.ra8_err_t;
extern fn ra8_fs_mkdir(handle: *fw_fs.Mount, path: [*:0]const u8) callconv(.c) err.ra8_err_t;

const k_mk_block_size: u32 = 512;
const k_mk_block_count: u32 = 131072;
const k_mk_payload: u32 = 32;
const k_mk_alphabet: u32 = 26;
const k_mk_path_cap: usize = 4096;
const k_mk_name_cap: usize = 256;
const k_mk_temp_attempts: u32 = 128;
const k_mk_create_mode: std.c.mode_t = 0o666;

const MkDisk = struct {
    block_count: u64,
    block_size: u32,
    fd: c_int,
    io_failed: bool = false,
};

const MkOutput = struct {
    final_name: [k_mk_name_cap]u8 = @splat(0),
    temp_name: [k_mk_name_cap]u8 = @splat(0),
    directory_fd: c_int = -1,
    image_fd: c_int = -1,
    temp_exists: bool = false,
};

const MkEntry = struct {
    path: [*:0]const u8,
    meaning: [*:0]const u8,
    is_dir: bool,
};

const s_entries = [_]MkEntry{
    .{ .path = "/\xD0\x9F\xD0\xB0\xD0\xBF\xD0\xBA\xD0\xB0", .meaning = "Cyrillic directory (Papka)", .is_dir = true },
    .{ .path = "/\xE4\xBD\xA0\xE5\xA5\xBD", .meaning = "CJK directory (ni hao)", .is_dir = true },
    .{ .path = "/Caf\xC3\xA9.txt", .meaning = "Latin-1 accent (Cafe.txt)", .is_dir = false },
    .{ .path = "/\xE4\xBD\xA0\xE5\xA5\xBD.txt", .meaning = "CJK filename", .is_dir = false },
    .{ .path = "/\xF0\x9F\x98\x80.txt", .meaning = "astral-plane emoji, a surrogate pair on disk", .is_dir = false },
    .{ .path = "/\xD0\x9F\xD0\xB0\xD0\xBF\xD0\xBA\xD0\xB0/n\xC3\xB6te.txt", .meaning = "non-ASCII file inside a non-ASCII directory", .is_dir = false },
    .{ .path = "/README.txt", .meaning = "plain ASCII control", .is_dir = false },
};

fn internalLog(fd: c_int, text: []const u8) void {
    var offset: usize = 0;
    while (offset < text.len) {
        const n = std.c.write(fd, text.ptr + offset, text.len - offset);
        if (n < 0 and std.c._errno().* == @backingInt(std.c.E.INTR)) continue;
        if (n <= 0) return;
        offset += @intCast(n);
    }
}

fn internalLogU64(fd: c_int, value: u64) void {
    var buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "{d}", .{value}) catch return;
    internalLog(fd, s);
}

fn preadExact(fd: c_int, offset: u64, bytes: [*]u8, length: usize) bool {
    const max_i64: u64 = @intCast(std.math.maxInt(i64));
    if (offset > max_i64 or length > (max_i64 - offset)) return false;
    var done: usize = 0;
    while (done < length) {
        const req = @min(length - done, @as(usize, @intCast(std.math.maxInt(isize))));
        const got = std.c.pread(fd, bytes + done, req, @intCast(offset + done));
        if (got < 0 and std.c._errno().* == @backingInt(std.c.E.INTR)) continue;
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
        if (put < 0 and std.c._errno().* == @backingInt(std.c.E.INTR)) continue;
        if (put <= 0) return false;
        done += @intCast(put);
    }
    return true;
}

fn blockRange(disk: *const MkDisk, lba: u64, count: u32, out_offset: *u64, out_bytes: *usize) bool {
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
    const disk: *MkDisk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_out_of_range));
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
    const disk: *MkDisk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_out_of_range));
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
    const disk: *const MkDisk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    block_count.* = disk.block_count;
    block_size.* = disk.block_size;
    return err.k_ra8_ok;
}

fn splitOutput(path: []const u8, parent: *[k_mk_path_cap]u8, leaf: *[k_mk_name_cap]u8) bool {
    if (path.len == 0) return false;
    const slash_idx = std.mem.lastIndexOfScalar(u8, path, '/');
    const parent_slice: []const u8 = if (slash_idx) |idx| (if (idx == 0) "/" else path[0..idx]) else ".";
    const leaf_slice: []const u8 = if (slash_idx) |idx| path[idx + 1 ..] else path;
    if (leaf_slice.len == 0 or leaf_slice.len >= k_mk_name_cap or parent_slice.len >= k_mk_path_cap) return false;
    if (std.mem.eql(u8, leaf_slice, ".") or std.mem.eql(u8, leaf_slice, "..")) return false;
    @memcpy(parent[0..parent_slice.len], parent_slice);
    parent[parent_slice.len] = 0;
    @memcpy(leaf[0..leaf_slice.len], leaf_slice);
    leaf[leaf_slice.len] = 0;
    return true;
}

fn outputBegin(path: []const u8, output: *MkOutput) bool {
    output.* = .{};
    var parent: [k_mk_path_cap]u8 = @splat(0);
    if (!splitOutput(path, &parent, &output.final_name)) return false;

    const dir_flags = std.c.O{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true, .NOFOLLOW = true };
    output.directory_fd = std.c.open(@ptrCast(&parent), dir_flags);
    if (output.directory_fd < 0) return false;

    const pid: u64 = @intCast(std.c.getpid());
    const file_flags = std.c.O{ .ACCMODE = .RDWR, .CREAT = true, .EXCL = true, .CLOEXEC = true, .NOFOLLOW = true };
    var attempt: u32 = 0;
    while (attempt < k_mk_temp_attempts) : (attempt += 1) {
        const written = std.fmt.bufPrint(&output.temp_name, ".exfat_mkimage.tmp.{d}.{d}", .{ pid, attempt }) catch break;
        if (written.len >= k_mk_name_cap) break;
        output.temp_name[written.len] = 0;
        output.image_fd = std.c.openat(output.directory_fd, @ptrCast(&output.temp_name), file_flags, k_mk_create_mode);
        if (output.image_fd >= 0 or std.c._errno().* != @backingInt(std.c.E.EXIST)) break;
    }
    if (output.image_fd < 0) {
        _ = std.c.close(output.directory_fd);
        output.directory_fd = -1;
        return false;
    }
    output.temp_exists = true;
    const bytes: u64 = @as(u64, k_mk_block_count) * @as(u64, k_mk_block_size);
    if (std.c.ftruncate(output.image_fd, @intCast(bytes)) != 0) {
        _ = std.c.close(output.image_fd);
        output.image_fd = -1;
        _ = std.c.unlinkat(output.directory_fd, @ptrCast(&output.temp_name), 0);
        output.temp_exists = false;
        _ = std.c.close(output.directory_fd);
        output.directory_fd = -1;
        return false;
    }
    return true;
}

fn outputAbort(output: *MkOutput) void {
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

fn outputCommit(output: *MkOutput) bool {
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

fn populate(mount: *fw_fs.Mount) err.ra8_err_t {
    var payload: [k_mk_payload]u8 = undefined;
    for (&payload, 0..) |*slot, i| {
        slot.* = @intCast('A' + (i % k_mk_alphabet));
    }
    for (s_entries) |entry| {
        const rc = if (entry.is_dir)
            ra8_fs_mkdir(mount, entry.path)
        else
            fw_fs.abi.ra8_fs_write_file(mount, entry.path, &payload, k_mk_payload);
        if (rc != err.k_ra8_ok) {
            internalLog(std.posix.STDERR_FILENO, "exfat_mkimage: cannot create ");
            internalLog(std.posix.STDERR_FILENO, std.mem.span(entry.meaning));
            internalLog(std.posix.STDERR_FILENO, " (error ");
            internalLogU64(std.posix.STDERR_FILENO, @intCast(rc));
            internalLog(std.posix.STDERR_FILENO, ")\n");
            return rc;
        }
        internalLog(std.posix.STDOUT_FILENO, "  created ");
        internalLog(std.posix.STDOUT_FILENO, std.mem.span(entry.path));
        internalLog(std.posix.STDOUT_FILENO, "  ");
        internalLog(std.posix.STDOUT_FILENO, std.mem.span(entry.meaning));
        internalLog(std.posix.STDOUT_FILENO, "\n");
    }
    return err.k_ra8_ok;
}

pub fn main(init: std.process.Init) !u8 {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len > 2) {
        internalLog(std.posix.STDERR_FILENO, "usage: exfat_mkimage [output.img]\n");
        return 2;
    }
    const out_path: []const u8 = if (args.len == 2) args[1] else "exfat_showcase.img";
    var output: MkOutput = .{};
    if (!outputBegin(out_path, &output)) {
        internalLog(std.posix.STDERR_FILENO, "exfat_mkimage: cannot create safe sibling temporary\n");
        return 1;
    }
    var disk = MkDisk{
        .block_count = k_mk_block_count,
        .block_size = k_mk_block_size,
        .fd = output.image_fd,
    };
    const backend = fw_fs.Backend{
        .read_block = diskRead,
        .write_block = diskWrite,
        .get_capacity = diskCapacity,
        .ctx = &disk,
    };
    const options = FormatOpts{
        .type = fw_fs.fs_type_exfat,
        .label = "RA8IMAGE",
    };
    var mount: ?*fw_fs.Mount = null;
    var rc = ra8_fs_format(&backend, &options);
    if (rc == err.k_ra8_ok) rc = fw_fs.abi.ra8_fs_mount(&backend, &mount);
    if (rc == err.k_ra8_ok) rc = populate(mount.?);
    if (mount != null and fw_fs.abi.ra8_fs_unmount(mount.?) != err.k_ra8_ok) rc = err.k_ra8_fail;

    var ok = (rc == err.k_ra8_ok) and !disk.io_failed;
    if (ok) {
        ok = outputCommit(&output);
    } else {
        outputAbort(&output);
    }
    if (!ok) {
        internalLog(std.posix.STDERR_FILENO, "exfat_mkimage: generation failed; destination preserved\n");
        return 1;
    }
    internalLog(std.posix.STDOUT_FILENO, "wrote ");
    internalLog(std.posix.STDOUT_FILENO, out_path);
    internalLog(std.posix.STDOUT_FILENO, " (");
    internalLogU64(std.posix.STDOUT_FILENO, @as(u64, k_mk_block_count) * @as(u64, k_mk_block_size));
    internalLog(std.posix.STDOUT_FILENO, " bytes) -- the card exactly as fw_fs left it\n");
    return 0;
}

test "exfat_mkimage geometry constants and showcase manifest stay well-formed" {
    const testing = std.testing;
    try testing.expectEqual(@as(u32, 512), k_mk_block_size);
    try testing.expect(k_mk_block_count >= 1024);
    try testing.expect(s_entries.len >= 5);
    var dir_count: usize = 0;
    var file_count: usize = 0;
    for (s_entries) |e| {
        const p = std.mem.span(e.path);
        try testing.expect(p.len > 1 and p[0] == '/');
        if (e.is_dir) dir_count += 1 else file_count += 1;
    }
    try testing.expect(dir_count >= 2 and file_count >= 3);
    const out: MkOutput = .{};
    try testing.expectEqual(@as(c_int, -1), out.directory_fd);
    try testing.expect(!out.temp_exists);
}

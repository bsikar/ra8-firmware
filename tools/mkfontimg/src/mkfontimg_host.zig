//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded host-storage composition and verification for `mkfontimg`.

const builtin = @import("builtin");
const std = @import("std");
const c = @import("c");

const k_host_stream_chunk: usize = 16 * 1024;
const k_host_temp_attempts: u32 = 128;
const k_host_create_mode: c.mode_t = 0o666;

const HostInputIdentity = struct {
    device: c.dev_t,
    inode: c.ino_t,
    size: u64,
    modified_sec: c.time_t,
    modified_nsec: c_long,
    changed_sec: c.time_t,
    changed_nsec: c_long,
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

fn preadExact(fd: c_int, offset: u64, bytes: [*]u8, length: usize) bool {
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

fn blockRange(disk: *const c.mkfontimg_disk_t, lba: u64, count: u32, out_offset: *u64, out_bytes: *usize) bool {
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
    const disk: *c.mkfontimg_disk_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_out_of_range));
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
    const disk: *c.mkfontimg_disk_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_out_of_range));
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
    const disk: *const c.mkfontimg_disk_t = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    if (block_count == null or block_size == null) return c.k_ra8_err_null_ptr;
    block_count.* = disk.block_count;
    block_size.* = disk.block_size;
    return c.k_ra8_ok;
}

fn splitOutput(path: []const u8, parent: *[c.k_mkfontimg_host_path_cap]u8, leaf: *[c.k_mkfontimg_host_name_cap]u8) bool {
    if (path.len == 0 or path.len >= c.k_mkfontimg_host_path_cap) return false;
    const slash_idx = std.mem.lastIndexOfScalar(u8, path, '/');
    const parent_slice: []const u8 = if (slash_idx) |idx| (if (idx == 0) "/" else path[0..idx]) else ".";
    const leaf_slice: []const u8 = if (slash_idx) |idx| path[idx + 1 ..] else path;
    if (leaf_slice.len == 0 or leaf_slice.len >= c.k_mkfontimg_host_name_cap or parent_slice.len >= c.k_mkfontimg_host_path_cap) return false;
    if (std.mem.eql(u8, leaf_slice, ".") or std.mem.eql(u8, leaf_slice, "..")) return false;
    @memcpy(parent[0..parent_slice.len], parent_slice);
    parent[parent_slice.len] = 0;
    @memcpy(leaf[0..leaf_slice.len], leaf_slice);
    leaf[leaf_slice.len] = 0;
    return true;
}

pub fn begin(final_path: []const u8, block_count: u64, block_size: u32, host: *c.mkfontimg_host_t) bool {
    host.* = std.mem.zeroes(c.mkfontimg_host_t);
    host.directory_fd = -1;
    host.image_fd = -1;
    var parent: [c.k_mkfontimg_host_path_cap]u8 = @splat(0);
    if (block_count == 0 or block_size == 0 or block_count > (std.math.maxInt(u64) / @as(u64, block_size)) or
        !splitOutput(final_path, &parent, &host.final_name))
    {
        return false;
    }
    const image_bytes = block_count * block_size;
    if (image_bytes > @as(u64, @intCast(std.math.maxInt(i64)))) return false;

    host.directory_fd = c.open(&parent, c.O_RDONLY | c.O_DIRECTORY | c.O_CLOEXEC | c.O_NOFOLLOW);
    if (host.directory_fd < 0) return false;

    const pid: u64 = @intCast(c.getpid());
    const file_flags: c_int = c.O_RDWR | c.O_CREAT | c.O_EXCL | c.O_CLOEXEC | c.O_NOFOLLOW;
    var attempt: u32 = 0;
    while (attempt < k_host_temp_attempts) : (attempt += 1) {
        const written = std.fmt.bufPrint(&host.temp_name, ".mkfontimg.tmp.{d}.{d}", .{ pid, attempt }) catch break;
        if (written.len >= c.k_mkfontimg_host_name_cap) break;
        host.temp_name[written.len] = 0;
        host.image_fd = c.openat(host.directory_fd, &host.temp_name, file_flags, k_host_create_mode);
        if (host.image_fd >= 0 or c.__errno_location().* != c.EEXIST) break;
    }
    if (host.image_fd < 0) {
        abort(host);
        return false;
    }
    host.temp_exists = true;
    if (c.ftruncate(host.image_fd, @intCast(image_bytes)) != 0) {
        abort(host);
        return false;
    }
    host.disk = .{
        .block_count = block_count,
        .block_size = block_size,
        .fd = host.image_fd,
        .io_failed = false,
    };
    host.backend = .{
        .read_block = diskRead,
        .write_block = diskWrite,
        .get_capacity = diskCapacity,
        .ctx = &host.disk,
    };
    return true;
}

pub fn seed(host: *c.mkfontimg_host_t, bytes: []const u8) bool {
    if (host.image_fd < 0 or @as(u64, bytes.len) > (host.disk.block_count * host.disk.block_size)) return false;
    if (!pwriteExact(host.image_fd, 0, bytes.ptr, bytes.len)) {
        host.disk.io_failed = true;
        return false;
    }
    return true;
}

fn identityFromStat(meta: *const c.struct_stat) HostInputIdentity {
    const mod_ts = if (comptime builtin.os.tag.isDarwin()) meta.st_mtimespec else meta.st_mtim;
    const chg_ts = if (comptime builtin.os.tag.isDarwin()) meta.st_ctimespec else meta.st_ctim;
    return .{
        .device = meta.st_dev,
        .inode = meta.st_ino,
        .size = @intCast(meta.st_size),
        .modified_sec = mod_ts.tv_sec,
        .modified_nsec = mod_ts.tv_nsec,
        .changed_sec = chg_ts.tv_sec,
        .changed_nsec = chg_ts.tv_nsec,
    };
}

fn identityEqual(a: *const HostInputIdentity, b: *const HostInputIdentity) bool {
    return a.device == b.device and a.inode == b.inode and a.size == b.size and
        a.modified_sec == b.modified_sec and a.modified_nsec == b.modified_nsec and
        a.changed_sec == b.changed_sec and a.changed_nsec == b.changed_nsec;
}

fn inputOpen(path: [*:0]const u8, min_bytes: u64, max_bytes: u64, out_fd: *c_int, identity: *HostInputIdentity) bool {
    const fd = c.open(path, c.O_RDONLY | c.O_CLOEXEC | c.O_NOFOLLOW);
    if (fd < 0) return false;
    var meta: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(fd, &meta) != 0 or (meta.st_mode & c.S_IFMT) != c.S_IFREG or
        meta.st_size < 0 or @as(u64, @intCast(meta.st_size)) < min_bytes or
        @as(u64, @intCast(meta.st_size)) > max_bytes)
    {
        _ = c.close(fd);
        return false;
    }
    identity.* = identityFromStat(&meta);
    out_fd.* = fd;
    return true;
}

fn writeToCard(
    mount: *c.ra8_fs_mount_t,
    input_path: [*:0]const u8,
    card_name: [*:0]const u8,
    min_bytes: u64,
    max_bytes: u64,
    identity: *HostInputIdentity,
) bool {
    var input_fd: c_int = -1;
    if (!inputOpen(input_path, min_bytes, max_bytes, &input_fd, identity)) return false;

    var card: ?*c.ra8_fs_file_t = null;
    if (c.ra8_fs_open(mount, card_name, c.k_ra8_fs_mode_write, &card) != c.k_ra8_ok) {
        _ = c.close(input_fd);
        return false;
    }

    var chunk: [k_host_stream_chunk]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: usize = @intCast(@min(identity.size - offset, chunk.len));
        ok = preadExact(input_fd, offset, &chunk, take) and
            c.ra8_fs_write(card.?, &chunk, @intCast(take)) == c.k_ra8_ok;
        offset += take;
    }

    var after: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(input_fd, &after) != 0 or after.st_size < 0) {
        ok = false;
    } else {
        const observed = identityFromStat(&after);
        if (!identityEqual(identity, &observed)) ok = false;
    }
    if (c.close(input_fd) != 0) ok = false;
    if (c.ra8_fs_close(card.?) != c.k_ra8_ok) ok = false;
    return ok;
}

fn verifyCard(
    mount: *c.ra8_fs_mount_t,
    input_path: [*:0]const u8,
    card_name: [*:0]const u8,
    min_bytes: u64,
    max_bytes: u64,
    identity: *const HostInputIdentity,
) bool {
    var input_fd: c_int = -1;
    var again: HostInputIdentity = undefined;
    if (!inputOpen(input_path, min_bytes, max_bytes, &input_fd, &again) or !identityEqual(identity, &again)) {
        if (input_fd >= 0) _ = c.close(input_fd);
        return false;
    }

    var card_size: u64 = 0;
    var card: ?*c.ra8_fs_file_t = null;
    var ok = c.ra8_fs_open(mount, card_name, c.k_ra8_fs_mode_read, &card) == c.k_ra8_ok and
        c.ra8_fs_size(card.?, &card_size) == c.k_ra8_ok and
        card_size == identity.size;

    if (ok) {
        var source: [k_host_stream_chunk]u8 = undefined;
        var copied: [k_host_stream_chunk]u8 = undefined;
        var offset: u64 = 0;
        while (ok and offset < identity.size) {
            const take: u32 = @intCast(@min(identity.size - offset, source.len));
            var got: u32 = 0;
            ok = preadExact(input_fd, offset, &source, take) and
                c.ra8_fs_read(card.?, &copied, take, &got) == c.k_ra8_ok and
                got == take and
                std.mem.eql(u8, source[0..take], copied[0..take]);
            offset += take;
        }
        var after: c.struct_stat = std.mem.zeroes(c.struct_stat);
        if (c.fstat(input_fd, &after) != 0 or after.st_size < 0) {
            ok = false;
        } else {
            const observed = identityFromStat(&after);
            if (!identityEqual(identity, &observed)) ok = false;
        }
    }

    if (card != null and c.ra8_fs_close(card.?) != c.k_ra8_ok) ok = false;
    if (c.close(input_fd) != 0) ok = false;
    return ok;
}

pub fn copy(
    host: *const c.mkfontimg_host_t,
    mount: *c.ra8_fs_mount_t,
    input_path: [*:0]const u8,
    card_name: [*:0]const u8,
    min_bytes: u64,
    max_bytes: u64,
    out_bytes: *u64,
) bool {
    var identity: HostInputIdentity = undefined;
    if (!writeToCard(mount, input_path, card_name, min_bytes, max_bytes, &identity)) return false;
    var ok = verifyCard(mount, input_path, card_name, min_bytes, max_bytes, &identity);
    if (host.disk.io_failed) ok = false;
    if (ok) out_bytes.* = identity.size;
    return ok;
}

pub fn commit(host: *c.mkfontimg_host_t) bool {
    var ok = !host.disk.io_failed and c.fsync(host.image_fd) == 0;
    if (c.close(host.image_fd) != 0) ok = false;
    host.image_fd = -1;
    if (ok and c.renameat(host.directory_fd, &host.temp_name, host.directory_fd, &host.final_name) == 0) {
        host.temp_exists = false;
        if (c.fsync(host.directory_fd) != 0) ok = false;
    } else {
        ok = false;
    }
    if (host.temp_exists) {
        _ = c.unlinkat(host.directory_fd, &host.temp_name, 0);
        host.temp_exists = false;
    }
    if (c.close(host.directory_fd) != 0) ok = false;
    host.directory_fd = -1;
    return ok;
}

pub fn abort(host: *c.mkfontimg_host_t) void {
    if (host.image_fd >= 0) {
        _ = c.close(host.image_fd);
        host.image_fd = -1;
    }
    if (host.temp_exists and host.directory_fd >= 0) {
        _ = c.unlinkat(host.directory_fd, &host.temp_name, 0);
        host.temp_exists = false;
    }
    if (host.directory_fd >= 0) {
        _ = c.close(host.directory_fd);
        host.directory_fd = -1;
    }
}

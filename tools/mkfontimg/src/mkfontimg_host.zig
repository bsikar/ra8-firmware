//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded host-storage composition and verification for `mkfontimg`.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");

const err = fw_core.err;

const k_host_path_cap: usize = 4096;
const k_host_name_cap: usize = 256;
const k_host_stream_chunk: usize = 16 * 1024;
const k_host_temp_attempts: u32 = 128;
const k_host_create_mode: std.c.mode_t = 0o666;
const k_eintr: c_int = @backingInt(std.c.E.INTR);
const k_eexist: c_int = @backingInt(std.c.E.EXIST);

pub const Disk = struct {
    block_count: u64 = 0,
    block_size: u32 = 0,
    fd: c_int = -1,
    io_failed: bool = false,
};

pub const Host = struct {
    final_name: [k_host_name_cap]u8 = @splat(0),
    temp_name: [k_host_name_cap]u8 = @splat(0),
    directory_fd: c_int = -1,
    image_fd: c_int = -1,
    temp_exists: bool = false,
    disk: Disk = .{},
    backend: fw_fs.Backend = .{},
};

const HostInputIdentity = struct {
    device: u64,
    inode: u64,
    size: u64,
    modified_sec: i64,
    modified_nsec: c_long,
    changed_sec: i64,
    changed_nsec: c_long,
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

fn preadExact(fd: c_int, offset: u64, bytes: [*]u8, length: usize) bool {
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

pub fn begin(final_path: []const u8, block_count: u64, block_size: u32, host: *Host) bool {
    host.* = .{};
    var parent: [k_host_path_cap]u8 = @splat(0);
    if (block_count == 0 or block_size == 0 or block_count > (std.math.maxInt(u64) / @as(u64, block_size)) or
        !splitOutput(final_path, &parent, &host.final_name))
    {
        return false;
    }
    const image_bytes = block_count * block_size;
    if (image_bytes > @as(u64, @intCast(std.math.maxInt(i64)))) return false;

    const dir_flags: std.c.O = .{ .ACCMODE = .RDONLY, .DIRECTORY = true, .CLOEXEC = true, .NOFOLLOW = true };
    host.directory_fd = std.c.open(@ptrCast(&parent), dir_flags);
    if (host.directory_fd < 0) return false;

    const pid: u64 = @as(u32, @bitCast(std.c.getpid()));
    const file_flags: std.c.O = .{ .ACCMODE = .RDWR, .CREAT = true, .EXCL = true, .CLOEXEC = true, .NOFOLLOW = true };
    var attempt: u32 = 0;
    while (attempt < k_host_temp_attempts) : (attempt += 1) {
        const written = std.fmt.bufPrint(&host.temp_name, ".mkfontimg.tmp.{d}.{d}", .{ pid, attempt }) catch break;
        if (written.len >= k_host_name_cap) break;
        host.temp_name[written.len] = 0;
        host.image_fd = std.c.openat(host.directory_fd, @ptrCast(&host.temp_name), file_flags, k_host_create_mode);
        if (host.image_fd >= 0 or std.c._errno().* != k_eexist) break;
    }
    if (host.image_fd < 0 or std.c.ftruncate(host.image_fd, @intCast(image_bytes)) != 0) {
        host.temp_exists = host.image_fd >= 0;
        abort(host);
        return false;
    }
    host.temp_exists = true;
    host.disk = .{ .block_count = block_count, .block_size = block_size, .fd = host.image_fd, .io_failed = false };
    host.backend = .{ .read_block = diskRead, .write_block = diskWrite, .get_capacity = diskCapacity, .ctx = &host.disk };
    return true;
}

pub fn seed(host: *Host, bytes: []const u8) bool {
    if (host.image_fd < 0 or @as(u64, bytes.len) > (host.disk.block_count * host.disk.block_size)) return false;
    if (!pwriteExact(host.image_fd, 0, bytes.ptr, bytes.len)) {
        host.disk.io_failed = true;
        return false;
    }
    return true;
}

fn statFd(fd: c_int, identity: *HostInputIdentity, out_mode: *u32) bool {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .INO = true, .SIZE = true, .MTIME = true, .CTIME = true };
        if (std.c.statx(fd, "", std.os.linux.AT.EMPTY_PATH, mask, &stx) != 0) return false;
        out_mode.* = stx.mode;
        identity.* = .{
            .device = (@as(u64, stx.dev_major) << 32) | @as(u64, stx.dev_minor),
            .inode = stx.ino,
            .size = stx.size,
            .modified_sec = stx.mtime.sec,
            .modified_nsec = @intCast(stx.mtime.nsec),
            .changed_sec = stx.ctime.sec,
            .changed_nsec = @intCast(stx.ctime.nsec),
        };
        return true;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var meta: std.c.Stat = std.mem.zeroes(std.c.Stat);
        if (std.c.fstat(fd, &meta) != 0 or meta.size < 0) return false;
        const mod_ts = meta.mtime();
        const chg_ts = meta.ctime();
        out_mode.* = meta.mode;
        identity.* = .{
            .device = @bitCast(@as(i64, meta.dev)),
            .inode = meta.ino,
            .size = @intCast(meta.size),
            .modified_sec = mod_ts.sec,
            .modified_nsec = mod_ts.nsec,
            .changed_sec = chg_ts.sec,
            .changed_nsec = chg_ts.nsec,
        };
        return true;
    } else {
        return false;
    }
}

fn identityEqual(a: *const HostInputIdentity, b: *const HostInputIdentity) bool {
    return a.device == b.device and a.inode == b.inode and a.size == b.size and
        a.modified_sec == b.modified_sec and a.modified_nsec == b.modified_nsec and
        a.changed_sec == b.changed_sec and a.changed_nsec == b.changed_nsec;
}

fn inputSame(expected: *const HostInputIdentity, fd: c_int) bool {
    var observed: HostInputIdentity = undefined;
    var mode: u32 = 0;
    return statFd(fd, &observed, &mode) and identityEqual(expected, &observed);
}

fn inputOpen(path: [*:0]const u8, min_bytes: u64, max_bytes: u64, out_fd: *c_int, identity: *HostInputIdentity) bool {
    const open_flags: std.c.O = .{ .ACCMODE = .RDONLY, .CLOEXEC = true, .NOFOLLOW = true };
    const fd = std.c.open(path, open_flags);
    if (fd < 0) return false;
    var mode: u32 = 0;
    if (!statFd(fd, identity, &mode) or (mode & std.c.S.IFMT) != std.c.S.IFREG or
        identity.size < min_bytes or identity.size > max_bytes)
    {
        _ = std.c.close(fd);
        return false;
    }
    out_fd.* = fd;
    return true;
}

fn writeToCard(
    mount: *fw_fs.Mount,
    input_path: [*:0]const u8,
    card_name: [*:0]const u8,
    min_bytes: u64,
    max_bytes: u64,
    identity: *HostInputIdentity,
) bool {
    var input_fd: c_int = -1;
    if (!inputOpen(input_path, min_bytes, max_bytes, &input_fd, identity)) return false;

    var card: ?*fw_fs.File = null;
    if (fw_fs.abi.ra8_fs_open(mount, card_name, fw_fs.mode_write, &card) != err.k_ra8_ok) {
        _ = std.c.close(input_fd);
        return false;
    }
    const card_file = card orelse {
        _ = std.c.close(input_fd);
        return false;
    };

    var chunk: [k_host_stream_chunk]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: usize = @intCast(@min(identity.size - offset, chunk.len));
        ok = preadExact(input_fd, offset, &chunk, take) and
            fw_fs.abi.ra8_fs_write(card_file, &chunk, @intCast(take)) == err.k_ra8_ok;
        offset += take;
    }

    if (!inputSame(identity, input_fd)) ok = false;
    if (std.c.close(input_fd) != 0) ok = false;
    if (fw_fs.abi.ra8_fs_close(card_file) != err.k_ra8_ok) ok = false;
    return ok;
}

fn verifyCard(
    mount: *fw_fs.Mount,
    input_path: [*:0]const u8,
    card_name: [*:0]const u8,
    min_bytes: u64,
    max_bytes: u64,
    identity: *const HostInputIdentity,
) bool {
    var input_fd: c_int = -1;
    var again: HostInputIdentity = undefined;
    if (!inputOpen(input_path, min_bytes, max_bytes, &input_fd, &again) or !identityEqual(identity, &again)) {
        if (input_fd >= 0) _ = std.c.close(input_fd);
        return false;
    }
    var card_size: u64 = 0;
    var card: ?*fw_fs.File = null;
    var ok = fw_fs.abi.ra8_fs_open(mount, card_name, fw_fs.mode_read, &card) == err.k_ra8_ok;
    if (card) |card_file| {
        if (ok) {
            ok = fw_fs.abi.ra8_fs_size(card_file, &card_size) == err.k_ra8_ok and
                card_size == identity.size;
        }
        if (ok) ok = verifyCardBytes(input_fd, card_file, identity);
        if (fw_fs.abi.ra8_fs_close(card_file) != err.k_ra8_ok) ok = false;
    } else {
        ok = false;
    }
    if (std.c.close(input_fd) != 0) ok = false;
    return ok;
}

fn verifyCardBytes(input_fd: c_int, card: *fw_fs.File, identity: *const HostInputIdentity) bool {
    var source: [k_host_stream_chunk]u8 = undefined;
    var copied: [k_host_stream_chunk]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: u32 = @intCast(@min(identity.size - offset, source.len));
        var got: u32 = 0;
        ok = preadExact(input_fd, offset, &source, take) and
            fw_fs.abi.ra8_fs_read(card, &copied, take, &got) == err.k_ra8_ok and
            got == take and
            std.mem.eql(u8, source[0..take], copied[0..take]);
        offset += take;
    }
    if (!inputSame(identity, input_fd)) ok = false;
    return ok;
}

pub fn copy(
    host: *const Host,
    mount: *fw_fs.Mount,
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

pub fn commit(host: *Host) bool {
    var ok = !host.disk.io_failed and std.c.fsync(host.image_fd) == 0;
    if (std.c.close(host.image_fd) != 0) ok = false;
    host.image_fd = -1;
    if (ok and std.c.renameat(host.directory_fd, @ptrCast(&host.temp_name), host.directory_fd, @ptrCast(&host.final_name)) == 0) {
        host.temp_exists = false;
        if (std.c.fsync(host.directory_fd) != 0) ok = false;
    } else {
        ok = false;
    }
    if (host.temp_exists) {
        _ = std.c.unlinkat(host.directory_fd, @ptrCast(&host.temp_name), 0);
        host.temp_exists = false;
    }
    if (std.c.close(host.directory_fd) != 0) ok = false;
    host.directory_fd = -1;
    return ok;
}

pub fn abort(host: *Host) void {
    if (host.image_fd >= 0) {
        _ = std.c.close(host.image_fd);
        host.image_fd = -1;
    }
    if (host.temp_exists and host.directory_fd >= 0) {
        _ = std.c.unlinkat(host.directory_fd, @ptrCast(&host.temp_name), 0);
        host.temp_exists = false;
    }
    if (host.directory_fd >= 0) {
        _ = std.c.close(host.directory_fd);
        host.directory_fd = -1;
    }
}

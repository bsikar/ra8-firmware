//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded host-storage composition and verification for `mkfontimg`.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");

const err = fw_core.err;

const host_path_cap: usize = 4096;
const host_name_cap: usize = 256;
const host_stream_chunk: usize = 16 * 1024;
const host_temp_attempts: u32 = 128;

pub const Disk = struct {
    io: ?std.Io = null,
    file: ?std.Io.File = null,
    block_count: u64 = 0,
    block_size: u32 = 0,
    io_failed: bool = false,
};

pub const Host = struct {
    io: ?std.Io = null,
    final_name: [host_name_cap]u8 = @splat(0),
    final_len: usize = 0,
    temp_name: [host_name_cap]u8 = @splat(0),
    temp_len: usize = 0,
    directory: ?std.Io.Dir = null,
    image: ?std.Io.File = null,
    temp_exists: bool = false,
    disk: Disk = .{},
    backend: fw_fs.Backend = .{},

    fn finalName(self: *const Host) []const u8 {
        return self.final_name[0..self.final_len];
    }

    fn tempName(self: *const Host) []const u8 {
        return self.temp_name[0..self.temp_len];
    }
};

const HostInputIdentity = struct {
    inode: std.Io.File.INode = 0,
    nlink: std.Io.File.NLink = 0,
    size: u64 = 0,
    permissions: std.Io.File.Permissions = .default_file,
    mtime: std.Io.Timestamp = .zero,
    ctime: std.Io.Timestamp = .zero,
};

pub fn diag(io: std.Io, text: []const u8) void {
    std.Io.File.stderr().writeStreamingAll(io, text) catch {};
}

pub fn diagU64(io: std.Io, value: u64) void {
    var buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "{d}", .{value}) catch return;
    diag(io, s);
}

fn preadExact(io: std.Io, file: std.Io.File, offset: u64, bytes: [*]u8, length: usize) bool {
    const max_i64: u64 = @intCast(std.math.maxInt(i64));
    if (offset > max_i64 or length > (max_i64 - offset)) return false;
    const got = file.readPositionalAll(io, bytes[0..length], offset) catch return false;
    return got == length;
}

fn pwriteExact(io: std.Io, file: std.Io.File, offset: u64, bytes: [*]const u8, length: usize) bool {
    const max_i64: u64 = @intCast(std.math.maxInt(i64));
    if (offset > max_i64 or length > (max_i64 - offset)) return false;
    file.writePositionalAll(io, bytes[0..length], offset) catch return false;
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

fn diskRead(ctx: ?*anyopaque, lba: u64, count: u32, buffer: [*]u8) callconv(.c) err.Err {
    const disk: *Disk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_out_of_range));
    if (disk.io_failed) return err.k_ra8_err_out_of_range;
    const io = disk.io orelse return err.k_ra8_err_out_of_range;
    const file = disk.file orelse return err.k_ra8_err_out_of_range;
    var offset: u64 = 0;
    var bytes: usize = 0;
    if (!blockRange(disk, lba, count, &offset, &bytes)) return err.k_ra8_err_out_of_range;
    if (!preadExact(io, file, offset, buffer, bytes)) {
        disk.io_failed = true;
        return err.k_ra8_fail;
    }
    return err.k_ra8_ok;
}

fn diskWrite(ctx: ?*anyopaque, lba: u64, count: u32, buffer: [*]const u8) callconv(.c) err.Err {
    const disk: *Disk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_out_of_range));
    if (disk.io_failed) return err.k_ra8_err_out_of_range;
    const io = disk.io orelse return err.k_ra8_err_out_of_range;
    const file = disk.file orelse return err.k_ra8_err_out_of_range;
    var offset: u64 = 0;
    var bytes: usize = 0;
    if (!blockRange(disk, lba, count, &offset, &bytes)) return err.k_ra8_err_out_of_range;
    if (!pwriteExact(io, file, offset, buffer, bytes)) {
        disk.io_failed = true;
        return err.k_ra8_fail;
    }
    return err.k_ra8_ok;
}

fn diskCapacity(ctx: ?*anyopaque, block_count: *u64, block_size: *u32) callconv(.c) err.Err {
    const disk: *const Disk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    block_count.* = disk.block_count;
    block_size.* = disk.block_size;
    return err.k_ra8_ok;
}

const SplitPath = struct {
    parent: []const u8,
    leaf: []const u8,
};

fn splitOutput(path: []const u8) ?SplitPath {
    if (path.len == 0 or path.len >= host_path_cap) return null;
    const slash_idx = std.mem.lastIndexOfScalar(u8, path, '/');
    const parent_slice: []const u8 = if (slash_idx) |idx| (if (idx == 0) "/" else path[0..idx]) else ".";
    const leaf_slice: []const u8 = if (slash_idx) |idx| path[idx + 1 ..] else path;
    if (leaf_slice.len == 0 or leaf_slice.len >= host_name_cap or parent_slice.len >= host_path_cap) return null;
    if (std.mem.eql(u8, leaf_slice, ".") or std.mem.eql(u8, leaf_slice, "..")) return null;
    return .{ .parent = parent_slice, .leaf = leaf_slice };
}

pub fn begin(io: std.Io, final_path: []const u8, block_count: u64, block_size: u32, host: *Host) bool {
    host.* = .{};
    if (block_count == 0 or block_size == 0 or block_count > (std.math.maxInt(u64) / @as(u64, block_size))) {
        return false;
    }
    const parts = splitOutput(final_path) orelse return false;
    const image_bytes = block_count * block_size;
    if (image_bytes > @as(u64, @intCast(std.math.maxInt(i64)))) return false;

    host.io = io;
    @memcpy(host.final_name[0..parts.leaf.len], parts.leaf);
    host.final_len = parts.leaf.len;

    const dir = std.Io.Dir.cwd().openDir(io, parts.parent, .{
        .iterate = true,
        .follow_symlinks = false,
    }) catch return false;
    host.directory = dir;

    var nonce: u64 = 0;
    io.random(std.mem.asBytes(&nonce));
    var attempt: u32 = 0;
    while (attempt < host_temp_attempts) : (attempt += 1) {
        const written = std.fmt.bufPrint(&host.temp_name, ".mkfontimg.tmp.{x}.{d}", .{ nonce, attempt }) catch break;
        host.temp_len = written.len;
        const created = dir.createFile(io, written, .{
            .read = true,
            .exclusive = true,
        }) catch |open_err| {
            if (open_err == error.PathAlreadyExists) continue;
            break;
        };
        host.image = created;
        host.temp_exists = true;
        break;
    }
    const img = host.image orelse {
        abort(host);
        return false;
    };
    img.setLength(io, image_bytes) catch {
        abort(host);
        return false;
    };
    host.disk = .{
        .io = io,
        .file = img,
        .block_count = block_count,
        .block_size = block_size,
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

pub fn seed(host: *Host, bytes: []const u8) bool {
    const io = host.io orelse return false;
    const img = host.image orelse return false;
    if (@as(u64, bytes.len) > (host.disk.block_count * host.disk.block_size)) return false;
    if (!pwriteExact(io, img, 0, bytes.ptr, bytes.len)) {
        host.disk.io_failed = true;
        return false;
    }
    return true;
}

fn statFile(io: std.Io, file: std.Io.File, identity: *HostInputIdentity, out_kind: *std.Io.File.Kind) bool {
    const st = file.stat(io) catch return false;
    out_kind.* = st.kind;
    identity.* = .{
        .inode = st.inode,
        .nlink = st.nlink,
        .size = st.size,
        .permissions = st.permissions,
        .mtime = st.mtime,
        .ctime = st.ctime,
    };
    return true;
}

fn identityEqual(a: *const HostInputIdentity, b: *const HostInputIdentity) bool {
    return a.inode == b.inode and a.nlink == b.nlink and a.size == b.size and
        a.permissions == b.permissions and
        a.mtime.nanoseconds == b.mtime.nanoseconds and
        a.ctime.nanoseconds == b.ctime.nanoseconds;
}

fn inputSame(io: std.Io, expected: *const HostInputIdentity, file: std.Io.File) bool {
    var observed: HostInputIdentity = .{};
    var kind: std.Io.File.Kind = .unknown;
    return statFile(io, file, &observed, &kind) and kind == .file and identityEqual(expected, &observed);
}

fn inputOpen(io: std.Io, path: []const u8, min_bytes: u64, max_bytes: u64, identity: *HostInputIdentity) ?std.Io.File {
    const file = std.Io.Dir.cwd().openFile(io, path, .{
        .mode = .read_only,
        .follow_symlinks = false,
    }) catch return null;
    var kind: std.Io.File.Kind = .unknown;
    if (!statFile(io, file, identity, &kind) or kind != .file or
        identity.size < min_bytes or identity.size > max_bytes)
    {
        file.close(io);
        return null;
    }
    return file;
}

fn writeToCard(
    io: std.Io,
    mount: *fw_fs.Mount,
    input_path: []const u8,
    card_name: [:0]const u8,
    min_bytes: u64,
    max_bytes: u64,
    identity: *HostInputIdentity,
) bool {
    const input_file = inputOpen(io, input_path, min_bytes, max_bytes, identity) orelse return false;

    var card: ?*fw_fs.File = null;
    if (fw_fs.abi.ra8_fs_open(mount, card_name.ptr, fw_fs.mode_write, &card) != err.k_ra8_ok) {
        input_file.close(io);
        return false;
    }
    const card_file = card orelse {
        input_file.close(io);
        return false;
    };

    var chunk: [host_stream_chunk]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: usize = @intCast(@min(identity.size - offset, chunk.len));
        ok = preadExact(io, input_file, offset, &chunk, take) and
            fw_fs.abi.ra8_fs_write(card_file, &chunk, @intCast(take)) == err.k_ra8_ok;
        offset += take;
    }

    if (!inputSame(io, identity, input_file)) ok = false;
    input_file.close(io);
    if (fw_fs.abi.ra8_fs_close(card_file) != err.k_ra8_ok) ok = false;
    return ok;
}

fn verifyCard(
    io: std.Io,
    mount: *fw_fs.Mount,
    input_path: []const u8,
    card_name: [:0]const u8,
    min_bytes: u64,
    max_bytes: u64,
    identity: *const HostInputIdentity,
) bool {
    var again: HostInputIdentity = .{};
    const input_file = inputOpen(io, input_path, min_bytes, max_bytes, &again) orelse return false;
    if (!identityEqual(identity, &again)) {
        input_file.close(io);
        return false;
    }
    var card_size: u64 = 0;
    var card: ?*fw_fs.File = null;
    var ok = fw_fs.abi.ra8_fs_open(mount, card_name.ptr, fw_fs.mode_read, &card) == err.k_ra8_ok;
    if (card) |card_file| {
        if (ok) {
            ok = fw_fs.abi.ra8_fs_size(card_file, &card_size) == err.k_ra8_ok and
                card_size == identity.size;
        }
        if (ok) ok = verifyCardBytes(io, input_file, card_file, identity);
        if (fw_fs.abi.ra8_fs_close(card_file) != err.k_ra8_ok) ok = false;
    } else {
        ok = false;
    }
    input_file.close(io);
    return ok;
}

fn verifyCardBytes(io: std.Io, input_file: std.Io.File, card: *fw_fs.File, identity: *const HostInputIdentity) bool {
    var source: [host_stream_chunk]u8 = undefined;
    var copied: [host_stream_chunk]u8 = undefined;
    var offset: u64 = 0;
    var ok = true;
    while (ok and offset < identity.size) {
        const take: u32 = @intCast(@min(identity.size - offset, source.len));
        var got: u32 = 0;
        ok = preadExact(io, input_file, offset, &source, take) and
            fw_fs.abi.ra8_fs_read(card, &copied, take, &got) == err.k_ra8_ok and
            got == take and
            std.mem.eql(u8, source[0..take], copied[0..take]);
        offset += take;
    }
    if (!inputSame(io, identity, input_file)) ok = false;
    return ok;
}

pub fn copy(
    host: *const Host,
    mount: *fw_fs.Mount,
    input_path: []const u8,
    card_name: [:0]const u8,
    min_bytes: u64,
    max_bytes: u64,
    out_bytes: *u64,
) bool {
    const io = host.io orelse return false;
    var identity: HostInputIdentity = .{};
    if (!writeToCard(io, mount, input_path, card_name, min_bytes, max_bytes, &identity)) return false;
    var ok = verifyCard(io, mount, input_path, card_name, min_bytes, max_bytes, &identity);
    if (host.disk.io_failed) ok = false;
    if (ok) out_bytes.* = identity.size;
    return ok;
}

pub fn commit(host: *Host) bool {
    const io = host.io orelse return false;
    const img = host.image orelse {
        abort(host);
        return false;
    };
    const dir = host.directory orelse {
        abort(host);
        return false;
    };
    var ok = !host.disk.io_failed;
    if (ok) {
        img.sync(io) catch {
            ok = false;
        };
    }
    img.close(io);
    host.image = null;
    host.disk.file = null;

    if (ok) {
        dir.rename(host.tempName(), dir, host.finalName(), io) catch {
            ok = false;
        };
    }
    if (ok) {
        host.temp_exists = false;
        if (comptime builtin.os.tag != .windows) {
            const dir_file: std.Io.File = .{ .handle = dir.handle, .flags = .{ .nonblocking = false } };
            dir_file.sync(io) catch {
                ok = false;
            };
        }
    }
    if (host.temp_exists) {
        dir.deleteFile(io, host.tempName()) catch {};
        host.temp_exists = false;
    }
    dir.close(io);
    host.directory = null;
    return ok;
}

pub fn abort(host: *Host) void {
    const io = host.io orelse return;
    if (host.image) |img| {
        img.close(io);
        host.image = null;
        host.disk.file = null;
    }
    if (host.temp_exists) {
        if (host.directory) |dir| {
            dir.deleteFile(io, host.tempName()) catch {};
        }
        host.temp_exists = false;
    }
    if (host.directory) |dir| {
        dir.close(io);
        host.directory = null;
    }
}

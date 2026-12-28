//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build an atomic deterministic exFAT showcase image through `fw_fs`.

const builtin = @import("builtin");
const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");

const err = fw_core.err;

const k_mk_block_size: u32 = 512;
const k_mk_block_count: u32 = 131072;
const k_mk_payload: u32 = 32;
const k_mk_alphabet: u32 = 26;
const k_mk_name_cap: usize = 256;
const k_mk_temp_attempts: u32 = 128;

const MkDisk = struct {
    io: std.Io,
    file: std.Io.File,
    block_count: u64,
    block_size: u32,
    io_failed: bool = false,
};

const MkOutput = struct {
    final_name: [k_mk_name_cap]u8 = @splat(0),
    final_len: usize = 0,
    temp_name: [k_mk_name_cap]u8 = @splat(0),
    temp_len: usize = 0,
    directory: ?std.Io.Dir = null,
    image: ?std.Io.File = null,
    temp_exists: bool = false,

    fn finalName(self: *const MkOutput) []const u8 {
        return self.final_name[0..self.final_len];
    }

    fn tempName(self: *const MkOutput) []const u8 {
        return self.temp_name[0..self.temp_len];
    }
};

const MkEntry = struct {
    path: [:0]const u8,
    meaning: []const u8,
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

fn internalLog(io: std.Io, file: std.Io.File, text: []const u8) void {
    file.writeStreamingAll(io, text) catch {};
}

fn internalLogU64(io: std.Io, file: std.Io.File, value: u64) void {
    var buf: [32]u8 = undefined;
    const s = std.fmt.bufPrint(&buf, "{d}", .{value}) catch return;
    internalLog(io, file, s);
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

fn diskRead(ctx: ?*anyopaque, lba: u64, count: u32, buffer: [*]u8) callconv(.c) err.Err {
    const disk: *MkDisk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_out_of_range));
    if (disk.io_failed) return err.k_ra8_err_out_of_range;
    var offset: u64 = 0;
    var bytes: usize = 0;
    if (!blockRange(disk, lba, count, &offset, &bytes)) return err.k_ra8_err_out_of_range;
    if (!preadExact(disk.io, disk.file, offset, buffer, bytes)) {
        disk.io_failed = true;
        return err.k_ra8_fail;
    }
    return err.k_ra8_ok;
}

fn diskWrite(ctx: ?*anyopaque, lba: u64, count: u32, buffer: [*]const u8) callconv(.c) err.Err {
    const disk: *MkDisk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_out_of_range));
    if (disk.io_failed) return err.k_ra8_err_out_of_range;
    var offset: u64 = 0;
    var bytes: usize = 0;
    if (!blockRange(disk, lba, count, &offset, &bytes)) return err.k_ra8_err_out_of_range;
    if (!pwriteExact(disk.io, disk.file, offset, buffer, bytes)) {
        disk.io_failed = true;
        return err.k_ra8_fail;
    }
    return err.k_ra8_ok;
}

fn diskCapacity(ctx: ?*anyopaque, block_count: *u64, block_size: *u32) callconv(.c) err.Err {
    const disk: *const MkDisk = @ptrCast(@alignCast(ctx orelse return err.k_ra8_err_null_ptr));
    block_count.* = disk.block_count;
    block_size.* = disk.block_size;
    return err.k_ra8_ok;
}

const SplitPath = struct {
    parent: []const u8,
    leaf: []const u8,
};

fn splitOutput(path: []const u8) ?SplitPath {
    if (path.len == 0) return null;
    const slash_idx = std.mem.lastIndexOfScalar(u8, path, '/');
    const parent_slice: []const u8 = if (slash_idx) |idx| (if (idx == 0) "/" else path[0..idx]) else ".";
    const leaf_slice: []const u8 = if (slash_idx) |idx| path[idx + 1 ..] else path;
    if (leaf_slice.len == 0 or leaf_slice.len >= k_mk_name_cap) return null;
    if (std.mem.eql(u8, leaf_slice, ".") or std.mem.eql(u8, leaf_slice, "..")) return null;
    return .{ .parent = parent_slice, .leaf = leaf_slice };
}

fn outputBegin(io: std.Io, path: []const u8, output: *MkOutput) bool {
    output.* = .{};
    const parts = splitOutput(path) orelse return false;
    @memcpy(output.final_name[0..parts.leaf.len], parts.leaf);
    output.final_len = parts.leaf.len;

    const dir = std.Io.Dir.cwd().openDir(io, parts.parent, .{
        .iterate = true,
        .follow_symlinks = false,
    }) catch return false;
    output.directory = dir;

    var nonce: u64 = 0;
    io.random(std.mem.asBytes(&nonce));
    var attempt: u32 = 0;
    while (attempt < k_mk_temp_attempts) : (attempt += 1) {
        const written = std.fmt.bufPrint(&output.temp_name, ".exfat_mkimage.tmp.{x}.{d}", .{ nonce, attempt }) catch break;
        output.temp_len = written.len;
        const created = dir.createFile(io, written, .{
            .read = true,
            .exclusive = true,
        }) catch |open_err| {
            if (open_err == error.PathAlreadyExists) continue;
            break;
        };
        output.image = created;
        output.temp_exists = true;
        break;
    }
    const img = output.image orelse {
        outputAbort(io, output);
        return false;
    };

    const bytes: u64 = @as(u64, k_mk_block_count) * @as(u64, k_mk_block_size);
    img.setLength(io, bytes) catch {
        outputAbort(io, output);
        return false;
    };
    return true;
}

fn outputAbort(io: std.Io, output: *MkOutput) void {
    if (output.image) |img| {
        img.close(io);
        output.image = null;
    }
    if (output.temp_exists) {
        if (output.directory) |dir| {
            dir.deleteFile(io, output.tempName()) catch {};
        }
        output.temp_exists = false;
    }
    if (output.directory) |dir| {
        dir.close(io);
        output.directory = null;
    }
}

fn outputCommit(io: std.Io, output: *MkOutput) bool {
    const img = output.image orelse {
        outputAbort(io, output);
        return false;
    };
    const dir = output.directory orelse {
        outputAbort(io, output);
        return false;
    };
    var ok = true;
    img.sync(io) catch {
        ok = false;
    };
    img.close(io);
    output.image = null;

    if (ok) {
        dir.rename(output.tempName(), dir, output.finalName(), io) catch {
            ok = false;
        };
    }
    if (ok) {
        output.temp_exists = false;
        if (comptime builtin.os.tag != .windows) {
            const dir_file: std.Io.File = .{ .handle = dir.handle, .flags = .{ .nonblocking = false } };
            dir_file.sync(io) catch {
                ok = false;
            };
        }
    }
    if (output.temp_exists) {
        dir.deleteFile(io, output.tempName()) catch {};
        output.temp_exists = false;
    }
    dir.close(io);
    output.directory = null;
    return ok;
}

fn populate(io: std.Io, mount: *fw_fs.Mount) err.Err {
    const stdout = std.Io.File.stdout();
    const stderr = std.Io.File.stderr();
    var payload: [k_mk_payload]u8 = undefined;
    for (&payload, 0..) |*slot, i| {
        slot.* = @intCast('A' + (i % k_mk_alphabet));
    }
    for (s_entries) |entry| {
        const rc = if (entry.is_dir)
            fw_fs.abi.ra8_fs_mkdir(mount, entry.path.ptr)
        else
            fw_fs.abi.ra8_fs_write_file(mount, entry.path.ptr, &payload, k_mk_payload);
        if (rc != err.k_ra8_ok) {
            internalLog(io, stderr, "exfat_mkimage: cannot create ");
            internalLog(io, stderr, entry.meaning);
            internalLog(io, stderr, " (error ");
            internalLogU64(io, stderr, @intCast(rc));
            internalLog(io, stderr, ")\n");
            return rc;
        }
        internalLog(io, stdout, "  created ");
        internalLog(io, stdout, entry.path);
        internalLog(io, stdout, "  ");
        internalLog(io, stdout, entry.meaning);
        internalLog(io, stdout, "\n");
    }
    return err.k_ra8_ok;
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const stdout = std.Io.File.stdout();
    const stderr = std.Io.File.stderr();
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len > 2) {
        internalLog(io, stderr, "usage: exfat_mkimage [output.img]\n");
        return 2;
    }
    const out_path: []const u8 = if (args.len == 2) args[1] else "exfat_showcase.img";
    var output: MkOutput = .{};
    if (!outputBegin(io, out_path, &output)) {
        internalLog(io, stderr, "exfat_mkimage: cannot create safe sibling temporary\n");
        return 1;
    }
    var disk = MkDisk{
        .io = io,
        .file = output.image.?,
        .block_count = k_mk_block_count,
        .block_size = k_mk_block_size,
    };
    const backend = fw_fs.Backend{
        .read_block = diskRead,
        .write_block = diskWrite,
        .get_capacity = diskCapacity,
        .ctx = &disk,
    };
    const options = fw_fs.FormatOpts{
        .type = fw_fs.fs_type_exfat,
        .label = "RA8IMAGE",
    };
    var mount: ?*fw_fs.Mount = null;
    var rc = fw_fs.abi.ra8_fs_format(&backend, &options);
    if (rc == err.k_ra8_ok) rc = fw_fs.abi.ra8_fs_mount(&backend, &mount);
    if (rc == err.k_ra8_ok) rc = populate(io, mount.?);
    if (mount != null and fw_fs.abi.ra8_fs_unmount(mount.?) != err.k_ra8_ok) rc = err.k_ra8_fail;

    var ok = (rc == err.k_ra8_ok) and !disk.io_failed;
    if (ok) {
        ok = outputCommit(io, &output);
    } else {
        outputAbort(io, &output);
    }
    if (!ok) {
        internalLog(io, stderr, "exfat_mkimage: generation failed; destination preserved\n");
        return 1;
    }
    internalLog(io, stdout, "wrote ");
    internalLog(io, stdout, out_path);
    internalLog(io, stdout, " (");
    internalLogU64(io, stdout, @as(u64, k_mk_block_count) * @as(u64, k_mk_block_size));
    internalLog(io, stdout, " bytes) -- the card exactly as fw_fs left it\n");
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
        try testing.expect(e.path.len > 1 and e.path[0] == '/');
        if (e.is_dir) dir_count += 1 else file_count += 1;
    }
    try testing.expect(dir_count >= 2 and file_count >= 3);
    const out: MkOutput = .{};
    try testing.expectEqual(@as(?std.Io.Dir, null), out.directory);
    try testing.expect(!out.temp_exists);
}

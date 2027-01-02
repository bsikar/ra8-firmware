//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `fw_fs`: provides idiomatic Zig `Error` /
//! `FsMode` / `FsType` / `BlockDevice` / `Volume` DI seams (`[]const u8` paths,
//! `!T` error unions) and typed direct wrappers over the internal FAT/exFAT
//! implementation.

const std = @import("std");
const types = @import("standalone_fs_types.zig");

pub const Err = u16;
pub const FsMode = types.FsMode;
pub const FsType = types.FsType;

pub const Error = error{
    NoMem,
    InvalidArg,
    InvalidState,
    InvalidSize,
    NotFound,
    NotSupported,
    Busy,
    Exists,
    NotEmpty,
    AccessDenied,
    HwError,
    OutOfRange,
    ProtocolError,
    ValidationFailed,
    NullPtr,
    Unknown,
};

pub fn fromCode(code: Err) Error!void {
    return switch (code) {
        types.ra8_ok => {},
        types.ra8_err_no_mem => error.NoMem,
        types.ra8_err_invalid_arg => error.InvalidArg,
        types.ra8_err_invalid_state => error.InvalidState,
        types.ra8_err_invalid_size => error.InvalidSize,
        types.ra8_err_not_found => error.NotFound,
        types.ra8_err_not_supported => error.NotSupported,
        types.ra8_err_busy => error.Busy,
        types.ra8_err_exists => error.Exists,
        types.ra8_err_not_empty => error.NotEmpty,
        types.ra8_err_access_denied => error.AccessDenied,
        types.ra8_err_hw_error => error.HwError,
        types.ra8_err_out_of_range => error.OutOfRange,
        types.ra8_err_protocol_error => error.ProtocolError,
        types.ra8_err_validation_failed => error.ValidationFailed,
        types.ra8_err_null_ptr => error.NullPtr,
        else => error.Unknown,
    };
}

pub fn toCode(err: Error) Err {
    return switch (err) {
        error.NoMem => types.ra8_err_no_mem,
        error.InvalidArg => types.ra8_err_invalid_arg,
        error.InvalidState => types.ra8_err_invalid_state,
        error.InvalidSize => types.ra8_err_invalid_size,
        error.NotFound => types.ra8_err_not_found,
        error.NotSupported => types.ra8_err_not_supported,
        error.Busy => types.ra8_err_busy,
        error.Exists => types.ra8_err_exists,
        error.NotEmpty => types.ra8_err_not_empty,
        error.AccessDenied => types.ra8_err_access_denied,
        error.HwError => types.ra8_err_hw_error,
        error.OutOfRange => types.ra8_err_out_of_range,
        error.ProtocolError => types.ra8_err_protocol_error,
        error.ValidationFailed => types.ra8_err_validation_failed,
        error.NullPtr => types.ra8_err_null_ptr,
        error.Unknown => types.ra8_err_invalid_state,
    };
}

pub const mode_read: u8 = @backingInt(FsMode.read);
pub const mode_write: u8 = @backingInt(FsMode.write);
pub const mode_append: u8 = @backingInt(FsMode.append);

pub const attr_read_only: u8 = 0x01;
pub const attr_directory: u8 = 0x10;
pub const attr_archive: u8 = 0x20;

pub const fs_type_unknown: FsType = .unknown;
pub const fs_type_fat12: FsType = .fat12;
pub const fs_type_fat16: FsType = .fat16;
pub const fs_type_fat32: FsType = .fat32;
pub const fs_type_exfat: FsType = .exfat;

pub const c = types;
pub const lock = @import("ra8_fs_lock.zig");
pub const exfat_label = @import("ra8_fs_exfat_label.zig");
pub const attr = @import("ra8_fs_attr.zig");
pub const utime = @import("ra8_fs_utime.zig");
pub const space = @import("ra8_fs_space.zig");
pub const gpt = @import("ra8_fs_gpt.zig");
pub const lfn = @import("ra8_fs_lfn.zig");
pub const utf = @import("ra8_fs_utf.zig");
pub const upcase = @import("ra8_fs_upcase.zig");
pub const exfat_openw = @import("ra8_fs_exfat_openw.zig");
pub const free_chain = @import("ra8_fs_free_chain.zig");
pub const dirmk = @import("ra8_fs_dirmk.zig");
pub const stat_mod = @import("ra8_fs_stat.zig");
pub const exfat_write = @import("ra8_fs_exfat_write.zig");
pub const trunc = @import("ra8_fs_trunc.zig");
pub const time = @import("ra8_fs_time.zig");
pub const lfn_find = @import("ra8_fs_lfn_find.zig");
pub const exfat_read = @import("ra8_fs_exfat_read.zig");
pub const exfat_hash = @import("ra8_fs_exfat_hash.zig");
pub const exfat_stream = @import("ra8_fs_exfat_stream.zig");
pub const exfat_fmt = @import("ra8_fs_exfat_fmt.zig");
pub const exfat_mutate = @import("ra8_fs_exfat_mutate.zig");
pub const exfat_dir = @import("ra8_fs_exfat_dir.zig");
pub const alloc = @import("ra8_fs_alloc.zig");
pub const file = @import("ra8_fs_file.zig");
pub const resolve = @import("ra8_fs_resolve.zig");
pub const label = @import("ra8_fs_label.zig");
pub const fat_core = @import("ra8_fs_fat_core.zig");
pub const dir_run = @import("ra8_fs_dir_run.zig");
pub const dir_erase = @import("ra8_fs_dir_erase.zig");
pub const dir_write = @import("ra8_fs_dir_write.zig");
pub const dir_walk = @import("ra8_fs_dir_walk.zig");
pub const fmt = @import("ra8_fs_fmt.zig");
pub const prim = @import("ra8_fs_fat_prim.zig");
pub const fat_entry = @import("ra8_fs_fat_entry.zig");
pub const check = @import("ra8_fs_check.zig");
pub const fat_dir = @import("ra8_fs_fat_dir.zig");
pub const fat_fileio = @import("ra8_fs_fat_fileio.zig");
pub const fat_state = @import("ra8_fs_fat_state.zig");
pub const fat_mount = @import("ra8_fs_fat_mount.zig");
pub const fat_bytes = @import("ra8_fs_fat_bytes.zig");
pub const fs_api = @import("fs_api.zig");

pub const LockFn = lock.LockFn;
pub const Lock = lock.Lock;
pub const Backend = types.FsBackend;
pub const FormatOpts = types.FsFormatOpts;
pub const Mount = types.FsMount;
pub const File = types.FsFile;
pub const Dir = types.FsDir;
pub const Dirent = types.FsDirent;
pub const ListDirCb = types.FsListDirCb;
pub const DateTime = types.FsDateTime;
pub const Timestamp = types.FsTimestamp;
pub const Stat = types.FsStat;
pub const Space = types.FsSpace;

/// Idiomatic Zig vtable DI seam for `fw_fs` block backends.
pub const BlockDevice = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const Geometry = struct {
        block_count: u64,
        block_size: u32,
    };

    pub const VTable = struct {
        readBlocks: *const fn (ctx: *anyopaque, lba: u64, count: u32, dst: []u8) Error!void,
        writeBlocks: *const fn (ctx: *anyopaque, lba: u64, count: u32, src: []const u8) Error!void,
        getGeometry: *const fn (ctx: *anyopaque) Error!Geometry,
        eraseBlocks: ?*const fn (ctx: *anyopaque, lba: u64, count: u64) Error!void = null,
    };

    pub fn init(pointer: anytype) BlockDevice {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("BlockDevice.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn readFn(ctx: *anyopaque, lba: u64, count: u32, dst: []u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.readBlocks(lba, count, dst);
            }
            fn writeFn(ctx: *anyopaque, lba: u64, count: u32, src: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.writeBlocks(lba, count, src);
            }
            fn geomFn(ctx: *anyopaque) Error!Geometry {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.getGeometry();
            }
            fn eraseFn(ctx: *anyopaque, lba: u64, count: u64) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.eraseBlocks(lba, count);
            }
            const vtable: VTable = .{
                .readBlocks = readFn,
                .writeBlocks = writeFn,
                .getGeometry = geomFn,
                .eraseBlocks = if (@hasDecl(T, "eraseBlocks")) eraseFn else null,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn asBackend(self: *const BlockDevice) Backend {
        const Bridge = struct {
            fn readBlock(ctx: ?*anyopaque, lba: u64, count: u32, out: [*]u8) u16 {
                const dev: *const BlockDevice = @ptrCast(@alignCast(ctx orelse return types.ra8_err_null_ptr));
                const geom = dev.vtable.getGeometry(dev.ptr) catch |e| return toCode(e);
                const bytes = std.math.mul(usize, @as(usize, count), @as(usize, geom.block_size)) catch return types.ra8_err_invalid_size;
                dev.vtable.readBlocks(dev.ptr, lba, count, out[0..bytes]) catch |e| return toCode(e);
                return types.ra8_ok;
            }
            fn writeBlock(ctx: ?*anyopaque, lba: u64, count: u32, inp: [*]const u8) u16 {
                const dev: *const BlockDevice = @ptrCast(@alignCast(ctx orelse return types.ra8_err_null_ptr));
                const geom = dev.vtable.getGeometry(dev.ptr) catch |e| return toCode(e);
                const bytes = std.math.mul(usize, @as(usize, count), @as(usize, geom.block_size)) catch return types.ra8_err_invalid_size;
                dev.vtable.writeBlocks(dev.ptr, lba, count, inp[0..bytes]) catch |e| return toCode(e);
                return types.ra8_ok;
            }
            fn getCapacity(ctx: ?*anyopaque, c_out: *u64, s_out: *u32) u16 {
                const dev: *const BlockDevice = @ptrCast(@alignCast(ctx orelse return types.ra8_err_null_ptr));
                const geom = dev.vtable.getGeometry(dev.ptr) catch |e| return toCode(e);
                c_out.* = geom.block_count;
                s_out.* = geom.block_size;
                return types.ra8_ok;
            }
            fn eraseBlocks(ctx: ?*anyopaque, lba: u64, count: u64) u16 {
                const dev: *const BlockDevice = @ptrCast(@alignCast(ctx orelse return types.ra8_err_null_ptr));
                const op = dev.vtable.eraseBlocks orelse return types.ra8_err_not_supported;
                op(dev.ptr, lba, count) catch |e| return toCode(e);
                return types.ra8_ok;
            }
        };
        return .{
            .read_block = Bridge.readBlock,
            .write_block = Bridge.writeBlock,
            .get_capacity = Bridge.getCapacity,
            .erase_blocks = if (self.vtable.eraseBlocks != null) Bridge.eraseBlocks else null,
            .ctx = @ptrCast(@constCast(self)),
        };
    }
};

/// Idiomatic Zig volume handle accepting `[]const u8` paths and returning `!T`.
pub const Volume = struct {
    handle: *Mount,

    pub fn mount(backend: *const Backend) Error!Volume {
        var h: ?*Mount = null;
        try fromCode(fat_mount.ra8_fs_mount(backend, &h));
        return .{ .handle = h orelse return error.InvalidState };
    }

    pub fn unmount(self: Volume) Error!void {
        return fromCode(fat_mount.ra8_fs_unmount(self.handle));
    }

    pub fn open(self: Volume, path: []const u8, mode: FsMode) Error!*File {
        var f: ?*File = null;
        try fromCode(file.ra8_fs_open(self.handle, path, mode, &f));
        return f orelse error.InvalidState;
    }

    pub fn stat(self: Volume, path: []const u8) Error!Stat {
        var st: Stat = .{};
        try fromCode(stat_mod.ra8_fs_stat(self.handle, path, &st));
        return st;
    }

    pub fn mkdir(self: Volume, path: []const u8) Error!void {
        return fromCode(dirmk.ra8_fs_mkdir(self.handle, path));
    }

    pub fn rmdir(self: Volume, path: []const u8) Error!void {
        return fromCode(dirmk.ra8_fs_rmdir(self.handle, path));
    }

    pub fn unlink(self: Volume, path: []const u8) Error!void {
        return fromCode(fat_dir.ra8_fs_unlink(self.handle, path));
    }

    pub fn rename(self: Volume, old_path: []const u8, new_path: []const u8) Error!void {
        return fromCode(fat_dir.ra8_fs_rename(self.handle, old_path, new_path));
    }

    pub fn listdir(self: Volume, path: []const u8, cb: ListDirCb, ctx: ?*anyopaque) Error!void {
        return fromCode(fat_dir.ra8_fs_listdir(self.handle, path, cb, ctx));
    }

    pub fn freeSpace(self: Volume) Error!Space {
        var sp: Space = .{};
        try fromCode(space.ra8_fs_free_space(self.handle, &sp));
        return sp;
    }

    pub fn writeFile(self: Volume, path: []const u8, data: []const u8) Error!void {
        if (data.len > std.math.maxInt(u32)) return error.InvalidSize;
        return fromCode(fat_fileio.ra8_fs_write_file(self.handle, path, data.ptr, @intCast(data.len)));
    }
};

// Direct typed Zig operations over internal FAT/exFAT implementations.

pub fn format(backend: *const Backend, opts: ?*const FormatOpts) Err {
    return fat_mount.ra8_fs_format(backend, opts);
}

pub fn probe(backend: *const Backend, out_type: *FsType) Err {
    return fat_mount.ra8_fs_probe(backend, out_type);
}

pub fn mount(backend: *const Backend, out_handle: *?*Mount) Err {
    return fat_mount.ra8_fs_mount(backend, out_handle);
}

pub fn unmount(handle: *Mount) Err {
    return fat_mount.ra8_fs_unmount(handle);
}

pub fn open(handle: *Mount, path: []const u8, mode: FsMode, out_file: *?*File) Err {
    return file.ra8_fs_open(handle, path, mode, out_file);
}

pub fn close(f: *File) Err {
    return file.ra8_fs_close(f);
}

pub fn read(f: *File, buf: []u8, got_len: *u32) Err {
    if (buf.len > std.math.maxInt(u32)) return types.ra8_err_invalid_size;
    return fat_fileio.ra8_fs_read(f, buf.ptr, @intCast(buf.len), got_len);
}

pub fn write(f: *File, buf: []const u8) Err {
    if (buf.len > std.math.maxInt(u32)) return types.ra8_err_invalid_size;
    return fat_fileio.ra8_fs_write(f, buf.ptr, @intCast(buf.len));
}

pub fn writeFile(handle: *Mount, path: []const u8, data: []const u8) Err {
    if (data.len > std.math.maxInt(u32)) return types.ra8_err_invalid_size;
    return fat_fileio.ra8_fs_write_file(handle, path, data.ptr, @intCast(data.len));
}

pub fn seek(f: *File, offset_bytes: u64) Err {
    return fat_fileio.ra8_fs_seek(f, offset_bytes);
}

pub fn tell(f: *const File, out_offset: *u64) Err {
    return fat_fileio.ra8_fs_tell(f, out_offset);
}

pub fn size(f: *const File, out_bytes: *u64) Err {
    return fat_fileio.ra8_fs_size(f, out_bytes);
}

pub fn unlink(handle: *const Mount, path: []const u8) Err {
    return fat_dir.ra8_fs_unlink(handle, path);
}

pub fn rename(handle: *const Mount, old_path: []const u8, new_path: []const u8) Err {
    return fat_dir.ra8_fs_rename(handle, old_path, new_path);
}

pub fn mkdir(handle: *const Mount, path: []const u8) Err {
    return dirmk.ra8_fs_mkdir(handle, path);
}

pub fn rmdir(handle: *const Mount, path: []const u8) Err {
    return dirmk.ra8_fs_rmdir(handle, path);
}

pub fn listdir(handle: *const Mount, path: []const u8, cb: ListDirCb, ctx: ?*anyopaque) Err {
    return fat_dir.ra8_fs_listdir(handle, path, cb, ctx);
}

pub fn dirOpen(handle: *Mount, path: []const u8, directory: *align(1) Dir) Err {
    return fat_dir.ra8_fs_dir_open(handle, path, directory);
}

pub fn dirNext(directory: *align(1) Dir, out: *Dirent, out_entry: *bool) Err {
    return fat_dir.ra8_fs_dir_next(directory, out, out_entry);
}

pub fn dirClose(directory: *align(1) Dir) Err {
    return fat_dir.ra8_fs_dir_close(directory);
}

pub fn stat(handle: *const Mount, path: []const u8, out: *Stat) Err {
    return stat_mod.ra8_fs_stat(handle, path, out);
}

pub fn freeSpace(handle: *const Mount, out: *Space) Err {
    return space.ra8_fs_free_space(handle, out);
}

pub fn setLock(lk: ?*const Lock) Err {
    return lock.ra8_fs_set_lock(lk);
}

test "fw_fs facade exposes typed wrappers and BlockDevice DI seam" {
    try std.testing.expect(@hasDecl(@This(), "format"));
    try std.testing.expect(@hasDecl(@This(), "mount"));
    try std.testing.expect(@hasDecl(@This(), "open"));
    try std.testing.expect(@hasDecl(@This(), "read"));
    try std.testing.expect(@hasDecl(@This(), "write"));
    try std.testing.expect(@hasDecl(@This(), "unlink"));
    try std.testing.expect(@hasDecl(@This(), "rename"));
    try std.testing.expect(@hasDecl(@This(), "Volume"));

    const FakeDisk = struct {
        sector: [512]u8 = @splat(0),
        pub fn readBlocks(self: *@This(), _: u64, count: u32, dst: []u8) Error!void {
            if (count != 1 or dst.len < 512) return error.InvalidSize;
            @memcpy(dst[0..512], &self.sector);
        }
        pub fn writeBlocks(self: *@This(), _: u64, count: u32, src: []const u8) Error!void {
            if (count != 1 or src.len < 512) return error.InvalidSize;
            @memcpy(&self.sector, src[0..512]);
        }
        pub fn getGeometry(_: *@This()) Error!BlockDevice.Geometry {
            return .{ .block_count = 1, .block_size = 512 };
        }
    };
    var disk: FakeDisk = .{};
    const bd = BlockDevice.init(&disk);
    const be = bd.asBackend();
    var cnt: u64 = 0;
    var bs: u32 = 0;
    try std.testing.expectEqual(types.ra8_ok, be.get_capacity.?(be.ctx, &cnt, &bs));
    try std.testing.expectEqual(@as(u64, 1), cnt);
    try std.testing.expectEqual(@as(u32, 512), bs);
    var src: [512]u8 = @splat(0xA5);
    var dst: [512]u8 = @splat(0);
    try std.testing.expectEqual(types.ra8_ok, be.write_block.?(be.ctx, 0, 1, &src));
    try std.testing.expectEqual(types.ra8_ok, be.read_block.?(be.ctx, 0, 1, &dst));
    try std.testing.expectEqualSlices(u8, &src, &dst);
}

test "write_file preserves existing file intact when replacement hits ENOSPC (RA8FW-2513)" {
    const RamDisk = struct {
        sectors: [64][512]u8 = @splat(@splat(0)),
        pub fn readBlocks(self: *@This(), lba: u64, count: u32, dst: []u8) Error!void {
            if (lba + count > self.sectors.len) return error.OutOfRange;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                @memcpy(dst[i * 512 .. (i + 1) * 512], &self.sectors[@intCast(lba + i)]);
            }
        }
        pub fn writeBlocks(self: *@This(), lba: u64, count: u32, src: []const u8) Error!void {
            if (lba + count > self.sectors.len) return error.OutOfRange;
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                @memcpy(&self.sectors[@intCast(lba + i)], src[i * 512 .. (i + 1) * 512]);
            }
        }
        pub fn getGeometry(self: *@This()) Error!BlockDevice.Geometry {
            return .{ .block_count = self.sectors.len, .block_size = 512 };
        }
    };

    var disk = RamDisk{};
    const bd = BlockDevice.init(&disk);
    const be = bd.asBackend();
    const fmt_cfg = FormatOpts{
        .type = types.ra8_fs_type_fat12,
        .label = "TESTVOL",
    };
    try std.testing.expectEqual(types.ra8_ok, format(&be, &fmt_cfg));

    const vol = try Volume.mount(&be);
    defer vol.unmount() catch {};

    const orig = "precious-original-config-bytes";
    try vol.writeFile("CONFIG.TXT", orig);

    var oversized: [30 * 512]u8 = @splat(0xEE);
    try std.testing.expectError(error.NoMem, vol.writeFile("CONFIG.TXT", &oversized));

    const f = try vol.open("CONFIG.TXT", .read);
    defer _ = close(f);
    var read_buf: [64]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(types.ra8_ok, read(f, &read_buf, &got));
    try std.testing.expectEqualStrings(orig, read_buf[0..got]);
}

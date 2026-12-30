//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `fw_fs` (no `export fn` emissions): provides
//! idiomatic Zig `Error` / `FsMode` / `FsType` / `BlockDevice` / `Volume` DI
//! seams (`[]const u8` paths, `!T` error unions) alongside C-ABI compat
//! wrappers for external callers.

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

// Compatibility u8 constants for external callers until final integration.
pub const mode_read: u8 = @backingInt(FsMode.read);
pub const mode_write: u8 = @backingInt(FsMode.write);
pub const mode_append: u8 = @backingInt(FsMode.append);

pub const attr_read_only: u8 = 0x01;
pub const attr_directory: u8 = 0x10;
pub const attr_archive: u8 = 0x20;

pub const fs_type_fat12: u8 = @backingInt(FsType.fat12);
pub const fs_type_fat16: u8 = @backingInt(FsType.fat16);
pub const fs_type_fat32: u8 = @backingInt(FsType.fat32);
pub const fs_type_exfat: u8 = @backingInt(FsType.exfat);

pub const File = opaque {};

pub const LockFn = *const fn (ctx: ?*anyopaque) void;

pub const Lock = extern struct {
    acquire: ?LockFn = null,
    release: ?LockFn = null,
    ctx: ?*anyopaque = null,
};

pub const Backend = extern struct {
    read_block: ?*const fn (?*anyopaque, u64, u32, [*]u8) u16 = null,
    write_block: ?*const fn (?*anyopaque, u64, u32, [*]const u8) u16 = null,
    get_capacity: ?*const fn (?*anyopaque, *u64, *u32) u16 = null,
    erase_blocks: ?*const fn (?*anyopaque, u64, u64) u16 = null,
    ctx: ?*anyopaque = null,
};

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

    /// Bind any pointer `*T` implementing `readBlocks`, `writeBlocks`,
    /// `getGeometry` (and optional `eraseBlocks`) to a `BlockDevice` vtable.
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
        return .{ .ptr = @ptrCast(@constCast(pointer)), .vtable = &Impl.vtable };
    }

    /// Adapt a `BlockDevice` into the C-ABI `Backend` struct for mounting.
    pub fn asBackend(self: *const BlockDevice) Backend {
        const Bridge = struct {
            fn readBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) u16 {
                const dev: *const BlockDevice = @ptrCast(@alignCast(ctx orelse return types.ra8_err_null_ptr));
                const geom = dev.vtable.getGeometry(dev.ptr) catch |e| return toCode(e);
                const bytes = @as(usize, count) * @as(usize, geom.block_size);
                dev.vtable.readBlocks(dev.ptr, lba, count, buf[0..bytes]) catch |e| return toCode(e);
                return types.ra8_ok;
            }
            fn writeBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
                const dev: *const BlockDevice = @ptrCast(@alignCast(ctx orelse return types.ra8_err_null_ptr));
                const geom = dev.vtable.getGeometry(dev.ptr) catch |e| return toCode(e);
                const bytes = @as(usize, count) * @as(usize, geom.block_size);
                dev.vtable.writeBlocks(dev.ptr, lba, count, buf[0..bytes]) catch |e| return toCode(e);
                return types.ra8_ok;
            }
            fn getCapacity(ctx: ?*anyopaque, out_count: *u64, out_size: *u32) u16 {
                const dev: *const BlockDevice = @ptrCast(@alignCast(ctx orelse return types.ra8_err_null_ptr));
                const geom = dev.vtable.getGeometry(dev.ptr) catch |e| return toCode(e);
                out_count.* = geom.block_count;
                out_size.* = geom.block_size;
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

pub const FormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

pub const Mount = extern struct {
    backend: Backend = .{},
    fs_type: u8 = 0,
    bytes_per_sector: u32 = 0,
    sectors_per_cluster: u32 = 0,
    reserved_sectors: u32 = 0,
    num_fats: u32 = 0,
    root_entries: u32 = 0,
    total_sectors: u64 = 0,
    fat_size_sectors: u32 = 0,
    root_cluster: u32 = 0,
    first_fat_lba: u64 = 0,
    first_root_lba: u64 = 0,
    first_data_lba: u64 = 0,
    count_of_clusters: u32 = 0,
    partition_base_lba: u64 = 0,
    in_use: u8 = 0,
    exfat_upcase_ok: u8 = 0,
};

pub const DateTime = types.FsDateTime;
pub const Timestamp = types.FsTimestamp;
pub const Stat = types.FsStat;
pub const Space = types.FsSpace;

comptime {
    std.debug.assert(@sizeOf(Timestamp) == @sizeOf(types.FsTimestamp));
    std.debug.assert(@sizeOf(Stat) == @sizeOf(types.FsStat));
    std.debug.assert(@sizeOf(Space) == @sizeOf(types.FsSpace));
}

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
pub const stat = @import("ra8_fs_stat.zig");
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
pub const fat_bytes = @import("ra8_fs_fat_bytes.zig");
pub const fat_mount = @import("ra8_fs_fat_mount.zig");
const fs_file = file;
const fs_dirmk = dirmk;
const fs_stat = stat;
const fs_space = space;
const fs_lock = lock;

/// Direct pure-Zig wrappers preserving the `fw_fs.abi.*` surface without any
/// `extern fn` link-time bindings.
pub const abi = struct {
    pub fn ra8_fs_format(backend: ?*const Backend, opts: ?*const FormatOpts) Err {
        return fat_mount.ra8_fs_format(@ptrCast(backend), @ptrCast(opts));
    }
    pub fn ra8_fs_probe(backend: ?*const Backend, out_type: ?*types.FsType) Err {
        return fat_mount.ra8_fs_probe(@ptrCast(backend), out_type);
    }
    pub fn ra8_fs_mount(backend: ?*const Backend, out_handle: ?*?*Mount) Err {
        return fat_mount.ra8_fs_mount(@ptrCast(backend), @ptrCast(out_handle));
    }
    pub fn ra8_fs_unmount(handle: ?*anyopaque) Err {
        return fat_mount.ra8_fs_unmount(@ptrCast(@alignCast(handle)));
    }
    pub fn ra8_fs_open(handle: ?*anyopaque, path: ?[*:0]const u8, mode: u8, out_file: ?*?*File) Err {
        return fs_file.ra8_fs_open(@ptrCast(@alignCast(handle)), path, @fromBackingInt(@intCast(mode)), @ptrCast(out_file));
    }
    pub fn ra8_fs_close(f: ?*File) Err {
        return fs_file.ra8_fs_close(@ptrCast(@alignCast(f)));
    }
    pub fn ra8_fs_read(f: ?*File, buf: ?[*]u8, max_len: u32, got_len: ?*u32) Err {
        return fat_fileio.ra8_fs_read(@ptrCast(@alignCast(f)), buf, max_len, got_len);
    }
    pub fn ra8_fs_write(f: ?*File, buf: ?[*]const u8, len: u32) Err {
        return fat_fileio.ra8_fs_write(@ptrCast(@alignCast(f)), buf, len);
    }
    pub fn ra8_fs_write_file(handle: ?*anyopaque, path: ?[*:0]const u8, data: ?[*]const u8, len: u32) Err {
        return fat_fileio.ra8_fs_write_file(@ptrCast(@alignCast(handle)), path, data, len);
    }
    pub fn ra8_fs_seek(f: ?*File, offset_bytes: u64) Err {
        return fat_fileio.ra8_fs_seek(@ptrCast(@alignCast(f)), offset_bytes);
    }
    pub fn ra8_fs_tell(f: ?*const File, out_offset: ?*u64) Err {
        return fat_fileio.ra8_fs_tell(@ptrCast(@alignCast(f)), out_offset);
    }
    pub fn ra8_fs_size(f: ?*const File, out_bytes: ?*u64) Err {
        return fat_fileio.ra8_fs_size(@ptrCast(@alignCast(f)), out_bytes);
    }
    pub fn ra8_fs_unlink(handle: ?*const anyopaque, path: ?[*:0]const u8) Err {
        return fat_dir.ra8_fs_unlink(@ptrCast(@alignCast(handle)), path);
    }
    pub fn ra8_fs_rename(handle: ?*const anyopaque, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) Err {
        return fat_dir.ra8_fs_rename(@ptrCast(@alignCast(handle)), old_path, new_path);
    }
    pub fn ra8_fs_mkdir(handle: ?*anyopaque, path: ?[*:0]const u8) Err {
        return fs_dirmk.ra8_fs_mkdir(@ptrCast(@alignCast(handle)), path);
    }
    pub fn ra8_fs_rmdir(handle: ?*const anyopaque, path: ?[*:0]const u8) Err {
        return fs_dirmk.ra8_fs_rmdir(@ptrCast(@alignCast(handle)), path);
    }
    pub fn ra8_fs_listdir(handle: ?*anyopaque, path: ?[*:0]const u8, cb: ?*const fn ([*:0]const u8, u8, u64, ?*anyopaque) void, ctx: ?*anyopaque) Err {
        return fat_dir.ra8_fs_listdir(@ptrCast(@alignCast(handle)), path, cb, ctx);
    }
    pub fn ra8_fs_dir_open(handle: ?*anyopaque, path: ?[*:0]const u8, directory_opt: ?*align(1) types.FsDir) Err {
        return fat_dir.ra8_fs_dir_open(@ptrCast(@alignCast(handle)), path, directory_opt);
    }
    pub fn ra8_fs_dir_next(directory_opt: ?*align(1) types.FsDir, out_opt: ?*types.FsDirent, out_entry_opt: ?*bool) Err {
        return fat_dir.ra8_fs_dir_next(directory_opt, out_opt, out_entry_opt);
    }
    pub fn ra8_fs_dir_close(directory_opt: ?*align(1) types.FsDir) Err {
        return fat_dir.ra8_fs_dir_close(directory_opt);
    }
    pub fn ra8_fs_stat(handle: ?*const anyopaque, path: ?[*:0]const u8, out: ?*Stat) Err {
        return fs_stat.ra8_fs_stat(@ptrCast(@alignCast(handle)), path, out);
    }
    pub fn ra8_fs_free_space(handle: ?*const anyopaque, out: ?*Space) Err {
        return fs_space.ra8_fs_free_space(@ptrCast(@alignCast(handle)), out);
    }
    pub fn ra8_fs_set_lock(lk: ?*const Lock) Err {
        return fs_lock.ra8_fs_set_lock(@ptrCast(lk));
    }
};

const path_buf_cap: usize = 512;

fn copyPathZ(buf: *[path_buf_cap]u8, path: []const u8) Error![*:0]const u8 {
    if (path.len >= path_buf_cap) return error.InvalidSize;
    if (std.mem.indexOfScalar(u8, path, 0) != null) return error.InvalidArg;
    @memcpy(buf[0..path.len], path);
    buf[path.len] = 0;
    return buf[0..path.len :0].ptr;
}

/// Idiomatic Zig volume handle accepting `[]const u8` paths and returning `!T`.
pub const Volume = struct {
    handle: *Mount,

    pub fn mount(backend: *const Backend) Error!Volume {
        var h: ?*Mount = null;
        try fromCode(abi.ra8_fs_mount(backend, &h));
        return .{ .handle = h orelse return error.InvalidState };
    }

    pub fn unmount(self: Volume) Error!void {
        return fromCode(abi.ra8_fs_unmount(self.handle));
    }

    pub fn open(self: Volume, path: []const u8, mode: FsMode) Error!*File {
        var buf: [path_buf_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        var f: ?*File = null;
        try fromCode(abi.ra8_fs_open(self.handle, p, @backingInt(mode), &f));
        return f orelse error.InvalidState;
    }

    pub fn stat(self: Volume, path: []const u8) Error!Stat {
        var buf: [path_buf_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        var st: Stat = .{};
        try fromCode(abi.ra8_fs_stat(self.handle, p, &st));
        return st;
    }

    pub fn mkdir(self: Volume, path: []const u8) Error!void {
        var buf: [path_buf_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        return fromCode(abi.ra8_fs_mkdir(self.handle, p));
    }

    pub fn unlink(self: Volume, path: []const u8) Error!void {
        var buf: [path_buf_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        return fromCode(abi.ra8_fs_unlink(self.handle, p));
    }

    pub fn rename(self: Volume, old_path: []const u8, new_path: []const u8) Error!void {
        var old_buf: [path_buf_cap]u8 = undefined;
        var new_buf: [path_buf_cap]u8 = undefined;
        const old_p = try copyPathZ(&old_buf, old_path);
        const new_p = try copyPathZ(&new_buf, new_path);
        return fromCode(abi.ra8_fs_rename(self.handle, old_p, new_p));
    }

    pub fn freeSpace(self: Volume) Error!Space {
        var sp: Space = .{};
        try fromCode(abi.ra8_fs_free_space(self.handle, &sp));
        return sp;
    }

    pub fn writeFile(self: Volume, path: []const u8, data: []const u8) Error!void {
        if (data.len > std.math.maxInt(u32)) return error.InvalidSize;
        var buf: [path_buf_cap]u8 = undefined;
        const p = try copyPathZ(&buf, path);
        return fromCode(abi.ra8_fs_write_file(self.handle, p, data.ptr, @intCast(data.len)));
    }
};

// Thin C-ABI compat wrappers for external callers until final integration.

pub fn format(backend: *const Backend, opts: ?*const FormatOpts) Err {
    return abi.ra8_fs_format(backend, opts);
}

pub fn mount(backend: *const Backend, out_handle: *?*Mount) Err {
    return abi.ra8_fs_mount(backend, out_handle);
}

pub fn unmount(handle: *anyopaque) Err {
    return abi.ra8_fs_unmount(handle);
}

pub fn open(handle: *anyopaque, path: [*:0]const u8, mode: u8, out_file: *?*File) Err {
    return abi.ra8_fs_open(handle, path, mode, out_file);
}

pub fn close(f: *File) Err {
    return abi.ra8_fs_close(f);
}

pub fn read(f: *File, buf: []u8, got_len: *u32) Err {
    if (buf.len > std.math.maxInt(u32)) return types.ra8_err_invalid_size;
    return abi.ra8_fs_read(f, buf.ptr, @intCast(buf.len), got_len);
}

pub fn write(f: *File, buf: []const u8) Err {
    if (buf.len > std.math.maxInt(u32)) return types.ra8_err_invalid_size;
    return abi.ra8_fs_write(f, buf.ptr, @intCast(buf.len));
}

pub fn writeFile(handle: *anyopaque, path: [*:0]const u8, data: []const u8) Err {
    if (data.len > std.math.maxInt(u32)) return types.ra8_err_invalid_size;
    return abi.ra8_fs_write_file(handle, path, data.ptr, @intCast(data.len));
}

pub fn seek(f: *File, offset_bytes: u64) Err {
    return abi.ra8_fs_seek(f, offset_bytes);
}

pub fn tell(f: *const File, out_offset: *u64) Err {
    return abi.ra8_fs_tell(f, out_offset);
}

pub fn size(f: *const File, out_bytes: *u64) Err {
    return abi.ra8_fs_size(f, out_bytes);
}

pub fn unlink(handle: *const anyopaque, path: [*:0]const u8) Err {
    return abi.ra8_fs_unlink(handle, path);
}

pub fn rename(handle: *const anyopaque, old_path: [*:0]const u8, new_path: [*:0]const u8) Err {
    return abi.ra8_fs_rename(handle, old_path, new_path);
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
    var fmt_cfg = types.FsFormatCfg{
        .type = types.ra8_fs_type_fat12,
        .label = "TESTVOL",
    };
    try std.testing.expectEqual(types.ra8_ok, abi.ra8_fs_format(&be, &fmt_cfg));

    var vol: ?*anyopaque = null;
    try std.testing.expectEqual(types.ra8_ok, abi.ra8_fs_mount(&be, &vol));
    defer _ = abi.ra8_fs_unmount(vol);

    const orig = "precious-original-config-bytes";
    try std.testing.expectEqual(types.ra8_ok, abi.ra8_fs_write_file(vol, "CONFIG.TXT", orig.ptr, orig.len));

    // Attempt an oversized replacement (64 KiB > 32 KiB disk) -> must fail with no_mem
    // AND leave CONFIG.TXT with its original bytes completely intact.
    var huge: [40 * 1024]u8 = @splat(0x5A);
    const rc = abi.ra8_fs_write_file(vol, "CONFIG.TXT", &huge, huge.len);
    try std.testing.expect(rc != types.ra8_ok);

    var fh: ?*anyopaque = null;
    try std.testing.expectEqual(types.ra8_ok, abi.ra8_fs_open(vol, "CONFIG.TXT", types.ra8_fs_mode_read, &fh));
    defer _ = abi.ra8_fs_close(fh);
    var got: [64]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(types.ra8_ok, abi.ra8_fs_read(fh, &got, got.len, &got_len));
    try std.testing.expectEqualStrings(orig, got[0..got_len]);
}

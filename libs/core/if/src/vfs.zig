//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable Zig vtable VFS DI seam (`Vfs`, `FileHandle`, `OpenMode`) using
//! `[]const u8` paths and `!T` error unions with zero heap allocation.

const std = @import("std");
pub const core = @import("internal/root.zig");
pub const err_mod = @import("error.zig");
pub const Error = err_mod.Error;

pub const Stat = core.Stat;
pub const Space = core.Space;
pub const Caps = core.Caps;
pub const DirentValue = core.DirentValue;

pub const OpenMode = enum(u8) {
    read = core.open_read,
    write_truncate = core.open_write_truncate,
    append = core.open_append,
    create_new = core.open_create_new,
};

pub const FileHandle = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ctx: *anyopaque, dst: []u8) Error!usize,
        write: *const fn (ctx: *anyopaque, src: []const u8) Error!usize,
        seek: ?*const fn (ctx: *anyopaque, offset: u64) Error!void = null,
        tell: ?*const fn (ctx: *anyopaque) Error!u64 = null,
        size: ?*const fn (ctx: *anyopaque) Error!u64 = null,
        sync: ?*const fn (ctx: *anyopaque) Error!void = null,
        close: *const fn (ctx: *anyopaque) Error!void,
    };

    pub fn init(pointer: anytype) FileHandle {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("FileHandle.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn readFn(ctx: *anyopaque, dst: []u8) Error!usize {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.read(dst);
            }
            fn writeFn(ctx: *anyopaque, src: []const u8) Error!usize {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.write(src);
            }
            fn seekFn(ctx: *anyopaque, offset: u64) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.seek(offset);
            }
            fn tellFn(ctx: *anyopaque) Error!u64 {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.tell();
            }
            fn sizeFn(ctx: *anyopaque) Error!u64 {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.size();
            }
            fn syncFn(ctx: *anyopaque) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.sync();
            }
            fn closeFn(ctx: *anyopaque) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.close();
            }
            const vtable: VTable = .{
                .read = readFn,
                .write = writeFn,
                .seek = if (@hasDecl(T, "seek")) seekFn else null,
                .tell = if (@hasDecl(T, "tell")) tellFn else null,
                .size = if (@hasDecl(T, "size")) sizeFn else null,
                .sync = if (@hasDecl(T, "sync")) syncFn else null,
                .close = closeFn,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn read(self: FileHandle, dst: []u8) Error!usize {
        return self.vtable.read(self.ptr, dst);
    }

    pub fn write(self: FileHandle, src: []const u8) Error!usize {
        return self.vtable.write(self.ptr, src);
    }

    pub fn seek(self: FileHandle, offset: u64) Error!void {
        const op = self.vtable.seek orelse return error.NotSupported;
        return op(self.ptr, offset);
    }

    pub fn tell(self: FileHandle) Error!u64 {
        const op = self.vtable.tell orelse return error.NotSupported;
        return op(self.ptr);
    }

    pub fn size(self: FileHandle) Error!u64 {
        const op = self.vtable.size orelse return error.NotSupported;
        return op(self.ptr);
    }

    pub fn sync(self: FileHandle) Error!void {
        const op = self.vtable.sync orelse return;
        return op(self.ptr);
    }

    pub fn close(self: FileHandle) Error!void {
        return self.vtable.close(self.ptr);
    }
};

pub const Vfs = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        stat: *const fn (ctx: *anyopaque, path: []const u8) Error!Stat,
        open: *const fn (ctx: *anyopaque, path: []const u8, mode: OpenMode, workspace: []u8) Error!FileHandle,
        mkdir: ?*const fn (ctx: *anyopaque, path: []const u8) Error!void = null,
        unlink: ?*const fn (ctx: *anyopaque, path: []const u8) Error!void = null,
        rmdir: ?*const fn (ctx: *anyopaque, path: []const u8) Error!void = null,
        rename: ?*const fn (ctx: *anyopaque, old_path: []const u8, new_path: []const u8, replace: bool) Error!void = null,
        space: ?*const fn (ctx: *anyopaque) Error!Space = null,
    };

    pub fn init(pointer: anytype) Vfs {
        const Ptr = @TypeOf(pointer);
        const info = @typeInfo(Ptr);
        if (info != .pointer or info.pointer.size != .one) {
            @compileError("Vfs.init expects a single-item pointer");
        }
        const T = info.pointer.child;
        const Impl = struct {
            fn statFn(ctx: *anyopaque, path: []const u8) Error!Stat {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.stat(path);
            }
            fn openFn(ctx: *anyopaque, path: []const u8, mode: OpenMode, workspace: []u8) Error!FileHandle {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.open(path, mode, workspace);
            }
            fn mkdirFn(ctx: *anyopaque, path: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.mkdir(path);
            }
            fn unlinkFn(ctx: *anyopaque, path: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.unlink(path);
            }
            fn rmdirFn(ctx: *anyopaque, path: []const u8) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.rmdir(path);
            }
            fn renameFn(ctx: *anyopaque, old_path: []const u8, new_path: []const u8, replace: bool) Error!void {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.rename(old_path, new_path, replace);
            }
            fn spaceFn(ctx: *anyopaque) Error!Space {
                const self: Ptr = @ptrCast(@alignCast(ctx));
                return self.space();
            }
            const vtable: VTable = .{
                .stat = statFn,
                .open = openFn,
                .mkdir = if (@hasDecl(T, "mkdir")) mkdirFn else null,
                .unlink = if (@hasDecl(T, "unlink")) unlinkFn else null,
                .rmdir = if (@hasDecl(T, "rmdir")) rmdirFn else null,
                .rename = if (@hasDecl(T, "rename")) renameFn else null,
                .space = if (@hasDecl(T, "space")) spaceFn else null,
            };
        };
        return .{
            .ptr = @ptrCast(@constCast(pointer)),
            .vtable = &Impl.vtable,
        };
    }

    pub fn stat(self: Vfs, path: []const u8) Error!Stat {
        return self.vtable.stat(self.ptr, path);
    }

    pub fn open(self: Vfs, path: []const u8, mode: OpenMode, workspace: []u8) Error!FileHandle {
        return self.vtable.open(self.ptr, path, mode, workspace);
    }

    pub fn mkdir(self: Vfs, path: []const u8) Error!void {
        const op = self.vtable.mkdir orelse return error.NotSupported;
        return op(self.ptr, path);
    }

    pub fn unlink(self: Vfs, path: []const u8) Error!void {
        const op = self.vtable.unlink orelse return error.NotSupported;
        return op(self.ptr, path);
    }

    pub fn rmdir(self: Vfs, path: []const u8) Error!void {
        const op = self.vtable.rmdir orelse return error.NotSupported;
        return op(self.ptr, path);
    }

    pub fn rename(self: Vfs, old_path: []const u8, new_path: []const u8, replace: bool) Error!void {
        const op = self.vtable.rename orelse return error.NotSupported;
        return op(self.ptr, old_path, new_path, replace);
    }

    pub fn space(self: Vfs) Error!Space {
        const op = self.vtable.space orelse return error.NotSupported;
        return op(self.ptr);
    }
};

test "Vfs comptime vtable DI seam with []const u8 paths and !T" {
    const testing = std.testing;
    const MemFile = struct {
        data: [32]u8 = @splat(0),
        len: usize = 0,
        pos: usize = 0,
        closed: bool = false,

        pub fn read(self: *@This(), dst: []u8) Error!usize {
            const avail = self.len - self.pos;
            const n = @min(avail, dst.len);
            @memcpy(dst[0..n], self.data[self.pos .. self.pos + n]);
            self.pos += n;
            return n;
        }

        pub fn write(self: *@This(), src: []const u8) Error!usize {
            const avail = self.data.len - self.pos;
            const n = @min(avail, src.len);
            if (n == 0 and src.len > 0) return error.NoMem;
            @memcpy(self.data[self.pos .. self.pos + n], src[0..n]);
            self.pos += n;
            if (self.pos > self.len) self.len = self.pos;
            return n;
        }

        pub fn seek(self: *@This(), offset: u64) Error!void {
            if (offset > self.len) return error.OutOfRange;
            self.pos = @intCast(offset);
        }

        pub fn tell(self: *@This()) Error!u64 {
            return self.pos;
        }

        pub fn size(self: *@This()) Error!u64 {
            return self.len;
        }

        pub fn close(self: *@This()) Error!void {
            self.closed = true;
        }
    };

    const MemVfs = struct {
        file: MemFile = .{},
        exists: bool = false,

        pub fn stat(self: *@This(), path: []const u8) Error!Stat {
            if (!self.exists or !std.mem.eql(u8, path, "/hello.txt")) {
                return error.NotFound;
            }
            return .{
                .size_bytes = self.file.len,
                .node_type = core.node_file,
                .exists = true,
            };
        }

        pub fn open(self: *@This(), path: []const u8, mode: OpenMode, _: []u8) Error!FileHandle {
            if (!std.mem.eql(u8, path, "/hello.txt")) return error.NotFound;
            if (mode == .write_truncate) {
                self.file = .{};
                self.exists = true;
            } else if (!self.exists) {
                return error.NotFound;
            }
            self.file.pos = 0;
            return FileHandle.init(&self.file);
        }
    };

    var mem_vfs: MemVfs = .{};
    const vfs = Vfs.init(&mem_vfs);
    try testing.expectError(error.NotFound, vfs.stat("/hello.txt"));

    var ws: [16]u8 = @splat(0);
    const f = try vfs.open("/hello.txt", .write_truncate, &ws);
    _ = try f.write("zig-vfs");
    try f.seek(0);
    var out: [16]u8 = @splat(0);
    const got = try f.read(&out);
    try testing.expectEqualStrings("zig-vfs", out[0..got]);
    try f.close();

    const st = try vfs.stat("/hello.txt");
    try testing.expect(st.exists);
    try testing.expectEqual(@as(u64, 7), st.size_bytes);
    try testing.expectError(error.NotSupported, vfs.mkdir("/dir"));
}

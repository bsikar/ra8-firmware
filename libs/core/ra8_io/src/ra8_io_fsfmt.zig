//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_fsfmt` (RA8FW-738): the format registry, its
//! register-time contract checks, and the built-in FAT and exFAT formats,
//! whose operations are thin wrappers over the fw_fs facade. Replaces
//! ra8_io_fsfmt, which is deleted. fw_fs is reached as externs with
//! opaque handles, so ra8_io still does not import it.

const io_hooks = @import("io_hooks.zig");
const std = @import("std");
const ns = @import("ra8_io_vfs_namespace.zig");

const tag = "ra8_io_fsfmt";

pub const Format = ns.Format;
pub const Ops = ns.Ops;
pub const Caps = ns.Caps;

const ok = ns.ok;
const err_no_mem = ns.err_no_mem;
const err_invalid_arg = ns.err_invalid_arg;
const err_not_found = ns.err_not_found;
const err_null_ptr = ns.err_null_ptr;

/// ra8_io_fsfmt_max and the per-format name limits (ra8_io_fsfmt).
pub const max_formats: usize = 8;
pub const fat_max_name_utf8: u16 = 741;
pub const exfat_max_name_utf8: u16 = 192;

/// ra8_fs_type_t values (ra8_fs_types).
pub const fs_type_unknown: i32 = 0;
pub const fs_type_fat12: i32 = 12;
pub const fs_type_fat16: i32 = 16;
pub const fs_type_fat32: i32 = 32;
pub const fs_type_exfat: i32 = 64;

/// Mirror of ra8_fs_dir_t: 640 bytes of u64-aligned cursor state plus a guard.
pub const FsDir = extern struct {
    state: [640]u8 align(8) = @splat(0),
    is_open: bool = false,
};

/// Mirror of ra8_fs_dirent_t.
pub const FsDirent = extern struct {
    name: [742]u8 = @splat(0),
    size_bytes: u64 = 0,
    attr: u8 = 0,
};

comptime {
    if (@sizeOf(FsDir) != 648 or @alignOf(FsDir) != 8) @compileError("FsDir layout");
    if (@sizeOf(FsDirent) != ns.dirent_bytes) @compileError("FsDirent size");
    if (@offsetOf(FsDirent, "size_bytes") != 744 or @offsetOf(FsDirent, "attr") != 752) @compileError("FsDirent layout");
}

const H = ?*anyopaque;
const Path = [*:0]const u8;

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_log_emit_error_val(t: [*:0]const u8, m: [*:0]const u8, v: u32) void {
    io_hooks.log.emit_error_val(t, m, v);
}
fn ra8_fs_probe(backend: *const anyopaque, out_type: *i32) u16 {
    return io_hooks.fs.probe(backend, out_type);
}
fn ra8_fs_mount(backend: *const anyopaque, out: *H) u16 {
    return io_hooks.fs.mount(backend, out);
}
fn ra8_fs_unmount(mount: H) u16 {
    return io_hooks.fs.unmount(mount);
}
fn ra8_fs_open(mount: H, path: Path, mode: i32, out: *H) u16 {
    return io_hooks.fs.open(mount, path, mode, out);
}
fn ra8_fs_close(file: H) u16 {
    return io_hooks.fs.close(file);
}
fn ra8_fs_read(file: H, buf: *anyopaque, bytes: u32, out_read: *u32) u16 {
    return io_hooks.fs.read(file, buf, bytes, out_read);
}
fn ra8_fs_write(file: H, buf: *const anyopaque, bytes: u32) u16 {
    return io_hooks.fs.write(file, buf, bytes);
}
fn ra8_fs_seek(file: H, offset: u64) u16 {
    return io_hooks.fs.seek(file, offset);
}
fn ra8_fs_tell(file: ?*const anyopaque, out: *u64) u16 {
    return io_hooks.fs.tell(file, out);
}
fn ra8_fs_size(file: ?*const anyopaque, out: *u64) u16 {
    return io_hooks.fs.size(file, out);
}
fn ra8_fs_stat(mount: H, path: Path, out: *ns.FsStat) u16 {
    return io_hooks.fs.stat(mount, path, @ptrCast(out));
}
fn ra8_fs_dir_open(mount: H, path: Path, dir: *FsDir) u16 {
    return io_hooks.fs.dir_open(mount, path, @ptrCast(dir));
}
fn ra8_fs_dir_next(dir: *FsDir, out: *FsDirent, out_entry: *bool) u16 {
    return io_hooks.fs.dir_next(@ptrCast(dir), @ptrCast(out), out_entry);
}
fn ra8_fs_dir_close(dir: *FsDir) u16 {
    return io_hooks.fs.dir_close(@ptrCast(dir));
}
fn ra8_fs_unlink(mount: H, path: Path) u16 {
    return io_hooks.fs.unlink(mount, path);
}
fn ra8_fs_rename(mount: H, old_path: Path, new_path: Path) u16 {
    return io_hooks.fs.rename(mount, old_path, new_path);
}
fn ra8_fs_mkdir(mount: H, path: Path) u16 {
    return io_hooks.fs.mkdir(mount, path);
}
fn ra8_fs_rmdir(mount: H, path: Path) u16 {
    return io_hooks.fs.rmdir(mount, path);
}
fn ra8_fs_free_space(mount: H, out: *anyopaque) u16 {
    return io_hooks.fs.free_space(mount, out);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

/// RA8_RETURN_ON_ERROR's log: the message, then the code.
fn logged(rc: u16, message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    ra8_log_emit_error_val(tag, "Error", @as(u32, rc));
    return rc;
}

// The built-in operations: each forwards to the fw_fs facade.
fn nativeMount(backend: *const anyopaque, out: *H) u16 {
    var mount: H = null;
    const e = ra8_fs_mount(backend, &mount);
    if (e != ok) return e;
    out.* = mount;
    return ok;
}
fn nativeUnmount(mount: H) u16 {
    return ra8_fs_unmount(mount);
}
fn nativeOpen(mount: H, path: Path, mode: u8, out: *H) u16 {
    var file: H = null;
    const e = ra8_fs_open(mount, path, mode, &file);
    if (e != ok) return e;
    out.* = file;
    return ok;
}
fn nativeClose(file: H) u16 {
    return ra8_fs_close(file);
}
fn nativeRead(file: H, buf: *anyopaque, bytes: u32, out_read: *u32) u16 {
    return ra8_fs_read(file, buf, bytes, out_read);
}
fn nativeWrite(file: H, buf: *const anyopaque, bytes: u32) u16 {
    return ra8_fs_write(file, buf, bytes);
}
fn nativeSeek(file: H, offset: u64) u16 {
    return ra8_fs_seek(file, offset);
}
fn nativeTell(file: ?*const anyopaque, out: *u64) u16 {
    return ra8_fs_tell(file, out);
}
fn nativeSize(file: ?*const anyopaque, out: *u64) u16 {
    return ra8_fs_size(file, out);
}
fn nativeStat(mount: H, path: Path, out: *ns.FsStat) u16 {
    const e = ra8_fs_stat(mount, path, out);
    return e;
}

/// Walk one directory with a stack cursor, closing it whatever happened.
fn nativeListdir(mount: H, path: Path, cb: ns.ListdirCb, cb_ctx: ?*anyopaque) u16 {
    var dir = FsDir{};
    var err = ra8_fs_dir_open(mount, path, &dir);
    while (err == ok) {
        var entry = FsDirent{};
        var present = false;
        err = ra8_fs_dir_next(&dir, &entry, &present);
        if (err != ok or !present) break;
        cb(@ptrCast(&entry.name), entry.attr, entry.size_bytes, cb_ctx);
    }
    if (dir.is_open) {
        const closed = ra8_fs_dir_close(&dir);
        if (err == ok) err = closed;
    }
    return err;
}

fn nativeDirOpen(mount: H, path: Path, state: *anyopaque, state_bytes: u32) u16 {
    if (state_bytes < @sizeOf(FsDir)) return err_no_mem;
    if (!std.mem.isAligned(@intFromPtr(state), @alignOf(FsDir))) return err_invalid_arg;
    const dir: *FsDir = @ptrCast(@alignCast(state));
    dir.* = .{};
    return ra8_fs_dir_open(mount, path, dir);
}
fn nativeDirNext(state: H, out: *anyopaque, out_entry: *bool) u16 {
    const s = state orelse return err_null_ptr;
    if (!std.mem.isAligned(@intFromPtr(s), @alignOf(FsDir))) return err_invalid_arg;
    if (!std.mem.isAligned(@intFromPtr(out), @alignOf(FsDirent))) return err_invalid_arg;
    return ra8_fs_dir_next(@ptrCast(@alignCast(s)), @ptrCast(@alignCast(out)), out_entry);
}
fn nativeDirClose(state: H) u16 {
    const s = state orelse return err_null_ptr;
    if (!std.mem.isAligned(@intFromPtr(s), @alignOf(FsDir))) return err_invalid_arg;
    return ra8_fs_dir_close(@ptrCast(@alignCast(s)));
}
fn nativeUnlink(mount: H, path: Path) u16 {
    return ra8_fs_unlink(mount, path);
}
fn nativeRename(mount: H, old_path: Path, new_path: Path) u16 {
    return ra8_fs_rename(mount, old_path, new_path);
}
fn nativeMkdir(mount: H, path: Path) u16 {
    return ra8_fs_mkdir(mount, path);
}
fn nativeRmdir(mount: H, path: Path) u16 {
    return ra8_fs_rmdir(mount, path);
}
fn nativeFreeSpace(mount: H, out: *anyopaque) u16 {
    return ra8_fs_free_space(mount, out);
}

fn probedType(backend: *const anyopaque) ?i32 {
    var t: i32 = fs_type_unknown;
    if (ra8_fs_probe(backend, &t) != ok) return null;
    return t;
}
fn exfatProbe(backend: *const anyopaque) bool {
    return probedType(backend) == fs_type_exfat;
}
fn fatProbe(backend: *const anyopaque) bool {
    const t = probedType(backend) orelse return false;
    return t == fs_type_fat12 or t == fs_type_fat16 or t == fs_type_fat32;
}

fn nativeOps(comptime probe: *const fn (*const anyopaque) bool) Ops {
    return .{
        .probe = @ptrCast(probe),
        .mount = @ptrCast(&nativeMount),
        .unmount = @ptrCast(&nativeUnmount),
        .open = @ptrCast(&nativeOpen),
        .close = @ptrCast(&nativeClose),
        .read = @ptrCast(&nativeRead),
        .write = @ptrCast(&nativeWrite),
        .seek = @ptrCast(&nativeSeek),
        .tell = @ptrCast(&nativeTell),
        .size = @ptrCast(&nativeSize),
        .stat = &nativeStat,
        .listdir = &nativeListdir,
        .dir_open = &nativeDirOpen,
        .dir_next = &nativeDirNext,
        .dir_close = &nativeDirClose,
        .unlink = &nativeUnlink,
        .rename = &nativeRename,
        .mkdir = &nativeMkdir,
        .rmdir = &nativeRmdir,
        .free_space = @ptrCast(&nativeFreeSpace),
    };
}

fn nativeCaps(max_name_len: u16) Caps {
    return .{
        .directory_workspace_bytes = @sizeOf(FsDir),
        .max_name_len = max_name_len,
        .max_open_directories = 0xFFFF,
        .directory_workspace_align = @alignOf(FsDir),
        .supports_mkdir = true,
        .supports_rmdir = true,
        .supports_streaming_write = true,
        .supports_timestamps = true,
        .supports_free_space = true,
        .supports_dir_cursor = true,
        .unicode_names = true,
    };
}

const fat_ops = nativeOps(&fatProbe);
const exfat_ops = nativeOps(&exfatProbe);
const fmt_fat = Format{ .name = "fat", .caps = nativeCaps(fat_max_name_utf8), .ops = &fat_ops };
const fmt_exfat = Format{ .name = "exfat", .caps = nativeCaps(exfat_max_name_utf8), .ops = &exfat_ops };

var reg: [max_formats]*const Format = undefined;
var count: usize = 0;

fn validateDirCursorCaps(f: *const Format) u16 {
    const a = f.caps.directory_workspace_align;
    if (f.ops.dir_open == null or f.ops.dir_next == null or f.ops.dir_close == null) return err_invalid_arg;
    if (f.caps.directory_workspace_bytes == 0 or f.caps.max_open_directories == 0) return err_invalid_arg;
    if (a == 0 or (a & (a - 1)) != 0) return err_invalid_arg;
    return ok;
}

/// Each advertised capability needs the operation that provides it.
fn validateSingleOpCaps(f: *const Format) u16 {
    const c = f.caps;
    const o = f.ops;
    if (c.supports_streaming_write and o.write == null) return err_invalid_arg;
    if (c.supports_mkdir and o.mkdir == null) return err_invalid_arg;
    if (c.supports_rmdir and o.rmdir == null) return err_invalid_arg;
    if (c.supports_free_space and o.free_space == null) return err_invalid_arg;
    if (c.supports_sync and o.sync == null) return err_invalid_arg;
    if (c.atomic_rename and o.rename == null) return err_invalid_arg;
    return ok;
}

fn validateCaps(f: *const Format) u16 {
    if (f.caps.supports_dir_cursor) {
        const e = validateDirCursorCaps(f);
        if (e != ok) return logged(e, "dir-cursor capability mismatch");
    }
    const e = validateSingleOpCaps(f);
    if (e != ok) return logged(e, "capability mismatch");
    if (f.caps.durable_sync and !f.caps.supports_sync) return err_invalid_arg;
    return ok;
}

fn requireOp(raw: ?*const anyopaque, comptime message: [*:0]const u8) u16 {
    return if (raw == null) nullPtr(message) else ok;
}

fn validateRequiredOps(f: *const Format) u16 {
    const o = f.ops;
    const group1 = [_]u16{
        requireOp(o.probe, "probe must not be nullptr"),
        requireOp(o.mount, "mount must not be nullptr"),
        requireOp(o.unmount, "unmount must not be nullptr"),
        requireOp(o.open, "open must not be nullptr"),
        requireOp(o.close, "close must not be nullptr"),
        requireOp(o.read, "read must not be nullptr"),
    };
    for (group1) |e| if (e != ok) return logged(e, "missing mandatory operation");
    if (o.seek == null) return nullPtr("seek must not be nullptr");
    if (o.tell == null) return nullPtr("tell must not be nullptr");
    if (o.size == null) return nullPtr("size must not be nullptr");
    if (o.stat == null) return nullPtr("stat must not be nullptr");
    if (o.listdir == null) return nullPtr("listdir must not be nullptr");
    return ok;
}

pub fn ra8_io_fsfmt_init() u16 {
    count = 0;
    var e = ra8_io_fsfmt_register(&fmt_exfat);
    if (e != ok) return logged(e, "register exfat");
    e = ra8_io_fsfmt_register(&fmt_fat);
    if (e != ok) return logged(e, "register fat");
    return ok;
}

pub fn ra8_io_fsfmt_register(fmt: ?*const Format) u16 {
    const f = fmt orelse return nullPtr("fmt must not be nullptr");
    if (f.name == null) return nullPtr("fmt->name must not be nullptr");
    if (@intFromPtr(f.ops) == 0) return nullPtr("fmt->ops must not be nullptr");
    var e = validateRequiredOps(f);
    if (e != ok) return logged(e, "missing mandatory operation");
    e = validateCaps(f);
    if (e != ok) return logged(e, "capability mismatch");
    if (count >= max_formats) return err_no_mem;
    reg[count] = f;
    count += 1;
    return ok;
}

pub fn ra8_io_fsfmt_get_builtin(fs_type: i32, out: ?*?*const Format) u16 {
    const o = out orelse return nullPtr("out must not be nullptr");
    if (fs_type == fs_type_exfat) {
        o.* = &fmt_exfat;
        return ok;
    }
    if (fs_type == fs_type_fat12 or fs_type == fs_type_fat16 or fs_type == fs_type_fat32) {
        o.* = &fmt_fat;
        return ok;
    }
    o.* = null;
    return err_invalid_arg;
}

const ProbeFn = *align(1) const fn (*const anyopaque) bool;

pub fn ra8_io_fsfmt_probe(backend: ?*const anyopaque, out: ?*?*const Format) u16 {
    const b = backend orelse return nullPtr("backend must not be nullptr");
    const o = out orelse return nullPtr("out must not be nullptr");
    o.* = null;
    for (reg[0..count]) |f| {
        const probe_raw = f.ops.probe orelse continue;
        const probe: ProbeFn = @ptrCast(probe_raw);
        if (probe(b)) {
            o.* = f;
            return ok;
        }
    }
    return err_not_found;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The format registry (RA8FW-738): built-in registration, the type map,
    // probe order, the register-time contract checks, and the built-in
    // directory wrappers over a stubbed fw_fs.

    const io = @import("test_root.zig");
    const fsfmt = io.fsfmt;
    const ut_ns = io.vfs_namespace;
    const fs = @import("fs_stubs.zig");
    var errors_logged: u32 = 0;
    var backend: [5]usize = @splat(0);

    fn probe_op(_: *const anyopaque) bool {
        return true;
    }
    fn noop_op() u16 {
        return 0;
    }
    fn path_op(_: ?*anyopaque, _: [*:0]const u8) u16 {
        return 0;
    }
    fn stat_op(_: ?*anyopaque, _: [*:0]const u8, _: *ut_ns.FsStat) u16 {
        return 0;
    }
    fn listdir_op(_: ?*anyopaque, _: [*:0]const u8, _: ut_ns.ListdirCb, _: ?*anyopaque) u16 {
        return 0;
    }
    const base_ops = ut_ns.Ops{
        .probe = @ptrCast(&probe_op),
        .mount = @ptrCast(&noop_op),
        .unmount = @ptrCast(&noop_op),
        .open = @ptrCast(&noop_op),
        .close = @ptrCast(&noop_op),
        .read = @ptrCast(&noop_op),
        .seek = @ptrCast(&noop_op),
        .tell = @ptrCast(&noop_op),
        .size = @ptrCast(&noop_op),
        .stat = &stat_op,
        .listdir = &listdir_op,
    };
    const fake = ut_ns.Format{ .name = "fake", .ops = &base_ops };

    var seen: u32 = 0;
    var seen_size: u64 = 0;
    fn count_cb(name: ?[*:0]const u8, attr: u8, size: u64, _: ?*anyopaque) void {
        std.debug.assert(name.?[0] == 'a' and attr == 0x20);
        seen += 1;
        seen_size += size;
    }

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }
    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    fn ut_ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) void {}
    fn reset() !void {
        fs.reset();
        try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_init());
        errors_logged = 0;
    }

    fn builtin(t: i32) !*const ut_ns.Format {
        var out: ?*const ut_ns.Format = null;
        try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_get_builtin(t, &out));
        return out.?;
    }

    test "the type map hands back the shared FAT format and exFAT" {
        installTestHooks();
        const fat = try builtin(fsfmt.fs_type_fat12);
        try std.testing.expectEqual(fat, try builtin(fsfmt.fs_type_fat16));
        try std.testing.expectEqual(fat, try builtin(fsfmt.fs_type_fat32));
        const exfat = try builtin(fsfmt.fs_type_exfat);
        try std.testing.expect(fat != exfat);
        try std.testing.expectEqualStrings("fat", std.mem.span(fat.name.?));
        try std.testing.expectEqual(fsfmt.fat_max_name_utf8, fat.caps.max_name_len);
        try std.testing.expectEqual(fsfmt.exfat_max_name_utf8, exfat.caps.max_name_len);
        try std.testing.expectEqual(@as(u32, 648), exfat.caps.directory_workspace_bytes);
        try std.testing.expectEqual(@as(u8, 8), exfat.caps.directory_workspace_align);
        var out: ?*const ut_ns.Format = null;
        try std.testing.expectEqual(ut_ns.err_invalid_arg, fsfmt.ra8_io_fsfmt_get_builtin(0, &out));
        try std.testing.expectEqual(ut_ns.err_null_ptr, fsfmt.ra8_io_fsfmt_get_builtin(fsfmt.fs_type_exfat, null));
    }

    test "probe asks exFAT, then FAT, then registered formats" {
        installTestHooks();
        try reset();
        var out: ?*const ut_ns.Format = null;
        try std.testing.expectEqual(ut_ns.err_not_found, fsfmt.ra8_io_fsfmt_probe(&backend, &out));
        fs.probe_type = fsfmt.fs_type_exfat;
        try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_probe(&backend, &out));
        try std.testing.expectEqual(try builtin(fsfmt.fs_type_exfat), out.?);
        fs.probe_type = fsfmt.fs_type_fat16;
        try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_probe(&backend, &out));
        try std.testing.expectEqual(try builtin(fsfmt.fs_type_fat16), out.?);
        fs.probe_type = fsfmt.fs_type_unknown;
        try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_register(&fake));
        try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_probe(&backend, &out));
        try std.testing.expectEqual(&fake, out.?);
        try std.testing.expectEqual(ut_ns.err_null_ptr, fsfmt.ra8_io_fsfmt_probe(null, &out));
        try std.testing.expectEqual(ut_ns.err_null_ptr, fsfmt.ra8_io_fsfmt_probe(&backend, null));
    }

    test "the registry holds eight formats" {
        installTestHooks();
        try reset();
        for (2..fsfmt.max_formats) |_| try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_register(&fake));
        try std.testing.expectEqual(ut_ns.err_no_mem, fsfmt.ra8_io_fsfmt_register(&fake));
    }

    fn expectRefused(rc: u16, f: ut_ns.Format) !void {
        try reset();
        try std.testing.expectEqual(rc, fsfmt.ra8_io_fsfmt_register(&f));
        try std.testing.expect(errors_logged > 0 or rc == ut_ns.err_invalid_arg);
    }

    test "register refuses missing operations and capability mismatches" {
        installTestHooks();
        try expectRefused(ut_ns.err_null_ptr, .{ .ops = &base_ops });
        var ops = base_ops;
        ops.probe = null;
        try expectRefused(ut_ns.err_null_ptr, .{ .name = "x", .ops = &ops });
        ops = base_ops;
        ops.listdir = null;
        try expectRefused(ut_ns.err_null_ptr, .{ .name = "x", .ops = &ops });
        try expectRefused(ut_ns.err_invalid_arg, .{ .name = "x", .ops = &base_ops, .caps = .{ .supports_streaming_write = true } });
        try expectRefused(ut_ns.err_invalid_arg, .{ .name = "x", .ops = &base_ops, .caps = .{ .supports_mkdir = true } });
        try expectRefused(ut_ns.err_invalid_arg, .{ .name = "x", .ops = &base_ops, .caps = .{ .atomic_rename = true } });
        try expectRefused(ut_ns.err_invalid_arg, .{ .name = "x", .ops = &base_ops, .caps = .{ .supports_dir_cursor = true } });
        ops = base_ops;
        ops.sync = @ptrCast(&noop_op);
        try expectRefused(ut_ns.err_invalid_arg, .{ .name = "x", .ops = &ops, .caps = .{ .durable_sync = true } });
        try reset();
        try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_register(&.{ .name = "x", .ops = &ops, .caps = .{ .supports_sync = true, .durable_sync = true } }));
        try std.testing.expectEqual(ut_ns.err_null_ptr, fsfmt.ra8_io_fsfmt_register(null));
    }

    test "a directory cursor needs a power-of-two workspace alignment" {
        installTestHooks();
        var ops = base_ops;
        ops.dir_open = (try builtin(fsfmt.fs_type_exfat)).ops.dir_open;
        ops.dir_next = (try builtin(fsfmt.fs_type_exfat)).ops.dir_next;
        ops.dir_close = (try builtin(fsfmt.fs_type_exfat)).ops.dir_close;
        const caps = ut_ns.Caps{ .supports_dir_cursor = true, .directory_workspace_bytes = 64, .max_open_directories = 1, .directory_workspace_align = 3 };
        try expectRefused(ut_ns.err_invalid_arg, .{ .name = "x", .ops = &ops, .caps = caps });
        var good = caps;
        good.directory_workspace_align = 4;
        try reset();
        try std.testing.expectEqual(ut_ns.ok, fsfmt.ra8_io_fsfmt_register(&.{ .name = "x", .ops = &ops, .caps = good }));
    }

    test "the built-in listdir walks every entry and closes the cursor" {
        installTestHooks();
        try reset();
        const ops = (try builtin(fsfmt.fs_type_fat32)).ops;
        fs.dir_entries = 3;
        seen = 0;
        seen_size = 0;
        try std.testing.expectEqual(ut_ns.ok, ops.listdir.?(null, "/", &count_cb, null));
        try std.testing.expectEqual(@as(u32, 3), seen);
        try std.testing.expectEqual(@as(u64, 21), seen_size);
        try std.testing.expectEqual(@as(u32, 1), fs.dir_closes);
    }

    test "the built-in dir_open needs room for a whole cursor" {
        installTestHooks();
        try reset();
        const ops = (try builtin(fsfmt.fs_type_exfat)).ops;
        var state: fsfmt.FsDir = .{};
        try std.testing.expectEqual(ut_ns.err_no_mem, ops.dir_open.?(null, "/", &state, 64));
        try std.testing.expectEqual(ut_ns.ok, ops.dir_open.?(null, "/", &state, @sizeOf(fsfmt.FsDir)));
        try std.testing.expect(state.is_open);
        try std.testing.expectEqual(ut_ns.ok, ops.dir_close.?(&state));
        try std.testing.expect(!state.is_open);
        var mount: ?*anyopaque = null;
        const mount_fn: *align(1) const fn (*const anyopaque, *?*anyopaque) u16 = @ptrCast(ops.mount.?);
        try std.testing.expectEqual(ut_ns.err_not_supported, mount_fn(&backend, &mount));
    }

    comptime {
        _ = @import("fs_stubs.zig");
        _ = @import("fs_stubs.zig").Exports;
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
        io.hooks.log.emit_error_val = ut_ra8_log_emit_error_val;
    }
};

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI of the path-namespace half of `ra8_io` (RA8FW-721): unlink,
//! same-mount rename, stat, listdir, bounded directory cursors, mkdir and
//! rmdir. Each call resolves "name:sub" to a mount slot, checks the format's
//! advertised capability, then dispatches to that format's ops table. A
//! rename across two mounts is refused, since this facade does no
//! cross-format copy. Replaces ra8_io_vfs_namespace, which is deleted; the
//! mount table and its resolve/split/find/streq helpers live in
//! ra8_io_vfs.zig and are reached as externs.

const io_hooks = @import("io_hooks.zig");
const io_vfs = @import("ra8_io_vfs.zig");

const tag = "ra8_io_vfs_namespace";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_no_mem: u16 = 0x102;
pub const err_invalid_arg: u16 = 0x103;
pub const err_invalid_state: u16 = 0x104;
pub const err_not_found: u16 = 0x106;
pub const err_not_supported: u16 = 0x107;
pub const err_busy: u16 = 0x109;
pub const err_null_ptr: u16 = 0x504;

/// ra8_io_vfs_name_max (ra8_io_vfs): mount name bytes incl NUL.
pub const name_max: usize = 16;
/// sizeof(ra8_fs_dirent_t); this unit only zeroes it.
pub const dirent_bytes: usize = 760;

/// Mirror of ra8_io_fsfmt_caps_t.
pub const Caps = extern struct {
    directory_workspace_bytes: u32 = 0,
    max_name_len: u16 = 0,
    max_open_directories: u16 = 0,
    directory_workspace_align: u8 = 0,
    read_only: bool = false,
    supports_mkdir: bool = false,
    supports_rmdir: bool = false,
    supports_streaming_write: bool = false,
    supports_timestamps: bool = false,
    supports_free_space: bool = false,
    supports_dir_cursor: bool = false,
    supports_sync: bool = false,
    atomic_rename: bool = false,
    durable_sync: bool = false,
    unicode_names: bool = false,
    case_sensitive: bool = false,
};

/// Mirror of ra8_fs_timestamp_t: a civil datetime plus two validity flags.
pub const Timestamp = extern struct {
    year: u16 = 0,
    utc_offset_min: i16 = 0,
    fields: [6]u8 = @splat(0),
    valid: bool = false,
    utc_offset_valid: bool = false,
};

/// Mirror of ra8_fs_stat_t (fields this unit reads, padded to full size).
pub const FsStat = extern struct {
    size_bytes: u64 = 0,
    first_cluster: u32 = 0,
    created: Timestamp = .{},
    modified: Timestamp = .{},
    accessed: Timestamp = .{},
    attr: u8 = 0,
    is_directory: bool = false,
};

/// Mirror of ra8_io_vfs_stat_t.
pub const VfsStat = extern struct {
    size_bytes: u64 = 0,
    created: Timestamp = .{},
    modified: Timestamp = .{},
    accessed: Timestamp = .{},
    attr: u8 = 0,
    is_directory: bool = false,
    exists: bool = false,
};

pub const ListdirCb = *const fn (?[*:0]const u8, u8, u64, ?*anyopaque) void;
const Opaque = ?*const anyopaque;
pub const StatFn = *const fn (?*anyopaque, [*:0]const u8, *FsStat) u16;
pub const ListdirFn = *const fn (?*anyopaque, [*:0]const u8, ListdirCb, ?*anyopaque) u16;
pub const DirOpenFn = *const fn (?*anyopaque, [*:0]const u8, *anyopaque, u32) u16;
pub const DirNextFn = *const fn (?*anyopaque, *anyopaque, *bool) u16;
pub const DirCloseFn = *const fn (?*anyopaque) u16;
pub const PathFn = *const fn (?*anyopaque, [*:0]const u8) u16;
pub const RenameFn = *const fn (?*anyopaque, [*:0]const u8, [*:0]const u8) u16;

/// Mirror of ra8_io_fsfmt_ops_t, in header order.
pub const Ops = extern struct {
    probe: Opaque = null,
    mount: Opaque = null,
    unmount: Opaque = null,
    open: Opaque = null,
    close: Opaque = null,
    read: Opaque = null,
    write: Opaque = null,
    seek: Opaque = null,
    tell: Opaque = null,
    size: Opaque = null,
    sync: Opaque = null,
    stat: ?StatFn = null,
    listdir: ?ListdirFn = null,
    dir_open: ?DirOpenFn = null,
    dir_next: ?DirNextFn = null,
    dir_close: ?DirCloseFn = null,
    unlink: ?PathFn = null,
    rename: ?RenameFn = null,
    mkdir: ?PathFn = null,
    rmdir: ?PathFn = null,
    free_space: Opaque = null,
};

/// Mirror of ra8_io_fsfmt_t.
pub const Format = extern struct {
    name: ?[*:0]const u8 = null,
    caps: Caps = .{},
    ops: *const Ops,
};

/// Mirror of vfs_slot_t (ra8_io_vfs_internal). A free slot in the zeroed
/// table holds a NULL format, so the pointer is optional here as it is in C.
pub const Slot = extern struct {
    name: [name_max]u8 = @splat(0),
    format: ?*const Format = null,
    mount_ctx: ?*anyopaque = null,
    owned: bool = false,
    native: bool = false,
    in_use: bool = false,
};

/// Mirror of ra8_io_vfs_dir_t.
pub const Dir = extern struct {
    format: ?*const Format = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

comptime {
    if (@sizeOf(Caps) != 24 or @offsetOf(Caps, "supports_dir_cursor") != 15) @compileError("Caps layout");
    if (@sizeOf(Timestamp) != 12 or @sizeOf(FsStat) != 56 or @offsetOf(FsStat, "attr") != 48) @compileError("FsStat layout");
    if (@sizeOf(VfsStat) != 48 or @offsetOf(VfsStat, "exists") != 46) @compileError("VfsStat layout");
    const p = @sizeOf(usize);
    if (@offsetOf(Format, "caps") != p or @offsetOf(Format, "ops") != p + 24) @compileError("Format layout");
    if (@offsetOf(Ops, "stat") != 11 * p or @offsetOf(Ops, "unlink") != 16 * p) @compileError("Ops layout");
    if (@offsetOf(Slot, "mount_ctx") != 16 + p or @offsetOf(Slot, "in_use") != 18 + 2 * p) @compileError("Slot layout");
    if (@offsetOf(Dir, "is_open") != 2 * p + 4) @compileError("Dir layout");
}

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_log_emit_error_val(t: [*:0]const u8, m: [*:0]const u8, v: u32) void {
    io_hooks.log.emit_error_val(t, m, v);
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

/// A resolved path: the mount slot and the sub-path inside it.
const Target = struct { slot: *Slot, sub: [*:0]const u8 };

/// Resolve, logging like RA8_RETURN_ON_ERROR when `log` is set.
fn resolve(path: [*:0]const u8, out: *Target, log: bool) u16 {
    var slot: ?*Slot = null;
    var sub: ?[*:0]const u8 = null;
    const rc = io_vfs.vfsResolve(path, &slot, null, &sub);
    if (rc != ok) return if (log) logged(rc, "resolve") else rc;
    const resolved_slot = slot orelse return err_invalid_state;
    const resolved_sub = sub orelse return err_invalid_state;
    out.* = .{ .slot = resolved_slot, .sub = resolved_sub };
    return ok;
}

/// Shared path for unlink/mkdir/rmdir: refuse read-only mounts, a missing
/// capability, or a missing op, then dispatch.
fn mutatePath(path: ?[*:0]const u8, comptime op: []const u8, comptime cap: ?[]const u8) u16 {
    const p = path orelse return nullPtr("path must not be nullptr");
    var t: Target = undefined;
    const rc = resolve(p, &t, true);
    if (rc != ok) return rc;
    const fmt = t.slot.format orelse return err_invalid_state;
    if (fmt.caps.read_only) return err_not_supported;
    if (cap) |c| if (!@field(fmt.caps, c)) return err_not_supported;
    const f = @field(fmt.ops.*, op) orelse return err_not_supported;
    return f(t.slot.mount_ctx, t.sub);
}

pub fn ra8_io_vfs_unlink(path: ?[*:0]const u8) u16 {
    return mutatePath(path, "unlink", null);
}

pub fn ra8_io_vfs_mkdir(path: ?[*:0]const u8) u16 {
    return mutatePath(path, "mkdir", "supports_mkdir");
}

pub fn ra8_io_vfs_rmdir(path: ?[*:0]const u8) u16 {
    return mutatePath(path, "rmdir", "supports_rmdir");
}

pub fn ra8_io_vfs_rename(old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) u16 {
    const old = old_path orelse return nullPtr("old_path must not be nullptr");
    const new = new_path orelse return nullPtr("new_path must not be nullptr");
    var old_name: [name_max]u8 = undefined;
    var new_name: [name_max]u8 = undefined;
    var old_sub: ?[*:0]const u8 = null;
    var new_sub: ?[*:0]const u8 = null;
    var rc = io_vfs.vfsSplit(old, &old_name, &old_sub);
    if (rc != ok) return logged(rc, "old path");
    rc = io_vfs.vfsSplit(new, &new_name, &new_sub);
    if (rc != ok) return logged(rc, "new path");
    const old_z: [*:0]const u8 = @ptrCast(&old_name);
    if (!io_vfs.vfsStreq(old_z, @ptrCast(&new_name))) return err_invalid_arg;
    const slot = io_vfs.vfsFind(old_z, null) orelse return err_not_found;
    const fmt = slot.format orelse return err_invalid_state;
    if (fmt.caps.read_only) return err_not_supported;
    const f = fmt.ops.rename orelse return err_not_supported;
    const osub = old_sub orelse return err_invalid_state;
    const nsub = new_sub orelse return err_invalid_state;
    return f(slot.mount_ctx, osub, nsub);
}

pub fn ra8_io_vfs_stat(path: ?[*:0]const u8, out: ?*VfsStat) u16 {
    const p = path orelse return nullPtr("path must not be nullptr");
    const o = out orelse return nullPtr("out must not be nullptr");
    o.* = .{};
    var t: Target = undefined;
    const rc = resolve(p, &t, true);
    if (rc != ok) return rc;
    const fmt = t.slot.format orelse return err_invalid_state;
    const stat_fn = fmt.ops.stat orelse return err_not_supported;
    var st: FsStat = .{};
    const e = stat_fn(t.slot.mount_ctx, t.sub, &st);
    if (e == err_not_found) return ok;
    if (e != ok) return e;
    o.* = .{
        .size_bytes = st.size_bytes,
        .created = st.created,
        .modified = st.modified,
        .accessed = st.accessed,
        .attr = st.attr,
        .is_directory = st.is_directory,
        .exists = true,
    };
    return ok;
}

pub fn ra8_io_vfs_listdir(path: ?[*:0]const u8, cb: ?ListdirCb, ctx: ?*anyopaque) u16 {
    const p = path orelse return nullPtr("path must not be nullptr");
    const callback = cb orelse return nullPtr("cb must not be nullptr");
    var t: Target = undefined;
    const rc = resolve(p, &t, true);
    if (rc != ok) return rc;
    const fmt = t.slot.format orelse return err_invalid_state;
    const listdir_fn = fmt.ops.listdir orelse return err_not_supported;
    return listdir_fn(t.slot.mount_ctx, t.sub, callback, ctx);
}

pub fn ra8_io_vfs_dir_requirements(
    path: ?[*:0]const u8,
    out_bytes: ?*u32,
    out_align: ?*u8,
    out_max_open: ?*u16,
) u16 {
    const p = path orelse return err_null_ptr;
    const bytes = out_bytes orelse return err_null_ptr;
    const alignment = out_align orelse return err_null_ptr;
    const max_open = out_max_open orelse return err_null_ptr;
    bytes.* = 0;
    alignment.* = 0;
    max_open.* = 0;
    var t: Target = undefined;
    const rc = resolve(p, &t, false);
    if (rc != ok) return rc;
    const fmt = t.slot.format orelse return err_invalid_state;
    const caps = &fmt.caps;
    if (!caps.supports_dir_cursor) return err_not_supported;
    bytes.* = caps.directory_workspace_bytes;
    alignment.* = caps.directory_workspace_align;
    max_open.* = caps.max_open_directories;
    return ok;
}

pub fn ra8_io_vfs_dir_open(
    path: ?[*:0]const u8,
    directory: ?*Dir,
    workspace: ?*anyopaque,
    workspace_bytes: u32,
) u16 {
    const p = path orelse return err_null_ptr;
    const dir = directory orelse return err_null_ptr;
    const ws = workspace orelse return err_null_ptr;
    if (dir.is_open) return err_busy;
    var t: Target = undefined;
    const rc = resolve(p, &t, false);
    if (rc != ok) return rc;
    const fmt = t.slot.format orelse return err_invalid_state;
    if (!fmt.caps.supports_dir_cursor) return err_not_supported;
    if (workspace_bytes < fmt.caps.directory_workspace_bytes) return err_no_mem;
    // An align of 0 imposes nothing (the C modulo by 0 is UDIV's 0 on the M85).
    const want: usize = fmt.caps.directory_workspace_align;
    if (want != 0 and @intFromPtr(ws) % want != 0) return err_invalid_arg;
    const open_fn = fmt.ops.dir_open orelse return err_not_supported;
    const opened = open_fn(t.slot.mount_ctx, t.sub, ws, workspace_bytes);
    if (opened != ok) return opened;
    dir.* = .{ .format = fmt, .state = ws, .state_bytes = workspace_bytes, .is_open = true };
    return ok;
}

pub fn ra8_io_vfs_dir_next(directory: ?*Dir, out: ?*anyopaque, out_entry: ?*bool) u16 {
    const dir = directory orelse return err_null_ptr;
    const o = out orelse return err_null_ptr;
    const entry = out_entry orelse return err_null_ptr;
    const fmt = dir.format orelse return err_invalid_state;
    if (!dir.is_open) return err_invalid_state;
    @memset(@as([*]u8, @ptrCast(o))[0..dirent_bytes], 0);
    entry.* = false;
    const next_fn = fmt.ops.dir_next orelse return err_not_supported;
    return next_fn(dir.state, o, entry);
}

pub fn ra8_io_vfs_dir_close(directory: ?*Dir) u16 {
    const dir = directory orelse return err_null_ptr;
    const fmt = dir.format orelse return err_invalid_state;
    if (!dir.is_open) return err_invalid_state;
    const close_fn = fmt.ops.dir_close orelse {
        dir.* = .{};
        return err_not_supported;
    };
    const closed = close_fn(dir.state);
    dir.* = .{};
    return closed;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The VFS path-namespace calls (RA8FW-721) against a fake mount table and a
    // fake format: null guards, resolve failures, read-only and capability
    // refusals, same-mount rename, stat translation, and the directory cursor
    // lifecycle.

    const std = @import("std");
    const io = @import("test_root.zig");
    const ns = io.vfs_namespace;
    const Stream = io.log.Stream;
    const Iface = io.stream_ram.Iface;

    var errors_logged: u32 = 0;
    var calls: u32 = 0;
    var last_sub: [32]u8 = undefined;
    var last_new: [32]u8 = undefined;
    var stat_rc: u16 = 0;
    var fake_ctx: u8 = 0;

    fn remember(dst: *[32]u8, s: [*:0]const u8) void {
        const n = std.mem.len(s);
        @memset(dst, 0);
        @memcpy(dst[0..n], s[0..n]);
    }
    fn path_op(ctx: ?*anyopaque, sub: [*:0]const u8) u16 {
        std.debug.assert(ctx == @as(?*anyopaque, &fake_ctx));
        calls += 1;
        remember(&last_sub, sub);
        return 0;
    }
    fn rename_op(_: ?*anyopaque, old: [*:0]const u8, new: [*:0]const u8) u16 {
        calls += 1;
        remember(&last_sub, old);
        remember(&last_new, new);
        return 0;
    }
    fn stat_op(_: ?*anyopaque, sub: [*:0]const u8, out: *ns.FsStat) u16 {
        remember(&last_sub, sub);
        if (stat_rc != 0) return stat_rc;
        out.size_bytes = 1234;
        out.first_cluster = 7;
        out.modified = .{ .year = 2026, .valid = true };
        out.attr = 0x20;
        out.is_directory = false;
        return 0;
    }
    fn listdir_op(_: ?*anyopaque, _: [*:0]const u8, cb: ns.ListdirCb, ctx: ?*anyopaque) u16 {
        cb("a.txt", 0x20, 5, ctx);
        return 0;
    }
    fn dir_open_op(_: ?*anyopaque, _: [*:0]const u8, _: *anyopaque, _: u32) u16 {
        calls += 1;
        return 0;
    }
    fn dir_next_op(_: ?*anyopaque, out: *anyopaque, entry: *bool) u16 {
        @as([*]u8, @ptrCast(out))[0] = 'x';
        entry.* = true;
        return 0;
    }
    fn dir_close_op(_: ?*anyopaque) u16 {
        calls += 1;
        return 0;
    }

    const full_ops = ns.Ops{
        .probe = @ptrCast(&probe_op),
        .open = @ptrCast(&noop_op),
        .close = @ptrCast(&noop_op),
        .read = @ptrCast(&noop_op),
        .seek = @ptrCast(&noop_op),
        .tell = @ptrCast(&noop_op),
        .size = @ptrCast(&noop_op),
        .mount = @ptrCast(&mount_op),
        .unmount = @ptrCast(&unmount_op),
        .stat = &stat_op,
        .listdir = &listdir_op,
        .dir_open = &dir_open_op,
        .dir_next = &dir_next_op,
        .dir_close = &dir_close_op,
        .unlink = &path_op,
        .rename = &rename_op,
        .mkdir = &path_op,
        .rmdir = &path_op,
    };
    const bare_ops = ns.Ops{
        .mount = @ptrCast(&mount_op),
        .unmount = @ptrCast(&unmount_op),
        .stat = &stat_op,
        .listdir = &listdir_op,
    };
    const rw_caps = ns.Caps{
        .supports_mkdir = true,
        .supports_rmdir = true,
        .supports_dir_cursor = true,
        .directory_workspace_bytes = 64,
        .directory_workspace_align = 8,
        .max_open_directories = 2,
    };
    var format = ns.Format{ .name = "fake", .caps = rw_caps, .ops = &full_ops };

    /// The real mount table holds one mount, "sd", mounted through these fakes.
    fn mount_op(_: *const anyopaque, out: *?*anyopaque) u16 {
        out.* = &fake_ctx;
        return 0;
    }
    fn unmount_op(_: ?*anyopaque) u16 {
        return 0;
    }
    fn probe_op(_: *const anyopaque) bool {
        return true;
    }
    fn noop_op() u16 {
        return 0;
    }
    var backend: [5]usize = @splat(0);

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }
    fn resetFakes() void {
        errors_logged = 0;
        calls = 0;
        stat_rc = 0;
        format = .{ .name = "fake", .caps = rw_caps, .ops = &full_ops };
        std.debug.assert(io.vfs.ra8_io_vfs_init() == 0);
        std.debug.assert(io.fsfmt.ra8_io_fsfmt_init() == 0);
        std.debug.assert(io.fsfmt.ra8_io_fsfmt_register(&format) == 0);
        std.debug.assert(io.vfs.ra8_io_vfs_mount_auto("sd", &backend) == 0);
        errors_logged = 0;
    }
    fn lastSub() []const u8 {
        return std.mem.sliceTo(&last_sub, 0);
    }

    test "path mutations dispatch the sub-path and log null paths" {
        installTestHooks();
        resetFakes();
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_unlink("sd:/a.txt"));
        try std.testing.expectEqualStrings("/a.txt", lastSub());
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_mkdir("sd:/d"));
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_rmdir("sd:/d"));
        try std.testing.expectEqual(@as(u32, 3), calls);
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_unlink(null));
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_mkdir(null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    test "a resolve failure is returned and logged with its code" {
        installTestHooks();
        resetFakes();
        try std.testing.expectEqual(@as(u16, 0x106), ns.ra8_io_vfs_rmdir("zz:/d"));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "read-only mounts, missing capabilities and missing ops are refused" {
        installTestHooks();
        resetFakes();
        format.caps.read_only = true;
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_unlink("sd:/a"));
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_rename("sd:/a", "sd:/b"));
        format.caps = .{};
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_mkdir("sd:/d"));
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_rmdir("sd:/d"));
        format = .{ .name = "fake", .caps = rw_caps, .ops = &bare_ops };
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_unlink("sd:/a"));
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_mkdir("sd:/d"));
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_rename("sd:/a", "sd:/b"));
        try std.testing.expectEqual(@as(u32, 0), calls);
    }

    test "rename stays inside one mount" {
        installTestHooks();
        resetFakes();
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_rename("sd:/a", "sd:/b"));
        try std.testing.expectEqualStrings("/a", lastSub());
        try std.testing.expectEqualStrings("/b", std.mem.sliceTo(&last_new, 0));
        try std.testing.expectEqual(ns.err_invalid_arg, ns.ra8_io_vfs_rename("sd:/a", "fl:/b"));
        try std.testing.expectEqual(ns.err_not_found, ns.ra8_io_vfs_rename("fl:/a", "fl:/b"));
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_rename(null, "sd:/b"));
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_rename("sd:/a", null));
        try std.testing.expectEqual(@as(u16, 0x103), ns.ra8_io_vfs_rename("sd", "sd:/b"));
        try std.testing.expectEqual(@as(u32, 1), calls);
    }

    test "stat copies the entry and reports a missing one as not existing" {
        installTestHooks();
        resetFakes();
        var st: ns.VfsStat = .{ .exists = true, .size_bytes = 9 };
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_stat("sd:/a.txt", &st));
        try std.testing.expect(st.exists);
        try std.testing.expectEqual(@as(u64, 1234), st.size_bytes);
        try std.testing.expectEqual(@as(u16, 2026), st.modified.year);
        try std.testing.expect(st.modified.valid);
        try std.testing.expectEqual(@as(u8, 0x20), st.attr);
        stat_rc = ns.err_not_found;
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_stat("sd:/gone", &st));
        try std.testing.expect(!st.exists);
        try std.testing.expectEqual(@as(u64, 0), st.size_bytes);
        stat_rc = 0x401;
        try std.testing.expectEqual(@as(u16, 0x401), ns.ra8_io_vfs_stat("sd:/a", &st));
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_stat("sd:/a", null));
    }

    var listed: u32 = 0;
    fn onEntry(_: ?[*:0]const u8, _: u8, size: u64, ctx: ?*anyopaque) void {
        std.debug.assert(ctx == @as(?*anyopaque, &listed));
        listed += @intCast(size);
    }

    test "listdir hands the callback through" {
        installTestHooks();
        resetFakes();
        listed = 0;
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_listdir("sd:/", &onEntry, &listed));
        try std.testing.expectEqual(@as(u32, 5), listed);
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_listdir("sd:/", null, null));
    }

    test "dir requirements report the format's cursor needs" {
        installTestHooks();
        resetFakes();
        var bytes: u32 = 1;
        var alignment: u8 = 1;
        var max_open: u16 = 1;
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_dir_requirements("sd:/", &bytes, &alignment, &max_open));
        try std.testing.expectEqual(@as(u32, 64), bytes);
        try std.testing.expectEqual(@as(u8, 8), alignment);
        try std.testing.expectEqual(@as(u16, 2), max_open);
        format.caps.supports_dir_cursor = false;
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_dir_requirements("sd:/", &bytes, &alignment, &max_open));
        try std.testing.expectEqual(@as(u32, 0), bytes);
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_dir_requirements("sd:/", null, &alignment, &max_open));
        try std.testing.expectEqual(@as(u16, 0x106), ns.ra8_io_vfs_dir_requirements("zz:/", &bytes, &alignment, &max_open));
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "a directory cursor opens, steps and closes" {
        installTestHooks();
        resetFakes();
        var ws: [64]u8 align(8) = undefined;
        var dir: ns.Dir = .{};
        var entry: [ns.dirent_bytes]u8 align(8) = undefined;
        var got = false;
        try std.testing.expectEqual(ns.err_invalid_state, ns.ra8_io_vfs_dir_next(&dir, &entry, &got));
        try std.testing.expectEqual(ns.err_no_mem, ns.ra8_io_vfs_dir_open("sd:/", &dir, &ws, 63));
        try std.testing.expectEqual(ns.err_invalid_arg, ns.ra8_io_vfs_dir_open("sd:/", &dir, @ptrCast(&ws[1]), 64));
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_dir_open("sd:/", &dir, &ws, 64));
        try std.testing.expect(dir.is_open);
        try std.testing.expectEqual(@as(?*const ns.Format, &format), dir.format);
        try std.testing.expectEqual(ns.err_busy, ns.ra8_io_vfs_dir_open("sd:/", &dir, &ws, 64));
        @memset(&entry, 0xAA);
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_dir_next(&dir, &entry, &got));
        try std.testing.expect(got);
        try std.testing.expectEqual(@as(u8, 'x'), entry[0]);
        try std.testing.expectEqual(@as(u8, 0), entry[ns.dirent_bytes - 1]);
        try std.testing.expectEqual(ns.ok, ns.ra8_io_vfs_dir_close(&dir));
        try std.testing.expect(!dir.is_open);
        try std.testing.expectEqual(ns.err_invalid_state, ns.ra8_io_vfs_dir_close(&dir));
        try std.testing.expectEqual(@as(u32, 2), calls);
        format.caps.supports_dir_cursor = false;
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_dir_open("sd:/", &dir, &ws, 64));
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_dir_open("sd:/", &dir, null, 64));
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_dir_next(&dir, null, &got));
        try std.testing.expectEqual(ns.err_null_ptr, ns.ra8_io_vfs_dir_close(null));
    }

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    fn ut_ra8_log_emit_error_val(_: [*:0]const u8, _: [*:0]const u8, _: u32) void {}
    test "vfs namespace returns err_not_supported instead of trapping when optional ops are null" {
        installTestHooks();
        resetFakes();
        const empty_ops = ns.Ops{
            .probe = @ptrCast(&probe_op),
            .mount = @ptrCast(&mount_op),
            .unmount = @ptrCast(&unmount_op),
        };
        format = .{ .name = "fake", .caps = rw_caps, .ops = &empty_ops };

        var st_out: ns.VfsStat = .{};
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_stat("sd:/a", &st_out));
        const noop_cb = struct {
            fn cb(_: ?[*:0]const u8, _: u8, _: u64, _: ?*anyopaque) void {}
        }.cb;
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_listdir("sd:/", noop_cb, null));

        var dir: ns.Dir = .{};
        var ws: [64]u8 align(8) = @splat(0);
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_dir_open("sd:/", &dir, &ws, ws.len));
        try std.testing.expect(!dir.is_open);

        // Manually synthesize an open Dir backed by null dir_next / dir_close ops.
        dir = .{ .format = &format, .state = &ws, .state_bytes = ws.len, .is_open = true };
        var dirent_buf: [ns.dirent_bytes]u8 = @splat(0xAA);
        var has_entry = true;
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_dir_next(&dir, &dirent_buf, &has_entry));
        try std.testing.expect(!has_entry);
        try std.testing.expectEqual(ns.err_not_supported, ns.ra8_io_vfs_dir_close(&dir));
        try std.testing.expect(!dir.is_open);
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

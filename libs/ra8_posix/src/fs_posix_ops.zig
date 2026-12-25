//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Confined POSIX filesystem namespace and transaction operations

const builtin = @import("builtin");
const std = @import("std");
const common = @import("fs_posix_common.zig");
const stream = @import("fs_posix_stream.zig");
const t = common.t;
const sys = common.sys;

const k_posix_directory_budget_overhead: u16 = 3;

fn componentCopy(start: [*]const u8, length: u16, out: [*]u8) t.ra8_err_t {
    if (length == 0 or length >= t.k_posix_component_cap) return t.k_ra8_err_invalid_size;
    @memcpy(out[0..length], start[0..length]);
    out[length] = 0;
    return t.k_ra8_ok;
}

fn intermediateCheck(
    parent_fd: c_int,
    component: [*:0]const u8,
    out_alias: *t.posix_root_alias_t,
) t.ra8_err_t {
    out_alias.* = t.k_posix_root_alias_none;
    var meta: sys.StatMeta = .{};
    const err_no = sys.statAtNoFollow(parent_fd, component, &meta);
    if (err_no != 0) return common.mapErrno(err_no);
    if (common.isLnk(meta.mode)) {
        if (comptime builtin.os.tag.isDarwin()) {
            return common.rootAliasVerify(parent_fd, component, out_alias);
        }
        return t.k_ra8_err_access_denied;
    }
    if (!common.isDir(meta.mode)) return t.k_ra8_err_not_found;
    return t.k_ra8_ok;
}

pub fn componentOpen(parent_fd: c_int, component: [*:0]const u8, out_fd: *c_int) t.ra8_err_t {
    out_fd.* = -1;
    var alias: t.posix_root_alias_t = t.k_posix_root_alias_none;
    const status = intermediateCheck(parent_fd, component, &alias);
    if (status != t.k_ra8_ok) return status;
    if (comptime builtin.os.tag.isDarwin()) {
        if (alias != t.k_posix_root_alias_none) {
            return common.rootAliasOpen(parent_fd, alias, out_fd);
        }
    }
    const opened = std.c.openat(parent_fd, component, common.dir_open_flags);
    if (opened < 0) return common.mapErrno(std.c._errno().*);
    out_fd.* = opened;
    return t.k_ra8_ok;
}

fn nextComponent(cursor: [*:0]const u8, out_name: [*]u8, out_length: *u16) t.ra8_err_t {
    var length: u16 = 0;
    while (cursor[length] != 0) {
        if (cursor[length] == '/') break;
        length += 1;
        if (length >= t.k_posix_component_cap) return t.k_ra8_err_invalid_size;
    }
    const copied = componentCopy(cursor, length, out_name);
    if (copied != t.k_ra8_ok) return copied;
    out_length.* = length;
    return t.k_ra8_ok;
}

fn parentOpenStep(current: *c_int, name: [*:0]const u8) t.ra8_err_t {
    var next: c_int = -1;
    const opened = componentOpen(current.*, name, &next);
    if (opened != t.k_ra8_ok) return common.closeFdPreserve(current, opened);
    const closed = common.closeFd(current);
    if (closed != t.k_ra8_ok) {
        var next_owned = next;
        return common.closeFdPreserve(&next_owned, closed);
    }
    current.* = next;
    return t.k_ra8_ok;
}

pub fn parentOpen(
    state: *t.fw_fs_posix_state_t,
    path: [*:0]const u8,
    out_parent_fd: *c_int,
    out_leaf: *[t.k_posix_component_cap]u8,
) t.ra8_err_t {
    if (path[0] != '/') return t.k_ra8_err_invalid_arg;
    var current = std.c.dup(state.root_fd);
    if (current < 0) return common.mapErrno(std.c._errno().*);
    var cursor: [*:0]const u8 = @ptrCast(path + 1);
    var component: u16 = 0;
    while (component < t.k_fw_fs_path_cap) : (component += 1) {
        var name: [t.k_posix_component_cap]u8 = undefined;
        var length: u16 = 0;
        const scanned = nextComponent(cursor, &name, &length);
        if (scanned != t.k_ra8_ok) return common.closeFdPreserve(&current, scanned);
        if (cursor[length] == 0) {
            @memcpy(out_leaf[0 .. length + 1], name[0 .. length + 1]);
            out_parent_fd.* = current;
            return t.k_ra8_ok;
        }
        const stepped = parentOpenStep(&current, @ptrCast(&name));
        if (stepped != t.k_ra8_ok) return stepped;
        cursor = @ptrCast(cursor + length + 1);
    }
    return common.closeFdPreserve(&current, t.k_ra8_err_invalid_size);
}

fn nodeType(mode: u32) t.fw_fs_node_type_t {
    if (common.isReg(mode)) return t.k_fw_fs_node_file;
    if (common.isDir(mode)) return t.k_fw_fs_node_directory;
    if (common.isLnk(mode)) return t.k_fw_fs_node_symlink;
    return t.k_fw_fs_node_other;
}

fn nativeStat(
    state: *t.fw_fs_posix_state_t,
    path: [*:0]const u8,
    out: *sys.StatMeta,
    out_exists: *bool,
) t.ra8_err_t {
    if (path[0] != '/') return t.k_ra8_err_invalid_arg;
    if (path[1] == 0) {
        const err_no = sys.statFd(state.root_fd, out);
        if (err_no != 0) return common.mapErrno(err_no);
        out_exists.* = true;
        return t.k_ra8_ok;
    }
    var parent_fd: c_int = -1;
    var leaf: [t.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path, &parent_fd, &leaf);
    if (parent != t.k_ra8_ok) {
        if (parent == t.k_ra8_err_not_found) {
            out_exists.* = false;
            return t.k_ra8_ok;
        }
        return parent;
    }
    const err_no = sys.statAtNoFollow(parent_fd, @ptrCast(&leaf), out);
    const closed = common.closeFd(&parent_fd);
    if (err_no != 0) {
        if (err_no == @backingInt(std.c.E.NOENT)) {
            out_exists.* = false;
            return t.k_ra8_ok;
        }
        return common.mapErrno(err_no);
    }
    if (closed != t.k_ra8_ok) return closed;
    out_exists.* = true;
    return t.k_ra8_ok;
}

fn opStat(ctx: ?*anyopaque, path: ?[*:0]const u8, out_opt: ?*t.fw_fs_stat_t) callconv(.c) t.ra8_err_t {
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const p = path orelse return t.k_ra8_err_null_ptr;
    const out = out_opt orelse return t.k_ra8_err_null_ptr;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    var native: sys.StatMeta = .{};
    var exists: bool = false;
    const res = nativeStat(state, p, &native, &exists);
    if (res != t.k_ra8_ok) return res;
    out.exists = exists;
    out.size_bytes = if (exists) native.size else 0;
    out.type = if (exists) nodeType(native.mode) else t.k_fw_fs_node_none;
    if (exists) {
        if (comptime builtin.os.tag.isDarwin()) {
            out.created = common.timestamp(native.btime_sec, native.btime_nsec);
        }
        out.modified = common.timestamp(native.mtime_sec, native.mtime_nsec);
        out.accessed = common.timestamp(native.atime_sec, native.atime_nsec);
    }
    if (out.type == t.k_fw_fs_node_directory) out.size_bytes = 0;
    return t.k_ra8_ok;
}

fn directoryOpen(state: *t.fw_fs_posix_state_t, path: [*:0]const u8, out_fd: *c_int) t.ra8_err_t {
    if (path[0] != '/') return t.k_ra8_err_invalid_arg;
    if (path[1] == 0) {
        out_fd.* = std.c.dup(state.root_fd);
        return if (out_fd.* < 0) common.mapErrno(std.c._errno().*) else t.k_ra8_ok;
    }
    var parent_fd: c_int = -1;
    var leaf: [t.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path, &parent_fd, &leaf);
    if (parent != t.k_ra8_ok) return parent;
    var opened: c_int = -1;
    const open_status = componentOpen(parent_fd, @ptrCast(&leaf), &opened);
    const closed = common.closeFd(&parent_fd);
    if (open_status != t.k_ra8_ok) return open_status;
    if (closed != t.k_ra8_ok) {
        var owned = opened;
        return common.closeFdPreserve(&owned, closed);
    }
    out_fd.* = opened;
    return t.k_ra8_ok;
}

fn opDirOpen(ctx: ?*anyopaque, path: ?[*:0]const u8, dir_state: ?*anyopaque, state_bytes: u32) callconv(.c) t.ra8_err_t {
    if (state_bytes < @sizeOf(t.posix_directory_state_t)) return t.k_ra8_err_no_mem;
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const p = path orelse return t.k_ra8_err_null_ptr;
    const raw_dir = dir_state orelse return t.k_ra8_err_null_ptr;
    const directory: *t.posix_directory_state_t = @ptrCast(@alignCast(raw_dir));
    directory.* = .{};
    return directoryOpen(@ptrCast(@alignCast(raw_ctx)), p, &directory.fd);
}

fn opDirNext(
    ctx: ?*anyopaque,
    dir_state: ?*anyopaque,
    out_opt: ?*t.fw_fs_dirent_value_t,
    out_entry_opt: ?*bool,
) callconv(.c) t.ra8_err_t {
    _ = ctx;
    const raw_dir = dir_state orelse return t.k_ra8_err_null_ptr;
    const out = out_opt orelse return t.k_ra8_err_null_ptr;
    const out_entry = out_entry_opt orelse return t.k_ra8_err_null_ptr;
    const directory: *t.posix_directory_state_t = @ptrCast(@alignCast(raw_dir));
    var skipped: u16 = 0;
    while (skipped < k_posix_directory_budget_overhead) : (skipped += 1) {
        var record: t.posix_directory_record_t = .{};
        var at_end: bool = false;
        const err = common.directoryNext(directory.fd, &directory.reader, &record, &at_end);
        if (err != t.k_ra8_ok or at_end) {
            out_entry.* = false;
            return err;
        }
        const rec_name = record.name orelse return t.k_ra8_err_invalid_state;
        const name_span = std.mem.span(rec_name);
        if (std.mem.eql(u8, name_span, ".") or std.mem.eql(u8, name_span, "..")) continue;
        var meta: sys.StatMeta = .{};
        const err_no = sys.statAtNoFollow(directory.fd, rec_name, &meta);
        if (err_no != 0) return common.mapErrno(err_no);
        const copy_n: usize = @as(usize, record.name_bytes) + 1;
        if (copy_n > out.name.len) return t.k_ra8_err_invalid_size;
        @memcpy(out.name[0..copy_n], rec_name[0..copy_n]);
        out.name_bytes = record.name_bytes;
        out.size_bytes = if (common.isDir(meta.mode)) 0 else meta.size;
        out.node_type = nodeType(meta.mode);
        out_entry.* = true;
        return t.k_ra8_ok;
    }
    return t.k_ra8_err_invalid_state;
}

fn opDirClose(ctx: ?*anyopaque, dir_state: ?*anyopaque) callconv(.c) t.ra8_err_t {
    _ = ctx;
    const raw_dir = dir_state orelse return t.k_ra8_err_null_ptr;
    const directory: *t.posix_directory_state_t = @ptrCast(@alignCast(raw_dir));
    return common.closeFd(&directory.fd);
}

fn opListdir(
    ctx: ?*anyopaque,
    path: ?[*:0]const u8,
    max_entries: u32,
    callback: t.fw_fs_list_fn_t,
    callback_ctx: ?*anyopaque,
    out_count: ?*u32,
    out_complete: ?*bool,
) callconv(.c) t.ra8_err_t {
    const cb = callback orelse return t.k_ra8_err_null_ptr;
    const count_ptr = out_count orelse return t.k_ra8_err_null_ptr;
    const complete_ptr = out_complete orelse return t.k_ra8_err_null_ptr;
    var directory: t.posix_directory_state_t = .{};
    const opened = opDirOpen(ctx, path, &directory, @sizeOf(t.posix_directory_state_t));
    if (opened != t.k_ra8_ok) return opened;
    var result: t.ra8_err_t = t.k_ra8_ok;
    complete_ptr.* = false;
    while (true) {
        var value: t.fw_fs_dirent_value_t = .{};
        var present: bool = false;
        result = opDirNext(ctx, &directory, &value, &present);
        if (result != t.k_ra8_ok) break;
        if (!present) {
            complete_ptr.* = true;
            break;
        }
        if (count_ptr.* >= max_entries) break;
        const entry: t.fw_fs_dirent_t = .{
            .name = @ptrCast(&value.name),
            .size_bytes = value.size_bytes,
            .name_bytes = value.name_bytes,
            .node_type = value.node_type,
        };
        var keep_going: bool = true;
        result = cb(callback_ctx, &entry, &keep_going);
        count_ptr.* += 1;
        if (result != t.k_ra8_ok or !keep_going) break;
    }
    const closed = opDirClose(ctx, &directory);
    return if (result == t.k_ra8_ok) closed else result;
}

fn opMkdir(ctx: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) t.ra8_err_t {
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const p = path orelse return t.k_ra8_err_null_ptr;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    var parent_fd: c_int = -1;
    var leaf: [t.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, p, &parent_fd, &leaf);
    if (parent != t.k_ra8_ok) return parent;
    const result = std.c.mkdirat(parent_fd, @ptrCast(&leaf), @intCast(t.k_posix_directory_mode));
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (result != 0) return common.mapErrno(saved_errno);
    return closed;
}

fn opUnlink(ctx: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) t.ra8_err_t {
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const p = path orelse return t.k_ra8_err_null_ptr;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    var meta: sys.StatMeta = .{};
    var exists: bool = false;
    const stated = nativeStat(state, p, &meta, &exists);
    if (stated != t.k_ra8_ok) return stated;
    if (!exists) return t.k_ra8_err_not_found;
    if (common.isLnk(meta.mode)) return t.k_ra8_err_access_denied;
    if (!common.isReg(meta.mode)) return t.k_ra8_err_invalid_arg;

    var parent_fd: c_int = -1;
    var leaf: [t.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, p, &parent_fd, &leaf);
    if (parent != t.k_ra8_ok) return parent;
    const result = std.c.unlinkat(parent_fd, @ptrCast(&leaf), 0);
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (result != 0) return common.mapErrno(saved_errno);
    return closed;
}

fn opRmdir(ctx: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) t.ra8_err_t {
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const p = path orelse return t.k_ra8_err_null_ptr;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    var meta: sys.StatMeta = .{};
    var exists: bool = false;
    const stated = nativeStat(state, p, &meta, &exists);
    if (stated != t.k_ra8_ok) return stated;
    if (!exists) return t.k_ra8_err_not_found;
    if (common.isLnk(meta.mode)) return t.k_ra8_err_access_denied;
    if (!common.isDir(meta.mode)) return t.k_ra8_err_invalid_arg;

    var parent_fd: c_int = -1;
    var leaf: [t.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, p, &parent_fd, &leaf);
    if (parent != t.k_ra8_ok) return parent;
    const result = std.c.unlinkat(parent_fd, @ptrCast(&leaf), std.c.AT.REMOVEDIR);
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (result != 0) return common.mapErrno(saved_errno);
    return closed;
}

fn renameNoreplace(old_fd: c_int, old_leaf: [*:0]const u8, new_fd: c_int, new_leaf: [*:0]const u8) t.ra8_err_t {
    if (comptime builtin.os.tag == .linux) {
        if (sys.syscall(
            @as(c_long, @backingInt(std.c.SYS.renameat2)),
            old_fd,
            old_leaf,
            new_fd,
            new_leaf,
            sys.rename_noreplace_flag,
        ) == 0) {
            return t.k_ra8_ok;
        }
        const e = std.c._errno().*;
        return if (e == @backingInt(std.c.E.NOSYS)) t.k_ra8_err_not_supported else common.mapErrno(e);
    } else if (comptime builtin.os.tag.isDarwin()) {
        if (std.c.renameatx_np(old_fd, old_leaf, new_fd, new_leaf, .{ .EXCL = true }) == 0) {
            return t.k_ra8_ok;
        }
        const e = std.c._errno().*;
        return if (e == @backingInt(std.c.E.NOSYS)) t.k_ra8_err_not_supported else common.mapErrno(e);
    } else {
        return t.k_ra8_err_not_supported;
    }
}

fn renameOpened(old_fd: c_int, old_leaf: [*:0]const u8, new_fd: c_int, new_leaf: [*:0]const u8, replace: bool) t.ra8_err_t {
    var old_parent: sys.StatMeta = .{};
    const old_err = sys.statFd(old_fd, &old_parent);
    if (old_err != 0) return common.mapErrno(old_err);
    var new_parent: sys.StatMeta = .{};
    const new_err = sys.statFd(new_fd, &new_parent);
    if (new_err != 0) return common.mapErrno(new_err);
    if (old_parent.dev != new_parent.dev) return t.k_ra8_err_invalid_arg;
    if (!replace) return renameNoreplace(old_fd, old_leaf, new_fd, new_leaf);
    if (std.c.renameat(old_fd, old_leaf, new_fd, new_leaf) != 0) return common.mapErrno(std.c._errno().*);
    return t.k_ra8_ok;
}

fn renameValidateEndpoints(state: *t.fw_fs_posix_state_t, old_path: [*:0]const u8, new_path: [*:0]const u8) t.ra8_err_t {
    var source: sys.StatMeta = .{};
    var source_exists: bool = false;
    const stated = nativeStat(state, old_path, &source, &source_exists);
    if (stated != t.k_ra8_ok) return stated;
    if (!source_exists) return t.k_ra8_err_not_found;
    if (common.isLnk(source.mode)) return t.k_ra8_err_access_denied;
    var destination: sys.StatMeta = .{};
    var destination_exists: bool = false;
    const dst_stat = nativeStat(state, new_path, &destination, &destination_exists);
    if (dst_stat != t.k_ra8_ok) return dst_stat;
    if (destination_exists and common.isLnk(destination.mode)) return t.k_ra8_err_access_denied;
    return t.k_ra8_ok;
}

fn opRename(ctx: ?*anyopaque, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8, replace: bool) callconv(.c) t.ra8_err_t {
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const old_p = old_path orelse return t.k_ra8_err_null_ptr;
    const new_p = new_path orelse return t.k_ra8_err_null_ptr;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    const validated = renameValidateEndpoints(state, old_p, new_p);
    if (validated != t.k_ra8_ok) return validated;
    var old_fd: c_int = -1;
    var new_fd: c_int = -1;
    var old_leaf: [t.k_posix_component_cap]u8 = undefined;
    var new_leaf: [t.k_posix_component_cap]u8 = undefined;
    var result = parentOpen(state, old_p, &old_fd, &old_leaf);
    if (result == t.k_ra8_ok) result = parentOpen(state, new_p, &new_fd, &new_leaf);
    if (result == t.k_ra8_ok) result = renameOpened(old_fd, @ptrCast(&old_leaf), new_fd, @ptrCast(&new_leaf), replace);
    if (old_fd >= 0) {
        const closed = common.closeFd(&old_fd);
        if (result == t.k_ra8_ok) result = closed;
    }
    if (new_fd >= 0) {
        const closed = common.closeFd(&new_fd);
        if (result == t.k_ra8_ok) result = closed;
    }
    return result;
}

fn opSpace(ctx: ?*anyopaque, out_opt: ?*t.fw_fs_space_t) callconv(.c) t.ra8_err_t {
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const out = out_opt orelse return t.k_ra8_err_null_ptr;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    var space: sys.Statvfs = .{};
    if (sys.fstatvfs(state.root_fd, &space) != 0) return common.mapErrno(std.c._errno().*);
    out.total_bytes = @as(u64, space.f_blocks) *| @as(u64, space.f_frsize);
    out.free_bytes = @as(u64, space.f_bavail) *| @as(u64, space.f_frsize);
    out.used_bytes = out.total_bytes -| (@as(u64, space.f_bfree) *| @as(u64, space.f_frsize));
    return t.k_ra8_ok;
}

fn stageOpen(state: *t.fw_fs_posix_state_t, txn: *t.posix_transaction_state_t) t.ra8_err_t {
    var attempt: u16 = 0;
    while (attempt < t.k_posix_stage_attempts) : (attempt += 1) {
        state.transaction_id +%= 1;
        const named = common.stagePath(&txn.destination, state.transaction_id, &txn.stage);
        if (named != t.k_ra8_ok) return named;
        const opened = stream.streamOpen(
            state,
            @ptrCast(&txn.stage),
            t.k_fw_fs_open_create_new,
            &txn.file_state,
            @sizeOf(t.posix_file_state_t),
        );
        if (opened == t.k_ra8_ok) {
            txn.writer_open = true;
            txn.stage_exists = true;
            return t.k_ra8_ok;
        }
        if (opened != t.k_ra8_err_exists) return opened;
    }
    return t.k_ra8_err_no_mem;
}

fn opTxnBegin(
    ctx: ?*anyopaque,
    txn_state: ?*anyopaque,
    state_bytes: u32,
    destination: ?[*:0]const u8,
    policy: t.fw_fs_transaction_policy_t,
) callconv(.c) t.ra8_err_t {
    if (state_bytes < @sizeOf(t.posix_transaction_state_t)) return t.k_ra8_err_no_mem;
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const raw_txn = txn_state orelse return t.k_ra8_err_null_ptr;
    const dest = destination orelse return t.k_ra8_err_null_ptr;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    if (policy == t.k_fw_fs_txn_create_new and !state.atomic_noreplace) {
        return t.k_ra8_err_not_supported;
    }
    var dest_stat: t.fw_fs_stat_t = .{};
    const stated = opStat(state, dest, &dest_stat);
    if (stated != t.k_ra8_ok) return stated;
    if (dest_stat.type == t.k_fw_fs_node_symlink) return t.k_ra8_err_access_denied;
    if (dest_stat.type == t.k_fw_fs_node_directory) return t.k_ra8_err_invalid_arg;
    if (policy == t.k_fw_fs_txn_create_new and dest_stat.exists) return t.k_ra8_err_exists;

    const txn: *t.posix_transaction_state_t = @ptrCast(@alignCast(raw_txn));
    txn.* = .{};
    txn.policy = policy;
    const copied = common.copyPath(&txn.destination, dest);
    if (copied != t.k_ra8_ok) return copied;
    return stageOpen(state, txn);
}

fn opTxnWrite(
    ctx: ?*anyopaque,
    txn_state: ?*anyopaque,
    src: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) t.ra8_err_t {
    const raw_txn = txn_state orelse return t.k_ra8_err_null_ptr;
    const txn: *t.posix_transaction_state_t = @ptrCast(@alignCast(raw_txn));
    if (!txn.writer_open) return t.k_ra8_err_invalid_state;
    return stream.streamWrite(ctx, &txn.file_state, src, len, out_written);
}

fn opTxnSeek(ctx: ?*anyopaque, txn_state: ?*anyopaque, offset: u64) callconv(.c) t.ra8_err_t {
    const raw_txn = txn_state orelse return t.k_ra8_err_null_ptr;
    const txn: *t.posix_transaction_state_t = @ptrCast(@alignCast(raw_txn));
    if (!txn.writer_open) return t.k_ra8_err_invalid_state;
    var size: u64 = 0;
    const sized = stream.streamSize(ctx, &txn.file_state, &size);
    if (sized != t.k_ra8_ok) return sized;
    if (offset > size) return t.k_ra8_err_invalid_size;
    return stream.streamSeek(ctx, &txn.file_state, offset);
}

fn opTxnValidate(
    ctx: ?*anyopaque,
    txn_state: ?*anyopaque,
    validator: t.fw_fs_validate_fn_t,
    validator_ctx: ?*anyopaque,
) callconv(.c) t.ra8_err_t {
    const raw_txn = txn_state orelse return t.k_ra8_err_null_ptr;
    const validate_fn = validator orelse return t.k_ra8_err_null_ptr;
    const txn: *t.posix_transaction_state_t = @ptrCast(@alignCast(raw_txn));
    if (!txn.writer_open) return t.k_ra8_err_invalid_state;
    const synced = stream.streamSync(ctx, &txn.file_state);
    if (synced != t.k_ra8_ok) return synced;
    const closed = stream.streamClose(ctx, &txn.file_state);
    txn.writer_open = false;
    if (closed != t.k_ra8_ok) return closed;
    const opened = stream.streamOpen(
        ctx,
        @ptrCast(&txn.stage),
        t.k_fw_fs_open_read,
        &txn.file_state,
        @sizeOf(t.posix_file_state_t),
    );
    if (opened != t.k_ra8_ok) return opened;
    var staged: t.fw_fs_file_t = .{
        .iface = stream.iface(),
        .ctx = ctx,
        .state = &txn.file_state,
        .state_bytes = @sizeOf(t.posix_file_state_t),
        .is_open = true,
    };
    const checked = validate_fn(validator_ctx, &staged);
    const shut = t.fw_fs_close(&staged);
    return if (checked != t.k_ra8_ok) checked else shut;
}

fn parentSync(state: *t.fw_fs_posix_state_t, path: [*:0]const u8) t.ra8_err_t {
    var parent_fd: c_int = -1;
    var leaf: [t.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path, &parent_fd, &leaf);
    if (parent != t.k_ra8_ok) return parent;
    var result: t.ra8_err_t = t.k_ra8_ok;
    if (std.c.fsync(parent_fd) != 0) result = common.mapErrno(std.c._errno().*);
    const closed = common.closeFd(&parent_fd);
    return if (result == t.k_ra8_ok) closed else result;
}

fn opTxnCommit(ctx: ?*anyopaque, txn_state: ?*anyopaque, out_published: ?*bool) callconv(.c) t.ra8_err_t {
    const raw_ctx = ctx orelse return t.k_ra8_err_null_ptr;
    const raw_txn = txn_state orelse return t.k_ra8_err_null_ptr;
    const published = out_published orelse return t.k_ra8_err_null_ptr;
    const state: *t.fw_fs_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    const txn: *t.posix_transaction_state_t = @ptrCast(@alignCast(raw_txn));
    if (txn.writer_open) return t.k_ra8_err_invalid_state;
    const replace = txn.policy == t.k_fw_fs_txn_replace_atomic;
    const renamed = opRename(state, @ptrCast(&txn.stage), @ptrCast(&txn.destination), replace);
    if (renamed != t.k_ra8_ok) return renamed;
    txn.stage_exists = false;
    published.* = true;
    return parentSync(state, @ptrCast(&txn.destination));
}

fn opTxnAbort(ctx: ?*anyopaque, txn_state: ?*anyopaque) callconv(.c) t.ra8_err_t {
    const raw_txn = txn_state orelse return t.k_ra8_err_null_ptr;
    const txn: *t.posix_transaction_state_t = @ptrCast(@alignCast(raw_txn));
    var first: t.ra8_err_t = t.k_ra8_ok;
    if (txn.writer_open) {
        first = stream.streamClose(ctx, &txn.file_state);
        txn.writer_open = false;
    }
    if (txn.stage_exists) {
        const removed = opUnlink(ctx, @ptrCast(&txn.stage));
        if (first == t.k_ra8_ok) first = removed;
        if (removed == t.k_ra8_ok) txn.stage_exists = false;
    }
    return first;
}

fn statShim(ctx: ?*anyopaque, path: [*:0]const u8, out: *t.fw_fs_stat_t) callconv(.c) t.ra8_err_t {
    return opStat(ctx, path, out);
}

fn listdirShim(
    ctx: ?*anyopaque,
    path: [*:0]const u8,
    max_entries: u32,
    callback: t.fw_fs_list_fn_t,
    callback_ctx: ?*anyopaque,
    out_count: *u32,
    out_complete: *bool,
) callconv(.c) t.ra8_err_t {
    return opListdir(ctx, path, max_entries, callback, callback_ctx, out_count, out_complete);
}

fn dirOpenShim(ctx: ?*anyopaque, path: [*:0]const u8, dir_state: ?*anyopaque, state_bytes: u32) callconv(.c) t.ra8_err_t {
    return opDirOpen(ctx, path, dir_state, state_bytes);
}

fn dirNextShim(ctx: ?*anyopaque, dir_state: ?*anyopaque, out: *t.fw_fs_dirent_value_t, out_entry: *bool) callconv(.c) t.ra8_err_t {
    return opDirNext(ctx, dir_state, out, out_entry);
}

fn mkdirShim(ctx: ?*anyopaque, path: [*:0]const u8) callconv(.c) t.ra8_err_t {
    return opMkdir(ctx, path);
}

fn unlinkShim(ctx: ?*anyopaque, path: [*:0]const u8) callconv(.c) t.ra8_err_t {
    return opUnlink(ctx, path);
}

fn rmdirShim(ctx: ?*anyopaque, path: [*:0]const u8) callconv(.c) t.ra8_err_t {
    return opRmdir(ctx, path);
}

fn renameShim(ctx: ?*anyopaque, old_path: [*:0]const u8, new_path: [*:0]const u8, replace: bool) callconv(.c) t.ra8_err_t {
    return opRename(ctx, old_path, new_path, replace);
}

fn spaceShim(ctx: ?*anyopaque, out: *t.fw_fs_space_t) callconv(.c) t.ra8_err_t {
    return opSpace(ctx, out);
}

fn txnBeginShim(
    ctx: ?*anyopaque,
    txn_state: ?*anyopaque,
    state_bytes: u32,
    destination: [*:0]const u8,
    policy: t.fw_fs_transaction_policy_t,
) callconv(.c) t.ra8_err_t {
    return opTxnBegin(ctx, txn_state, state_bytes, destination, policy);
}

fn txnWriteShim(ctx: ?*anyopaque, txn_state: ?*anyopaque, src: [*]const u8, len: u32, out_written: *u32) callconv(.c) t.ra8_err_t {
    return opTxnWrite(ctx, txn_state, src, len, out_written);
}

fn txnCommitShim(ctx: ?*anyopaque, txn_state: ?*anyopaque, out_published: *bool) callconv(.c) t.ra8_err_t {
    return opTxnCommit(ctx, txn_state, out_published);
}

const s_namespace_iface: t.fw_fs_namespace_iface_t = .{
    .stat = statShim,
    .listdir = listdirShim,
    .dir_open = dirOpenShim,
    .dir_next = dirNextShim,
    .dir_close = opDirClose,
    .mkdir = mkdirShim,
    .unlink = unlinkShim,
    .rmdir = rmdirShim,
    .rename = renameShim,
    .space = spaceShim,
};

const s_transaction_iface: t.fw_fs_transaction_iface_t = .{
    .begin = txnBeginShim,
    .write = txnWriteShim,
    .seek = opTxnSeek,
    .validate = opTxnValidate,
    .commit = txnCommitShim,
    .abort = opTxnAbort,
};

pub fn bindInterfaces(
    out: *t.fw_fs_t,
    state: *t.fw_fs_posix_state_t,
    caps: *const t.fw_fs_caps_t,
) t.ra8_err_t {
    return t.fw_fs_bind(out, &s_namespace_iface, stream.iface(), &s_transaction_iface, state, caps);
}

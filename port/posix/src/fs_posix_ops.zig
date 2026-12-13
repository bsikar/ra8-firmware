//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Confined POSIX filesystem namespace and transaction operations
//! (was fw_if_fs_posix.c).

const builtin = @import("builtin");
const std = @import("std");
const common = @import("fs_posix_common.zig");
const stream = @import("fs_posix_stream.zig");
const c = common.c;

const k_posix_directory_budget_overhead: u16 = 3;
const k_rename_noreplace: c_uint = if (@hasDecl(c, "RENAME_NOREPLACE")) c.RENAME_NOREPLACE else (1 << 0);

fn componentCopy(start: [*]const u8, length: u16, out: [*]u8) c.ra8_err_t {
    if (length == 0 or length >= c.k_posix_component_cap) return c.k_ra8_err_invalid_size;
    @memcpy(out[0..length], start[0..length]);
    out[length] = 0;
    return c.k_ra8_ok;
}

fn intermediateCheck(
    parent_fd: c_int,
    component: [*:0]const u8,
    out_alias: *c.posix_root_alias_t,
) c.ra8_err_t {
    out_alias.* = c.k_posix_root_alias_none;
    var meta: c.struct_stat = undefined;
    if (c.fstatat(parent_fd, component, &meta, common.at_symlink_nofollow) != 0) {
        return common.mapErrno(std.c._errno().*);
    }
    if (common.isLnk(meta.st_mode)) {
        if (comptime builtin.os.tag.isDarwin()) {
            return common.rootAliasVerify(parent_fd, component, out_alias);
        }
        return c.k_ra8_err_access_denied;
    }
    if (!common.isDir(meta.st_mode)) return c.k_ra8_err_not_found;
    return c.k_ra8_ok;
}

pub fn componentOpen(parent_fd: c_int, component: [*:0]const u8, out_fd: *c_int) c.ra8_err_t {
    out_fd.* = -1;
    var alias: c.posix_root_alias_t = c.k_posix_root_alias_none;
    const status = intermediateCheck(parent_fd, component, &alias);
    if (status != c.k_ra8_ok) return status;
    if (comptime builtin.os.tag.isDarwin()) {
        if (alias != c.k_posix_root_alias_none) {
            return common.rootAliasOpen(parent_fd, alias, out_fd);
        }
    }
    const opened = c.openat(parent_fd, component, c.O_RDONLY | c.O_DIRECTORY | common.o_cloexec | common.o_nofollow);
    if (opened < 0) return common.mapErrno(std.c._errno().*);
    out_fd.* = opened;
    return c.k_ra8_ok;
}

fn nextComponent(cursor: [*:0]const u8, out_name: [*]u8, out_length: *u16) c.ra8_err_t {
    var length: u16 = 0;
    while (cursor[length] != 0) {
        if (cursor[length] == '/') break;
        length += 1;
        if (length >= c.k_posix_component_cap) return c.k_ra8_err_invalid_size;
    }
    const copied = componentCopy(cursor, length, out_name);
    if (copied != c.k_ra8_ok) return copied;
    out_length.* = length;
    return c.k_ra8_ok;
}

fn parentOpenStep(current: *c_int, name: [*:0]const u8) c.ra8_err_t {
    var next: c_int = -1;
    const opened = componentOpen(current.*, name, &next);
    if (opened != c.k_ra8_ok) return common.closeFdPreserve(current, opened);
    const closed = common.closeFd(current);
    if (closed != c.k_ra8_ok) {
        var next_owned = next;
        return common.closeFdPreserve(&next_owned, closed);
    }
    current.* = next;
    return c.k_ra8_ok;
}

pub fn parentOpen(
    state: *c.fw_fs_posix_state_t,
    path: [*:0]const u8,
    out_parent_fd: *c_int,
    out_leaf: *[c.k_posix_component_cap]u8,
) c.ra8_err_t {
    var current = c.dup(state.root_fd);
    if (current < 0) return common.mapErrno(std.c._errno().*);
    var cursor: [*:0]const u8 = @ptrCast(path + 1);
    var component: u16 = 0;
    while (component < c.k_fw_fs_path_cap) : (component += 1) {
        var name: [c.k_posix_component_cap]u8 = undefined;
        var length: u16 = 0;
        const scanned = nextComponent(cursor, &name, &length);
        if (scanned != c.k_ra8_ok) return common.closeFdPreserve(&current, scanned);
        if (cursor[length] == 0) {
            @memcpy(out_leaf[0 .. length + 1], name[0 .. length + 1]);
            out_parent_fd.* = current;
            return c.k_ra8_ok;
        }
        const stepped = parentOpenStep(&current, @ptrCast(&name));
        if (stepped != c.k_ra8_ok) return stepped;
        cursor = @ptrCast(cursor + length + 1);
    }
    return common.closeFdPreserve(&current, c.k_ra8_err_invalid_size);
}

fn nodeType(mode: c.mode_t) c.fw_fs_node_type_t {
    if (common.isReg(mode)) return c.k_fw_fs_node_file;
    if (common.isDir(mode)) return c.k_fw_fs_node_directory;
    if (common.isLnk(mode)) return c.k_fw_fs_node_symlink;
    return c.k_fw_fs_node_other;
}

fn nativeStat(
    state: *c.fw_fs_posix_state_t,
    path: [*:0]const u8,
    out: *c.struct_stat,
    out_exists: *bool,
) c.ra8_err_t {
    if (path[1] == 0) {
        if (c.fstat(state.root_fd, out) != 0) return common.mapErrno(std.c._errno().*);
        out_exists.* = true;
        return c.k_ra8_ok;
    }
    var parent_fd: c_int = -1;
    var leaf: [c.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path, &parent_fd, &leaf);
    if (parent != c.k_ra8_ok) {
        if (parent == c.k_ra8_err_not_found) {
            out_exists.* = false;
            return c.k_ra8_ok;
        }
        return parent;
    }
    const stat_res = c.fstatat(parent_fd, &leaf, out, common.at_symlink_nofollow);
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (stat_res != 0) {
        if (saved_errno == c.ENOENT) {
            out_exists.* = false;
            return c.k_ra8_ok;
        }
        return common.mapErrno(saved_errno);
    }
    if (closed != c.k_ra8_ok) return closed;
    out_exists.* = true;
    return c.k_ra8_ok;
}

fn opStat(ctx: ?*anyopaque, path: ?[*:0]const u8, out_opt: ?*c.fw_fs_stat_t) callconv(.c) c.ra8_err_t {
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    const out = out_opt.?;
    var native: c.struct_stat = std.mem.zeroes(c.struct_stat);
    var exists: bool = false;
    const res = nativeStat(state, path.?, &native, &exists);
    if (res != c.k_ra8_ok) return res;
    out.exists = exists;
    out.size_bytes = if (exists) @intCast(native.st_size) else 0;
    out.type = if (exists) nodeType(native.st_mode) else c.k_fw_fs_node_none;
    if (exists) {
        if (comptime builtin.os.tag.isDarwin()) {
            out.created = common.timestamp(native.st_birthtimespec.tv_sec, native.st_birthtimespec.tv_nsec);
            out.modified = common.timestamp(native.st_mtimespec.tv_sec, native.st_mtimespec.tv_nsec);
            out.accessed = common.timestamp(native.st_atimespec.tv_sec, native.st_atimespec.tv_nsec);
        } else {
            out.modified = common.timestamp(native.st_mtim.tv_sec, native.st_mtim.tv_nsec);
            out.accessed = common.timestamp(native.st_atim.tv_sec, native.st_atim.tv_nsec);
        }
    }
    if (out.type == c.k_fw_fs_node_directory) out.size_bytes = 0;
    return c.k_ra8_ok;
}

fn directoryOpen(state: *c.fw_fs_posix_state_t, path: [*:0]const u8, out_fd: *c_int) c.ra8_err_t {
    if (path[1] == 0) {
        out_fd.* = c.dup(state.root_fd);
        return if (out_fd.* < 0) common.mapErrno(std.c._errno().*) else c.k_ra8_ok;
    }
    var parent_fd: c_int = -1;
    var leaf: [c.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path, &parent_fd, &leaf);
    if (parent != c.k_ra8_ok) return parent;
    var opened: c_int = -1;
    const open_status = componentOpen(parent_fd, @ptrCast(&leaf), &opened);
    const closed = common.closeFd(&parent_fd);
    if (open_status != c.k_ra8_ok) return open_status;
    if (closed != c.k_ra8_ok) {
        var owned = opened;
        return common.closeFdPreserve(&owned, closed);
    }
    out_fd.* = opened;
    return c.k_ra8_ok;
}

fn opDirOpen(ctx: ?*anyopaque, path: ?[*:0]const u8, dir_state: ?*anyopaque, state_bytes: u32) callconv(.c) c.ra8_err_t {
    if (state_bytes < @sizeOf(c.posix_directory_state_t)) return c.k_ra8_err_no_mem;
    const directory: *c.posix_directory_state_t = @ptrCast(@alignCast(dir_state.?));
    directory.* = std.mem.zeroes(c.posix_directory_state_t);
    directory.fd = -1;
    return directoryOpen(@ptrCast(@alignCast(ctx.?)), path.?, &directory.fd);
}

fn opDirNext(
    ctx: ?*anyopaque,
    dir_state: ?*anyopaque,
    out_opt: ?*c.fw_fs_dirent_value_t,
    out_entry_opt: ?*bool,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const directory: *c.posix_directory_state_t = @ptrCast(@alignCast(dir_state.?));
    const out = out_opt.?;
    const out_entry = out_entry_opt.?;
    var skipped: u16 = 0;
    while (skipped < k_posix_directory_budget_overhead) : (skipped += 1) {
        var record: c.posix_directory_record_t = std.mem.zeroes(c.posix_directory_record_t);
        var at_end: bool = false;
        const err = common.directoryNext(directory.fd, &directory.reader, &record, &at_end);
        if (err != c.k_ra8_ok or at_end) {
            out_entry.* = false;
            return err;
        }
        const name_span = std.mem.span(@as([*:0]const u8, @ptrCast(record.name.?)));
        if (std.mem.eql(u8, name_span, ".") or std.mem.eql(u8, name_span, "..")) continue;
        var meta: c.struct_stat = std.mem.zeroes(c.struct_stat);
        if (c.fstatat(directory.fd, record.name.?, &meta, common.at_symlink_nofollow) != 0) {
            return common.mapErrno(std.c._errno().*);
        }
        const copy_n: usize = @as(usize, record.name_bytes) + 1;
        @memcpy(out.name[0..copy_n], record.name[0..copy_n]);
        out.name_bytes = record.name_bytes;
        out.size_bytes = if (common.isDir(meta.st_mode)) 0 else @intCast(meta.st_size);
        out.type = nodeType(meta.st_mode);
        out_entry.* = true;
        return c.k_ra8_ok;
    }
    return c.k_ra8_err_invalid_state;
}

fn opDirClose(ctx: ?*anyopaque, dir_state: ?*anyopaque) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const directory: *c.posix_directory_state_t = @ptrCast(@alignCast(dir_state.?));
    return common.closeFd(&directory.fd);
}

fn opListdir(
    ctx: ?*anyopaque,
    path: ?[*:0]const u8,
    max_entries: u32,
    callback: c.fw_fs_list_fn_t,
    callback_ctx: ?*anyopaque,
    out_count: ?*u32,
    out_complete: ?*bool,
) callconv(.c) c.ra8_err_t {
    var directory: c.posix_directory_state_t = std.mem.zeroes(c.posix_directory_state_t);
    directory.fd = -1;
    const opened = opDirOpen(ctx, path, &directory, @sizeOf(c.posix_directory_state_t));
    if (opened != c.k_ra8_ok) return opened;
    var result: c.ra8_err_t = c.k_ra8_ok;
    out_complete.?.* = false;
    while (true) {
        var value: c.fw_fs_dirent_value_t = std.mem.zeroes(c.fw_fs_dirent_value_t);
        var present: bool = false;
        result = opDirNext(ctx, &directory, &value, &present);
        if (result != c.k_ra8_ok) break;
        if (!present) {
            out_complete.?.* = true;
            break;
        }
        if (out_count.?.* >= max_entries) break;
        const entry: c.fw_fs_dirent_t = .{
            .name = &value.name,
            .size_bytes = value.size_bytes,
            .name_bytes = value.name_bytes,
            .type = value.type,
        };
        var keep_going: bool = true;
        result = callback.?(callback_ctx, &entry, &keep_going);
        out_count.?.* += 1;
        if (result != c.k_ra8_ok or !keep_going) break;
    }
    const closed = opDirClose(ctx, &directory);
    return if (result == c.k_ra8_ok) closed else result;
}

fn opMkdir(ctx: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) c.ra8_err_t {
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    var parent_fd: c_int = -1;
    var leaf: [c.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path.?, &parent_fd, &leaf);
    if (parent != c.k_ra8_ok) return parent;
    const result = c.mkdirat(parent_fd, &leaf, @as(c.mode_t, c.k_posix_directory_mode));
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (result != 0) return common.mapErrno(saved_errno);
    return closed;
}

fn opUnlink(ctx: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) c.ra8_err_t {
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    var meta: c.struct_stat = std.mem.zeroes(c.struct_stat);
    var exists: bool = false;
    const stated = nativeStat(state, path.?, &meta, &exists);
    if (stated != c.k_ra8_ok) return stated;
    if (!exists) return c.k_ra8_err_not_found;
    if (common.isLnk(meta.st_mode)) return c.k_ra8_err_access_denied;
    if (!common.isReg(meta.st_mode)) return c.k_ra8_err_invalid_arg;

    var parent_fd: c_int = -1;
    var leaf: [c.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path.?, &parent_fd, &leaf);
    if (parent != c.k_ra8_ok) return parent;
    const result = c.unlinkat(parent_fd, &leaf, 0);
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (result != 0) return common.mapErrno(saved_errno);
    return closed;
}

fn opRmdir(ctx: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) c.ra8_err_t {
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    var meta: c.struct_stat = std.mem.zeroes(c.struct_stat);
    var exists: bool = false;
    const stated = nativeStat(state, path.?, &meta, &exists);
    if (stated != c.k_ra8_ok) return stated;
    if (!exists) return c.k_ra8_err_not_found;
    if (common.isLnk(meta.st_mode)) return c.k_ra8_err_access_denied;
    if (!common.isDir(meta.st_mode)) return c.k_ra8_err_invalid_arg;

    var parent_fd: c_int = -1;
    var leaf: [c.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path.?, &parent_fd, &leaf);
    if (parent != c.k_ra8_ok) return parent;
    const result = c.unlinkat(parent_fd, &leaf, c.AT_REMOVEDIR);
    const saved_errno = std.c._errno().*;
    const closed = common.closeFd(&parent_fd);
    if (result != 0) return common.mapErrno(saved_errno);
    return closed;
}

fn renameNoreplace(old_fd: c_int, old_leaf: [*:0]const u8, new_fd: c_int, new_leaf: [*:0]const u8) c.ra8_err_t {
    if (comptime builtin.os.tag == .linux) {
        if (c.syscall(@as(c_long, c.SYS_renameat2), old_fd, old_leaf, new_fd, new_leaf, k_rename_noreplace) == 0) {
            return c.k_ra8_ok;
        }
        const e = std.c._errno().*;
        return if (e == c.ENOSYS) c.k_ra8_err_not_supported else common.mapErrno(e);
    } else if (comptime builtin.os.tag.isDarwin()) {
        if (c.renameatx_np(old_fd, old_leaf, new_fd, new_leaf, c.RENAME_EXCL) == 0) {
            return c.k_ra8_ok;
        }
        const e = std.c._errno().*;
        return if (e == c.ENOSYS) c.k_ra8_err_not_supported else common.mapErrno(e);
    } else {
        return c.k_ra8_err_not_supported;
    }
}

fn renameOpened(old_fd: c_int, old_leaf: [*:0]const u8, new_fd: c_int, new_leaf: [*:0]const u8, replace: bool) c.ra8_err_t {
    var old_parent: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(old_fd, &old_parent) != 0) return common.mapErrno(std.c._errno().*);
    var new_parent: c.struct_stat = std.mem.zeroes(c.struct_stat);
    if (c.fstat(new_fd, &new_parent) != 0) return common.mapErrno(std.c._errno().*);
    if (old_parent.st_dev != new_parent.st_dev) return c.k_ra8_err_invalid_arg;
    if (!replace) return renameNoreplace(old_fd, old_leaf, new_fd, new_leaf);
    if (c.renameat(old_fd, old_leaf, new_fd, new_leaf) != 0) return common.mapErrno(std.c._errno().*);
    return c.k_ra8_ok;
}

fn renameValidateEndpoints(state: *c.fw_fs_posix_state_t, old_path: [*:0]const u8, new_path: [*:0]const u8) c.ra8_err_t {
    var source: c.struct_stat = std.mem.zeroes(c.struct_stat);
    var source_exists: bool = false;
    const stated = nativeStat(state, old_path, &source, &source_exists);
    if (stated != c.k_ra8_ok) return stated;
    if (!source_exists) return c.k_ra8_err_not_found;
    if (common.isLnk(source.st_mode)) return c.k_ra8_err_access_denied;
    var destination: c.struct_stat = std.mem.zeroes(c.struct_stat);
    var destination_exists: bool = false;
    const dst_stat = nativeStat(state, new_path, &destination, &destination_exists);
    if (dst_stat != c.k_ra8_ok) return dst_stat;
    if (destination_exists and common.isLnk(destination.st_mode)) return c.k_ra8_err_access_denied;
    return c.k_ra8_ok;
}

fn opRename(ctx: ?*anyopaque, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8, replace: bool) callconv(.c) c.ra8_err_t {
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    const validated = renameValidateEndpoints(state, old_path.?, new_path.?);
    if (validated != c.k_ra8_ok) return validated;
    var old_fd: c_int = -1;
    var new_fd: c_int = -1;
    var old_leaf: [c.k_posix_component_cap]u8 = undefined;
    var new_leaf: [c.k_posix_component_cap]u8 = undefined;
    var result = parentOpen(state, old_path.?, &old_fd, &old_leaf);
    if (result == c.k_ra8_ok) result = parentOpen(state, new_path.?, &new_fd, &new_leaf);
    if (result == c.k_ra8_ok) result = renameOpened(old_fd, @ptrCast(&old_leaf), new_fd, @ptrCast(&new_leaf), replace);
    if (old_fd >= 0) {
        const closed = common.closeFd(&old_fd);
        if (result == c.k_ra8_ok) result = closed;
    }
    if (new_fd >= 0) {
        const closed = common.closeFd(&new_fd);
        if (result == c.k_ra8_ok) result = closed;
    }
    return result;
}

fn opSpace(ctx: ?*anyopaque, out_opt: ?*c.fw_fs_space_t) callconv(.c) c.ra8_err_t {
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    var space: c.struct_statvfs = std.mem.zeroes(c.struct_statvfs);
    if (c.fstatvfs(state.root_fd, &space) != 0) return common.mapErrno(std.c._errno().*);
    const out = out_opt.?;
    out.total_bytes = @as(u64, space.f_blocks) * @as(u64, space.f_frsize);
    out.free_bytes = @as(u64, space.f_bavail) * @as(u64, space.f_frsize);
    out.used_bytes = out.total_bytes - (@as(u64, space.f_bfree) * @as(u64, space.f_frsize));
    return c.k_ra8_ok;
}

fn stageOpen(state: *c.fw_fs_posix_state_t, txn: *c.posix_transaction_state_t) c.ra8_err_t {
    var attempt: u16 = 0;
    while (attempt < c.k_posix_stage_attempts) : (attempt += 1) {
        state.transaction_id +%= 1;
        const named = common.stagePath(&txn.destination, state.transaction_id, &txn.stage);
        if (named != c.k_ra8_ok) return named;
        const opened = stream.streamOpen(
            state,
            @ptrCast(&txn.stage),
            c.k_fw_fs_open_create_new,
            &txn.file_state,
            @sizeOf(c.posix_file_state_t),
        );
        if (opened == c.k_ra8_ok) {
            txn.writer_open = true;
            txn.stage_exists = true;
            return c.k_ra8_ok;
        }
        if (opened != c.k_ra8_err_exists) return opened;
    }
    return c.k_ra8_err_no_mem;
}

fn opTxnBegin(
    ctx: ?*anyopaque,
    txn_state: ?*anyopaque,
    state_bytes: u32,
    destination: ?[*:0]const u8,
    policy: c.fw_fs_transaction_policy_t,
) callconv(.c) c.ra8_err_t {
    if (state_bytes < @sizeOf(c.posix_transaction_state_t)) return c.k_ra8_err_no_mem;
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    if (policy == c.k_fw_fs_txn_create_new and !state.atomic_noreplace) {
        return c.k_ra8_err_not_supported;
    }
    var dest_stat: c.fw_fs_stat_t = std.mem.zeroes(c.fw_fs_stat_t);
    const stated = opStat(state, destination, &dest_stat);
    if (stated != c.k_ra8_ok) return stated;
    if (dest_stat.type == c.k_fw_fs_node_symlink) return c.k_ra8_err_access_denied;
    if (dest_stat.type == c.k_fw_fs_node_directory) return c.k_ra8_err_invalid_arg;
    if (policy == c.k_fw_fs_txn_create_new and dest_stat.exists) return c.k_ra8_err_exists;

    const txn: *c.posix_transaction_state_t = @ptrCast(@alignCast(txn_state.?));
    txn.* = std.mem.zeroes(c.posix_transaction_state_t);
    txn.file_state.fd = -1;
    txn.policy = policy;
    const copied = common.copyPath(&txn.destination, destination.?);
    if (copied != c.k_ra8_ok) return copied;
    return stageOpen(state, txn);
}

fn opTxnWrite(
    ctx: ?*anyopaque,
    txn_state: ?*anyopaque,
    src: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) c.ra8_err_t {
    const txn: *c.posix_transaction_state_t = @ptrCast(@alignCast(txn_state.?));
    if (!txn.writer_open) return c.k_ra8_err_invalid_state;
    return stream.streamWrite(ctx, &txn.file_state, src, len, out_written);
}

fn opTxnSeek(ctx: ?*anyopaque, txn_state: ?*anyopaque, offset: u64) callconv(.c) c.ra8_err_t {
    const txn: *c.posix_transaction_state_t = @ptrCast(@alignCast(txn_state.?));
    if (!txn.writer_open) return c.k_ra8_err_invalid_state;
    var size: u64 = 0;
    const sized = stream.streamSize(ctx, &txn.file_state, &size);
    if (sized != c.k_ra8_ok) return sized;
    if (offset > size) return c.k_ra8_err_invalid_size;
    return stream.streamSeek(ctx, &txn.file_state, offset);
}

fn opTxnValidate(
    ctx: ?*anyopaque,
    txn_state: ?*anyopaque,
    validator: c.fw_fs_validate_fn_t,
    validator_ctx: ?*anyopaque,
) callconv(.c) c.ra8_err_t {
    const txn: *c.posix_transaction_state_t = @ptrCast(@alignCast(txn_state.?));
    if (!txn.writer_open) return c.k_ra8_err_invalid_state;
    const synced = stream.streamSync(ctx, &txn.file_state);
    if (synced != c.k_ra8_ok) return synced;
    const closed = stream.streamClose(ctx, &txn.file_state);
    txn.writer_open = false;
    if (closed != c.k_ra8_ok) return closed;
    const opened = stream.streamOpen(
        ctx,
        @ptrCast(&txn.stage),
        c.k_fw_fs_open_read,
        &txn.file_state,
        @sizeOf(c.posix_file_state_t),
    );
    if (opened != c.k_ra8_ok) return opened;
    var staged: c.fw_fs_file_t = .{
        .iface = stream.iface(),
        .ctx = ctx,
        .state = &txn.file_state,
        .state_bytes = @sizeOf(c.posix_file_state_t),
        .is_open = true,
    };
    const checked = validator.?(validator_ctx, &staged);
    const shut = c.fw_fs_close(&staged);
    return if (checked != c.k_ra8_ok) checked else shut;
}

fn parentSync(state: *c.fw_fs_posix_state_t, path: [*:0]const u8) c.ra8_err_t {
    var parent_fd: c_int = -1;
    var leaf: [c.k_posix_component_cap]u8 = undefined;
    const parent = parentOpen(state, path, &parent_fd, &leaf);
    if (parent != c.k_ra8_ok) return parent;
    var result: c.ra8_err_t = c.k_ra8_ok;
    if (c.fsync(parent_fd) != 0) result = common.mapErrno(std.c._errno().*);
    const closed = common.closeFd(&parent_fd);
    return if (result == c.k_ra8_ok) closed else result;
}

fn opTxnCommit(ctx: ?*anyopaque, txn_state: ?*anyopaque, out_published: ?*bool) callconv(.c) c.ra8_err_t {
    const state: *c.fw_fs_posix_state_t = @ptrCast(@alignCast(ctx.?));
    const txn: *c.posix_transaction_state_t = @ptrCast(@alignCast(txn_state.?));
    if (txn.writer_open) return c.k_ra8_err_invalid_state;
    const replace = txn.policy == c.k_fw_fs_txn_replace_atomic;
    const renamed = opRename(state, @ptrCast(&txn.stage), @ptrCast(&txn.destination), replace);
    if (renamed != c.k_ra8_ok) return renamed;
    txn.stage_exists = false;
    out_published.?.* = true;
    return parentSync(state, @ptrCast(&txn.destination));
}

fn opTxnAbort(ctx: ?*anyopaque, txn_state: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const txn: *c.posix_transaction_state_t = @ptrCast(@alignCast(txn_state.?));
    var first: c.ra8_err_t = c.k_ra8_ok;
    if (txn.writer_open) {
        first = stream.streamClose(ctx, &txn.file_state);
        txn.writer_open = false;
    }
    if (txn.stage_exists) {
        const removed = opUnlink(ctx, @ptrCast(&txn.stage));
        if (first == c.k_ra8_ok) first = removed;
        if (removed == c.k_ra8_ok) txn.stage_exists = false;
    }
    return first;
}

const s_namespace_iface: c.fw_fs_namespace_iface_t = .{
    .stat = opStat,
    .listdir = opListdir,
    .dir_open = opDirOpen,
    .dir_next = opDirNext,
    .dir_close = opDirClose,
    .mkdir = opMkdir,
    .unlink = opUnlink,
    .rmdir = opRmdir,
    .rename = opRename,
    .space = opSpace,
};

const s_transaction_iface: c.fw_fs_transaction_iface_t = .{
    .begin = opTxnBegin,
    .write = opTxnWrite,
    .seek = opTxnSeek,
    .validate = opTxnValidate,
    .commit = opTxnCommit,
    .abort = opTxnAbort,
};

pub fn bindInterfaces(
    out: *c.fw_fs_t,
    state: *c.fw_fs_posix_state_t,
    caps: *const c.fw_fs_caps_t,
) c.ra8_err_t {
    return c.fw_fs_bind(out, &s_namespace_iface, stream.iface(), &s_transaction_iface, state, caps);
}

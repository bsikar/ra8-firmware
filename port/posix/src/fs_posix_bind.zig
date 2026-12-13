//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Lifecycle and capability binding for the hosted POSIX filesystem
//! (was fw_if_fs_posix_bind.c).

const builtin = @import("builtin");
const std = @import("std");
const common = @import("fs_posix_common.zig");
const ops = @import("fs_posix_ops.zig");
const c = common.c;

const k_probe_absent_source: [*:0]const u8 = ".ra8_fs_noreplace_probe_src";
const k_probe_absent_target: [*:0]const u8 = ".ra8_fs_noreplace_probe_dst";
const k_rename_noreplace: c_uint = if (@hasDecl(c, "RENAME_NOREPLACE")) c.RENAME_NOREPLACE else (1 << 0);

fn atomicNoreplaceAvailable(root_fd: c_int) bool {
    if (comptime builtin.os.tag == .linux) {
        std.c._errno().* = 0;
        const result = c.syscall(
            @as(c_long, c.SYS_renameat2),
            root_fd,
            k_probe_absent_source,
            root_fd,
            k_probe_absent_target,
            k_rename_noreplace,
        );
        if (result != -1) return false;
        return std.c._errno().* == c.ENOENT;
    } else if (comptime builtin.os.tag.isDarwin()) {
        std.c._errno().* = 0;
        const result = c.renameatx_np(root_fd, k_probe_absent_source, root_fd, k_probe_absent_target, c.RENAME_EXCL);
        if (result != -1) return false;
        return std.c._errno().* == c.ENOENT;
    } else {
        return false;
    }
}

fn rootBaseOpen(path: [*:0]const u8, out_cursor: *[*:0]const u8, out_fd: *c_int) c.ra8_err_t {
    out_cursor.* = path;
    out_fd.* = -1;
    if (path[0] == 0) return c.k_ra8_err_invalid_arg;
    const anchor: [*:0]const u8 = if (path[0] == '/') "/" else ".";
    const opened = c.open(anchor, c.O_RDONLY | c.O_DIRECTORY | common.o_cloexec | common.o_nofollow);
    if (opened < 0) return common.mapErrno(std.c._errno().*);
    out_fd.* = opened;
    return c.k_ra8_ok;
}

fn rootSkipSlashes(cursor: *[*:0]const u8, consumed: *u16) c.ra8_err_t {
    while (cursor.*[0] == '/') {
        if (consumed.* >= c.k_fw_fs_path_cap - 1) return c.k_ra8_err_invalid_size;
        cursor.* = @ptrCast(cursor.* + 1);
        consumed.* += 1;
    }
    return c.k_ra8_ok;
}

fn rootNameCopy(cursor: *[*:0]const u8, consumed: *u16, out_component: [*]u8) c.ra8_err_t {
    var length: u16 = 0;
    var status: c.ra8_err_t = c.k_ra8_ok;
    while (length < c.k_posix_component_cap) {
        const value = cursor.*[0];
        if (value == '/' or value == 0) break;
        if (length >= c.k_posix_component_cap - 1 or consumed.* >= c.k_fw_fs_path_cap - 1) {
            status = c.k_ra8_err_invalid_size;
            break;
        }
        out_component[length] = value;
        length += 1;
        cursor.* = @ptrCast(cursor.* + 1);
        consumed.* += 1;
    }
    out_component[length] = 0;
    return status;
}

fn rootComponentScan(
    cursor: *[*:0]const u8,
    consumed: *u16,
    out_component: [*]u8,
    out_end: *bool,
) c.ra8_err_t {
    out_end.* = false;
    out_component[0] = 0;
    var status = rootSkipSlashes(cursor, consumed);
    if (status == c.k_ra8_ok) {
        if (cursor.*[0] == 0) {
            out_end.* = true;
        } else {
            status = rootNameCopy(cursor, consumed, out_component);
        }
    }
    return status;
}

fn rootOpenStep(current: *c_int, component: [*:0]const u8) c.ra8_err_t {
    var next: c_int = -1;
    var status = ops.componentOpen(current.*, component, &next);
    if (status == c.k_ra8_ok) {
        const closed = common.closeFd(current);
        if (closed != c.k_ra8_ok) {
            status = common.closeFdPreserve(&next, closed);
        } else {
            current.* = next;
            next = -1;
        }
    }
    if (next >= 0) {
        status = common.closeFdPreserve(&next, status);
    }
    return status;
}

fn rootWalk(
    cursor: *[*:0]const u8,
    consumed: *u16,
    current: *c_int,
    out_complete: *bool,
) c.ra8_err_t {
    var status: c.ra8_err_t = c.k_ra8_ok;
    out_complete.* = false;
    var component: u16 = 0;
    while (component < c.k_fw_fs_path_cap) : (component += 1) {
        var name: [c.k_posix_component_cap]u8 = undefined;
        var end: bool = false;
        status = rootComponentScan(cursor, consumed, &name, &end);
        if (status != c.k_ra8_ok) break;
        if (end) {
            out_complete.* = true;
            break;
        }
        if (!std.mem.eql(u8, std.mem.span(@as([*:0]const u8, @ptrCast(&name))), ".")) {
            status = rootOpenStep(current, @ptrCast(&name));
            if (status != c.k_ra8_ok) break;
        }
    }
    return status;
}

fn rootOpen(path: [*:0]const u8, out_fd: *c_int) c.ra8_err_t {
    var cursor: [*:0]const u8 = path;
    var current: c_int = -1;
    var consumed: u16 = 0;
    var complete: bool = false;
    out_fd.* = -1;
    var status = rootBaseOpen(path, &cursor, &current);
    if (status == c.k_ra8_ok) {
        status = rootWalk(&cursor, &consumed, &current, &complete);
    }
    if (status == c.k_ra8_ok) {
        if (!complete) {
            status = c.k_ra8_err_invalid_size;
        } else {
            out_fd.* = current;
            current = -1;
        }
    }
    if (current >= 0) {
        const closed = common.closeFd(&current);
        if (status == c.k_ra8_ok) status = closed;
    }
    return status;
}

fn stateReset(state: *c.fw_fs_posix_state_t) void {
    state.root_fd = -1;
    state.transaction_id = 0;
    state.removable_media = false;
    state.atomic_noreplace = false;
    state.initialized = false;
}

fn buildCaps(state: *const c.fw_fs_posix_state_t) c.fw_fs_caps_t {
    var flags: u32 = @as(u32, c.k_fw_fs_cap_namespace) |
        @as(u32, c.k_fw_fs_cap_stream) |
        @as(u32, c.k_fw_fs_cap_space_query) |
        @as(u32, c.k_fw_fs_cap_same_volume_rename) |
        @as(u32, c.k_fw_fs_cap_atomic_replace) |
        @as(u32, c.k_fw_fs_cap_create_exclusive) |
        @as(u32, c.k_fw_fs_cap_file_sync) |
        @as(u32, c.k_fw_fs_cap_durable_file_sync) |
        @as(u32, c.k_fw_fs_cap_durable_directory_sync) |
        @as(u32, c.k_fw_fs_cap_transactions) |
        @as(u32, c.k_fw_fs_cap_symlinks) |
        @as(u32, c.k_fw_fs_cap_rejects_symlink_walk) |
        @as(u32, c.k_fw_fs_cap_modified_time) |
        @as(u32, c.k_fw_fs_cap_accessed_time);
    if (comptime builtin.os.tag.isDarwin()) {
        flags |= @as(u32, c.k_fw_fs_cap_created_time);
    }
    if (state.atomic_noreplace) {
        flags |= @as(u32, c.k_fw_fs_cap_atomic_noreplace);
    }
    if (state.removable_media) {
        flags |= @as(u32, c.k_fw_fs_cap_removable_media);
    }
    return .{
        .max_file_bytes = std.math.maxInt(i64),
        .flags = flags,
        .file_workspace_bytes = @sizeOf(c.posix_file_state_t),
        .directory_workspace_bytes = @sizeOf(c.posix_directory_state_t),
        .transaction_workspace_bytes = @sizeOf(c.posix_transaction_state_t),
        .path_max_bytes = c.k_fw_fs_path_cap,
        .name_max_bytes = c.k_posix_component_cap - 1,
        .max_open_files = c.k_posix_max_open_files,
        .max_open_directories = c.k_posix_max_open_files,
        .file_workspace_align = @alignOf(c.posix_file_state_t),
        .directory_workspace_align = @alignOf(c.posix_directory_state_t),
        .transaction_workspace_align = @alignOf(c.posix_transaction_state_t),
    };
}

pub fn init(
    out_opt: ?*c.fw_fs_t,
    state_opt: ?*c.fw_fs_posix_state_t,
    cfg_opt: ?*const c.fw_fs_posix_cfg_t,
) callconv(.c) c.ra8_err_t {
    const out = out_opt orelse return c.k_ra8_err_null_ptr;
    const state = state_opt orelse return c.k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return c.k_ra8_err_null_ptr;
    const root_path = cfg.root_path orelse return c.k_ra8_err_null_ptr;
    if (state.initialized) return c.k_ra8_err_exists;

    stateReset(state);
    var root: c_int = -1;
    const root_status = rootOpen(root_path, &root);
    if (root_status != c.k_ra8_ok) return root_status;

    state.root_fd = root;
    state.transaction_id = 0;
    state.removable_media = cfg.removable_media;
    state.atomic_noreplace = atomicNoreplaceAvailable(root);
    state.initialized = true;
    const caps = buildCaps(state);
    const bound = ops.bindInterfaces(out, state, &caps);
    if (bound != c.k_ra8_ok) {
        _ = deinit(state);
    }
    return bound;
}

pub fn deinit(state_opt: ?*c.fw_fs_posix_state_t) callconv(.c) c.ra8_err_t {
    const state = state_opt orelse return c.k_ra8_err_null_ptr;
    if (!state.initialized) return c.k_ra8_err_not_initialized;
    const status = common.closeFd(&state.root_fd);
    stateReset(state);
    return status;
}

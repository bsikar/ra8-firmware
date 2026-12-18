//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Lifecycle and capability binding for the hosted POSIX filesystem
//! (was fw_if_fs_posix_bind.c).

const builtin = @import("builtin");
const std = @import("std");
const common = @import("fs_posix_common.zig");
const ops = @import("fs_posix_ops.zig");
const t = common.t;
const sys = common.sys;

const k_probe_absent_source: [*:0]const u8 = ".ra8_fs_noreplace_probe_src";
const k_probe_absent_target: [*:0]const u8 = ".ra8_fs_noreplace_probe_dst";

fn atomicNoreplaceAvailable(root_fd: c_int) bool {
    if (comptime builtin.os.tag == .linux) {
        std.c._errno().* = 0;
        const result = sys.syscall(
            @as(c_long, @backingInt(std.c.SYS.renameat2)),
            root_fd,
            k_probe_absent_source,
            root_fd,
            k_probe_absent_target,
            sys.rename_noreplace_flag,
        );
        if (result != -1) return false;
        return std.c._errno().* == @backingInt(std.c.E.NOENT);
    } else if (comptime builtin.os.tag.isDarwin()) {
        std.c._errno().* = 0;
        const result = std.c.renameatx_np(
            root_fd,
            k_probe_absent_source,
            root_fd,
            k_probe_absent_target,
            .{ .EXCL = true },
        );
        if (result != -1) return false;
        return std.c._errno().* == @backingInt(std.c.E.NOENT);
    } else {
        return false;
    }
}

fn rootBaseOpen(path: [*:0]const u8, out_cursor: *[*:0]const u8, out_fd: *c_int) t.ra8_err_t {
    out_cursor.* = path;
    out_fd.* = -1;
    if (path[0] == 0) return t.k_ra8_err_invalid_arg;
    const anchor: [*:0]const u8 = if (path[0] == '/') "/" else ".";
    const opened = std.c.open(anchor, common.dir_open_flags);
    if (opened < 0) return common.mapErrno(std.c._errno().*);
    out_fd.* = opened;
    return t.k_ra8_ok;
}

fn rootSkipSlashes(cursor: *[*:0]const u8, consumed: *u16) t.ra8_err_t {
    while (cursor.*[0] == '/') {
        if (consumed.* >= t.k_fw_fs_path_cap - 1) return t.k_ra8_err_invalid_size;
        cursor.* = @ptrCast(cursor.* + 1);
        consumed.* += 1;
    }
    return t.k_ra8_ok;
}

fn rootNameCopy(cursor: *[*:0]const u8, consumed: *u16, out_component: [*]u8) t.ra8_err_t {
    var length: u16 = 0;
    var status: t.ra8_err_t = t.k_ra8_ok;
    while (length < t.k_posix_component_cap) {
        const value = cursor.*[0];
        if (value == '/' or value == 0) break;
        if (length >= t.k_posix_component_cap - 1 or consumed.* >= t.k_fw_fs_path_cap - 1) {
            status = t.k_ra8_err_invalid_size;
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
) t.ra8_err_t {
    out_end.* = false;
    out_component[0] = 0;
    var status = rootSkipSlashes(cursor, consumed);
    if (status == t.k_ra8_ok) {
        if (cursor.*[0] == 0) {
            out_end.* = true;
        } else {
            status = rootNameCopy(cursor, consumed, out_component);
        }
    }
    return status;
}

fn rootOpenStep(current: *c_int, component: [*:0]const u8) t.ra8_err_t {
    var next: c_int = -1;
    var status = ops.componentOpen(current.*, component, &next);
    if (status == t.k_ra8_ok) {
        const closed = common.closeFd(current);
        if (closed != t.k_ra8_ok) {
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
) t.ra8_err_t {
    var status: t.ra8_err_t = t.k_ra8_ok;
    out_complete.* = false;
    var component: u16 = 0;
    while (component < t.k_fw_fs_path_cap) : (component += 1) {
        var name: [t.k_posix_component_cap]u8 = undefined;
        var end: bool = false;
        status = rootComponentScan(cursor, consumed, &name, &end);
        if (status != t.k_ra8_ok) break;
        if (end) {
            out_complete.* = true;
            break;
        }
        if (!std.mem.eql(u8, std.mem.span(@as([*:0]const u8, @ptrCast(&name))), ".")) {
            status = rootOpenStep(current, @ptrCast(&name));
            if (status != t.k_ra8_ok) break;
        }
    }
    return status;
}

fn rootOpen(path: [*:0]const u8, out_fd: *c_int) t.ra8_err_t {
    var cursor: [*:0]const u8 = path;
    var current: c_int = -1;
    var consumed: u16 = 0;
    var complete: bool = false;
    out_fd.* = -1;
    var status = rootBaseOpen(path, &cursor, &current);
    if (status == t.k_ra8_ok) {
        status = rootWalk(&cursor, &consumed, &current, &complete);
    }
    if (status == t.k_ra8_ok) {
        if (!complete) {
            status = t.k_ra8_err_invalid_size;
        } else {
            out_fd.* = current;
            current = -1;
        }
    }
    if (current >= 0) {
        const closed = common.closeFd(&current);
        if (status == t.k_ra8_ok) status = closed;
    }
    return status;
}

fn stateReset(state: *t.fw_fs_posix_state_t) void {
    state.root_fd = -1;
    state.transaction_id = 0;
    state.removable_media = false;
    state.atomic_noreplace = false;
    state.initialized = false;
}

fn buildCaps(state: *const t.fw_fs_posix_state_t) t.fw_fs_caps_t {
    var flags: u32 = t.k_fw_fs_cap_namespace |
        t.k_fw_fs_cap_stream |
        t.k_fw_fs_cap_space_query |
        t.k_fw_fs_cap_same_volume_rename |
        t.k_fw_fs_cap_atomic_replace |
        t.k_fw_fs_cap_create_exclusive |
        t.k_fw_fs_cap_file_sync |
        t.k_fw_fs_cap_durable_file_sync |
        t.k_fw_fs_cap_durable_directory_sync |
        t.k_fw_fs_cap_transactions |
        t.k_fw_fs_cap_symlinks |
        t.k_fw_fs_cap_rejects_symlink_walk |
        t.k_fw_fs_cap_modified_time |
        t.k_fw_fs_cap_accessed_time;
    if (comptime builtin.os.tag.isDarwin()) {
        flags |= t.k_fw_fs_cap_created_time;
    }
    if (state.atomic_noreplace) flags |= t.k_fw_fs_cap_atomic_noreplace;
    if (state.removable_media) flags |= t.k_fw_fs_cap_removable_media;
    return .{
        .max_file_bytes = std.math.maxInt(i64),
        .flags = flags,
        .file_workspace_bytes = @sizeOf(t.posix_file_state_t),
        .directory_workspace_bytes = @sizeOf(t.posix_directory_state_t),
        .transaction_workspace_bytes = @sizeOf(t.posix_transaction_state_t),
        .path_max_bytes = t.k_fw_fs_path_cap,
        .name_max_bytes = t.k_posix_component_cap - 1,
        .max_open_files = t.k_posix_max_open_files,
        .max_open_directories = t.k_posix_max_open_files,
        .file_workspace_align = @alignOf(t.posix_file_state_t),
        .directory_workspace_align = @alignOf(t.posix_directory_state_t),
        .transaction_workspace_align = @alignOf(t.posix_transaction_state_t),
    };
}

pub fn init(
    out_opt: ?*t.fw_fs_t,
    state_opt: ?*t.fw_fs_posix_state_t,
    cfg_opt: ?*const t.fw_fs_posix_cfg_t,
) callconv(.c) t.ra8_err_t {
    const out = out_opt orelse return t.k_ra8_err_null_ptr;
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    const cfg = cfg_opt orelse return t.k_ra8_err_null_ptr;
    const root_path = cfg.root_path orelse return t.k_ra8_err_null_ptr;
    if (state.initialized) return t.k_ra8_err_exists;

    stateReset(state);
    var root: c_int = -1;
    const root_status = rootOpen(root_path, &root);
    if (root_status != t.k_ra8_ok) return root_status;

    state.root_fd = root;
    state.transaction_id = 0;
    state.removable_media = cfg.removable_media;
    state.atomic_noreplace = atomicNoreplaceAvailable(root);
    state.initialized = true;
    const caps = buildCaps(state);
    const bound = ops.bindInterfaces(out, state, &caps);
    if (bound != t.k_ra8_ok) {
        _ = deinit(state);
    }
    return bound;
}

pub fn deinit(state_opt: ?*t.fw_fs_posix_state_t) callconv(.c) t.ra8_err_t {
    const state = state_opt orelse return t.k_ra8_err_null_ptr;
    if (!state.initialized) return t.k_ra8_err_not_initialized;
    const status = common.closeFd(&state.root_fd);
    stateReset(state);
    return status;
}

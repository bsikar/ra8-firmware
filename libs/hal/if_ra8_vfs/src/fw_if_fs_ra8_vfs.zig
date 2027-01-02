//! ABI surface of the `fw_if_fs` adapter over one bound `ra8_io_vfs` mount.
//!
//! The public header is unchanged: this file exports `fw_fs_ra8_vfs_init` and
//! nothing else, exactly as the C translation unit did. The three vtables and
//! their operations stay file-private, which is what `static` bought in C.

const std = @import("std");
pub const core = @import("internal/root.zig");
const fw_if_fs = @import("fw_if_api").fs;
const fw_fs = @import("fw_fs");
const ra8_io = @import("ra8_io");

// Mirrors of the types this adapter is handed across the C boundary.

pub const Backend = fw_fs.Backend;
pub const Mount = fw_fs.Mount;

/// fw_fs_namespace_iface.
pub const NamespaceIface = extern struct {
    stat: ?*const fn (?*anyopaque, [*:0]const u8, *core.Stat) u16,
    listdir: ?*const fn (
        ?*anyopaque,
        [*:0]const u8,
        u32,
        core.ListFn,
        ?*anyopaque,
        *u32,
        *bool,
    ) u16,
    dir_open: ?*const fn (?*anyopaque, [*:0]const u8, ?*anyopaque, u32) u16,
    dir_next: ?*const fn (?*anyopaque, ?*anyopaque, *core.DirentValue, *bool) u16,
    dir_close: ?*const fn (?*anyopaque, ?*anyopaque) u16,
    mkdir: ?*const fn (?*anyopaque, [*:0]const u8) u16,
    unlink: ?*const fn (?*anyopaque, [*:0]const u8) u16,
    rmdir: ?*const fn (?*anyopaque, [*:0]const u8) u16,
    rename: ?*const fn (?*anyopaque, [*:0]const u8, [*:0]const u8, bool) u16,
    space: ?*const fn (?*anyopaque, *core.Space) u16,
};

/// fw_fs_stream_iface.
pub const StreamIface = extern struct {
    open: ?*const fn (?*anyopaque, [*:0]const u8, u8, ?*anyopaque, u32) u16,
    read: ?*const fn (?*anyopaque, ?*anyopaque, [*]u8, u32, *u32) u16,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) u16,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) u16,
    tell: ?*const fn (?*anyopaque, ?*anyopaque, *u64) u16,
    size: ?*const fn (?*anyopaque, ?*anyopaque, *u64) u16,
    sync: ?*const fn (?*anyopaque, ?*anyopaque) u16,
    close: ?*const fn (?*anyopaque, ?*anyopaque) u16,
};

/// fw_fs_transaction_iface.
pub const TransactionIface = extern struct {
    begin: ?*const fn (?*anyopaque, ?*anyopaque, u32, [*:0]const u8, u8) u16,
    write: ?*const fn (?*anyopaque, ?*anyopaque, [*]const u8, u32, *u32) u16,
    seek: ?*const fn (?*anyopaque, ?*anyopaque, u64) u16,
    validate: ?*const fn (?*anyopaque, ?*anyopaque, ValidateFn, ?*anyopaque) u16,
    commit: ?*const fn (?*anyopaque, ?*anyopaque, *bool) u16,
    abort: ?*const fn (?*anyopaque, ?*anyopaque) u16,
};

/// ABI type `File`.
pub const File = extern struct {
    iface: ?*const StreamIface = null,
    ctx: ?*anyopaque = null,
    state: ?*anyopaque = null,
    state_bytes: u32 = 0,
    is_open: bool = false,
};

/// ABI type `ValidateFn`.
pub const ValidateFn = *const fn (?*anyopaque, *File) u16;

/// ABI type `Namespace`.
pub const Namespace = extern struct {
    iface: ?*const NamespaceIface = null,
    ctx: ?*anyopaque = null,
    caps: core.Caps = .{},
};

/// ABI type `StreamPort`.
pub const StreamPort = extern struct {
    iface: ?*const StreamIface = null,
    ctx: ?*anyopaque = null,
    caps: core.Caps = .{},
};

/// ABI type `TransactionPort`.
pub const TransactionPort = extern struct {
    iface: ?*const TransactionIface = null,
    ctx: ?*anyopaque = null,
    caps: core.Caps = .{},
};

/// fw_fs, one complete composition-root binding.
pub const Fs = extern struct {
    names: Namespace = .{},
    streams: StreamPort = .{},
    transactions: TransactionPort = .{},
    caps: core.Caps = .{},
};

/// ABI type `Config`.
pub const Config = extern struct {
    mount_name: ?[*:0]const u8 = null,
    mount: ?*Mount = null,
    removable_media: bool = false,
};

/// fw_fs_ra8_vfs_state, the caller-owned adapter context.
pub const State = extern struct {
    mount_name: [core.io_vfs_name_max]u8 = @splat(0),
    path_a: [core.full_path_cap]u8 = @splat(0),
    path_b: [core.full_path_cap]u8 = @splat(0),
    mount: ?*Mount = null,
    directory_workspace_bytes: u32 = 0,
    transaction_id: u32 = 0,
    max_open_directories: u16 = 0,
    directory_workspace_align: u8 = 0,
    removable_media: bool = false,
};

// Zig DI seams below the adapter: default to direct Zig calls into
// `ra8_io`, `fw_fs`, and `fw_if_api.fs`, and allow test injection without
// link-time symbol interposition.

pub const Hooks = struct {
    vfs_mkdir: *const fn ([*:0]const u8) u16 = defaultVfsMkdir,
    vfs_unlink: *const fn ([*:0]const u8) u16 = defaultVfsUnlink,
    vfs_rmdir: *const fn ([*:0]const u8) u16 = defaultVfsRmdir,
    vfs_stat: *const fn ([*:0]const u8, *core.NativeStat) u16 = defaultVfsStat,
    vfs_open: *const fn ([*:0]const u8, u8, *?*anyopaque) u16 = defaultVfsOpen,
    vfs_rename: *const fn ([*:0]const u8, [*:0]const u8) u16 = defaultVfsRename,
    vfs_listdir: *const fn ([*:0]const u8, *const fn ([*:0]const u8, u8, u64, ?*anyopaque) void, ?*anyopaque) u16 = defaultVfsListdir,
    vfs_free_space: *const fn ([*:0]const u8, *core.NativeSpace) u16 = defaultVfsFreeSpace,
    vfs_dir_requirements: *const fn ([*:0]const u8, *u32, *u8, *u16) u16 = defaultVfsDirRequirements,
    vfs_dir_open: *const fn ([*:0]const u8, *core.NativeDir, ?*anyopaque, u32) u16 = defaultVfsDirOpen,
    vfs_dir_next: *const fn (*core.NativeDir, *core.NativeDirent, *bool) u16 = defaultVfsDirNext,
    vfs_dir_close: *const fn (*core.NativeDir) u16 = defaultVfsDirClose,
    fs_read: *const fn (?*anyopaque, [*]u8, u32, *u32) u16 = defaultFsRead,
    fs_write: *const fn (?*anyopaque, [*]const u8, u32) u16 = defaultFsWrite,
    fs_seek: *const fn (?*anyopaque, u64) u16 = defaultFsSeek,
    fs_tell: *const fn (?*anyopaque, *u64) u16 = defaultFsTell,
    fs_size: *const fn (?*anyopaque, *u64) u16 = defaultFsSize,
    fs_close: *const fn (?*anyopaque) u16 = defaultFsClose,
    if_fs_bind: *const fn (*Fs, *const NamespaceIface, *const StreamIface, *const TransactionIface, ?*anyopaque, *const core.Caps) u16 = defaultIfFsBind,
    if_fs_close: *const fn (*File) u16 = defaultIfFsClose,

    fn defaultVfsMkdir(path: [*:0]const u8) u16 {
        return ra8_io.abi.ra8_io_vfs_mkdir(path);
    }
    fn defaultVfsUnlink(path: [*:0]const u8) u16 {
        return ra8_io.abi.ra8_io_vfs_unlink(path);
    }
    fn defaultVfsRmdir(path: [*:0]const u8) u16 {
        return ra8_io.abi.ra8_io_vfs_rmdir(path);
    }
    fn defaultVfsStat(path: [*:0]const u8, out: *core.NativeStat) u16 {
        return ra8_io.abi.ra8_io_vfs_stat(path, out);
    }
    fn defaultVfsOpen(path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) u16 {
        return ra8_io.abi.ra8_io_vfs_open(path, mode, out_file);
    }
    fn defaultVfsRename(old_path: [*:0]const u8, new_path: [*:0]const u8) u16 {
        return ra8_io.abi.ra8_io_vfs_rename(old_path, new_path);
    }
    fn defaultVfsListdir(path: [*:0]const u8, cb: *const fn ([*:0]const u8, u8, u64, ?*anyopaque) void, ctx: ?*anyopaque) u16 {
        return ra8_io.abi.ra8_io_vfs_listdir(path, cb, ctx);
    }
    fn defaultVfsFreeSpace(name: [*:0]const u8, out: *core.NativeSpace) u16 {
        return ra8_io.abi.ra8_io_vfs_free_space(name, out);
    }
    fn defaultVfsDirRequirements(path: [*:0]const u8, out_state_bytes: *u32, out_state_align: *u8, out_max_open: *u16) u16 {
        return ra8_io.abi.ra8_io_vfs_dir_requirements(path, out_state_bytes, out_state_align, out_max_open);
    }
    fn defaultVfsDirOpen(path: [*:0]const u8, directory: *core.NativeDir, workspace: ?*anyopaque, workspace_bytes: u32) u16 {
        return ra8_io.abi.ra8_io_vfs_dir_open(path, directory, workspace, workspace_bytes);
    }
    fn defaultVfsDirNext(directory: *core.NativeDir, out: *core.NativeDirent, out_entry: *bool) u16 {
        return ra8_io.abi.ra8_io_vfs_dir_next(directory, out, out_entry);
    }
    fn defaultVfsDirClose(directory: *core.NativeDir) u16 {
        return ra8_io.abi.ra8_io_vfs_dir_close(directory);
    }
    fn defaultFsRead(file: ?*anyopaque, buf: [*]u8, max_len: u32, got_len: *u32) u16 {
        return fw_fs.abi.ra8_fs_read(@ptrCast(file), buf, max_len, got_len);
    }
    fn defaultFsWrite(file: ?*anyopaque, buf: [*]const u8, length: u32) u16 {
        return fw_fs.abi.ra8_fs_write(@ptrCast(file), buf, length);
    }
    fn defaultFsSeek(file: ?*anyopaque, offset_bytes: u64) u16 {
        return fw_fs.abi.ra8_fs_seek(@ptrCast(file), offset_bytes);
    }
    fn defaultFsTell(file: ?*anyopaque, out_offset: *u64) u16 {
        return fw_fs.abi.ra8_fs_tell(@ptrCast(file), out_offset);
    }
    fn defaultFsSize(file: ?*anyopaque, out_bytes: *u64) u16 {
        return fw_fs.abi.ra8_fs_size(@ptrCast(file), out_bytes);
    }
    fn defaultFsClose(file: ?*anyopaque) u16 {
        return fw_fs.abi.ra8_fs_close(@ptrCast(file));
    }
    fn defaultIfFsBind(out: *Fs, namespace_iface: *const NamespaceIface, stream_iface: *const StreamIface, transaction_iface: *const TransactionIface, ctx: ?*anyopaque, caps: *const core.Caps) u16 {
        return fw_if_fs.abi.fw_fs_bind(@ptrCast(out), @ptrCast(namespace_iface), @ptrCast(stream_iface), @ptrCast(transaction_iface), ctx, @ptrCast(caps));
    }
    fn defaultIfFsClose(file: *File) u16 {
        return fw_if_fs.abi.fw_fs_close(@ptrCast(file));
    }
};

var hooks: Hooks = .{};

pub fn setHooks(next: Hooks) void {
    hooks = next;
}

pub fn resetHooks() void {
    hooks = .{};
}

fn ra8_io_vfs_mkdir(path: [*:0]const u8) u16 {
    return hooks.vfs_mkdir(path);
}
fn ra8_io_vfs_unlink(path: [*:0]const u8) u16 {
    return hooks.vfs_unlink(path);
}
fn ra8_io_vfs_rmdir(path: [*:0]const u8) u16 {
    return hooks.vfs_rmdir(path);
}
inline fn ra8_io_vfs_stat(path: [*:0]const u8, out: *core.NativeStat) u16 {
    return hooks.vfs_stat(path, out);
}
inline fn ra8_io_vfs_open(path: [*:0]const u8, mode: u8, out_file: *?*anyopaque) u16 {
    return hooks.vfs_open(path, mode, out_file);
}
inline fn ra8_io_vfs_rename(old_path: [*:0]const u8, new_path: [*:0]const u8) u16 {
    return hooks.vfs_rename(old_path, new_path);
}
inline fn ra8_io_vfs_listdir(path: [*:0]const u8, cb: *const fn ([*:0]const u8, u8, u64, ?*anyopaque) void, ctx: ?*anyopaque) u16 {
    return hooks.vfs_listdir(path, cb, ctx);
}
inline fn ra8_io_vfs_free_space(name: [*:0]const u8, out: *core.NativeSpace) u16 {
    return hooks.vfs_free_space(name, out);
}
inline fn ra8_io_vfs_dir_requirements(path: [*:0]const u8, out_state_bytes: *u32, out_state_align: *u8, out_max_open: *u16) u16 {
    return hooks.vfs_dir_requirements(path, out_state_bytes, out_state_align, out_max_open);
}
inline fn ra8_io_vfs_dir_open(path: [*:0]const u8, directory: *core.NativeDir, workspace: ?*anyopaque, workspace_bytes: u32) u16 {
    return hooks.vfs_dir_open(path, directory, workspace, workspace_bytes);
}
inline fn ra8_io_vfs_dir_next(directory: *core.NativeDir, out: *core.NativeDirent, out_entry: *bool) u16 {
    return hooks.vfs_dir_next(directory, out, out_entry);
}
inline fn ra8_io_vfs_dir_close(directory: *core.NativeDir) u16 {
    return hooks.vfs_dir_close(directory);
}
inline fn ra8_fs_read(file: ?*anyopaque, buf: [*]u8, max_len: u32, got_len: *u32) u16 {
    return hooks.fs_read(file, buf, max_len, got_len);
}
inline fn ra8_fs_write(file: ?*anyopaque, buf: [*]const u8, length: u32) u16 {
    return hooks.fs_write(file, buf, length);
}
inline fn ra8_fs_seek(file: ?*anyopaque, offset_bytes: u64) u16 {
    return hooks.fs_seek(file, offset_bytes);
}
inline fn ra8_fs_tell(file: ?*anyopaque, out_offset: *u64) u16 {
    return hooks.fs_tell(file, out_offset);
}
inline fn ra8_fs_size(file: ?*anyopaque, out_bytes: *u64) u16 {
    return hooks.fs_size(file, out_bytes);
}
inline fn ra8_fs_close(file: ?*anyopaque) u16 {
    return hooks.fs_close(file);
}
inline fn fw_fs_bind(out: *Fs, namespace_iface: *const NamespaceIface, stream_iface: *const StreamIface, transaction_iface: *const TransactionIface, ctx: ?*anyopaque, caps: *const core.Caps) u16 {
    return hooks.if_fs_bind(out, namespace_iface, stream_iface, transaction_iface, ctx, caps);
}
inline fn fw_fs_close(file: *File) u16 {
    return hooks.if_fs_close(file);
}

// Namespace operations.

inline fn adapter(ctx: ?*anyopaque) *State {
    return @ptrCast(@alignCast(ctx.?));
}

inline fn pathA(state: *State) [*:0]const u8 {
    return @ptrCast(&state.path_a);
}

inline fn pathB(state: *State) [*:0]const u8 {
    return @ptrCast(&state.path_b);
}

fn vfsStat(ctx: ?*anyopaque, path: [*:0]const u8, out: *core.Stat) u16 {
    const state = adapter(ctx);
    const built = core.fullPath(&state.mount_name, path, &state.path_a);
    if (built != core.ok) return built;
    var native: core.NativeStat = .{};
    const result = ra8_io_vfs_stat(pathA(state), &native);
    if (result != core.ok) return result;
    out.exists = native.exists;
    out.size_bytes = native.size_bytes;
    out.created = core.timestamp(&native.created);
    out.modified = core.timestamp(&native.modified);
    out.accessed = core.timestamp(&native.accessed);
    out.kind = core.node_none;
    if (native.exists) {
        out.kind = if (native.is_directory) core.node_directory else core.node_file;
    }
    return core.ok;
}

fn dirCursor(directory_state: ?*anyopaque) *core.DirectoryState {
    return @ptrFromInt(core.dirCursorBase(@intFromPtr(directory_state)));
}

fn vfsDirOpen(
    ctx: ?*anyopaque,
    path: [*:0]const u8,
    directory_state: ?*anyopaque,
    state_bytes: u32,
) u16 {
    if (directory_state == null) return core.err_null_ptr;
    const state = adapter(ctx);
    const layout = core.dirLayout(@intFromPtr(directory_state), state.directory_workspace_align);
    if (@as(u64, state_bytes) < @as(u64, layout.cursor_end)) return core.err_no_mem;
    const directory: *core.DirectoryState = @ptrFromInt(layout.cursor);
    @memset(std.mem.asBytes(directory), 0);
    const built = core.fullPath(&state.mount_name, path, &state.path_a);
    if (built != core.ok) return built;
    if (layout.consumed > @as(usize, state_bytes)) return core.err_no_mem;
    if (@as(u64, state.directory_workspace_bytes) >
        (@as(u64, state_bytes) - @as(u64, layout.consumed)))
    {
        return core.err_no_mem;
    }
    const workspace: ?*anyopaque = @ptrFromInt(layout.workspace);
    return ra8_io_vfs_dir_open(
        pathA(state),
        &directory.native,
        workspace,
        state_bytes - @as(u32, @intCast(layout.consumed)),
    );
}

fn vfsDirNext(
    ctx: ?*anyopaque,
    directory_state: ?*anyopaque,
    out: *core.DirentValue,
    out_entry: *bool,
) u16 {
    _ = ctx;
    if (directory_state == null) return core.err_null_ptr;
    const directory = dirCursor(directory_state);
    var native: core.NativeDirent = core.NativeDirent{};
    const err = ra8_io_vfs_dir_next(&directory.native, &native, out_entry);
    if (err != core.ok) return err;
    if (!out_entry.*) return err;
    const length = core.len(&native.name, core.fw_path_cap);
    if (length >= core.fw_path_cap) return core.err_invalid_size;
    const span = @as(usize, length) + 1;
    @memcpy(out.name[0..span], native.name[0..span]);
    out.name_bytes = length;
    out.size_bytes = native.size_bytes;
    out.kind = if ((native.attr & core.fs_attr_directory) != 0)
        core.node_directory
    else
        core.node_file;
    return core.ok;
}

fn vfsDirClose(ctx: ?*anyopaque, directory_state: ?*anyopaque) u16 {
    _ = ctx;
    if (directory_state == null) return core.err_null_ptr;
    const directory = dirCursor(directory_state);
    return ra8_io_vfs_dir_close(&directory.native);
}

fn internalListEntry(name: [*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
    const bridge: *core.ListState = @ptrCast(@alignCast(ctx.?));
    bridge.entry(name, attr, size);
}

fn vfsListdir(
    ctx: ?*anyopaque,
    path: [*:0]const u8,
    max_entries: u32,
    callback: core.ListFn,
    callback_ctx: ?*anyopaque,
    out_count: *u32,
    out_complete: *bool,
) u16 {
    const state = adapter(ctx);
    const built = core.fullPath(&state.mount_name, path, &state.path_a);
    if (built != core.ok) return built;
    var bridge = core.ListState{
        .callback = callback,
        .callback_ctx = callback_ctx,
        .max_entries = max_entries,
    };
    const listed = ra8_io_vfs_listdir(pathA(state), &internalListEntry, &bridge);
    out_count.* = bridge.count;
    out_complete.* = !bridge.stopped;
    return if (bridge.callback_error == core.ok) listed else bridge.callback_error;
}

fn pathOp(
    ctx: ?*anyopaque,
    path: [*:0]const u8,
    operation: *const fn ([*:0]const u8) u16,
) u16 {
    const state = adapter(ctx);
    const built = core.fullPath(&state.mount_name, path, &state.path_a);
    if (built != core.ok) return built;
    return operation(pathA(state));
}

fn vfsMkdir(ctx: ?*anyopaque, path: [*:0]const u8) u16 {
    return pathOp(ctx, path, &ra8_io_vfs_mkdir);
}

fn vfsUnlink(ctx: ?*anyopaque, path: [*:0]const u8) u16 {
    return pathOp(ctx, path, &ra8_io_vfs_unlink);
}

fn vfsRmdir(ctx: ?*anyopaque, path: [*:0]const u8) u16 {
    return pathOp(ctx, path, &ra8_io_vfs_rmdir);
}

fn vfsRename(
    ctx: ?*anyopaque,
    old_path: [*:0]const u8,
    new_path: [*:0]const u8,
    replace: bool,
) u16 {
    const state = adapter(ctx);
    const old_built = core.fullPath(&state.mount_name, old_path, &state.path_a);
    if (old_built != core.ok) return old_built;
    const new_built = core.fullPath(&state.mount_name, new_path, &state.path_b);
    if (new_built != core.ok) return new_built;
    if (replace) {
        var src_stat: core.NativeStat = .{};
        const src_rc = ra8_io_vfs_stat(pathA(state), &src_stat);
        if (src_rc != core.ok) return src_rc;
        if (!src_stat.exists) return ra8_io_vfs_rename(pathA(state), pathB(state));
        if (std.mem.orderZ(u8, pathA(state), pathB(state)) == .eq) return core.ok;
        var dst_stat: core.NativeStat = .{};
        const dst_rc = ra8_io_vfs_stat(pathB(state), &dst_stat);
        if (dst_rc != core.ok) return dst_rc;
        if (dst_stat.exists) {
            if (dst_stat.is_directory) return core.err_invalid_arg;
            const unlinked = ra8_io_vfs_unlink(pathB(state));
            if (unlinked != core.ok) return unlinked;
        }
    }
    return ra8_io_vfs_rename(pathA(state), pathB(state));
}

fn vfsSpace(ctx: ?*anyopaque, out: *core.Space) u16 {
    const state = adapter(ctx);
    var native: core.NativeSpace = .{};
    const result = ra8_io_vfs_free_space(@ptrCast(&state.mount_name), &native);
    if (result != core.ok) return result;
    out.total_bytes = native.total_bytes;
    out.free_bytes = native.free_bytes;
    out.used_bytes = native.used_bytes;
    return core.ok;
}

// Stream operations.

fn vfsOpen(
    ctx: ?*anyopaque,
    path: [*:0]const u8,
    mode: u8,
    file_state: ?*anyopaque,
    state_bytes: u32,
) u16 {
    if (state_bytes < @sizeOf(core.FileState)) return core.err_no_mem;
    const state = adapter(ctx);
    const built = core.fullPath(&state.mount_name, path, &state.path_a);
    if (built != core.ok) return built;
    var native_mode: u8 = core.fs_mode_read;
    if (mode == core.open_create_new) {
        // create-new has no native mode: probe the leaf and refuse when it
        // already exists, else create through the truncate mode. Mirrors the
        // transaction commit's destination check.
        var leaf: core.NativeStat = .{};
        const probed = ra8_io_vfs_stat(pathA(state), &leaf);
        if (probed != core.ok) return probed;
        if (leaf.exists) return core.err_exists;
        native_mode = core.fs_mode_write;
    } else {
        const mode_err = core.modeNative(mode, &native_mode);
        if (mode_err != core.ok) return mode_err;
    }
    const file: *core.FileState = @ptrCast(@alignCast(file_state.?));
    file.native = null;
    return ra8_io_vfs_open(pathA(state), native_mode, &file.native);
}

fn vfsRead(
    ctx: ?*anyopaque,
    file_state: ?*anyopaque,
    dst: [*]u8,
    cap: u32,
    out_read: *u32,
) u16 {
    _ = ctx;
    const file: *core.FileState = @ptrCast(@alignCast(file_state.?));
    return ra8_fs_read(file.native, dst, cap, out_read);
}

fn vfsWrite(
    ctx: ?*anyopaque,
    file_state: ?*anyopaque,
    src: [*]const u8,
    length: u32,
    out_written: *u32,
) u16 {
    _ = ctx;
    const file: *core.FileState = @ptrCast(@alignCast(file_state.?));
    const result = ra8_fs_write(file.native, src, length);
    if (result == core.ok) out_written.* = length;
    return result;
}

fn vfsSeek(ctx: ?*anyopaque, file_state: ?*anyopaque, offset: u64) u16 {
    _ = ctx;
    const file: *core.FileState = @ptrCast(@alignCast(file_state.?));
    return ra8_fs_seek(file.native, offset);
}

fn vfsTell(ctx: ?*anyopaque, file_state: ?*anyopaque, out_offset: *u64) u16 {
    _ = ctx;
    const file: *core.FileState = @ptrCast(@alignCast(file_state.?));
    return ra8_fs_tell(file.native, out_offset);
}

fn vfsSize(ctx: ?*anyopaque, file_state: ?*anyopaque, out_size: *u64) u16 {
    _ = ctx;
    const file: *core.FileState = @ptrCast(@alignCast(file_state.?));
    return ra8_fs_size(file.native, out_size);
}

fn vfsClose(ctx: ?*anyopaque, file_state: ?*anyopaque) u16 {
    _ = ctx;
    const file: *core.FileState = @ptrCast(@alignCast(file_state.?));
    const result = ra8_fs_close(file.native);
    file.native = null;
    return result;
}

// Transaction operations.

/// Open an unused staging file after a bounded collision search.
fn stageOpen(state: *State, txn: *core.TransactionState) u16 {
    var attempt: u8 = 0;
    while (attempt < core.stage_attempts) : (attempt += 1) {
        state.transaction_id +%= 1;
        const named = core.stagePath(&txn.destination, state.transaction_id, &txn.stage);
        if (named != core.ok) return named;
        var stage_stat: core.Stat = .{};
        const stated = vfsStat(state, @ptrCast(&txn.stage), &stage_stat);
        if (stated != core.ok) return stated;
        if (stage_stat.exists) continue;
        const opened = vfsOpen(
            state,
            @ptrCast(&txn.stage),
            core.open_write_truncate,
            &txn.file_state,
            @sizeOf(core.FileState),
        );
        if (opened == core.ok) {
            txn.writer_open = true;
            txn.stage_exists = true;
            return core.ok;
        }
        if (opened != core.err_exists) return opened;
    }
    return core.err_no_mem;
}

fn vfsTxnBegin(
    ctx: ?*anyopaque,
    transaction_state: ?*anyopaque,
    state_bytes: u32,
    destination: [*:0]const u8,
    policy: u8,
) u16 {
    if (state_bytes < @sizeOf(core.TransactionState)) return core.err_no_mem;
    if (policy > core.txn_replace_atomic) return core.err_invalid_arg;
    const state = adapter(ctx);
    var destination_stat: core.Stat = .{};
    const stated = vfsStat(state, destination, &destination_stat);
    if (stated != core.ok) return stated;
    if (policy == core.txn_create_new) {
        if (destination_stat.exists) return core.err_exists;
    } else if (destination_stat.exists and destination_stat.kind == core.node_directory) {
        return core.err_invalid_arg;
    }
    const txn: *core.TransactionState = @ptrCast(@alignCast(transaction_state.?));
    @memset(std.mem.asBytes(txn), 0);
    txn.policy = policy;
    const copied = core.copyPath(&txn.destination, destination);
    if (copied != core.ok) return copied;
    return stageOpen(state, txn);
}

fn vfsTxnWrite(
    ctx: ?*anyopaque,
    transaction_state: ?*anyopaque,
    src: [*]const u8,
    length: u32,
    out_written: *u32,
) u16 {
    const txn: *core.TransactionState = @ptrCast(@alignCast(transaction_state.?));
    if (!txn.writer_open) return core.err_invalid_state;
    return vfsWrite(ctx, &txn.file_state, src, length, out_written);
}

fn vfsTxnSeek(
    ctx: ?*anyopaque,
    transaction_state: ?*anyopaque,
    offset: u64,
) u16 {
    const txn: *core.TransactionState = @ptrCast(@alignCast(transaction_state.?));
    if (!txn.writer_open) return core.err_invalid_state;
    var size: u64 = 0;
    const sized = vfsSize(ctx, &txn.file_state, &size);
    if (sized != core.ok) return sized;
    if (offset > size) return core.err_invalid_size;
    return vfsSeek(ctx, &txn.file_state, offset);
}

fn vfsTxnValidate(
    ctx: ?*anyopaque,
    transaction_state: ?*anyopaque,
    validator: ValidateFn,
    validator_ctx: ?*anyopaque,
) u16 {
    const txn: *core.TransactionState = @ptrCast(@alignCast(transaction_state.?));
    if (!txn.writer_open) return core.err_invalid_state;
    const closed = vfsClose(ctx, &txn.file_state);
    txn.writer_open = false;
    if (closed != core.ok) return closed;
    const opened = vfsOpen(
        ctx,
        @ptrCast(&txn.stage),
        core.open_read,
        &txn.file_state,
        @sizeOf(core.FileState),
    );
    if (opened != core.ok) return opened;
    var staged = File{
        .iface = &vfs_stream_iface,
        .ctx = ctx,
        .state = &txn.file_state,
        .state_bytes = @sizeOf(core.FileState),
        .is_open = true,
    };
    const checked = validator(validator_ctx, &staged);
    const shut = fw_fs_close(&staged);
    if (checked != core.ok) return checked;
    return shut;
}

fn vfsTxnCommit(
    ctx: ?*anyopaque,
    transaction_state: ?*anyopaque,
    out_published: *bool,
) u16 {
    const txn: *core.TransactionState = @ptrCast(@alignCast(transaction_state.?));
    if (txn.writer_open or !txn.stage_exists) return core.err_invalid_state;
    const replace = txn.policy == core.txn_replace_atomic;
    const renamed = vfsRename(ctx, @ptrCast(&txn.stage), @ptrCast(&txn.destination), replace);
    if (renamed == core.ok) {
        txn.stage_exists = false;
        out_published.* = true;
    }
    return renamed;
}

fn vfsTxnAbort(ctx: ?*anyopaque, transaction_state: ?*anyopaque) u16 {
    const txn: *core.TransactionState = @ptrCast(@alignCast(transaction_state.?));
    var first: u16 = core.ok;
    if (txn.writer_open) {
        first = vfsClose(ctx, &txn.file_state);
        txn.writer_open = false;
    }
    if (txn.stage_exists) {
        const removed = vfsUnlink(ctx, @ptrCast(&txn.stage));
        if (first == core.ok) first = removed;
        if (removed == core.ok) txn.stage_exists = false;
    }
    return first;
}

// The three immutable vtables.

const vfs_namespace_iface = NamespaceIface{
    .stat = &vfsStat,
    .listdir = &vfsListdir,
    .dir_open = &vfsDirOpen,
    .dir_next = &vfsDirNext,
    .dir_close = &vfsDirClose,
    .mkdir = &vfsMkdir,
    .unlink = &vfsUnlink,
    .rmdir = &vfsRmdir,
    .rename = &vfsRename,
    .space = &vfsSpace,
};

const vfs_stream_iface = StreamIface{
    .open = &vfsOpen,
    .read = &vfsRead,
    .write = &vfsWrite,
    .seek = &vfsSeek,
    .tell = &vfsTell,
    .size = &vfsSize,
    .sync = null,
    .close = &vfsClose,
};

const vfs_transaction_iface = TransactionIface{
    .begin = &vfsTxnBegin,
    .write = &vfsTxnWrite,
    .seek = &vfsTxnSeek,
    .validate = &vfsTxnValidate,
    .commit = &vfsTxnCommit,
    .abort = &vfsTxnAbort,
};

// Binding.

/// Query the named format and compose aligned adapter cursor requirements.
fn dirRequirements(
    state: *State,
    out_bytes: *u32,
    out_align: *u8,
    out_max_open: *u16,
) u16 {
    var err = core.fullPath(&state.mount_name, "/", &state.path_a);
    if (err != core.ok) return err;
    var native_bytes: u32 = 0;
    var native_align: u8 = 0;
    err = ra8_io_vfs_dir_requirements(pathA(state), &native_bytes, &native_align, out_max_open);
    if (err != core.ok) return err;
    const composed = core.requirements(native_bytes, native_align) orelse
        return core.err_invalid_size;
    state.directory_workspace_bytes = native_bytes;
    state.directory_workspace_align = native_align;
    state.max_open_directories = out_max_open.*;
    out_bytes.* = composed.bytes;
    out_align.* = composed.alignment;
    return core.ok;
}

/// Bind a live named VFS mount into the portable filesystem facade.
pub fn fw_fs_ra8_vfs_init(
    out: ?*Fs,
    state_arg: ?*State,
    cfg_arg: ?*const Config,
) u16 {
    if (out == null) return core.err_null_ptr;
    if (state_arg == null) return core.err_null_ptr;
    if (cfg_arg == null) return core.err_null_ptr;
    const cfg = cfg_arg.?;
    if (cfg.mount_name == null) return core.err_null_ptr;
    if (cfg.mount == null) return core.err_null_ptr;
    if (cfg.mount.?.in_use == 0) return core.err_not_initialized;
    const state = state_arg.?;
    @memset(std.mem.asBytes(state), 0);
    const named = core.mountName(&state.mount_name, cfg.mount_name.?);
    if (named != core.ok) return named;
    state.mount = cfg.mount;
    state.removable_media = cfg.removable_media;
    var directory_bytes: u32 = 0;
    var max_directories: u16 = 0;
    var directory_alignment: u8 = 0;
    const directory_requirements =
        dirRequirements(state, &directory_bytes, &directory_alignment, &max_directories);
    if (directory_requirements != core.ok) return directory_requirements;
    const caps = core.capabilities(
        cfg.mount.?.fs_type == core.fs_type_exfat,
        cfg.removable_media,
        directory_bytes,
        directory_alignment,
        max_directories,
    );
    return fw_fs_bind(
        out.?,
        &vfs_namespace_iface,
        &vfs_stream_iface,
        &vfs_transaction_iface,
        state,
        &caps,
    );
}

// Layout assertions for the types the ABI hands us.

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@sizeOf(Backend) == ptr * 5);
    std.debug.assert(@offsetOf(Mount, "fs_type") == ptr * 5);
    std.debug.assert(@offsetOf(Mount, "in_use") == @offsetOf(Mount, "partition_base_lba") + 8);
    std.debug.assert(@sizeOf(NamespaceIface) == ptr * 10);
    std.debug.assert(@sizeOf(StreamIface) == ptr * 8);
    std.debug.assert(@sizeOf(TransactionIface) == ptr * 6);
    std.debug.assert(@offsetOf(File, "state_bytes") == ptr * 3);
    std.debug.assert(@offsetOf(Config, "mount") == ptr);
    std.debug.assert(@offsetOf(State, "path_a") == 16);
    std.debug.assert(@offsetOf(State, "path_b") == 16 + core.full_path_cap);
    std.debug.assert(@offsetOf(State, "mount") % ptr == 0);
    std.debug.assert(@offsetOf(State, "directory_workspace_bytes") ==
        @offsetOf(State, "mount") + ptr);
}

const if_api = @import("fw_if_api");
pub const ZigVfs = if_api.Vfs;
pub const ZigError = if_api.Error;

/// Native Zig vtable `Vfs` DI seam adapter over an initialized `State`
/// (`[]const u8` paths, `!T` error unions).
pub const ZigVfsAdapter = struct {
    state: *State,

    pub fn asVfs(self: *ZigVfsAdapter) ZigVfs {
        return ZigVfs.init(self);
    }

    const path_cap = if_api.vfs.core.path_cap;

    fn pathZ(buf: *[path_cap]u8, path: []const u8) ZigError![*:0]const u8 {
        if (path.len >= path_cap) return error.InvalidSize;
        if (std.mem.indexOfScalar(u8, path, 0) != null) return error.InvalidArg;
        @memcpy(buf[0..path.len], path);
        buf[path.len] = 0;
        return buf[0..path.len :0].ptr;
    }

    fn convertTimestamp(ts: core.Timestamp) if_api.vfs.core.Timestamp {
        return .{
            .value = .{
                .year = ts.value.year,
                .month = ts.value.month,
                .day = ts.value.day,
                .hour = ts.value.hour,
                .minute = ts.value.minute,
                .second = ts.value.second,
                .nanosecond = ts.value.nanosecond,
                .utc_offset_min = ts.value.utc_offset_min,
            },
            .valid = ts.valid,
            .utc_offset_valid = ts.utc_offset_valid,
        };
    }

    pub fn stat(self: *ZigVfsAdapter, path: []const u8) ZigError!if_api.vfs.Stat {
        var buf: [path_cap]u8 = undefined;
        const p = try pathZ(&buf, path);
        var out: core.Stat = .{};
        try if_api.err_mod.fromCode(vfsStat(self.state, p, &out));
        return .{
            .size_bytes = out.size_bytes,
            .created = convertTimestamp(out.created),
            .modified = convertTimestamp(out.modified),
            .accessed = convertTimestamp(out.accessed),
            .node_type = out.kind,
            .exists = out.exists,
        };
    }

    pub fn open(
        self: *ZigVfsAdapter,
        path: []const u8,
        mode: if_api.vfs.OpenMode,
        workspace: []u8,
    ) ZigError!if_api.vfs.FileHandle {
        if (workspace.len > std.math.maxInt(u32)) return error.InvalidSize;
        var buf: [path_cap]u8 = undefined;
        const p = try pathZ(&buf, path);
        try if_api.err_mod.fromCode(vfsOpen(
            self.state,
            p,
            @backingInt(mode),
            if (workspace.len > 0) @ptrCast(workspace.ptr) else null,
            @intCast(workspace.len),
        ));
        const HandleBridge = struct {
            fn readFn(ctx: *anyopaque, dst: []u8) ZigError!usize {
                if (dst.len > std.math.maxInt(u32)) return error.InvalidSize;
                var got: u32 = 0;
                try if_api.err_mod.fromCode(vfsRead(null, ctx, dst.ptr, @intCast(dst.len), &got));
                return got;
            }
            fn writeFn(ctx: *anyopaque, src: []const u8) ZigError!usize {
                if (src.len > std.math.maxInt(u32)) return error.InvalidSize;
                var wrote: u32 = 0;
                try if_api.err_mod.fromCode(vfsWrite(null, ctx, src.ptr, @intCast(src.len), &wrote));
                return wrote;
            }
            fn seekFn(ctx: *anyopaque, offset: u64) ZigError!void {
                return if_api.err_mod.fromCode(vfsSeek(null, ctx, offset));
            }
            fn tellFn(ctx: *anyopaque) ZigError!u64 {
                var pos: u64 = 0;
                try if_api.err_mod.fromCode(vfsTell(null, ctx, &pos));
                return pos;
            }
            fn sizeFn(ctx: *anyopaque) ZigError!u64 {
                var sz: u64 = 0;
                try if_api.err_mod.fromCode(vfsSize(null, ctx, &sz));
                return sz;
            }
            fn syncFn(_: *anyopaque) ZigError!void {
                return;
            }
            fn closeFn(ctx: *anyopaque) ZigError!void {
                return if_api.err_mod.fromCode(vfsClose(null, ctx));
            }
            const vtable: if_api.vfs.FileHandle.VTable = .{
                .read = readFn,
                .write = writeFn,
                .seek = seekFn,
                .tell = tellFn,
                .size = sizeFn,
                .sync = syncFn,
                .close = closeFn,
            };
        };
        return .{
            .ptr = @ptrCast(workspace.ptr),
            .vtable = &HandleBridge.vtable,
        };
    }

    pub fn mkdir(self: *ZigVfsAdapter, path: []const u8) ZigError!void {
        var buf: [path_cap]u8 = undefined;
        const p = try pathZ(&buf, path);
        return if_api.err_mod.fromCode(vfsMkdir(self.state, p));
    }

    pub fn unlink(self: *ZigVfsAdapter, path: []const u8) ZigError!void {
        var buf: [path_cap]u8 = undefined;
        const p = try pathZ(&buf, path);
        return if_api.err_mod.fromCode(vfsUnlink(self.state, p));
    }

    pub fn rmdir(self: *ZigVfsAdapter, path: []const u8) ZigError!void {
        var buf: [path_cap]u8 = undefined;
        const p = try pathZ(&buf, path);
        return if_api.err_mod.fromCode(vfsRmdir(self.state, p));
    }

    pub fn rename(self: *ZigVfsAdapter, old_path: []const u8, new_path: []const u8, replace: bool) ZigError!void {
        var old_buf: [path_cap]u8 = undefined;
        var new_buf: [path_cap]u8 = undefined;
        const op = try pathZ(&old_buf, old_path);
        const np = try pathZ(&new_buf, new_path);
        return if_api.err_mod.fromCode(vfsRename(self.state, op, np, replace));
    }

    pub fn space(self: *ZigVfsAdapter) ZigError!if_api.vfs.Space {
        var sp: core.Space = .{};
        try if_api.err_mod.fromCode(vfsSpace(self.state, &sp));
        return .{
            .total_bytes = sp.total_bytes,
            .free_bytes = sp.free_bytes,
            .used_bytes = sp.used_bytes,
        };
    }
};

test "init: every required pointer is checked before anything is touched" {
    var fixture = fake.Fixture{};
    fake.resetMedium();
    fixture.mount = .{ .in_use = 1, .fs_type = 16 };
    const cfg = abi.Config{ .mount_name = "ram", .mount = &fixture.mount };
    try expectEqual(core.err_null_ptr, abi.fw_fs_ra8_vfs_init(null, &fixture.state, &cfg));
    try expectEqual(core.err_null_ptr, abi.fw_fs_ra8_vfs_init(&fixture.fs, null, &cfg));
    try expectEqual(core.err_null_ptr, abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, null));
    try expectEqual(@as(u32, 0), fake.fake_bind_calls);
}

const abi = @This();

const fake = struct {
    // Fake VFS medium.

    const max_nodes = 12;
    const node_name_cap = 64;
    const node_data_cap = 128;

    const Node = struct {
        used: bool = false,
        name: [node_name_cap]u8 = @splat(0),
        is_dir: bool = false,
        data: [node_data_cap]u8 = @splat(0),
        length: u32 = 0,
    };

    const Handle = struct {
        used: bool = false,
        node: usize = 0,
        offset: u64 = 0,
    };

    const err_not_found: u16 = 0x10B;

    var fake_nodes: [max_nodes]Node = undefined;
    var fake_handles: [4]Handle = undefined;

    pub var fake_stat_rc: u16 = 0;
    var fake_open_rc: u16 = 0;
    pub var fake_rename_rc: u16 = 0;
    var fake_mkdir_rc: u16 = 0;
    pub var fake_unlink_rc: u16 = 0;
    var fake_rmdir_rc: u16 = 0;
    pub var fake_listdir_rc: u16 = 0;
    pub var fake_space_rc: u16 = 0;
    pub var fake_requirements_rc: u16 = 0;
    var fake_dir_open_rc: u16 = 0;
    var fake_dir_close_rc: u16 = 0;
    pub var fake_read_rc: u16 = 0;
    pub var fake_write_rc: u16 = 0;
    var fake_seek_rc: u16 = 0;
    pub var fake_close_rc: u16 = 0;
    pub var fake_bind_rc: u16 = 0;

    pub var fake_req_bytes: u32 = 640;
    pub var fake_req_align: u8 = 8;
    var fake_req_max_open: u16 = 2;

    pub var fake_last_path: [core.full_path_cap]u8 = undefined;
    pub var fake_last_path_b: [core.full_path_cap]u8 = undefined;
    pub var fake_last_dir_workspace: usize = 0;
    pub var fake_last_dir_bytes: u32 = 0;
    pub var fake_last_open_mode: u8 = 0xFF;

    pub var fake_stat_calls: u32 = 0;
    pub var fake_open_calls: u32 = 0;
    pub var fake_rename_calls: u32 = 0;
    pub var fake_unlink_calls: u32 = 0;
    pub var fake_close_calls: u32 = 0;
    pub var fake_mkdir_calls: u32 = 0;
    pub var fake_rmdir_calls: u32 = 0;

    var fake_bound_names: ?*const abi.NamespaceIface = null;
    var fake_bound_stream: ?*const abi.StreamIface = null;
    var fake_bound_txn: ?*const abi.TransactionIface = null;
    pub var fake_bound_ctx: ?*anyopaque = null;
    pub var fake_bound_caps: core.Caps = .{};
    pub var fake_bind_calls: u32 = 0;

    var fake_dir_cursor: usize = 0;

    fn record(dst: *[core.full_path_cap]u8, path: [*:0]const u8) void {
        const length = core.len(path, core.full_path_cap - 1);
        @memset(dst, 0);
        @memcpy(dst[0..length], path[0..length]);
    }

    pub fn pathEq(dst: *const [core.full_path_cap]u8, want: []const u8) bool {
        return std.mem.eql(u8, dst[0..want.len], want) and dst[want.len] == 0;
    }

    pub fn findNode(path: [*:0]const u8) ?usize {
        const length = core.len(path, node_name_cap);
        for (&fake_nodes, 0..) |*node, index| {
            if (!node.used) continue;
            if (core.len(&node.name, node_name_cap) != length) continue;
            if (std.mem.eql(u8, node.name[0..length], path[0..length])) return index;
        }
        return null;
    }

    pub fn addNode(name: []const u8, is_dir: bool, payload: []const u8) usize {
        for (&fake_nodes, 0..) |*node, index| {
            if (node.used) continue;
            node.* = .{};
            node.used = true;
            node.is_dir = is_dir;
            @memcpy(node.name[0..name.len], name);
            @memcpy(node.data[0..payload.len], payload);
            node.length = @intCast(payload.len);
            return index;
        }
        unreachable;
    }

    const fake_hooks: abi.Hooks = .{
        .vfs_mkdir = fake_ra8_io_vfs_mkdir,
        .vfs_unlink = fake_ra8_io_vfs_unlink,
        .vfs_rmdir = fake_ra8_io_vfs_rmdir,
        .vfs_stat = fake_ra8_io_vfs_stat,
        .vfs_open = fake_ra8_io_vfs_open,
        .vfs_rename = fake_ra8_io_vfs_rename,
        .vfs_listdir = fake_ra8_io_vfs_listdir,
        .vfs_free_space = fake_ra8_io_vfs_free_space,
        .vfs_dir_requirements = fake_ra8_io_vfs_dir_requirements,
        .vfs_dir_open = fake_ra8_io_vfs_dir_open,
        .vfs_dir_next = fake_ra8_io_vfs_dir_next,
        .vfs_dir_close = fake_ra8_io_vfs_dir_close,
        .fs_read = fake_ra8_fs_read,
        .fs_write = fake_ra8_fs_write,
        .fs_seek = fake_ra8_fs_seek,
        .fs_tell = fake_ra8_fs_tell,
        .fs_size = fake_ra8_fs_size,
        .fs_close = fake_ra8_fs_close,
        .if_fs_bind = fake_fw_fs_bind,
        .if_fs_close = fake_fw_fs_close,
    };

    pub fn resetMedium() void {
        abi.setHooks(fake_hooks);
        for (&fake_nodes) |*node| node.* = .{};
        for (&fake_handles) |*handle| handle.* = .{};
        fake_stat_rc = 0;
        fake_open_rc = 0;
        fake_rename_rc = 0;
        fake_mkdir_rc = 0;
        fake_unlink_rc = 0;
        fake_rmdir_rc = 0;
        fake_listdir_rc = 0;
        fake_space_rc = 0;
        fake_requirements_rc = 0;
        fake_dir_open_rc = 0;
        fake_dir_close_rc = 0;
        fake_read_rc = 0;
        fake_write_rc = 0;
        fake_seek_rc = 0;
        fake_close_rc = 0;
        fake_bind_rc = 0;
        fake_req_bytes = 640;
        fake_req_align = 8;
        fake_req_max_open = 2;
        @memset(&fake_last_path, 0);
        @memset(&fake_last_path_b, 0);
        fake_last_dir_workspace = 0;
        fake_last_dir_bytes = 0;
        fake_last_open_mode = 0xFF;
        fake_stat_calls = 0;
        fake_open_calls = 0;
        fake_rename_calls = 0;
        fake_unlink_calls = 0;
        fake_close_calls = 0;
        fake_mkdir_calls = 0;
        fake_rmdir_calls = 0;
        fake_bound_names = null;
        fake_bound_stream = null;
        fake_bound_txn = null;
        fake_bound_ctx = null;
        fake_bound_caps = .{};
        fake_bind_calls = 0;
        fake_dir_cursor = 0;
    }

    // Exported seams.

    fn fake_ra8_io_vfs_stat(path: [*:0]const u8, out: *core.NativeStat) u16 {
        fake_stat_calls += 1;
        record(&fake_last_path, path);
        if (fake_stat_rc != 0) return fake_stat_rc;
        out.* = .{};
        out.created = .{
            .value = .{ .year = 2026, .month = 9, .day = 17, .centisecond = 25 },
            .valid = true,
            .utc_offset_valid = false,
        };
        if (findNode(path)) |index| {
            const node = &fake_nodes[index];
            out.exists = true;
            out.is_directory = node.is_dir;
            out.attr = if (node.is_dir) core.fs_attr_directory else 0x20;
            out.size_bytes = node.length;
        }
        return 0;
    }

    fn fake_ra8_io_vfs_open(
        path: [*:0]const u8,
        mode: u8,
        out_file: *?*anyopaque,
    ) u16 {
        fake_open_calls += 1;
        fake_last_open_mode = mode;
        record(&fake_last_path, path);
        if (fake_open_rc != 0) return fake_open_rc;
        var index = findNode(path);
        if (index == null) {
            if (mode == core.fs_mode_read) return err_not_found;
            const length = core.len(path, node_name_cap);
            index = addNode(path[0..length], false, "");
        } else if (mode == core.fs_mode_write) {
            fake_nodes[index.?].length = 0;
        }
        for (&fake_handles) |*handle| {
            if (handle.used) continue;
            handle.* = .{
                .used = true,
                .node = index.?,
                .offset = if (mode == core.fs_mode_append) fake_nodes[index.?].length else 0,
            };
            out_file.* = @ptrCast(handle);
            return 0;
        }
        return core.err_no_mem;
    }

    fn handleOf(file: ?*anyopaque) ?*Handle {
        if (file == null) return null;
        return @ptrCast(@alignCast(file.?));
    }

    fn fake_ra8_fs_read(
        file: ?*anyopaque,
        buf: [*]u8,
        max_len: u32,
        got_len: *u32,
    ) u16 {
        if (fake_read_rc != 0) return fake_read_rc;
        const handle = handleOf(file) orelse return core.err_invalid_state;
        const node = &fake_nodes[handle.node];
        const remaining: u32 = node.length - @as(u32, @intCast(handle.offset));
        const take = @min(max_len, remaining);
        @memcpy(buf[0..take], node.data[@intCast(handle.offset)..][0..take]);
        handle.offset += take;
        got_len.* = take;
        return 0;
    }

    fn fake_ra8_fs_write(file: ?*anyopaque, buf: [*]const u8, length: u32) u16 {
        if (fake_write_rc != 0) return fake_write_rc;
        const handle = handleOf(file) orelse return core.err_invalid_state;
        const node = &fake_nodes[handle.node];
        const start: u32 = @intCast(handle.offset);
        if (start + length > node_data_cap) return core.err_no_mem;
        @memcpy(node.data[start..][0..length], buf[0..length]);
        handle.offset += length;
        if (handle.offset > node.length) node.length = @intCast(handle.offset);
        return 0;
    }

    fn fake_ra8_fs_seek(file: ?*anyopaque, offset_bytes: u64) u16 {
        if (fake_seek_rc != 0) return fake_seek_rc;
        const handle = handleOf(file) orelse return core.err_invalid_state;
        handle.offset = offset_bytes;
        return 0;
    }

    fn fake_ra8_fs_tell(file: ?*anyopaque, out_offset: *u64) u16 {
        const handle = handleOf(file) orelse return core.err_invalid_state;
        out_offset.* = handle.offset;
        return 0;
    }

    fn fake_ra8_fs_size(file: ?*anyopaque, out_bytes: *u64) u16 {
        const handle = handleOf(file) orelse return core.err_invalid_state;
        out_bytes.* = fake_nodes[handle.node].length;
        return 0;
    }

    fn fake_ra8_fs_close(file: ?*anyopaque) u16 {
        fake_close_calls += 1;
        if (fake_close_rc != 0) return fake_close_rc;
        const handle = handleOf(file) orelse return core.err_invalid_state;
        handle.used = false;
        return 0;
    }

    fn fake_ra8_io_vfs_rename(old_path: [*:0]const u8, new_path: [*:0]const u8) u16 {
        fake_rename_calls += 1;
        record(&fake_last_path, old_path);
        record(&fake_last_path_b, new_path);
        if (fake_rename_rc != 0) return fake_rename_rc;
        const source = findNode(old_path) orelse return err_not_found;
        if (findNode(new_path) != null) return core.err_exists;
        const length = core.len(new_path, node_name_cap);
        @memset(&fake_nodes[source].name, 0);
        @memcpy(fake_nodes[source].name[0..length], new_path[0..length]);
        return 0;
    }

    fn fake_ra8_io_vfs_mkdir(path: [*:0]const u8) u16 {
        fake_mkdir_calls += 1;
        record(&fake_last_path, path);
        if (fake_mkdir_rc != 0) return fake_mkdir_rc;
        const length = core.len(path, node_name_cap);
        _ = addNode(path[0..length], true, "");
        return 0;
    }

    fn fake_ra8_io_vfs_unlink(path: [*:0]const u8) u16 {
        fake_unlink_calls += 1;
        record(&fake_last_path, path);
        if (fake_unlink_rc != 0) return fake_unlink_rc;
        const index = findNode(path) orelse return err_not_found;
        fake_nodes[index].used = false;
        return 0;
    }

    fn fake_ra8_io_vfs_rmdir(path: [*:0]const u8) u16 {
        fake_rmdir_calls += 1;
        record(&fake_last_path, path);
        return fake_rmdir_rc;
    }

    fn fake_ra8_io_vfs_listdir(
        path: [*:0]const u8,
        cb: *const fn ([*:0]const u8, u8, u64, ?*anyopaque) void,
        ctx: ?*anyopaque,
    ) u16 {
        record(&fake_last_path, path);
        for (&fake_nodes) |*node| {
            if (!node.used) continue;
            const attr: u8 = if (node.is_dir) core.fs_attr_directory else 0x20;
            cb(@ptrCast(&node.name), attr, node.length, ctx);
        }
        return fake_listdir_rc;
    }

    fn fake_ra8_io_vfs_free_space(name: [*:0]const u8, out: *core.NativeSpace) u16 {
        record(&fake_last_path, name);
        if (fake_space_rc != 0) return fake_space_rc;
        out.* = .{
            .total_bytes = 4096,
            .free_bytes = 1024,
            .used_bytes = 3072,
            .bytes_per_cluster = 512,
        };
        return 0;
    }

    fn fake_ra8_io_vfs_dir_requirements(
        path: [*:0]const u8,
        out_bytes: *u32,
        out_align: *u8,
        out_max_open: *u16,
    ) u16 {
        record(&fake_last_path, path);
        if (fake_requirements_rc != 0) return fake_requirements_rc;
        out_bytes.* = fake_req_bytes;
        out_align.* = fake_req_align;
        out_max_open.* = fake_req_max_open;
        return 0;
    }

    fn fake_ra8_io_vfs_dir_open(
        path: [*:0]const u8,
        directory: *core.NativeDir,
        workspace: ?*anyopaque,
        workspace_bytes: u32,
    ) u16 {
        record(&fake_last_path, path);
        fake_last_dir_workspace = @intFromPtr(workspace);
        fake_last_dir_bytes = workspace_bytes;
        if (fake_dir_open_rc != 0) return fake_dir_open_rc;
        directory.state = workspace;
        directory.state_bytes = workspace_bytes;
        directory.is_open = true;
        fake_dir_cursor = 0;
        return 0;
    }

    fn fake_ra8_io_vfs_dir_next(
        directory: *core.NativeDir,
        out: *core.NativeDirent,
        out_entry: *bool,
    ) u16 {
        _ = directory;
        out_entry.* = false;
        while (fake_dir_cursor < max_nodes) {
            const node = &fake_nodes[fake_dir_cursor];
            fake_dir_cursor += 1;
            if (!node.used) continue;
            out.* = core.NativeDirent{};
            const length = core.len(&node.name, node_name_cap);
            @memcpy(out.name[0..length], node.name[0..length]);
            out.size_bytes = node.length;
            out.attr = if (node.is_dir) core.fs_attr_directory else 0x20;
            out_entry.* = true;
            return 0;
        }
        return 0;
    }

    fn fake_ra8_io_vfs_dir_close(directory: *core.NativeDir) u16 {
        directory.is_open = false;
        return fake_dir_close_rc;
    }

    fn fake_fw_fs_bind(
        out: *abi.Fs,
        namespace_iface: *const abi.NamespaceIface,
        stream_iface: *const abi.StreamIface,
        transaction_iface: *const abi.TransactionIface,
        ctx: ?*anyopaque,
        caps: *const core.Caps,
    ) u16 {
        fake_bind_calls += 1;
        fake_bound_names = namespace_iface;
        fake_bound_stream = stream_iface;
        fake_bound_txn = transaction_iface;
        fake_bound_ctx = ctx;
        fake_bound_caps = caps.*;
        if (fake_bind_rc != 0) return fake_bind_rc;
        out.* = .{
            .names = .{ .iface = namespace_iface, .ctx = ctx, .caps = caps.* },
            .streams = .{ .iface = stream_iface, .ctx = ctx, .caps = caps.* },
            .transactions = .{ .iface = transaction_iface, .ctx = ctx, .caps = caps.* },
            .caps = caps.*,
        };
        return 0;
    }

    fn fake_fw_fs_close(file: *abi.File) u16 {
        const iface = file.iface orelse return core.err_invalid_state;
        const closer = iface.close orelse return core.err_not_supported;
        const result = closer(file.ctx, file.state);
        file.is_open = false;
        return result;
    }

    // Fixture.

    pub const Fixture = struct {
        fs: abi.Fs = .{},
        state: abi.State = undefined,
        mount: abi.Mount = .{},
    };

    pub fn mountedFat(fixture: *Fixture, removable: bool) u16 {
        resetMedium();
        fixture.mount = .{ .in_use = 1, .fs_type = 16 };
        const cfg = abi.Config{
            .mount_name = "ram",
            .mount = &fixture.mount,
            .removable_media = removable,
        };
        return abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg);
    }

    pub fn names() *const abi.NamespaceIface {
        return fake_bound_names.?;
    }

    pub fn streams() *const abi.StreamIface {
        return fake_bound_stream.?;
    }

    pub fn txns() *const abi.TransactionIface {
        return fake_bound_txn.?;
    }
};

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

// init

test "init: a missing mount name or mount is null_ptr" {
    var fixture = fake.Fixture{};
    fake.resetMedium();
    fixture.mount = .{ .in_use = 1 };
    var cfg = abi.Config{ .mount_name = null, .mount = &fixture.mount };
    try expectEqual(
        core.err_null_ptr,
        abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg),
    );
    cfg = .{ .mount_name = "ram", .mount = null };
    try expectEqual(
        core.err_null_ptr,
        abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg),
    );
}

test "init: an unmounted volume is not_initialized" {
    var fixture = fake.Fixture{};
    fake.resetMedium();
    fixture.mount = .{ .in_use = 0 };
    const cfg = abi.Config{ .mount_name = "ram", .mount = &fixture.mount };
    try expectEqual(
        core.err_not_initialized,
        abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg),
    );
}

test "init: a mount name with a separator is invalid_arg" {
    var fixture = fake.Fixture{};
    fake.resetMedium();
    fixture.mount = .{ .in_use = 1 };
    const cfg = abi.Config{ .mount_name = "ra/m", .mount = &fixture.mount };
    try expectEqual(
        core.err_invalid_arg,
        abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg),
    );
    try expectEqual(@as(u32, 0), fake.fake_bind_calls);
}

test "init: a directory-requirements failure is returned verbatim" {
    var fixture = fake.Fixture{};
    fake.resetMedium();
    fixture.mount = .{ .in_use = 1 };
    fake.fake_requirements_rc = core.err_not_supported;
    const cfg = abi.Config{ .mount_name = "ram", .mount = &fixture.mount };
    try expectEqual(
        core.err_not_supported,
        abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg),
    );
}

test "init: an unrepresentable workspace total is invalid_size" {
    var fixture = fake.Fixture{};
    fake.resetMedium();
    fixture.mount = .{ .in_use = 1 };
    fake.fake_req_bytes = 0xFFFF_FFFF;
    fake.fake_req_align = 8;
    const cfg = abi.Config{ .mount_name = "ram", .mount = &fixture.mount };
    try expectEqual(
        core.err_invalid_size,
        abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg),
    );
}

test "init: requirements are queried against the bound root" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    try expect(fake.pathEq(&fake.fake_last_path, "ram:/"));
    try expectEqual(@as(u32, 640), fixture.state.directory_workspace_bytes);
    try expectEqual(@as(u8, 8), fixture.state.directory_workspace_align);
    try expectEqual(@as(u16, 2), fixture.state.max_open_directories);
}

test "init: FAT capabilities reach fw_fs_bind with the adapter as context" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    try expectEqual(@as(u32, 1), fake.fake_bind_calls);
    try expectEqual(@as(?*anyopaque, @ptrCast(&fixture.state)), fake.fake_bound_ctx);
    try expectEqual(core.fs_fat_max_file_bytes, fake.fake_bound_caps.max_file_bytes);
    try expectEqual(core.fat_name_max_bytes, fake.fake_bound_caps.name_max_bytes);
    try expectEqual(@as(u32, @sizeOf(core.DirectoryState) + 8 - 1 + 640), fake.fake_bound_caps.directory_workspace_bytes);
    try expectEqual(@as(u32, 0), fake.fake_bound_caps.flags & core.cap_removable_media);
}

test "init: exFAT and removable media change only what they should" {
    var fixture = fake.Fixture{};
    fake.resetMedium();
    fixture.mount = .{ .in_use = 1, .fs_type = core.fs_type_exfat };
    const cfg = abi.Config{
        .mount_name = "sd0",
        .mount = &fixture.mount,
        .removable_media = true,
    };
    try expectEqual(core.ok, abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg));
    try expectEqual(std.math.maxInt(u64), fake.fake_bound_caps.max_file_bytes);
    try expectEqual(core.exfat_name_max_bytes, fake.fake_bound_caps.name_max_bytes);
    try expect((fake.fake_bound_caps.flags & core.cap_removable_media) != 0);
    try expect(fixture.state.removable_media);
}

test "init: a bind failure is returned verbatim" {
    var fixture = fake.Fixture{};
    fake.resetMedium();
    fixture.mount = .{ .in_use = 1 };
    fake.fake_bind_rc = core.err_invalid_arg;
    const cfg = abi.Config{ .mount_name = "ram", .mount = &fixture.mount };
    try expectEqual(
        core.err_invalid_arg,
        abi.fw_fs_ra8_vfs_init(&fixture.fs, &fixture.state, &cfg),
    );
}

// namespace

test "stat: a hit reports size, type and translated timestamps" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/books/a.cbz", false, "hello");
    var out: core.Stat = .{};
    try expectEqual(core.ok, fake.names().stat.?(fake.fake_bound_ctx, "/books/a.cbz", &out));
    try expect(fake.pathEq(&fake.fake_last_path, "ram:/books/a.cbz"));
    try expect(out.exists);
    try expectEqual(core.node_file, out.kind);
    try expectEqual(@as(u64, 5), out.size_bytes);
    try expect(out.created.valid);
    try expectEqual(@as(u32, 250_000_000), out.created.value.nanosecond);
    try expect(!out.modified.valid);
}

test "stat: a directory is classified as a directory" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/books", true, "");
    var out: core.Stat = .{};
    try expectEqual(core.ok, fake.names().stat.?(fake.fake_bound_ctx, "/books", &out));
    try expectEqual(core.node_directory, out.kind);
}

test "stat: a clean miss is success with no node kind" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var out: core.Stat = .{ .kind = core.node_file, .exists = true };
    try expectEqual(core.ok, fake.names().stat.?(fake.fake_bound_ctx, "/nope", &out));
    try expect(!out.exists);
    try expectEqual(core.node_none, out.kind);
}

test "stat: a native failure is returned without writing the output" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    fake.fake_stat_rc = core.err_invalid_state;
    var out: core.Stat = .{ .size_bytes = 77 };
    try expectEqual(core.err_invalid_state, fake.names().stat.?(fake.fake_bound_ctx, "/x", &out));
    try expectEqual(@as(u64, 77), out.size_bytes);
}

test "mkdir, unlink and rmdir all dispatch on the prefixed path" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    try expectEqual(core.ok, fake.names().mkdir.?(fake.fake_bound_ctx, "/books"));
    try expect(fake.pathEq(&fake.fake_last_path, "ram:/books"));
    _ = fake.addNode("ram:/books/a.cbz", false, "x");
    try expectEqual(core.ok, fake.names().unlink.?(fake.fake_bound_ctx, "/books/a.cbz"));
    try expect(fake.pathEq(&fake.fake_last_path, "ram:/books/a.cbz"));
    try expectEqual(core.ok, fake.names().rmdir.?(fake.fake_bound_ctx, "/books"));
    try expect(fake.pathEq(&fake.fake_last_path, "ram:/books"));
    try expectEqual(@as(u32, 1), fake.fake_mkdir_calls);
    try expectEqual(@as(u32, 1), fake.fake_unlink_calls);
    try expectEqual(@as(u32, 1), fake.fake_rmdir_calls);
}

test "rename: replace=true overwrites an existing file and leaves destination intact on missing source" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/a", false, "fresh");
    _ = fake.addNode("ram:/b", false, "stale");
    try expectEqual(
        core.ok,
        fake.names().rename.?(fake.fake_bound_ctx, "/a", "/b", true),
    );
    try expectEqual(@as(u32, 1), fake.fake_unlink_calls);
    try expectEqual(@as(u32, 1), fake.fake_rename_calls);
    try expect(fake.findNode("ram:/a") == null);
    const dst = fake.findNode("ram:/b").?;
    try expect(std.mem.eql(u8, fake.fake_nodes[dst].data[0..fake.fake_nodes[dst].length], "fresh"));

    // Missing source must not unlink existing destination.
    fake.fake_unlink_calls = 0;
    try expectEqual(
        fake.err_not_found,
        fake.names().rename.?(fake.fake_bound_ctx, "/missing", "/b", true),
    );
    try expectEqual(@as(u32, 0), fake.fake_unlink_calls);
    try expect(fake.findNode("ram:/b") != null);

    // Self-rename with replace=true is a clean no-op.
    fake.fake_rename_calls = 0;
    try expectEqual(core.ok, fake.names().rename.?(fake.fake_bound_ctx, "/b", "/b", true));
    try expectEqual(@as(u32, 0), fake.fake_unlink_calls);
    try expectEqual(@as(u32, 0), fake.fake_rename_calls);

    // Replacing a directory is rejected without unlinking it.
    _ = fake.addNode("ram:/dir", true, "");
    try expectEqual(
        core.err_invalid_arg,
        fake.names().rename.?(fake.fake_bound_ctx, "/b", "/dir", true),
    );
    try expectEqual(@as(u32, 0), fake.fake_unlink_calls);
}

test "rename: both paths are built in separate scratch buffers" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/a", false, "x");
    try expectEqual(core.ok, fake.names().rename.?(fake.fake_bound_ctx, "/a", "/b", false));
    try expect(fake.pathEq(&fake.fake_last_path, "ram:/a"));
    try expect(fake.pathEq(&fake.fake_last_path_b, "ram:/b"));
}

test "space: the three portable fields are copied from the live mount" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var out: core.Space = .{};
    try expectEqual(core.ok, fake.names().space.?(fake.fake_bound_ctx, &out));
    try expect(fake.pathEq(&fake.fake_last_path, "ram"));
    try expectEqual(@as(u64, 4096), out.total_bytes);
    try expectEqual(@as(u64, 1024), out.free_bytes);
    try expectEqual(@as(u64, 3072), out.used_bytes);
}

test "space: a native failure leaves the output alone" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    fake.fake_space_rc = core.err_invalid_state;
    var out: core.Space = .{ .total_bytes = 9 };
    try expectEqual(core.err_invalid_state, fake.names().space.?(fake.fake_bound_ctx, &out));
    try expectEqual(@as(u64, 9), out.total_bytes);
}

// listdir

const Collector = struct {
    seen: u32 = 0,
    stop_after: u32 = 0xFFFF_FFFF,
    fail_at: u32 = 0xFFFF_FFFF,

    fn callback(ctx: ?*anyopaque, entry: *const core.Dirent, out_continue: *bool) u16 {
        const self: *Collector = @ptrCast(@alignCast(ctx.?));
        _ = entry;
        self.seen += 1;
        if (self.seen == self.fail_at) return core.err_invalid_state;
        if (self.seen >= self.stop_after) out_continue.* = false;
        return core.ok;
    }
};

test "listdir: the budget bounds delivery and reports an incomplete walk" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/a", false, "1");
    _ = fake.addNode("ram:/b", false, "22");
    _ = fake.addNode("ram:/c", false, "333");
    var collector = Collector{};
    var count: u32 = 0;
    var complete: bool = true;
    try expectEqual(core.ok, fake.names().listdir.?(
        fake.fake_bound_ctx,
        "/",
        2,
        &Collector.callback,
        &collector,
        &count,
        &complete,
    ));
    try expectEqual(@as(u32, 2), count);
    try expectEqual(@as(u32, 2), collector.seen);
    try expect(!complete);
}

test "listdir: a complete walk within budget reports complete" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/a", false, "1");
    var collector = Collector{};
    var count: u32 = 0;
    var complete: bool = false;
    try expectEqual(core.ok, fake.names().listdir.?(
        fake.fake_bound_ctx,
        "/",
        8,
        &Collector.callback,
        &collector,
        &count,
        &complete,
    ));
    try expectEqual(@as(u32, 1), count);
    try expect(complete);
}

test "listdir: a callback error outranks the native result" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/a", false, "1");
    fake.fake_listdir_rc = core.err_not_supported;
    var collector = Collector{ .fail_at = 1 };
    var count: u32 = 0;
    var complete: bool = true;
    try expectEqual(core.err_invalid_state, fake.names().listdir.?(
        fake.fake_bound_ctx,
        "/",
        8,
        &Collector.callback,
        &collector,
        &count,
        &complete,
    ));
    try expect(!complete);
}

test "listdir: the native result stands when the callback is clean" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    fake.fake_listdir_rc = core.err_not_supported;
    var collector = Collector{};
    var count: u32 = 0;
    var complete: bool = false;
    try expectEqual(core.err_not_supported, fake.names().listdir.?(
        fake.fake_bound_ctx,
        "/",
        8,
        &Collector.callback,
        &collector,
        &count,
        &complete,
    ));
    try expectEqual(@as(u32, 0), count);
    try expect(complete);
}

// directory cursors

test "dir_open: a span too small for the cursor is no_mem" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var span: [4096]u8 align(16) = undefined;
    try expectEqual(core.err_no_mem, fake.names().dir_open.?(fake.fake_bound_ctx, "/", &span, 4));
}

test "dir_open: a span too small for the format workspace is no_mem" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var span: [4096]u8 align(16) = undefined;
    const just_the_cursor: u32 = @sizeOf(core.DirectoryState) + 4;
    try expectEqual(core.err_no_mem, fake.names().dir_open.?(fake.fake_bound_ctx, "/", &span, just_the_cursor));
}

test "dir_open: the format workspace lands past the cursor, correctly aligned" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var span: [4096]u8 align(16) = undefined;
    try expectEqual(core.ok, fake.names().dir_open.?(fake.fake_bound_ctx, "/", &span, span.len));
    try expect(fake.pathEq(&fake.fake_last_path, "ram:/"));
    try expect(fake.fake_last_dir_workspace >= @intFromPtr(&span) + @sizeOf(core.DirectoryState));
    try expectEqual(@as(usize, 0), fake.fake_last_dir_workspace % 8);
    try expectEqual(@as(u32, span.len) - @as(u32, @intCast(fake.fake_last_dir_workspace - @intFromPtr(&span))), fake.fake_last_dir_bytes);
}

test "dir_next: an entry is copied and classified, then the walk ends cleanly" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/books", true, "");
    var span: [4096]u8 align(16) = undefined;
    try expectEqual(core.ok, fake.names().dir_open.?(fake.fake_bound_ctx, "/", &span, span.len));
    var value: core.DirentValue = core.DirentValue{};
    var have: bool = false;
    try expectEqual(core.ok, fake.names().dir_next.?(fake.fake_bound_ctx, &span, &value, &have));
    try expect(have);
    try expectEqual(core.node_directory, value.kind);
    try expectEqual(@as(u16, 10), value.name_bytes);
    try expect(std.mem.eql(u8, value.name[0..10], "ram:/books"));
    try expectEqual(core.ok, fake.names().dir_next.?(fake.fake_bound_ctx, &span, &value, &have));
    try expect(!have);
}

test "dir_close: the cursor is consumed through the same span" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var span: [4096]u8 align(16) = undefined;
    try expectEqual(core.ok, fake.names().dir_open.?(fake.fake_bound_ctx, "/", &span, span.len));
    try expectEqual(core.ok, fake.names().dir_close.?(fake.fake_bound_ctx, &span));
    const cursor: *core.DirectoryState = @ptrFromInt(core.dirCursorBase(@intFromPtr(&span)));
    try expect(!cursor.native.is_open);
}

test "dir ops: null directory_state is rejected with null_ptr" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var value: core.DirentValue = core.DirentValue{};
    var have: bool = false;
    try expectEqual(core.err_null_ptr, fake.names().dir_open.?(fake.fake_bound_ctx, "/", null, 4096));
    try expectEqual(core.err_null_ptr, fake.names().dir_next.?(fake.fake_bound_ctx, null, &value, &have));
    try expectEqual(core.err_null_ptr, fake.names().dir_close.?(fake.fake_bound_ctx, null));
}

test "open: an undersized workspace is no_mem before any mode check" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var file: core.FileState = .{};
    try expectEqual(
        core.err_no_mem,
        fake.streams().open.?(fake.fake_bound_ctx, "/a", core.open_create_new, &file, 0),
    );
    try expectEqual(@as(u32, 0), fake.fake_open_calls);
}

test "open: create-new opens absent leaf in write mode, refuses existing, and forwards stat errors" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var file: core.FileState = .{};
    const bytes = @sizeOf(core.FileState);

    try expectEqual(core.ok, fake.streams().open.?(
        fake.fake_bound_ctx,
        "/fresh",
        core.open_create_new,
        &file,
        bytes,
    ));
    try expectEqual(@as(u32, 1), fake.fake_stat_calls);
    try expectEqual(@as(u32, 1), fake.fake_open_calls);
    try expectEqual(core.fs_mode_write, fake.fake_last_open_mode);
    try expectEqual(core.ok, fake.streams().close.?(fake.fake_bound_ctx, &file));

    fake.fake_open_calls = 0;
    _ = fake.addNode("ram:/taken", false, "x");
    try expectEqual(core.err_exists, fake.streams().open.?(
        fake.fake_bound_ctx,
        "/taken",
        core.open_create_new,
        &file,
        bytes,
    ));
    try expectEqual(@as(u32, 0), fake.fake_open_calls);

    fake.fake_stat_rc = core.err_invalid_arg;
    try expectEqual(core.err_invalid_arg, fake.streams().open.?(
        fake.fake_bound_ctx,
        "/statfail",
        core.open_create_new,
        &file,
        bytes,
    ));
    try expectEqual(@as(u32, 0), fake.fake_open_calls);
}

test "stream: write, seek, tell, size, read and close round trip" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var file: core.FileState = .{};
    const bytes = @sizeOf(core.FileState);
    try expectEqual(core.ok, fake.streams().open.?(
        fake.fake_bound_ctx,
        "/a.bin",
        core.open_write_truncate,
        &file,
        bytes,
    ));
    try expectEqual(core.fs_mode_write, fake.fake_last_open_mode);
    var written: u32 = 0;
    try expectEqual(core.ok, fake.streams().write.?(fake.fake_bound_ctx, &file, "hello", 5, &written));
    try expectEqual(@as(u32, 5), written);
    var offset: u64 = 0;
    try expectEqual(core.ok, fake.streams().tell.?(fake.fake_bound_ctx, &file, &offset));
    try expectEqual(@as(u64, 5), offset);
    var size: u64 = 0;
    try expectEqual(core.ok, fake.streams().size.?(fake.fake_bound_ctx, &file, &size));
    try expectEqual(@as(u64, 5), size);
    try expectEqual(core.ok, fake.streams().seek.?(fake.fake_bound_ctx, &file, 1));
    var buf: [8]u8 = @splat(0);
    var got: u32 = 0;
    try expectEqual(core.ok, fake.streams().read.?(fake.fake_bound_ctx, &file, &buf, buf.len, &got));
    try expectEqual(@as(u32, 4), got);
    try expect(std.mem.eql(u8, buf[0..4], "ello"));
    try expectEqual(core.ok, fake.streams().close.?(fake.fake_bound_ctx, &file));
    try expectEqual(@as(?*anyopaque, null), file.native);
}

test "write: a failed native write publishes no byte count" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var file: core.FileState = .{};
    try expectEqual(core.ok, fake.streams().open.?(
        fake.fake_bound_ctx,
        "/a.bin",
        core.open_write_truncate,
        &file,
        @sizeOf(core.FileState),
    ));
    fake.fake_write_rc = core.err_invalid_state;
    var written: u32 = 0xFFFF;
    try expectEqual(
        core.err_invalid_state,
        fake.streams().write.?(fake.fake_bound_ctx, &file, "hello", 5, &written),
    );
    try expectEqual(@as(u32, 0xFFFF), written);
}

test "close: the handle is consumed even when the native close fails" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var file: core.FileState = .{};
    try expectEqual(core.ok, fake.streams().open.?(
        fake.fake_bound_ctx,
        "/a.bin",
        core.open_write_truncate,
        &file,
        @sizeOf(core.FileState),
    ));
    fake.fake_close_rc = core.err_invalid_state;
    try expectEqual(core.err_invalid_state, fake.streams().close.?(fake.fake_bound_ctx, &file));
    try expectEqual(@as(?*anyopaque, null), file.native);
}

test "stream: sync is deliberately absent" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    try expectEqual(@as(?*const fn (?*anyopaque, ?*anyopaque) u16, null), fake.streams().sync);
    try expectEqual(@as(u32, 0), fake.fake_bound_caps.flags & core.cap_file_sync);
}

// transactions

const Validator = struct {
    calls: u32 = 0,
    rc: u16 = 0,
    read_bytes: u32 = 0,

    fn run(ctx: ?*anyopaque, staged: *abi.File) u16 {
        const self: *Validator = @ptrCast(@alignCast(ctx.?));
        self.calls += 1;
        var buf: [32]u8 = @splat(0);
        var got: u32 = 0;
        const iface = staged.iface.?;
        const read_rc = iface.read.?(staged.ctx, staged.state, &buf, buf.len, &got);
        if (read_rc != core.ok) return read_rc;
        self.read_bytes = got;
        return self.rc;
    }
};

fn beginTransaction(txn: *core.TransactionState) u16 {
    return fake.txns().begin.?(
        fake.fake_bound_ctx,
        txn,
        @sizeOf(core.TransactionState),
        "/books/new.cbz",
        core.txn_create_new,
    );
}

test "begin: an undersized workspace is no_mem before the policy check" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.err_no_mem, fake.txns().begin.?(
        fake.fake_bound_ctx,
        &txn,
        8,
        "/a",
        core.txn_replace_atomic,
    ));
}

test "begin: invalid policy is rejected and replace-atomic overwrites on commit" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.err_invalid_arg, fake.txns().begin.?(
        fake.fake_bound_ctx,
        &txn,
        @sizeOf(core.TransactionState),
        "/books/live.cbz",
        core.txn_replace_atomic + 1,
    ));
    try expectEqual(@as(u32, 0), fake.fake_stat_calls);

    _ = fake.addNode("ram:/books/live.cbz", false, "old");
    try expectEqual(core.ok, fake.txns().begin.?(
        fake.fake_bound_ctx,
        &txn,
        @sizeOf(core.TransactionState),
        "/books/live.cbz",
        core.txn_replace_atomic,
    ));
    var written: u32 = 0;
    try expectEqual(core.ok, fake.txns().write.?(fake.fake_bound_ctx, &txn, "new-v2", 6, &written));
    var validator = Validator{};
    try expectEqual(
        core.ok,
        fake.txns().validate.?(fake.fake_bound_ctx, &txn, &Validator.run, &validator),
    );
    var published = false;
    try expectEqual(core.ok, fake.txns().commit.?(fake.fake_bound_ctx, &txn, &published));
    try expect(published);
    const live = fake.findNode("ram:/books/live.cbz").?;
    try expect(std.mem.eql(u8, fake.fake_nodes[live].data[0..fake.fake_nodes[live].length], "new-v2"));
}

test "begin: an existing destination is refused and never staged" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/books/new.cbz", false, "old");
    var txn: core.TransactionState = undefined;
    try expectEqual(core.err_exists, beginTransaction(&txn));
    try expectEqual(@as(u32, 0), fake.fake_open_calls);
}

test "begin: a private sibling stage is opened beside the destination" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    try expect(txn.writer_open);
    try expect(txn.stage_exists);
    try expect(std.mem.eql(u8, txn.destination[0..14], "/books/new.cbz"));
    try expect(std.mem.eql(u8, txn.stage[0..19], "/books/TX000001.TMP"));
    try expectEqual(core.fs_mode_write, fake.fake_last_open_mode);
}

test "begin: a colliding stage name is skipped by the bounded search" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    _ = fake.addNode("ram:/books/TX000001.TMP", false, "busy");
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    try expect(std.mem.eql(u8, txn.stage[0..19], "/books/TX000002.TMP"));
}

test "write and seek: a closed writer is invalid_state" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = core.TransactionState{};
    var written: u32 = 0;
    try expectEqual(
        core.err_invalid_state,
        fake.txns().write.?(fake.fake_bound_ctx, &txn, "x", 1, &written),
    );
    try expectEqual(core.err_invalid_state, fake.txns().seek.?(fake.fake_bound_ctx, &txn, 0));
}

test "seek: an offset past the stage length is invalid_size" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    var written: u32 = 0;
    try expectEqual(core.ok, fake.txns().write.?(fake.fake_bound_ctx, &txn, "abcd", 4, &written));
    try expectEqual(core.err_invalid_size, fake.txns().seek.?(fake.fake_bound_ctx, &txn, 5));
    try expectEqual(core.ok, fake.txns().seek.?(fake.fake_bound_ctx, &txn, 4));
    try expectEqual(core.ok, fake.txns().seek.?(fake.fake_bound_ctx, &txn, 0));
}

test "validate: the writer is closed, the stage reopened read-only, then closed" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    var written: u32 = 0;
    try expectEqual(core.ok, fake.txns().write.?(fake.fake_bound_ctx, &txn, "payload", 7, &written));
    var validator = Validator{};
    try expectEqual(
        core.ok,
        fake.txns().validate.?(fake.fake_bound_ctx, &txn, &Validator.run, &validator),
    );
    try expectEqual(@as(u32, 1), validator.calls);
    try expectEqual(@as(u32, 7), validator.read_bytes);
    try expectEqual(core.fs_mode_read, fake.fake_last_open_mode);
    try expect(!txn.writer_open);
    try expectEqual(@as(?*anyopaque, null), txn.file_state.native);
}

test "validate: a staged read failure is returned after the reader closes" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    var written: u32 = 0;
    try expectEqual(core.ok, fake.txns().write.?(fake.fake_bound_ctx, &txn, "payload", 7, &written));
    var validator = Validator{};
    fake.fake_read_rc = core.err_invalid_state;
    try expectEqual(
        core.err_invalid_state,
        fake.txns().validate.?(fake.fake_bound_ctx, &txn, &Validator.run, &validator),
    );
    try expectEqual(@as(u32, 1), validator.calls);
    try expectEqual(@as(u32, 0), validator.read_bytes);
    try expectEqual(@as(u32, 2), fake.fake_close_calls);
    try expect(!txn.writer_open);
    try expect(txn.stage_exists);
    try expectEqual(@as(?*anyopaque, null), txn.file_state.native);
}

test "validate: a validator refusal outranks the closing result" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    var validator = Validator{ .rc = core.err_invalid_arg };
    try expectEqual(
        core.err_invalid_arg,
        fake.txns().validate.?(fake.fake_bound_ctx, &txn, &Validator.run, &validator),
    );
    try expect(!txn.writer_open);
}

test "validate: an unopened writer is invalid_state" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = core.TransactionState{};
    var validator = Validator{};
    try expectEqual(
        core.err_invalid_state,
        fake.txns().validate.?(fake.fake_bound_ctx, &txn, &Validator.run, &validator),
    );
    try expectEqual(@as(u32, 0), validator.calls);
}

test "commit: a validated stage is published by a no-replace rename" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    var written: u32 = 0;
    try expectEqual(core.ok, fake.txns().write.?(fake.fake_bound_ctx, &txn, "data", 4, &written));
    var validator = Validator{};
    try expectEqual(
        core.ok,
        fake.txns().validate.?(fake.fake_bound_ctx, &txn, &Validator.run, &validator),
    );
    var published: bool = false;
    try expectEqual(core.ok, fake.txns().commit.?(fake.fake_bound_ctx, &txn, &published));
    try expect(published);
    try expect(!txn.stage_exists);
    try expect(fake.pathEq(&fake.fake_last_path_b, "ram:/books/new.cbz"));
    try expect(fake.findNode("ram:/books/new.cbz") != null);
}

test "commit: an open writer blocks publication" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    var published: bool = true;
    try expectEqual(
        core.err_invalid_state,
        fake.txns().commit.?(fake.fake_bound_ctx, &txn, &published),
    );
    try expectEqual(@as(u32, 0), fake.fake_rename_calls);
}

test "commit: a failed rename leaves the transaction abortable" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    var validator = Validator{};
    try expectEqual(
        core.ok,
        fake.txns().validate.?(fake.fake_bound_ctx, &txn, &Validator.run, &validator),
    );
    fake.fake_rename_rc = core.err_exists;
    var published: bool = false;
    try expectEqual(core.err_exists, fake.txns().commit.?(fake.fake_bound_ctx, &txn, &published));
    try expect(!published);
    try expect(txn.stage_exists);
}

test "abort: the writer is closed and the stage removed" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    try expectEqual(core.ok, fake.txns().abort.?(fake.fake_bound_ctx, &txn));
    try expect(!txn.writer_open);
    try expect(!txn.stage_exists);
    try expectEqual(@as(u32, 1), fake.fake_unlink_calls);
    try expect(fake.findNode("ram:/books/TX000001.TMP") == null);
}

test "abort: the first failure wins and only released resources are cleared" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    fake.fake_close_rc = core.err_invalid_state;
    fake.fake_unlink_rc = core.err_not_supported;
    try expectEqual(core.err_invalid_state, fake.txns().abort.?(fake.fake_bound_ctx, &txn));
    try expect(!txn.writer_open);
    try expect(txn.stage_exists);
}

test "abort: a transaction with nothing owned is a clean no-op" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = core.TransactionState{};
    try expectEqual(core.ok, fake.txns().abort.?(fake.fake_bound_ctx, &txn));
    try expectEqual(@as(u32, 0), fake.fake_unlink_calls);
    try expectEqual(@as(u32, 0), fake.fake_close_calls);
}

test "commit: a second commit after publication or abort is invalid_state" {
    var fixture = fake.Fixture{};
    try expectEqual(core.ok, fake.mountedFat(&fixture, false));
    var txn: core.TransactionState = undefined;
    try expectEqual(core.ok, beginTransaction(&txn));
    var validator = Validator{};
    try expectEqual(
        core.ok,
        fake.txns().validate.?(fake.fake_bound_ctx, &txn, &Validator.run, &validator),
    );
    var published: bool = false;
    try expectEqual(core.ok, fake.txns().commit.?(fake.fake_bound_ctx, &txn, &published));
    try expect(published);
    try expectEqual(@as(u32, 1), fake.fake_rename_calls);

    published = false;
    try expectEqual(core.err_invalid_state, fake.txns().commit.?(fake.fake_bound_ctx, &txn, &published));
    try expect(!published);
    try expectEqual(@as(u32, 1), fake.fake_rename_calls);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility export table for `fw_fs` symbols still
//! linked by external C-ABI callers (`tests/support/zig/*`, `examples/*`).
//! Scheduled for deletion in W5C once all callers use `@import("fw_fs")`.

const c = @import("standalone_fs_types.zig");
const root = @import("root.zig");

export fn ra8_fs_format(backend: ?*const c.FsBackend, opts: ?*const c.FsFormatOpts) c.Ra8Err {
    return root.fat_mount.ra8_fs_format(backend, opts);
}

export fn ra8_fs_mount(backend: ?*const c.FsBackend, out_handle: ?*?*c.FsMount) c.Ra8Err {
    return root.fat_mount.ra8_fs_mount(backend, out_handle);
}

export fn ra8_fs_mount_partition(backend: ?*const c.FsBackend, index: u8, out_handle: ?*?*c.FsMount) c.Ra8Err {
    return root.fat_mount.ra8_fs_mount_partition(backend, index, out_handle);
}

export fn ra8_fs_unmount(handle: ?*c.FsMount) c.Ra8Err {
    return root.fat_mount.ra8_fs_unmount(handle);
}

export fn ra8_fs_open(handle: ?*c.FsMount, path: ?[*:0]const u8, mode: c.FsMode, out_file: ?*?*c.FsFile) u16 {
    return root.file.ra8_fs_open(handle, path, mode, out_file);
}

export fn ra8_fs_close(file: ?*c.FsFile) u16 {
    return root.file.ra8_fs_close(file);
}

export fn ra8_fs_read(file: ?*c.FsFile, buf: ?[*]u8, max_len: u32, got_len: ?*u32) u16 {
    return root.fat_fileio.ra8_fs_read(file, buf, max_len, got_len);
}

export fn ra8_fs_write(file: ?*c.FsFile, buf: ?[*]const u8, len: u32) u16 {
    return root.fat_fileio.ra8_fs_write(file, buf, len);
}

export fn ra8_fs_write_file(handle: ?*c.FsMount, path: ?[*:0]const u8, data: ?[*]const u8, len: u32) u16 {
    return root.fat_fileio.ra8_fs_write_file(handle, path, data, len);
}

export fn ra8_fs_seek(file: ?*c.FsFile, offset_bytes: u64) u16 {
    return root.fat_fileio.ra8_fs_seek(file, offset_bytes);
}

export fn ra8_fs_tell(file: ?*const c.FsFile, out_offset: ?*u64) u16 {
    return root.fat_fileio.ra8_fs_tell(file, out_offset);
}

export fn ra8_fs_size(file: ?*const c.FsFile, out_bytes: ?*u64) u16 {
    return root.fat_fileio.ra8_fs_size(file, out_bytes);
}

export fn ra8_fs_truncate(file: ?*c.FsFile, new_size: u64) u16 {
    return root.trunc.ra8_fs_truncate(file, new_size);
}

export fn ra8_fs_stat(handle: ?*const c.FsMount, path: ?[*:0]const u8, out: ?*c.FsStat) u16 {
    return root.stat.ra8_fs_stat(handle, path, out);
}

export fn ra8_fs_set_attr(handle: ?*const c.FsMount, path: ?[*:0]const u8, set_mask: u8, clear_mask: u8) u16 {
    return root.attr.ra8_fs_set_attr(handle, path, set_mask, clear_mask);
}

export fn ra8_fs_utime(
    handle: ?*const c.FsMount,
    path: ?[*:0]const u8,
    create: ?*const c.FsDateTime,
    modify: ?*const c.FsDateTime,
    access: ?*const c.FsDateTime,
) u16 {
    return root.utime.ra8_fs_utime(handle, path, create, modify, access);
}

export fn ra8_fs_mkdir(handle: ?*const c.FsMount, path: ?[*:0]const u8) u16 {
    return root.dirmk.ra8_fs_mkdir(handle, path);
}

export fn ra8_fs_rmdir(handle: ?*const c.FsMount, path: ?[*:0]const u8) u16 {
    return root.dirmk.ra8_fs_rmdir(handle, path);
}

export fn ra8_fs_listdir(handle: ?*const c.FsMount, path: ?[*:0]const u8, cb: c.FsListDirCb, ctx: ?*anyopaque) u16 {
    return root.fat_dir.ra8_fs_listdir(handle, path, cb, ctx);
}

export fn ra8_fs_dir_open(handle: ?*c.FsMount, path: ?[*:0]const u8, directory_opt: ?*align(1) c.FsDir) u16 {
    return root.fat_dir.ra8_fs_dir_open(handle, path, directory_opt);
}

export fn ra8_fs_dir_next(directory_opt: ?*align(1) c.FsDir, out_opt: ?*c.FsDirent, out_entry_opt: ?*bool) u16 {
    return root.fat_dir.ra8_fs_dir_next(directory_opt, out_opt, out_entry_opt);
}

export fn ra8_fs_dir_close(directory_opt: ?*align(1) c.FsDir) u16 {
    return root.fat_dir.ra8_fs_dir_close(directory_opt);
}

export fn ra8_fs_unlink(handle: ?*const c.FsMount, path: ?[*:0]const u8) u16 {
    return root.fat_dir.ra8_fs_unlink(handle, path);
}

export fn ra8_fs_rename(handle: ?*const c.FsMount, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) u16 {
    return root.fat_dir.ra8_fs_rename(handle, old_path, new_path);
}

export fn ra8_fs_get_label(handle: ?*const c.FsMount, out: ?[*]u8, out_len: u32) u16 {
    return root.label.ra8_fs_get_label(handle, out, out_len);
}

export fn ra8_fs_set_label(handle: ?*const c.FsMount, label: ?[*:0]const u8) u16 {
    return root.label.ra8_fs_set_label(handle, label);
}

export fn ra8_fs_free_space(handle: ?*const c.FsMount, out: ?*c.FsSpace) u16 {
    return root.space.ra8_fs_free_space(handle, out);
}

export fn ra8_fs_set_lock(lock: ?*const root.lock.Lock) u16 {
    return root.lock.ra8_fs_set_lock(lock);
}

export fn ra8_fs_set_clock(clock: ?*const c.FsClock) u16 {
    return root.time.ra8_fs_set_clock(clock);
}

export fn ra8_fs_check(handle: ?*c.FsMount, bitmap: ?[*]u8, bitmap_bytes: u32, report: ?*c.FsCheckReport) u16 {
    return root.check.ra8_fs_check(handle, bitmap, bitmap_bytes, report);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the `fw_fs` archive: pure-Zig filesystem modules with direct
//! sibling imports and public `ra8_fs_*` ABI exports.

pub const c = @import("standalone_fs_types.zig");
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
pub const compat_exports = @import("compat_exports.zig");

comptime {
    _ = lock;
    _ = exfat_label;
    _ = attr;
    _ = utime;
    _ = space;
    _ = gpt;
    _ = lfn;
    _ = utf;
    _ = upcase;
    _ = exfat_openw;
    _ = free_chain;
    _ = dirmk;
    _ = stat;
    _ = exfat_write;
    _ = trunc;
    _ = lfn_find;
    _ = exfat_read;
    _ = exfat_hash;
    _ = exfat_stream;
    _ = exfat_fmt;
    _ = exfat_mutate;
    _ = exfat_dir;
    _ = alloc;
    _ = file;
    _ = resolve;
    _ = label;
    _ = fat_core;
    _ = dir_run;
    _ = dir_erase;
    _ = dir_write;
    _ = dir_walk;
    _ = prim;
    _ = fmt;
    _ = fat_entry;
    _ = check;
    _ = fat_dir;
    _ = fat_fileio;
    _ = fat_state;
    _ = fat_bytes;
    _ = fat_mount;
    _ = time;
    _ = compat_exports;
}

test {
    _ = alloc;
    _ = check;
    _ = exfat_hash;
    _ = fat_bytes;
}

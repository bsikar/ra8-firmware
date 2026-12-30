//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT listdir / unlink / rename directory-entry operations.
//!
//! The verbs that read and rewrite entries in a
//! directory that already exists: listing it, deleting a file from it, and
//! renaming one in place, dispatched across FAT and exFAT volumes. `unlink`
//! refuses a directory -- freeing the cluster chain behind one orphans every
//! file inside it; removing a directory is `rmdir`'s job, in
//! `ra8_fs_dirmk.zig`. Every helper the FAT halves call is already Zig:
//! resolution (`ra8_fs_resolve.zig`), the sector walk
//! (`ra8_fs_dir_walk.zig`), LFN reassembly (`ra8_fs_lfn.zig`),
//! lookup, erase and reserve/commit, so this unit is pure orchestration and
//! the exFAT halves are one dispatch away.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_dir_erase = @import("ra8_fs_dir_erase.zig");
const fs_dir_walk = @import("ra8_fs_dir_walk.zig");
const fs_dir_write = @import("ra8_fs_dir_write.zig");
const fs_exfat_dir = @import("ra8_fs_exfat_dir.zig");
const fs_exfat_mutate = @import("ra8_fs_exfat_mutate.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_file = @import("ra8_fs_file.zig");
const fs_free_chain = @import("ra8_fs_free_chain.zig");
const fs_lfn = @import("ra8_fs_lfn.zig");
const fs_lfn_find = @import("ra8_fs_lfn_find.zig");
const fs_lock = @import("ra8_fs_lock.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_resolve = @import("ra8_fs_resolve.zig");
const fs_time = @import("ra8_fs_time.zig");
const fs_utf = @import("ra8_fs_utf.zig");

const Mount = c.FsMount;
const ok: u16 = c.ra8_ok;
const err_null_ptr: u16 = c.ra8_err_null_ptr;
const err_invalid_state: u16 = c.ra8_err_invalid_state;
const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
const err_not_found: u16 = c.ra8_err_not_found;
const err_access_denied: u16 = c.ra8_err_access_denied;
const err_exists: u16 = c.ra8_err_exists;
const err_not_supported: u16 = c.ra8_err_not_supported;
const err_busy: u16 = c.ra8_err_busy;

const entry_bytes: u32 = @intCast(c.ra8_fs_dir_entry_bytes);
const entry_off: usize = entry_bytes;
const off_name: usize = @intCast(c.dir_off_name);
const off_attr: usize = @intCast(c.dir_off_attr);
const off_ntres: usize = @intCast(c.dir_off_ntres);
const off_file_size: usize = @intCast(c.dir_off_file_size);
const marker_free_perm: u8 = @intCast(c.dir_marker_free_perm);
const marker_free_used: u8 = @intCast(c.dir_marker_free_used);
const marker_dot: u8 = @intCast(c.dir_marker_dot);
const attr_lfn: u8 = @intCast(c.ra8_fs_attr_lfn);
const attr_directory: u8 = @intCast(c.ra8_fs_attr_directory);
const attr_read_only: u8 = @intCast(c.ra8_fs_attr_read_only);
const first_data: u32 = @intCast(c.cluster_first_data);
const fs_type_exfat: c.FsType = .exfat;
const short_name_len: usize = @intCast(c.ra8_fs_short_name_len);
const lfn_utf8_cap: usize = @intCast(c.lfn_utf8_cap);
const dir_state_bytes: usize = @intCast(c.ra8_fs_dir_state_bytes);

/// Private state stored inside one public opaque directory cursor. The
/// public `FsDir` hands the caller 640 bytes of it; these members are
/// the same four the C kept, so the size assertion below carries over.
const DirPrivate = struct {
    mount: ?*const Mount = null,
    fat_walk: c.DirWalk = .{},
    fat_lfn: c.LfnState = .{},
    exfat_cursor: c.ExfatCursor = .{},
    finished: bool = false,
};

comptime {
    std.debug.assert(@sizeOf(DirPrivate) <= dir_state_bytes);
    std.debug.assert(@alignOf(DirPrivate) <= 8);
}

/// Recover the private cursor state from one public directory handle,
/// rejecting misaligned caller storage before casting.
fn state_of(directory: *align(1) c.FsDir) ?*DirPrivate {
    const bytes: [*]u8 = directory.*.state[0..].ptr;
    if (!std.mem.isAligned(@intFromPtr(bytes), @alignOf(DirPrivate))) {
        return null;
    }
    return @ptrCast(@alignCast(bytes));
}

/// Visit every visible entry in one already-loaded directory sector: skip
/// deleted (0xE5) and LFN (attr 0x0F) entries and the synthetic "." / ".."
/// directory entries, stop on the end-of-directory marker (0x00), and hand
/// the caller one callback per visible entry. Returns 1 when the
/// end-of-directory marker was hit so the caller can stop.
fn visit_sector(m: *const Mount, buf: [*]u8, lfn: *c.LfnState, cb: c.FsListDirCb, ctx: ?*anyopaque) u8 {
    const callback = cb orelse return 1;
    const eps = fs_prim.dir_eps(m);
    var e: u32 = 0;
    while (e < eps) : (e += 1) {
        const ent: [*]const u8 = buf + @as(usize, e) * entry_off;
        if (ent[off_name] == marker_free_perm) {
            return 1; // end-of-directory: the caller stops.
        }
        if (ent[off_name] == marker_free_used) {
            fs_lfn.lfn_reset(lfn); // a deleted slot breaks any in-progress chain
            continue;
        }
        if (ent[off_attr] == attr_lfn) {
            fs_lfn.lfn_add(lfn, ent);
            continue;
        }
        if (std.mem.eql(u8, ent[0..11], ".          ") or std.mem.eql(u8, ent[0..11], "..         ")) {
            fs_lfn.lfn_reset(lfn); // synthetic "." / ".." -- not reported to the caller
            continue;
        }
        // +1 for the NUL: a maximal 8.3 name "12345678.123" is 12 chars, and
        // sfn83_to_str writes the terminator at index 12 -- without the
        // slack that store would run into the next byte of the buffer.
        var short_name: [short_name_len + 1]u8 = @splat(0);
        // The NTRes case flags come along: an entry this driver wrote for
        // `data.log` stores `DATA LOG` with both flags set, and reporting
        // it as `DATA.LOG` would lose the caller's own name for no reason.
        fs_lfn.sfn83_to_str(ent + off_name, ent[off_ntres], &short_name);
        // Report the VFAT long name when the preceding chain matches; else
        // the 8.3. The chain is UTF-16 on disk and UTF-8 at this boundary,
        // and a chain that does not convert -- an unpaired surrogate, which
        // nothing conforming writes -- falls back to the alias rather than
        // being reported under a name that would not re-open it.
        var lname: [lfn_utf8_cap]u8 = @splat(0);
        var lnunits: u32 = 0;
        var have_long = false;
        const lunits = fs_lfn.lfn_units_for(lfn, ent[off_name..], &lnunits);
        if (lunits != null) {
            have_long = fs_utf.utf16_to_utf8(lunits, lnunits, &lname, @intCast(lfn_utf8_cap)) == ok;
        }
        const size: u64 = fs_prim.rd32(ent + off_file_size);
        const long_ptr: [*:0]const u8 = @ptrCast(&lname);
        const short_ptr: [*:0]const u8 = @ptrCast(&short_name);
        callback(if (have_long) long_ptr else short_ptr, ent[off_attr], size, ctx);
        fs_lfn.lfn_reset(lfn);
    }
    return 0;
}

/// Enumerate a directory: resolve `path` to a directory -- `resolve_dir`
/// on FAT, `exfat_resolve_dir` on exFAT -- and walk it, invoking `cb`
/// once per visible entry. Both filesystems take "/" or a nested path. FAT's
/// synthetic "." and ".." entries are not reported; exFAT has none to report.
fn listdir_locked(handle_opt: ?*const Mount, path_opt: ?[*:0]const u8, cb: c.FsListDirCb, ctx: ?*anyopaque) u16 {
    const handle = handle_opt orelse return err_null_ptr;
    const path = path_opt orelse return err_null_ptr;
    if (cb == null) return err_null_ptr;
    if (handle.*.in_use == 0) {
        return err_invalid_state;
    }
    if (handle.*.type == fs_type_exfat) {
        // Any exFAT directory, not just the root. A path that names nothing
        // reports not_found and one that names a FILE reports invalid_arg,
        // which is what the FAT side has always answered -- the two
        // filesystems no longer disagree about what "list this path" means.
        var dir: c.ExfatDir = .{};
        const xerr = fs_exfat_dir.exfat_resolve_dir(handle, path, &dir);
        if (xerr != ok) {
            return xerr;
        }
        return fs_exfat_mutate.exfat_listdir(handle, &dir, cb, ctx);
    }
    var loc: c.DirLoc = .{};
    const rerr = fs_resolve.resolve_dir(handle, path, &loc);
    if (rerr != ok) {
        return rerr;
    }
    var w: c.DirWalk = .{};
    fs_dir_walk.dir_walk_init_loc(handle, &loc, &w);
    var lfn: c.LfnState = .{};
    fs_lfn.lfn_reset(&lfn); // persists across sectors -- LFN chains can straddle them
    var eod: u8 = 0;
    const buf: [*]u8 = fs_fat_bytes.sec_walk();
    while (eod == 0) {
        const err = fs_prim.read_sector(handle, w.cur_lba, buf);
        if (err != ok) {
            return err;
        }
        if (visit_sector(handle, buf, &lfn, cb, ctx) != 0) {
            return ok;
        }
        const step = fs_dir_walk.dir_walk_next_sector(handle, &w, &eod);
        if (step != ok) {
            return step;
        }
    }
    return ok;
}

/// Advance an independent FAT cursor to its next directory sector:
/// delegates the format-specific sector walk and records clean end in the
/// stable cursor before returning the walk result. An error is returned
/// unchanged even when the walker also reports end.
fn fat_dir_advance_sector(state: *DirPrivate, m: *const Mount) u16 {
    var end: u8 = 0;
    const step = fs_dir_walk.dir_walk_next_sector(m, &state.fat_walk, &end);
    if (end != 0) {
        state.finished = true;
    }
    return step;
}

/// Scan one already-read sector's remaining entries for one visible entry:
/// advance the entry cursor across free/used/LFN/dot entries, assembling
/// valid LFN fragments, until a visible entry is copied, the directory's end
/// marker is found, or the sector is exhausted. `state.fat_walk.entry_idx`
/// is a byte offset and ends past every entry inspected.
fn fat_dir_scan_sector(state: *DirPrivate, m: *const Mount, sector: [*]const u8, out: *c.FsDirent, out_entry: *bool) void {
    const bps = fs_prim.bps(m);
    while (bps >= entry_bytes and state.fat_walk.entry_idx <= bps - entry_bytes) {
        const entry: [*]const u8 = sector + @as(usize, state.fat_walk.entry_idx);
        state.fat_walk.entry_idx += entry_bytes;
        if (entry[off_name] == marker_free_perm) {
            state.finished = true;
            return;
        }
        if (entry[off_name] == marker_free_used) {
            fs_lfn.lfn_reset(&state.fat_lfn);
            continue;
        }
        if (entry[off_attr] == attr_lfn) {
            fs_lfn.lfn_add(&state.fat_lfn, entry);
            continue;
        }
        if (std.mem.eql(u8, entry[0..11], ".          ") or std.mem.eql(u8, entry[0..11], "..         ")) {
            fs_lfn.lfn_reset(&state.fat_lfn);
            continue;
        }
        var short_name: [short_name_len + 1]u8 = @splat(0);
        var long_name: [lfn_utf8_cap]u8 = @splat(0);
        fs_lfn.sfn83_to_str(entry + off_name, entry[off_ntres], &short_name);
        var units: u32 = 0;
        const name_units = fs_lfn.lfn_units_for(&state.fat_lfn, entry[off_name..], &units);
        const short_ptr: [*:0]const u8 = @ptrCast(&short_name);
        const long_ptr: [*:0]const u8 = @ptrCast(&long_name);
        var name: [*:0]const u8 = short_ptr;
        if (name_units != null) {
            if (fs_utf.utf16_to_utf8(name_units, units, &long_name, @intCast(lfn_utf8_cap)) == ok) {
                name = long_ptr;
            }
        }
        var n: usize = 0;
        while (n + 1 < out.*.name.len and name[n] != 0) : (n += 1) {}
        @memcpy(out.*.name[0..n], name[0..n]);
        out.*.name[n] = 0;
        out.*.attr = entry[off_attr];
        out.*.size_bytes = fs_prim.rd32(entry + off_file_size);
        fs_lfn.lfn_reset(&state.fat_lfn);
        out_entry.* = true;
        return;
    }
}

/// Copy one visible FAT entry from an independent cursor: walk bounded
/// directory sectors, assemble valid LFN fragments, and copy one stable
/// name/attribute/size value per successful step. The cursor advances
/// monotonically and `out` never borrows sector scratch; a sector is
/// re-read on a later call, so total work stays linear in entries.
fn fat_dir_next(state: *DirPrivate, m: *const Mount, out: *c.FsDirent, out_entry: *bool) u16 {
    out_entry.* = false;
    const bps = fs_prim.bps(m);
    while (!state.finished) {
        if (bps < entry_bytes or state.fat_walk.entry_idx > bps - entry_bytes) {
            const step = fat_dir_advance_sector(state, m);
            if (step != ok) {
                return step;
            }
            if (state.finished) {
                return ok;
            }
        }
        const sector: [*]u8 = fs_fat_bytes.sec_walk();
        const err = fs_prim.read_sector(m, state.fat_walk.cur_lba, sector);
        if (err != ok) {
            return err;
        }
        fat_dir_scan_sector(state, m, sector, out, out_entry);
        if (out_entry.* or state.finished) {
            return ok;
        }
    }
    return ok;
}

/// Resolve and initialize one private filesystem cursor: select FAT or exFAT
/// path resolution from the mounted format and initialize only the matching
/// caller-owned walk state. Success initializes exactly one format-specific
/// cursor; failure publishes no open public cursor handle.
fn dir_open_locked(handle_opt: ?*Mount, path_opt: ?[*:0]const u8, state: *DirPrivate) u16 {
    const handle = handle_opt orelse return err_null_ptr;
    const path = path_opt orelse return err_null_ptr;
    if (handle.*.in_use == 0) {
        return err_invalid_state;
    }
    state.* = .{};
    state.mount = handle;
    var err: u16 = ok;
    if (handle.*.type == fs_type_exfat) {
        var dir: c.ExfatDir = .{};
        err = fs_exfat_dir.exfat_resolve_dir(handle, path, &dir);
        if (err == ok) {
            fs_exfat_read.exfat_cursor_init(&dir, &state.exfat_cursor);
        }
    } else {
        var location: c.DirLoc = .{};
        err = fs_resolve.resolve_dir(handle, path, &location);
        if (err == ok) {
            fs_dir_walk.dir_walk_init_loc(handle, &location, &state.fat_walk);
            fs_lfn.lfn_reset(&state.fat_lfn);
        }
    }
    return err;
}

/// Resolve a path to a deletable FILE's entry and first cluster: resolve the
/// parent, look the leaf up by either of its on-disk names, and require the
/// matched entry NOT to carry the directory attribute. The mirror image of
/// `rmdir_locate`: each verb refuses the kind of entry the other owns,
/// and both refuse before anything is freed.
fn unlink_locate(handle: *const Mount, path: [*:0]const u8, out: *c.DirTarget, out_cluster: *u32) u16 {
    var leaf: [*:0]const u8 = undefined;
    const rerr = fs_resolve.resolve_parent(handle, path, &out.parent, &leaf);
    if (rerr != ok) {
        return rerr;
    }
    const err = fs_lfn_find.dir_lookup_any(handle, &out.parent, leaf, &out.lba, &out.off, &out.entry);
    if (err != ok) {
        return err;
    }
    // The lookup matches on the name alone, so a directory matches like any
    // other entry. Freeing its chain orphans every file inside it -- their
    // clusters stay allocated in the FAT with nothing referencing them,
    // which fsck.fat reports as lost clusters.
    if ((out.entry[off_attr] & attr_directory) != 0) {
        return err_invalid_arg; // a directory: ra8_fs_rmdir() is the verb
    }
    // Honor the read-only attribute: a file a host marked read-only is not
    // deletable through the ordinary path, matching DOS/Windows `del`.
    // Refused before free_chain() touches the FAT, so a denied unlink
    // changes nothing.
    if ((out.entry[off_attr] & attr_read_only) != 0) {
        return err_access_denied;
    }
    out_cluster.* = fs_file.entry_first_cluster(out.entry[0..]);
    return ok;
}

/// Delete a file: free the cluster chain (if any) and mark the dir entry
/// deleted by writing 0xE5 to the first byte of the name field. Refuses a
/// directory: use `ra8_fs_rmdir()` for those.
pub fn unlink_locked(handle_opt: ?*const Mount, path_opt: ?[*:0]const u8) u16 {
    const handle = handle_opt orelse return err_null_ptr;
    const path = path_opt orelse return err_null_ptr;
    if (handle.*.in_use == 0) {
        return err_invalid_state;
    }
    if (handle.*.type == fs_type_exfat) {
        return fs_exfat_mutate.exfat_unlink(handle, path);
    }
    var t: c.DirTarget = .{};
    var cluster: u32 = 0;
    const lerr = unlink_locate(handle, path, &t, &cluster);
    if (lerr != ok) {
        return lerr;
    }
    if (cluster >= first_data) {
        const ferr = fs_free_chain.free_chain(handle, cluster);
        if (ferr != ok) {
            return ferr;
        }
    }
    // The whole chain, not only the 8.3 entry: clearing one slot left the
    // file's long-name entries on disk with a checksum nothing matched,
    // which fsck.fat and chkdsk both report as orphans.
    return fs_dir_erase.dir_erase_chain(handle, &t.parent, t.lba, t.off, t.entry[off_name..].ptr);
}

/// Resolve a rename's old/new paths to a shared parent and two leaves:
/// resolve both parents and require them to be the same directory, since an
/// in-place rename cannot move an entry between directories. The leaf
/// components are handed back unpacked, because whether either of them is an
/// 8.3 name is no longer the rename's business -- the reservation decides
/// that, and both sides may be long names.
fn rename_prepare(handle: *const Mount, old_path: [*:0]const u8, new_path: [*:0]const u8, out_parent: *c.DirLoc, out_old: *[*:0]const u8, out_new: *[*:0]const u8) u16 {
    var op: c.DirLoc = .{};
    var ol: [*:0]const u8 = undefined;
    const e1 = fs_resolve.resolve_parent(handle, old_path, &op, &ol);
    if (e1 != ok) {
        return e1;
    }
    var np: c.DirLoc = .{};
    var nl: [*:0]const u8 = undefined;
    const e2 = fs_resolve.resolve_parent(handle, new_path, &np, &nl);
    if (e2 != ok) {
        return e2;
    }
    if (op.is_root != np.is_root) {
        return err_not_supported;
    }
    if (op.is_root == 0 and op.cluster != np.cluster) {
        return err_not_supported;
    }
    out_parent.* = op;
    out_old.* = ol;
    out_new.* = nl;
    return ok;
}

/// Rename by writing the new entry first, then taking the old one away.
/// Rewriting the 11-byte name field in place, which is what this used to do,
/// cannot be right once long names exist: the entry may be the tail of a
/// VFAT chain that still spells the OLD name, and the new name may not fit
/// eleven bytes at all. So the entry is re-filed -- the old 32 bytes are
/// carried across verbatim as the template, so the cluster, the size and
/// the attributes survive, and only the name and its DIR_NTRes flags change.
/// The order is deliberate: committing the new entry BEFORE erasing the old
/// one means a failure between them leaves the file reachable under both
/// names -- untidy, but nothing is lost. The reverse order would put a
/// window in the middle of the operation where the file has no name at all.
fn fat_rename(handle: *const Mount, old_path: [*:0]const u8, new_path: [*:0]const u8) u16 {
    var t: c.DirTarget = .{};
    var ol: [*:0]const u8 = undefined;
    var nl: [*:0]const u8 = undefined;
    const perr = rename_prepare(handle, old_path, new_path, &t.parent, &ol, &nl);
    if (perr != ok) {
        return perr;
    }
    var dup_lba: u64 = 0;
    var dup_off: u32 = 0;
    var dup: [entry_off]u8 = @splat(0);
    if (fs_lfn_find.dir_lookup_any(handle, &t.parent, nl, &dup_lba, &dup_off, &dup) == ok) {
        return err_exists;
    }
    var err = fs_lfn_find.dir_lookup_any(handle, &t.parent, ol, &t.lba, &t.off, &t.entry);
    if (err != ok) {
        return err;
    }
    // Honor the read-only attribute: a read-only file is refused before any
    // new entry is filed or the old chain is erased, so the directory is
    // untouched.
    if ((t.entry[off_attr] & attr_read_only) != 0) {
        return err_access_denied;
    }
    var plan: c.DirInsert = .{};
    err = fs_dir_write.dir_reserve(handle, &t.parent, nl, &plan);
    if (err != ok) {
        return err;
    }
    // Access date only, deliberately. A rename changes the name, not the
    // bytes, so advancing DIR_WrtDate would tell every rsync, backup and
    // "newest image" OTA heuristic that the contents changed -- the same
    // class of false signal the timestamp fix exists to remove, only
    // inverted. FAT has no metadata-change field, so the access date is the
    // honest record that the entry was touched. It goes on the template
    // BEFORE the commit, because since long-name write a rename writes a new
    // entry rather than editing the old one in place.
    fs_time.fat_entry_stamp_access(&t.entry);
    var new_lba: u64 = 0;
    var new_off: u32 = 0;
    err = fs_dir_write.dir_commit(handle, &plan, &t.entry, &new_lba, &new_off);
    if (err != ok) {
        return err;
    }
    return fs_dir_erase.dir_erase_chain(handle, &t.parent, t.lba, t.off, t.entry[off_name..].ptr);
}

/// Rename: dispatch to the FAT re-filing path or the exFAT entry-set
/// rewrite. On success the new name resolves to the same data; on failure
/// the directory is unchanged.
pub fn rename_locked(handle_opt: ?*const Mount, old_path_opt: ?[*:0]const u8, new_path_opt: ?[*:0]const u8) u16 {
    const handle = handle_opt orelse return err_null_ptr;
    const old_path = old_path_opt orelse return err_null_ptr;
    const new_path = new_path_opt orelse return err_null_ptr;
    if (handle.*.in_use == 0) {
        return err_invalid_state;
    }
    if (handle.*.type == fs_type_exfat) {
        return fs_exfat_mutate.exfat_rename(handle, old_path, new_path);
    }
    return fat_rename(handle, old_path, new_path);
}

// Public entry points -- the lock brackets

pub fn ra8_fs_listdir(handle: ?*const Mount, path: ?[*:0]const u8, cb: c.FsListDirCb, ctx: ?*anyopaque) u16 {
    fs_lock.lock_acquire();
    defer fs_lock.lock_release();
    return listdir_locked(handle, path, cb, ctx);
}

pub fn ra8_fs_dir_open(handle: ?*Mount, path: ?[*:0]const u8, directory_opt: ?*align(1) c.FsDir) u16 {
    if (handle == null or path == null) return err_null_ptr;
    const directory = directory_opt orelse return err_null_ptr;
    const state = state_of(directory) orelse return err_invalid_arg;
    if (directory.*.is_open) {
        return err_busy;
    }
    fs_lock.lock_acquire();
    const err = dir_open_locked(handle, path, state);
    fs_lock.lock_release();
    if (err == ok) {
        directory.*.is_open = true;
    } else {
        @memset(&directory.*.state, 0);
    }
    return err;
}

pub fn ra8_fs_dir_next(directory_opt: ?*align(1) c.FsDir, out_opt: ?*c.FsDirent, out_entry_opt: ?*bool) u16 {
    const directory = directory_opt orelse return err_null_ptr;
    const out = out_opt orelse return err_null_ptr;
    const out_entry = out_entry_opt orelse return err_null_ptr;
    const state = state_of(directory) orelse return err_invalid_arg;
    if (!directory.*.is_open) {
        return err_invalid_state;
    }
    out.* = .{};
    out_entry.* = false;
    fs_lock.lock_acquire();
    var err: u16 = err_invalid_state;
    if (state.mount) |m| {
        if (m.in_use != 0) {
            err = ok;
            if (!state.finished) {
                if (m.type == fs_type_exfat) {
                    err = fs_exfat_mutate.exfat_dir_next(m, &state.exfat_cursor, out, out_entry);
                } else {
                    err = fat_dir_next(state, m, out, out_entry);
                }
            }
        }
    }
    if (err == ok and !out_entry.*) {
        state.finished = true;
    }
    fs_lock.lock_release();
    return err;
}

pub fn ra8_fs_dir_close(directory_opt: ?*align(1) c.FsDir) u16 {
    const directory = directory_opt orelse return err_null_ptr;
    if (state_of(directory) == null) return err_invalid_arg;
    if (!directory.*.is_open) {
        return err_invalid_state;
    }
    directory.* = .{};
    return ok;
}

pub fn ra8_fs_unlink(handle: ?*const Mount, path: ?[*:0]const u8) u16 {
    fs_lock.lock_acquire();
    defer fs_lock.lock_release();
    return unlink_locked(handle, path);
}

pub fn ra8_fs_rename(handle: ?*const Mount, old_path: ?[*:0]const u8, new_path: ?[*:0]const u8) u16 {
    fs_lock.lock_acquire();
    defer fs_lock.lock_release();
    return rename_locked(handle, old_path, new_path);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Contract tests for the FAT directory verbs (`ra8_fs_fat_dir.zig`):
    // listdir reports each visible entry once in order, skips deleted slots and
    // the dot entries, and falls back to the 8.3 alias when an LFN chain does
    // not convert; the independent dir cursor iterates the same sequence and
    // closes cleanly; unlink frees the chain then erases the whole entry while
    // refusing directories and read-only files before touching anything; and
    // rename re-files the entry under the new name before erasing the old,
    // refusing existing targets and cross-directory moves.

    const fs = @import("root.zig");
    const fake = @import("fs_walker_fake.zig");
    const dir_ops = fs.fat_dir;

    const fat16: c.FsType = c.ra8_fs_type_fat16;
    const exfat: c.FsType = c.ra8_fs_type_exfat;

    const ut_ok: u16 = c.ra8_ok;
    const ut_err_not_found: u16 = c.ra8_err_not_found;
    const ut_err_invalid_state: u16 = c.ra8_err_invalid_state;
    const ut_err_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const ut_err_access_denied: u16 = c.ra8_err_access_denied;
    const ut_err_exists: u16 = c.ra8_err_exists;
    const ut_err_not_supported: u16 = c.ra8_err_not_supported;
    const ut_err_busy: u16 = c.ra8_err_busy;

    const ut_attr_read_only: u8 = 0x01;
    const ut_attr_directory: u8 = 0x10;
    const attr_archive: u8 = 0x20;

    const Collector = struct {
        names: [4][64]u8 = @splat(@splat(0)),
        attrs: [4]u8 = @splat(0),
        sizes: [4]u64 = @splat(0),
        n: usize = 0,
    };

    fn collect_cb(name: [*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
        const col: *Collector = @ptrCast(@alignCast(ctx.?));
        if (col.n >= col.names.len) return;
        var len: usize = 0;
        while (name[len] != 0) : (len += 1) {}
        @memcpy(col.names[col.n][0..len], name[0..len]);
        col.attrs[col.n] = attr;
        col.sizes[col.n] = size;
        col.n += 1;
    }

    fn expectName(col: *const Collector, i: usize, want: []const u8) !void {
        try std.testing.expectEqualStrings(want, std.mem.sliceTo(&col.names[i], 0));
    }

    /// Root image: "long name.txt" as one LFN chain + short alias at slot 1,
    /// then "ONE.TXT" at slot 2, a deleted slot at 3, end-of-directory at 4.
    fn layRoot() void {
        fake.layLongName("long name.txt", "LONGNA~1TXT", 0);
        fake.sector[32 + 28] = 0x00;
        fake.sector[32 + 29] = 0x00;
        fake.sector[32 + 30] = 0x01;
        fake.sector[32 + 31] = 0x00; // 65536 bytes
        fake.lay83(2, "ONE     TXT", attr_archive, 7);
        fake.sector[64 + 28] = 0xD2;
        fake.sector[64 + 29] = 0x04; // 1234 bytes
        fake.sector[3 * 32] = 0xE5;
    }

    test "listdir reports each visible entry once, long name first" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        layRoot();
        var col: Collector = .{};
        const err = dir_ops.ra8_fs_listdir(fake.mount(), "/", collect_cb, &col);
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqual(@as(usize, 2), col.n);
        try expectName(&col, 0, "long name.txt");
        try std.testing.expectEqual(attr_archive, col.attrs[0]);
        try std.testing.expectEqual(@as(u64, 65536), col.sizes[0]);
        try expectName(&col, 1, "ONE.TXT");
        try std.testing.expectEqual(@as(u64, 1234), col.sizes[1]);
    }

    test "listdir skips the dot entries inside a subdirectory" {
        fake.reset(fat16);
        fake.lay83(0, "A          ", ut_attr_directory, 4);
        fake.dir_lba = 1 + (4 - 2); // cluster 4 lands here under the fake's mapping
        // The subdir lives in the dir[] slots this serving model serves.
        @memcpy(fake.dir[0][0..11], ".          ");
        @memcpy(fake.dir[1][0..11], "..         ");
        fake.dir[2][0] = 'B'; // 8.3 padded name, the rest zeroed by reset
        fake.dir[2][11] = attr_archive;
        var col: Collector = .{};
        const err = dir_ops.ra8_fs_listdir(fake.mount(), "/a", collect_cb, &col);
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqual(@as(usize, 1), col.n);
        try expectName(&col, 0, "B");
    }

    test "listdir propagates a read error" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        fake.sector_read_err = 0x202;
        var col: Collector = .{};
        const err = dir_ops.ra8_fs_listdir(fake.mount(), "/", collect_cb, &col);
        try std.testing.expectEqual(@as(u16, 0x202), err);
    }

    test "listdir refuses an unmounted handle" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.mount_store.in_use = 0;
        var col: Collector = .{};
        const err = dir_ops.ra8_fs_listdir(fake.mount(), "/", collect_cb, &col);
        try std.testing.expectEqual(ut_err_invalid_state, err);
    }

    test "listdir on exFAT dispatches to the exFAT resolver" {
        fake.reset(exfat);
        var col: Collector = .{};
        const err = dir_ops.ra8_fs_listdir(fake.mount(), "/nope", collect_cb, &col);
        try std.testing.expectEqual(ut_err_not_found, err);
    }

    test "the dir cursor walks the same sequence and closes" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        layRoot();
        var directory: c.FsDir = .{};
        try std.testing.expectEqual(ut_ok, dir_ops.ra8_fs_dir_open(@constCast(fake.mount()), "/", &directory));
        var out: c.FsDirent = .{};
        var got: bool = false;
        try std.testing.expectEqual(ut_ok, dir_ops.ra8_fs_dir_next(&directory, &out, &got));
        try std.testing.expect(got);
        try std.testing.expectEqualStrings("long name.txt", std.mem.sliceTo(&out.name, 0));
        try std.testing.expectEqual(ut_ok, dir_ops.ra8_fs_dir_next(&directory, &out, &got));
        try std.testing.expect(got);
        try std.testing.expectEqualStrings("ONE.TXT", std.mem.sliceTo(&out.name, 0));
        try std.testing.expectEqual(ut_ok, dir_ops.ra8_fs_dir_next(&directory, &out, &got));
        try std.testing.expect(!got);
        // A cursor at clean end keeps answering end, not an error.
        try std.testing.expectEqual(ut_ok, dir_ops.ra8_fs_dir_next(&directory, &out, &got));
        try std.testing.expect(!got);
        try std.testing.expectEqual(ut_ok, dir_ops.ra8_fs_dir_close(&directory));
        try std.testing.expectEqual(ut_err_invalid_state, dir_ops.ra8_fs_dir_next(&directory, &out, &got));
    }

    test "dir_open refuses a handle that is already open and clears state on failure" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        var directory: c.FsDir = .{};
        try std.testing.expectEqual(ut_ok, dir_ops.ra8_fs_dir_open(@constCast(fake.mount()), "/", &directory));
        try std.testing.expectEqual(ut_err_busy, dir_ops.ra8_fs_dir_open(@constCast(fake.mount()), "/", &directory));
        fake.mount_store.in_use = 0;
        var other: c.FsDir = .{};
        try std.testing.expectEqual(ut_err_invalid_state, dir_ops.ra8_fs_dir_open(@constCast(fake.mount()), "/", &other));
        var bytes: [c.ra8_fs_dir_state_bytes]u8 = @splat(0);
        @memcpy(&bytes, other.state[0..]);
        for (bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    test "unlink frees the chain and erases the whole entry" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        fake.lay83(0, "ONE     TXT", attr_archive, 7);
        fake.fat[7] = 0xFFFF; // FAT16 end-of-chain
        const err = dir_ops.ra8_fs_unlink(fake.mount(), "/ONE.TXT");
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqual(@as(u32, 0), fake.fat[7]); // the chain is free
        try std.testing.expectEqual(fake.walk_lba, fake.sector_written.?);
        try std.testing.expectEqual(@as(u8, 0xE5), fake.sector[0]); // entry erased
    }

    test "unlink refuses a directory before touching anything" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        fake.lay83(0, "SUBDIR     ", ut_attr_directory, 7);
        const err = dir_ops.ra8_fs_unlink(fake.mount(), "/SUBDIR");
        try std.testing.expectEqual(ut_err_invalid_arg, err);
        try std.testing.expect(fake.sector_written == null);
    }

    test "unlink refuses a read-only file before touching anything" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        fake.lay83(0, "ONE     TXT", ut_attr_read_only | attr_archive, 7);
        const err = dir_ops.ra8_fs_unlink(fake.mount(), "/ONE.TXT");
        try std.testing.expectEqual(ut_err_access_denied, err);
        try std.testing.expect(fake.sector_written == null);
        try std.testing.expectEqual(@as(u32, 0), fake.fat[7]);
    }

    test "unlink reports a missing file" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        const err = dir_ops.ra8_fs_unlink(fake.mount(), "/GONE.TXT");
        try std.testing.expectEqual(ut_err_not_found, err);
    }

    test "unlink on exFAT dispatches to the exFAT resolver" {
        fake.reset(exfat);
        const err = dir_ops.ra8_fs_unlink(fake.mount(), "/nope");
        try std.testing.expectEqual(ut_err_not_found, err);
    }

    test "rename re-files the entry under the new name, then erases the old" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        fake.sector[0] = 0xE5; // slot 0 deleted: room for the new entry
        fake.lay83(1, "ONE     TXT", attr_archive, 7);
        fake.fat[7] = 0xFFFF;
        const err = dir_ops.ra8_fs_rename(fake.mount(), "/ONE.TXT", "/TWO.TXT");
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqualStrings("TWO", std.mem.sliceTo(fake.sector[0..8], 0)[0..3]);
        try std.testing.expectEqual(@as(u8, 'T'), fake.sector[8]);
        try std.testing.expectEqual(@as(u8, 'X'), fake.sector[9]);
        try std.testing.expectEqual(@as(u8, 'T'), fake.sector[10]);
        try std.testing.expectEqual(@as(u8, 0xE5), fake.sector[32]); // the old slot is gone
        try std.testing.expectEqual(@as(u32, 0xFFFF), fake.fat[7]); // the chain stays
    }

    test "rename refuses a target that already exists" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        fake.lay83(0, "ONE     TXT", attr_archive, 7);
        fake.lay83(1, "TWO     TXT", attr_archive, 8);
        const err = dir_ops.ra8_fs_rename(fake.mount(), "/ONE.TXT", "/TWO.TXT");
        try std.testing.expectEqual(ut_err_exists, err);
        try std.testing.expect(fake.sector_written == null);
    }

    test "rename refuses a move across directories" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        fake.lay83(0, "A          ", ut_attr_directory, 4);
        fake.lay83(1, "ONE     TXT", attr_archive, 7);
        const err = dir_ops.ra8_fs_rename(fake.mount(), "/ONE.TXT", "/A/TWO.TXT");
        try std.testing.expectEqual(ut_err_not_supported, err);
        try std.testing.expect(fake.sector_written == null);
    }

    test "rename refuses a read-only file before filing anything" {
        fake.reset(fat16);
        fake.dir_lba_serves_sector = true;
        fake.dir_lba = fake.walk_lba;
        fake.lay83(0, "ONE     TXT", ut_attr_read_only | attr_archive, 7);
        const err = dir_ops.ra8_fs_rename(fake.mount(), "/ONE.TXT", "/TWO.TXT");
        try std.testing.expectEqual(ut_err_access_denied, err);
        try std.testing.expect(fake.sector_written == null);
    }

    test "rename on exFAT dispatches to the exFAT path" {
        fake.reset(exfat);
        const err = dir_ops.ra8_fs_rename(fake.mount(), "/nope", "/alsonope");
        try std.testing.expectEqual(ut_err_not_found, err);
    }

    test "directory cursor entrypoints reject misaligned FsDir storage" {
        fake.reset(fat16);
        var raw: [@sizeOf(c.FsDir) + 16]u8 align(16) = @splat(0);
        const bad_dir: *align(1) c.FsDir = @ptrCast(&raw[1]);
        var out: c.FsDirent = .{};
        var got: bool = false;

        try std.testing.expectEqual(ut_err_invalid_arg, dir_ops.ra8_fs_dir_open(@constCast(fake.mount()), "/", bad_dir));
        try std.testing.expectEqual(ut_err_invalid_arg, dir_ops.ra8_fs_dir_next(bad_dir, &out, &got));
        try std.testing.expectEqual(ut_err_invalid_arg, dir_ops.ra8_fs_dir_close(bad_dir));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};

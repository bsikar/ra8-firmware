//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT open / close path.
//!
//! This is the unit callers reach first: `open`
//! resolves the path to a parent directory and a leaf, then either populates a
//! fresh handle from an on-disk entry or carves a new one, and `close` stamps
//! the final write time and flushes the FSInfo free count. The entry helpers
//! other ports lean on live here too: the first-cluster reader, the
//! cluster/size writer, and the attribute-bit setter.
//!
//! Path resolution stays in C (sibling modules) for now; the directory
//! finders, the insert planner, the stamp helpers and the exFAT open/flush
//! paths stay in C or in their own ports, called via direct Zig module imports. This
//! unit owns the handle lifecycle and the lock brackets.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_alloc = @import("ra8_fs_alloc.zig");
const fs_dir_write = @import("ra8_fs_dir_write.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_stream = @import("ra8_fs_exfat_stream.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_state = @import("ra8_fs_fat_state.zig");
const fs_free_chain = @import("ra8_fs_free_chain.zig");
const fs_lfn_find = @import("ra8_fs_lfn_find.zig");
const fs_lock = @import("ra8_fs_lock.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_resolve = @import("ra8_fs_resolve.zig");
const fs_time = @import("ra8_fs_time.zig");

const Mount = c.FsMount;
pub const File = c.FsFile;
const DirLoc = c.DirLoc;
const DirInsert = c.DirInsert;
const Mode = c.FsMode;
const ok: u16 = c.ra8_ok;
const err_null_ptr: u16 = c.ra8_err_null_ptr;
const err_invalid_state: u16 = c.ra8_err_invalid_state;
const err_not_found: u16 = c.ra8_err_not_found;
const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
const err_no_mem: u16 = c.ra8_err_no_mem;
const err_access_denied: u16 = c.ra8_err_access_denied;

const entry_bytes: usize = @intCast(c.ra8_fs_dir_entry_bytes);
const off_attr: usize = @intCast(c.dir_off_attr);
const off_fst_clus_hi: usize = @intCast(c.dir_off_fst_clus_hi);
const off_fst_clus_lo: usize = @intCast(c.dir_off_fst_clus_lo);
const off_file_size: usize = @intCast(c.dir_off_file_size);
const first_data: u32 = @intCast(c.cluster_first_data);
const attr_directory: u8 = @intCast(c.ra8_fs_attr_directory);
const attr_read_only: u8 = @intCast(c.ra8_fs_attr_read_only);
const attr_archive: u8 = @intCast(c.ra8_fs_attr_archive);
const mode_read = c.ra8_fs_mode_read;
const mode_write = c.ra8_fs_mode_write;
const mode_append = c.ra8_fs_mode_append;

/// First data cluster of the entry: `DIR_FstClusHI:DIR_FstClusLO`, little
/// endian each half, high half shifted over the low.
pub fn entry_first_cluster(entry: [*]const u8) u32 {
    const hi: u32 = std.mem.readInt(u16, entry[off_fst_clus_hi..][0..2], .little);
    const lo: u32 = std.mem.readInt(u16, entry[off_fst_clus_lo..][0..2], .little);
    return (hi << 16) | lo;
}

/// Point the entry at `cluster` and give it `size` bytes, in one write.
pub fn entry_set_cluster_size(entry: [*]u8, cluster: u32, size: u32) void {
    std.mem.writeInt(u16, entry[off_fst_clus_hi..][0..2], @intCast(cluster >> 16), .little);
    std.mem.writeInt(u16, entry[off_fst_clus_lo..][0..2], @intCast(cluster & 0xFFFF), .little);
    std.mem.writeInt(u32, entry[off_file_size..][0..4], size, .little);
}

/// Apply an attribute-bit mask to the entry: set what `set_mask` names, clear
/// what `clear_mask` names, leave the rest alone.
pub fn fat_entry_apply_attr(entry: [*]u8, set_mask: u8, clear_mask: u8) void {
    entry[off_attr] = (entry[off_attr] & ~clear_mask) | set_mask;
}

/// Truncate an existing file's chain and zero its dir-entry size: frees the
/// cluster chain, resets the in-memory file state, then writes a fresh dir
/// entry with cluster=0 and size=0.
fn truncate_existing(handle: *const Mount, f: *File, lba: u64, off: u32) u16 {
    if (f.first_cluster >= first_data) {
        const ferr = fs_free_chain.free_chain(handle, f.first_cluster);
        if (ferr != ok) {
            return ferr;
        }
    }
    f.first_cluster = 0;
    f.cur_cluster = 0;
    f.walk_cache_idx = 0;
    f.walk_cache_cluster = 0; // < 2: no read cache for a fresh file
    f.size_bytes = 0;
    f.offset = 0;
    const buf = fs_fat_bytes.sec_walk();
    const err = fs_prim.read_sector(handle, lba, buf);
    if (err != ok) {
        return err;
    }
    entry_set_cluster_size(buf + off, 0, 0);
    // Truncation IS a content change -- the file went from N bytes to zero -- so
    // the modification time has to move even if the caller never writes a byte
    // afterwards. Without this, `open(write)` + `close()` left a PC-authored
    // mtime describing contents that no longer exist.
    fs_time.fat_entry_stamp_write(buf + off);
    // A content change also sets the archive attribute, the FAT/exFAT
    // convention a backup tool clears and the OS re-sets on every modification.
    fat_entry_apply_attr(buf + off, attr_archive, 0);
    return fs_prim.write_sector(handle, lba, buf);
}

/// Populate a fresh file handle from an existing on-disk dir entry: allocates
/// a file slot, copies the entry's first cluster / size into it, sets the
/// requested mode, and applies truncate/append behaviour for write/append
/// modes.
fn open_existing(handle: *Mount, entry: [*]const u8, lba: u64, off: u32, mode: Mode, out_file: *?*File) u16 {
    // A directory is not a file. Without this the write path ran
    // truncate_existing() on it -- freeing the chain that held every child and
    // stamping cluster 0 / size 0 into an entry still flagged ATTR_DIRECTORY --
    // and the read path handed back a zero-byte handle, because a directory's
    // DIR_FileSize is 0 by specification. Rejected for every mode, before the
    // file slot is allocated, so a refused open consumes nothing.
    if ((entry[off_attr] & attr_directory) != 0) {
        return err_invalid_arg;
    }
    // Honor the read-only attribute. A writing open truncates or appends, so a
    // file a host marked read-only must be refused BEFORE the slot is taken
    // and BEFORE truncate_existing() frees its chain -- the DOS/Windows
    // semantics say `open(read-only, write)` is denied, not silently obeyed. A
    // read open is untouched: reading a read-only file is exactly what the bit
    // permits.
    if (mode != mode_read and (entry[off_attr] & attr_read_only) != 0) {
        return err_access_denied;
    }
    const f = fs_fat_state.alloc_file_slot() orelse return err_no_mem;
    f.mount = handle;
    f.first_cluster = entry_first_cluster(entry);
    f.cur_cluster = f.first_cluster;
    f.walk_cache_idx = 0; // read accelerator seeded at the chain head
    f.walk_cache_cluster = f.first_cluster;
    f.size_bytes = std.mem.readInt(u32, entry[off_file_size..][0..4], .little);
    f.dir_entry_lba = lba;
    f.dir_entry_idx = off;
    f.mode = mode;
    f.no_fat_chain = 0;
    f.dirty = false;
    f.in_use = 1;
    if (mode == mode_write) {
        const err = truncate_existing(handle, f, lba, off);
        if (err != ok) {
            f.dirty = false;
            f.in_use = 0;
            f.mount = null;
            return err;
        }
    } else if (mode == mode_append) {
        f.offset = f.size_bytes;
    } else {
        f.offset = 0;
    }
    out_file.* = f;
    return ok;
}

/// Populate a freshly allocated file slot for an empty new file: every field
/// of `f` at the empty-file initial state -- no clusters, zero size/offset,
/// the dir-entry location, the open mode, and the in-use flag.
fn init_new_file(f: *File, handle: *Mount, mode: Mode, free_lba: u64, free_off: u32) void {
    f.mount = handle;
    f.first_cluster = 0;
    f.cur_cluster = 0;
    f.walk_cache_idx = 0;
    f.walk_cache_cluster = 0; // < 2: no read cache for a fresh file
    f.size_bytes = 0;
    f.offset = 0;
    f.dir_entry_lba = free_lba;
    f.dir_entry_idx = free_off;
    f.mode = mode;
    f.no_fat_chain = 0;
    f.dirty = false;
    f.in_use = 1;
}

/// Carve a fresh directory entry for `leaf` and populate a file handle:
/// reserves the directory slots the name needs, takes a file slot from the
/// static pool, commits an empty archive entry, and initialises the handle to
/// the empty-file state. The reservation runs before anything is written, so
/// a directory with no room leaves the volume untouched.
fn create_new(handle: *const Mount, parent: *const DirLoc, leaf: [*:0]const u8, mode: Mode, out_file: *?*File) u16 {
    var plan: DirInsert = .{};
    var err = fs_dir_write.dir_reserve(handle, parent, leaf, &plan);
    if (err != ok) {
        return err;
    }
    const f = fs_fat_state.alloc_file_slot() orelse return err_no_mem;
    var tmpl: [entry_bytes]u8 = @splat(0);
    tmpl[off_attr] = attr_archive;
    entry_set_cluster_size(&tmpl, 0, 0);
    // The template is zero-filled above, and a zero FAT date is not a date:
    // month and day are both 1-based, so 0x0000 claims month 0 of day 0 and
    // every host decodes it differently. Stamped here rather than inside
    // `dir_commit()` because that same commit re-files an EXISTING entry
    // for `rename`, which must keep the creation date it already has.
    fs_time.fat_entry_stamp_create(&tmpl);
    var lba: u64 = 0;
    var off: u32 = 0;
    err = fs_dir_write.dir_commit(handle, &plan, &tmpl, &lba, &off);
    if (err != ok) {
        return err;
    }
    init_new_file(f, @constCast(handle), mode, lba, off);
    out_file.* = f;
    return ok;
}

/// Open path, under the caller's lock: dispatch to exFAT when the volume is
/// one, otherwise resolve the parent and either open the existing entry or
/// create a new file (write/append modes only).
pub fn open_locked(handle: ?*Mount, path: ?[*:0]const u8, mode: Mode, out_file: ?*?*File) u16 {
    const m = handle orelse return err_null_ptr;
    const p = path orelse return err_null_ptr;
    const out = out_file orelse return err_null_ptr;
    if (m.in_use == 0) {
        return err_invalid_state;
    }
    if (m.type == c.ra8_fs_type_exfat) {
        return fs_exfat_read.exfat_open(m, p, mode, out);
    }
    var parent: DirLoc = .{};
    var leaf: [*:0]const u8 = undefined;
    const rerr = fs_resolve.resolve_parent(m, p, &parent, &leaf);
    if (rerr != ok) {
        return rerr;
    }
    var lba: u64 = 0;
    var off: u32 = 0;
    var entry: [entry_bytes]u8 = @splat(0);
    const err = fs_lfn_find.dir_lookup_any(m, &parent, leaf, &lba, &off, &entry);
    if (err == ok) {
        return open_existing(m, &entry, lba, off, mode, out);
    }
    if (err != err_not_found) {
        return err;
    }
    if (mode == mode_read) {
        return err_not_found;
    }
    // Creation no longer needs an 8.3-representable name: `dir_reserve()`
    // generates the alias and reserves the chain's slots.
    return create_new(m, &parent, leaf, mode, out);
}

/// Stamp the final modification time of a file that was written. `ra8_fs_write`
/// already advances the modification time on every call, which is what
/// protects a file whose writer never gets to close it; this is the stamp
/// that says when the file was FINISHED, which is the one a host displays and
/// a sync tool compares. Also flushes the volume's FSInfo free count, because
/// a file that has just stopped growing is exactly when the count is worth
/// committing.
fn close_stamp(file: *File) u16 {
    const m: *const Mount = file.mount orelse return err_invalid_state;
    // exFAT keeps its metadata in a checksummed entry set, not one 32-byte
    // directory entry, so the close flush is the same commit every write
    // already performs -- stamp, patch, checksum, write.
    if (m.type == c.ra8_fs_type_exfat) {
        return fs_exfat_stream.exfat_flush_set(file);
    }
    const sec = fs_fat_bytes.sec_walk();
    var err = fs_prim.read_sector(m, file.dir_entry_lba, sec);
    if (err != ok) {
        return err;
    }
    fs_time.fat_entry_stamp_write(sec + file.dir_entry_idx);
    err = fs_prim.write_sector(m, file.dir_entry_lba, sec);
    if (err != ok) {
        return err;
    }
    return fs_alloc.fsinfo_flush(m);
}

/// Close path, under the caller's lock: stamps and flushes a dirty handle,
/// then frees the slot. Never touches the volume through a handle that is
/// already closed or whose mount has gone: the dir-entry LBA would be read
/// against a mount slot that now describes some other card.
pub fn close_locked(file: ?*File) u16 {
    const f = file orelse return err_null_ptr;
    var err = ok;
    if (f.dirty and f.in_use != 0) {
        if (f.mount) |m| {
            if (m.in_use != 0) {
                err = close_stamp(f);
            }
        }
    }
    f.dirty = false;
    f.in_use = 0;
    f.mount = null;
    return err;
}

/// Public entry point: open with the lock brackets.
pub fn ra8_fs_open(handle: ?*Mount, path: ?[*:0]const u8, mode: Mode, out_file: ?*?*File) u16 {
    fs_lock.lock_acquire();
    const err = open_locked(handle, path, mode, out_file);
    fs_lock.lock_release();
    return err;
}

/// Public entry point: close with the lock brackets.
pub fn ra8_fs_close(file: ?*File) u16 {
    fs_lock.lock_acquire();
    const err = close_locked(file);
    fs_lock.lock_release();
    return err;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    // Tests for the FAT open/close path (`src/ra8_fs_file.zig`), the port of
    // the former sibling modules. The shared walker fakes stand in for the
    // backend (`sec_walk`, sector IO, the file-slot pool); this file adds
    // stand-ins for the resolver's directory finders, the insert planner, and the
    // stamp helpers, which stay C until their own slices.

    const st = @import("root.zig").fat_state;
    const fake = @import("fs_walker_fake.zig");
    const fw_fs = @import("root.zig");

    const ut_entry_bytes: usize = @intCast(c.ra8_fs_dir_entry_bytes);
    const ut_off_attr: usize = @intCast(c.dir_off_attr);
    const ut_off_fst_clus_hi: usize = @intCast(c.dir_off_fst_clus_hi);
    const ut_off_fst_clus_lo: usize = @intCast(c.dir_off_fst_clus_lo);
    const ut_off_file_size: usize = @intCast(c.dir_off_file_size);
    const ut_attr_read_only: u8 = @intCast(c.ra8_fs_attr_read_only);
    const attr_hidden: u8 = @intCast(c.ra8_fs_attr_hidden);
    const attr_system: u8 = @intCast(c.ra8_fs_attr_system);
    const ut_attr_directory: u8 = @intCast(c.ra8_fs_attr_directory);
    const ut_attr_archive: u8 = @intCast(c.ra8_fs_attr_archive);
    const ut_mode_read = c.ra8_fs_mode_read;
    const ut_mode_write = c.ra8_fs_mode_write;
    const ut_mode_append = c.ra8_fs_mode_append;

    const ut_ok: u16 = c.ra8_ok;
    const ut_err_null_ptr: u16 = c.ra8_err_null_ptr;
    const ut_err_invalid_state: u16 = c.ra8_err_invalid_state;
    const ut_err_not_found: u16 = c.ra8_err_not_found;
    const ut_err_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const ut_err_no_mem: u16 = c.ra8_err_no_mem;
    const ut_err_access_denied: u16 = c.ra8_err_access_denied;

    // ---- helpers ----

    /// Lay an entry image into a plain buffer (no name needed: decode tests).
    fn layBuf(out: *[ut_entry_bytes]u8, attr: u8, cluster: u32, size: u32) void {
        out.* = @splat(0);
        out[ut_off_attr] = attr;
        out[ut_off_fst_clus_hi] = @intCast((cluster >> 16) & 0xFF);
        out[ut_off_fst_clus_hi + 1] = @intCast((cluster >> 24) & 0xFF);
        out[ut_off_fst_clus_lo] = @intCast(cluster & 0xFF);
        out[ut_off_fst_clus_lo + 1] = @intCast((cluster >> 8) & 0xFF);
        std.mem.writeInt(u32, out[ut_off_file_size..][0..4], size, .little);
    }

    /// The 11-byte name field the 8.3 find matches for "a.txt".
    const a_txt = "A\x20\x20\x20\x20\x20\x20\x20TXT".*;
    /// The 11-byte name field for "notes" (a directory component).
    const notes = "NOTES\x20\x20\x20\x20\x20\x20".*;

    /// Lay a FAT dir entry with the given attribute, first cluster and size into
    /// the walk buffer at slot `at`, so the real 8.3 find matches it by name.
    fn layEntry(at: usize, sfn11: *const [11]u8, attr: u8, cluster: u32, size: u32) void {
        fake.lay83(at, sfn11, attr, cluster);
        fake.sector[at * ut_entry_bytes + ut_off_fst_clus_hi] = @intCast((cluster >> 16) & 0xFF);
        fake.sector[at * ut_entry_bytes + ut_off_fst_clus_hi + 1] = @intCast((cluster >> 24) & 0xFF);
        std.mem.writeInt(u32, fake.sector[at * ut_entry_bytes + ut_off_file_size ..][0..4], size, .little);
    }

    fn setupFat() void {
        fake.reset(@fromBackingInt(@intCast(0))); // FAT volume
    }

    test "entry_first_cluster decodes the hi:lo halves" {
        var e: [ut_entry_bytes]u8 = @splat(0);
        layBuf(&e, ut_attr_archive, 0x00012345, 0);
        try std.testing.expectEqual(@as(u32, 0x00012345), fw_fs.file.entry_first_cluster(&e));
        layBuf(&e, ut_attr_archive, 0x00001234, 0);
        try std.testing.expectEqual(@as(u32, 0x00001234), fw_fs.file.entry_first_cluster(&e));
    }

    test "entry_set_cluster_size writes cluster and size in one call" {
        var e: [ut_entry_bytes]u8 = @splat(0);
        layBuf(&e, ut_attr_archive, 0x21, 0x999);
        fw_fs.file.entry_set_cluster_size(&e, 0x000ABCDE, 0x7777);
        const hi = std.mem.readInt(u16, e[ut_off_fst_clus_hi..][0..2], .little);
        const lo = std.mem.readInt(u16, e[ut_off_fst_clus_lo..][0..2], .little);
        try std.testing.expectEqual(@as(u32, 0x000ABCDE), (@as(u32, hi) << 16) | lo);
        try std.testing.expectEqual(@as(u32, 0x7777), std.mem.readInt(u32, e[ut_off_file_size..][0..4], .little));
    }

    test "apply_attr sets and clears independent bits" {
        var e: [ut_entry_bytes]u8 = @splat(0);
        e[ut_off_attr] = ut_attr_read_only | ut_attr_archive;
        fw_fs.file.fat_entry_apply_attr(&e, attr_system, ut_attr_read_only);
        try std.testing.expectEqual(attr_system | ut_attr_archive, e[ut_off_attr]);
        fw_fs.file.fat_entry_apply_attr(&e, attr_hidden, 0);
        try std.testing.expectEqual(attr_hidden | attr_system | ut_attr_archive, e[ut_off_attr]);
    }

    test "open existing refuses a directory entry before consuming a slot" {
        setupFat();
        // the walk fake serves one buffer for every component, so both the
        // "notes" parent and the "a.txt" leaf live in it
        layEntry(0, &notes, ut_attr_directory, 0x21, 0);
        layEntry(1, &a_txt, ut_attr_directory, 0x21, 0);
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "notes/a.txt", ut_mode_read, &f);
        try std.testing.expectEqual(ut_err_invalid_arg, err);
        try std.testing.expectEqual(@as(u32, 0), fake.usedFiles());
        try std.testing.expect(f == null);
    }

    test "open existing refuses a write mode on a read-only file" {
        setupFat();
        layEntry(0, &a_txt, ut_attr_read_only | ut_attr_archive, 0x21, 0x1234);
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_write, &f);
        try std.testing.expectEqual(ut_err_access_denied, err);
        try std.testing.expectEqual(@as(u32, 0), fake.usedFiles());
        // a read open is untouched by the bit
        const err2 = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_read, &f);
        try std.testing.expectEqual(ut_ok, err2);
        try std.testing.expect(f != null);
    }

    test "open existing populates the handle from the entry" {
        setupFat();
        layEntry(0, &a_txt, ut_attr_archive, 0x21, 0x1234);
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_read, &f);
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqual(@as(u32, 1), fake.usedFiles());
        const h = f.?;
        try std.testing.expectEqual(@as(u32, 0x21), h.first_cluster);
        try std.testing.expectEqual(@as(u32, 0x1234), h.size_bytes);
        try std.testing.expectEqual(@as(u64, 0), h.offset);
        try std.testing.expectEqual(fake.walk_lba, h.dir_entry_lba);
        try std.testing.expectEqual(@as(u32, 0), h.dir_entry_idx);
        try std.testing.expectEqual(@as(u32, 1), h.in_use);
    }

    test "append mode starts the offset at the file size" {
        setupFat();
        layEntry(0, &a_txt, ut_attr_archive, 0x21, 0x1234);
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_append, &f);
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqual(@as(u64, 0x1234), f.?.offset);
    }

    test "write mode truncates the entry, stamps it, and sets archive" {
        setupFat();
        layEntry(0, &a_txt, ut_attr_archive, 0x21, 0x1234);
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_write, &f);
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqual(@as(u32, 0), f.?.first_cluster);
        try std.testing.expectEqual(@as(u32, 0), f.?.size_bytes);
        try std.testing.expectEqual(@as(u64, 0), f.?.offset);
        // the on-disk entry was rewritten: zero cluster+size, archive set, mtime stamp
        // the real find answers at slot 0: the truncate rewrote THAT entry
        try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, fake.sector[ut_off_file_size..][0..4], .little));
        try std.testing.expectEqual(@as(u16, 0x21), std.mem.readInt(u16, fake.sector[24..26], .little));
        try std.testing.expectEqual(ut_attr_archive, fake.sector[ut_off_attr] & (ut_attr_archive | ut_attr_directory));
        try std.testing.expectEqual(fake.walk_lba, fake.sector_written.?);
    }

    test "truncate failure frees the slot and reports the error" {
        setupFat();
        layEntry(0, &a_txt, ut_attr_archive, 0x21, 0x1234);
        fake.sector_write_err = 0x21;
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_write, &f);
        try std.testing.expectEqual(@as(u16, 0x21), err);
        try std.testing.expect(f == null);
        // every slot the open took was released
        try std.testing.expectEqual(@as(u32, 0), st.file_slots[0].in_use);
        try std.testing.expectEqual(@as(u32, 0), st.file_slots[1].in_use);
        try std.testing.expectEqual(@as(u32, 0), fake.usedFiles());
    }

    test "create_new carves an empty archive entry and stamps its creation" {
        setupFat();
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "new.bin", ut_mode_write, &f);
        try std.testing.expectEqual(ut_ok, err);
        const h = f.?;
        try std.testing.expectEqual(@as(u32, 0), h.first_cluster);
        try std.testing.expectEqual(@as(u32, 0), h.size_bytes);
        try std.testing.expectEqual(@as(u64, 0), h.offset);
        try std.testing.expectEqual(fake.walk_lba, h.dir_entry_lba);
        try std.testing.expectEqual(@as(u32, 0), h.dir_entry_idx);
        try std.testing.expectEqual(@as(u32, 1), h.in_use);
        // the committed template: archive attribute, empty, creation-stamped
        try std.testing.expectEqual(ut_attr_archive, fake.sector[ut_off_attr]);
        try std.testing.expectEqual(@as(u32, 0), std.mem.readInt(u32, fake.sector[ut_off_file_size..][0..4], .little));
        try std.testing.expectEqual(@as(u16, 0x21), std.mem.readInt(u16, fake.sector[16..18], .little));
    }

    test "a read failure leaves the pool untouched" {
        setupFat();
        fake.sector_read_err = ut_err_access_denied;
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "new.bin", ut_mode_write, &f);
        try std.testing.expectEqual(ut_err_access_denied, err);
        try std.testing.expectEqual(@as(u32, 0), fake.usedFiles());
    }

    test "not-found in read mode is not_found, not a create" {
        setupFat();
        var f: ?*c.FsFile = null;
        const err = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_read, &f);
        try std.testing.expectEqual(ut_err_not_found, err);
        try std.testing.expectEqual(@as(u32, 0), fake.usedFiles());
    }

    test "open_locked guards: null handle and unmounted volume" {
        setupFat();
        var f: ?*c.FsFile = null;
        try std.testing.expectEqual(ut_err_null_ptr, fw_fs.file.open_locked(null, "a", ut_mode_read, &f));
        fake.mount_store.in_use = 0;
        try std.testing.expectEqual(ut_err_invalid_state, fw_fs.file.open_locked(@constCast(fake.mount()), "a", ut_mode_read, &f));
    }

    test "pool exhaustion is no_mem" {
        setupFat();
        st.filesFill();
        layEntry(0, &a_txt, ut_attr_archive, 0x21, 0x1234);
        var f: ?*c.FsFile = null;
        try std.testing.expectEqual(ut_err_no_mem, fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_read, &f));
    }

    test "close stamps a dirty handle" {
        setupFat();
        layEntry(0, &a_txt, ut_attr_archive, 0x21, 0x1234);
        var f: ?*c.FsFile = null;
        _ = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_read, &f);
        f.?.dirty = true;
        const err = fw_fs.file.close_locked(f);
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqual(@as(u16, 0x21), std.mem.readInt(u16, fake.sector[24..26], .little));
        try std.testing.expectEqual(fake.walk_lba, fake.sector_written.?);
        try std.testing.expectEqual(@as(u32, 0), f.?.in_use);
        try std.testing.expect(f.?.mount == null);
    }

    test "close on a clean handle writes nothing" {
        setupFat();
        layEntry(0, &a_txt, ut_attr_archive, 0x21, 0x1234);
        var f: ?*c.FsFile = null;
        _ = fw_fs.file.open_locked(@constCast(fake.mount()), "a.txt", ut_mode_read, &f);
        const err = fw_fs.file.close_locked(f);
        try std.testing.expectEqual(ut_ok, err);
        try std.testing.expectEqual(@as(?u64, null), fake.sector_written);
    }

    test "close_locked guards: null and already-closed" {
        try std.testing.expectEqual(ut_err_null_ptr, fw_fs.file.close_locked(null));
        var f: c.FsFile = .{};
        f.in_use = 0;
        try std.testing.expectEqual(ut_ok, fw_fs.file.close_locked(&f));
    }

    test "ra8_fs_open and ra8_fs_close run the lock brackets end to end" {
        setupFat();
        layEntry(0, &a_txt, ut_attr_archive, 0x21, 0x1234);
        var f: ?*c.FsFile = null;
        const oerr = fw_fs.file.ra8_fs_open(@constCast(fake.mount()), "a.txt", ut_mode_read, &f);
        try std.testing.expectEqual(ut_ok, oerr);
        try std.testing.expect(f != null);
        const cerr = fw_fs.file.ra8_fs_close(f);
        try std.testing.expectEqual(ut_ok, cerr);
        try std.testing.expectEqual(@as(u32, 0), f.?.in_use);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};

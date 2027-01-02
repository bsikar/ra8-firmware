//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Path metadata lookup: what is at this path, without opening it (`stat`).
//!
//! `stat` resolves a path exactly as `open` does
//! and then stops at the directory entry, reading the attribute byte, the size
//! and the first cluster straight out of it. Not opening anything is the whole
//! point: a directory opens perfectly well and reports `DIR_FileSize` 0, so an
//! open-based `stat` cannot tell a folder from an empty file, and it spends
//! one of the four file-table slots to fail at it.
//!
//! The path resolution, the 8.3 packer, the two directory finders and the
//! exFAT set finder stay in C or in their own ports (`ra8_fs_lfn_find_abi`),
//! called via direct Zig module imports; this unit owns the entry-to-stat decode and the
//! lock brackets.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_dir = @import("ra8_fs_exfat_dir.zig");
const fs_exfat_mutate = @import("ra8_fs_exfat_mutate.zig");
const fs_file = @import("ra8_fs_file.zig");
const fs_lfn = @import("ra8_fs_lfn.zig");
const fs_lfn_find = @import("ra8_fs_lfn_find.zig");
const fs_lock = @import("ra8_fs_lock.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_resolve = @import("ra8_fs_resolve.zig");

const Mount = c.FsMount;
pub const Stat = c.FsStat;
pub const Timestamp = c.FsTimestamp;
pub const DateTime = c.FsDateTime;

pub const ok: u16 = c.ra8_ok;
pub const err_null_ptr: u16 = c.ra8_err_null_ptr;
pub const err_invalid_state: u16 = c.ra8_err_invalid_state;
pub const err_not_found: u16 = c.ra8_err_not_found;

// FAT/exFAT packed timestamp field geometry and validation bounds. The C enum
// was file-local, so the port re-derives the same spec numbers.
const fat_year_shift: u5 = 9;
const fat_month_shift: u5 = 5;
const fat_month_mask: u16 = 0x0F;
const fat_day_mask: u16 = 0x1F;
const fat_hour_shift: u5 = 11;
const fat_hour_mask: u16 = 0x1F;
const fat_minute_shift: u5 = 5;
const fat_minute_mask: u16 = 0x3F;
const fat_second_mask: u16 = 0x1F;
const tenths_per_second: u8 = 100;
const month_max: u8 = 12;
const hour_max: u8 = 23;
const minute_max: u8 = 59;
const second_max: u8 = 59;
const creation_tenth_max: u8 = 199;
const packed_time_mask: u32 = 0xFFFF;
const utc_sign_bit: i32 = 0x40;
const utc_field_modulus: i32 = 128;

const dirent_len: usize = @intCast(c.ra8_fs_dir_entry_bytes);
const entry_len: usize = @intCast(c.exfat_entry_bytes);
const set_max: usize = @intCast(c.exfat_set_max_entries);
const name83_len: usize = @intCast(c.max_8_3_name);
const off_attr: usize = @intCast(c.dir_off_attr);
const off_file_size: usize = @intCast(c.dir_off_file_size);
const off_crt_date: usize = @intCast(c.dir_off_crt_date);
const off_crt_time: usize = @intCast(c.dir_off_crt_time);
const off_crt_time_tenth: usize = @intCast(c.dir_off_crt_time_tenth);
const off_wrt_date: usize = @intCast(c.dir_off_wrt_date);
const off_wrt_time: usize = @intCast(c.dir_off_wrt_time);
const off_lst_acc_date: usize = @intCast(c.dir_off_lst_acc_date);
const off_file_ctime: usize = @intCast(c.exfat_off_file_ctime);
const off_file_mtime: usize = @intCast(c.exfat_off_file_mtime);
const off_file_atime: usize = @intCast(c.exfat_off_file_atime);
const off_file_c10ms: usize = @intCast(c.exfat_off_file_c10ms);
const off_file_m10ms: usize = @intCast(c.exfat_off_file_m10ms);
const off_file_cutc: usize = @intCast(c.exfat_off_file_cutc);
const off_file_mutc: usize = @intCast(c.exfat_off_file_mutc);
const off_file_autc: usize = @intCast(c.exfat_off_file_autc);
const off_file_attr: usize = @intCast(c.exfat_off_file_attr);
const strm_off_clus: usize = @intCast(c.exfat_strm_off_clus);
const strm_off_dlen: usize = @intCast(c.exfat_strm_off_dlen);

const attr_directory: u8 = @intCast(c.ra8_fs_attr_directory);

/// Does `path` name the volume root rather than an entry inside it? The root
/// has no directory entry of its own, so it cannot be looked up; it is
/// answered from the mount geometry instead. Any run of leading slashes with
/// nothing after it is the root, which covers both "" and "/".
pub fn path_is_root(path: []const u8) bool {
    var i: usize = 0;
    while (i < path.len and path[i] == '/') i += 1;
    return i >= path.len or path[i] == 0;
}

/// Is a decoded FAT civil date/time within every legal calendar bound? There
/// is deliberately no upper-bound check on the day: FAT stores it in five
/// bits, so `date & fat_day_mask` cannot exceed 31, which is already the
/// largest civil day. Only `day == 0` is representable and illegal.
fn stat_fat_time_valid(v: *const DateTime, tenth: u8, have_tenth: bool) bool {
    if (v.month == 0) return false;
    if (v.month > month_max) return false;
    if (v.day == 0) return false;
    if (v.hour > hour_max) return false;
    if (v.minute > minute_max) return false;
    if (v.second > second_max) return false;
    if (have_tenth and tenth > creation_tenth_max) return false;
    return true;
}

/// Decode one FAT-format packed date/time pair into a public timestamp:
/// FAT's even-second field and optional creation centiseconds, then every
/// out-of-range calendar component rejected. FAT carries no zone, so the
/// UTC-offset validity stays false.
pub fn stat_decode_fat(date: u16, time: u16, tenth: u8, have_tenth: bool, out: *Timestamp) void {
    var v: DateTime = .{};
    v.year = @intCast(@as(u32, @intCast(c.fs_time_epoch_year)) + (date >> fat_year_shift));
    v.month = @intCast((date >> fat_month_shift) & fat_month_mask);
    v.day = @intCast(date & fat_day_mask);
    v.hour = @intCast((time >> fat_hour_shift) & fat_hour_mask);
    v.minute = @intCast((time >> fat_minute_shift) & fat_minute_mask);
    v.second = @intCast((time & fat_second_mask) * 2);
    if (have_tenth) {
        v.second += @intFromBool(tenth >= tenths_per_second);
        v.centisecond = tenth % tenths_per_second;
    }
    if (!stat_fat_time_valid(&v, tenth, have_tenth)) {
        out.* = .{};
        return;
    }
    out.value = v;
    out.valid = true;
    out.utc_offset_valid = false;
}

/// Decode one exFAT packed stamp, 10-ms increment, and UTC-offset byte: the
/// FAT-compatible packed civil fields first, then exFAT's signed 15-minute
/// UTC offset only when its validity bit is set. A clear or invalid offset
/// never masquerades as UTC+00:00.
pub fn stat_decode_exfat(packed_stamp: u32, tenth: u8, have_tenth: bool, utc: u8, out: *Timestamp) void {
    const date: u16 = @intCast(packed_stamp >> 16);
    const time: u16 = @intCast(packed_stamp & packed_time_mask);
    stat_decode_fat(date, time, tenth, have_tenth, out);
    if (!out.valid) return;
    if (utc & @as(u8, @intCast(c.fs_utc_valid_bit)) == 0) return;
    var steps: i32 = @intCast(utc & @as(u8, @intCast(c.fs_utc_field_mask)));
    if (steps & utc_sign_bit != 0) {
        steps -= utc_field_modulus;
    }
    const minutes: i32 = steps * @as(i32, @intCast(c.fs_utc_step_min));
    if (minutes < c.fs_utc_span_min) return;
    if (minutes > c.fs_utc_span_max) return;
    out.value.utc_offset_min = @intCast(minutes);
    out.utc_offset_valid = true;
}

/// Decode all three timestamp fields from one FAT directory entry: creation,
/// modification, and the date-only access field.
fn stat_fat_times(entry: [*]const u8, out: *Stat) void {
    stat_decode_fat(
        fs_prim.rd16(entry + off_crt_date),
        fs_prim.rd16(entry + off_crt_time),
        entry[off_crt_time_tenth],
        true,
        &out.created,
    );
    stat_decode_fat(
        fs_prim.rd16(entry + off_wrt_date),
        fs_prim.rd16(entry + off_wrt_time),
        0,
        false,
        &out.modified,
    );
    stat_decode_fat(fs_prim.rd16(entry + off_lst_acc_date), 0, 0, false, &out.accessed);
}

/// Decode all three timestamp fields from one exFAT File entry: creation,
/// modification, and access stamps plus their UTC markers.
fn stat_exfat_times(entry: [*]const u8, out: *Stat) void {
    stat_decode_exfat(
        fs_prim.rd32(entry + off_file_ctime),
        entry[off_file_c10ms],
        true,
        entry[off_file_cutc],
        &out.created,
    );
    stat_decode_exfat(
        fs_prim.rd32(entry + off_file_mtime),
        entry[off_file_m10ms],
        true,
        entry[off_file_mutc],
        &out.modified,
    );
    stat_decode_exfat(fs_prim.rd32(entry + off_file_atime), 0, false, entry[off_file_autc], &out.accessed);
}

/// Fill in `out` for the volume root itself: it always exists and is always a
/// directory. Its `first_cluster` is the FAT32 / exFAT root cluster, and 0 on
/// FAT12/16 where the root is a fixed sector region with no chain.
fn stat_root(m: *const Mount, out: *Stat) void {
    out.size_bytes = 0;
    out.first_cluster = m.root_cluster;
    out.attr = attr_directory;
    out.is_directory = true;
}

/// Translate a 32-byte FAT directory entry into a stat result. The attribute
/// byte is copied through verbatim (read-only, hidden and system survive) and
/// `is_directory` comes from the ATTR_DIRECTORY bit. A directory's
/// `DIR_FileSize` is 0 by specification; it is forced to 0 here anyway so a
/// volume written by some other implementation cannot report a directory with
/// a non-zero length.
pub fn entry_to_stat(entry: [*]const u8, out: *Stat) void {
    const attr: u8 = entry[off_attr];
    out.attr = attr;
    out.is_directory = (attr & attr_directory) != 0;
    out.first_cluster = fs_file.entry_first_cluster(entry);
    out.size_bytes = fs_prim.rd32(entry + off_file_size);
    stat_fat_times(entry, out);
    if (out.is_directory) {
        out.size_bytes = 0;
    }
}

/// `stat` a name on an exFAT volume, at any depth: resolve the parent, then
/// `exfat_find_set` hands back the whole Stream entry plus the File
/// entry's attribute byte, so a directory is told from a file by the bit that
/// says so and the lengths come out of the same 32 bytes.
fn stat_exfat(m: *const Mount, path: []const u8, out: *Stat) u16 {
    var parent: c.ExfatDir = .{};
    var leaf: ?[]const u8 = null;
    const pe = fs_exfat_dir.exfat_resolve_parent(m, path, &parent, &leaf);
    if (pe != ok) return pe;
    const leaf_ptr = leaf orelse return err_not_found;
    var pos: [set_max]c.ExfatSetPos = @splat(c.ExfatSetPos{});
    var count: u32 = 0;
    var file_e: [entry_len]u8 = @splat(0);
    var strm: [entry_len]u8 = @splat(0);
    const err = fs_exfat_mutate.exfat_find_set(
        m,
        &parent,
        leaf_ptr,
        &pos,
        @intCast(set_max),
        &count,
        &file_e,
        &strm,
    );
    if (err != ok) return err;
    const sp: [*]const u8 = &strm;
    out.attr = file_e[off_file_attr];
    out.is_directory = (out.attr & attr_directory) != 0;
    out.first_cluster = fs_prim.rd32(sp + strm_off_clus);
    out.size_bytes = fs_prim.rd64(sp + strm_off_dlen);
    stat_exfat_times(&file_e, out);
    if (out.is_directory) {
        out.size_bytes = 0;
    }
    return ok;
}

/// Resolve one name in a FAT12/16/32 directory and decode its entry. The leaf
/// is matched by packed 8.3 name and, failing that, by VFAT long name: the
/// same two-step `open_locked` uses, so `stat` and `open` agree about
/// what exists.
fn stat_fat(handle: *const Mount, path: []const u8, out: *Stat) u16 {
    var parent: c.DirLoc = .{};
    var leaf: []const u8 = undefined;
    const rerr = fs_resolve.resolve_parent(handle, path, &parent, &leaf);
    if (rerr != ok) return rerr;
    var name83: [name83_len]u8 = @splat(0);
    const have83: u8 = fs_lfn.path_to_83(leaf, &name83);
    var lba: u64 = 0;
    var off: u32 = 0;
    var entry: [dirent_len]u8 = @splat(0);
    var err: u16 = err_not_found;
    if (have83 != 0) {
        err = fs_lfn_find.dir_find(handle, &parent, &name83, &lba, &off, &entry);
    }
    if (err == err_not_found) {
        // Same long-name fallback as open_locked: a leaf that is not
        // 8.3-representable still resolves through its VFAT chain.
        err = fs_lfn_find.dir_find_long(handle, &parent, leaf, &lba, &off, &entry);
    }
    if (err != ok) return err;
    entry_to_stat(&entry, out);
    return ok;
}

/// Look a path up: the guarded body of `ra8_fs_stat`. Validates the
/// arguments, answers the volume root out of the mount geometry (the root has
/// no directory entry to read), and otherwise hands off to the exFAT or the
/// FAT lookup. Nothing is opened on any path, so no file-table slot is
/// consumed and a directory never has to be mistaken for a zero-byte file to
/// be reported at all.
pub fn stat_locked(handle: ?*const Mount, path: ?[]const u8, out: ?*Stat) u16 {
    const m = handle orelse return err_null_ptr;
    const p = path orelse return err_null_ptr;
    const dst = out orelse return err_null_ptr;
    if (m.in_use == 0) return err_invalid_state;
    dst.* = .{};
    if (path_is_root(p)) {
        stat_root(m, dst);
        return ok;
    }
    if (m.type == c.ra8_fs_type_exfat) {
        return stat_exfat(m, p, dst);
    }
    return stat_fat(m, p, dst);
}

pub fn ra8_fs_stat(handle: ?*const Mount, path: ?[]const u8, out: ?*Stat) u16 {
    fs_lock.lock_acquire();
    const err: u16 = stat_locked(handle, path, out);
    fs_lock.lock_release();
    return err;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Path metadata lookup (RA8FW-1091): FAT timestamp decodes, entry-to-stat,
    // and the public `ra8_fs_stat` paths over the walker fakes.

    const fs = @import("root.zig");
    const stat = fs.stat;
    const fake = @import("fs_walker_fake.zig");

    const fat16: c.FsType = c.ra8_fs_type_fat16;
    const exfat: c.FsType = c.ra8_fs_type_exfat;

    /// Stage a real File+Stream+Name set for `name` in root slots 2..4, with the
    /// real set checksum stamped over the three entries.
    fn stageSet(name: []const u8, file_attr: u8, first: u32, dlen: u64) void {
        fake.dir[2][0] = 0x85;
        fake.dir[2][1] = 2; // Stream + Name
        fake.dir[2][4] = file_attr;
        fake.dir[3][0] = 0xC0;
        fake.dir[3][3] = @intCast(name.len);
        std.mem.writeInt(u64, fake.dir[3][8..16], dlen, .little);
        std.mem.writeInt(u32, fake.dir[3][0x14..0x18], first, .little);
        std.mem.writeInt(u64, fake.dir[3][0x18..0x20], dlen, .little);
        fake.dir[4][0] = 0xC1;
        fake.dir[4][1] = 0;
        for (name, 0..) |ch, i| fake.dir[4][2 + i * 2] = ch;
        fake.dir[4][2 + name.len * 2] = 0xFF;
        fake.dir[4][3 + name.len * 2] = 0xFF;
        _ = fs.exfat_write.exfat_set_checksum(@ptrCast(&fake.dir[2]), 96);
    }

    // 2026-11-02 07:15:30 packed the FAT way.
    const test_date: u16 = (46 << 9) | (11 << 5) | 2; // 0x5D62
    const test_time: u16 = (7 << 11) | (15 << 5) | 15; // 0x39EF
    const test_packed: u32 = (@as(u32, test_date) << 16) | test_time;

    test "decode_fat decodes a legal packed stamp" {
        var ts: stat.Timestamp = undefined;
        stat.stat_decode_fat(test_date, test_time, 0, false, &ts);
        try std.testing.expect(ts.valid);
        try std.testing.expect(!ts.utc_offset_valid);
        try std.testing.expectEqual(@as(u16, 2026), ts.value.year);
        try std.testing.expectEqual(@as(u8, 11), ts.value.month);
        try std.testing.expectEqual(@as(u8, 2), ts.value.day);
        try std.testing.expectEqual(@as(u8, 7), ts.value.hour);
        try std.testing.expectEqual(@as(u8, 15), ts.value.minute);
        try std.testing.expectEqual(@as(u8, 30), ts.value.second);
    }

    test "decode_fat folds the creation tenth byte into seconds" {
        var ts: stat.Timestamp = undefined;
        stat.stat_decode_fat(test_date, test_time, 137, true, &ts);
        try std.testing.expect(ts.valid);
        try std.testing.expectEqual(@as(u8, 31), ts.value.second);
        try std.testing.expectEqual(@as(u8, 37), ts.value.centisecond);
    }

    test "decode_fat rejects illegal calendar fields" {
        var ts: stat.Timestamp = undefined;
        // month 0
        stat.stat_decode_fat((46 << 9) | (0 << 5) | 2, test_time, 0, false, &ts);
        try std.testing.expect(!ts.valid);
        // month 13
        stat.stat_decode_fat((46 << 9) | (13 << 5) | 2, test_time, 0, false, &ts);
        try std.testing.expect(!ts.valid);
        // day 0
        stat.stat_decode_fat((46 << 9) | (11 << 5) | 0, test_time, 0, false, &ts);
        try std.testing.expect(!ts.valid);
        // hour 24
        stat.stat_decode_fat(test_date, (24 << 11) | (15 << 5), 0, false, &ts);
        try std.testing.expect(!ts.valid);
        // minute 60
        stat.stat_decode_fat(test_date, (7 << 11) | (60 << 5), 0, false, &ts);
        try std.testing.expect(!ts.valid);
        // second 62 (odd half-second field 31 * 2)
        stat.stat_decode_fat(test_date, (7 << 11) | (15 << 5) | 31, 0, false, &ts);
        try std.testing.expect(!ts.valid);
        // creation tenth 200
        stat.stat_decode_fat(test_date, test_time, 200, true, &ts);
        try std.testing.expect(!ts.valid);
    }

    test "decode_exfat applies the UTC offset only when the valid bit is set" {
        var ts: stat.Timestamp = undefined;
        // +2h: valid bit set, 8 steps of 15 minutes.
        stat.stat_decode_exfat(test_packed, 0, false, 0x80 | 8, &ts);
        try std.testing.expect(ts.valid);
        try std.testing.expect(ts.utc_offset_valid);
        try std.testing.expectEqual(@as(i16, 120), ts.value.utc_offset_min);
        // negative: steps 0x7C with the sign bit -> -4 steps -> -60 minutes.
        stat.stat_decode_exfat(test_packed, 0, false, 0x80 | 0x7C, &ts);
        try std.testing.expect(ts.utc_offset_valid);
        try std.testing.expectEqual(@as(i16, -60), ts.value.utc_offset_min);
        // valid bit clear: the zone is unknown, never fabricated as UTC+00:00.
        stat.stat_decode_exfat(test_packed, 0, false, 8, &ts);
        try std.testing.expect(ts.valid);
        try std.testing.expect(!ts.utc_offset_valid);
        // 57 steps = 855 minutes, past the UTC+14:00 span: rejected.
        stat.stat_decode_exfat(test_packed, 0, false, 0x80 | 57, &ts);
        try std.testing.expect(ts.valid);
        try std.testing.expect(!ts.utc_offset_valid);
        // 48 steps = exactly UTC+12:00: accepted.
        stat.stat_decode_exfat(test_packed, 0, false, 0x80 | 48, &ts);
        try std.testing.expect(ts.utc_offset_valid);
        try std.testing.expectEqual(@as(i16, 720), ts.value.utc_offset_min);
        // an illegal packed stamp stays invalid regardless of the zone byte.
        stat.stat_decode_exfat(0x0000_0000, 0, false, 0x80 | 8, &ts);
        try std.testing.expect(!ts.valid);
    }

    /// Lay a FAT 8.3 entry with the archive attribute, first cluster and size,
    /// plus create/modify/access stamps, into `out`.
    fn layFatEntry(out: *[32]u8, attr: u8, cluster: u32, size: u32) void {
        out.* = @splat(0);
        out[0] = 'R';
        out[11] = attr;
        out[20] = @intCast((cluster >> 16) & 0xFF);
        out[21] = @intCast((cluster >> 24) & 0xFF);
        out[26] = @intCast(cluster & 0xFF);
        out[27] = @intCast((cluster >> 8) & 0xFF);
        std.mem.writeInt(u32, out[28..32], size, .little);
        // creation: date + time + 137 tenths
        std.mem.writeInt(u16, out[13..15], 137, .little);
        std.mem.writeInt(u16, out[14..16], test_time, .little);
        std.mem.writeInt(u16, out[16..18], test_date, .little);
        // access: date only
        std.mem.writeInt(u16, out[18..20], test_date, .little);
        // modify: date + time
        std.mem.writeInt(u16, out[22..24], test_time, .little);
        std.mem.writeInt(u16, out[24..26], test_date, .little);
    }

    test "entry_to_stat decodes a file entry and zeroes a directory's size" {
        var entry: [32]u8 = undefined;
        var st: stat.Stat = undefined;
        layFatEntry(&entry, 0x20, 0x0001_2345, 0x123);
        stat.entry_to_stat(&entry, &st);
        try std.testing.expectEqual(@as(u8, 0x20), st.attr);
        try std.testing.expect(!st.is_directory);
        try std.testing.expectEqual(@as(u32, 0x0001_2345), st.first_cluster);
        try std.testing.expectEqual(@as(u64, 0x123), st.size_bytes);
        try std.testing.expect(st.created.valid);
        try std.testing.expectEqual(@as(u8, 31), st.created.value.second);
        try std.testing.expectEqual(@as(u8, 37), st.created.value.centisecond);
        try std.testing.expect(st.modified.valid);
        try std.testing.expectEqual(@as(u8, 15), st.modified.value.minute);
        try std.testing.expect(st.accessed.valid);
        try std.testing.expectEqual(@as(u8, 0), st.accessed.value.second);
        try std.testing.expect(!st.accessed.utc_offset_valid);

        // the same entry with the directory bit: size is forced to 0
        layFatEntry(&entry, 0x10, 0x42, 0x999);
        stat.entry_to_stat(&entry, &st);
        try std.testing.expect(st.is_directory);
        try std.testing.expectEqual(@as(u64, 0), st.size_bytes);
        try std.testing.expectEqual(@as(u32, 0x42), st.first_cluster);
    }

    test "stat answers the volume root without touching a sector" {
        fake.reset(fat16);
        var st: stat.Stat = undefined;
        try std.testing.expectEqual(stat.ok, stat.ra8_fs_stat(&fake.mount_store, "/", &st));
        try std.testing.expect(st.is_directory);
        try std.testing.expectEqual(@as(u32, 5), st.first_cluster);
        try std.testing.expectEqual(@as(u64, 0), st.size_bytes);
        try std.testing.expectEqual(@as(u8, @intCast(c.ra8_fs_attr_directory)), st.attr);
        // "" and a slash run name the root too.
        try std.testing.expectEqual(stat.ok, stat.ra8_fs_stat(&fake.mount_store, "", &st));
        try std.testing.expectEqual(stat.ok, stat.ra8_fs_stat(&fake.mount_store, "///", &st));
    }

    test "stat rejects null pointers and an unmounted handle" {
        fake.reset(fat16);
        var st: stat.Stat = undefined;
        try std.testing.expectEqual(stat.err_null_ptr, stat.ra8_fs_stat(null, "/", &st));
        try std.testing.expectEqual(stat.err_null_ptr, stat.ra8_fs_stat(&fake.mount_store, null, &st));
        try std.testing.expectEqual(stat.err_null_ptr, stat.ra8_fs_stat(&fake.mount_store, "/", null));
        fake.mount_store.in_use = 0;
        try std.testing.expectEqual(stat.err_invalid_state, stat.ra8_fs_stat(&fake.mount_store, "/", &st));
    }

    test "stat resolves a leaf through the 8.3 find" {
        fake.reset(fat16);
        // the real 8.3 find matches "report.txt" as its 11-byte name field
        var e: [32]u8 = @splat(0);
        layFatEntry(&e, 0x20, 0x77, 0x4242);
        @memcpy(e[0..11], "REPORT\x20\x20TXT");
        @memcpy(fake.sector[0..32], &e);
        var st: stat.Stat = undefined;
        try std.testing.expectEqual(stat.ok, stat.ra8_fs_stat(&fake.mount_store, "report.txt", &st));
        try std.testing.expectEqual(@as(u8, 0x20), st.attr);
        try std.testing.expectEqual(@as(u32, 0x77), st.first_cluster);
        try std.testing.expectEqual(@as(u64, 0x4242), st.size_bytes);
        try std.testing.expect(st.modified.valid);
        try std.testing.expectEqual(@as(u16, 2026), st.modified.value.year);
        // a failing parent lookup surfaces through the resolver
        fake.sector_read_err = c.ra8_err_invalid_arg;
        try std.testing.expectEqual(@as(u16, c.ra8_err_invalid_arg), stat.ra8_fs_stat(&fake.mount_store, "/x/y", &st));
    }

    test "stat falls back to the long-name scan when the 8.3 find misses" {
        fake.reset(fat16);
        fake.layLongName("alpha.txt", "ALPHA~1.TXT", 0);
        // stamp the laid 8.3 entry (one LFN group -> it starts at byte 32)
        const at: usize = 32;
        std.mem.writeInt(u32, fake.sector[at + 28 ..][0..4], 0xABCD, .little);
        std.mem.writeInt(u16, fake.sector[at + 24 ..][0..2], test_date, .little);
        std.mem.writeInt(u16, fake.sector[at + 22 ..][0..2], test_time, .little);
        // the 8.3 probe misses the ~1 alias, so stat falls to the VFAT chain
        var st: stat.Stat = undefined;
        try std.testing.expectEqual(stat.ok, stat.ra8_fs_stat(&fake.mount_store, "alpha.txt", &st));
        try std.testing.expectEqual(@as(u64, 0xABCD), st.size_bytes);
        try std.testing.expect(st.modified.valid);
        try std.testing.expectEqual(@as(u16, 2026), st.modified.value.year);
        try std.testing.expectEqual(@as(u8, 0x20), st.attr);
        // a name that exists as neither 8.3 nor a laid chain is not found
        fake.reset(fat16);
        // a base over 8 never packs to 8.3, so stat goes to the long-name scan;
        // the name exists as neither 8.3 nor a laid chain, so it is not found
        try std.testing.expectEqual(stat.err_not_found, stat.ra8_fs_stat(&fake.mount_store, "toolongname.txt", &st));
    }

    test "stat on exFAT reads the File and Stream entries" {
        fake.reset(exfat);
        stageSet("book.epub", 0x20, 0x99, 0x123456);
        std.mem.writeInt(u32, fake.dir[2][8..12], test_packed, .little);
        std.mem.writeInt(u32, fake.dir[2][12..16], test_packed, .little);
        std.mem.writeInt(u32, fake.dir[2][16..20], test_packed, .little);
        fake.dir[2][20] = 137; // create 10-ms increment
        fake.dir[2][22] = 0x80 | 8; // create UTC +2h
        fake.dir[2][23] = 0x80 | 0x7C; // modify UTC -1h
        _ = fs.exfat_write.exfat_set_checksum(@ptrCast(&fake.dir[2]), 96);
        var st: stat.Stat = undefined;
        try std.testing.expectEqual(stat.ok, stat.ra8_fs_stat(&fake.mount_store, "book.epub", &st));
        try std.testing.expectEqual(@as(u8, 0x20), st.attr);
        try std.testing.expect(!st.is_directory);
        try std.testing.expectEqual(@as(u32, 0x99), st.first_cluster);
        try std.testing.expectEqual(@as(u64, 0x123456), st.size_bytes);
        try std.testing.expect(st.created.valid);
        try std.testing.expectEqual(@as(u8, 31), st.created.value.second);
        try std.testing.expect(st.created.utc_offset_valid);
        try std.testing.expectEqual(@as(i16, 120), st.created.value.utc_offset_min);
        try std.testing.expect(st.modified.utc_offset_valid);
        try std.testing.expectEqual(@as(i16, -60), st.modified.value.utc_offset_min);
        // access carries no tenth, so its zone byte is still decoded
        try std.testing.expect(st.accessed.valid);
        try std.testing.expect(!st.accessed.utc_offset_valid);
        // the fake's resolver errors surface through
        fake.parent_err = c.ra8_err_not_found;
        try std.testing.expectEqual(stat.err_not_found, stat.ra8_fs_stat(&fake.mount_store, "x", &st));
        fake.parent_err = 0;
        fake.find_set_err = c.ra8_err_invalid_arg;
        try std.testing.expectEqual(@as(u16, fs.c.ra8_err_not_found), stat.ra8_fs_stat(&fake.mount_store, "x", &st));
    }

    test "path_is_root covers the slash runs" {
        try std.testing.expect(stat.path_is_root(""));
        try std.testing.expect(stat.path_is_root("/"));
        try std.testing.expect(stat.path_is_root("///"));
        try std.testing.expect(!stat.path_is_root("/a"));
        try std.testing.expect(!stat.path_is_root("a/"));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};

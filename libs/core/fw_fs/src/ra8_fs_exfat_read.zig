//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT read side (RA8FW-1087): volume detect and parse, the up-case
//! verification walk, the directory cursor machinery, flat name matching,
//! and the read-side open. The write
//! side lives in ra8_fs_exfat_openw.zig; exfat_open still routes
//! writing modes there.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_dir = @import("ra8_fs_exfat_dir.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_fat_mount = @import("ra8_fs_fat_mount.zig");
const fs_fat_state = @import("ra8_fs_fat_state.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const upcase = @import("ra8_fs_upcase.zig");
const utf = @import("ra8_fs_utf.zig");
const openw = @import("ra8_fs_exfat_openw.zig");

pub const File = c.FsFile;
const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;
const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
const err_no_mem: u16 = c.ra8_err_no_mem;
const err_not_supported: u16 = c.ra8_err_not_supported;
const err_not_found: u16 = c.ra8_err_not_found;

const entry_bytes: u32 = c.exfat_entry_bytes;
const name_cap: u32 = c.exfat_name_cap;
const name_per_entry: u32 = c.exfat_name_per_entry;
const scan_limit: u32 = c.exfat_scan_limit;

/// Byte-order readers the read path leans on; defined once in
/// ra8_fs_fat_prim.zig.
/// The mount's shared sector scratch: the boot sector sits here when the
/// caller reaches parse_volume.
/// C strlen on a NUL-terminated name; shared with the FAT name code.
pub fn strlen(s: [*:0]const u8) u32 {
    var n: u32 = 0;
    while (s[n] != 0) {
        n += 1;
    }
    return n;
}

/// ASCII case fold for 8.3 name comparisons; anything outside a-z is itself.
pub fn ascii_upper(ch: u8) u8 {
    if (ch >= 'a' and ch <= 'z') {
        return ch - ('a' - 'A');
    }
    return ch;
}

/// The volume label field spells "EXFAT " on an exFAT boot sector.
fn isVolume(buf: [*]const u8) u8 {
    const sig = "EXFAT   ";
    var i: usize = 0;
    while (i < c.exfat_fsname_len) : (i += 1) {
        if (buf[@as(usize, @intCast(c.exfat_off_fsname)) + i] != sig[i]) {
            return 0;
        }
    }
    return 1;
}

/// Parse an exFAT VBR into the mount's geometry fields.
///
/// Maps exFAT's sector-relative region offsets + log2 geometry onto the
/// shared FAT fields so cluster_to_lba / fat_get (FAT32 path) serve
/// the data + FAT regions unchanged. BytesPerSectorShift 9..12 (512..4096
/// bytes) is accepted, and the shift must agree with the DEVICE's block size
/// seeded into `m.bytes_per_sector` at mount: a volume formatted for a
/// different sector size than the medium presents is unmountable, not
/// reinterpretable.
fn internalParse(m: *Mount, buf: [*]const u8) u16 {
    const shift = buf[@as(usize, @intCast(c.exfat_off_bps_shift))];
    if (shift < c.exfat_bps_shift_min or shift > c.exfat_bps_shift_max) {
        return err_not_supported;
    }
    if ((@as(u32, 1) << @intCast(shift)) != m.bytes_per_sector) {
        return err_not_supported;
    }
    const spc_shift = buf[@as(usize, @intCast(c.exfat_off_spc_shift))];
    if (spc_shift > 25 - shift) return err_not_supported;
    const num_fats: u32 = buf[@as(usize, @intCast(c.exfat_off_num_fats))];
    const fat_len = fs_prim.rd32(buf + @as(usize, @intCast(c.exfat_off_fat_len)));
    const root_clus = fs_prim.rd32(buf + @as(usize, @intCast(c.exfat_off_root_clus)));
    const clus_count = fs_prim.rd32(buf + @as(usize, @intCast(c.exfat_off_clus_count)));
    if (num_fats == 0 or fat_len == 0 or clus_count == 0 or root_clus < c.cluster_first_data or (root_clus - c.cluster_first_data) >= clus_count) return err_not_supported;
    m.type = c.ra8_fs_type_exfat;
    m.sectors_per_cluster = @as(u32, 1) << @intCast(spc_shift);
    m.num_fats = num_fats;
    m.fat_size_sectors = fat_len;
    m.first_fat_lba = fs_prim.rd32(buf + @as(usize, @intCast(c.exfat_off_fat_lba)));
    m.first_data_lba = fs_prim.rd32(buf + @as(usize, @intCast(c.exfat_off_heap_lba)));
    m.root_cluster = root_clus;
    m.count_of_clusters = clus_count;
    m.reserved_sectors = 0;
    m.root_entries = 0;
    m.first_root_lba = 0;
    m.total_sectors = fs_prim.rd64(buf + @as(usize, @intCast(c.exfat_foff_vol_len)));
    // Last, because it walks the root directory and so needs every field
    // above. It cannot fail the mount: a volume it could not interrogate is
    // simply one whose fold this build will not vouch for.
    exfat_upcase_verify(m);
    return ok;
}

/// Walk the root directory for the up-case-table entry and mark the mount
/// when its checksum is the one this build embeds.
pub fn exfat_upcase_verify(m: *Mount) void {
    m.exfat_upcase_ok = 0;
    var cur: c.ExfatCursor = .{};
    cur.cluster = m.root_cluster;
    while (cur.scanned < scan_limit) {
        var e: [entry_bytes]u8 = @splat(0);
        const r = exfat_next_entry(m, &cur, &e);
        if (r != ok) {
            return;
        }
        if (e[0] == c.exfat_entry_eod) {
            return;
        }
        if (e[0] != c.exfat_entry_upcase) {
            continue;
        }
        if (fs_prim.rd32(e[@as(usize, @intCast(c.exfat_upc_off_csum))..].ptr) == upcase.exfat_upcase_checksum()) {
            m.exfat_upcase_ok = 1;
        }
        return;
    }
    // Falls out of the scan loop only after 65536 directory entries ahead of
    // the up-case one, which no volume this driver mounts has. The loop's own
    // exits (the up-case match and the EOD marker) are the real ends.
}

/// Dispatch on the boot sector still held in the shared scratch: an exFAT
/// VBR parses as exFAT, anything else as a FAT BPB.
pub fn parse_volume(m: *Mount) u16 {
    if (isVolume(&fs_fat_state.fs_scratch) != 0) {
        return internalParse(m, &fs_fat_state.fs_scratch);
    }
    return fs_fat_mount.parse_bpb_into_mount(m);
}

/// Seed a directory cursor at the exFAT root.
pub fn exfat_dir_root(m: *const Mount, out: *c.ExfatDir) void {
    out.cluster = m.root_cluster;
    // The root is always FAT-chained; the format has no other shape.
    out.contig_end = 0;
    // The root owns no File-entry set: its extent is the boot sector's FAT
    // chain, not a Stream entry, so exfat_grow_dir extends the chain and
    // patches no metadata. 0 is the "no entry set" sentinel.
    out.self_cluster = 0;
    out.self_index = 0;
}

/// Seed a directory cursor from a subdirectory's Stream-extension entry.
pub fn exfat_dir_from_set(m: *const Mount, strm: [*]const u8, out: *c.ExfatDir) void {
    out.cluster = fs_prim.rd32(strm + @as(usize, @intCast(c.exfat_strm_off_clus)));
    out.contig_end = 0;
    if ((strm[@as(usize, @intCast(c.exfat_strm_off_flags))] & c.exfat_secflag_no_fat) == 0) {
        return;
    }
    const cbytes = fs_prim.cluster_bytes(m);
    const size = fs_prim.rd64(strm + @as(usize, @intCast(c.exfat_strm_off_dlen)));
    if (cbytes == 0 or out.cluster < c.cluster_first_data or (out.cluster - c.cluster_first_data) >= m.count_of_clusters) {
        out.contig_end = out.cluster;
        return;
    }
    const cbytes64: u64 = cbytes;
    const count64: u64 = (size / cbytes64) + @intFromBool(size % cbytes64 != 0);
    const avail: u64 = m.count_of_clusters - (out.cluster - c.cluster_first_data);
    if (count64 == 0 or count64 > avail) {
        out.contig_end = out.cluster;
        return;
    }
    out.contig_end = @intCast(@as(u64, out.cluster) + count64);
}

/// Start a cursor at a directory's first cluster.
pub fn exfat_cursor_init(dir: *const c.ExfatDir, out: *c.ExfatCursor) void {
    out.cluster = dir.cluster;
    out.entry_in_cluster = 0;
    out.scanned = 0;
    out.contig_end = dir.contig_end;
}

/// Advance to the next cluster of a directory: adjacent while the run is
/// contiguous, else one FAT hop, with EOC ending the walk.
pub fn exfat_step_cluster(m: *const Mount, cluster: u32, contig_end: u32, out_next: *u32) u16 {
    if (contig_end != 0) {
        const adjacent = std.math.add(u32, cluster, 1) catch return err_not_found;
        if (adjacent >= contig_end) {
            return err_not_found;
        }
        out_next.* = adjacent;
        return ok;
    }
    var next: u32 = 0;
    const e = fs_fat_entry.fat_get(m, cluster, &next);
    if (e != ok) {
        return e;
    }
    if (fs_prim.is_eoc(m, next)) {
        return err_not_found;
    }
    if (next < c.cluster_first_data or (next - c.cluster_first_data) >= m.count_of_clusters) {
        return c.ra8_err_protocol_error;
    }
    out_next.* = next;
    return ok;
}

/// Read the 32-byte directory entry under a cursor and advance it.
pub fn exfat_next_entry(m: *const Mount, cur: *c.ExfatCursor, out: [*]u8) u16 {
    const per_cluster = fs_prim.cluster_bytes(m) / entry_bytes;
    if (cur.entry_in_cluster >= per_cluster) {
        var next: u32 = 0;
        const se = exfat_step_cluster(m, cur.cluster, cur.contig_end, &next);
        if (se != ok) {
            return se;
        }
        cur.cluster = next;
        cur.entry_in_cluster = 0;
    }
    const byte_off = cur.entry_in_cluster * entry_bytes;
    const lba = fs_fat_entry.cluster_to_lba(m, cur.cluster) + byte_off / fs_prim.bps(m);
    const sec = fs_fat_bytes.sec_io();
    const e = fs_prim.read_sector(m, lba, sec);
    if (e != ok) {
        return e;
    }
    fs_prim.byte_copy(out, sec + @as(usize, @intCast(byte_off % fs_prim.bps(m))), entry_bytes);
    cur.entry_in_cluster += 1;
    cur.scanned += 1;
    return ok;
}

/// Compare one file-name entry's 15 UTF-16 units with the needle at `pos`;
/// units past the needle end always agree, so a short name matches the tail
/// of its own entry set.
pub fn exfat_name_chunk_eq(entry: [*]const u8, name: [*]const u16, pos: u32, nlen: u32) u8 {
    var i: u32 = 0;
    while (i < name_per_entry) : (i += 1) {
        if (pos >= nlen or i >= nlen - pos) {
            return 1;
        }
        const off = @as(usize, @intCast(c.exfat_name_off)) + @as(usize, i) * 2;
        const unit = fs_prim.rd16(entry + off);
        if (upcase.exfat_upcase_unit(unit) != upcase.exfat_upcase_unit(name[pos + i])) {
            return 0;
        }
    }
    return 1;
}

/// Convert a path's flat name to UTF-16 units.
///
/// An ASCII name folds the same way under every conforming up-case table, so
/// it never depends on the volume carrying the one this build embeds.
/// Anything else does, and a NameHash computed with the wrong fold is a
/// disagreement with the on-disk format rather than a limitation of this API.
pub fn exfat_name_to_units(m: *const Mount, path: [*:0]const u8, out: [*]u16, out_units: *u32) u16 {
    const err = utf.utf8_to_utf16(path, out, name_cap, out_units);
    if (err != ok) {
        return err;
    }
    if (m.exfat_upcase_ok != 0) {
        return ok;
    }
    if (utf.utf16_all_ascii(out, out_units.*) != 0) {
        return ok;
    }
    out_units.* = 0;
    return err_not_supported;
}

/// Convert a lookup name to units, folding the too-long failure into the
/// caller's own error code.
pub fn exfat_needle_units(m: *const Mount, name: [*:0]const u8, out: [*]u16, out_units: *u32, too_long: u16) u16 {
    const e = exfat_name_to_units(m, name, out, out_units);
    return if (e == err_no_mem) too_long else e;
}

/// Read a stream-ext + name set and test it against the needle.
///
/// Called with `cur` positioned just after a 0x85 File entry. Reads the 0xC0
/// stream-extension entry and the following 0xC1 name entries; on a full
/// match hands the WHOLE Stream entry back rather than a chosen few of its
/// fields. That is the cheaper contract for everyone: the callers want
/// different subsets of it -- `stat` the length and cluster, an open also
/// ValidDataLength and the flags -- and a copy of 32 bytes they already had
/// in hand costs less than another out-parameter each time one is needed.
/// Leftover name entries self-heal in exfat_find.
fn matchSet(m: *const Mount, cur: *c.ExfatCursor, name: [*]const u16, nlen: u32, out_strm: [*]u8) u16 {
    var strm: [entry_bytes]u8 = @splat(0);
    var e = exfat_next_entry(m, cur, &strm);
    if (e != ok) {
        return e;
    }
    if (strm[0] != c.exfat_entry_stream) {
        return err_not_found;
    }
    if (@as(u32, strm[@as(usize, @intCast(c.exfat_strm_off_nlen))]) != nlen) {
        return err_not_found;
    }
    var pos: u32 = 0;
    while (pos < nlen) : (pos += name_per_entry) {
        var nm: [entry_bytes]u8 = @splat(0);
        e = exfat_next_entry(m, cur, &nm);
        if (e != ok) {
            return e;
        }
        if (nm[0] != c.exfat_entry_name) {
            return err_not_found;
        }
        if (exfat_name_chunk_eq(&nm, name, pos, nlen) == 0) {
            return err_not_found;
        }
    }
    fs_prim.byte_copy(out_strm, &strm, entry_bytes);
    return ok;
}

/// Scan a directory for a File entry whose set names `path`.
pub fn exfat_find(m: *const Mount, dir: *const c.ExfatDir, path_in: [*:0]const u8, out_strm: [*]u8, out_attr: *u8) u16 {
    // Leading slashes are not part of the name; match FAT's path_to_83
    // behavior so ra8_fs_open("/name") resolves on exFAT too.
    var path = path_in;
    while (path[0] == '/') {
        path += 1;
    }
    var need: [name_cap]u16 = @splat(0);
    var nlen: u32 = 0;
    const ne = exfat_name_to_units(m, path, &need, &nlen);
    if (ne == err_no_mem) {
        // Longer than any name this volume can hold, so it is genuinely
        // absent -- a lookup says so rather than reporting a resource failure.
        return err_not_found;
    }
    if (ne != ok) {
        return ne;
    }
    var cur: c.ExfatCursor = .{};
    exfat_cursor_init(dir, &cur);
    while (cur.scanned < scan_limit) {
        var entry: [entry_bytes]u8 = @splat(0);
        var e = exfat_next_entry(m, &cur, &entry);
        if (e != ok) {
            return e;
        }
        if (entry[0] == c.exfat_entry_eod) {
            return err_not_found;
        }
        if (entry[0] != c.exfat_entry_file) {
            continue;
        }
        e = matchSet(m, &cur, &need, nlen, out_strm);
        if (e == ok) {
            // FileAttributes is 16-bit but every bit we act on (directory,
            // archive) lives in the low byte, so the caller gets that byte.
            out_attr.* = entry[@as(usize, @intCast(c.exfat_off_file_attr))];
            return ok;
        }
        if (e != err_not_found) {
            return e;
        }
    }
    return err_not_found;
}

/// Populate a read handle from the file's Stream-extension entry.
///
/// Everything a READ needs and nothing a write does: the chain head, the two
/// lengths, and the contiguity flag. The streaming fields stay zeroed because
/// a read handle never grows the file -- but `valid_bytes` is not one of
/// them, because the bytes past it must read as zero (exFAT spec sec 7.4.5)
/// rather than as whatever the previous tenant of those clusters left.
fn seedRead(file: *File, handle: *Mount, strm: [*]const u8) void {
    const first = fs_prim.rd32(strm + @as(usize, @intCast(c.exfat_strm_off_clus)));
    file.mount = handle;
    file.first_cluster = first;
    file.cur_cluster = first;
    file.walk_cache_idx = 0; // read accelerator seeded at the chain head
    file.walk_cache_cluster = first;
    file.size_bytes = fs_prim.rd64(strm + @as(usize, @intCast(c.exfat_strm_off_dlen)));
    file.offset = 0;
    file.dir_entry_lba = 0;
    file.dir_entry_idx = 0;
    file.valid_bytes = @min(fs_prim.rd64(strm + @as(usize, @intCast(c.exfat_off_strm_valid))), file.size_bytes);
    file.entry_set_cluster = 0;
    file.entry_set_index = 0;
    file.entry_set_count = 0;
    file.alloc_clusters = 0;
    file.tail_cluster = 0;
    file.mode = c.ra8_fs_mode_read;
    file.no_fat_chain = if ((strm[@as(usize, @intCast(c.exfat_strm_off_flags))] & c.exfat_secflag_no_fat) != 0) 1 else 0;
    file.in_use = 1;
    file.dirty = false;
}

/// Open a file for reading; writing modes route to the openw unit.
pub fn exfat_open(handle: *Mount, path: [*:0]const u8, mode: c.FsMode, out_file: *?*File) u16 {
    // Writing modes need the file's entry-set coordinates, its allocation and
    // its ValidDataLength -- none of which a read open has any use for -- so
    // they get their own path rather than a second half bolted onto this one.
    if (mode != c.ra8_fs_mode_read) {
        return openw.exfat_open_write(handle, path, mode, out_file);
    }
    var strm: [entry_bytes]u8 = @splat(0);
    var attr: u8 = 0;
    const e = fs_exfat_dir.exfat_lookup(handle, path, &strm, &attr);
    if (e != ok) {
        return e;
    }
    // A directory answers the name lookup exactly like a file and reports
    // DataLength 0, so without this it opens as a bogus empty file.
    if ((attr & c.exfat_attr_directory) != 0) {
        return err_invalid_arg;
    }
    const f = fs_fat_state.alloc_file_slot() orelse return err_no_mem;
    seedRead(f, handle, &strm);
    out_file.* = f;
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // exFAT read side (RA8FW-1087): volume parse, the up-case walk, the
    // directory cursor machinery, flat name matching, and the read open,
    // against this file's own fakes.

    const al = @import("root.zig").alloc;
    const fs = @import("root.zig");
    const ex = fs.exfat_read;
    const ut_upcase = fs.upcase;
    const st = fs.fat_state;

    const bps: u32 = 512;
    const spc: u32 = 1;
    const cluster_bytes: u32 = bps * spc;
    const per_cluster: u32 = cluster_bytes / 32;
    const data_lba: u64 = 1000;
    const eoc: u32 = 0xFFFFFFF8;
    const disk_sectors: usize = 8;

    const ut_ok: u16 = c.ra8_ok;
    const ut_err_not_supported: u16 = c.ra8_err_not_supported;
    const ut_err_not_found: u16 = c.ra8_err_not_found;
    const ut_err_invalid_arg: u16 = c.ra8_err_invalid_arg;
    const ut_err_no_mem: u16 = c.ra8_err_no_mem;

    // fakes

    var disk: [disk_sectors][bps]u8 = @splat(@splat(0));
    var read_err: u16 = 0;
    var fat: [8]u32 = @splat(0);
    var fat_read_err: u16 = 0;
    var bpb_result: u16 = 0xAAAA;
    var lookup_err: u16 = 0;
    var lookup_strm: [32]u8 = @splat(0);
    var lookup_attr: u8 = 0;

    fn reset() void {
        for (&disk) |*s| s.* = @splat(0);
        for (&fat) |*f| f.* = 0;
        read_err = 0;
        fat_read_err = 0;
        st.filesReset();
        bpb_result = 0xAAAA;
        lookup_err = 0;
        lookup_strm = @splat(0);
        lookup_attr = 0;
        @memset(&fs.fat_state.fs_scratch, 0);
    }
    var sec_buf: *[c.ra8_fs_sector_max]u8 = fs.fat_bytes.io_sector;

    /// The fake FAT: a small array served as raw 4-byte-entry sectors, indexed
    /// `fat[cluster - 2]` so entry 0 is the first data cluster, matching how the
    /// tests seed chains. The two reserved leading entries pad to zero.
    const fat_lba: u64 = 900;
    const fat_secs: u64 = 2;

    fn fatToSector(buf: [*]u8) void {
        for (fat, 0..) |v, i| {
            const at = (i + 2) * 4;
            buf[at] = @truncate(v);
            buf[at + 1] = @truncate(v >> 8);
            buf[at + 2] = @truncate(v >> 16);
            buf[at + 3] = @truncate(v >> 24);
        }
    }

    fn fatFromSector(buf: [*]u8) void {
        for (0..fat.len) |i| {
            const at = (i + 2) * 4;
            fat[i] = @as(u32, buf[at]) | (@as(u32, buf[at + 1]) << 8) |
                (@as(u32, buf[at + 2]) << 16) | (@as(u32, buf[at + 3]) << 24);
        }
    }

    fn read_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) u16 {
        _ = .{ ctx, count };
        if (read_err != 0) return read_err;
        if (lba >= fat_lba and lba < fat_lba + fat_secs) {
            if (fat_read_err != 0) return fat_read_err;
            fatToSector(buf);
            return ut_ok;
        }
        if (lba < data_lba) {
            @memset(buf[0..bps], 0);
            return ut_ok;
        }
        const i: usize = @intCast(lba - data_lba);
        @memcpy(buf[0..bps], &disk[i]);
        return ut_ok;
    }

    // helpers

    fn mount() c.FsMount {
        var m: c.FsMount = .{};
        m.type = c.ra8_fs_type_exfat;
        m.bytes_per_sector = bps;
        m.backend.read_block = read_block_backend;
        m.backend.write_block = write_block_backend;
        m.sectors_per_cluster = spc;
        m.first_data_lba = data_lba;
        m.first_fat_lba = fat_lba;
        m.fat_size_sectors = fat_secs;
        m.num_fats = 1;
        m.count_of_clusters = 16;
        al.fat_cache_reset();
        m.root_cluster = 2;
        return m;
    }

    fn wr32(sector: [*]u8, off: usize, v: u32) void {
        sector[off] = @truncate(v);
        sector[off + 1] = @truncate(v >> 8);
        sector[off + 2] = @truncate(v >> 16);
        sector[off + 3] = @truncate(v >> 24);
    }

    fn wr64(sector: [*]u8, off: usize, v: u64) void {
        wr32(sector, off, @truncate(v));
        wr32(sector, off + 4, @truncate(v >> 32));
    }

    fn strEntry(sector: *[bps]u8, idx: usize, cluster: u32, flags: u8, dlen: u64, valid: u64) void {
        const base = idx * 32;
        sector[base] = 0xC0;
        sector[base + 1] = flags;
        sector[base + 3] = 9; // NameLength
        wr64(sector, base + 8, valid);
        wr32(sector, base + 0x14, cluster);
        wr64(sector, base + 0x18, dlen);
    }

    fn nameEntry(sector: *[bps]u8, idx: usize, name: []const u8) void {
        const base = idx * 32;
        sector[base] = 0xC1;
        for (name, 0..) |ch, i| sector[base + 2 + i * 2] = ch;
    }

    /// One real set (File + Stream + one Name) with the File's attribute and
    /// the Stream's fields, checksummed; strEntry hardcodes NameLength 9, so
    /// patch it to the real name length.
    fn stageSet(sector: *[bps]u8, idx: usize, name: []const u8, attr: u8, first: u32, dlen: u64, valid: u64, flags: u8) void {
        strEntry(sector, idx + 1, first, flags, dlen, valid);
        nameEntry(sector, idx + 2, name);
        const base = idx * 32;
        sector[base] = 0x85;
        sector[base + 1] = 2;
        sector[base + 3 + 32] = @intCast(name.len);
        sector[base + 4] = attr;
        _ = fs.exfat_write.exfat_set_checksum(@ptrCast(&sector[base]), 96);
    }

    fn needleFor(comptime name: []const u8) [c.exfat_name_cap]u16 {
        var units: [c.exfat_name_cap]u16 = @splat(0);
        for (name, 0..) |ch, i| units[i] = ch;
        return units;
    }

    // tests

    test "parse_volume reads the exFAT VBR into the mount" {
        reset();
        var vbr: [bps]u8 = @splat(0);
        @memcpy(vbr[3..11], "EXFAT   ");
        vbr[0x6C] = 9; // 512-byte sectors
        vbr[0x6D] = 0; // one sector per cluster
        vbr[0x6E] = 1;
        wr32(&vbr, 0x50, 64); // FAT lba
        wr32(&vbr, 0x54, 32); // FAT length
        wr32(&vbr, 0x58, 1000); // heap lba
        wr32(&vbr, 0x5C, 1234); // cluster count
        wr32(&vbr, 0x60, 2); // root cluster
        wr64(&vbr, 72, 9999); // volume length
        @memcpy(fs.fat_state.fs_scratch[0..bps], &vbr);
        var m = mount();
        try std.testing.expectEqual(ut_ok, ex.parse_volume(&m));
        try std.testing.expectEqual(c.ra8_fs_type_exfat, m.type);
        try std.testing.expectEqual(@as(u32, 1), m.sectors_per_cluster);
        try std.testing.expectEqual(@as(u32, 1), m.num_fats);
        try std.testing.expectEqual(@as(u32, 32), m.fat_size_sectors);
        try std.testing.expectEqual(@as(u64, 64), m.first_fat_lba);
        try std.testing.expectEqual(@as(u64, 1000), m.first_data_lba);
        try std.testing.expectEqual(@as(u32, 2), m.root_cluster);
        try std.testing.expectEqual(@as(u32, 1234), m.count_of_clusters);
        try std.testing.expectEqual(@as(u64, 9999), m.total_sectors);
        try std.testing.expectEqual(@as(u8, 0), m.exfat_upcase_ok);
    }

    test "parse_volume falls back to the BPB when the signature is not exFAT" {
        reset();
        fs.fat_state.fs_scratch[0] = 0xEB;
        fs.fat_state.fs_scratch[1] = 0x3C;
        fs.fat_state.fs_scratch[2] = 0x90;
        @memcpy(fs.fat_state.fs_scratch[3..11], "MSDOS5.0");
        fs.fat_state.fs_scratch[0x0B] = 0x00; // 512-byte sectors
        fs.fat_state.fs_scratch[0x0C] = 0x02;
        fs.fat_state.fs_scratch[0x0D] = 1; // one sector per cluster
        fs.fat_state.fs_scratch[0x0E] = 1; // reserved sectors
        fs.fat_state.fs_scratch[0x10] = 2; // two FATs
        fs.fat_state.fs_scratch[0x13] = 0x00; // 4096 total sectors
        fs.fat_state.fs_scratch[0x14] = 0x10;
        fs.fat_state.fs_scratch[0x15] = 0xF8; // media descriptor
        fs.fat_state.fs_scratch[0x16] = 8; // sectors per FAT
        @memcpy(fs.fat_state.fs_scratch[0x36..0x3E], "FAT16   ");
        fs.fat_state.fs_scratch[510] = 0x55;
        fs.fat_state.fs_scratch[511] = 0xAA;
        var m = mount();
        try std.testing.expectEqual(ut_ok, ex.parse_volume(&m));
    }

    test "the shift guard rejects a volume sized for another medium" {
        reset();
        var vbr: [bps]u8 = @splat(0);
        @memcpy(vbr[3..11], "EXFAT   ");
        vbr[0x6C] = 12; // 4096-byte sectors on a 512-byte medium
        @memcpy(fs.fat_state.fs_scratch[0..bps], &vbr);
        var m = mount();
        try std.testing.expectEqual(ut_err_not_supported, ex.parse_volume(&m));

        vbr[0x6C] = 8; // below the 512-byte floor
        @memcpy(fs.fat_state.fs_scratch[0..bps], &vbr);
        try std.testing.expectEqual(ut_err_not_supported, ex.parse_volume(&m));
    }

    test "the up-case walk marks a table this build embeds" {
        reset();
        var m = mount();
        disk[0][0] = 0x82;
        wr32(&disk[0], 4, ut_upcase.exfat_upcase_checksum());
        disk[0][32] = 0; // end-of-directory
        ex.exfat_upcase_verify(&m);
        try std.testing.expectEqual(@as(u8, 1), m.exfat_upcase_ok);

        disk[0] = @splat(0);
        disk[0][0] = 0x82;
        wr32(&disk[0], 4, 0xDEADBEEF);
        disk[0][32] = 0;
        m.exfat_upcase_ok = 1; // proven wrong again by the walk
        ex.exfat_upcase_verify(&m);
        try std.testing.expectEqual(@as(u8, 0), m.exfat_upcase_ok);
    }

    test "the up-case walk ends at end-of-directory without a table" {
        reset();
        var m = mount();
        disk[0][0] = 0;
        ex.exfat_upcase_verify(&m);
        try std.testing.expectEqual(@as(u8, 0), m.exfat_upcase_ok);

        read_err = 0x202;
        ex.exfat_upcase_verify(&m);
        try std.testing.expectEqual(@as(u8, 0), m.exfat_upcase_ok);
    }

    test "dir_root seeds the root cursor at the root cluster" {
        reset();
        var m = mount();
        var out: c.ExfatDir = undefined;
        ex.exfat_dir_root(&m, &out);
        try std.testing.expectEqual(@as(u32, 2), out.cluster);
        try std.testing.expectEqual(@as(u32, 0), out.contig_end);
        try std.testing.expectEqual(@as(u32, 0), out.self_cluster);
        try std.testing.expectEqual(@as(u32, 0), out.self_index);
    }

    test "dir_from_set reads a no-fat-chain run from the stream entry" {
        reset();
        var m = mount();
        var out: c.ExfatDir = undefined;
        var strm: [32]u8 = @splat(0);
        strm[1] = 0x02; // NoFatChain
        wr32(&strm, 0x14, 7);
        wr64(&strm, 0x18, 1000); // two clusters of 512 bytes
        ex.exfat_dir_from_set(&m, &strm, &out);
        try std.testing.expectEqual(@as(u32, 7), out.cluster);
        try std.testing.expectEqual(@as(u32, 9), out.contig_end);

        strm[1] = 0; // FAT-chained: the extent is unbounded
        ex.exfat_dir_from_set(&m, &strm, &out);
        try std.testing.expectEqual(@as(u32, 0), out.contig_end);
    }

    test "step_cluster walks a contiguous run and stops at its end" {
        reset();
        var m = mount();
        var next: u32 = 0;
        try std.testing.expectEqual(ut_ok, ex.exfat_step_cluster(&m, 7, 9, &next));
        try std.testing.expectEqual(@as(u32, 8), next);
        try std.testing.expectEqual(ut_err_not_found, ex.exfat_step_cluster(&m, 8, 9, &next));

        fat[0] = 3; // cluster 2 -> 3 through the FAT
        try std.testing.expectEqual(ut_ok, ex.exfat_step_cluster(&m, 2, 0, &next));
        try std.testing.expectEqual(@as(u32, 3), next);
        fat[0] = eoc;
        al.fat_cache_reset(); // the real entry layer caches the FAT sector
        try std.testing.expectEqual(ut_err_not_found, ex.exfat_step_cluster(&m, 2, 0, &next));
        fat_read_err = 0x303;
        al.fat_cache_reset();
        try std.testing.expectEqual(@as(u16, 0x303), ex.exfat_step_cluster(&m, 2, 0, &next));
    }

    test "next_entry walks entries and crosses a cluster boundary" {
        reset();
        var m = mount();
        fat[0] = 3; // cluster 2 -> 3
        for (0..per_cluster) |i| disk[0][i * 32] = @intCast(i);
        disk[1][0] = 0xAA; // first entry of cluster 3

        var cur: c.ExfatCursor = .{};
        cur.cluster = 2;
        var e: [32]u8 = undefined;
        for (0..per_cluster) |i| {
            try std.testing.expectEqual(ut_ok, ex.exfat_next_entry(&m, &cur, &e));
            try std.testing.expectEqual(@as(u8, @intCast(i)), e[0]);
        }
        // The step is lazy: the post-increment ends the cluster full, and the
        // crossing happens at the top of the next call.
        try std.testing.expectEqual(@as(u32, per_cluster), cur.entry_in_cluster);
        try std.testing.expectEqual(@as(u32, 2), cur.cluster);
        try std.testing.expectEqual(ut_ok, ex.exfat_next_entry(&m, &cur, &e));
        try std.testing.expectEqual(@as(u8, 0xAA), e[0]);
        try std.testing.expectEqual(@as(u32, 1), cur.entry_in_cluster);
        try std.testing.expectEqual(@as(u32, 3), cur.cluster);
        try std.testing.expectEqual(@as(u32, per_cluster + 1), cur.scanned);

        read_err = 0x202;
        try std.testing.expectEqual(@as(u16, 0x202), ex.exfat_next_entry(&m, &cur, &e));
    }

    test "name matching folds the needle and the on-disk name the same way" {
        reset();
        var m = mount();
        disk[0][0] = 0x85; // File entry
        disk[0][4] = 0x20; // archive attribute
        strEntry(&disk[0], 1, 5, 0, 777, 777);
        nameEntry(&disk[0], 2, "NOTES.TXT");
        disk[0][3 * 32] = 0; // end-of-directory

        const dir: c.ExfatDir = .{ .cluster = 2, .contig_end = 0, .self_cluster = 0, .self_index = 0 };
        var strm: [32]u8 = @splat(0);
        var attr: u8 = 0;
        try std.testing.expectEqual(ut_ok, ex.exfat_find(&m, &dir, "/notes.txt", &strm, &attr));
        try std.testing.expectEqual(@as(u8, 0x20), attr);
        try std.testing.expectEqual(@as(u32, 5), fs.prim.rd32(strm[0x14..].ptr));
        try std.testing.expectEqual(@as(u64, 777), fs.prim.rd64(strm[0x18..].ptr));
    }

    test "a set naming another entry is skipped and the scan continues" {
        reset();
        var m = mount();
        disk[0][0] = 0x85; // first set: a directory named OTHER.TXT
        disk[0][4] = 0x10;
        strEntry(&disk[0], 1, 7, 0, 1, 1);
        nameEntry(&disk[0], 2, "OTHER.TXT");
        disk[0][3 * 32] = 0x85; // second File entry
        disk[0][3 * 32 + 4] = 0x20;
        strEntry(&disk[0], 4, 5, 0, 777, 777);
        nameEntry(&disk[0], 5, "NOTES.TXT");
        disk[0][6 * 32] = 0;

        const dir: c.ExfatDir = .{ .cluster = 2, .contig_end = 0, .self_cluster = 0, .self_index = 0 };
        var strm: [32]u8 = @splat(0);
        var attr: u8 = 0;
        try std.testing.expectEqual(ut_ok, ex.exfat_find(&m, &dir, "notes.txt", &strm, &attr));
        try std.testing.expectEqual(@as(u8, 0x20), attr);
    }

    test "find reports not_found at end-of-directory and on backend errors" {
        reset();
        var m = mount();
        disk[0][0] = 0;
        const dir: c.ExfatDir = .{ .cluster = 2, .contig_end = 0, .self_cluster = 0, .self_index = 0 };
        var strm: [32]u8 = @splat(0);
        var attr: u8 = 0;
        try std.testing.expectEqual(ut_err_not_found, ex.exfat_find(&m, &dir, "x", &strm, &attr));

        disk[0][0] = 0x85;
        disk[0][32] = 0;
        read_err = 0x202;
        try std.testing.expectEqual(@as(u16, 0x202), ex.exfat_find(&m, &dir, "x", &strm, &attr));
    }

    test "a needle past the name cap reads as absent" {
        reset();
        var m = mount();
        const dir: c.ExfatDir = .{ .cluster = 2, .contig_end = 0, .self_cluster = 0, .self_index = 0 };
        var strm: [32]u8 = @splat(0);
        var attr: u8 = 0;
        var long_buf: [66]u8 = @splat('a');
        long_buf[65] = 0;
        const long = long_buf[0..65 :0];
        try std.testing.expectEqual(ut_err_not_found, ex.exfat_find(&m, &dir, long ++ "\x00", &strm, &attr));

        var units: [c.exfat_name_cap]u16 = @splat(0);
        var n: u32 = 0;
        try std.testing.expectEqual(@as(u16, 0xBEEF), ex.exfat_needle_units(&m, long ++ "\x00", &units, &n, 0xBEEF));
    }

    test "name_to_units refuses a non-ASCII name without a verified table" {
        reset();
        var m = mount();
        var units: [c.exfat_name_cap]u16 = @splat(0);
        var n: u32 = 0;
        try std.testing.expectEqual(ut_err_not_supported, ex.exfat_name_to_units(&m, "h\u{e9}llo\x00", &units, &n));
        try std.testing.expectEqual(@as(u32, 0), n);

        m.exfat_upcase_ok = 1;
        try std.testing.expectEqual(ut_ok, ex.exfat_name_to_units(&m, "h\u{e9}llo\x00", &units, &n));
        try std.testing.expectEqual(@as(u32, 5), n);
    }

    test "name_chunk_eq agrees with units past the needle end" {
        reset();
        const needle = needleFor("ab");
        var nm: [32]u8 = @splat(0);
        nm[2] = 'A';
        nm[4] = 'B';
        nm[6] = 'C';
        try std.testing.expectEqual(@as(u8, 1), ex.exfat_name_chunk_eq(&nm, &needle, 0, 2));
        try std.testing.expectEqual(@as(u8, 1), ex.exfat_name_chunk_eq(&nm, &needle, 2, 2)); // padding agrees
        try std.testing.expectEqual(@as(u8, 0), ex.exfat_name_chunk_eq(&nm, &needle, 1, 2)); // B vs A mismatches
    }

    test "the read open rejects a directory" {
        reset();
        var m = mount();
        stageSet(&disk[0], 0, "d", @intCast(c.exfat_attr_directory), 3, 512, 512, 0x02);
        var out: ?*ex.File = null;
        try std.testing.expectEqual(ut_err_invalid_arg, ex.exfat_open(&m, "/d", c.ra8_fs_mode_read, &out));
    }

    test "the read open seeds the handle from the stream entry" {
        reset();
        var m = mount();
        stageSet(&disk[0], 0, "notes.txt", 0x20, 5, 777, 700, 0x02);
        var out: ?*ex.File = null;
        try std.testing.expectEqual(ut_ok, ex.exfat_open(&m, "/notes.txt", c.ra8_fs_mode_read, &out));
        const f = out.?;
        try std.testing.expectEqual(@as(u32, 5), f.first_cluster);
        try std.testing.expectEqual(@as(u32, 5), f.cur_cluster);
        try std.testing.expectEqual(@as(u64, 777), f.size_bytes);
        try std.testing.expectEqual(@as(u64, 700), f.valid_bytes);
        try std.testing.expectEqual(@as(u8, 1), f.no_fat_chain);
        try std.testing.expectEqual(@as(u8, 1), f.in_use);
        try std.testing.expect(!f.dirty);
        try std.testing.expectEqual(@as(u64, 0), f.offset);
        try std.testing.expectEqual(c.ra8_fs_mode_read, f.mode);

        st.filesFill(); // no slot free
        var out2: ?*ex.File = null;
        try std.testing.expectEqual(ut_err_no_mem, ex.exfat_open(&m, "/notes.txt", c.ra8_fs_mode_read, &out2));
    }

    test "the read open propagates lookup failures" {
        reset();
        var m = mount();
        lookup_err = ut_err_not_found;
        var out: ?*ex.File = null;
        try std.testing.expectEqual(ut_err_not_found, ex.exfat_open(&m, "/gone.txt", c.ra8_fs_mode_read, &out));
    }

    test "open routes writing modes to the openw path" {
        reset();
        var m = mount();
        // Real root layout: the system entries lead, the file set follows, and
        // the cluster count covers the run the truncate frees.
        disk[0][0] = 0x81;
        wr32(&disk[0], 0x14, 2);
        disk[0][32] = 0x82;
        wr32(&disk[0], 32 + 4, ut_upcase.exfat_upcase_checksum());
        stageSet(&disk[0], 1, "notes.txt", 0x20, 5, 777, 777, 0x02);
        m.count_of_clusters = 16;
        var out: ?*ex.File = null;
        try std.testing.expectEqual(ut_ok, ex.exfat_open(&m, "/notes.txt", c.ra8_fs_mode_write, &out));
        try std.testing.expectEqual(@as(u32, 0), out.?.first_cluster);
        try std.testing.expectEqual(@as(u64, 0), @as(u64, out.?.size_bytes));
        try std.testing.expectEqual(c.ra8_fs_mode_write, out.?.mode);
    }

    test "the shared string helpers survived the port" {
        reset();
        try std.testing.expectEqual(@as(u32, 9), ex.strlen("notes.txt"));
        try std.testing.expectEqual(@as(u32, 0), ex.strlen(""));
        try std.testing.expectEqual(@as(u8, 'C'), ex.ascii_upper('c'));
        try std.testing.expectEqual(@as(u8, '3'), ex.ascii_upper('3'));
    }

    // Link stubs for the other root units this binary analyzes (never exercised
    // here): the shared root pulls every abi module into every test root.
    var walk_sector: *[512]u8 = fs.fat_bytes.walk_sector[0..512];

    fn path_to_83(path: ?[*:0]const u8, out11: ?[*]u8) u8 {
        _ = path;
        _ = out11;
        return 0;
    }

    fn write_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = .{ ctx, count };
        if (lba >= fat_lba and lba < fat_lba + fat_secs) {
            fatFromSector(@constCast(buf));
            return ut_ok;
        }
        return 0;
    }

    // ---- stand-ins for the five C helpers the open/close port (RA8FW-1092) added;
    // the open/create path is not exercised here, so they only satisfy the linker
    var resolve_err: u16 = 0;

    fn dir_reserve(m: *const c.FsMount, loc: *const c.DirLoc, leaf: [*:0]const u8, plan: *c.DirInsert) u16 {
        _ = m;
        _ = loc;
        _ = leaf;
        _ = plan;
        return 0;
    }

    fn dir_commit(m: *const c.FsMount, plan: *const c.DirInsert, tmpl: [*]const u8, out_lba: *u64, out_off: *u32) u16 {
        _ = m;
        _ = plan;
        _ = tmpl;
        out_lba.* = 0;
        out_off.* = 0;
        return 0;
    }

    fn lfn_alias_basis(leaf: [*]const u16, n: u32, tail: u32, out11: [*]u8) void {
        _ = .{ leaf, n };
        out11[0] = 'A';
        out11[1] = 'L';
        out11[2] = 'R';
        var v = tail;
        var i: usize = 3;
        while (i < 7) : (i += 1) {
            out11[i] = '0' + @as(u8, @intCast(v % 10));
            v /= 10;
        }
        out11[7] = '~';
        out11[8] = 'X';
        out11[9] = 'T';
        out11[10] = '0';
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};

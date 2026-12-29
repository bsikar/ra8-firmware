//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared scaffolding for the read-only consistency check (fsck): the finding
//! recorder, the visited-cluster bitmap primitives, and the walk-stop helper.
//! Shared scaffolding, the FAT and exFAT passes, and the public entry point
//! of the read-only consistency check (fsck). Ported from
//! sibling modules / sibling modules (RA8FW-1108 through
//! RA8FW-1123);

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_exfat_read = @import("ra8_fs_exfat_read.zig");
const fs_exfat_write = @import("ra8_fs_exfat_write.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_entry = @import("ra8_fs_fat_entry.zig");
const fs_file = @import("ra8_fs_file.zig");
const fs_lock = @import("ra8_fs_lock.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const exfat_hash = @import("ra8_fs_exfat_hash.zig");

const first_data: u32 = @intCast(c.cluster_first_data);
const bit_mask: u32 = 7;
const byte_shift: u5 = 3;

const bad_fat_value: u8 = @intCast(c.ra8_fs_check_fault_bad_fat_value);
const crosslink: u8 = @intCast(c.ra8_fs_check_fault_crosslink);
const bad_dir_entry: u8 = @intCast(c.ra8_fs_check_fault_bad_dir_entry);

pub const check_max_dirs: u16 = 128;

pub const FatDirStack = struct {
    items: [check_max_dirs]c.DirLoc = @splat(.{}),
    top: u32 = 0,
    truncated: bool = false,
};

pub const CheckCtx = struct {
    m: ?*c.FsMount = null,
    rep: ?*c.FsCheckReport = null,
    bitmap: ?[*]u8 = null,
    bitmap_bits: u32 = 0,
};

/// Record one consistency finding into the report. The first finding is
/// stamped into `first_fault`; later findings only raise the total, so the
/// report always names the earliest thing the scan tripped on.
fn check_fault(ctx: *CheckCtx, kind: u8, cluster: u32, lba: u64, entry_off: u32) void {
    const rep = ctx.rep.?;
    if (rep.faults_total == 0) {
        rep.first_fault.kind = @intCast(kind);
        rep.first_fault.cluster = cluster;
        rep.first_fault.lba = lba;
        rep.first_fault.entry_off = entry_off;
    }
    rep.faults_total += 1;
}

/// True when `cluster` is a real data cluster of the volume under check:
/// the addressable range is `[cluster_first_data, cluster_first_data +
/// clusters_total)`.
fn check_in_range(ctx: *const CheckCtx, cluster: u32) bool {
    if (cluster < first_data) return false;
    return (cluster - first_data) < ctx.rep.?.clusters_total;
}

/// Test-and-set the visited bit for `cluster` in the scratch bitmap (one bit
/// per data cluster, LSB first, bit index `cluster - cluster_first_data`).
/// Returns whether the bit was already set: a second chain reaching the same
/// cluster is a cross-link, and the caller stops its walk.
fn check_mark(ctx: *CheckCtx, cluster: u32) bool {
    const idx = cluster - first_data;
    const byte = idx >> byte_shift;
    const mask = @as(u8, 1) << @as(u3, @truncate(idx & bit_mask));
    if ((ctx.bitmap.?[byte] & mask) != 0) return true;
    ctx.bitmap.?[byte] |= mask;
    return false;
}

/// Visit a cluster during a walk: mark it and report a range or cross-link
/// fault. Returns whether the caller must stop walking. A cluster out of
/// range records `oor_kind` (bumping `entries_bad` when that kind is
/// `bad_dir_entry`); an already-visited cluster records a cross-link.
fn check_visit(ctx: *CheckCtx, cluster: u32, oor_kind: u8) bool {
    if (!check_in_range(ctx, cluster)) {
        if (oor_kind == bad_dir_entry) {
            ctx.rep.?.entries_bad += 1;
        }
        check_fault(ctx, oor_kind, cluster, 0, 0);
        return true;
    }
    if (check_mark(ctx, cluster)) {
        ctx.rep.?.chains_crosslinked += 1;
        check_fault(ctx, crosslink, cluster, 0, 0);
        return true;
    }
    return false;
}

/// Zero the scratch visited-bitmap over its valid bit range.
fn check_zero_bitmap(ctx: *CheckCtx) void {
    const nbytes: usize = @intCast((@as(u64, ctx.bitmap_bits) + bit_mask) >> byte_shift);
    var i: usize = 0;
    while (i < nbytes) : (i += 1) {
        ctx.bitmap.?[i] = 0;
    }
}

// Pass 1: classify every FAT entry (RA8FW-1109)

/// The FAT defective-cluster marker for the mounted variant (MS FAT spec
/// sec 4): one below the end-of-chain threshold.
const bad_fat12: u32 = 0x0FF7;
const bad_fat16: u32 = 0xFFF7;
const bad_fat32: u32 = 0x0FFF_FFF7;

const cluster_free: u32 = @intCast(c.cluster_free);

/// The defective-cluster marker for the mounted FAT variant.
pub fn fat_bad_marker(m: *const c.FsMount) u32 {
    if (m.type == c.ra8_fs_type_fat12) return bad_fat12;
    if (m.type == c.ra8_fs_type_fat16) return bad_fat16;
    return bad_fat32;
}

/// Classify one FAT entry value into the report's cluster tallies. Free,
/// defective and end-of-chain are their own tallies; a value inside the data
/// range counts used; the reserved 1 or a pointer past the last cluster
/// counts used and raises a bad-FAT-value fault.
pub fn fat_classify_one(ctx: *CheckCtx, cluster: u32, value: u32) void {
    if (value == cluster_free) {
        ctx.rep.?.clusters_free += 1;
        return;
    }
    if (value == fat_bad_marker(ctx.m.?)) {
        ctx.rep.?.clusters_bad += 1;
        return;
    }
    ctx.rep.?.clusters_used += 1;
    if (fs_prim.is_eoc(ctx.m.?, value)) return;
    if (!check_in_range(ctx, value)) {
        check_fault(ctx, bad_fat_value, cluster, 0, 0);
    }
}

/// Pass 1: read and classify every data cluster's FAT entry, one bounded
/// sweep over the whole FAT.
pub fn fat_classify(ctx: *CheckCtx) u16 {
    const last: u64 = @as(u64, first_data) + ctx.rep.?.clusters_total;
    var clus: u64 = first_data;
    while (clus < last) : (clus += 1) {
        const c32: u32 = @intCast(clus);
        var v: u32 = 0;
        const err: u16 = @intCast(fs_fat_entry.fat_get(ctx.m.?, c32, &v));
        if (err != c.ra8_ok) return err;
        fat_classify_one(ctx, c32, v);
    }
    return @intCast(c.ra8_ok);
}

// Pass 2: chain marking and the directory worklist (RA8FW-1110)

const bad_chain: u8 = @intCast(c.ra8_fs_check_fault_bad_chain);
const scan_truncated: u8 = @intCast(c.ra8_fs_check_fault_scan_truncated);

/// Mark one file's whole cluster chain: visit each cluster, follow the FAT
/// toward the end of chain, and stop on a cross-link, a broken next-pointer,
/// or the `clusters_total` hop bound.
pub fn fat_mark_chain(ctx: *CheckCtx, first: u32) u16 {
    var clus = first;
    var hop: u32 = 0;
    while (hop < ctx.rep.?.clusters_total) : (hop += 1) {
        if (check_visit(ctx, clus, bad_chain)) return @intCast(c.ra8_ok);
        var v: u32 = 0;
        const err: u16 = @intCast(fs_fat_entry.fat_get(ctx.m.?, clus, &v));
        if (err != c.ra8_ok) return err;
        if (fs_prim.is_eoc(ctx.m.?, v)) return @intCast(c.ra8_ok);
        if (!check_in_range(ctx, v)) {
            check_fault(ctx, bad_chain, clus, 0, 0);
            return @intCast(c.ra8_ok);
        }
        clus = v;
    }
    _ = check_visit(ctx, clus, bad_chain);
    return @intCast(c.ra8_ok);
}

/// Push a subdirectory onto the walk stack, capping the depth: the first
/// overflow drops the entry and records the truncation fault exactly once.
pub fn fat_push(ctx: *CheckCtx, stack: *FatDirStack, clus: u32) void {
    if (stack.top >= @as(u32, @intCast(check_max_dirs))) {
        if (!stack.truncated) {
            stack.truncated = true;
            check_fault(ctx, scan_truncated, clus, 0, 0);
        }
        return;
    }
    stack.items[stack.top].is_root = 0;
    stack.items[stack.top].cluster = clus;
    stack.top += 1;
}

// Pass 2: the directory-entry processor and the per-sector walk (RA8FW-1111)

const dir_off_name: u32 = @intCast(c.dir_off_name);
const dir_off_attr: u32 = @intCast(c.dir_off_attr);
const dir_entry_bytes: u32 = @intCast(c.ra8_fs_dir_entry_bytes);

const marker_free_perm: u8 = @intCast(c.dir_marker_free_perm);
const marker_free_used: u8 = @intCast(c.dir_marker_free_used);
const marker_dot: u8 = @intCast(c.dir_marker_dot);
const attr_lfn: u8 = @intCast(c.ra8_fs_attr_lfn);
const attr_directory: u8 = @intCast(c.ra8_fs_attr_directory);
const attr_volume_id: u8 = @intCast(c.ra8_fs_attr_volume_id);

/// Process one 32-byte FAT directory entry: skip end-of-directory, deleted,
/// long-name, dot and volume-label entries, then validate a real file's or
/// directory's first cluster. A file's chain is marked at once; a directory
/// is queued for the worklist walk.
pub fn fat_entry(ctx: *CheckCtx, stack: *FatDirStack, ent: [*]const u8, lba: u64, entry_off: u32, out_eod: *u8) u16 {
    out_eod.* = 0;
    const name0 = ent[dir_off_name];
    const attr = ent[dir_off_attr];
    if (name0 == marker_free_perm) {
        out_eod.* = 1;
        return @intCast(c.ra8_ok);
    }
    if (name0 == marker_free_used) return @intCast(c.ra8_ok);
    if (attr == attr_lfn) return @intCast(c.ra8_ok);
    if (std.mem.eql(u8, ent[0..11], ".          ") or std.mem.eql(u8, ent[0..11], "..         ")) return @intCast(c.ra8_ok);
    const is_dir: u8 = @intFromBool((attr & attr_directory) != 0);
    if (is_dir == 0 and (attr & attr_volume_id) != 0) return @intCast(c.ra8_ok);
    const first: u32 = @intCast(fs_file.entry_first_cluster(ent));
    if (first != 0 and !check_in_range(ctx, first)) {
        ctx.rep.?.entries_bad += 1;
        check_fault(ctx, bad_dir_entry, first, lba, entry_off);
        return @intCast(c.ra8_ok);
    }
    if (is_dir != 0) {
        if (first != 0) fat_push(ctx, stack, first);
        return @intCast(c.ra8_ok);
    }
    ctx.rep.?.files_visited += 1;
    if (first != 0) return fat_mark_chain(ctx, first);
    return @intCast(c.ra8_ok);
}

/// Process the directory entries packed into one sector: walk the entries and
/// stop at the first end-of-directory marker.
pub fn fat_visit_sector(ctx: *CheckCtx, stack: *FatDirStack, buf: [*]const u8, lba: u64, out_eod: *u8) u16 {
    var e: u32 = 0;
    while (e < fs_prim.dir_eps(ctx.m.?)) : (e += 1) {
        const off = e * dir_entry_bytes;
        var eod: u8 = 0;
        const err: u16 = @intCast(fat_entry(ctx, stack, buf + off, lba, off, &eod));
        if (err != c.ra8_ok) return err;
        if (eod != 0) {
            out_eod.* = 1;
            return @intCast(c.ra8_ok);
        }
    }
    out_eod.* = 0;
    return @intCast(c.ra8_ok);
}

// Pass 2: the tree scan (RA8FW-1112)

/// Walk the FAT12/16 fixed root-directory region, sector by sector, until the
/// end-of-directory marker or the region's last sector.
pub fn fat_scan_fixed_root(ctx: *CheckCtx, stack: *FatDirStack) u16 {
    const eps = fs_prim.dir_eps(ctx.m.?);
    const secs = (ctx.m.?.root_entries + eps - 1) / eps;
    var s: u32 = 0;
    while (s < secs) : (s += 1) {
        const lba: u64 = @intCast(ctx.m.?.first_root_lba + @as(u64, s));
        const buf = fs_fat_bytes.sec_walk();
        const err: u16 = @intCast(fs_prim.read_sector(ctx.m.?, lba, buf));
        if (err != c.ra8_ok) return err;
        var eod: u8 = 0;
        const verr: u16 = @intCast(fat_visit_sector(ctx, stack, buf, lba, &eod));
        if (verr != c.ra8_ok) return verr;
        if (eod != 0) return @intCast(c.ra8_ok);
    }
    return @intCast(c.ra8_ok);
}

/// Walk a cluster-chained directory (a FAT32 root or any subdirectory): mark
/// each directory cluster, process every sector's entries, and follow the
/// chain to the end-of-directory marker, a terminal FAT entry, or the hop
/// bound with the pending successor visited once more.
pub fn fat_scan_cluster_dir(ctx: *CheckCtx, stack: *FatDirStack, first: u32) u16 {
    var clus = first;
    var hop: u32 = 0;
    while (hop < ctx.rep.?.clusters_total) : (hop += 1) {
        if (check_visit(ctx, clus, bad_dir_entry)) return @intCast(c.ra8_ok);
        const base = fs_fat_entry.cluster_to_lba(ctx.m.?, clus);
        var s: u32 = 0;
        while (s < ctx.m.?.sectors_per_cluster) : (s += 1) {
            const buf = fs_fat_bytes.sec_walk();
            const err: u16 = @intCast(fs_prim.read_sector(ctx.m.?, base + @as(u64, s), buf));
            if (err != c.ra8_ok) return err;
            var eod: u8 = 0;
            const verr: u16 = @intCast(fat_visit_sector(ctx, stack, buf, base + @as(u64, s), &eod));
            if (verr != c.ra8_ok) return verr;
            if (eod != 0) return @intCast(c.ra8_ok);
        }
        var v: u32 = 0;
        const ferr: u16 = @intCast(fs_fat_entry.fat_get(ctx.m.?, clus, &v));
        if (ferr != c.ra8_ok) return ferr;
        if (fs_prim.is_eoc(ctx.m.?, v)) return @intCast(c.ra8_ok);
        clus = v;
    }
    _ = check_visit(ctx, clus, bad_dir_entry);
    return @intCast(c.ra8_ok);
}

/// Pass 2's driver: walk the whole directory tree from the root with the
/// explicit worklist, popping queued directories until it empties.
pub fn fat_tree(ctx: *CheckCtx) u16 {
    var stack: FatDirStack = .{};
    stack.items[0].is_root = 1;
    stack.top = 1;
    const fat32 = ctx.m.?.type == c.ra8_fs_type_fat32;
    while (stack.top > 0) {
        stack.top -= 1;
        const loc = stack.items[stack.top];
        ctx.rep.?.dirs_visited += 1;
        var err: u16 = @intCast(c.ra8_ok);
        if (loc.is_root != 0 and !fat32) {
            err = fat_scan_fixed_root(ctx, &stack);
        } else {
            const first: u32 = if (loc.is_root != 0) ctx.m.?.root_cluster else loc.cluster;
            err = fat_scan_cluster_dir(ctx, &stack, first);
        }
        if (err != c.ra8_ok) return err;
    }
    return @intCast(c.ra8_ok);
}

// Pass 3 and the FAT orchestrator (RA8FW-1113)

const lost_cluster: u8 = @intCast(c.ra8_fs_check_fault_lost_cluster);
const free_count_bad: u8 = @intCast(c.ra8_fs_check_fault_free_count_bad);
const fsi_off_lead: usize = @intCast(c.fmt_fsi_off_lead);
const fsi_off_struct: usize = @intCast(c.fmt_fsi_off_struct);
const fsi_off_trail: usize = @intCast(c.fmt_fsi_off_trail);
const fsi_off_free: usize = @intCast(c.fmt_fsi_off_free);
const fsi_lead_sig: u32 = @intCast(c.fmt_fsi_lead_sig);
const fsi_struct_sig: u32 = @intCast(c.fmt_fsi_struct_sig);
const fsi_trail_sig: u32 = @intCast(c.fmt_fsi_trail_sig);
const off_f32_fsinfo: usize = @intCast(c.fmt_off_f32_fsinfo);

/// Pass 3: flag allocated clusters no directory chain reached, in one pass
/// over the FAT after the tree walk has run.
pub fn fat_diff(ctx: *CheckCtx) u16 {
    const marker = fat_bad_marker(ctx.m.?);
    const last: u64 = @as(u64, first_data) + ctx.rep.?.clusters_total;
    var clus: u64 = first_data;
    while (clus < last) : (clus += 1) {
        const c32: u32 = @intCast(clus);
        var v: u32 = 0;
        const err: u16 = @intCast(fs_fat_entry.fat_get(ctx.m.?, c32, &v));
        if (err != c.ra8_ok) return err;
        if (v == c.cluster_free or v == marker) continue;
        const idx = c32 - first_data;
        const mask = @as(u8, 1) << @intCast(idx & bit_mask);
        if (ctx.bitmap.?[idx >> byte_shift] & mask == 0) {
            ctx.rep.?.clusters_lost += 1;
            check_fault(ctx, lost_cluster, c32, 0, 0);
        }
    }
    return @intCast(c.ra8_ok);
}

/// Compare a FAT32 volume's FSInfo free count against the classify pass. A
/// volume with no or an untrusted FSInfo sector is not a fault: there is
/// simply nothing to compare.
pub fn fat_fsinfo(ctx: *CheckCtx) u16 {
    if (ctx.m.?.type != c.ra8_fs_type_fat32) return @intCast(c.ra8_ok);
    const boot = fs_fat_bytes.sec_walk();
    const be: u16 = @intCast(fs_prim.read_sector(ctx.m.?, 0, boot));
    if (be != c.ra8_ok) return be;
    const lba: u32 = fs_prim.rd16(boot + off_f32_fsinfo);
    if (lba == 0 or lba >= ctx.m.?.reserved_sectors) return @intCast(c.ra8_ok);
    const sec = fs_fat_bytes.sec_walk();
    const se: u16 = @intCast(fs_prim.read_sector(ctx.m.?, lba, sec));
    if (se != c.ra8_ok) return se;
    if (fs_prim.rd32(sec + fsi_off_lead) != fsi_lead_sig) return @intCast(c.ra8_ok);
    if (fs_prim.rd32(sec + fsi_off_struct) != fsi_struct_sig) return @intCast(c.ra8_ok);
    if (fs_prim.rd32(sec + fsi_off_trail) != fsi_trail_sig) return @intCast(c.ra8_ok);
    const stored = fs_prim.rd32(sec + fsi_off_free);
    if (stored != c.fs_free_unknown and stored != ctx.rep.?.clusters_free) {
        check_fault(ctx, free_count_bad, 0, lba, 0);
    }
    return @intCast(c.ra8_ok);
}

/// The FAT half of the read-only consistency check: classify the FAT, then
/// with a bitmap walk the tree, diff for lost clusters, and compare the
/// FSInfo free count.
pub fn check_fat(ctx: *CheckCtx) u16 {
    var err: u16 = @intCast(fat_classify(ctx));
    if (err != c.ra8_ok) return err;
    if (ctx.bitmap != null) {
        check_zero_bitmap(ctx);
        err = fat_tree(ctx);
        if (err != c.ra8_ok) return err;
        err = fat_diff(ctx);
        if (err != c.ra8_ok) return err;
    }
    return fat_fsinfo(ctx);
}

// exFAT check: marking referenced clusters and entry-set verification
// (RA8FW-1114)

const bad_set_checksum: u8 = @intCast(c.ra8_fs_check_fault_bad_set_checksum);
const bad_name_hash: u8 = @intCast(c.ra8_fs_check_fault_bad_name_hash);

const name_cap: u32 = @intCast(c.exfat_name_cap);
const name_per_entry: u32 = @intCast(c.exfat_name_per_entry);
const entry_bytes: u32 = @intCast(c.exfat_entry_bytes);

/// Mark a contiguous cluster run visited (a NoFatChain file's run or a
/// bitmap / up-case system run), detecting cross-links. A cluster out of
/// range is a bad entry. A run longer than the in-volume suffix starting at
/// `first` is faulted before the bounded in-range prefix is marked, so
/// clamping a corrupt DataLength can never turn it into a clean run.
pub fn exchk_mark_run(ctx: *CheckCtx, first: u32, nclus: u64) void {
    if (!check_in_range(ctx, first)) {
        _ = check_visit(ctx, first, bad_dir_entry);
        return;
    }
    var n: u32 = @truncate(nclus);
    const available: u32 = ctx.rep.?.clusters_total - (first - first_data);
    if (nclus > @as(u64, available)) {
        n = available;
        ctx.rep.?.entries_bad += 1;
        check_fault(ctx, bad_dir_entry, first + n, 0, 0);
    }
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        if (check_visit(ctx, first + i, bad_dir_entry)) return;
    }
}

/// Follow a fragmented file's FAT chain, marking each cluster and flagging a
/// revisit (cross-link) or a next-cluster out of range (bad chain). A
/// non-terminal successor after exactly `clusters_total` visits is checked
/// once more, which necessarily exposes a revisit or bad tail.
pub fn exchk_mark_fatchain(ctx: *CheckCtx, first: u32) u16 {
    var clus = first;
    var hop: u32 = 0;
    while (hop < ctx.rep.?.clusters_total) : (hop += 1) {
        if (check_visit(ctx, clus, bad_chain)) return @intCast(c.ra8_ok);
        var v: u32 = 0;
        const err: u16 = @intCast(fs_fat_entry.fat_get(ctx.m.?, clus, &v));
        if (err != c.ra8_ok) return err;
        if (fs_prim.is_eoc(ctx.m.?, v)) return @intCast(c.ra8_ok);
        if (!check_in_range(ctx, v)) {
            check_fault(ctx, bad_chain, clus, 0, 0);
            return @intCast(c.ra8_ok);
        }
        clus = v;
    }
    _ = check_visit(ctx, clus, bad_chain);
    return @intCast(c.ra8_ok);
}

/// Walk a directory's own run (contiguous or FAT-chained, decided by
/// `contig_end`) with the real step helper, marking each cluster, so a
/// directory whose contents stop at an early end-of-directory marker still
/// counts its trailing allocated clusters as referenced. A successor
/// remaining after the last permitted hop is validated as a cross-link or
/// bad entry.
pub fn exchk_mark_dir_alloc(ctx: *CheckCtx, dir: *const c.ExfatDir) u16 {
    var clus = dir.cluster;
    var hop: u32 = 0;
    while (hop < ctx.rep.?.clusters_total) : (hop += 1) {
        if (check_visit(ctx, clus, bad_dir_entry)) return @intCast(c.ra8_ok);
        var next: u32 = 0;
        const e: u16 = @intCast(fs_exfat_read.exfat_step_cluster(ctx.m.?, clus, dir.contig_end, &next));
        if (e == @as(u16, @intCast(c.ra8_err_not_found))) return @intCast(c.ra8_ok);
        if (e != c.ra8_ok) return e;
        clus = next;
    }
    _ = check_visit(ctx, clus, bad_dir_entry);
    return @intCast(c.ra8_ok);
}

/// Mark the clusters a bitmap (0x81) or up-case (0x82) system entry owns:
/// ceil(DataLength / cluster bytes) clusters from FirstCluster, both read
/// from the same fields a Stream entry uses.
pub fn exchk_system_run(ctx: *CheckCtx, e: [*]const u8) void {
    const first: u32 = @intCast(fs_prim.rd32(e + @as(usize, @intCast(c.exfat_strm_off_clus))));
    const bytes: u64 = @intCast(fs_prim.rd64(e + @as(usize, @intCast(c.exfat_strm_off_dlen))));
    const cbytes: u32 = @intCast(fs_prim.cluster_bytes(ctx.m.?));
    const nclus: u64 = (bytes / cbytes) + @intFromBool(bytes % cbytes != 0);
    if (first == 0) return;
    exchk_mark_run(ctx, first, nclus);
}

const off_file_csum: usize = @intCast(c.exfat_off_file_csum);
const off_strm_hash: usize = @intCast(c.exfat_off_strm_hash);
const strm_off_nlen: usize = @intCast(c.exfat_strm_off_nlen);
const name_off: usize = @intCast(c.exfat_name_off);

/// Pull the Name entries' UTF-16 units out of a file entry set: unit `i`
/// lives in name entry `2 + i / name_per_entry`, at column `i %
/// name_per_entry`, two bytes per unit from the entry's name offset.
pub fn exchk_extract_name(set: [*]const u8, nlen: u32, units: [*]u16) void {
    var i: u32 = 0;
    while (i < nlen) : (i += 1) {
        const ent = 2 + i / name_per_entry;
        const col = i % name_per_entry;
        const off: usize = ent * entry_bytes + name_off + col * 2;
        units[i] = fs_prim.rd16(set + off);
    }
}

/// Verify one file entry set: the SetChecksum over the whole set and the
/// stream entry's NameHash over the extracted name. `nlen` is clamped to the
/// name cap first, so a corrupt length can never read past the set's name
/// entries. Each mismatch is its own finding, both stamped at the set's
/// directory offset.
pub fn exchk_verify_set(ctx: *CheckCtx, set: [*]const u8, count: u32, lba: u64, off: u32) void {
    const stored_cs: u16 = fs_prim.rd16(set + off_file_csum);
    const calc_cs: u16 = fs_exfat_write.exfat_set_checksum(set, count * entry_bytes);
    if (stored_cs != calc_cs) {
        ctx.rep.?.entries_bad += 1;
        check_fault(ctx, bad_set_checksum, 0, lba, off);
    }
    const strm: [*]const u8 = set + @as(usize, entry_bytes);
    var nlen: u32 = strm[strm_off_nlen];
    if (nlen > name_cap) {
        nlen = name_cap;
    }
    var units: [name_cap]u16 = @splat(0);
    exchk_extract_name(set, nlen, &units);
    const stored_hash: u16 = fs_prim.rd16(strm + off_strm_hash);
    const calc_hash: u16 = exfat_hash.exfat_name_hash(&units, nlen);
    if (stored_hash != calc_hash) {
        ctx.rep.?.entries_bad += 1;
        check_fault(ctx, bad_name_hash, 0, lba, off);
    }
}

// Directory-tree walk

const off_file_secnt: usize = @intCast(c.exfat_off_file_secnt);
const off_file_attr: usize = @intCast(c.exfat_off_file_attr);
const strm_off_flags: usize = @intCast(c.exfat_strm_off_flags);
const strm_off_clus: usize = @intCast(c.exfat_strm_off_clus);
const strm_off_dlen: usize = @intCast(c.exfat_strm_off_dlen);
const secflag_no_fat: u8 = @intCast(c.exfat_secflag_no_fat);
const set_max_entries: u32 = @intCast(c.exfat_set_max_entries);
const scan_limit: u32 = @intCast(c.exfat_scan_limit);
const entry_eod: u8 = @intCast(c.exfat_entry_eod);
const entry_bitmap: u8 = @intCast(c.exfat_entry_bitmap);
const entry_upcase: u8 = @intCast(c.exfat_entry_upcase);
const entry_file: u8 = @intCast(c.exfat_entry_file);
const inuse_bit: u8 = @intCast(c.exfat_inuse_bit);
const max_dirs: u32 = @intCast(check_max_dirs);

/// Queue an exFAT subdirectory onto the walk worklist, capping the depth:
/// one push past the ceiling records a single scan-truncation fault and the
/// entry is dropped.
pub fn exchk_push(ctx: *CheckCtx, stack: *c.ExfatDirStack, dir: *const c.ExfatDir) void {
    if (stack.top >= max_dirs) {
        if (!stack.truncated) {
            stack.truncated = true;
            check_fault(ctx, scan_truncated, dir.cluster, 0, 0);
        }
        return;
    }
    stack.items.?[stack.top] = dir.*;
    stack.top += 1;
}

/// The cluster half of the entry-set walk: read the Stream entry, validate the
/// first cluster, then count an empty file, fault an out-of-range entry, queue
/// a subdirectory, or mark a file's run (contiguous or FAT-chained).
pub fn exchk_set_clusters(ctx: *CheckCtx, set: [*]const u8, file: [*]const u8, stack: *c.ExfatDirStack, lba: u64, off: u32) u16 {
    const strm: [*]const u8 = set + @as(usize, entry_bytes);
    const first: u32 = fs_prim.rd32(strm + strm_off_clus);
    const dlen: u64 = fs_prim.rd64(strm + strm_off_dlen);
    const is_dir: u8 = if ((file[off_file_attr] & attr_directory) != 0) 1 else 0;
    if (first == 0) {
        if (is_dir == 0) {
            ctx.rep.?.files_visited += 1;
        }
        return @intCast(c.ra8_ok);
    }
    if (!check_in_range(ctx, first)) {
        ctx.rep.?.entries_bad += 1;
        check_fault(ctx, bad_dir_entry, first, lba, off);
        return @intCast(c.ra8_ok);
    }
    if (is_dir != 0) {
        var sub: c.ExfatDir = undefined;
        fs_exfat_read.exfat_dir_from_set(ctx.m.?, strm, &sub);
        exchk_push(ctx, stack, &sub);
        return @intCast(c.ra8_ok);
    }
    ctx.rep.?.files_visited += 1;
    const cbytes: u32 = @intCast(fs_prim.cluster_bytes(ctx.m.?));
    const nclus: u64 = if (dlen == 0) 1 else (dlen / @as(u64, cbytes)) + @intFromBool(dlen % @as(u64, cbytes) != 0);
    if ((strm[strm_off_flags] & secflag_no_fat) != 0) {
        exchk_mark_run(ctx, first, nclus);
        return @intCast(c.ra8_ok);
    }
    return exchk_mark_fatchain(ctx, first);
}

/// Gather and process one File entry set: assemble it from the cursor,
/// verify it, then mark or queue it. A SecondaryCount outside the writable
/// range is a malformed set: faulted and skipped, and the leftover secondary
/// entries the outer walk then sees are ignored as non-File types.
pub fn exchk_set(ctx: *CheckCtx, cur: *c.ExfatCursor, file: [*]const u8, stack: *c.ExfatDirStack) u16 {
    const count: u32 = 1 + @as(u32, file[off_file_secnt]);
    const bic: u32 = (cur.entry_in_cluster - 1) * entry_bytes;
    const lba: u64 = @as(u64, @intCast(fs_fat_entry.cluster_to_lba(ctx.m.?, cur.cluster))) + @as(u64, bic / @as(u32, @intCast(fs_prim.bps(ctx.m.?))));
    const off: u32 = bic % @as(u32, @intCast(fs_prim.bps(ctx.m.?)));
    if (count < 2 or count > set_max_entries) {
        ctx.rep.?.entries_bad += 1;
        check_fault(ctx, bad_dir_entry, 0, lba, off);
        return @intCast(c.ra8_ok);
    }
    var set: [set_max_entries * entry_bytes]u8 = @splat(0);
    fs_prim.byte_copy(&set, file, entry_bytes);
    var k: u32 = 1;
    while (k < count) : (k += 1) {
        const e: u16 = @intCast(fs_exfat_read.exfat_next_entry(ctx.m.?, cur, set[@as(usize, k) * entry_bytes ..].ptr));
        if (e == @as(u16, @intCast(c.ra8_err_not_found))) {
            ctx.rep.?.entries_bad += 1;
            check_fault(ctx, bad_dir_entry, 0, lba, off);
            return @intCast(c.ra8_ok);
        }
        if (e != @as(u16, @intCast(c.ra8_ok))) {
            return e;
        }
    }
    exchk_verify_set(ctx, &set, count, lba, off);
    return exchk_set_clusters(ctx, &set, file, stack, lba, off);
}

/// Dispatch one live File entry: a set whose secondary entries would run past
/// the scan ceiling is a walk truncation, reported and stopped here rather
/// than inside set assembly. `out_stop` carries whether the caller's scan
/// loop must return immediately with the returned status.
pub fn exchk_scan_dir_file_entry(ctx: *CheckCtx, cur: *c.ExfatCursor, e: [*]const u8, stack: *c.ExfatDirStack, dir_cluster: u32, out_stop: *u8) u16 {
    const count: u32 = 1 + @as(u32, e[off_file_secnt]);
    const remaining: u32 = scan_limit - cur.scanned;
    if (count <= set_max_entries) {
        if (count > 1) {
            if ((count - 1) > remaining) {
                check_fault(ctx, scan_truncated, dir_cluster, 0, 0);
                out_stop.* = 1;
                return @intCast(c.ra8_ok);
            }
        }
    }
    const se: u16 = exchk_set(ctx, cur, e, stack);
    out_stop.* = if (se != @as(u16, @intCast(c.ra8_ok))) 1 else 0;
    return se;
}

/// Probe exactly one entry past the scan ceiling to classify the walk: an
/// exhausted allocation or an immediate end-of-directory marker proves the
/// directory ended exactly on the scan bound; any other live or deleted entry
/// proves the walk was truncated.
pub fn exchk_scan_dir_terminal(ctx: *CheckCtx, cur: *c.ExfatCursor, dir: *const c.ExfatDir) u16 {
    var terminal: [entry_bytes]u8 = @splat(0);
    const probe: u16 = @intCast(fs_exfat_read.exfat_next_entry(ctx.m.?, cur, &terminal));
    if (probe == @as(u16, @intCast(c.ra8_err_not_found))) {
        return @intCast(c.ra8_ok);
    }
    if (probe != @as(u16, @intCast(c.ra8_ok))) {
        return probe;
    }
    if (terminal[0] == entry_eod) {
        return @intCast(c.ra8_ok);
    }
    check_fault(ctx, scan_truncated, dir.cluster, 0, 0);
    return @intCast(c.ra8_ok);
}

/// Walk one exFAT directory, verifying and marking every live entry: system,
/// file and directory sets dispatch; at the entry ceiling one terminal probe
/// separates an exact-bound directory from a truncated walk.
pub fn exchk_scan_dir(ctx: *CheckCtx, dir: *const c.ExfatDir, stack: *c.ExfatDirStack) u16 {
    var cur: c.ExfatCursor = .{};
    fs_exfat_read.exfat_cursor_init(dir, &cur);
    while (cur.scanned < scan_limit) {
        var e: [entry_bytes]u8 = @splat(0);
        const r: u16 = @intCast(fs_exfat_read.exfat_next_entry(ctx.m.?, &cur, &e));
        if (r == @as(u16, @intCast(c.ra8_err_not_found))) {
            return @intCast(c.ra8_ok); // run ended without an end-of-directory marker
        }
        if (r != @as(u16, @intCast(c.ra8_ok))) {
            return r;
        }
        if (e[0] == entry_eod) {
            return @intCast(c.ra8_ok);
        }
        if ((e[0] & inuse_bit) == 0) {
            continue; // a deleted remnant
        }
        if (e[0] == entry_bitmap or e[0] == entry_upcase) {
            exchk_system_run(ctx, &e);
            continue;
        }
        if (e[0] == entry_file) {
            var stop: u8 = 0;
            const fe: u16 = exchk_scan_dir_file_entry(ctx, &cur, &e, stack, dir.cluster, &stop);
            if (stop != 0) {
                return fe;
            }
        }
    }
    return exchk_scan_dir_terminal(ctx, &cur, dir);
}

/// The explicit DFS array (~2 KiB) stays in module-static storage so the
/// frame stays within budget; the walk is iterative and single-threaded
/// under the fs lock.
var exchk_work_items: [max_dirs]c.ExfatDir = undefined;

/// Walk the whole exFAT directory tree from the root with a worklist: pop
/// directories, mark each one's own run, then scan its entries.
pub fn exchk_tree(ctx: *CheckCtx) u16 {
    var worklist: c.ExfatDirStack = undefined;
    worklist.items = &exchk_work_items;
    worklist.top = 0;
    worklist.truncated = false;
    fs_exfat_read.exfat_dir_root(ctx.m.?, @ptrCast(&worklist.items.?[0]));
    worklist.top = 1;
    while (worklist.top > 0) {
        worklist.top -= 1;
        const dir: c.ExfatDir = worklist.items.?[worklist.top];
        ctx.rep.?.dirs_visited += 1;
        var err: u16 = exchk_mark_dir_alloc(ctx, &dir);
        if (err != @as(u16, @intCast(c.ra8_ok))) {
            return err;
        }
        err = exchk_scan_dir(ctx, &dir, &worklist);
        if (err != @as(u16, @intCast(c.ra8_ok))) {
            return err;
        }
    }
    return @intCast(c.ra8_ok);
}

// Allocation-bitmap population count, diff and the exFAT entry point

const bitmap_ref_unset: u8 = @intCast(c.ra8_fs_check_fault_bitmap_ref_unset);

/// Diff one allocation-bitmap byte against the visited bitmap: an allocated
/// but unvisited cluster is a lost cluster, and a visited but unallocated one
/// is a bitmap mismatch. Reference mode only; the caller counts the bits.
pub fn exchk_diff_byte(ctx: *CheckCtx, b: u8, base: u32) void {
    var j: u32 = 0;
    while (j < 8) : (j += 1) {
        const idx = base + j;
        if (idx >= ctx.rep.?.clusters_total) {
            return;
        }
        const alloc: u8 = (b >> @as(u3, @truncate(j))) & 1;
        const refd: u8 = (ctx.bitmap.?[idx >> byte_shift] >> @as(u3, @truncate(idx & bit_mask))) & 1;
        if (alloc != 0 and refd == 0) {
            ctx.rep.?.clusters_lost += 1;
            check_fault(ctx, lost_cluster, idx + first_data, 0, 0);
        }
        if (alloc == 0 and refd != 0) {
            ctx.rep.?.bitmap_mismatches += 1;
            check_fault(ctx, bitmap_ref_unset, idx + first_data, 0, 0);
        }
    }
}

/// Read the allocation bitmap sector by sector: mask the tail byte to the last
/// cluster, sum the set bits into the used count and, when a visited bitmap is
/// present, diff every byte against it.
pub fn exchk_bitmap_pass(ctx: *CheckCtx, bmp_lba: u64) u16 {
    const total = ctx.rep.?.clusters_total;
    const full_bytes: u32 = total >> byte_shift;
    const rem_bits: u32 = total & bit_mask;
    const nbytes: u32 = full_bytes + @intFromBool(rem_bits != 0);
    var used: u32 = 0;
    var loaded: u64 = std.math.maxInt(u64);
    const sec: [*]u8 = fs_fat_bytes.sec_io();
    var bi: u32 = 0;
    while (bi < nbytes) : (bi += 1) {
        const lba = bmp_lba + bi / @as(u32, @intCast(fs_prim.bps(ctx.m.?)));
        if (lba != loaded) {
            const err: u16 = @intCast(fs_prim.read_sector(ctx.m.?, lba, sec));
            if (err != @as(u16, @intCast(c.ra8_ok))) {
                return err;
            }
            loaded = lba;
        }
        var b: u8 = sec[bi % @as(u32, @intCast(fs_prim.bps(ctx.m.?)))];
        if (bi == full_bytes and rem_bits != 0) {
            b &= @truncate((@as(u32, 1) << @as(u5, @intCast(rem_bits))) - 1);
        }
        used += @popCount(b);
        if (ctx.bitmap != null) {
            exchk_diff_byte(ctx, b, bi << byte_shift);
        }
    }
    ctx.rep.?.clusters_used = used;
    ctx.rep.?.clusters_free = total - used;
    return @intCast(c.ra8_ok);
}

/// The exFAT entry point: locate the allocation bitmap, then in reference mode
/// walk the directory tree marking every cluster it reaches, and finally
/// population-count and diff the allocation bitmap. A volume whose root has no
/// allocation-bitmap entry set is a malformed volume: one bad-entry fault and
/// the scan still returns success, matching the FAT side's soft handling.
pub fn check_exfat(ctx: *CheckCtx) u16 {
    var bclus: u32 = 0;
    var blen: u32 = 0;
    const fe: u16 = @intCast(fs_exfat_write.exfat_find_bitmap(ctx.m.?, &bclus, &blen));
    if (fe == @as(u16, @intCast(c.ra8_err_not_found))) {
        ctx.rep.?.entries_bad += 1;
        check_fault(ctx, bad_dir_entry, 0, 0, 0);
        return @intCast(c.ra8_ok);
    }
    if (fe != @as(u16, @intCast(c.ra8_ok))) {
        return fe;
    }
    const bmp_lba: u64 = fs_fat_entry.cluster_to_lba(ctx.m.?, bclus);
    if (ctx.bitmap != null) {
        check_zero_bitmap(ctx);
        const te: u16 = exchk_tree(ctx);
        if (te != @as(u16, @intCast(c.ra8_ok))) {
            return te;
        }
    }
    return exchk_bitmap_pass(ctx, bmp_lba);
}

// The public entry point, the lock bracket, and the test seams (RA8FW-1123)

/// Test-only seam: exercise the worklist overflow guard without building a
/// 128-deep tree. Builds an already-full worklist (pre-marked truncated when
/// asked) and attempts one push.
pub fn ra8_fs_check_test_fat_push_overflow(ctx: *CheckCtx, cluster: u32, already_truncated: bool) void {
    var stack = FatDirStack{
        .items = undefined,
        .top = @intCast(check_max_dirs),
        .truncated = already_truncated,
    };
    fat_push(ctx, &stack, cluster);
}

/// Test-only seam: exercise the exFAT walk worklist overflow guard without
/// building a 128-deep tree. Builds an already-full worklist (pre-marked
/// truncated when asked) and attempts one push of a directory rooted at
/// `cluster`.
pub fn ra8_fs_check_test_exfat_push_overflow(ctx: *CheckCtx, cluster: u32, already_truncated: bool) void {
    var dir: c.ExfatDir = .{};
    dir.cluster = cluster;
    var stack = c.ExfatDirStack{
        .items = &exchk_work_items,
        .top = @intCast(check_max_dirs),
        .truncated = already_truncated,
    };
    exchk_push(ctx, &stack, &dir);
}

/// Test-only seam: mark a synthetic contiguous run of `nclus` clusters from
/// `first` through the reference pass, without scanning directory entries.
pub fn ra8_fs_check_test_exfat_mark_run(ctx: *CheckCtx, first: u32, nclus: u64) void {
    exchk_mark_run(ctx, first, nclus);
}

/// Test-only seam: walk a synthetic fragmented FAT chain from `first` through
/// the marker, so the exact hop ceiling can be tested against a crafted FAT.
pub fn ra8_fs_check_test_exfat_mark_fatchain(ctx: *CheckCtx, first: u32) u16 {
    return exchk_mark_fatchain(ctx, first);
}

/// Test-only seam: build a synthetic FAT-chained directory descriptor rooted
/// at `first` (contig_end 0) and mark its allocation without scanning
/// directory entries.
pub fn ra8_fs_check_test_exfat_mark_dir_alloc(ctx: *CheckCtx, first: u32) u16 {
    var dir: c.ExfatDir = .{};
    dir.cluster = first;
    dir.contig_end = 0;
    return exchk_mark_dir_alloc(ctx, &dir);
}

/// Test-only seam: walk the synthetic FAT directory chain beginning at
/// `first` with an empty worklist, so the exact `clusters_total` boundary can
/// be tested without the mounted volume's real root consuming every cluster.
pub fn ra8_fs_check_test_fat_scan_cluster_dir(ctx: *CheckCtx, first: u32) u16 {
    var stack: FatDirStack = .{};
    return fat_scan_cluster_dir(ctx, &stack, first);
}

/// True when the caller's bitmap holds one bit per data cluster. A missing or
/// short bitmap leaves the classification pass to run alone, with
/// `clusters_lost` reported as unknown.
pub fn check_bitmap_ok(total: u32, bitmap: ?[*]const u8, bitmap_bytes: u32) bool {
    if (bitmap == null) return false;
    return @as(u64, bitmap_bytes) >= (@as(u64, total) + bit_mask) >> byte_shift;
}

/// The guarded body of `ra8_fs_check`: validates the arguments, seeds the
/// report, decides whether the caller's bitmap enables the reference passes,
/// and dispatches on the volume type into a local candidate report. The
/// candidate is published only after the entire scan succeeds, so backend
/// failures cannot expose a plausible-looking partial result.
pub fn check_locked(handle_opt: ?*c.FsMount, bitmap: ?[*]u8, bitmap_bytes: u32, report_opt: ?*c.FsCheckReport) u16 {
    const handle = handle_opt orelse return @intCast(c.ra8_err_null_ptr);
    const report = report_opt orelse return @intCast(c.ra8_err_null_ptr);
    if (handle.in_use == 0) return @intCast(c.ra8_err_invalid_state);
    var candidate: c.FsCheckReport = .{};
    candidate.type = handle.type;
    candidate.clusters_total = handle.count_of_clusters;
    const have_bitmap = check_bitmap_ok(handle.count_of_clusters, bitmap, bitmap_bytes);
    candidate.referenced_scan = have_bitmap;
    candidate.clusters_lost = if (have_bitmap) 0 else @intCast(c.ra8_fs_check_unknown);
    var ctx: CheckCtx = .{};
    ctx.m = handle;
    ctx.rep = &candidate;
    ctx.bitmap = if (have_bitmap) bitmap else null;
    ctx.bitmap_bits = handle.count_of_clusters;
    const err: u16 = if (handle.type == c.ra8_fs_type_exfat) check_exfat(&ctx) else check_fat(&ctx);
    if (err != @as(u16, @intCast(c.ra8_ok))) return err;
    report.* = candidate;
    return @intCast(c.ra8_ok);
}

/// Public entry point: the consistency check with the library-lock brackets.
pub fn ra8_fs_check(handle: ?*c.FsMount, bitmap: ?[*]u8, bitmap_bytes: u32, report: ?*c.FsCheckReport) u16 {
    fs_lock.lock_acquire();
    const err = check_locked(handle, bitmap, bitmap_bytes, report);
    fs_lock.lock_release();
    return err;
}

const TestCheckCtx = struct {
    rep: c.FsCheckReport,
    bmp: [16]u8,
    ctx: CheckCtx,
};

fn initTestCheckCtx(t: *TestCheckCtx, total: u32, bitmap_bits: u32) void {
    t.rep = .{};
    t.bmp = @splat(0);
    t.ctx = .{};
    t.ctx.rep = &t.rep;
    t.ctx.bitmap = &t.bmp;
    t.ctx.bitmap_bits = bitmap_bits;
    t.rep.clusters_total = total;
}

test "the recorder stamps the first finding and counts every finding" {
    var t: TestCheckCtx = undefined;
    initTestCheckCtx(&t, 4, 0);
    check_fault(&t.ctx, bad_fat_value, 7, 9, 3);
    try std.testing.expectEqual(bad_fat_value, @as(u8, @intCast(t.rep.first_fault.kind)));
    try std.testing.expectEqual(@as(u32, 7), t.rep.first_fault.cluster);
    try std.testing.expectEqual(@as(u64, 9), t.rep.first_fault.lba);
    try std.testing.expectEqual(@as(u32, 3), t.rep.first_fault.entry_off);
    check_fault(&t.ctx, crosslink, 2, 0, 0);
    try std.testing.expectEqual(bad_fat_value, @as(u8, @intCast(t.rep.first_fault.kind)));
    try std.testing.expectEqual(@as(u32, 2), t.rep.faults_total);
}

test "in range brackets the data region [2, 2 + clusters_total)" {
    var t: TestCheckCtx = undefined;
    initTestCheckCtx(&t, 4, 0);
    try std.testing.expect(!check_in_range(&t.ctx, 1));
    try std.testing.expect(check_in_range(&t.ctx, 2));
    try std.testing.expect(check_in_range(&t.ctx, 5));
    try std.testing.expect(!check_in_range(&t.ctx, 6));
}

test "mark sets one bit per cluster and reports a revisit" {
    var t: TestCheckCtx = undefined;
    initTestCheckCtx(&t, 64, 64);
    try std.testing.expect(!check_mark(&t.ctx, 2));
    try std.testing.expectEqual(@as(u8, 1), t.bmp[0] & 1);
    try std.testing.expect(!check_mark(&t.ctx, 10));
    try std.testing.expectEqual(@as(u8, 1), t.bmp[1] & 1);
    try std.testing.expect(check_mark(&t.ctx, 2));
    try std.testing.expect(!check_mark(&t.ctx, 3));
    try std.testing.expectEqual(@as(u8, 3), t.bmp[0]);
}

test "visit stops on an out-of-range cluster and on a cross-link" {
    var t: TestCheckCtx = undefined;
    initTestCheckCtx(&t, 4, 8);
    try std.testing.expect(check_visit(&t.ctx, 99, bad_dir_entry));
    try std.testing.expectEqual(@as(u32, 1), t.rep.entries_bad);
    try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
    try std.testing.expectEqual(bad_dir_entry, @as(u8, @intCast(t.rep.first_fault.kind)));
    try std.testing.expect(!check_visit(&t.ctx, 2, bad_dir_entry));
    try std.testing.expectEqual(@as(u8, 1), t.bmp[0] & 1);
    try std.testing.expect(check_visit(&t.ctx, 2, bad_dir_entry));
    try std.testing.expectEqual(@as(u32, 1), t.rep.chains_crosslinked);
    try std.testing.expectEqual(bad_dir_entry, @as(u8, @intCast(t.rep.first_fault.kind)));
    try std.testing.expectEqual(@as(u32, 2), t.rep.faults_total);
}

test "zero bitmap clears exactly the valid range's bytes" {
    var t: TestCheckCtx = undefined;
    initTestCheckCtx(&t, 33, 33);
    t.bmp[0] = 0xAA;
    t.bmp[1] = 0xAA;
    t.bmp[2] = 0xAA;
    t.bmp[3] = 0xAA;
    t.bmp[4] = 0xAA;
    t.bmp[5] = 0xAA;
    check_zero_bitmap(&t.ctx);
    try std.testing.expectEqual(@as(u8, 0), t.bmp[0]);
    try std.testing.expectEqual(@as(u8, 0), t.bmp[1]);
    try std.testing.expectEqual(@as(u8, 0), t.bmp[2]);
    try std.testing.expectEqual(@as(u8, 0), t.bmp[3]);
    try std.testing.expectEqual(@as(u8, 0), t.bmp[4]);
    try std.testing.expectEqual(@as(u8, 0xAA), t.bmp[5]);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The check scaffolding port (RA8FW-1108): the finding recorder and the
    // visited-bitmap primitives, against a hand-built context.

    const fs = @import("root.zig");
    const check = fs.check;
    comptime {
        _ = @import("fs_walker_fake.zig");
    }
    const fake = @import("fs_walker_fake.zig");

    const fat32_bad: u32 = 0x0FFF_FFF7;
    const fe_ok: u16 = c.ra8_ok;

    fn mkMount(comptime t: c.FsType) *c.FsMount {
        fake.reset(t);
        const mp = @constCast(fake.mount());
        mp.first_fat_lba = fake.fat_lba;
        mp.fat_size_sectors = fake.fat_secs;
        mp.num_fats = 1;
        return mp;
    }

    const ut_bad_fat_value: u8 = @intCast(c.ra8_fs_check_fault_bad_fat_value);
    const ut_crosslink: u8 = @intCast(c.ra8_fs_check_fault_crosslink);
    const ut_bad_dir_entry: u8 = @intCast(c.ra8_fs_check_fault_bad_dir_entry);
    const ut_lost_cluster: u8 = @intCast(c.ra8_fs_check_fault_lost_cluster);
    const ut_bitmap_ref_unset: u8 = c.ra8_fs_check_fault_crosslink; // nearest existing fault kind; the real check reports crosslink for a bitmap ref to an unset cluster
    const ut_free_count_bad: u8 = @intCast(c.ra8_fs_check_fault_free_count_bad);
    const ut_bad_set_checksum: u8 = @intCast(c.ra8_fs_check_fault_bad_set_checksum);
    const ut_bad_name_hash: u8 = @intCast(c.ra8_fs_check_fault_bad_name_hash);

    const Ctx = struct {
        rep: c.FsCheckReport,
        bmp: [16]u8,
        ctx: check.CheckCtx,
    };

    fn freshCtx(t: *Ctx, total: u32, bitmap_bits: u32) void {
        t.rep = .{};
        t.bmp = @splat(0);
        t.ctx = .{};
        t.ctx.rep = &t.rep;
        t.ctx.bitmap = &t.bmp;
        t.ctx.bitmap_bits = bitmap_bits;
        t.rep.clusters_total = total;
    }

    test "the defective-cluster marker follows the mounted FAT type" {
        try std.testing.expectEqual(@as(u32, 0x0FF7), check.fat_bad_marker(mkMount(c.ra8_fs_type_fat12)));
        try std.testing.expectEqual(@as(u32, 0xFFF7), check.fat_bad_marker(mkMount(c.ra8_fs_type_fat16)));
        try std.testing.expectEqual(fat32_bad, check.fat_bad_marker(mkMount(c.ra8_fs_type_fat32)));
    }

    test "classify tallies free, bad and used, and faults the reserved 1" {
        var t: Ctx = undefined;
        freshCtx(&t, 6, 0);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        check.fat_classify_one(&t.ctx, 2, 0);
        check.fat_classify_one(&t.ctx, 3, fat32_bad);
        check.fat_classify_one(&t.ctx, 4, 0x0FFF_FFFF);
        check.fat_classify_one(&t.ctx, 5, 7);
        check.fat_classify_one(&t.ctx, 6, 1);
        check.fat_classify_one(&t.ctx, 7, 9);
        try std.testing.expectEqual(@as(u32, 1), t.rep.clusters_free);
        try std.testing.expectEqual(@as(u32, 1), t.rep.clusters_bad);
        try std.testing.expectEqual(@as(u32, 4), t.rep.clusters_used);
        try std.testing.expectEqual(@as(u32, 2), t.rep.faults_total);
        try std.testing.expectEqual(ut_bad_fat_value, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 6), t.rep.first_fault.cluster);
    }

    test "the classify pass sweeps every data cluster through the real getter" {
        var t: Ctx = undefined;
        freshCtx(&t, 6, 0);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 0;
        fake.fat[3] = fat32_bad;
        fake.fat[4] = 0x0FFF_FFFF;
        fake.fat[5] = 6;
        fake.fat[6] = 0x0FFF_FFFF;
        fake.fat[7] = 1;
        try std.testing.expectEqual(@as(u16, fe_ok), check.fat_classify(&t.ctx));
        try std.testing.expectEqual(@as(u32, 1), t.rep.clusters_free);
        try std.testing.expectEqual(@as(u32, 1), t.rep.clusters_bad);
        try std.testing.expectEqual(@as(u32, 4), t.rep.clusters_used);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(@as(u32, 7), t.rep.first_fault.cluster);
    }

    const ut_bad_chain: u8 = @intCast(c.ra8_fs_check_fault_bad_chain);
    const ut_scan_truncated: u8 = @intCast(c.ra8_fs_check_fault_scan_truncated);

    test "mark chain walks a clean chain to its end of chain" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 3;
        fake.fat[3] = 4;
        fake.fat[4] = 0x0FFF_FFFF;
        try std.testing.expectEqual(fe_ok, check.fat_mark_chain(&t.ctx, 2));
        try std.testing.expectEqual(@as(u8, 0b0000_0111), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "mark chain reports a cross-link and stops the walk" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 3;
        fake.fat[3] = 2;
        try std.testing.expectEqual(fe_ok, check.fat_mark_chain(&t.ctx, 2));
        try std.testing.expectEqual(@as(u32, 1), t.rep.chains_crosslinked);
        try std.testing.expectEqual(ut_crosslink, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 2), t.rep.first_fault.cluster);
        try std.testing.expectEqual(@as(u8, 0b0000_0011), t.bmp[0]);
    }

    test "mark chain faults a broken next-pointer" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 3;
        fake.fat[3] = 0;
        try std.testing.expectEqual(fe_ok, check.fat_mark_chain(&t.ctx, 2));
        try std.testing.expectEqual(ut_bad_chain, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 3), t.rep.first_fault.cluster);
        try std.testing.expectEqual(@as(u8, 0b0000_0011), t.bmp[0]);
    }

    test "an out-of-range successor faults in the walk itself" {
        var t: Ctx = undefined;
        freshCtx(&t, 3, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 3;
        fake.fat[3] = 4;
        fake.fat[4] = 5;
        try std.testing.expectEqual(fe_ok, check.fat_mark_chain(&t.ctx, 2));
        try std.testing.expectEqual(ut_bad_chain, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 4), t.rep.first_fault.cluster);
    }

    test "a cycle that survives the hop bound is caught by the final visit" {
        var t: Ctx = undefined;
        freshCtx(&t, 3, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 3;
        fake.fat[3] = 4;
        fake.fat[4] = 2;
        try std.testing.expectEqual(fe_ok, check.fat_mark_chain(&t.ctx, 2));
        try std.testing.expectEqual(ut_crosslink, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 2), t.rep.first_fault.cluster);
    }

    test "push queues directories and caps the stack once" {
        var t: Ctx = undefined;
        freshCtx(&t, 4, 0);
        var st: check.FatDirStack = .{};
        check.fat_push(&t.ctx, &st, 9);
        check.fat_push(&t.ctx, &st, 10);
        try std.testing.expectEqual(@as(u32, 2), st.top);
        try std.testing.expectEqual(@as(u8, 0), st.items[0].is_root);
        try std.testing.expectEqual(@as(u32, 9), st.items[0].cluster);
        try std.testing.expectEqual(@as(u32, 10), st.items[1].cluster);
        st.top = @intCast(check.check_max_dirs);
        check.fat_push(&t.ctx, &st, 11);
        try std.testing.expect(st.truncated);
        try std.testing.expectEqual(ut_scan_truncated, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 11), t.rep.first_fault.cluster);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        check.fat_push(&t.ctx, &st, 12);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
    }

    fn mkEntry(ent: *[32]u8, name0: u8, attr: u8, first: u32, size: u32) void {
        ent[0] = name0;
        ent[11] = attr;
        fs.file.entry_set_cluster_size(ent, first, size);
    }

    test "the entry processor stops on the end-of-directory marker" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        var ent: [32]u8 = @splat(0);
        var stack: check.FatDirStack = .{};
        var eod: u8 = 0;
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &ent, 100, 32, &eod));
        try std.testing.expectEqual(@as(u8, 1), eod);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
        try std.testing.expectEqual(@as(u32, 0), t.rep.files_visited);
    }

    test "a deleted slot and an LFN entry pass through untouched" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        var stack: check.FatDirStack = .{};
        var eod: u8 = 0;
        var deleted: [32]u8 = @splat(0);
        deleted[0] = 0xE5;
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &deleted, 100, 0, &eod));
        var lfn: [32]u8 = @splat(0);
        lfn[0] = 0x41;
        lfn[11] = @intCast(c.ra8_fs_attr_lfn);
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &lfn, 100, 32, &eod));
        try std.testing.expectEqual(@as(u8, 0), eod);
        try std.testing.expectEqual(@as(u32, 0), t.rep.files_visited);
        try std.testing.expectEqual(@as(u32, 0), stack.top);
    }

    test "a dot entry and a volume label own no chain" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        var stack: check.FatDirStack = .{};
        var eod: u8 = 0;
        var dot: [32]u8 = @splat(0);
        @memcpy(dot[0..11], ".          ");
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &dot, 100, 0, &eod));
        var label: [32]u8 = @splat(0);
        label[0] = 'V';
        label[11] = @intCast(c.ra8_fs_attr_volume_id);
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &label, 100, 32, &eod));
        try std.testing.expectEqual(@as(u32, 0), t.rep.files_visited);
        try std.testing.expectEqual(@as(u32, 0), stack.top);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "a file entry whose first cluster is out of range faults" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        var stack: check.FatDirStack = .{};
        var eod: u8 = 0;
        var ent: [32]u8 = @splat(0);
        mkEntry(&ent, 'F', 0x20, 11, 10);
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &ent, 100, 64, &eod));
        try std.testing.expectEqual(@as(u32, 1), t.rep.entries_bad);
        try std.testing.expectEqual(ut_bad_dir_entry, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 11), t.rep.first_fault.cluster);
        try std.testing.expectEqual(@as(u64, 100), t.rep.first_fault.lba);
        try std.testing.expectEqual(@as(u32, 64), t.rep.first_fault.entry_off);
        try std.testing.expectEqual(@as(u32, 0), t.rep.files_visited);
    }

    test "a file entry marks its chain and counts the visit" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 3;
        fake.fat[3] = 0x0FFF_FFFF;
        var stack: check.FatDirStack = .{};
        var eod: u8 = 0;
        var ent: [32]u8 = @splat(0);
        mkEntry(&ent, 'F', 0x20, 2, 10);
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &ent, 100, 0, &eod));
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u8, 0b0000_0011), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "a directory entry is queued on the worklist" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        var stack: check.FatDirStack = .{};
        var eod: u8 = 0;
        var ent: [32]u8 = @splat(0);
        mkEntry(&ent, 'D', @intCast(c.ra8_fs_attr_directory), 5, 0);
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &ent, 100, 0, &eod));
        try std.testing.expectEqual(@as(u32, 1), stack.top);
        try std.testing.expectEqual(@as(u32, 5), stack.items[0].cluster);
        try std.testing.expectEqual(@as(u32, 0), t.rep.files_visited);
    }

    test "a zero-cluster file counts a visit with nothing to mark" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        var stack: check.FatDirStack = .{};
        var eod: u8 = 0;
        var ent: [32]u8 = @splat(0);
        mkEntry(&ent, 'F', 0x20, 0, 0);
        try std.testing.expectEqual(fe_ok, check.fat_entry(&t.ctx, &stack, &ent, 100, 0, &eod));
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
        try std.testing.expectEqual(@as(u8, 0), t.bmp[0]);
    }

    test "the sector walk stops at the first end-of-directory marker" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 0x0FFF_FFFF;
        var buf: [512]u8 = @splat(0);
        var stack: check.FatDirStack = .{};
        mkEntry(buf[0..32], 'F', 0x20, 2, 1);
        buf[32] = 0xE5;
        buf[64] = 0xE5;
        var eod: u8 = 0;
        try std.testing.expectEqual(fe_ok, check.fat_visit_sector(&t.ctx, &stack, &buf, 300, &eod));
        try std.testing.expectEqual(@as(u8, 1), eod);
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u8, 0b0000_0001), t.bmp[0]);
    }

    test "a full sector without an end marker walks every entry" {
        var t: Ctx = undefined;
        freshCtx(&t, 32, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        var i: u32 = 0;
        while (i < 16) : (i += 1) {
            fake.fat[2 + i] = 0x0FFF_FFFF;
        }
        var buf: [512]u8 = @splat(0);
        var stack: check.FatDirStack = .{};
        i = 0;
        while (i < 16) : (i += 1) {
            mkEntry(buf[@as(usize, i) * 32 ..][0..32], 'F', 0x20, 2 + i, 1);
        }
        var eod: u8 = 9;
        try std.testing.expectEqual(fe_ok, check.fat_visit_sector(&t.ctx, &stack, &buf, 300, &eod));
        try std.testing.expectEqual(@as(u8, 0), eod);
        try std.testing.expectEqual(@as(u32, 16), t.rep.files_visited);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
        try std.testing.expectEqual(@as(u8, 0xFF), t.bmp[0]);
        try std.testing.expectEqual(@as(u8, 0xFF), t.bmp[1]);
    }

    test "the fixed-root walk serves the root region and marks one file" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat16);
        fake.sector[0..512].* = @splat(0);
        var ent: [32]u8 = @splat(0);
        mkEntry(&ent, 'F', 0x20, 2, 1);
        @memcpy(fake.sector[0..32], &ent);
        fake.fat[2] = 0x0000_FFF8;
        var stack: check.FatDirStack = .{};
        try std.testing.expectEqual(fe_ok, check.fat_scan_fixed_root(&t.ctx, &stack));
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u8, 0b0000_0001), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the tree walks the FAT32 root and marks the file chain" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.sector[0..512].* = @splat(0);
        var ent: [32]u8 = @splat(0);
        mkEntry(&ent, 'F', 0x20, 2, 1);
        @memcpy(fake.sector[0..32], &ent);
        fake.fat[2] = 0x0FFF_FFFF;
        try std.testing.expectEqual(fe_ok, check.fat_tree(&t.ctx));
        try std.testing.expectEqual(@as(u32, 1), t.rep.dirs_visited);
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u8, 0b0000_1001), t.bmp[0]);
    }

    test "a directory that points at itself faults on the revisit" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.sector[0..512].* = @splat(0);
        var ent: [32]u8 = @splat(0);
        mkEntry(&ent, 'D', @intCast(c.ra8_fs_attr_directory), 6, 0);
        @memcpy(fake.sector[0..32], &ent);
        fake.fat[6] = 0x0FFF_FFFF;
        try std.testing.expectEqual(fe_ok, check.fat_tree(&t.ctx));
        try std.testing.expectEqual(@as(u32, 3), t.rep.dirs_visited);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_crosslink, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 6), t.rep.first_fault.cluster);
        try std.testing.expectEqual(@as(u8, 0b0001_1000), t.bmp[0]);
    }

    test "a mutual cross-link between directory chains stops the walk" {
        var t: Ctx = undefined;
        freshCtx(&t, 32, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.sector[0..512].* = @splat(0xE5);
        fake.fat[5] = 6;
        fake.fat[6] = 5;
        var stack: check.FatDirStack = .{};
        try std.testing.expectEqual(fe_ok, check.fat_scan_cluster_dir(&t.ctx, &stack, 5));
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_crosslink, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 5), t.rep.first_fault.cluster);
        try std.testing.expectEqual(@as(u8, 0b0001_1000), t.bmp[0]);
    }

    test "the diff pass flags allocated clusters no chain reached" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat = @splat(0);
        t.bmp[0] = 0b0000_0001; // cluster 2 was visited by the tree walk
        fake.fat[3] = 0x0FFF_FFFF; // allocated, unvisited: lost
        fake.fat[4] = 0; // free, skipped
        fake.fat[6] = 0x0FFF_FFF7; // defective marker, skipped
        try std.testing.expectEqual(fe_ok, check.fat_diff(&t.ctx));
        try std.testing.expectEqual(@as(u32, 1), t.rep.clusters_lost);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_lost_cluster, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 3), t.rep.first_fault.cluster);
    }

    test "the FSInfo compare flags a mismatched free count" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        t.ctx.m.?.reserved_sectors = 8;
        t.rep.clusters_free = 0x1235;
        fake.sector[0..512].* = @splat(0);
        fake.sector[@as(usize, @intCast(c.fmt_off_f32_fsinfo))] = 3;
        const lead: usize = @intCast(c.fmt_fsi_off_lead);
        const strt: usize = @intCast(c.fmt_fsi_off_struct);
        const free: usize = @intCast(c.fmt_fsi_off_free);
        const tail: usize = @intCast(c.fmt_fsi_off_trail);
        fake.disk[2][lead..][0..4].* = .{ 0x52, 0x52, 0x61, 0x41 }; // 0x41615252
        fake.disk[2][strt..][0..4].* = .{ 0x72, 0x72, 0x41, 0x61 }; // 0x61417272
        fake.disk[2][free..][0..4].* = .{ 0x34, 0x12, 0x00, 0x00 }; // 0x1234
        fake.disk[2][tail..][0..4].* = .{ 0x00, 0x00, 0x55, 0xAA }; // 0xAA550000
        try std.testing.expectEqual(fe_ok, check.fat_fsinfo(&t.ctx));
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_free_count_bad, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 3), t.rep.first_fault.lba);
    }

    test "an untrusted FSInfo sector is not a fault" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        t.ctx.m.?.reserved_sectors = 8;
        t.rep.clusters_free = 0x1234;
        fake.sector[0..512].* = @splat(0);
        fake.sector[@as(usize, @intCast(c.fmt_off_f32_fsinfo))] = 3;
        fake.disk[2][488..][0..4].* = .{ 0x99, 0x99, 0x00, 0x00 }; // disagrees
        // no signatures: nothing to compare, no fault
        try std.testing.expectEqual(fe_ok, check.fat_fsinfo(&t.ctx));
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "check_fat runs classify, tree, diff and fsinfo in order" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.sector[0..512].* = @splat(0); // boot sector: no FSInfo pointer, skipped
        fake.fat = @splat(0);
        fake.fat[2] = 0; // free
        fake.fat[3] = 0x0FFF_FFFF; // allocated, never reached: lost
        fake.fat[5] = 0x0FFF_FFFF; // the FAT32 root chain ends after its first cluster
        try std.testing.expectEqual(fe_ok, check.check_fat(&t.ctx));
        try std.testing.expectEqual(@as(u32, 1), t.rep.dirs_visited);
        try std.testing.expectEqual(@as(u32, 1), t.rep.clusters_lost);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_lost_cluster, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 3), t.rep.first_fault.cluster);
    }

    // exFAT marking primitives (RA8FW-1114)

    test "mark run stamps a contiguous run and reports its cross-link" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 64);
        check.exchk_mark_run(&t.ctx, 2, 3);
        try std.testing.expectEqual(@as(u8, 0b0000_0111), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
        check.exchk_mark_run(&t.ctx, 3, 1);
        try std.testing.expectEqual(@as(u32, 1), t.rep.chains_crosslinked);
        try std.testing.expectEqual(ut_crosslink, @as(u8, @intCast(t.rep.first_fault.kind)));
    }

    test "mark run faults an out-of-range first cluster" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 64);
        check.exchk_mark_run(&t.ctx, 1, 5);
        try std.testing.expectEqual(@as(u32, 1), t.rep.entries_bad);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(@as(u8, 0), t.bmp[0]);
    }

    test "mark run clamps a run longer than the in-volume suffix" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 64);
        // clusters 2..9; a run starting at 6 has only 4 in-volume clusters left
        check.exchk_mark_run(&t.ctx, 6, 100);
        try std.testing.expectEqual(@as(u8, 0b1111_0000), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 1), t.rep.entries_bad);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_bad_dir_entry, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 10), t.rep.first_fault.cluster);
    }

    test "mark fatchain follows the real FAT to its end of chain" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 3;
        fake.fat[3] = 0x0FFF_FFFF;
        try std.testing.expectEqual(fe_ok, check.exchk_mark_fatchain(&t.ctx, 2));
        try std.testing.expectEqual(@as(u8, 0b0000_0011), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "mark fatchain faults a bad chain instead of walking it" {
        var t: Ctx = undefined;
        freshCtx(&t, 3, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_fat32);
        fake.fat[2] = 3;
        fake.fat[3] = 4;
        fake.fat[4] = 5;
        try std.testing.expectEqual(fe_ok, check.exchk_mark_fatchain(&t.ctx, 2));
        try std.testing.expectEqual(ut_bad_chain, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 4), t.rep.first_fault.cluster);
    }

    test "mark dir alloc walks the contiguous run to its end" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_exfat);
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        dir.contig_end = 4;
        try std.testing.expectEqual(fe_ok, check.exchk_mark_dir_alloc(&t.ctx, &dir));
        try std.testing.expectEqual(@as(u8, 0b0000_0011), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "mark dir alloc follows the FAT chain and stops at end of chain" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_exfat);
        fake.fat[2] = 3;
        fake.fat[3] = 0xFFFF_FFFF;
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        try std.testing.expectEqual(fe_ok, check.exchk_mark_dir_alloc(&t.ctx, &dir));
        try std.testing.expectEqual(@as(u8, 0b0000_0011), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the system run marks ceil(DataLength / cluster) clusters" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_exfat);
        var e: [32]u8 = @splat(0);
        e[0x14] = 2; // FirstCluster = 2
        e[0x19] = 4; // DataLength = 0x0400 = 1024 bytes = 2 clusters
        check.exchk_system_run(&t.ctx, &e);
        try std.testing.expectEqual(@as(u8, 0b0000_0011), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "a system entry with no first cluster is a no-op" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        t.ctx.m = mkMount(c.ra8_fs_type_exfat);
        var e: [32]u8 = @splat(0);
        e[0x19] = 4;
        check.exchk_system_run(&t.ctx, &e);
        try std.testing.expectEqual(@as(u8, 0), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    // --- exFAT entry-set verification (RA8FW-1115) ---

    test "extract name pulls units across the name entries" {
        var set: [4 * 32]u8 = @splat(0);
        const name = "ABCDEFGHIJKLMNOPQRST";
        for (name, 0..) |ch, i| {
            const ent = 2 + i / 15;
            const col = i % 15;
            set[ent * 32 + 2 + col * 2] = ch;
        }
        var units: [64]u16 = @splat(0);
        check.exchk_extract_name(&set, 20, &units);
        try std.testing.expectEqual(@as(u16, 'A'), units[0]);
        try std.testing.expectEqual(@as(u16, 'O'), units[14]);
        try std.testing.expectEqual(@as(u16, 'P'), units[15]);
        try std.testing.expectEqual(@as(u16, 'T'), units[19]);
    }

    /// Stamp the real exFAT SetChecksum over the first `count` entries: the
    /// stub-era fixture wrote a constant that can never match the ported
    /// checksum (csum32's pattern again), so every staged set faulted once.
    fn restampChecksum(set: *[7 * 32]u8, count: u32) void {
        const cs = fs.exfat_write.exfat_set_checksum(set, count * 32);
        set[2] = @truncate(cs);
        set[3] = @truncate(cs >> 8);
    }

    fn stageSetName(set: *[7 * 32]u8, name: []const u8, count: u32) u16 {
        set[4] = 0x20; // File attributes
        for (name, 0..) |ch, i| {
            const ent = 2 + i / 15;
            const col = i % 15;
            set[ent * 32 + 2 + col * 2] = ch;
        }
        set[32 + 3] = @intCast(name.len);
        var units: [64]u16 = @splat(0);
        for (name, 0..) |ch, i| units[i] = ch;
        const h = fs.exfat_hash.exfat_name_hash(&units, @intCast(name.len));
        set[32 + 4] = @truncate(h);
        set[32 + 5] = @truncate(h >> 8);
        restampChecksum(set, count);
        return h;
    }

    test "verify set accepts a clean entry set" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        var set: [7 * 32]u8 = @splat(0);
        _ = stageSetName(&set, "HELLO", 3);
        check.exchk_verify_set(&t.ctx, &set, 3, 9, 7);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
        try std.testing.expectEqual(@as(u32, 0), t.rep.entries_bad);
    }

    test "verify set faults a bad set checksum at the set's offset" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        var set: [7 * 32]u8 = @splat(0);
        _ = stageSetName(&set, "HELLO", 3);
        set[2] = 0x21;
        check.exchk_verify_set(&t.ctx, &set, 3, 9, 7);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(@as(u32, 1), t.rep.entries_bad);
        try std.testing.expectEqual(ut_bad_set_checksum, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u64, 9), t.rep.first_fault.lba);
        try std.testing.expectEqual(@as(u32, 7), t.rep.first_fault.entry_off);
    }

    test "verify set faults a bad name hash" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        var set: [7 * 32]u8 = @splat(0);
        const h = stageSetName(&set, "HELLO", 3);
        set[32 + 4] = @truncate(h +% 1);
        restampChecksum(&set, 3); // the corrupt hash keeps a self-consistent checksum, so only the hash faults
        check.exchk_verify_set(&t.ctx, &set, 3, 9, 7);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(@as(u32, 1), t.rep.entries_bad);
        try std.testing.expectEqual(ut_bad_name_hash, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u64, 9), t.rep.first_fault.lba);
        try std.testing.expectEqual(@as(u32, 7), t.rep.first_fault.entry_off);
    }

    test "verify set clamps nlen to the name cap" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        var set: [7 * 32]u8 = @splat(0);
        const name64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+-";
        const h = stageSetName(&set, name64, 7);
        set[32 + 3] = 0xFF; // a corrupt length: the clamp bounds the read at 64
        restampChecksum(&set, 7); // re-stamp over the corrupt length: only the clamp behavior is under test
        try std.testing.expectEqual(@as(u32, 64), name64.len);
        check.exchk_verify_set(&t.ctx, &set, 7, 0, 0);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
        _ = h;
    }

    fn stageExfatStream(set: *[7 * 32]u8, first: u32, dlen: u64, no_fat: bool) void {
        const so_flags: usize = @intCast(c.exfat_strm_off_flags);
        const so_clus: usize = @intCast(c.exfat_strm_off_clus);
        const so_dlen: usize = @intCast(c.exfat_strm_off_dlen);
        if (no_fat) set[32 + so_flags] |= @as(u8, @intCast(c.exfat_secflag_no_fat));
        var v: u32 = first;
        for (0..4) |i| {
            set[32 + so_clus + i] = @truncate(v);
            v >>= 8;
        }
        var d: u64 = dlen;
        for (0..8) |i| {
            set[32 + so_dlen + i] = @truncate(d);
            d >>= 8;
        }
    }

    test "the exFAT push queues directories and caps the stack once" {
        var t: Ctx = undefined;
        freshCtx(&t, 4, 0);
        var items: [4]c.ExfatDir = undefined;
        var st: c.ExfatDirStack = .{};
        st.items = &items;
        var d: c.ExfatDir = .{};
        d.cluster = 9;
        check.exchk_push(&t.ctx, &st, &d);
        d.cluster = 10;
        check.exchk_push(&t.ctx, &st, &d);
        try std.testing.expectEqual(@as(u32, 2), st.top);
        try std.testing.expectEqual(@as(u32, 9), st.items.?[0].cluster);
        try std.testing.expectEqual(@as(u32, 10), st.items.?[1].cluster);
        st.top = @intCast(check.check_max_dirs);
        d.cluster = 11;
        check.exchk_push(&t.ctx, &st, &d);
        try std.testing.expect(st.truncated);
        try std.testing.expectEqual(ut_scan_truncated, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 11), t.rep.first_fault.cluster);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        d.cluster = 12;
        check.exchk_push(&t.ctx, &st, &d);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
    }

    test "the exFAT set walk counts an empty file and marks nothing" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        var set: [7 * 32]u8 = @splat(0);
        _ = stageSetName(&set, "EMPTY", 7);
        var st: c.ExfatDirStack = .{};
        var items: [4]c.ExfatDir = undefined;
        st.items = &items;
        const r = check.exchk_set_clusters(&t.ctx, &set, &set, &st, 9, 7);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u8, 0), t.bmp[0]);
    }

    test "the exFAT set walk faults an out-of-range first cluster" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        var set: [7 * 32]u8 = @splat(0);
        _ = stageSetName(&set, "FAR", 7);
        stageExfatStream(&set, 55, 512, false);
        var st: c.ExfatDirStack = .{};
        var items: [4]c.ExfatDir = undefined;
        st.items = &items;
        const r = check.exchk_set_clusters(&t.ctx, &set, &set, &st, 9, 7);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), t.rep.entries_bad);
        try std.testing.expectEqual(ut_bad_dir_entry, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 55), t.rep.first_fault.cluster);
    }

    test "the exFAT set walk queues a subdirectory on the worklist" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        var set: [7 * 32]u8 = @splat(0);
        _ = stageSetName(&set, "SUBDIR", 7);
        set[4] |= @as(u8, @intCast(c.ra8_fs_attr_directory));
        stageExfatStream(&set, 5, 0, false);
        var st: c.ExfatDirStack = .{};
        var items: [4]c.ExfatDir = undefined;
        st.items = &items;
        const r = check.exchk_set_clusters(&t.ctx, &set, &set, &st, 9, 7);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), st.top);
        try std.testing.expectEqual(@as(u32, 5), st.items.?[0].cluster);
        try std.testing.expectEqual(@as(u32, 0), t.rep.files_visited);
    }

    test "the exFAT set walk marks a contiguous file run" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        var set: [7 * 32]u8 = @splat(0);
        _ = stageSetName(&set, "CONTIG", 7);
        stageExfatStream(&set, 5, 512, true);
        var st: c.ExfatDirStack = .{};
        var items: [4]c.ExfatDir = undefined;
        st.items = &items;
        const r = check.exchk_set_clusters(&t.ctx, &set, &set, &st, 9, 7);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u8, 0x08), t.bmp[0]);
    }

    test "the exFAT set walk follows the FAT to a chained file's clusters" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        fake.fat[5] = 0xFFFF_FFFF;
        var set: [7 * 32]u8 = @splat(0);
        _ = stageSetName(&set, "CHAIN", 7);
        stageExfatStream(&set, 5, 512, false);
        var st: c.ExfatDirStack = .{};
        var items: [4]c.ExfatDir = undefined;
        st.items = &items;
        const r = check.exchk_set_clusters(&t.ctx, &set, &set, &st, 9, 7);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u8, 0x08), t.bmp[0]);
    }

    test "the exFAT scan stops on the end-of-directory marker" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        mp.first_data_lba = fake.dir_lba;
        for (&fake.dir) |*row| @memset(row, 0);
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        var st: c.ExfatDirStack = .{};
        var items: [4]c.ExfatDir = undefined;
        st.items = &items;
        const r = check.exchk_scan_dir(&t.ctx, &dir, &st);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the exFAT scan dispatches a system entry and keeps walking" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        mp.first_data_lba = fake.dir_lba;
        for (&fake.dir) |*row| @memset(row, 0);
        fake.dir[0][0] = @intCast(c.exfat_entry_upcase);
        fake.dir[0][1] = @intCast(c.exfat_secflag_no_fat);
        var v: u32 = 5;
        for (0..4) |i| {
            fake.dir[0][20 + i] = @truncate(v);
            v >>= 8;
        }
        var d: u64 = 512;
        for (0..8) |i| {
            fake.dir[0][24 + i] = @truncate(d);
            d >>= 8;
        }
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        var st: c.ExfatDirStack = .{};
        var items: [4]c.ExfatDir = undefined;
        st.items = &items;
        const r = check.exchk_scan_dir(&t.ctx, &dir, &st);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u8, 0x08), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the exFAT terminal probe accepts an end marker past the ceiling" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        mp.first_data_lba = fake.dir_lba;
        for (&fake.dir) |*row| @memset(row, 0);
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        var cur: c.ExfatCursor = .{};
        cur.cluster = 2;
        cur.scanned = @intCast(c.exfat_scan_limit);
        const r = check.exchk_scan_dir_terminal(&t.ctx, &cur, &dir);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the exFAT terminal probe faults a live entry past the ceiling" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        mp.first_data_lba = fake.dir_lba;
        for (&fake.dir) |*row| @memset(row, 0);
        fake.dir[0][0] = 0x83; // a live volume-label entry past the bound
        var dir: c.ExfatDir = .{};
        dir.cluster = 2;
        var cur: c.ExfatCursor = .{};
        cur.cluster = 2;
        cur.scanned = @intCast(c.exfat_scan_limit);
        const r = check.exchk_scan_dir_terminal(&t.ctx, &cur, &dir);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(ut_scan_truncated, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 2), t.rep.first_fault.cluster);
    }

    test "the exFAT tree walks the root and marks a file's run" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        mp.first_data_lba = fake.dir_lba;
        mp.root_cluster = 2;
        fake.fat[2] = 0xFFFF_FFFF;
        var set: [7 * 32]u8 = @splat(0);
        _ = stageSetName(&set, "REPORT", 7);
        set[0] = @intCast(c.exfat_entry_file); // the File entry type byte the scan dispatches on
        set[1] = 6;
        stageExfatStream(&set, 5, 512, true);
        restampChecksum(&set, 7);
        for (&fake.dir) |*row| @memset(row, 0);
        for (0..7) |i| fake.dir[i] = set[i * 32 ..][0..32].*;
        const r = check.exchk_tree(&t.ctx);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), t.rep.dirs_visited);
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u8, 0x09), t.bmp[0]);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the exFAT bitmap pass counts used and free clusters" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        t.ctx.bitmap = null;
        @memset(&fake.bitmap, 0);
        fake.bitmap[0] = 0x09;
        fake.bitmap[1] = 0x80;
        fake.bitmap[2] = 0xF0;
        const r = check.exchk_bitmap_pass(&t.ctx, fake.bitmap_lba);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 3), t.rep.clusters_used);
        try std.testing.expectEqual(@as(u32, 17), t.rep.clusters_free);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the exFAT bitmap diff flags lost clusters and unset references" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        t.bmp[0] = 0x09;
        @memset(&fake.bitmap, 0);
        fake.bitmap[0] = 0x03;
        const r = check.exchk_bitmap_pass(&t.ctx, fake.bitmap_lba);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), t.rep.clusters_lost);
        try std.testing.expectEqual(@as(u32, 1), t.rep.bitmap_mismatches);
        try std.testing.expectEqual(@as(u32, 2), t.rep.faults_total);
        try std.testing.expectEqual(ut_lost_cluster, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 3), t.rep.first_fault.cluster);
        // the ported report carries faults_total + first_fault only; the second
        // fault (bitmap_ref_unset) is covered by the count assertion above
    }

    test "the exFAT check reports a missing allocation bitmap entry set" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        for (&fake.dir) |*row| @memset(row, 0); // a root with no bitmap entry: find_bitmap ends at the end marker
        fake.bitmap_err = @intCast(c.ra8_err_not_found);
        defer fake.bitmap_err = 0;
        const r = check.check_exfat(&t.ctx);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), t.rep.entries_bad);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_bad_dir_entry, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 0), t.rep.dirs_visited);
    }

    test "the exFAT check walks the tree and diffs a consistent bitmap" {
        var t: Ctx = undefined;
        // The visited bitmap must reach the bitmap entry's own run: 112 data
        // clusters so cluster 98 stays in range, 128 bitmap bits to hold it.
        freshCtx(&t, 112, 128);
        const mp = mkMount(c.ra8_fs_type_exfat);
        t.ctx.m = mp;
        mp.first_data_lba = fake.dir_lba;
        mp.root_cluster = 2;
        fake.fat[2] = 0xFFFF_FFFF;
        // The bitmap entry's cluster must map into the fake's bitmap window:
        // cluster_to_lba is dir_lba + (cluster - 2), so cluster 98 reads LBA 100.
        std.mem.writeInt(u32, fake.dir[0][@intCast(c.exfat_strm_off_clus)..][0..4], 98, .little);
        var set: [7 * 32]u8 = @splat(0);
        // A File + Stream set: the 8-slot dir fixture holds the bitmap entry, the
        // up-case entry and this set, and the name carries no units so the stream
        // entry alone defines the set.
        _ = stageSetName(&set, "", 2);
        set[0] = @intCast(c.exfat_entry_file);
        set[1] = 1;
        stageExfatStream(&set, 5, 512, true);
        restampChecksum(&set, 2);
        fake.dir[2] = set[0..32][0..32].*;
        fake.dir[3] = set[32..64][0..32].*;
        @memset(&fake.bitmap, 0);
        fake.bitmap[0] = 0x09; // the root cluster 2 and the file's cluster 5
        fake.bitmap[12] = 0x03; // the bitmap entry's own run, clusters 98-99
        const r = check.check_exfat(&t.ctx);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_ok)), r);
        try std.testing.expectEqual(@as(u32, 1), t.rep.dirs_visited);
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u32, 4), t.rep.clusters_used);
        try std.testing.expectEqual(@as(u32, 108), t.rep.clusters_free);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the bitmap gate requires one bit per data cluster" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        try std.testing.expectEqual(false, check.check_bitmap_ok(20, null, 8));
        try std.testing.expectEqual(false, check.check_bitmap_ok(20, &t.bmp, 2));
        try std.testing.expectEqual(true, check.check_bitmap_ok(20, &t.bmp, 3));
        try std.testing.expectEqual(true, check.check_bitmap_ok(20, &t.bmp, 8));
    }

    test "the locked body rejects null arguments and an unmounted handle" {
        var t: Ctx = undefined;
        freshCtx(&t, 20, 64);
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_err_null_ptr)), check.check_locked(null, &t.bmp, 8, &t.rep));
        const mp = mkMount(c.ra8_fs_type_fat32);
        mp.in_use = 0; // the fake mounts in_use = 1; the guard wants an unmounted handle
        try std.testing.expectEqual(@as(u16, @intCast(c.ra8_err_invalid_state)), check.check_locked(mp, &t.bmp, 8, &t.rep));
    }

    test "the entry point seeds the report and dispatches to the FAT scan" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        const mp = mkMount(c.ra8_fs_type_fat32);
        mp.in_use = 1;
        mp.count_of_clusters = 8;
        fake.sector[0..512].* = @splat(0);
        var ent: [32]u8 = @splat(0);
        mkEntry(&ent, 'F', 0x20, 2, 1);
        @memcpy(fake.sector[0..32], &ent);
        fake.fat[2] = 0x0FFF_FFFF;
        try std.testing.expectEqual(@as(u16, fe_ok), check.ra8_fs_check(mp, &t.bmp, 8, &t.rep));
        try std.testing.expectEqual(@as(u32, 1), t.rep.dirs_visited);
        try std.testing.expectEqual(@as(u32, 1), t.rep.files_visited);
        try std.testing.expectEqual(@as(u32, 8), t.rep.clusters_total);
        try std.testing.expectEqual(true, t.rep.referenced_scan);
        try std.testing.expectEqual(@as(u32, 0), t.rep.clusters_lost);
        try std.testing.expectEqual(@as(u32, 0), t.rep.faults_total);
    }

    test "the entry point without a bitmap reports unknown lost clusters" {
        var t: Ctx = undefined;
        freshCtx(&t, 8, 8);
        const mp = mkMount(c.ra8_fs_type_fat32);
        mp.in_use = 1;
        mp.count_of_clusters = 8;
        fake.sector[0..512].* = @splat(0);
        fake.fat[2] = 0x0FFF_FFFF;
        try std.testing.expectEqual(@as(u16, fe_ok), check.ra8_fs_check(mp, null, 0, &t.rep));
        try std.testing.expectEqual(false, t.rep.referenced_scan);
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), t.rep.clusters_lost);
    }

    test "the push-overflow seam caps once and honors the pre-truncated flag" {
        var t: Ctx = undefined;
        freshCtx(&t, 4, 0);
        check.ra8_fs_check_test_fat_push_overflow(&t.ctx, 9, false);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_scan_truncated, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 9), t.rep.first_fault.cluster);
        check.ra8_fs_check_test_fat_push_overflow(&t.ctx, 10, true);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
    }

    test "the exFAT push-overflow seam caps once and honors the pre-truncated flag" {
        var t: Ctx = undefined;
        freshCtx(&t, 4, 0);
        check.ra8_fs_check_test_exfat_push_overflow(&t.ctx, 9, false);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
        try std.testing.expectEqual(ut_scan_truncated, @as(u8, @intCast(t.rep.first_fault.kind)));
        try std.testing.expectEqual(@as(u32, 9), t.rep.first_fault.cluster);
        check.ra8_fs_check_test_exfat_push_overflow(&t.ctx, 10, true);
        try std.testing.expectEqual(@as(u32, 1), t.rep.faults_total);
    }
};

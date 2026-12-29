//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT format (mkfs), complete: the running boot checksum, the
//! cluster-size tier lookup, the volume geometry resolver, the Main Boot
//! Sector builder, the writer that lands boot sectors 0-11 and their backups,
//! and the FAT/bitmap/root/MBR half with the `exfat_format`
//! orchestrator.
//! (RA8FW-1121 boot half, RA8FW-1122 the rest); the C file is a stub.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_fat_core = @import("ra8_fs_fat_core.zig");
const fs_fat_state = @import("ra8_fs_fat_state.zig");
const fs_fmt = @import("ra8_fs_fmt.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");
const fs_upcase = @import("ra8_fs_upcase.zig");

const ok: u16 = c.ra8_ok;
const invalid_size: u16 = c.ra8_err_invalid_size;

const fmt_boot_secs: u32 = @intCast(c.exfat_fmt_boot_secs);
const fmt_byte_bits: u32 = @intCast(c.exfat_fmt_byte_bits);
const fmt_upc_std_bytes: u32 = @intCast(c.exfat_fmt_upc_std_bytes);
const fmt_first_clus: u32 = @intCast(c.exfat_fmt_first_clus);
const fmt_geom_iters: u32 = @intCast(c.exfat_fmt_geom_iters);
const fmt_backup_lba: u32 = @intCast(c.exfat_fmt_backup_lba);
const fmt_ext_first: u32 = @intCast(c.exfat_fmt_ext_first);
const fmt_ext_count: u32 = @intCast(c.exfat_fmt_ext_count);
const fmt_oem_lba: u32 = @intCast(c.exfat_fmt_oem_lba);
const fmt_resv_lba: u32 = @intCast(c.exfat_fmt_resv_lba);
const fmt_csum_lba: u32 = @intCast(c.exfat_fmt_csum_lba);
const fmt_csum_skip0: u32 = @intCast(c.exfat_fmt_csum_skip0);
const fmt_csum_skip2: u32 = @intCast(c.exfat_fmt_csum_skip2);
const sector_min: u32 = @intCast(c.ra8_fs_sector_min);
const bps_shift_min: u8 = @intCast(c.exfat_bps_shift_min);

/// The C half's geometry record; an extern struct so a pointer handed from
/// either side reads the same bytes.
pub const Geom = struct {
    part_lba: u64 = 0,
    total_sectors: u64 = 0,
    bps: u32 = 0,
    bps_shift: u8 = 0,
    spc_shift: u8 = 0,
    spc: u32 = 0,
    fat_offset: u32 = 0,
    fat_length: u32 = 0,
    heap_offset: u32 = 0,
    cluster_count: u32 = 0,
    bitmap_bytes: u32 = 0,
    bitmap_clusters: u32 = 0,
    upcase_cluster: u32 = 0,
    upcase_clusters: u32 = 0,
    root_cluster: u32 = 0,
    used_clusters: u32 = 0,
};

/// exFAT running checksum: for every byte, the odd bit becomes the table
/// high bit, the accumulator halves, and the byte folds in.
pub fn exfat_csum32(cs: u32, buf: [*]const u8, len: u32) u32 {
    const hibit: u32 = @intCast(c.exfat_fmt_csum_hibit);
    var acc = cs;
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        acc = ((if ((acc & 1) != 0) hibit else 0) +% (acc >> 1)) +% @as(u32, buf[i]);
    }
    return acc;
}

/// Default SectorsPerClusterShift per the spec's size tiers, expressed in
/// cluster bytes so every sector size lands on the same cluster size a
/// 512-byte device of equal capacity gets.
pub fn exfat_spc_shift(total_sectors: u64, bps_shift: u8) u8 {
    // The subtraction is guarded even though every caller passes 9..12: the
    // analyzer cannot see the cross-function bound, and an under-9 shift here
    // would be a 2^32-sized left shift rather than a wrong answer.
    const scale: u6 = if (bps_shift > bps_shift_min) @intCast(bps_shift - bps_shift_min) else 0;
    const total_512: u64 = total_sectors << scale;
    var clus_shift: u32 = @intCast(c.exfat_fmt_clus_256k);
    if (total_512 <= c.exfat_fmt_thr_256m) {
        clus_shift = @intCast(c.exfat_fmt_clus_4k);
    } else if (total_512 <= c.exfat_fmt_thr_32g) {
        clus_shift = @intCast(c.exfat_fmt_clus_32k);
    } else if (total_512 <= c.exfat_fmt_thr_256g) {
        clus_shift = @intCast(c.exfat_fmt_clus_128k);
    }
    if (clus_shift <= bps_shift) {
        return 0;
    }
    return @intCast(clus_shift - bps_shift);
}

/// Resolve the exFAT region geometry: pick the cluster size, fixed-point the
/// FAT length against the cluster count, then lay the bitmap, up-case table,
/// and root directory as the first contiguous clusters of the heap.
pub fn exfat_geometry(total_sectors: u64, g: *Geom) u16 {
    g.total_sectors = total_sectors;
    g.spc_shift = exfat_spc_shift(total_sectors, g.bps_shift);
    g.spc = @as(u32, 1) << @intCast(g.spc_shift);
    g.fat_offset = fmt_boot_secs;
    if (total_sectors <= g.fat_offset) {
        return invalid_size;
    }
    var clusters: u32 = @intCast((total_sectors - g.fat_offset) / g.spc);
    g.fat_length = 0;
    g.heap_offset = 0;
    var i: u32 = 0;
    while (i < fmt_geom_iters) : (i += 1) {
        const fat_bytes: u64 = (@as(u64, clusters) + 2) * 4;
        const fat_len: u32 = @intCast((fat_bytes + g.bps - 1) / g.bps);
        const heap: u32 = g.fat_offset + fat_len;
        if (total_sectors <= heap) {
            return invalid_size;
        }
        const next: u32 = @intCast((total_sectors - heap) / g.spc);
        g.fat_length = fat_len;
        g.heap_offset = heap;
        if (next == clusters) {
            break;
        }
        clusters = next;
    }
    g.cluster_count = @intCast((total_sectors - g.heap_offset) / g.spc);
    const cluster_bytes: u32 = g.spc * g.bps;
    g.bitmap_bytes = (g.cluster_count + fmt_byte_bits - 1) / fmt_byte_bits;
    g.bitmap_clusters = (g.bitmap_bytes + cluster_bytes - 1) / cluster_bytes;
    g.upcase_clusters = (fmt_upc_std_bytes + cluster_bytes - 1) / cluster_bytes;
    g.upcase_cluster = fmt_first_clus + g.bitmap_clusters;
    g.root_cluster = g.upcase_cluster + g.upcase_clusters;
    g.used_clusters = g.bitmap_clusters + g.upcase_clusters + 1; // bitmap + up-case + root
    if (g.cluster_count < g.used_clusters) {
        return invalid_size;
    }
    return ok;
}

/// Build the 512-byte exFAT Main Boot Sector: zero the sector, then write
/// every mandatory VBR field as little-endian per the Microsoft spec.
pub fn exfat_build_vbr(sec: [*]u8, g: *const Geom) void {
    var i: u32 = 0;
    while (i < g.bps) : (i += 1) {
        sec[i] = 0;
    }
    sec[@as(u32, @intCast(c.exfat_foff_jump))] = @intCast(c.exfat_fmt_jump0);
    sec[@as(u32, @intCast(c.exfat_foff_jump)) + 1] = @intCast(c.exfat_fmt_jump1);
    sec[@as(u32, @intCast(c.exfat_foff_jump)) + 2] = @intCast(c.exfat_fmt_jump2);
    const nm = "EXFAT   ";
    i = 0;
    while (i < @as(u32, @intCast(c.exfat_fsname_len))) : (i += 1) {
        sec[@as(u32, @intCast(c.exfat_off_fsname)) + i] = nm[i];
    }
    fs_fat_core.wr64(sec + @as(u32, @intCast(c.exfat_foff_part_off)), g.part_lba);
    fs_fat_core.wr64(sec + @as(u32, @intCast(c.exfat_foff_vol_len)), g.total_sectors);
    fs_fat_core.wr32(sec + @as(u32, @intCast(c.exfat_off_fat_lba)), g.fat_offset);
    fs_fat_core.wr32(sec + @as(u32, @intCast(c.exfat_off_fat_len)), g.fat_length);
    fs_fat_core.wr32(sec + @as(u32, @intCast(c.exfat_off_heap_lba)), g.heap_offset);
    fs_fat_core.wr32(sec + @as(u32, @intCast(c.exfat_off_clus_count)), g.cluster_count);
    fs_fat_core.wr32(sec + @as(u32, @intCast(c.exfat_off_root_clus)), g.root_cluster);
    fs_fat_core.wr32(sec + @as(u32, @intCast(c.exfat_foff_serial)), @as(u32, @intCast(c.exfat_fmt_serial)) ^ @as(u32, @truncate(g.total_sectors)));
    fs_prim.wr16(sec + @as(u32, @intCast(c.exfat_foff_fs_rev)), @intCast(c.exfat_fmt_fs_rev));
    sec[@intCast(c.exfat_off_bps_shift)] = g.bps_shift;
    sec[@intCast(c.exfat_off_spc_shift)] = g.spc_shift;
    sec[@intCast(c.exfat_off_num_fats)] = @intCast(c.exfat_fmt_num_fats);
    sec[@intCast(c.exfat_foff_drive)] = @intCast(c.exfat_fmt_drive);
    sec[@intCast(c.exfat_foff_percent)] = @intCast(c.exfat_fmt_percent);
    fs_prim.wr16(sec + @as(u32, @intCast(c.exfat_foff_boot_sig)), @intCast(c.exfat_fmt_boot_sig));
}

/// Write one sector to both its primary location and its backup one
/// `exfat_fmt_backup_lba` sectors later; the first failure aborts so the
/// backup write is skipped rather than half-applied.
pub fn exfat_wr_dual(b: *const c.FsBackend, part_lba: u64, lba: u32, buf: [*]const u8) u16 {
    const write_fn = b.write_block orelse return c.ra8_err_null_ptr;
    const err = write_fn(b.ctx, part_lba +% lba, 1, buf);
    if (err != ok) {
        return err;
    }
    return write_fn(b.ctx, part_lba +% lba +% fmt_backup_lba, 1, buf);
}

/// Store a 32-bit little-endian word at 32-bit-word slot `idx` of a sector.
pub fn exfat_put32(buf: [*]u8, idx: u32, val: u32) void {
    fs_fat_core.wr32(buf + (idx * 4), val);
}

/// Write boot sectors 1-11 (ext-boot, OEM, reserved, checksum) to main and
/// backup, folding each into the running boot checksum as it goes.
pub fn exfat_write_boot_tail(backend: *const c.FsBackend, g: *const Geom, cs_in: u32) u16 {
    var cs = cs_in;
    // Sectors 1-8: extended boot (ext-boot signature only). The extended
    // boot signature sits in the sector's LAST four bytes (exFAT spec 3.2).
    var i: u32 = 0;
    while (i < g.bps) : (i += 1) {
        fs_fat_state.fs_scratch[i] = 0;
    }
    fs_fat_core.wr32(fs_fat_state.fs_scratch[g.bps - (sector_min - @as(u32, @intCast(c.exfat_foff_ext_sig))) ..].ptr, @intCast(c.exfat_fmt_ext_sig));
    var s: u32 = fmt_ext_first;
    while (s < fmt_ext_first + fmt_ext_count) : (s += 1) {
        cs = exfat_csum32(cs, &fs_fat_state.fs_scratch, g.bps);
        const e = exfat_wr_dual(backend, g.part_lba, s, &fs_fat_state.fs_scratch);
        if (e != ok) {
            return e;
        }
    }
    // Sectors 9 (OEM) + 10 (reserved): all zero.
    i = 0;
    while (i < g.bps) : (i += 1) {
        fs_fat_state.fs_scratch[i] = 0;
    }
    cs = exfat_csum32(cs, &fs_fat_state.fs_scratch, g.bps);
    var err = exfat_wr_dual(backend, g.part_lba, fmt_oem_lba, &fs_fat_state.fs_scratch);
    if (err != ok) {
        return err;
    }
    cs = exfat_csum32(cs, &fs_fat_state.fs_scratch, g.bps);
    err = exfat_wr_dual(backend, g.part_lba, fmt_resv_lba, &fs_fat_state.fs_scratch);
    if (err != ok) {
        return err;
    }
    // Checksum sector: every 32-bit word = the boot checksum.
    i = 0;
    while (i < g.bps / 4) : (i += 1) {
        exfat_put32(&fs_fat_state.fs_scratch, i, cs);
    }
    return exfat_wr_dual(backend, g.part_lba, fmt_csum_lba, &fs_fat_state.fs_scratch);
}

/// Write the complete exFAT main and backup boot regions (sectors 0-23):
/// build the VBR, fold the boot checksum over it skipping the VolumeFlags
/// and PercentInUse bytes, land sector 0, then the rest of the region.
pub fn exfat_write_boot(backend: *const c.FsBackend, g: *const Geom) u16 {
    exfat_build_vbr(&fs_fat_state.fs_scratch, g);
    // Boot checksum over sector 0 skips bytes 106,107 (VolumeFlags) and 112
    // (PercentInUse): fold [0,106), [106,112), [113,bps).
    var cs = exfat_csum32(0, &fs_fat_state.fs_scratch, fmt_csum_skip0);
    cs = exfat_csum32(cs, fs_fat_state.fs_scratch[@intCast(c.exfat_off_bps_shift)..].ptr, fmt_csum_skip2 - @as(u32, @intCast(c.exfat_off_bps_shift)));
    cs = exfat_csum32(cs, fs_fat_state.fs_scratch[fmt_csum_skip2 + 1 ..].ptr, g.bps - (fmt_csum_skip2 + 1));
    const err = exfat_wr_dual(backend, g.part_lba, 0, &fs_fat_state.fs_scratch);
    if (err != ok) {
        return err;
    }
    return exfat_write_boot_tail(backend, g, cs);
}

// ---- FAT, bitmap, root and MBR half (RA8FW-1122) ----

const fmt_fat_media: u32 = @intCast(c.exfat_fmt_fat_media);
const fmt_fat_eoc: u32 = @intCast(c.exfat_fmt_fat_eoc);
const fmt_byte_full: u8 = @intCast(c.exfat_fmt_byte_full);
const fmt_label_max: u32 = @intCast(c.exfat_fmt_label_max);
const fmt_part_align: u32 = @intCast(c.exfat_fmt_part_align);
const fmt_min_sectors: u32 = @intCast(c.exfat_fmt_min_sectors);
const entry_bitmap: u8 = @intCast(c.exfat_entry_bitmap);
const entry_upcase: u8 = @intCast(c.exfat_entry_upcase);
const entry_label: u8 = @intCast(c.exfat_entry_label);
const de_second: u32 = @intCast(c.exfat_de_second);
const de_third: u32 = @intCast(c.exfat_de_third);
const de_first_clus: u32 = @intCast(c.exfat_de_first_clus);
const de_data_len: u32 = @intCast(c.exfat_de_data_len);
const de_upc_csum: u32 = @intCast(c.exfat_de_upc_csum);
const de_lbl_cnt: u32 = @intCast(c.exfat_de_lbl_cnt);
const de_lbl_name: u32 = @intCast(c.exfat_de_lbl_name);
const boot_sig_off: u32 = @intCast(c.exfat_foff_boot_sig);
const mbr_disk_sig_off: u32 = @intCast(c.mbr_fmt_disk_sig_off);
const mbr_disk_sig_base: u32 = @intCast(c.mbr_fmt_disk_sig_base);
const mbr_part0_off: u32 = @intCast(c.mbr_fmt_part0_off);
const mbr_pe_boot: u32 = @intCast(c.mbr_fmt_pe_boot);
const mbr_pe_chs_start: u32 = @intCast(c.mbr_fmt_pe_chs_start);
const mbr_pe_type: u32 = @intCast(c.mbr_fmt_pe_type);
const mbr_pe_chs_end: u32 = @intCast(c.mbr_fmt_pe_chs_end);
const mbr_pe_lba: u32 = @intCast(c.mbr_fmt_pe_lba);
const mbr_pe_nsect: u32 = @intCast(c.mbr_fmt_pe_nsect);
const mbr_boot_none: u8 = @intCast(c.mbr_fmt_boot_none);
const mbr_type_exfat: u8 = @intCast(c.mbr_fmt_type_exfat);
const mbr_chs_heads: u32 = @intCast(c.mbr_fmt_chs_heads);
const mbr_chs_spt: u32 = @intCast(c.mbr_fmt_chs_spt);
const mbr_chs_max: u32 = @intCast(c.mbr_fmt_chs_max);
const mbr_chs_ovf_h: u8 = @intCast(c.mbr_fmt_chs_ovf_h);
const mbr_chs_ovf_m: u8 = @intCast(c.mbr_fmt_chs_ovf_m);
const mbr_chs_ovf_l: u8 = @intCast(c.mbr_fmt_chs_ovf_l);
const mbr_chs_sec_mask: u32 = @intCast(c.mbr_fmt_chs_sec_mask);
const mbr_chs_cyl_hi_mask: u32 = @intCast(c.mbr_fmt_chs_cyl_hi_mask);
const mbr_chs_cyl_hi_shift: u32 = @intCast(c.mbr_fmt_chs_cyl_hi_shift);
const byte_mask: u32 = @intCast(c.byte_mask);
const not_supported: u16 = @intCast(c.ra8_err_not_supported);

/// Zero the exFAT FAT region, then seed FAT sector 0: FAT[0] media, FAT[1]
/// EOC, the bitmap and up-case chains as linked runs terminating in EOC, and
/// the root cluster as a single EOC entry. The orchestrator's root-cluster
/// guard keeps every word inside sector 0.
pub fn exfat_write_fat(backend: *const c.FsBackend, g: *const Geom) u16 {
    const err = fs_fmt.fmt_clear_region(backend, g.part_lba +% g.fat_offset, g.fat_length, g.bps);
    if (err != ok) {
        return err;
    }
    @memset(fs_fat_state.fs_scratch[0..g.bps], 0);
    exfat_put32(&fs_fat_state.fs_scratch, 0, fmt_fat_media);
    exfat_put32(&fs_fat_state.fs_scratch, 1, fmt_fat_eoc);
    const bmp_last = fmt_first_clus + g.bitmap_clusters - 1;
    var clus = fmt_first_clus;
    while (clus <= bmp_last) : (clus += 1) {
        exfat_put32(&fs_fat_state.fs_scratch, clus, if (clus < bmp_last) clus + 1 else fmt_fat_eoc);
    }
    const upc_last = g.upcase_cluster + g.upcase_clusters - 1;
    clus = g.upcase_cluster;
    while (clus <= upc_last) : (clus += 1) {
        exfat_put32(&fs_fat_state.fs_scratch, clus, if (clus < upc_last) clus + 1 else fmt_fat_eoc);
    }
    exfat_put32(&fs_fat_state.fs_scratch, g.root_cluster, fmt_fat_eoc);
    const write_fn = backend.write_block orelse return c.ra8_err_null_ptr;
    return write_fn(backend.ctx, g.part_lba +% g.fat_offset, 1, &fs_fat_state.fs_scratch);
}

/// Zero the allocation-bitmap region, then mark the pre-allocated clusters
/// in its first sector: full bytes 0xFF, a trailing partial byte gets a mask
/// of the remaining bits.
pub fn exfat_write_bitmap(backend: *const c.FsBackend, g: *const Geom) u16 {
    const bmp_lba = g.part_lba +% g.heap_offset;
    const bmp_sectors = g.bitmap_clusters * g.spc;
    const err = fs_fmt.fmt_clear_region(backend, bmp_lba, bmp_sectors, g.bps);
    if (err != ok) {
        return err;
    }
    @memset(fs_fat_state.fs_scratch[0..g.bps], 0);
    // A valid geometry keeps the pre-allocated marks inside the first
    // bitmap sector; the bound keeps a broken one from walking past it.
    const full = @min(g.used_clusters / fmt_byte_bits, g.bps);
    var i: u32 = 0;
    while (i < full) : (i += 1) {
        fs_fat_state.fs_scratch[i] = fmt_byte_full;
    }
    const rem = g.used_clusters % fmt_byte_bits;
    if (rem != 0 and full < g.bps) {
        fs_fat_state.fs_scratch[full] = @intCast((@as(u32, 1) << @intCast(rem)) - 1);
    }
    const write_fn = backend.write_block orelse return c.ra8_err_null_ptr;
    return write_fn(backend.ctx, bmp_lba, 1, &fs_fat_state.fs_scratch);
}

/// Pack an ASCII volume label into UTF-16LE for the Volume Label entry:
/// zero-extend each byte, stop at NUL or the 11-unit cap; a null label
/// writes nothing and returns 0.
pub fn exfat_label_utf16(dst: [*]u8, label: ?[*:0]const u8) u32 {
    var n: u32 = 0;
    if (label) |lbl| {
        while (n < fmt_label_max and lbl[n] != 0) : (n += 1) {
            dst[n * 2] = lbl[n];
            dst[n * 2 + 1] = 0;
        }
    }
    return n;
}

/// Write the root directory sector: an Allocation Bitmap entry, an Up-case
/// Table entry, and a Volume Label entry. The whole root cluster is zeroed
/// first, not just this sector, so anything scanning past the three entries
/// reads end-of-directory rather than pre-format device data.
pub fn exfat_write_root(backend: *const c.FsBackend, g: *const Geom, upcase_csum: u32, label: ?[*:0]const u8) u16 {
    const lba = @as(u64, g.heap_offset) + @as(u64, g.root_cluster - fmt_first_clus) * g.spc;
    const ze = fs_fmt.fmt_clear_region(backend, g.part_lba +% lba, g.spc, g.bps);
    if (ze != ok) {
        return ze;
    }
    @memset(fs_fat_state.fs_scratch[0..g.bps], 0);
    fs_fat_state.fs_scratch[0] = entry_bitmap;
    fs_fat_core.wr32(fs_fat_state.fs_scratch[de_first_clus..].ptr, fmt_first_clus);
    fs_fat_core.wr32(fs_fat_state.fs_scratch[de_data_len..].ptr, g.bitmap_bytes);
    fs_fat_state.fs_scratch[de_second] = entry_upcase;
    fs_fat_core.wr32(fs_fat_state.fs_scratch[de_second + de_upc_csum ..].ptr, upcase_csum);
    fs_fat_core.wr32(fs_fat_state.fs_scratch[de_second + de_first_clus ..].ptr, g.upcase_cluster);
    fs_fat_core.wr32(fs_fat_state.fs_scratch[de_second + de_data_len ..].ptr, fmt_upc_std_bytes);
    fs_fat_state.fs_scratch[de_third] = entry_label;
    const n = exfat_label_utf16(fs_fat_state.fs_scratch[de_third + de_lbl_name ..].ptr, label);
    fs_fat_state.fs_scratch[de_third + de_lbl_cnt] = @intCast(n);
    const write_fn = backend.write_block orelse return c.ra8_err_null_ptr;
    return write_fn(backend.ctx, g.part_lba +% lba, 1, &fs_fat_state.fs_scratch);
}

/// Encode an LBA as the three-byte CHS field an MBR partition entry carries,
/// using the 255-head / 63-sector geometry; past the 1024-cylinder CHS space
/// the universal 0xFE/0xFF/0xFF "beyond CHS, use LBA" sentinel goes in.
pub fn exfat_lba_to_chs(lba: u32, out3: *[3]u8) void {
    if (lba >= mbr_chs_max) {
        out3[0] = mbr_chs_ovf_h;
        out3[1] = mbr_chs_ovf_m;
        out3[2] = mbr_chs_ovf_l;
        return;
    }
    const cyl = lba / (mbr_chs_heads * mbr_chs_spt);
    const head = (lba / mbr_chs_spt) % mbr_chs_heads;
    const sec = (lba % mbr_chs_spt) + 1;
    out3[0] = @intCast(head);
    out3[1] = @intCast((sec & mbr_chs_sec_mask) | ((cyl & mbr_chs_cyl_hi_mask) >> mbr_chs_cyl_hi_shift));
    out3[2] = @intCast(cyl & byte_mask);
}

/// Write the MBR at LBA 0: a disk signature, one non-bootable type-0x07
/// partition entry describing the exFAT partition, and the 0x55AA signature.
pub fn exfat_write_mbr(backend: *const c.FsBackend, bps: u32, part_lba: u32, part_sectors: u32) u16 {
    @memset(fs_fat_state.fs_scratch[0..bps], 0);
    fs_fat_core.wr32(fs_fat_state.fs_scratch[mbr_disk_sig_off..].ptr, mbr_disk_sig_base ^ part_sectors);
    fs_fat_state.fs_scratch[mbr_part0_off + mbr_pe_boot] = mbr_boot_none;
    exfat_lba_to_chs(part_lba, fs_fat_state.fs_scratch[mbr_part0_off + mbr_pe_chs_start ..][0..3]);
    fs_fat_state.fs_scratch[mbr_part0_off + mbr_pe_type] = mbr_type_exfat;
    exfat_lba_to_chs(part_lba +% part_sectors -% 1, fs_fat_state.fs_scratch[mbr_part0_off + mbr_pe_chs_end ..][0..3]);
    fs_fat_core.wr32(fs_fat_state.fs_scratch[mbr_part0_off + mbr_pe_lba ..].ptr, part_lba);
    fs_fat_core.wr32(fs_fat_state.fs_scratch[mbr_part0_off + mbr_pe_nsect ..].ptr, part_sectors);
    fs_prim.wr16(fs_fat_state.fs_scratch[boot_sig_off..].ptr, @intCast(c.exfat_fmt_boot_sig));
    const write_fn = backend.write_block orelse return c.ra8_err_null_ptr;
    return write_fn(backend.ctx, 0, 1, &fs_fat_state.fs_scratch);
}

/// What the placement step resolves for a device: log2 of the sector size,
/// the partition's first LBA, and its sector count.
pub const Placement = struct {
    bps_shift: u8,
    part_lba: u32,
    part_sectors: u32,
};

/// Size and place the exFAT partition on the device, or refuse: the
/// partition aligns at 1 MiB, a device too small for the minimum volume
/// plus the alignment gap is refused, and so is one whose partition would
/// not fit the MBR's 32-bit fields (past-2-TiB media arrive GPT-mounted).
pub fn exfat_fmt_place(total_sectors: u64, bps: u32) ?Placement {
    if (bps < sector_min or bps > 4096 or (bps & (bps - 1)) != 0) return null;
    var bps_shift: u8 = 0;
    var w = bps;
    while (w > 1) : (w >>= 1) {
        bps_shift += 1;
    }
    const part_lba = fmt_part_align / bps;
    const min_total = @as(u64, part_lba) + (@as(u64, fmt_min_sectors) * sector_min) / bps;
    if (total_sectors < min_total) {
        return null;
    }
    if (total_sectors - part_lba > 0xFFFFFFFF) {
        return null;
    }
    return .{
        .bps_shift = bps_shift,
        .part_lba = part_lba,
        .part_sectors = @intCast(total_sectors - part_lba),
    };
}

/// Format a fresh exFAT volume: place the partition, resolve the geometry,
/// write the MBR, the boot region and its backup, seed the FAT, clear and
/// mark the bitmap, write the up-case table, then lay the root directory.
pub fn exfat_format(backend: *const c.FsBackend, total_sectors: u64, bps: u32, label: ?[*:0]const u8) u16 {
    const place = exfat_fmt_place(total_sectors, bps) orelse return not_supported;
    var g: Geom = .{};
    g.bps = bps;
    g.bps_shift = place.bps_shift;
    var err = exfat_geometry(place.part_sectors, &g);
    if (err != ok) {
        return err;
    }
    g.part_lba = place.part_lba;
    // The bitmap/up-case/root chains are seeded in FAT sector 0 only.
    if (@as(u64, g.root_cluster) * 4 >= bps) {
        return not_supported;
    }
    err = exfat_write_mbr(backend, bps, place.part_lba, place.part_sectors);
    if (err != ok) {
        return err;
    }
    err = exfat_write_boot(backend, &g);
    if (err != ok) {
        return err;
    }
    err = exfat_write_fat(backend, &g);
    if (err != ok) {
        return err;
    }
    err = exfat_write_bitmap(backend, &g);
    if (err != ok) {
        return err;
    }
    const upcase_lba = g.part_lba +% g.heap_offset +% @as(u64, g.upcase_cluster - fmt_first_clus) * g.spc;
    var upcase_csum: u32 = 0;
    err = fs_upcase.exfat_write_upcase(@ptrCast(backend), upcase_lba, bps, &upcase_csum);
    if (err != ok) {
        return err;
    }
    return exfat_write_root(backend, &g, upcase_csum, label);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // exFAT format (mkfs) geometry + boot half (RA8FW), against a fake block
    // backend that records writes into a disk window.

    const fs = @import("root.zig");
    const f = fs.exfat_fmt;
    const st = fs.fat_state;

    const ut_ok: u16 = c.ra8_ok;
    const ut_invalid_size: u16 = c.ra8_err_invalid_size;

    const bps: u32 = 512;
    const part_lba: u64 = 100;

    var disk: [256][512]u8 = @splat(@splat(0));
    // A second window large enough for a real exfat_format call: the
    // partition sits at 1 MiB (LBA 2048) and the format touches through the
    // root cluster around LBA 2170.
    var disk2: [8192][512]u8 = @splat(@splat(0));

    // The sector scratch pad the fmt ABI writes through (the C side's global).

    fn fakeWrite(ctx: @TypeOf(@as(c.FsBackend, undefined).ctx), lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = ctx;
        // The formatter's zero run streams multi-sector chunks (the C original
        // did the same), so accept any count and lay each sector in turn.
        if (count == 0 or lba + count > disk.len) {
            return 1;
        }
        var i: u64 = 0;
        while (i < count) : (i += 1) {
            var j: u32 = 0;
            while (j < bps) : (j += 1) {
                disk[lba + i][j] = buf[i * bps + j];
            }
        }
        return ut_ok;
    }

    fn backend() c.FsBackend {
        var be: c.FsBackend = .{};
        be.write_block = fakeWrite;
        return be;
    }

    fn fakeWrite2(ctx: @TypeOf(@as(c.FsBackend, undefined).ctx), lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = ctx;
        if (count == 0 or lba + count > disk2.len) {
            return 1;
        }
        var i: u64 = 0;
        while (i < count) : (i += 1) {
            var j: u32 = 0;
            while (j < bps) : (j += 1) {
                disk2[lba + i][j] = buf[i * bps + j];
            }
        }
        return ut_ok;
    }

    fn backend2() c.FsBackend {
        var be: c.FsBackend = .{};
        be.write_block = fakeWrite2;
        return be;
    }

    fn geom4m() f.Geom {
        var g: f.Geom = .{};
        g.bps = bps;
        g.bps_shift = 9;
        g.part_lba = part_lba;
        return g;
    }

    fn rd32(buf: []const u8, off: usize) u32 {
        return @as(u32, buf[off]) | (@as(u32, buf[off + 1]) << 8) | (@as(u32, buf[off + 2]) << 16) | (@as(u32, buf[off + 3]) << 24);
    }

    test "csum32 folds the exFAT checksum" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        // The deleted C folded conditionally: the wrap bit lands in the high
        // position only when the accumulator's low bit was set, so a zero seed
        // folds to the plain byte sum.
        const hibit: u32 = @intCast(c.exfat_fmt_csum_hibit);
        var one = [_]u8{0xFF};
        try std.testing.expectEqual(@as(u32, 0xFF), f.exfat_csum32(0, &one, 1));
        var two = [_]u8{ 0xFF, 0x55 };
        try std.testing.expectEqual(hibit +% (@as(u32, 0xFF) >> 1) +% 0x55, f.exfat_csum32(0, &two, 2));
        // A seed with the low bit set exercises the wrap bit.
        try std.testing.expectEqual(hibit +% 0xFF, f.exfat_csum32(1, &one, 1));
        try std.testing.expectEqual(@as(u32, 0), f.exfat_csum32(0, &one, 0));
    }

    test "spc shift follows the size tiers" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        // 512-byte sectors: 256 MB -> 4 kB clusters, 32 GB -> 32 kB, 256 GB ->
        // 128 kB, larger -> 256 kB.
        try std.testing.expectEqual(@as(u8, 3), f.exfat_spc_shift(524288, 9));
        try std.testing.expectEqual(@as(u8, 6), f.exfat_spc_shift(67108864, 9));
        try std.testing.expectEqual(@as(u8, 8), f.exfat_spc_shift(536870912, 9));
        try std.testing.expectEqual(@as(u8, 9), f.exfat_spc_shift(536870913, 9));
        // A 4Kn device: 4 kB clusters equal one sector, so the shift is 0.
        try std.testing.expectEqual(@as(u8, 0), f.exfat_spc_shift(65536, 12));
    }

    test "geometry lays out a 4 MB volume" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var g = geom4m();
        try std.testing.expectEqual(ut_ok, f.exfat_geometry(8192, &g));
        try std.testing.expectEqual(@as(u8, 3), g.spc_shift);
        try std.testing.expectEqual(@as(u32, 8), g.spc);
        try std.testing.expectEqual(@as(u32, 24), g.fat_offset);
        try std.testing.expectEqual(@as(u32, 8), g.fat_length);
        try std.testing.expectEqual(@as(u32, 32), g.heap_offset);
        try std.testing.expectEqual(@as(u32, 1020), g.cluster_count);
        try std.testing.expectEqual(@as(u32, 128), g.bitmap_bytes);
        try std.testing.expectEqual(@as(u32, 1), g.bitmap_clusters);
        try std.testing.expectEqual(@as(u32, 2), g.upcase_clusters);
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_first_clus)) + 1, g.upcase_cluster);
        try std.testing.expectEqual(g.upcase_cluster + g.upcase_clusters, g.root_cluster);
        try std.testing.expectEqual(@as(u32, 4), g.used_clusters);
    }

    test "geometry rejects devices too small for a volume" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var g = geom4m();
        try std.testing.expectEqual(ut_invalid_size, f.exfat_geometry(24, &g));
        try std.testing.expectEqual(ut_invalid_size, f.exfat_geometry(25, &g));
    }

    test "build vbr writes the spec fields" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var g = geom4m();
        try std.testing.expectEqual(ut_ok, f.exfat_geometry(8192, &g));
        var sec: [512]u8 = @splat(0xFF);
        f.exfat_build_vbr(&sec, &g);
        try std.testing.expectEqualStrings("EXFAT   ", sec[@intCast(c.exfat_off_fsname)..][0..8]);
        try std.testing.expectEqual(@as(u8, @intCast(c.exfat_fmt_jump0)), sec[@as(usize, @intCast(c.exfat_foff_jump))]);
        try std.testing.expectEqual(@as(u16, @intCast(c.exfat_fmt_fs_rev)), @as(u16, sec[@as(usize, @intCast(c.exfat_foff_fs_rev))]) | (@as(u16, sec[@as(usize, @intCast(c.exfat_foff_fs_rev)) + 1]) << 8));
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_serial)) ^ @as(u32, 8192), rd32(&sec, @intCast(c.exfat_foff_serial)));
        try std.testing.expectEqual(@as(u32, 24), rd32(&sec, @intCast(c.exfat_off_fat_lba)));
        try std.testing.expectEqual(@as(u32, 5), rd32(&sec, @intCast(c.exfat_off_root_clus)));
        try std.testing.expectEqual(g.bps_shift, sec[@as(usize, @intCast(c.exfat_off_bps_shift))]);
        try std.testing.expectEqual(g.spc_shift, sec[@as(usize, @intCast(c.exfat_off_spc_shift))]);
        try std.testing.expectEqual(@as(u16, @intCast(c.exfat_fmt_boot_sig)), @as(u16, sec[@as(usize, @intCast(c.exfat_foff_boot_sig))]) | (@as(u16, sec[@as(usize, @intCast(c.exfat_foff_boot_sig)) + 1]) << 8));
    }

    test "write boot lays the region and its backup" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        disk = @splat(@splat(0));
        st.fs_scratch = @splat(0);
        var g = geom4m();
        try std.testing.expectEqual(ut_ok, f.exfat_geometry(8192, &g));
        const be = backend();
        try std.testing.expectEqual(ut_ok, f.exfat_write_boot(&be, &g));
        // VBR at the partition base and its backup 12 sectors later.
        try std.testing.expectEqualSlices(u8, &disk[100], &disk[112]);
        try std.testing.expectEqualStrings("EXFAT   ", disk[100][@intCast(c.exfat_off_fsname)..][0..8]);
        try std.testing.expectEqual(@as(u8, 0x55), disk[100][@as(usize, @intCast(c.exfat_foff_boot_sig))]);
        try std.testing.expectEqual(@as(u8, 0xAA), disk[100][@as(usize, @intCast(c.exfat_foff_boot_sig)) + 1]);
        // Ext-boot sectors 1-8 carry the ext signature in the last four bytes.
        var s: u32 = @intCast(c.exfat_fmt_ext_first);
        while (s < @as(u32, @intCast(c.exfat_fmt_ext_first)) + @as(u32, @intCast(c.exfat_fmt_ext_count))) : (s += 1) {
            try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_ext_sig)), rd32(&disk[100 + s], 508));
        }
        // OEM + reserved are all zero.
        try std.testing.expectEqual(@as(u8, 0), disk[109][0]);
        try std.testing.expectEqual(@as(u8, 0), disk[110][511]);
        // Checksum sector: every word equals the final boot checksum, and the
        // backup copy matches.
        const cs_word = rd32(&disk[111], 0);
        try std.testing.expect(cs_word != 0);
        var i: usize = 0;
        while (i < 128) : (i += 1) {
            try std.testing.expectEqual(cs_word, rd32(&disk[111], i * 4));
        }
        try std.testing.expectEqualSlices(u8, &disk[111], &disk[123]);
        // Every boot sector landed twice: 24 writes for sectors 0-11.
    }

    test "write fat seeds media, EOC and the pre-allocated chains" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        disk = @splat(@splat(0));
        st.fs_scratch = @splat(0);
        var g = geom4m();
        try std.testing.expectEqual(ut_ok, f.exfat_geometry(8192, &g));
        const be = backend();
        try std.testing.expectEqual(ut_ok, f.exfat_write_fat(&be, &g));
        const fat = &disk[part_lba + g.fat_offset];
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_fat_media)), rd32(fat, 0));
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_fat_eoc)), rd32(fat, 4));
        // The bitmap chain is a single cluster (2) ending in EOC.
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_fat_eoc)), rd32(fat, 4 * g.upcase_cluster - 4));
        // The up-case chain links 3 -> 4 -> EOC.
        try std.testing.expectEqual(@as(u32, g.upcase_cluster + 1), rd32(fat, 4 * g.upcase_cluster));
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_fat_eoc)), rd32(fat, 4 * g.root_cluster - 4));
        // The root cluster ends in EOC and everything past it reads zero.
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_fat_eoc)), rd32(fat, 4 * g.root_cluster));
        try std.testing.expectEqual(@as(u32, 0), rd32(fat, 4 * (g.root_cluster + 1)));
        try std.testing.expectEqual(@as(u8, 0), fat[511]);
    }

    test "write bitmap marks the pre-allocated clusters" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        disk = @splat(@splat(0));
        st.fs_scratch = @splat(0);
        var g = geom4m();
        try std.testing.expectEqual(ut_ok, f.exfat_geometry(8192, &g));
        const be = backend();
        try std.testing.expectEqual(ut_ok, f.exfat_write_bitmap(&be, &g));
        const bmp = &disk[part_lba + g.heap_offset];
        // used_clusters = 4: the low nibble of byte 0, nothing else.
        try std.testing.expectEqual(@as(u8, 0x0F), bmp[0]);
        try std.testing.expectEqual(@as(u8, 0), bmp[1]);
        try std.testing.expectEqual(@as(u8, 0), bmp[127]);
    }

    test "label utf16 packs ASCII and clamps at eleven" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var buf: [22]u8 = @splat(0xAA);
        try std.testing.expectEqual(@as(u32, 5), f.exfat_label_utf16(&buf, "HELLO"));
        try std.testing.expectEqual(@as(u8, 'H'), buf[0]);
        try std.testing.expectEqual(@as(u8, 0), buf[1]);
        try std.testing.expectEqual(@as(u8, 'O'), buf[8]);
        try std.testing.expectEqual(@as(u8, 0), buf[9]);
        try std.testing.expectEqual(@as(u8, 0xAA), buf[10]); // untouched past the label
        try std.testing.expectEqual(@as(u32, 0), f.exfat_label_utf16(&buf, null));
        try std.testing.expectEqual(@as(u32, 11), f.exfat_label_utf16(&buf, "TWELVE CHARACTER"));
        try std.testing.expectEqual(@as(u8, 'R'), buf[20]); // the 11th unit's low byte
    }

    test "write root lays the three system entries and clears the cluster" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        disk = @splat(@splat(0));
        st.fs_scratch = @splat(0);
        var g = geom4m();
        try std.testing.expectEqual(ut_ok, f.exfat_geometry(8192, &g));
        const be = backend();
        try std.testing.expectEqual(ut_ok, f.exfat_write_root(&be, &g, 0xDEADBEEF, "VOL"));
        const root = &disk[part_lba + g.heap_offset + (g.root_cluster - 2) * g.spc];
        const off2: usize = @intCast(c.exfat_de_second);
        const off3: usize = @intCast(c.exfat_de_third);
        try std.testing.expectEqual(@as(u8, 0x81), root[0]);
        try std.testing.expectEqual(@as(u32, 2), rd32(root, @intCast(c.exfat_de_first_clus)));
        try std.testing.expectEqual(g.bitmap_bytes, rd32(root, @intCast(c.exfat_de_data_len)));
        try std.testing.expectEqual(@as(u8, 0x82), root[off2]);
        try std.testing.expectEqual(@as(u32, 0xDEADBEEF), rd32(root, off2 + @as(usize, @intCast(c.exfat_de_upc_csum))));
        try std.testing.expectEqual(g.upcase_cluster, rd32(root, off2 + @as(usize, @intCast(c.exfat_de_first_clus))));
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_upc_std_bytes)), rd32(root, off2 + @as(usize, @intCast(c.exfat_de_data_len))));
        try std.testing.expectEqual(@as(u8, 0x83), root[off3]);
        try std.testing.expectEqual(@as(u8, 3), root[off3 + 1]);
        try std.testing.expectEqual(@as(u8, 'V'), root[off3 + 2]);
        try std.testing.expectEqual(@as(u8, 0), root[off3 + 3]);
        // The whole cluster reads as end-of-directory past the entries.
        try std.testing.expectEqual(@as(u8, 0), root[95]);
        try std.testing.expectEqual(@as(u8, 0), root[511]);
        try std.testing.expectEqual(@as(u8, 0), disk[part_lba + g.heap_offset + (g.root_cluster - 2) * g.spc + 1][0]);
        try std.testing.expectEqual(@as(u8, 0), disk[part_lba + g.heap_offset + (g.root_cluster - 2) * g.spc + 7][511]);
    }

    test "lba to chs packs the conventional geometry" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var chs: [3]u8 = @splat(0);
        f.exfat_lba_to_chs(2048, &chs);
        // LBA 2048: cylinder 0, head 32, sector 33.
        try std.testing.expectEqual(@as(u8, 32), chs[0]);
        try std.testing.expectEqual(@as(u8, 33), chs[1]);
        try std.testing.expectEqual(@as(u8, 0), chs[2]);
        f.exfat_lba_to_chs(63, &chs);
        // LBA 63: head 1, sector 1, cylinder 0.
        try std.testing.expectEqual(@as(u8, 1), chs[0]);
        try std.testing.expectEqual(@as(u8, 1), chs[1]);
        // Past the CHS space: the universal overflow sentinel.
        f.exfat_lba_to_chs(@intCast(c.mbr_fmt_chs_max), &chs);
        try std.testing.expectEqual(@as(u8, @intCast(c.mbr_fmt_chs_ovf_h)), chs[0]);
        try std.testing.expectEqual(@as(u8, @intCast(c.mbr_fmt_chs_ovf_m)), chs[1]);
        try std.testing.expectEqual(@as(u8, @intCast(c.mbr_fmt_chs_ovf_l)), chs[2]);
    }

    test "write mbr stamps the signature and one exFAT entry" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        disk = @splat(@splat(0));
        st.fs_scratch = @splat(0);
        const be = backend();
        try std.testing.expectEqual(ut_ok, f.exfat_write_mbr(&be, bps, 2048, 65536));
        const m = &disk[0];
        const pe: usize = @intCast(c.mbr_fmt_part0_off);
        try std.testing.expectEqual(@as(u32, @as(u32, @intCast(c.mbr_fmt_disk_sig_base)) ^ 65536), rd32(m, @intCast(c.mbr_fmt_disk_sig_off)));
        try std.testing.expectEqual(@as(u8, @intCast(c.mbr_fmt_boot_none)), m[pe]);
        try std.testing.expectEqual(@as(u8, @intCast(c.mbr_fmt_type_exfat)), m[pe + 4]);
        try std.testing.expectEqual(@as(u32, 2048), rd32(m, pe + 8));
        try std.testing.expectEqual(@as(u32, 65536), rd32(m, pe + 12));
        try std.testing.expectEqual(@as(u8, 0x55), m[@as(usize, @intCast(c.exfat_foff_boot_sig))]);
        try std.testing.expectEqual(@as(u8, 0xAA), m[@as(usize, @intCast(c.exfat_foff_boot_sig)) + 1]);
    }

    test "fmt place sizes the partition and refuses the edges" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        const p = f.exfat_fmt_place(67584, bps).?;
        try std.testing.expectEqual(@as(u8, 9), p.bps_shift);
        try std.testing.expectEqual(@as(u32, 2048), p.part_lba);
        try std.testing.expectEqual(@as(u32, 65536), p.part_sectors);
        try std.testing.expect(f.exfat_fmt_place(67583, bps) == null); // below the minimum volume
        try std.testing.expect(f.exfat_fmt_place(4294969344, bps) == null); // past the MBR's 32-bit fields
    }

    test "priv exfat format lays the whole volume end to end" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        disk2 = @splat(@splat(0));
        st.fs_scratch = @splat(0);
        const be = backend2();
        try std.testing.expectEqual(ut_ok, f.exfat_format(&be, 67584, bps, "RA8VOL"));
        // MBR at LBA 0 with the exFAT entry.
        try std.testing.expectEqual(@as(u8, 0x07), disk2[0][@as(usize, @intCast(c.mbr_fmt_part0_off)) + 4]);
        // Boot region at the partition base, VBR == backup 12 sectors later.
        try std.testing.expectEqualStrings("EXFAT   ", disk2[2048][@intCast(c.exfat_off_fsname)..][0..8]);
        try std.testing.expectEqualSlices(u8, &disk2[2048], &disk2[2060]);
        var g = geom4m();
        try std.testing.expectEqual(ut_ok, f.exfat_geometry(65536, &g));
        // FAT seeded at fat_offset.
        const fat = &disk2[2048 + g.fat_offset];
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_fat_media)), rd32(fat, 0));
        try std.testing.expectEqual(@as(u32, @intCast(c.exfat_fmt_fat_eoc)), rd32(fat, 4));
        // Bitmap marked with the four pre-allocated clusters.
        try std.testing.expectEqual(@as(u8, 0x0F), disk2[2048 + g.heap_offset][0]);
        // Up-case table written at its cluster, first word 0x0000.
        const upc_lba = 2048 + g.heap_offset + (g.upcase_cluster - 2) * g.spc;
        try std.testing.expectEqual(@as(u8, 0x00), disk2[upc_lba][0]);
        try std.testing.expectEqual(@as(u8, 0x00), disk2[upc_lba][1]);
        // Root directory: three entries, and the up-case checksum matches the
        // canonical table's checksum.
        const root = &disk2[2048 + g.heap_offset + (g.root_cluster - 2) * g.spc];
        try std.testing.expectEqual(@as(u8, 0x81), root[0]);
        try std.testing.expectEqual(@as(u8, 0x82), root[32]);
        try std.testing.expectEqual(@as(u8, 0x83), root[64]);
        try std.testing.expectEqual(fs.upcase.exfat_upcase_checksum(), rd32(root, 36));
        try std.testing.expectEqual(@as(u8, 6), root[65]); // label character count
        try std.testing.expectEqual(@as(u8, 'R'), root[66]);
        try std.testing.expectEqual(@as(u8, 0), root[95]);
        try std.testing.expectEqual(@as(u8, 0), disk2[2048 + g.heap_offset + (g.root_cluster - 2) * g.spc + 1][0]);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};

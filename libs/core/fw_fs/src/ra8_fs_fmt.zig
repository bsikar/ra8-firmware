//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT12/16/32 formatter (mkfs) for the `fw_fs` adapter: geometry selection,
//! BPB/FSInfo construction, FAT seeding, and the region-clear helpers shared
//! with the exFAT formatter. Pure-Zig filesystem implementation.
//! (RA8FW-1121);

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_fat_bytes = @import("ra8_fs_fat_bytes.zig");
const fs_fat_core = @import("ra8_fs_fat_core.zig");
const fs_fat_state = @import("ra8_fs_fat_state.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

pub const ok: u16 = c.ra8_ok;
pub const err_invalid_size: u16 = c.ra8_err_invalid_size;

// Geometry + layout constants (ra8_fs_fat_types_internal, `fs_api.zig`).
const num_fats: u32 = @intCast(c.fmt_num_fats);
const resv_f16: u32 = @intCast(c.fmt_resv_f16);
const resv_f32: u32 = @intCast(c.fmt_resv_f32);
const spc_max: u32 = @intCast(c.fmt_spc_max);
const f32_entry_bytes: u32 = @intCast(c.fmt_fat32_entry_bytes);
const f16_entry_bytes: u32 = @intCast(c.fmt_fat16_entry_bytes);
const fat12_max: u32 = @intCast(c.cluster_count_fat12_max);
const fat16_max: u32 = @intCast(c.cluster_count_fat16_max);
const f32_clus_cap: u64 = @intCast(c.fmt_fat32_clus_cap);
const thr_260m: u64 = @intCast(c.fmt_f32_thr_260m);
const thr_8g: u64 = @intCast(c.fmt_f32_thr_8g);
const thr_16g: u64 = @intCast(c.fmt_f32_thr_16g);
const thr_32g: u64 = @intCast(c.fmt_f32_thr_32g);
const clus_512b: u5 = @intCast(c.fmt_f32_clus_512b);
const clus_4k: u5 = @intCast(c.fmt_f32_clus_4k);
const clus_8k: u5 = @intCast(c.fmt_f32_clus_8k);
const clus_16k: u5 = @intCast(c.fmt_f32_clus_16k);
const clus_32k: u5 = @intCast(c.fmt_f32_clus_32k);
const label_len: usize = @intCast(c.fmt_label_len);
const name_len: usize = @intCast(c.filename_base_len);
const sector_min: u32 = @intCast(c.ra8_fs_sector_min);
const word_mask: u64 = @intCast(c.word_mask);
const byte_mask: u8 = @intCast(c.byte_mask);

// Boot-sector offsets and constants.
const off_jmp0: usize = @intCast(c.fmt_off_jmp0);
const off_jmp1: usize = @intCast(c.fmt_off_jmp1);
const off_jmp2: usize = @intCast(c.fmt_off_jmp2);
const off_oem: usize = @intCast(c.fmt_off_oem);
const off_media: usize = @intCast(c.fmt_off_media);
const off_trk: usize = @intCast(c.fmt_off_sec_per_trk);
const off_heads: usize = @intCast(c.fmt_off_num_heads);
const off_f16_drvnum: usize = @intCast(c.fmt_off_f16_drvnum);
const off_f16_bootsig: usize = @intCast(c.fmt_off_f16_bootsig);
const off_f16_volid: usize = @intCast(c.fmt_off_f16_volid);
const off_f16_label: usize = @intCast(c.fmt_off_f16_label);
const off_f16_fstype: usize = @intCast(c.fmt_off_f16_fstype);
const off_f32_fsinfo: usize = @intCast(c.fmt_off_f32_fsinfo);
const off_f32_bkboot: usize = @intCast(c.fmt_off_f32_bkboot);
const off_f32_drvnum: usize = @intCast(c.fmt_off_f32_drvnum);
const off_f32_bootsig: usize = @intCast(c.fmt_off_f32_bootsig);
const off_f32_volid: usize = @intCast(c.fmt_off_f32_volid);
const off_f32_label: usize = @intCast(c.fmt_off_f32_label);
const off_f32_fstype: usize = @intCast(c.fmt_off_f32_fstype);
const bps_off: usize = @intCast(c.bpb_off_bytes_per_sec);
const spc_off: usize = @intCast(c.bpb_off_sec_per_clus);
const rsvd_off: usize = @intCast(c.bpb_off_rsvd_sec_cnt);
const nfats_off: usize = @intCast(c.bpb_off_num_fats);
const rootent_off: usize = @intCast(c.bpb_off_root_ent_cnt);
const tot16_off: usize = @intCast(c.bpb_off_tot_sec_16);
const fatsz16_off: usize = @intCast(c.bpb_off_fat_sz_16);
const tot32_off: usize = @intCast(c.bpb_off_tot_sec_32);
const fatsz32_off: usize = @intCast(c.bpb_off_fat_sz_32);
const rootclus_off: usize = @intCast(c.bpb_off_root_clus);
const sig_lo_off: usize = @intCast(c.bpb_off_signature_lo);
const sig_hi_off: usize = @intCast(c.bpb_off_signature_hi);
const sig_lo: u8 = @intCast(c.bpb_sig_lo);
const sig_hi: u8 = @intCast(c.bpb_sig_hi);
const media: u32 = @intCast(c.fmt_media_fixed);
const media_byte: u8 = @intCast(c.fmt_media_fixed);
const drvnum_hd: u8 = @intCast(c.fmt_drvnum_hd);
const ext_bootsig: u8 = @intCast(c.fmt_ext_bootsig);
const sec_per_trk: u16 = @intCast(c.fmt_sec_per_trk);
const num_heads: u16 = @intCast(c.fmt_num_heads);
const root_clus_f32: u32 = @intCast(c.fmt_root_clus_f32);
const fsinfo_lba: u64 = @intCast(c.fmt_fsinfo_sector);
const bkboot_lba: u64 = @intCast(c.fmt_bkboot_sector);
const volid_base: u32 = @intCast(c.fmt_volid_base);
const jmp0: u8 = @intCast(c.fmt_jmp_byte0);
const jmp1: u8 = @intCast(c.fmt_jmp_byte1);
const jmp2: u8 = @intCast(c.fmt_jmp_byte2);
const fsi_lead_off: usize = @intCast(c.fmt_fsi_off_lead);
const fsi_struct_off: usize = @intCast(c.fmt_fsi_off_struct);
const fsi_free_off: usize = @intCast(c.fmt_fsi_off_free);
const fsi_nxt_off: usize = @intCast(c.fmt_fsi_off_nxtfree);
const fsi_trail_off: usize = @intCast(c.fmt_fsi_off_trail);
const fsi_lead_sig: u32 = @intCast(c.fmt_fsi_lead_sig);
const fsi_struct_sig: u32 = @intCast(c.fmt_fsi_struct_sig);
const fsi_trail_sig: u32 = @intCast(c.fmt_fsi_trail_sig);
const fsi_unknown: u32 = @intCast(c.fmt_fsi_unknown);
const f32_nxt_free: u32 = @intCast(c.fmt_fat32_nxt_free);
const eoc_min_fat16: u32 = @intCast(c.cluster_eoc_min_fat16);
const eoc_min_fat32: u32 = @intCast(c.cluster_eoc_min_fat32);
const eoc_write_fat16: u16 = @intCast(c.cluster_eoc_write_fat16);
const eoc_write_fat32: u32 = @intCast(c.cluster_eoc_write_fat32);

const Geom = c.FsFmtGeom;
const Backend = c.FsBackend;

/// All-zero source for the chunked FAT/root wipe (read-only, in flash).
const zero_chunk: [16384]u8 = @splat(0);

pub fn fmt_reserved_for(vol_type: c.FsType) u32 {
    return if (vol_type == c.ra8_fs_type_fat32) resv_f32 else resv_f16;
}

/// FAT entries per DEVICE sector for the trial cluster size, plus the resulting
/// data-cluster count. Mirrors the mount-side geometry: subtracts the reserved,
/// FAT, and fixed-root regions, then divides the remaining data sectors by `spc`.
fn clustersFor(g: *const Geom, spc: u32, out_fatsz: *u32) u64 {
    const entry_bytes: u32 = if (g.type == c.ra8_fs_type_fat32) f32_entry_bytes else f16_entry_bytes;
    const entry_cap: u64 = @divTrunc(g.bytes_per_sector, entry_bytes);
    const overhead: u64 = @as(u64, g.reserved_sectors) + g.root_sectors;
    if (g.total_sectors <= overhead) {
        out_fatsz.* = 0;
        return 0;
    }
    const avail: u64 = g.total_sectors - overhead;
    const denom: u64 = (entry_cap * spc) + num_fats;
    const fatsz: u64 = (avail + denom - 1) / denom;
    out_fatsz.* = @intCast(fatsz);
    const fat_total: u64 = @as(u64, num_fats) * fatsz;
    if (avail <= fat_total) {
        return 0;
    }
    return (avail - fat_total) / spc;
}

/// MS FAT spec sec 3.5 thresholds: FAT12 < 4085, FAT16 4085..65524,
/// FAT32 65525..fmt_fat32_clus_cap.
fn countInBand(vol_type: c.FsType, count: u64) bool {
    if (vol_type == c.ra8_fs_type_fat12) {
        return count < fat12_max;
    }
    if (vol_type == c.ra8_fs_type_fat16) {
        return (count >= fat12_max) and (count < fat16_max);
    }
    return (count >= fat16_max) and (count <= f32_clus_cap);
}

/// log2 of a power-of-two value. Loop-counted rather than a builtin, so the
/// host tests and every cross toolchain agree byte-for-byte.
fn log2(v: u32) u32 {
    var r: u32 = 0;
    var w = v;
    while (w > 1) : (w >>= 1) {
        r += 1;
    }
    return r;
}

/// Default FAT32 cluster size for a device, per the MS DskSzToSecPerClus
/// table (fatgen103 sec 3.3): the starting cluster size for the auto-sweep.
/// The table's thresholds are 512-byte-sector counts and its picks are cluster
/// BYTES, both converted through the device's real sector size.
fn fat32DefaultSpc(total_sectors: u64, bps: u32) u32 {
    const bps_shift: u5 = @intCast(log2(bps));
    const half: u5 = @intCast(bps_shift - log2(sector_min));
    const total_512: u64 = total_sectors << half;
    var clus_shift: u5 = clus_32k;
    if (total_512 <= thr_260m) {
        clus_shift = clus_512b;
    } else if (total_512 <= thr_8g) {
        clus_shift = clus_4k;
    } else if (total_512 <= thr_16g) {
        clus_shift = clus_8k;
    } else if (total_512 <= thr_32g) {
        clus_shift = clus_16k;
    }
    if (clus_shift <= bps_shift) {
        return 1;
    }
    const up: u5 = @intCast(clus_shift - bps_shift);
    return @as(u32, 1) << up;
}

/// Resolve the on-disk geometry for a format run: sweep sectors-per-cluster
/// (starting at the MS-table default for FAT32, the minimum for FAT12/16)
/// until the cluster count lands in the type's valid band. A size the FAT
/// BPB's 32-bit fields cannot describe fails cleanly (exFAT is the choice
/// there). Caller pre-fills type, totals, sector size, and the reserved /
/// fixed-root spans (reserved via `fmt_reserved_for()`).
pub fn fmt_choose_geometry(g: *Geom, spc_hint: u32) u16 {
    if (g.total_sectors > std.math.maxInt(u32)) {
        return err_invalid_size;
    }
    const auto_mode = (spc_hint == 0);
    var spc: u32 = spc_hint;
    if (auto_mode) {
        spc = if (g.type == c.ra8_fs_type_fat32)
            fat32DefaultSpc(g.total_sectors, g.bytes_per_sector)
        else
            1;
    }
    var guard: u32 = 0;
    while (guard <= spc_max) : (guard += 1) {
        var fatsz: u32 = 0;
        const count = clustersFor(g, spc, &fatsz);
        if (countInBand(g.type, count)) {
            g.sectors_per_cluster = spc;
            g.fat_size_sectors = fatsz;
            g.count_of_clusters = @intCast(count);
            return ok;
        }
        if (!auto_mode or spc >= spc_max) {
            return err_invalid_size;
        }
        spc *= 2;
    }
    return err_invalid_size;
}

/// Write the shared boot prologue (jump + OEM) into the scratch sector.
fn bootPrologue(sec: []u8) void {
    sec[off_jmp0] = jmp0;
    sec[off_jmp1] = jmp1;
    sec[off_jmp2] = jmp2;
    @memcpy(sec[off_oem..][0..name_len], "MSDOS5.0");
}

/// An unlabelled FAT volume stores the spec sentinel "NO NAME ", never
/// zeros and never a bare run of spaces: fsck.fat reads a blank BS_VolLab as a
/// corrupt label and strips it on sight. A null or empty label therefore
/// resolves to that sentinel before padding.
pub fn fmt_label_field(dst: [*]u8, label: ?[*:0]const u8) void {
    var eff: []const u8 = "NO NAME";
    if (label) |l| {
        if (l[0] != 0) eff = std.mem.span(l);
    }
    var past_end = false;
    var i: usize = 0;
    while (i < label_len) : (i += 1) {
        if (!past_end and i >= eff.len) {
            past_end = true;
        }
        dst[i] = if (past_end) ' ' else eff[i];
    }
}

/// Write the totals/FAT-size pair into the BPB, choosing 16- vs 32-bit fields.
/// Larger values spill to the 32-bit fields with the 16-bit field left zero
/// (FAT12/16); FAT32 always uses the 32-bit fields.
fn writeTotals(sec: []u8, g: *const Geom) void {
    if (g.type == c.ra8_fs_type_fat32) {
        fs_fat_core.wr32(sec[tot32_off..].ptr, @truncate(g.total_sectors));
        fs_fat_core.wr32(sec[fatsz32_off..].ptr, g.fat_size_sectors);
        return;
    }
    if (g.total_sectors <= word_mask) {
        fs_prim.wr16(sec[tot16_off..].ptr, @intCast(g.total_sectors));
    } else {
        fs_fat_core.wr32(sec[tot32_off..].ptr, @truncate(g.total_sectors));
    }
    fs_prim.wr16(sec[fatsz16_off..].ptr, @intCast(g.fat_size_sectors));
}

/// Build the FAT12/FAT16 boot sector: full BPB, extended boot signature with
/// volume serial + label, the "FAT12 "/"FAT16 " type string, 0x55AA.
fn buildBpbF16(sec: []u8, g: *const Geom, label: ?[*:0]const u8) void {
    bootPrologue(sec);
    fs_prim.wr16(sec[bps_off..].ptr, @intCast(g.bytes_per_sector));
    sec[spc_off] = @intCast(g.sectors_per_cluster);
    fs_prim.wr16(sec[rsvd_off..].ptr, @intCast(g.reserved_sectors));
    sec[nfats_off] = @intCast(num_fats);
    fs_prim.wr16(sec[rootent_off..].ptr, @intCast(g.root_entries));
    sec[off_media] = media_byte;
    writeTotals(sec, g);
    fs_prim.wr16(sec[off_trk..].ptr, sec_per_trk);
    fs_prim.wr16(sec[off_heads..].ptr, num_heads);
    sec[off_f16_drvnum] = drvnum_hd;
    sec[off_f16_bootsig] = ext_bootsig;
    fs_fat_core.wr32(sec[off_f16_volid..].ptr, volid_base | @as(u32, @truncate(g.total_sectors)));
    fmt_label_field(sec[off_f16_label..].ptr, label);
    const t12 = "FAT12   ";
    const t16 = "FAT16   ";
    @memcpy(sec[off_f16_fstype..][0..name_len], if (g.type == c.ra8_fs_type_fat12) t12 else t16);
    sec[sig_lo_off] = sig_lo;
    sec[sig_hi_off] = sig_hi;
}

/// Build the FAT32 boot sector: zero root entries, 32-bit totals + FAT size,
/// root cluster 2, FSInfo + backup-boot locations, signature + label.
fn buildBpbF32(sec: []u8, g: *const Geom, label: ?[*:0]const u8) void {
    bootPrologue(sec);
    fs_prim.wr16(sec[bps_off..].ptr, @intCast(g.bytes_per_sector));
    sec[spc_off] = @intCast(g.sectors_per_cluster);
    fs_prim.wr16(sec[rsvd_off..].ptr, @intCast(g.reserved_sectors));
    sec[nfats_off] = @intCast(num_fats);
    sec[off_media] = media_byte;
    writeTotals(sec, g);
    fs_prim.wr16(sec[off_trk..].ptr, sec_per_trk);
    fs_prim.wr16(sec[off_heads..].ptr, num_heads);
    fs_fat_core.wr32(sec[rootclus_off..].ptr, root_clus_f32);
    fs_prim.wr16(sec[off_f32_fsinfo..].ptr, @intCast(fsinfo_lba));
    fs_prim.wr16(sec[off_f32_bkboot..].ptr, @intCast(bkboot_lba));
    sec[off_f32_drvnum] = drvnum_hd;
    sec[off_f32_bootsig] = ext_bootsig;
    fs_fat_core.wr32(sec[off_f32_volid..].ptr, volid_base | @as(u32, @truncate(g.total_sectors)));
    fmt_label_field(sec[off_f32_label..].ptr, label);
    @memcpy(sec[off_f32_fstype..][0..name_len], "FAT32   ");
    sec[sig_lo_off] = sig_lo;
    sec[sig_hi_off] = sig_hi;
}

/// Zero a run of sectors on the backend in multi-sector chunks, so an SD
/// backend clears the whole region with CMD25 multi-block writes instead of
/// one slow CMD24 per sector (a 32 MB FAT on a 128 GB card drops from minutes
/// to seconds). Bounded by the caller's count; first failed write aborts.
fn zeroRun(backend: *const Backend, lba: u64, count: u64, bps: u32) u16 {
    const chunk_sectors: u32 = @as(u32, zero_chunk.len) / bps;
    var done: u64 = 0;
    while (done < count) {
        var chunk: u32 = chunk_sectors;
        if (chunk > count - done) {
            chunk = @intCast(count - done);
        }
        const write_fn = backend.write_block orelse return c.ra8_err_null_ptr;
        const err = write_fn(backend.ctx, lba + done, chunk, &zero_chunk);
        if (err != ok) {
            return err;
        }
        done += chunk;
    }
    return ok;
}

/// Zero a region when the backend cannot guarantee zero-after-erase. Erase the
/// whole span in one go when the card guarantees a zero read-back, else stream
/// zeros in chunks.
pub fn fmt_clear_region(backend: *const Backend, lba: u64, count: u64, bps: u32) u16 {
    if (backend.erase_blocks) |erase| {
        if (erase(backend.ctx, lba, count) == ok) {
            return ok;
        }
    }
    return zeroRun(backend, lba, count, bps);
}

/// Seed the reserved FAT entries (and FAT32 root-cluster EOC) per copy:
/// FAT[0] (media descriptor in the low byte, rest 1-bits), FAT[1] (clean
/// end-of-chain), plus FAT[2] on FAT32 marking the root cluster EOC.
fn seedFats(backend: *const Backend, g: *const Geom) u16 {
    const scratch: [*]u8 = &fs_fat_state.fs_scratch;
    @memset(scratch[0..g.bytes_per_sector], 0);
    if (g.type == c.ra8_fs_type_fat32) {
        fs_fat_core.wr32(scratch, eoc_min_fat32 | media);
        fs_fat_core.wr32(scratch + 4, eoc_write_fat32);
        fs_fat_core.wr32(scratch + 8, eoc_write_fat32);
    } else if (g.type == c.ra8_fs_type_fat16) {
        fs_prim.wr16(scratch, @intCast(eoc_min_fat16 | media));
        fs_prim.wr16(scratch + 2, eoc_write_fat16);
    } else {
        // FAT12: 1.5-byte entries. FAT[0]=0xF<media>, FAT[1]=0xFFF, packed LE.
        scratch[0] = media_byte;
        scratch[1] = byte_mask;
        scratch[2] = byte_mask;
    }
    var f: u32 = 0;
    while (f < num_fats) : (f += 1) {
        const fat_lba: u64 = @as(u64, g.reserved_sectors) + @as(u64, f) * g.fat_size_sectors;
        const write_fn = backend.write_block orelse return c.ra8_err_null_ptr;
        const err = write_fn(backend.ctx, fat_lba, 1, scratch);
        if (err != ok) {
            return err;
        }
    }
    return ok;
}

/// Write the FAT32 FSInfo sector (lead/struct/trail signatures plus a
/// best-effort free count + next-free hint) and copy the boot sector to the
/// backup location. No-op for FAT12/16.
fn writeFsinfo(backend: *const Backend, g: *const Geom, boot: [*]const u8) u16 {
    if (g.type != c.ra8_fs_type_fat32) {
        return ok;
    }
    const scratch: [*]u8 = &fs_fat_state.fs_scratch;
    @memset(scratch[0..g.bytes_per_sector], 0);
    fs_fat_core.wr32(scratch + fsi_lead_off, fsi_lead_sig);
    fs_fat_core.wr32(scratch + fsi_struct_off, fsi_struct_sig);
    const free_count: u32 = if (g.count_of_clusters > 0) g.count_of_clusters - 1 else fsi_unknown;
    fs_fat_core.wr32(scratch + fsi_free_off, free_count);
    fs_fat_core.wr32(scratch + fsi_nxt_off, f32_nxt_free);
    fs_fat_core.wr32(scratch + fsi_trail_off, fsi_trail_sig);
    const write_fn = backend.write_block orelse return c.ra8_err_null_ptr;
    const err = write_fn(backend.ctx, fsinfo_lba, 1, scratch);
    if (err != ok) {
        return err;
    }
    return write_fn(backend.ctx, bkboot_lba, 1, boot);
}

/// A sectors-per-cluster hint is valid when 0 (auto), or a power of two in
/// 1..fmt_spc_max.
pub fn fmt_spc_valid(spc: u8) bool {
    if (spc == 0) {
        return true;
    }
    if (spc > spc_max) {
        return false;
    }
    const wide: u32 = spc;
    return (wide & (wide - 1)) == 0;
}

/// Lay a fresh volume down: build the boot sector, clear the FAT region plus
/// the (contiguous) root region BEFORE any metadata write (so an erase that
/// rounds into the reserved region cannot clobber what is written below), then
/// write the boot sector, seed each FAT copy's first sector, and lay the
/// FAT32 FSInfo + backup boot.
pub fn fmt_emit_volume(backend: *const Backend, g: *const Geom, label: ?[*:0]const u8) u16 {
    const boot: [*]u8 = fs_fat_bytes.sec_walk();
    @memset(boot[0..g.bytes_per_sector], 0);
    if (g.type == c.ra8_fs_type_fat32) {
        buildBpbF32(boot[0..g.bytes_per_sector], g, label);
    } else {
        buildBpbF16(boot[0..g.bytes_per_sector], g, label);
    }
    const fat_total: u64 = @as(u64, num_fats) * g.fat_size_sectors;
    const root_span: u64 = if (g.type == c.ra8_fs_type_fat32) g.sectors_per_cluster else g.root_sectors;
    var err = fmt_clear_region(backend, g.reserved_sectors, fat_total + root_span, g.bytes_per_sector);
    if (err != ok) {
        return err;
    }
    const write_fn = backend.write_block orelse return c.ra8_err_null_ptr;
    err = write_fn(backend.ctx, 0, 1, boot);
    if (err != ok) {
        return err;
    }
    err = seedFats(backend, g);
    if (err != ok) {
        return err;
    }
    return writeFsinfo(backend, g, boot);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // fw_fs fmt (mkfs) on FAT12/16/32 (RA8FW-1121), against the walker fakes.

    const fs = @import("root.zig");
    const fmt = fs.fmt;
    comptime {
        _ = @import("fs_walker_fake.zig");
    }

    const fat12: c.FsType = c.ra8_fs_type_fat12;
    const fat16: c.FsType = c.ra8_fs_type_fat16;
    const fat32: c.FsType = c.ra8_fs_type_fat32;

    fn geomFor(vol_type: c.FsType, total_sectors: u64, bps: u32, root_entries: u32, root_sectors: u32) c.FsFmtGeom {
        var g: c.FsFmtGeom = .{};
        g.type = vol_type;
        g.total_sectors = total_sectors;
        g.bytes_per_sector = bps;
        g.root_entries = root_entries;
        g.root_sectors = root_sectors;
        g.reserved_sectors = fmt.fmt_reserved_for(vol_type);
        return g;
    }

    test "reserved-sector count follows the type" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        try std.testing.expectEqual(@as(u32, 32), fmt.fmt_reserved_for(fat32));
        try std.testing.expectEqual(@as(u32, 1), fmt.fmt_reserved_for(fat16));
        try std.testing.expectEqual(@as(u32, 1), fmt.fmt_reserved_for(fat12));
    }

    test "spc hint validity" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        try std.testing.expect(fmt.fmt_spc_valid(0));
        try std.testing.expect(fmt.fmt_spc_valid(1));
        try std.testing.expect(fmt.fmt_spc_valid(2));
        try std.testing.expect(fmt.fmt_spc_valid(64));
        try std.testing.expect(!fmt.fmt_spc_valid(3));
        try std.testing.expect(!fmt.fmt_spc_valid(128));
    }

    test "label field pads, or writes the NO NAME sentinel" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var buf: [11]u8 = undefined;
        fmt.fmt_label_field(&buf, "BRIGHTON");
        try std.testing.expectEqualStrings("BRIGHTON   ", &buf);
        fmt.fmt_label_field(&buf, "");
        try std.testing.expectEqualStrings("NO NAME    ", &buf);
        fmt.fmt_label_field(&buf, null);
        try std.testing.expectEqualStrings("NO NAME    ", &buf);
        fmt.fmt_label_field(&buf, "THIS LABEL IS TOO LONG");
        try std.testing.expectEqualStrings("THIS LABEL ", &buf);
    }

    test "FAT16 auto geometry sweeps from the minimum cluster" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        // 8 MB card, 512-byte sectors, 512-entry root: spc=1 fits the FAT16 band.
        var g = geomFor(fat16, 16384, 512, 512, 32);
        try std.testing.expectEqual(fmt.ok, fmt.fmt_choose_geometry(&g, 0));
        try std.testing.expectEqual(@as(u32, 1), g.sectors_per_cluster);
        try std.testing.expectEqual(@as(u32, 64), g.fat_size_sectors);
        try std.testing.expectEqual(@as(u32, 16223), g.count_of_clusters);
    }

    test "FAT16 with a pinned cluster honors the hint" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var g = geomFor(fat16, 16384, 512, 512, 32);
        try std.testing.expectEqual(fmt.ok, fmt.fmt_choose_geometry(&g, 2));
        try std.testing.expectEqual(@as(u32, 2), g.sectors_per_cluster);
        try std.testing.expectEqual(@as(u32, 32), g.fat_size_sectors);
        try std.testing.expectEqual(@as(u32, 8143), g.count_of_clusters);
    }

    test "FAT32 starts the sweep at the MS-table cluster" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        // 128 MB card: table tier says 512-byte clusters, so spc=1.
        var g = geomFor(fat32, 262144, 512, 0, 0);
        try std.testing.expectEqual(fmt.ok, fmt.fmt_choose_geometry(&g, 0));
        try std.testing.expectEqual(@as(u32, 1), g.sectors_per_cluster);
        try std.testing.expectEqual(@as(u32, 2017), g.fat_size_sectors);
        try std.testing.expectEqual(@as(u32, 258078), g.count_of_clusters);
    }

    test "FAT32 8 GB card lands on 4 KB clusters" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var g = geomFor(fat32, 16777216, 512, 0, 0);
        try std.testing.expectEqual(fmt.ok, fmt.fmt_choose_geometry(&g, 0));
        try std.testing.expectEqual(@as(u32, 8), g.sectors_per_cluster);
        try std.testing.expectEqual(@as(u32, 16353), g.fat_size_sectors);
        try std.testing.expectEqual(@as(u32, 2093059), g.count_of_clusters);
    }

    test "too-small and undescribable devices fail cleanly" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var g = geomFor(fat16, 1000, 512, 512, 32);
        try std.testing.expectEqual(fmt.err_invalid_size, fmt.fmt_choose_geometry(&g, 0));
        var h = geomFor(fat32, 4294967296, 512, 0, 0);
        try std.testing.expectEqual(fmt.err_invalid_size, fmt.fmt_choose_geometry(&h, 0));
    }

    // A 100-sector fake disk, 512-byte sectors.
    const Disk = struct {
        data: [100 * 512]u8 = undefined,
        writes: u32 = 0,
        fail_at: ?u32 = null,
    };

    fn writeBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
        const d: *Disk = @ptrCast(@alignCast(ctx.?));
        if (d.fail_at) |f| if (d.writes == f) return c.ra8_err_hw_error;
        const at: usize = @intCast(lba * 512);
        @memcpy(d.data[at..][0 .. count * 512], buf[0 .. count * 512]);
        d.writes += 1;
        return fmt.ok;
    }

    fn backendFor(d: *Disk) c.FsBackend {
        var b: c.FsBackend = .{};
        b.ctx = d;
        b.write_block = writeBlock;
        return b;
    }

    test "emit_volume lays boot, seeds, FSInfo and backup on FAT32" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var d = Disk{};
        @memset(&d.data, 0xAA);
        const b = backendFor(&d);
        // Hand-built geometry on the cleared-span size: 32 reserved, two 4-sector
        // FAT copies, one root cluster.
        var g = geomFor(fat32, 100, 512, 0, 0);
        g.sectors_per_cluster = 1;
        g.fat_size_sectors = 4;
        g.reserved_sectors = 32;
        g.count_of_clusters = 60;
        try std.testing.expectEqual(fmt.ok, fmt.fmt_emit_volume(&b, &g, null));

        const boot = d.data[0..512];
        try std.testing.expectEqual(@as(u8, 0xEB), boot[0]);
        try std.testing.expectEqual(@as(u8, 0x58), boot[1]);
        try std.testing.expectEqual(@as(u8, 0x90), boot[2]);
        try std.testing.expectEqualStrings("MSDOS5.0", boot[3..11]);
        try std.testing.expectEqual(@as(u16, 512), std.mem.readInt(u16, boot[11..13], .little));
        try std.testing.expectEqual(@as(u8, 1), boot[13]);
        try std.testing.expectEqual(@as(u16, 32), std.mem.readInt(u16, boot[14..16], .little));
        try std.testing.expectEqual(@as(u8, 2), boot[16]);
        try std.testing.expectEqual(@as(u32, 100), std.mem.readInt(u32, boot[32..36], .little));
        try std.testing.expectEqual(@as(u32, 4), std.mem.readInt(u32, boot[36..40], .little));
        try std.testing.expectEqual(@as(u32, 2), std.mem.readInt(u32, boot[44..48], .little));
        try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, boot[48..50], .little));
        try std.testing.expectEqual(@as(u16, 6), std.mem.readInt(u16, boot[50..52], .little));
        try std.testing.expectEqual(@as(u8, 0x29), boot[66]);
        try std.testing.expectEqual(@as(u32, 0x52A8D264), std.mem.readInt(u32, boot[67..71], .little));
        try std.testing.expectEqualStrings("NO NAME    ", boot[71..82]);
        try std.testing.expectEqualStrings("FAT32   ", boot[82..90]);
        try std.testing.expectEqual(@as(u8, 0x55), boot[510]);
        try std.testing.expectEqual(@as(u8, 0xAA), boot[511]);

        // FAT seeds in both copies: FAT[0]=0x0FFFFFF8, FAT[1]=FAT[2]=0x0FFFFFFF.
        for ([_]usize{ 32, 36 }) |fat_lba| {
            const fat = d.data[fat_lba * 512 ..][0..12];
            try std.testing.expectEqualSlices(u8, &.{ 0xF8, 0xFF, 0xFF, 0x0F, 0xFF, 0xFF, 0xFF, 0x0F, 0xFF, 0xFF, 0xFF, 0x0F }, fat);
        }

        // FSInfo: lead + struct signatures, free count 59, next-free 3, trail.
        const fsi = d.data[512..][0..512];
        try std.testing.expectEqual(@as(u32, 0x41615252), std.mem.readInt(u32, fsi[0..4], .little));
        try std.testing.expectEqual(@as(u32, 0x61417272), std.mem.readInt(u32, fsi[484..488], .little));
        try std.testing.expectEqual(@as(u32, 59), std.mem.readInt(u32, fsi[488..492], .little));
        try std.testing.expectEqual(@as(u32, 3), std.mem.readInt(u32, fsi[492..496], .little));
        try std.testing.expectEqual(@as(u32, 0xAA550000), std.mem.readInt(u32, fsi[508..512], .little));

        // Backup boot matches the live boot sector.
        try std.testing.expectEqualSlices(u8, boot, d.data[6 * 512 ..][0..512]);

        // The clear span (reserved..reserved+2*4+1) is zero; past it is untouched.
        // Seed sectors carry the FAT[0]/[1]/[2] words; everything else is zero.
        for ([_]usize{ 32, 36 }) |fat_lba| {
            const fat = d.data[fat_lba * 512 ..][0..512];
            for (fat[12..]) |x| try std.testing.expectEqual(@as(u8, 0), x);
        }
        for ([_]usize{ 33, 34, 35, 37, 38, 39, 40 }) |lba| {
            for (d.data[lba * 512 ..][0..512]) |x| try std.testing.expectEqual(@as(u8, 0), x);
        }
        for (d.data[50 * 512 ..][0..512]) |x| try std.testing.expectEqual(@as(u8, 0xAA), x);
    }

    test "emit_volume stops at the first failed write" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        var d = Disk{ .fail_at = 2 };
        const b = backendFor(&d);
        var g = geomFor(fat32, 100, 512, 0, 0);
        g.sectors_per_cluster = 1;
        g.fat_size_sectors = 4;
        g.reserved_sectors = 32;
        g.count_of_clusters = 60;
        const rc = fmt.fmt_emit_volume(&b, &g, null);
        try std.testing.expect(rc != fmt.ok);
        try std.testing.expectEqual(@as(u32, 2), d.writes);
    }
};

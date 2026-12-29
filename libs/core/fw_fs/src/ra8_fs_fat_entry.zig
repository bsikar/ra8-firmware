//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FAT entry access: read or write one FAT entry for any of the four flavours,
//! plus the cluster-to-LBA mapping.
//!
//! Pure-Zig FAT/exFAT implementation.
//! removes. MS FAT spec v1.03, Dec 6 2000; NASA Rules 2/3/5/7: one static
//! scratch sector (two when a FAT12 entry straddles a sector boundary), zero
//! malloc, every loop bounded by the mount geometry.
//!
//! Sector I/O goes through the primitive module; the FAT sector cache stays in
//! the allocator module and is reached over the same ABI every other module
//! uses. The two scratch sectors below carry the old arena roles locally.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const prim = @import("ra8_fs_fat_prim.zig");
const core = @import("ra8_fs_fat_core.zig");
/// Scratch sectors, the same fixed-role discipline the C arena uses: one
/// buffer for the entry sector, a second when a FAT12 entry straddles two
/// sectors. Static because 4 KiB frames do not belong on firmware stacks.
var scratch_sector: [c.ra8_fs_sector_max]u8 = @splat(0);
var scratch_sector2: [c.ra8_fs_sector_max]u8 = @splat(0);

const alloc = @import("ra8_fs_alloc.zig");

const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;
const first_data: u32 = c.cluster_first_data;
const fat12_value_mask: u16 = c.fat12_value_mask;
const fat12_low_nibble_mask: u16 = c.fat12_low_nibble_mask;
const fat12_high_nibble_mask: u16 = c.fat12_high_nibble_mask;
const fat32_mask: u32 = c.cluster_mask_fat32;
const word_mask: u16 = c.word_mask;

fn fatSectorRead(m: *const Mount, lba: u64, buf: [*]u8) u16 {
    return alloc.fat_sector_read(@ptrCast(m), lba, @ptrCast(buf));
}

fn fatSectorWrote(m: *const Mount, buf: [*]const u8, lba: u64) void {
    alloc.fat_sector_wrote(@ptrCast(m), @ptrCast(buf), lba);
}

/// Byte offset of a cluster's FAT entry inside the FAT region. exFAT and FAT32
/// entries are 4 bytes; on an exFAT volume near the 2^32-cluster ceiling the
/// product exceeds 32 bits, which is why this returns 64 bits.
fn fatEntryOffset(m: *const Mount, cluster: u32) u64 {
    const clus: u64 = cluster;
    if (m.*.type == c.ra8_fs_type_fat12) {
        return clus + clus / 2;
    }
    if (m.*.type == c.ra8_fs_type_fat16) {
        return clus * 2;
    }
    return clus * 4;
}

/// Read one FAT entry. MS FAT spec sec 4.1: a FAT12 entry is 12 bits that may
/// straddle a sector boundary, so the second byte is read from the next
/// sector; FAT32's top four bits are reserved and masked off, while exFAT
/// entries are full 32-bit values, because masking there would fold the
/// end-of-chain marker 0xFFFFFFFF down to 0x0FFFFFFF.
pub fn fat_get(m: *const Mount, cluster: u32, out_value: *u32) u16 {
    const bps64: u64 = prim.bps(m);
    if (bps64 == 0 or cluster < c.cluster_first_data or (cluster - c.cluster_first_data) >= m.*.count_of_clusters) {
        return c.ra8_err_protocol_error;
    }
    const fat_offset = fatEntryOffset(m, cluster);
    const sec_rel = fat_offset / bps64;
    if (sec_rel >= m.*.fat_size_sectors) return c.ra8_err_protocol_error;
    const sec_num: u64 = m.*.first_fat_lba + sec_rel;
    const sec_off: u32 = @intCast(fat_offset % bps64);

    const buf: [*]u8 = &scratch_sector;
    const err = fatSectorRead(m, sec_num, buf);
    if (err != ok) {
        return err;
    }

    var v: u32 = 0;
    if (m.*.type == c.ra8_fs_type_fat12) {
        const b0: u8 = buf[sec_off];
        var b1: u8 = 0;
        if (sec_off + 1 < bps64) {
            b1 = buf[sec_off + 1];
        } else {
            if (sec_rel + 1 >= m.*.fat_size_sectors) return c.ra8_err_protocol_error;
            const buf2: [*]u8 = &scratch_sector2;
            const err2 = fatSectorRead(m, sec_num + 1, buf2);
            if (err2 != ok) {
                return err2;
            }
            b1 = buf2[0];
        }
        const raw: u16 = @as(u16, b0) | (@as(u16, b1) << 8);
        if ((cluster & 1) != 0) {
            v = @as(u32, raw) >> 4;
        } else {
            v = @as(u32, raw) & fat12_value_mask;
        }
    } else if (m.*.type == c.ra8_fs_type_fat16) {
        v = prim.rd16(buf + sec_off);
    } else if (m.*.type == c.ra8_fs_type_exfat) {
        v = prim.rd32(buf + sec_off);
    } else {
        v = prim.rd32(buf + sec_off) & fat32_mask;
    }

    out_value.* = v;
    return ok;
}

/// Write-back half of the FAT12 setter: commit one sector, or both when the
/// entry straddles, and refresh the cache so a later read of either is served
/// from memory rather than the device.
fn fat12Store(m: *const Mount, buf: [*]u8, buf2: [*]u8, sec_num: u64, straddle: bool) u16 {
    var err = prim.write_sector(m, sec_num, buf);
    if (err != ok) {
        return err;
    }
    fatSectorWrote(m, buf, sec_num);
    if (!straddle) {
        return ok;
    }
    err = prim.write_sector(m, sec_num + 1, buf2);
    if (err != ok) {
        return err;
    }
    fatSectorWrote(m, buf2, sec_num + 1);
    return ok;
}

/// Write a FAT12 entry, handling sector-straddling 12-bit packing.
fn fat12SetOne(m: *const Mount, sec_num: u64, sec_off: u32, cluster: u32, value: u32) u16 {
    const bps = prim.bps(m);
    const buf: [*]u8 = &scratch_sector;
    const buf2: [*]u8 = &scratch_sector2;
    var straddle = false;
    var err = fatSectorRead(m, sec_num, buf);
    if (err != ok) {
        return err;
    }
    const b0: u8 = buf[sec_off];
    var b1: u8 = 0;
    if (sec_off + 1 < bps) {
        b1 = buf[sec_off + 1];
    } else {
        err = fatSectorRead(m, sec_num + 1, buf2);
        if (err != ok) {
            return err;
        }
        b1 = buf2[0];
        straddle = true;
    }
    var raw: u16 = @as(u16, b0) | (@as(u16, b1) << 8);
    if ((cluster & 1) != 0) {
        raw = (raw & fat12_low_nibble_mask) | (@as(u16, @intCast(value & fat12_value_mask)) << 4);
    } else {
        raw = (raw & fat12_high_nibble_mask) | @as(u16, @truncate(value & fat12_value_mask));
    }
    buf[sec_off] = @truncate(raw);
    if (!straddle) {
        buf[sec_off + 1] = @truncate(raw >> 8);
    } else {
        buf2[0] = @truncate(raw >> 8);
    }
    return fat12Store(m, buf, buf2, sec_num, straddle);
}

/// Write a FAT16 entry: a plain 16-bit little-endian field.
fn fat16SetOne(m: *const Mount, sec_num: u64, sec_off: u32, value: u32) u16 {
    const buf: [*]u8 = &scratch_sector;
    const err = fatSectorRead(m, sec_num, buf);
    if (err != ok) {
        return err;
    }
    prim.wr16(buf + sec_off, @truncate(value & word_mask));
    const werr = prim.write_sector(m, sec_num, buf);
    if (werr != ok) {
        return werr;
    }
    fatSectorWrote(m, buf, sec_num);
    return ok;
}

/// Write a FAT32 entry: the top four bits are reserved and preserved.
fn fat32SetOne(m: *const Mount, sec_num: u64, sec_off: u32, value: u32) u16 {
    const buf: [*]u8 = &scratch_sector;
    const err = fatSectorRead(m, sec_num, buf);
    if (err != ok) {
        return err;
    }
    const prev = prim.rd32(buf + sec_off) & ~fat32_mask;
    core.wr32(buf + sec_off, (value & fat32_mask) | prev);
    const werr = prim.write_sector(m, sec_num, buf);
    if (werr != ok) {
        return werr;
    }
    fatSectorWrote(m, buf, sec_num);
    return ok;
}

/// Write an exFAT FAT entry, all 32 bits, nothing reserved. exFAT has no
/// reserved high nibble (spec sec 4.1), so the value goes down whole; routing
/// exFAT through the FAT32 setter would mask the end-of-chain marker to
/// 0x0FFFFFFF, which a host fsck reads as a chain pointing past the volume.
fn exfatFatSetOne(m: *const Mount, sec_num: u64, sec_off: u32, value: u32) u16 {
    const buf: [*]u8 = &scratch_sector;
    const err = fatSectorRead(m, sec_num, buf);
    if (err != ok) {
        return err;
    }
    core.wr32(buf + sec_off, value);
    const werr = prim.write_sector(m, sec_num, buf);
    if (werr != ok) {
        return werr;
    }
    fatSectorWrote(m, buf, sec_num);
    return ok;
}

/// Write one FAT entry into every FAT copy on the volume.
pub fn fat_set(m: *const Mount, cluster: u32, value: u32) u16 {
    const bps64: u64 = prim.bps(m);
    if (bps64 == 0 or cluster < c.cluster_first_data or (cluster - c.cluster_first_data) >= m.*.count_of_clusters) {
        return c.ra8_err_protocol_error;
    }
    const fat_offset = fatEntryOffset(m, cluster);
    const sec_rel = fat_offset / bps64;
    if (sec_rel >= m.*.fat_size_sectors) return c.ra8_err_protocol_error;
    var i: u32 = 0;
    while (i < m.*.num_fats) : (i += 1) {
        const fat_base: u64 = m.*.first_fat_lba + @as(u64, i) * m.*.fat_size_sectors;
        const sec_num: u64 = fat_base + sec_rel;
        const sec_off: u32 = @intCast(fat_offset % bps64);
        const err = if (m.*.type == c.ra8_fs_type_fat12)
            fat12SetOne(m, sec_num, sec_off, cluster, value)
        else if (m.*.type == c.ra8_fs_type_fat16)
            fat16SetOne(m, sec_num, sec_off, value)
        else if (m.*.type == c.ra8_fs_type_exfat)
            exfatFatSetOne(m, sec_num, sec_off, value)
        else
            fat32SetOne(m, sec_num, sec_off, value);
        if (err != ok) {
            return err;
        }
    }
    return ok;
}

/// LBA of the first sector of a cluster. Cluster numbering starts at
/// `cluster_first_data` (= 2), so cluster 2 is the first data sector.
pub fn cluster_to_lba(m: *const Mount, cluster: u32) u64 {
    // The C computes this in uint64 and wraps: cluster < 2 wraps the
    // subtraction and a huge product wraps the multiply. Match it.
    return m.*.first_data_lba +% ((@as(u64, cluster) -% first_data) *% m.*.sectors_per_cluster);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // Tests for the FAT entry layer: get/set across the four flavours, the
    // FAT12 sector-straddle packing, multi-copy mirroring and the error paths.
    // FAT-backed chains live in the walker fake's array, served to the block
    // backend sector by sector, so the real `fat_get`/`fat_set` run
    // against the same fake device every other module tests against.

    const fs = @import("root.zig");
    const fe = fs.fat_entry;
    const fake = @import("fs_walker_fake.zig");

    const bps: u32 = 512;
    const eoc32: u32 = 0x0FFF_FFFF;
    const eocex: u32 = 0xFFFF_FFFF;

    fn mkFat(comptime t: c.FsType) *c.FsMount {
        fake.reset(t);
        const mp = @constCast(fake.mount());
        mp.first_fat_lba = fake.fat_lba;
        mp.fat_size_sectors = fake.fat_secs;
        mp.num_fats = 1;
        return mp;
    }

    test "a FAT32 entry round-trips through the block backend" {
        const mp = mkFat(c.ra8_fs_type_fat32);
        fake.fat[5] = 7;
        var v: u32 = 0;
        try std.testing.expectEqual(fe.ok, fe.fat_get(mp, 5, &v));
        try std.testing.expectEqual(@as(u32, 7), v);
        // C setter contract: the value is masked to the cluster mask and the
        // reserved top bits come from the previous entry only, so an
        // out-of-range value masks down instead of saturating to EOC.
        try std.testing.expectEqual(fe.ok, fe.fat_set(mp, 5, eoc32 + 1));
        try std.testing.expectEqual(@as(u32, 0), fake.fat[5]);
        try std.testing.expectEqual(fe.ok, fe.fat_set(mp, 5, eoc32));
        try std.testing.expectEqual(fe.ok, fe.fat_get(mp, 5, &v));
        try std.testing.expectEqual(@as(u32, eoc32), v);
        try std.testing.expectEqual(@as(u32, eoc32), fake.fat[5]);
    }

    test "a FAT32 set preserves the reserved top bits" {
        const mp = mkFat(c.ra8_fs_type_fat32);
        fake.fat[3] = 0xF000_00AA;
        try std.testing.expectEqual(fe.ok, fe.fat_set(mp, 3, 1));
        // The stored entry keeps the reserved top bits of the previous value.
        try std.testing.expectEqual(@as(u32, 0xF000_0001), fake.fat[3]);
        var v: u32 = 0;
        // The C getter masks the top 4 bits on read, so callers never see them.
        try std.testing.expectEqual(fe.ok, fe.fat_get(mp, 3, &v));
        try std.testing.expectEqual(@as(u32, 1), v);
    }

    test "an exFAT entry keeps all 32 bits, end-of-chain included" {
        const mp = mkFat(c.ra8_fs_type_exfat);
        fake.fat[7] = eocex;
        var v: u32 = 0;
        try std.testing.expectEqual(fe.ok, fe.fat_get(mp, 7, &v));
        try std.testing.expectEqual(@as(u32, eocex), v);
        try std.testing.expectEqual(fe.ok, fe.fat_set(mp, 7, eocex));
        try std.testing.expectEqual(fe.ok, fe.fat_get(mp, 7, &v));
        try std.testing.expectEqual(@as(u32, eocex), v);
    }

    test "a FAT16 entry is two bytes wide" {
        const mp = mkFat(c.ra8_fs_type_fat16);
        fake.fat[9] = 0xFFF8;
        var v: u32 = 0;
        try std.testing.expectEqual(fe.ok, fe.fat_get(mp, 9, &v));
        try std.testing.expectEqual(@as(u32, 0xFFF8), v);
        try std.testing.expectEqual(fe.ok, fe.fat_set(mp, 9, 0xFFF9));
        try std.testing.expectEqual(fe.ok, fe.fat_get(mp, 9, &v));
        try std.testing.expectEqual(@as(u32, 0xFFF9), v);
    }

    test "a set mirrors into every FAT copy" {
        const mp = mkFat(c.ra8_fs_type_fat32);
        mp.num_fats = 2;
        try std.testing.expectEqual(fe.ok, fe.fat_set(mp, 5, 9));
        var v: u32 = 0;
        try std.testing.expectEqual(fe.ok, fe.fat_get(mp, 5, &v));
        try std.testing.expectEqual(@as(u32, 9), v);
        try std.testing.expectEqual(@as(u32, 2), fake.fat_sets);
    }

    test "a FAT12 entry packs and straddles the sector boundary" {
        var m: c.FsMount = .{};
        m.type = c.ra8_fs_type_fat12;
        m.bytes_per_sector = bps;
        m.first_fat_lba = 10;
        m.fat_size_sectors = 2;
        m.num_fats = 1;
        m.count_of_clusters = 400;
        const Wrap = struct {
            fn read(_: ?*anyopaque, lba: u64, _: u32, buf: [*]u8) u16 {
                const i: usize = @intCast(lba - 10);
                @memcpy(buf[0..bps], &disk[i]);
                return 0;
            }
            fn write(_: ?*anyopaque, lba: u64, _: u32, buf: [*]const u8) u16 {
                const i: usize = @intCast(lba - 10);
                @memcpy(&disk[i], buf[0..bps]);
                return 0;
            }
            var disk: [3][bps]u8 = @splat(@splat(0));
        };
        m.backend.read_block = Wrap.read;
        m.backend.write_block = Wrap.write;
        // Cluster 341 sits at byte offset 511: the last byte of the first FAT
        // sector, its second byte in the next one. Cluster 340 is even and stays
        // inside the sector, nibble-wise.
        try std.testing.expectEqual(fe.ok, fe.fat_set(&m, 340, 0x123));
        try std.testing.expectEqual(@as(u8, 0x23), Wrap.disk[0][510]);
        try std.testing.expectEqual(@as(u8, 0x01), Wrap.disk[0][511]);
        try std.testing.expectEqual(fe.ok, fe.fat_set(&m, 341, 0xABC));
        // The odd entry owns the high nibble only; the low nibble still holds
        // cluster 340's top bit (0x1 from its second byte) and C preserves it.
        try std.testing.expectEqual(@as(u8, 0xC1), Wrap.disk[0][511]);
        try std.testing.expectEqual(@as(u8, 0xAB), Wrap.disk[1][0]);
        var v: u32 = 0;
        try std.testing.expectEqual(fe.ok, fe.fat_get(&m, 340, &v));
        try std.testing.expectEqual(@as(u32, 0x123), v);
        try std.testing.expectEqual(fe.ok, fe.fat_get(&m, 341, &v));
        try std.testing.expectEqual(@as(u32, 0xABC), v);
    }

    test "cluster_to_lba maps the first data cluster onto first_data_lba" {
        const mp = mkFat(c.ra8_fs_type_fat32);
        mp.first_data_lba = 100;
        mp.sectors_per_cluster = 2;
        try std.testing.expectEqual(@as(u64, 100), fe.cluster_to_lba(mp, 2));
        try std.testing.expectEqual(@as(u64, 106), fe.cluster_to_lba(mp, 5));
    }

    test "a backend read error comes back from get" {
        const mp = mkFat(c.ra8_fs_type_fat32);
        fake.fat_err = c.ra8_err_hw_error;
        var v: u32 = 0;
        try std.testing.expectEqual(@as(u16, c.ra8_err_hw_error), fe.fat_get(mp, 5, &v));
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};

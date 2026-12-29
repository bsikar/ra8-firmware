//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT partition locators for the mount path: find the volume to mount on a
//! GPT disk (`gpt_locate_volume`) or a chosen entry
//! (`gpt_locate_partition`).
//!
//! The header at LBA 1 must carry "EFI PART", a non-zero entry-array LBA and
//! the standard 128-byte entry size. The volume scan prefers the first Basic
//! Data entry and falls back to the first used one. Sectors are read into
//! `fs_scratch`, so callers re-read their own sector afterwards.
//!
//! Bounded loops: the entry walk stops at `gpt_entry_scan_max` (the UEFI
//! minimum array size), whatever the header claims.

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_fat_state = @import("ra8_fs_fat_state.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

const Mount = c.FsMount;
pub const ok: u16 = c.ra8_ok;
pub const err_not_found: u16 = c.ra8_err_not_found;
pub const err_not_supported: u16 = c.ra8_err_not_supported;
pub const err_out_of_range: u16 = c.ra8_err_out_of_range;
pub const err_validation: u16 = c.ra8_err_validation_failed;

pub const header_lba: u64 = c.gpt_header_lba;
pub const entry_bytes: u32 = c.gpt_entry_bytes;
pub const scan_max: u32 = c.gpt_entry_scan_max;
const off_entry_lba: usize = c.gpt_off_entry_lba;
const off_entry_count: usize = c.gpt_off_entry_count;
const off_entry_size: usize = c.gpt_off_entry_size;
const off_first_lba: usize = c.gpt_entry_off_first_lba;
const guid_len: usize = c.gpt_guid_len;

pub const signature = "EFI PART";

/// Basic Data partition type GUID EBD0A0A2-B9E5-4433-87C0-68B6B72699C7, as
/// stored on disk (mixed-endian).
pub const basic_data_guid = [16]u8{
    0xA2, 0xA0, 0xD0, 0xEB, 0xE5, 0xB9, 0x33, 0x44,
    0x87, 0xC0, 0x68, 0xB6, 0xB7, 0x26, 0x99, 0xC7,
};

const Geom = struct { entry_lba: u64, count: u32 };

fn scratch() *[c.ra8_fs_sector_max]u8 {
    return &fs_fat_state.fs_scratch;
}

fn rd(comptime T: type, buf: []const u8, off: usize) T {
    return std.mem.readInt(T, buf[off..][0..@sizeOf(T)], .little);
}

/// An entry is used when its type GUID is not all zero.
fn isUsed(entry: []const u8) bool {
    for (entry[0..guid_len]) |b| {
        if (b != 0) return true;
    }
    return false;
}

fn readGeom(m: *const Mount, out: *Geom) u16 {
    const s = scratch();
    const err = fs_prim.read_sector(m, header_lba, s);
    if (err != ok) return err;
    if (!std.mem.eql(u8, s[0..signature.len], signature)) return err_validation;
    const entry_lba = rd(u64, s, off_entry_lba);
    if (entry_lba == 0) return err_validation;
    if (rd(u32, s, off_entry_size) != entry_bytes) return err_not_supported;
    out.* = .{ .entry_lba = entry_lba, .count = @min(rd(u32, s, off_entry_count), scan_max) };
    return ok;
}

fn scanEntries(m: *const Mount, g: Geom, out_base: *u64) u16 {
    const eps = fs_prim.bps(m) / entry_bytes;
    const s = scratch();
    var basic: u64 = 0;
    var any: u64 = 0;
    var i: u32 = 0;
    while (i < g.count) : (i += 1) {
        const off = (i % eps) * entry_bytes;
        if (off == 0) {
            const err = fs_prim.read_sector(m, g.entry_lba + i / eps, s);
            if (err != ok) return err;
        }
        const entry = s[off..][0..entry_bytes];
        if (!isUsed(entry)) continue;
        const first = rd(u64, entry, off_first_lba);
        if (first == 0) continue;
        if (any == 0) any = first;
        if (basic == 0 and std.mem.eql(u8, entry[0..guid_len], &basic_data_guid)) basic = first;
    }
    const pick = if (basic != 0) basic else any;
    if (pick == 0) return err_not_found;
    out_base.* = pick;
    return ok;
}

pub fn gpt_locate_volume(m: *const Mount, out_base: *u64) u16 {
    var g: Geom = undefined;
    const err = readGeom(m, &g);
    if (err != ok) return err;
    return scanEntries(m, g, out_base);
}

pub fn gpt_locate_partition(m: *const Mount, index: u8, out_base: *u64) u16 {
    var g: Geom = undefined;
    const err = readGeom(m, &g);
    if (err != ok) return err;
    if (index >= g.count) return err_out_of_range;
    const eps = fs_prim.bps(m) / entry_bytes;
    const s = scratch();
    const rerr = fs_prim.read_sector(m, g.entry_lba + index / eps, s);
    if (rerr != ok) return rerr;
    const entry = s[(index % eps) * entry_bytes ..][0..entry_bytes];
    if (!isUsed(entry)) return err_not_found;
    const base = rd(u64, entry, off_first_lba);
    if (base == 0) return err_validation;
    out_base.* = base;
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // GPT partition locators (RA8FW-742), against the walker fakes: the header
    // sits at LBA 1 and the entry array at LBA 2, four 128-byte entries per
    // 512-byte sector.

    const fs = @import("root.zig");
    const gpt = fs.gpt;
    const fake = @import("fs_walker_fake.zig");

    fn header(entry_lba: u64, count: u32, size: u32) void {
        fake.reset(fs.c.ra8_fs_type_fat32);
        const h = &fake.disk[0];
        @memcpy(h[0..8], gpt.signature);
        std.mem.writeInt(u64, h[0x48..][0..8], entry_lba, .little);
        std.mem.writeInt(u32, h[0x50..][0..4], count, .little);
        std.mem.writeInt(u32, h[0x54..][0..4], size, .little);
    }

    fn entry(index: usize, guid: [16]u8, first: u64) void {
        const sec = &fake.disk[1 + index / 4];
        const e = sec[(index % 4) * 128 ..][0..128];
        @memcpy(e[0..16], &guid);
        std.mem.writeInt(u64, e[0x20..][0..8], first, .little);
    }

    const other_guid: [16]u8 = @splat(0x11);

    fn volume() struct { u16, u64 } {
        var base: u64 = 0;
        const err = gpt.gpt_locate_volume(fake.mount(), &base);
        return .{ err, base };
    }

    fn partition(index: u8) struct { u16, u64 } {
        var base: u64 = 0;
        const err = gpt.gpt_locate_partition(fake.mount(), index, &base);
        return .{ err, base };
    }

    test "header checks: signature, entry LBA, entry size" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        header(2, 6, 128);
        fake.disk[0][0] = 'X';
        try std.testing.expectEqual(gpt.err_validation, volume()[0]);
        header(0, 6, 128);
        try std.testing.expectEqual(gpt.err_validation, volume()[0]);
        header(2, 6, 256);
        try std.testing.expectEqual(gpt.err_not_supported, partition(0)[0]);
    }

    test "volume prefers Basic Data over an earlier used entry, across sectors" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        header(2, 6, 128);
        entry(1, other_guid, 100);
        entry(5, gpt.basic_data_guid, 2048);
        try std.testing.expectEqual(.{ gpt.ok, @as(u64, 2048) }, volume());
    }

    test "volume falls back to the first used entry, skipping zero first-LBA" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        header(2, 6, 128);
        entry(0, other_guid, 0);
        entry(2, other_guid, 300);
        entry(4, other_guid, 500);
        try std.testing.expectEqual(.{ gpt.ok, @as(u64, 300) }, volume());
    }

    test "volume with no used entry is not found" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        header(2, 6, 128);
        try std.testing.expectEqual(gpt.err_not_found, volume()[0]);
    }

    test "partition selects by index and rejects empty, zero-LBA and out-of-range" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        header(2, 6, 128);
        entry(1, other_guid, 0);
        entry(5, gpt.basic_data_guid, 2048);
        try std.testing.expectEqual(.{ gpt.ok, @as(u64, 2048) }, partition(5));
        try std.testing.expectEqual(gpt.err_not_found, partition(0)[0]);
        try std.testing.expectEqual(gpt.err_validation, partition(1)[0]);
        try std.testing.expectEqual(gpt.err_out_of_range, partition(6)[0]);
    }

    test "entry count is clamped to the scan bound, and read errors propagate" {
        defer @memset(&fs.fat_state.fs_scratch, 0);
        header(2, 1000, 128);
        try std.testing.expectEqual(gpt.err_out_of_range, partition(200)[0]);
        header(2, 6, 128);
        fake.sector_read_err = 0x204;
        try std.testing.expectEqual(@as(u16, 0x204), volume()[0]);
        try std.testing.expectEqual(@as(u16, 0x204), partition(0)[0]);
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};

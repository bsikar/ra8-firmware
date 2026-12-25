//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const comms = @import("fw_drv_comms");

/// Deterministic in-memory synthetic FAT32 disk image (MBR + BPB + FAT + 1-sector clusters).
const SyntheticFat32Disk = struct {
    const TOTAL_SECTORS: usize = 64;
    const PART_LBA: u32 = 2;
    const RSVD_SECTORS: u16 = 2;
    const FAT_SECTORS: u32 = 2;
    const FAT_LBA: u32 = PART_LBA + RSVD_SECTORS; // 4
    const DATA_LBA: u32 = FAT_LBA + FAT_SECTORS; // 6 (cluster 2 = LBA 6, cluster N = LBA 4 + N)

    sectors: [TOTAL_SECTORS][comms.SECTOR_SIZE]u8 = @splat(@splat(0)),

    fn initFormatted() SyntheticFat32Disk {
        var d = SyntheticFat32Disk{};

        // LBA 0: MBR with FAT32 LBA partition (type 0x0C) starting at LBA 2.
        d.sectors[0][446 + 4] = 0x0C;
        std.mem.writeInt(u32, d.sectors[0][446 + 8 ..][0..4], PART_LBA, .little);
        std.mem.writeInt(u32, d.sectors[0][446 + 12 ..][0..4], TOTAL_SECTORS - PART_LBA, .little);
        d.sectors[0][510] = 0x55;
        d.sectors[0][511] = 0xAA;

        // LBA 2: FAT32 BPB (1 FAT, 1 sector/cluster, root cluster = 2).
        const bpb = &d.sectors[PART_LBA];
        bpb[0] = 0xEB;
        bpb[1] = 0x58;
        bpb[2] = 0x90;
        std.mem.writeInt(u16, bpb[11..13], 512, .little);
        bpb[13] = 1; // sectors_per_cluster
        std.mem.writeInt(u16, bpb[14..16], RSVD_SECTORS, .little);
        bpb[16] = 1; // num_fats
        std.mem.writeInt(u32, bpb[32..36], TOTAL_SECTORS - PART_LBA, .little);
        std.mem.writeInt(u32, bpb[36..40], FAT_SECTORS, .little);
        std.mem.writeInt(u32, bpb[44..48], 2, .little); // root_cluster
        bpb[510] = 0x55;
        bpb[511] = 0xAA;

        // Initialize FAT media entries + root cluster 2 EOC.
        d.setFat(0, 0x0FFF_FFF8);
        d.setFat(1, 0x0FFF_FFFF);
        d.setFat(2, 0x0FFF_FFFF);
        return d;
    }

    fn setFat(self: *SyntheticFat32Disk, cluster: u32, value: u32) void {
        const byte_off = cluster * 4;
        const sec = FAT_LBA + (byte_off / 512);
        const off = byte_off % 512;
        std.mem.writeInt(u32, self.sectors[sec][off..][0..4], value, .little);
    }

    fn clusterSlice(self: *SyntheticFat32Disk, cluster: u32) *[comms.SECTOR_SIZE]u8 {
        return &self.sectors[DATA_LBA + (cluster - 2)];
    }

    fn writeDirEntry(
        self: *SyntheticFat32Disk,
        dir_cluster: u32,
        slot_idx: usize,
        short_11: *const [11]u8,
        attr: u8,
        first_cluster: u32,
        size: u32,
    ) void {
        const buf = self.clusterSlice(dir_cluster);
        const ent = buf[slot_idx * 32 ..][0..32];
        @memset(ent, 0);
        @memcpy(ent[0..11], short_11);
        ent[11] = attr;
        std.mem.writeInt(u16, ent[20..22], @intCast(first_cluster >> 16), .little);
        std.mem.writeInt(u16, ent[26..28], @intCast(first_cluster & 0xFFFF), .little);
        std.mem.writeInt(u32, ent[28..32], size, .little);
    }

    fn writeLfnEntry(
        self: *SyntheticFat32Disk,
        dir_cluster: u32,
        slot_idx: usize,
        order: u8,
        checksum: u8,
        chars_13: []const u8,
    ) void {
        const buf = self.clusterSlice(dir_cluster);
        const ent = buf[slot_idx * 32 ..][0..32];
        @memset(ent, 0xFF);
        ent[0] = order;
        ent[11] = 0x0F;
        ent[12] = 0;
        ent[13] = checksum;
        ent[26] = 0;
        ent[27] = 0;
        const offsets = [_]usize{ 1, 3, 5, 7, 9, 14, 16, 18, 20, 22, 24, 28, 30 };
        for (offsets, 0..) |off, i| {
            const val: u16 = if (i < chars_13.len)
                chars_13[i]
            else if (i == chars_13.len)
                0x0000
            else
                0xFFFF;
            std.mem.writeInt(u16, ent[off..][0..2], val, .little);
        }
    }

    fn io(self: *SyntheticFat32Disk) comms.BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = alwaysTrue,
            .isWriteProtected = alwaysFalse,
            .readCidCsd = dummyCidCsd,
            .readSector = readSectorFn,
            .writeSector = writeSectorFn,
        };
    }

    fn alwaysTrue(_: *anyopaque) bool {
        return true;
    }
    fn alwaysFalse(_: *anyopaque) bool {
        return false;
    }
    fn dummyCidCsd(_: *anyopaque, cid: *[16]u8, csd: *[16]u8) comms.BusError!void {
        @memset(cid, 0);
        @memset(csd, 0);
    }
    fn readSectorFn(raw: *anyopaque, lba: u32, out: *[comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *SyntheticFat32Disk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        out.* = self.sectors[lba];
    }
    fn writeSectorFn(raw: *anyopaque, lba: u32, data: *const [comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *SyntheticFat32Disk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        self.sectors[lba] = data.*;
    }
};

test "Fat32Volume mounts MBR FAT32, decodes VFAT LFN + 8.3 entries, and streams multi-cluster file" {
    var disk = SyntheticFat32Disk.initFormatted();

    // Root dir (cluster 2): subdirectory `BOOKS` at cluster 3, deleted entry skipped, plus `README.TXT` at cluster 4.
    disk.writeDirEntry(2, 0, "BOOKS      ", 0x10, 3, 0);
    disk.clusterSlice(2)[32] = 0xE5; // deleted entry
    disk.writeDirEntry(2, 2, "README  TXT", 0x20, 4, 11);
    disk.setFat(3, 0x0FFF_FFFF);
    disk.setFat(4, 0x0FFF_FFFF);
    @memcpy(disk.clusterSlice(4)[0..11], "HELLO_FAT32");

    // Inside `/BOOKS` (cluster 3): 2-entry VFAT LFN "Frankenstein_1818.epub" spanning clusters 5 -> 6 (700 bytes).
    const short_name = "FRANKE~1EPU";
    const csum = comms.fat32.lfnChecksum(short_name);
    disk.writeLfnEntry(3, 0, 0x42, csum, "1818.epub"); // seq 2 (last)
    disk.writeLfnEntry(3, 1, 0x01, csum, "Frankenstein_"); // seq 1
    disk.writeDirEntry(3, 2, short_name, 0x20, 5, 700);
    disk.setFat(5, 6);
    disk.setFat(6, 0x0FFF_FFFF);
    @memset(disk.clusterSlice(5), 'A');
    @memset(disk.clusterSlice(6)[0..188], 'B');

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    try testing.expectEqual(@as(u32, 2), vol.bpb.partition_lba);
    try testing.expectEqual(@as(u32, 2), vol.bpb.root_cluster);

    // List root directory -> sees BOOKS and README.TXT (deleted entry skipped).
    var root_list: [8]comms.DirEntry = undefined;
    const root_entries = try vol.listDir(vol.bpb.root_cluster, &root_list);
    try testing.expectEqual(@as(usize, 2), root_entries.len);
    try testing.expectEqualStrings("BOOKS", root_entries[0].name());
    try testing.expect(root_entries[0].is_dir);
    try testing.expectEqualStrings("README.TXT", root_entries[1].name());

    // Resolve and stream multi-cluster LFN file case-insensitively!
    var file = try vol.openFile("/books/frankenstein_1818.epub");
    try testing.expectEqual(@as(u32, 700), file.size());

    var out: [700]u8 = undefined;
    var got: usize = 0;
    while (true) {
        const n = try file.read(out[got..@min(got + 123, out.len)]);
        if (n == 0) break;
        got += n;
    }
    try testing.expectEqual(@as(usize, 700), got);
    try testing.expectEqual(@as(u8, 'A'), out[0]);
    try testing.expectEqual(@as(u8, 'A'), out[511]);
    try testing.expectEqual(@as(u8, 'B'), out[512]);
    try testing.expectEqual(@as(u8, 'B'), out[699]);
}

test "Fat32Volume detects adversarial FAT cluster loop without infinite looping" {
    var disk = SyntheticFat32Disk.initFormatted();
    disk.writeDirEntry(2, 0, "LOOP    BIN", 0x20, 5, 4096);
    // Adversarial cycle: cluster 5 -> 6 -> 5!
    disk.setFat(5, 6);
    disk.setFat(6, 5);

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    var file = try vol.openFile("/LOOP.BIN");
    var buf: [2048]u8 = undefined;
    try testing.expectError(comms.Fat32Error.ClusterLoopDetected, file.read(&buf));
}

test "Fat32Volume falls back to 8.3 short name when LFN checksum is corrupted" {
    var disk = SyntheticFat32Disk.initFormatted();
    const short_name = "MANGA01 CBZ";
    const bad_csum = comms.fat32.lfnChecksum(short_name) ^ 0xFF;
    disk.writeLfnEntry(2, 0, 0x41, bad_csum, "CorruptLfn.cbz");
    disk.writeDirEntry(2, 1, short_name, 0x20, 5, 16);
    disk.setFat(5, 0x0FFF_FFFF);

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    var entries_buf: [4]comms.DirEntry = undefined;
    const entries = try vol.listDir(vol.bpb.root_cluster, &entries_buf);
    try testing.expectEqual(@as(usize, 1), entries.len);
    try testing.expectEqualStrings("MANGA01.CBZ", entries[0].name());
}

test "Fat32Volume rejects invalid boot sector, traversal paths, and opening directories as files" {
    var disk = SyntheticFat32Disk.initFormatted();
    disk.writeDirEntry(2, 0, "BOOKS      ", 0x10, 3, 0);
    disk.setFat(3, 0x0FFF_FFFF);

    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    try testing.expectError(comms.Fat32Error.InvalidPath, vol.statPath("books/a.epub"));
    try testing.expectError(comms.Fat32Error.InvalidPath, vol.statPath("/books/../a.epub"));
    try testing.expectError(comms.Fat32Error.IsADirectory, vol.openFile("/books"));
    try testing.expectError(comms.Fat32Error.NotFound, vol.openFile("/books/missing.epub"));

    // Corrupt MBR/BPB signature rejected cleanly.
    disk.sectors[0][510] = 0x00;
    try testing.expectError(comms.Fat32Error.InvalidBootSector, comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false }));
}

test "Fat32Bpb clusterToLba rejects u32 cluster and LBA arithmetic overflows cleanly" {
    const huge = comms.Fat32Bpb{
        .sectors_per_cluster = 64,
        .data_start_lba = std.math.maxInt(u32) - 10,
        .total_clusters = std.math.maxInt(u32),
    };
    try testing.expectError(comms.Fat32Error.BadCluster, huge.clusterToLba(0));
    try testing.expectError(comms.Fat32Error.BadCluster, huge.clusterToLba(1));
    try testing.expectError(comms.Fat32Error.BadCluster, huge.clusterToLba(3));
    try testing.expectError(comms.Fat32Error.BadCluster, huge.clusterToLba(0x1000_0002));
}

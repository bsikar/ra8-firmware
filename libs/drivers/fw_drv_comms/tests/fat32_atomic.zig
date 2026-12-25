//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const comms = @import("fw_drv_comms");

const WritableFat32Disk = struct {
    sectors: [32][comms.SECTOR_SIZE]u8 = @splat(@splat(0)),
    inserted: bool = true,
    write_protected: bool = false,
    sync_calls: u32 = 0,
    corrupt_read_lba: ?u32 = null,
    fail_write_after: ?u32 = null,
    writes_seen: u32 = 0,

    fn initFormatted() WritableFat32Disk {
        var d = WritableFat32Disk{};
        // Superfloppy FAT32 BPB at LBA 0:
        // reserved=2, num_fats=2, fat_size=2 -> data starts at LBA 6, 26 clusters (2..27).
        var bpb = &d.sectors[0];
        std.mem.writeInt(u16, bpb[11..13], 512, .little);
        bpb[13] = 1; // sectors_per_cluster
        std.mem.writeInt(u16, bpb[14..16], 2, .little); // reserved_sectors
        bpb[16] = 2; // num_fats
        std.mem.writeInt(u32, bpb[32..36], 32, .little); // total_sectors
        std.mem.writeInt(u32, bpb[36..40], 2, .little); // fat_size_sectors
        std.mem.writeInt(u32, bpb[44..48], 2, .little); // root_cluster
        bpb[510] = 0x55;
        bpb[511] = 0xAA;

        // Reserve FAT[0], FAT[1], FAT[2] (root dir) in both FAT copies.
        d.setFatBoth(0, 0x0FFF_FFF8);
        d.setFatBoth(1, 0x0FFF_FFFF);
        d.setFatBoth(2, 0x0FFF_FFFF);
        return d;
    }

    fn setFatBoth(self: *WritableFat32Disk, cluster: u32, val: u32) void {
        const sec_off = (cluster * 4) / 512;
        const ent_off = (cluster * 4) % 512;
        std.mem.writeInt(u32, self.sectors[2 + sec_off][ent_off..][0..4], val, .little);
        std.mem.writeInt(u32, self.sectors[4 + sec_off][ent_off..][0..4], val, .little);
    }

    fn io(self: *WritableFat32Disk) comms.BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = isInsertedFn,
            .isWriteProtected = isWriteProtectedFn,
            .readCidCsd = readCidCsdFn,
            .readSector = readSectorFn,
            .writeSector = writeSectorFn,
            .syncHardware = syncHardwareFn,
        };
    }

    fn isInsertedFn(raw: *anyopaque) bool {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        return self.inserted;
    }

    fn isWriteProtectedFn(raw: *anyopaque) bool {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        return self.write_protected;
    }

    fn readCidCsdFn(_: *anyopaque, cid: *[16]u8, csd: *[16]u8) comms.BusError!void {
        @memset(cid, 0);
        @memset(csd, 0);
    }

    fn readSectorFn(raw: *anyopaque, lba: u32, out: *[comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        out.* = self.sectors[lba];
        if (self.corrupt_read_lba) |bad_lba| {
            if (lba == bad_lba) out[7] ^= 0xFF; // simulated silent bit-flip on read-back!
        }
    }

    fn writeSectorFn(raw: *anyopaque, lba: u32, data: *const [comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        if (self.write_protected) return comms.BusError.WriteProtected;
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        if (self.fail_write_after) |limit| {
            if (self.writes_seen >= limit) return comms.BusError.IoError;
        }
        self.writes_seen += 1;
        self.sectors[lba] = data.*;
    }

    fn syncHardwareFn(raw: *anyopaque) comms.BusError!void {
        const self: *WritableFat32Disk = @ptrCast(@alignCast(raw));
        self.sync_calls += 1;
    }
};

test "AtomicFileWriter stages multi-cluster file, verifies read-back CRC-32, and atomically renames" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    const free_before = try comms.fat32_atomic.countFreeClusters(&vol);

    var payload: [1200]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @intCast((i * 37 + 11) & 0xFF);
    const expected_crc = std.hash.Crc32.hash(&payload);

    var writer = try comms.AtomicFileWriter.begin(&vol, "/", "BOOK01.EPU", 1);
    try writer.write(payload[0..400]);
    try writer.write(payload[400..950]);
    try writer.write(payload[950..]);
    const receipt = try writer.commit(.{ .expected_crc32 = expected_crc, .verify_readback = true });

    try testing.expectEqual(@as(u32, 1200), receipt.bytes_written);
    try testing.expectEqual(expected_crc, receipt.crc32);
    try testing.expect(!receipt.replaced_existing);
    try testing.expect(disk.sync_calls >= 2);

    // Verify both FAT copies stay identical and 3 clusters (1200 / 512 ceil) are consumed.
    try testing.expectEqualSlices(u8, &disk.sectors[2], &disk.sectors[4]);
    try testing.expectEqualSlices(u8, &disk.sectors[3], &disk.sectors[5]);
    const free_after = try comms.fat32_atomic.countFreeClusters(&vol);
    try testing.expectEqual(free_before - 3, free_after);

    // Verify committed file reads back byte-for-byte with matching CRC-32 and no leftover temp entry.
    const on_disk_crc = try comms.fat32_atomic.verifyFileCrc32(&vol, "/BOOK01.EPU");
    try testing.expectEqual(expected_crc, on_disk_crc);

    var entries_buf: [8]comms.DirEntry = undefined;
    const entries = try vol.listDir(vol.bpb.root_cluster, &entries_buf);
    try testing.expectEqual(@as(usize, 1), entries.len);
    try testing.expectEqualStrings("BOOK01.EPU", entries[0].name());
}

test "AtomicFileWriter replaces existing file atomically and reclaims old cluster chain" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });

    // Commit v1 (2 clusters = 700 bytes).
    const v1: [700]u8 = @splat('A');
    var w1 = try comms.AtomicFileWriter.begin(&vol, "/", "CONFIG.BIN", 10);
    try w1.write(&v1);
    const r1 = try w1.commit(.{});
    const free_after_v1 = try comms.fat32_atomic.countFreeClusters(&vol);

    // Replace with v2 (1 cluster = 200 bytes) -> old 2 clusters freed, net +1 free cluster!
    const v2: [200]u8 = @splat('Z');
    const crc_v2 = std.hash.Crc32.hash(&v2);
    var w2 = try comms.AtomicFileWriter.begin(&vol, "/", "CONFIG.BIN", 11);
    try w2.write(&v2);
    const r2 = try w2.commit(.{ .expected_crc32 = crc_v2 });

    try testing.expect(r2.replaced_existing);
    try testing.expect(r2.first_cluster != r1.first_cluster);
    try testing.expectEqual(free_after_v1 + 1, try comms.fat32_atomic.countFreeClusters(&vol));
    try testing.expectEqual(crc_v2, try comms.fat32_atomic.verifyFileCrc32(&vol, "/CONFIG.BIN"));
}

test "AtomicFileWriter rolls back on read-back CRC mismatch or expected CRC mismatch leaving original intact" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });

    const orig = "ORIGINAL-SAFE-PAYLOAD";
    const orig_crc = std.hash.Crc32.hash(orig);
    var w0 = try comms.AtomicFileWriter.begin(&vol, "/", "STATE.DAT", 1);
    try w0.write(orig);
    _ = try w0.commit(.{});
    const free_baseline = try comms.fat32_atomic.countFreeClusters(&vol);

    // 1. Expected CRC mismatch aborts cleanly and frees staged clusters.
    var w_bad_exp = try comms.AtomicFileWriter.begin(&vol, "/", "STATE.DAT", 2);
    try w_bad_exp.write("NEW-UNVERIFIED-DATA");
    try testing.expectError(
        comms.AtomicError.CrcMismatch,
        w_bad_exp.commit(.{ .expected_crc32 = 0xDEAD_BEEF }),
    );
    try testing.expectEqual(free_baseline, try comms.fat32_atomic.countFreeClusters(&vol));
    try testing.expectEqual(orig_crc, try comms.fat32_atomic.verifyFileCrc32(&vol, "/STATE.DAT"));

    // 2. Simulated silent storage bit-flip during read-back verification triggers rollback!
    var w_flip = try comms.AtomicFileWriter.begin(&vol, "/", "STATE.DAT", 3);
    try w_flip.write("FRESH-DATA-CORRUPTED-ON-FLASH");
    const staged_lba = try vol.bpb.clusterToLba(w_flip.first_cluster);
    disk.corrupt_read_lba = staged_lba;
    try testing.expectError(comms.AtomicError.CrcMismatch, w_flip.commit(.{ .verify_readback = true }));
    disk.corrupt_read_lba = null;

    // Original file and free cluster count are 100% preserved!
    try testing.expectEqual(free_baseline, try comms.fat32_atomic.countFreeClusters(&vol));
    try testing.expectEqual(orig_crc, try comms.fat32_atomic.verifyFileCrc32(&vol, "/STATE.DAT"));
}

test "AtomicFileWriter refuses write-protected disk, invalid 8.3 names, and reclaims orphan temps after crash" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });

    // Write-protected guard.
    disk.write_protected = true;
    try testing.expectError(comms.AtomicError.WriteProtected, comms.AtomicFileWriter.begin(&vol, "/", "A.TXT", 1));
    disk.write_protected = false;

    // Invalid 8.3 filename rejection.
    try testing.expectError(comms.AtomicError.InvalidFileName, comms.AtomicFileWriter.begin(&vol, "/", "toolongname.txt", 1));
    try testing.expectError(comms.AtomicError.InvalidFileName, comms.AtomicFileWriter.begin(&vol, "/", "../evil.bin", 1));

    // Simulate power loss after writing temp clusters (never calling commit or abort).
    const free_before = try comms.fat32_atomic.countFreeClusters(&vol);
    var crashed = try comms.AtomicFileWriter.begin(&vol, "/", "BOOK.EPU", 42);
    const partial: [600]u8 = @splat('X');
    try crashed.write(&partial);
    // Persist temp dir entry as if power cut right before atomic rename.
    const lba = crashed.temp_slot.lba;
    const off = crashed.temp_slot.offset;
    std.mem.writeInt(u16, disk.sectors[lba][off + 26 ..][0..2], @intCast(crashed.first_cluster & 0xFFFF), .little);
    std.mem.writeInt(u32, disk.sectors[lba][off + 28 ..][0..4], 600, .little);
    try testing.expect(try comms.fat32_atomic.countFreeClusters(&vol) < free_before);

    // Crash recovery sweep reclaims the orphaned ~TMP002A.TMP entry and frees all its clusters!
    const cleaned = try comms.fat32_atomic.cleanupOrphanTemps(&vol, "/");
    try testing.expectEqual(@as(u32, 1), cleaned);
    try testing.expectEqual(free_before, try comms.fat32_atomic.countFreeClusters(&vol));
}

test "fat32_atomic guards against u32 total_clusters and fat_start_lba overflow without panicking" {
    var disk = WritableFat32Disk.initFormatted();
    var vol = try comms.Fat32Volume.mount(disk.io(), .{ .enforce_min_fat32_clusters = false });
    vol.bpb.fat_start_lba = std.math.maxInt(u32);
    vol.bpb.fat_size_sectors = 16;
    vol.bpb.total_clusters = std.math.maxInt(u32);
    // Cluster 128 has fat_sector_off = 1 -> fat_start_lba + 1 overflows u32 -> BadCluster.
    try testing.expectError(comms.Fat32Error.BadCluster, vol.nextCluster(128));
    // total_clusters = maxInt(u32) with fat_size_sectors = 0 must not overflow total_clusters + 2.
    vol.bpb.fat_size_sectors = 0;
    try testing.expectError(comms.Fat32Error.BadCluster, comms.fat32_atomic.countFreeClusters(&vol));
}

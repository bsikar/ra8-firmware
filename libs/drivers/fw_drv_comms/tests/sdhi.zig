//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const comms = @import("fw_drv_comms");

const MockSdCard = struct {
    inserted: bool = true,
    write_protected: bool = false,
    cid: [16]u8 = .{
        0x03, 'S', 'D', 'S', 'L', '6', '4', 'G',
        0x80, 0x12, 0x34, 0x56, 0x78, 0x01, 0xA5, 0x01, // year 2000+26=2026, month 5
    },
    // CSD v2.0 (SDHC/SDXC): byte 0 = 0x40, TRAN_SPEED = 0x32 (25 MHz), C_SIZE = 31 -> (31+1)*1024 = 32768 sectors (16 MiB)
    csd: [16]u8 = .{
        0x40, 0x0E, 0x00, 0x32, 0x5B, 0x59, 0x00, 0x00,
        0x00, 0x1F, 0x7F, 0x80, 0x0A, 0x40, 0x00, 0x01,
    },
    sectors: [32][comms.SECTOR_SIZE]u8 = @splat(@splat(0)),
    hw_reads: u32 = 0,
    hw_writes: u32 = 0,
    hw_syncs: u32 = 0,

    fn io(self: *MockSdCard) comms.BlockIo {
        return .{
            .ptr = @ptrCast(self),
            .isCardInserted = insertedFn,
            .isWriteProtected = wpFn,
            .readCidCsd = readCidCsdFn,
            .readSector = readSectorFn,
            .writeSector = writeSectorFn,
            .syncHardware = syncFn,
        };
    }

    fn insertedFn(raw: *anyopaque) bool {
        const self: *MockSdCard = @ptrCast(@alignCast(raw));
        return self.inserted;
    }

    fn wpFn(raw: *anyopaque) bool {
        const self: *MockSdCard = @ptrCast(@alignCast(raw));
        return self.write_protected;
    }

    fn readCidCsdFn(raw: *anyopaque, cid_out: *[16]u8, csd_out: *[16]u8) comms.BusError!void {
        const self: *MockSdCard = @ptrCast(@alignCast(raw));
        if (!self.inserted) return comms.BusError.MediaRemoved;
        cid_out.* = self.cid;
        csd_out.* = self.csd;
    }

    fn readSectorFn(raw: *anyopaque, lba: u32, out: *[comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *MockSdCard = @ptrCast(@alignCast(raw));
        if (!self.inserted) return comms.BusError.MediaRemoved;
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        self.hw_reads += 1;
        out.* = self.sectors[lba];
    }

    fn writeSectorFn(raw: *anyopaque, lba: u32, data: *const [comms.SECTOR_SIZE]u8) comms.BusError!void {
        const self: *MockSdCard = @ptrCast(@alignCast(raw));
        if (!self.inserted) return comms.BusError.MediaRemoved;
        if (self.write_protected) return comms.BusError.WriteProtected;
        if (lba >= self.sectors.len) return comms.BusError.OutOfRange;
        self.hw_writes += 1;
        self.sectors[lba] = data.*;
    }

    fn syncFn(raw: *anyopaque) comms.BusError!void {
        const self: *MockSdCard = @ptrCast(@alignCast(raw));
        if (!self.inserted) return comms.BusError.MediaRemoved;
        self.hw_syncs += 1;
    }
};

test "Sdhi CID and CSD v1.0 / v2.0 register decoding" {
    var mock = MockSdCard{};
    const cid = comms.CidInfo.decode(&mock.cid);
    try testing.expectEqual(@as(u8, 0x03), cid.manufacturer_id);
    try testing.expectEqualStrings("SD", &cid.oem_id);
    try testing.expectEqualStrings("SL64G", &cid.product_name);
    try testing.expectEqual(@as(u32, 0x12345678), cid.serial_number);
    try testing.expectEqual(@as(u16, 2026), cid.mfg_year);
    try testing.expectEqual(@as(u8, 5), cid.mfg_month);

    const csd2 = try comms.CsdInfo.decode(&mock.csd);
    try testing.expectEqual(comms.CardKind.sdhc_sdxc_v2, csd2.kind);
    try testing.expectEqual(@as(u64, 32768), csd2.sector_count);
    try testing.expectEqual(@as(u64, 16 * 1024 * 1024), csd2.capacity_bytes);
    try testing.expectEqual(@as(u32, 25_000), csd2.max_tran_speed_khz);

    // CSD v1.0 (SDSC): csd_ver=0, READ_BL_LEN=9 (512B), C_SIZE=1023, C_SIZE_MULT=7 (mult=512) -> 256 MiB.
    const csd1_raw = [16]u8{
        0x00, 0x26, 0x00, 0x32, 0x5F, 0x59, 0x00, 0xFF,
        0xC0, 0x03, 0x80, 0x00, 0x00, 0x00, 0x00, 0x01,
    };
    const csd1 = try comms.CsdInfo.decode(&csd1_raw);
    try testing.expectEqual(comms.CardKind.sdsc_v1, csd1.kind);
    try testing.expectEqual(@as(u64, 524_288), csd1.sector_count);

    // Reserved CSD version 3 rejected.
    var bad_csd = mock.csd;
    bad_csd[0] = 0xC0;
    try testing.expectError(comms.SdError.InvalidCsd, comms.CsdInfo.decode(&bad_csd));
}

test "SdhiBlockDevice dirty-block cache hits, LRU write-back eviction, and explicit flush" {
    var card = MockSdCard{};
    var sd = comms.SdhiBlockDevice(2).init(card.io());
    try sd.mount();

    var s0: [comms.SECTOR_SIZE]u8 = @splat(0x11);
    var s1: [comms.SECTOR_SIZE]u8 = @splat(0x22);
    var s2: [comms.SECTOR_SIZE]u8 = @splat(0x33);

    // Writing LBA 0 and LBA 1 fills both cache slots without hitting HW yet.
    try sd.writeSector(0, &s0);
    try sd.writeSector(1, &s1);
    try testing.expectEqual(@as(usize, 2), sd.dirtyCount());
    try testing.expectEqual(@as(u32, 0), card.hw_writes);

    // Reading LBA 0 is a cache hit (0 HW reads) and refreshes LBA 0 LRU timestamp.
    var read_back: [comms.SECTOR_SIZE]u8 = undefined;
    try sd.readSector(0, &read_back);
    try testing.expectEqual(@as(u32, 0), card.hw_reads);
    try testing.expectEqual(@as(u32, 1), sd.cache_hits);
    try testing.expectEqual(@as(u8, 0x11), read_back[0]);

    // Writing LBA 2 evicts LRU LBA 1 and automatically writes LBA 1 back to hardware!
    try sd.writeSector(2, &s2);
    try testing.expectEqual(@as(u32, 1), sd.evictions);
    try testing.expectEqual(@as(u32, 1), card.hw_writes);
    try testing.expectEqual(@as(u8, 0x22), card.sectors[1][0]);

    // Explicit flushAll persists LBA 0 & LBA 2 and calls syncHardware.
    const flushed = try sd.flushAll();
    try testing.expectEqual(@as(usize, 2), flushed);
    try testing.expectEqual(@as(usize, 0), sd.dirtyCount());
    try testing.expectEqual(@as(u32, 1), card.hw_syncs);
    try testing.expectEqual(@as(u8, 0x11), card.sectors[0][0]);
    try testing.expectEqual(@as(u8, 0x33), card.sectors[2][0]);
}

test "SdhiBlockDevice latches safe hot-eject error on removal and clears only after full remount" {
    var card = MockSdCard{};
    var sd = comms.SdhiBlockDevice(4).init(card.io());
    try sd.mount();

    const s0: [comms.SECTOR_SIZE]u8 = @splat(0xAA);
    try sd.writeSector(0, &s0);
    try testing.expectEqual(@as(usize, 1), sd.dirtyCount());

    // User yanks microSD card mid-session!
    card.inserted = false;
    var out: [comms.SECTOR_SIZE]u8 = undefined;
    try testing.expectError(comms.SdError.HotEjectLatched, sd.readSector(0, &out));
    try testing.expect(sd.isHotEjectLatched());
    try testing.expectEqual(@as(u32, 1), sd.dropped_dirty_on_eject);
    try testing.expectEqual(@as(usize, 0), sd.dirtyCount());

    // Simply re-inserting card does NOT clear the latch (prevents writing stale blocks to new card!).
    card.inserted = true;
    try testing.expectError(comms.SdError.HotEjectLatched, sd.writeSector(0, &s0));
    try testing.expectError(comms.SdError.HotEjectLatched, sd.flushAll());

    // Explicit remount clears latch cleanly and restores normal I/O.
    try sd.mount();
    try testing.expect(!sd.isHotEjectLatched());
    try sd.writeSector(0, &s0);
    try testing.expectEqual(@as(usize, 1), try sd.flushAll());
}

test "SdhiBlockDevice enforces write-protect and out-of-range checks" {
    var card = MockSdCard{ .write_protected = true };
    var sd = comms.SdhiBlockDevice(2).init(card.io());
    try sd.mount();

    const s0: [comms.SECTOR_SIZE]u8 = @splat(0x55);
    try testing.expectError(comms.SdError.WriteProtected, sd.writeSector(0, &s0));

    var out: [comms.SECTOR_SIZE]u8 = undefined;
    try testing.expectError(comms.SdError.OutOfRange, sd.readSector(999_999, &out));
}

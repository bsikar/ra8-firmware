//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap SDHI block-device driver:
//! - SD v1.0 (SDSC) & v2.0 (SDHC/SDXC) 128-bit CID & CSD register decoders
//! - Fixed-capacity write-back dirty-block cache with LRU eviction & explicit flush
//! - Safe hot-eject error latch preventing stale writes after mid-session removal.

const std = @import("std");
const bus_mod = @import("bus.zig");

const BusError = bus_mod.BusError;
const BlockIo = bus_mod.BlockIo;
pub const SECTOR_SIZE = bus_mod.SECTOR_SIZE;

pub const SdError = error{
    CardNotPresent,
    HotEjectLatched,
    NotInitialized,
    WriteProtected,
    InvalidCsd,
    OutOfRange,
    IoFailed,
};

pub const CardKind = enum(u8) {
    sdsc_v1 = 0,
    sdhc_sdxc_v2 = 1,
};

/// Decoded 128-bit SD Card Identification (CID) register (MSB-first raw[0..16]).
pub const CidInfo = struct {
    manufacturer_id: u8 = 0,
    oem_id: [2]u8 = .{ 0, 0 },
    product_name: [5]u8 = @splat(0),
    product_rev_major: u4 = 0,
    product_rev_minor: u4 = 0,
    serial_number: u32 = 0,
    mfg_year: u16 = 2000,
    mfg_month: u8 = 1,

    pub fn decode(raw: *const [16]u8) CidInfo {
        const mdt_hi: u16 = raw[13] & 0x0F;
        const mdt_lo: u16 = raw[14];
        const mdt: u16 = (mdt_hi << 8) | mdt_lo;
        const year_off: u16 = (mdt >> 4) & 0xFF;
        const month: u8 = @intCast(mdt & 0x0F);
        return .{
            .manufacturer_id = raw[0],
            .oem_id = .{ raw[1], raw[2] },
            .product_name = .{ raw[3], raw[4], raw[5], raw[6], raw[7] },
            .product_rev_major = @truncate(raw[8] >> 4),
            .product_rev_minor = @truncate(raw[8] & 0x0F),
            .serial_number = std.mem.readInt(u32, raw[9..13], .big),
            .mfg_year = 2000 + year_off,
            .mfg_month = month,
        };
    }
};

/// Decoded 128-bit SD Card-Specific Data (CSD) register (v1.0 & v2.0).
pub const CsdInfo = struct {
    kind: CardKind = .sdhc_sdxc_v2,
    sector_count: u64 = 0,
    capacity_bytes: u64 = 0,
    max_tran_speed_khz: u32 = 25_000,
    perm_write_protect: bool = false,
    tmp_write_protect: bool = false,

    pub fn decode(raw: *const [16]u8) SdError!CsdInfo {
        const csd_ver: u2 = @truncate(raw[0] >> 6);
        const perm_wp = ((raw[14] >> 5) & 1) != 0;
        const tmp_wp = ((raw[14] >> 4) & 1) != 0;
        const speed_khz = decodeTranSpeedKhz(raw[3]);

        switch (csd_ver) {
            // CSD Version 2.0 (SDHC / SDXC): C_SIZE is 22 bits at bits [69:48] -> raw[7..10].
            1 => {
                const c_size: u64 = (@as(u64, raw[7] & 0x3F) << 16) |
                    (@as(u64, raw[8]) << 8) |
                    @as(u64, raw[9]);
                const sectors = (c_size + 1) * 1024;
                return .{
                    .kind = .sdhc_sdxc_v2,
                    .sector_count = sectors,
                    .capacity_bytes = sectors * SECTOR_SIZE,
                    .max_tran_speed_khz = speed_khz,
                    .perm_write_protect = perm_wp,
                    .tmp_write_protect = tmp_wp,
                };
            },
            // CSD Version 1.0 (SDSC): READ_BL_LEN [83:80], C_SIZE [73:62], C_SIZE_MULT [49:47].
            0 => {
                const read_bl_len: u4 = @truncate(raw[5] & 0x0F);
                if (read_bl_len < 9 or read_bl_len > 11) return SdError.InvalidCsd;
                const c_size: u64 = (@as(u64, raw[6] & 0x03) << 10) |
                    (@as(u64, raw[7]) << 2) |
                    @as(u64, raw[8] >> 6);
                const c_size_mult: u3 = @truncate(((raw[9] & 0x03) << 1) | (raw[10] >> 7));
                const mult: u64 = @as(u64, 1) << (@as(u6, c_size_mult) + 2);
                const block_len: u64 = @as(u64, 1) << read_bl_len;
                const cap = (c_size + 1) * mult * block_len;
                return .{
                    .kind = .sdsc_v1,
                    .sector_count = cap / SECTOR_SIZE,
                    .capacity_bytes = cap,
                    .max_tran_speed_khz = speed_khz,
                    .perm_write_protect = perm_wp,
                    .tmp_write_protect = tmp_wp,
                };
            },
            else => return SdError.InvalidCsd,
        }
    }
};

fn decodeTranSpeedKhz(raw_byte: u8) u32 {
    const unit_khz: u32 = switch (raw_byte & 0x07) {
        0 => 100,
        1 => 1000,
        2 => 10_000,
        3 => 100_000,
        else => 0,
    };
    const mult_x10: u32 = switch ((raw_byte >> 3) & 0x0F) {
        1 => 10,
        2 => 12,
        3 => 13,
        4 => 15,
        5 => 20,
        6 => 25,
        7 => 30,
        8 => 35,
        9 => 40,
        10 => 45,
        11 => 50,
        12 => 55,
        13 => 60,
        14 => 70,
        15 => 80,
        else => 0,
    };
    return (unit_khz * mult_x10) / 10;
}

const CacheSlot = struct {
    valid: bool = false,
    dirty: bool = false,
    lba: u32 = 0,
    last_use: u64 = 0,
    data: [SECTOR_SIZE]u8 = @splat(0),
};

/// Zero-heap SDHI block device with configurable `cache_slots` dirty-block cache
/// and safe hot-eject error latch.
pub fn SdhiBlockDevice(comptime cache_slots: usize) type {
    return struct {
        const Self = @This();

        io: BlockIo,
        initialized: bool = false,
        hot_eject_latched: bool = false,
        cid: CidInfo = .{},
        csd: CsdInfo = .{},
        cache: [cache_slots]CacheSlot = @splat(.{}),
        use_seq: u64 = 0,

        // Telemetry counters
        cache_hits: u32 = 0,
        cache_misses: u32 = 0,
        evictions: u32 = 0,
        flushes: u32 = 0,
        dropped_dirty_on_eject: u32 = 0,

        pub fn init(io: BlockIo) Self {
            return .{ .io = io };
        }

        pub fn isHotEjectLatched(self: *const Self) bool {
            return self.hot_eject_latched;
        }

        pub fn dirtyCount(self: *const Self) usize {
            var n: usize = 0;
            for (self.cache) |s| {
                if (s.valid and s.dirty) n += 1;
            }
            return n;
        }

        /// Probe inserted card, decode CID & CSD, and reset cache cleanly.
        /// Explicitly clears any prior hot-eject latch once a fresh card mounts.
        pub fn mount(self: *Self) SdError!void {
            self.invalidateCache(false);
            if (!self.io.isCardInserted(self.io.ptr)) {
                self.initialized = false;
                return SdError.CardNotPresent;
            }
            var cid_raw: [16]u8 = undefined;
            var csd_raw: [16]u8 = undefined;
            self.io.readCidCsd(self.io.ptr, &cid_raw, &csd_raw) catch |err| {
                self.initialized = false;
                return self.handleIoFailure(err);
            };
            self.csd = try CsdInfo.decode(&csd_raw);
            self.cid = CidInfo.decode(&cid_raw);
            self.hot_eject_latched = false;
            self.initialized = true;
        }

        pub fn readSector(self: *Self, lba: u32, out: *[SECTOR_SIZE]u8) SdError!void {
            try self.checkReady(lba, false);
            if (self.findSlot(lba)) |idx| {
                self.cache_hits += 1;
                self.use_seq += 1;
                self.cache[idx].last_use = self.use_seq;
                out.* = self.cache[idx].data;
                return;
            }

            self.cache_misses += 1;
            const slot_idx = try self.allocSlot();
            self.io.readSector(self.io.ptr, lba, &self.cache[slot_idx].data) catch |err| {
                return self.handleIoFailure(err);
            };
            self.use_seq += 1;
            self.cache[slot_idx].valid = true;
            self.cache[slot_idx].dirty = false;
            self.cache[slot_idx].lba = lba;
            self.cache[slot_idx].last_use = self.use_seq;
            out.* = self.cache[slot_idx].data;
        }

        pub fn writeSector(self: *Self, lba: u32, data: *const [SECTOR_SIZE]u8) SdError!void {
            try self.checkReady(lba, true);
            if (self.findSlot(lba)) |idx| {
                self.cache_hits += 1;
                self.use_seq += 1;
                self.cache[idx].data = data.*;
                self.cache[idx].dirty = true;
                self.cache[idx].last_use = self.use_seq;
                return;
            }

            self.cache_misses += 1;
            const slot_idx = try self.allocSlot();
            self.use_seq += 1;
            self.cache[slot_idx].valid = true;
            self.cache[slot_idx].dirty = true;
            self.cache[slot_idx].lba = lba;
            self.cache[slot_idx].last_use = self.use_seq;
            self.cache[slot_idx].data = data.*;
        }

        /// Flush all dirty cached sectors to hardware in LBA order and sync card.
        pub fn flushAll(self: *Self) SdError!usize {
            if (self.hot_eject_latched) return SdError.HotEjectLatched;
            if (!self.initialized) return SdError.NotInitialized;
            if (!self.io.isCardInserted(self.io.ptr)) {
                self.latchHotEject();
                return SdError.HotEjectLatched;
            }

            var flushed: usize = 0;
            for (&self.cache) |*slot| {
                if (slot.valid and slot.dirty) {
                    self.io.writeSector(self.io.ptr, slot.lba, &slot.data) catch |err| {
                        return self.handleIoFailure(err);
                    };
                    slot.dirty = false;
                    flushed += 1;
                }
            }
            if (self.io.syncHardware) |sync_fn| {
                sync_fn(self.io.ptr) catch |err| return self.handleIoFailure(err);
            }
            self.flushes += 1;
            return flushed;
        }

        /// Explicitly check card-detect pin; latches hot-eject immediately if removed.
        pub fn pollCardDetect(self: *Self) bool {
            if (self.initialized and !self.io.isCardInserted(self.io.ptr)) {
                self.latchHotEject();
                return false;
            }
            return self.initialized and !self.hot_eject_latched;
        }

        fn checkReady(self: *Self, lba: u32, for_write: bool) SdError!void {
            if (self.hot_eject_latched) return SdError.HotEjectLatched;
            if (!self.initialized) return SdError.NotInitialized;
            if (!self.io.isCardInserted(self.io.ptr)) {
                self.latchHotEject();
                return SdError.HotEjectLatched;
            }
            if (lba >= self.csd.sector_count) return SdError.OutOfRange;
            if (for_write and (self.io.isWriteProtected(self.io.ptr) or
                self.csd.perm_write_protect or self.csd.tmp_write_protect))
            {
                return SdError.WriteProtected;
            }
        }

        fn findSlot(self: *const Self, lba: u32) ?usize {
            for (self.cache, 0..) |s, i| {
                if (s.valid and s.lba == lba) return i;
            }
            return null;
        }

        fn allocSlot(self: *Self) SdError!usize {
            for (self.cache, 0..) |s, i| {
                if (!s.valid) return i;
            }
            // Evict least-recently-used slot, writing back first if dirty.
            var victim: usize = 0;
            var best_seq: u64 = self.cache[0].last_use;
            var i: usize = 1;
            while (i < self.cache.len) : (i += 1) {
                if (self.cache[i].last_use < best_seq) {
                    best_seq = self.cache[i].last_use;
                    victim = i;
                }
            }
            if (self.cache[victim].dirty) {
                self.io.writeSector(self.io.ptr, self.cache[victim].lba, &self.cache[victim].data) catch |err| {
                    return self.handleIoFailure(err);
                };
                self.cache[victim].dirty = false;
            }
            self.cache[victim].valid = false;
            self.evictions += 1;
            return victim;
        }

        fn latchHotEject(self: *Self) void {
            self.hot_eject_latched = true;
            self.initialized = false;
            self.invalidateCache(true);
        }

        fn invalidateCache(self: *Self, count_dropped_dirty: bool) void {
            for (&self.cache) |*s| {
                if (count_dropped_dirty and s.valid and s.dirty) {
                    self.dropped_dirty_on_eject += 1;
                }
                s.valid = false;
                s.dirty = false;
            }
        }

        fn handleIoFailure(self: *Self, err: BusError) SdError {
            if (err == BusError.MediaRemoved or !self.io.isCardInserted(self.io.ptr)) {
                self.latchHotEject();
                return SdError.HotEjectLatched;
            }
            return switch (err) {
                BusError.WriteProtected => SdError.WriteProtected,
                BusError.OutOfRange => SdError.OutOfRange,
                else => SdError.IoFailed,
            };
        }
    };
}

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

const comms = @import("root.zig");
const testing = std.testing;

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

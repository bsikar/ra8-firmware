//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native wear-levelled NOR flash partition (`NorPartition`) backed directly by
//! `ra8_wear_level.NorStore`. Zero dynamic heap allocation.

const std = @import("std");
const wl = @import("ra8_wear_level");
const fw_core = @import("fw_core");

pub const Error = wl.Error;
pub const NorDriver = wl.NorDriver;
pub const WearStats = wl.WearStats;

pub const sector_bytes: u16 = 512;
pub const max_blocks: usize = 128;
pub const cache_entries: usize = 128;

/// Low-level NOR flash driver vtable plus flash erase-block geometry.
pub const DriverGeometry = struct {
    driver: NorDriver,
    total_blocks: u32,
    block_size: u32,
    verify_erased: bool = true,
};

/// Driver bring-up callback returning a native `NorDriver` and flash geometry.
pub const DriverInitFn = *const fn () Error!DriverGeometry;

/// Self-contained, zero-heap wear-levelled NOR partition backed by `NorStore`.
pub const NorPartition = struct {
    opened: bool = false,
    store: wl.NorStore = undefined,
    sector_cache: [cache_entries]wl.SectorCacheEntry = undefined,
    erase_counts: [max_blocks]u32 = undefined,
    block_meta: [max_blocks]wl.NorBlockMeta = undefined,
    block_usages: [max_blocks]wl.BlockUsage = undefined,
    bbt_storage: [wl.BadBlockTable.requiredBytes(max_blocks)]u8 = undefined,
    sector_scratch: [sector_bytes]u8 = undefined,

    fn bindStore(self: *NorPartition, driver_init: DriverInitFn) Error!void {
        const geom = try driver_init();
        if (geom.total_blocks == 0 or geom.total_blocks > max_blocks or geom.block_size == 0) {
            return Error.InvalidGeometry;
        }
        const bufs: wl.NorBuffers = .{
            .sector_cache = self.sector_cache[0..cache_entries],
            .erase_counts = self.erase_counts[0..geom.total_blocks],
            .block_meta = self.block_meta[0..geom.total_blocks],
            .block_usages = self.block_usages[0..geom.total_blocks],
            .bbt_storage = self.bbt_storage[0..wl.BadBlockTable.requiredBytes(geom.total_blocks)],
            .sector_scratch = &self.sector_scratch,
        };
        const cfg: wl.NorConfig = .{
            .total_blocks = geom.total_blocks,
            .block_size = geom.block_size,
            .sector_size = sector_bytes,
            .spare_blocks = 1,
            .logical_sectors = 0,
            .max_wear_delta = 16,
            .verify_erased = geom.verify_erased and (geom.driver.verifyErasedFn != null),
        };
        self.store = try wl.NorStore.init(geom.driver, cfg, bufs);
    }

    pub fn format(self: *NorPartition, driver_init: DriverInitFn) Error!void {
        self.opened = false;
        try self.bindStore(driver_init);
        try self.store.format();
        self.opened = true;
    }

    pub fn open(self: *NorPartition, driver_init: DriverInitFn) Error!void {
        self.opened = false;
        try self.bindStore(driver_init);
        try self.store.open();
        self.opened = true;
    }

    pub fn close(self: *NorPartition) Error!void {
        if (!self.opened) return Error.NotOpen;
        self.store.close();
        self.opened = false;
    }

    pub fn readSector(self: *NorPartition, logical_sector: u32, out: *[sector_bytes]u8) Error!void {
        if (!self.opened) return Error.NotOpen;
        try self.store.readSector(logical_sector, out);
    }

    pub fn writeSector(self: *NorPartition, logical_sector: u32, data: *const [sector_bytes]u8) Error!void {
        if (!self.opened) return Error.NotOpen;
        try self.store.writeSector(logical_sector, data);
    }

    pub fn releaseSector(self: *NorPartition, logical_sector: u32) Error!void {
        if (!self.opened) return Error.NotOpen;
        try self.store.releaseSector(logical_sector);
    }

    pub fn stats(self: *const NorPartition) WearStats {
        if (!self.opened) return .{};
        return self.store.stats();
    }

    pub fn usableSectors(self: *const NorPartition) u64 {
        if (!self.opened) return 0;
        return self.store.usable_sectors;
    }

    pub fn isOpen(self: *const NorPartition) bool {
        return self.opened;
    }
};

fn mapErr(err: Error) fw_core.err.Err {
    return switch (err) {
        Error.SectorNotFound => fw_core.err.not_found,
        Error.NoFreeSpace => fw_core.err.no_mem,
        Error.OutOfRange => fw_core.err.out_of_range,
        Error.NotOpen => fw_core.err.not_initialized,
        else => fw_core.err.hw_init_failed,
    };
}

/// Type-erased `fw_core.err.Err` bridge used by `fw_cache_store` so core packages
/// do not require a hard standalone dependency on `ra8_wear_level`.
pub fn formatPartition(part_opt: ?*anyopaque, driver_init_opt: ?*const anyopaque) fw_core.err.Err {
    const part: *NorPartition = @ptrCast(@alignCast(part_opt orelse return fw_core.err.null_ptr));
    const driver_init: DriverInitFn = @ptrCast(@alignCast(driver_init_opt orelse return fw_core.err.null_ptr));
    part.format(driver_init) catch |err| return mapErr(err);
    return fw_core.err.ok;
}

pub fn openPartition(part_opt: ?*anyopaque, driver_init_opt: ?*const anyopaque) fw_core.err.Err {
    const part: *NorPartition = @ptrCast(@alignCast(part_opt orelse return fw_core.err.null_ptr));
    const driver_init: DriverInitFn = @ptrCast(@alignCast(driver_init_opt orelse return fw_core.err.null_ptr));
    part.open(driver_init) catch |err| return mapErr(err);
    return fw_core.err.ok;
}

pub fn closePartition(part_opt: ?*anyopaque) fw_core.err.Err {
    const part: *NorPartition = @ptrCast(@alignCast(part_opt orelse return fw_core.err.null_ptr));
    part.close() catch |err| return mapErr(err);
    return fw_core.err.ok;
}

pub fn readPartitionSector(part_opt: ?*anyopaque, logical_sector: u32, out_opt: ?[*]u8) fw_core.err.Err {
    const part: *NorPartition = @ptrCast(@alignCast(part_opt orelse return fw_core.err.null_ptr));
    const out = out_opt orelse return fw_core.err.null_ptr;
    part.readSector(logical_sector, out[0..sector_bytes]) catch |err| return mapErr(err);
    return fw_core.err.ok;
}

pub fn writePartitionSector(part_opt: ?*anyopaque, logical_sector: u32, in_opt: ?[*]const u8) fw_core.err.Err {
    const part: *NorPartition = @ptrCast(@alignCast(part_opt orelse return fw_core.err.null_ptr));
    const in = in_opt orelse return fw_core.err.null_ptr;
    part.writeSector(logical_sector, in[0..sector_bytes]) catch |err| return mapErr(err);
    return fw_core.err.ok;
}

pub fn releasePartitionSector(part_opt: ?*anyopaque, logical_sector: u32) fw_core.err.Err {
    const part: *NorPartition = @ptrCast(@alignCast(part_opt orelse return fw_core.err.null_ptr));
    part.releaseSector(logical_sector) catch |err| return mapErr(err);
    return fw_core.err.ok;
}

test {
    _ = partition_tests;
}

const partition_tests = struct {
    const testing = std.testing;
    const test_blocks: u32 = 8;
    const test_block_bytes: u32 = 4096;
    var backing: [test_blocks * test_block_bytes]u8 = @splat(0xFF);

    fn mockRead(_: ?*anyopaque, off: u64, dst: []u8) Error!void {
        const start: usize = @intCast(off);
        if (start + dst.len > backing.len) return Error.OutOfRange;
        @memcpy(dst, backing[start..][0..dst.len]);
    }

    fn mockProgram(_: ?*anyopaque, off: u64, src: []const u8) Error!void {
        const start: usize = @intCast(off);
        if (start + src.len > backing.len) return Error.OutOfRange;
        for (backing[start..][0..src.len], src) |*b, s| b.* &= s;
    }

    fn mockErase(_: ?*anyopaque, block: u32) Error!void {
        if (block >= test_blocks) return Error.OutOfRange;
        const start = @as(usize, block) * test_block_bytes;
        @memset(backing[start..][0..test_block_bytes], 0xFF);
    }

    fn mockVerify(_: ?*anyopaque, block: u32) Error!bool {
        if (block >= test_blocks) return Error.OutOfRange;
        const start = @as(usize, block) * test_block_bytes;
        for (backing[start..][0..test_block_bytes]) |b| {
            if (b != 0xFF) return false;
        }
        return true;
    }

    fn mockInit() Error!DriverGeometry {
        return .{
            .driver = .{
                .ctx = null,
                .readFn = mockRead,
                .programFn = mockProgram,
                .eraseBlockFn = mockErase,
                .verifyErasedFn = mockVerify,
            },
            .total_blocks = test_blocks,
            .block_size = test_block_bytes,
            .verify_erased = true,
        };
    }

    test "NorPartition format, write, read, release, reopen roundtrip" {
        @memset(&backing, 0xFF);
        var part: NorPartition = .{};
        try testing.expect(!part.isOpen());
        try testing.expectEqual(@as(u64, 0), part.usableSectors());

        try part.format(&mockInit);
        try testing.expect(part.isOpen());
        try testing.expectEqual(@as(u64, 48), part.usableSectors());

        var wr: [sector_bytes]u8 = @splat(0x5A);
        var rd: [sector_bytes]u8 = @splat(0);
        try testing.expectError(Error.SectorNotFound, part.readSector(0, &rd));
        try part.writeSector(0, &wr);
        try part.readSector(0, &rd);
        try testing.expectEqualSlices(u8, &wr, &rd);

        try part.close();
        try testing.expect(!part.isOpen());

        try part.open(&mockInit);
        @memset(&rd, 0);
        try part.readSector(0, &rd);
        try testing.expectEqualSlices(u8, &wr, &rd);

        try part.releaseSector(0);
        try testing.expectError(Error.SectorNotFound, part.readSector(0, &rd));
        try part.close();
    }

    test "type-erased partition bridge functions map errors cleanly" {
        @memset(&backing, 0xFF);
        var part: NorPartition = .{};
        try testing.expectEqual(fw_core.err.null_ptr, formatPartition(null, @ptrCast(&mockInit)));
        try testing.expectEqual(fw_core.err.null_ptr, formatPartition(&part, null));
        try testing.expectEqual(fw_core.err.ok, formatPartition(&part, @ptrCast(&mockInit)));

        var buf: [sector_bytes]u8 = @splat(0xC3);
        try testing.expectEqual(fw_core.err.not_found, readPartitionSector(&part, 2, &buf));
        try testing.expectEqual(fw_core.err.ok, writePartitionSector(&part, 2, &buf));
        @memset(&buf, 0);
        try testing.expectEqual(fw_core.err.ok, readPartitionSector(&part, 2, &buf));
        try testing.expectEqual(@as(u8, 0xC3), buf[0]);
        try testing.expectEqual(fw_core.err.ok, releasePartitionSector(&part, 2));
        try testing.expectEqual(fw_core.err.ok, closePartition(&part));
    }
};

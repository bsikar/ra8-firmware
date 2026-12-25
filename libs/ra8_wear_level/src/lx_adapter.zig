//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Uniform block-device adapter (`BlockBackend`) exposing either `NorStore` or
//! `NandStore` with `ra8_fs_backend_t` / `port/levelx/src/lx_fs_backend.zig`
//! semantics:
//! - Multi-sector `readBlocks` / `writeBlocks` / `releaseBlocks`
//! - Unmapped sectors (`Error.SectorNotFound`) read back as erased `0xFF`
//! - Coalesced multi-sector writes on `NandStore` via `writeSectors`

const std = @import("std");
const types = @import("types.zig");
const nor = @import("nor.zig");
const nand = @import("nand.zig");

const Error = types.Error;
const NorStore = nor.NorStore;
const NandStore = nand.NandStore;

pub const erased_byte: u8 = 0xFF;

pub const Capacity = struct {
    block_count: u64,
    block_size: u32,
};

pub const BlockBackend = struct {
    ctx: *anyopaque,
    readBlocksFn: *const fn (ctx: *anyopaque, lba: u64, count: u32, dst: []u8) Error!void,
    writeBlocksFn: *const fn (ctx: *anyopaque, lba: u64, count: u32, src: []const u8) Error!void,
    releaseBlocksFn: *const fn (ctx: *anyopaque, lba: u64, count: u32) Error!void,
    getCapacityFn: *const fn (ctx: *anyopaque) Error!Capacity,

    pub fn readBlocks(self: BlockBackend, lba: u64, count: u32, dst: []u8) Error!void {
        return self.readBlocksFn(self.ctx, lba, count, dst);
    }

    pub fn writeBlocks(self: BlockBackend, lba: u64, count: u32, src: []const u8) Error!void {
        return self.writeBlocksFn(self.ctx, lba, count, src);
    }

    pub fn releaseBlocks(self: BlockBackend, lba: u64, count: u32) Error!void {
        return self.releaseBlocksFn(self.ctx, lba, count);
    }

    pub fn getCapacity(self: BlockBackend) Error!Capacity {
        return self.getCapacityFn(self.ctx);
    }

    /// Bind an open `NorStore` as a free-overwrite `BlockBackend` compatible
    /// with `fw_fs` and `fw_cache_store`.
    pub fn fromNor(store: *NorStore) BlockBackend {
        return .{
            .ctx = store,
            .readBlocksFn = norReadBlocks,
            .writeBlocksFn = norWriteBlocks,
            .releaseBlocksFn = norReleaseBlocks,
            .getCapacityFn = norGetCapacity,
        };
    }

    /// Bind an open `NandStore` as a free-overwrite `BlockBackend` compatible
    /// with `fw_fs` and `fw_cache_store`.
    pub fn fromNand(store: *NandStore) BlockBackend {
        return .{
            .ctx = store,
            .readBlocksFn = nandReadBlocks,
            .writeBlocksFn = nandWriteBlocks,
            .releaseBlocksFn = nandReleaseBlocks,
            .getCapacityFn = nandGetCapacity,
        };
    }
};

fn norReadBlocks(ctx: *anyopaque, lba: u64, count: u32, dst: []u8) Error!void {
    const store: *NorStore = @ptrCast(@alignCast(ctx));
    if (!store.open_flag) return Error.NotOpen;
    if (lba > store.usable_sectors or count > store.usable_sectors - lba) return Error.OutOfRange;
    const sec_sz: usize = store.cfg.sector_size;
    const total_bytes = std.math.mul(usize, @as(usize, count), sec_sz) catch return Error.BufferTooSmall;
    if (dst.len < total_bytes) return Error.BufferTooSmall;

    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const off: usize = @as(usize, i) * sec_sz;
        const slice = dst[off .. off + sec_sz];
        store.readSector(@intCast(lba + i), slice) catch |err| {
            if (err == Error.SectorNotFound) {
                @memset(slice, erased_byte);
            } else {
                return err;
            }
        };
    }
}

fn norWriteBlocks(ctx: *anyopaque, lba: u64, count: u32, src: []const u8) Error!void {
    const store: *NorStore = @ptrCast(@alignCast(ctx));
    if (!store.open_flag) return Error.NotOpen;
    if (lba > store.usable_sectors or count > store.usable_sectors - lba) return Error.OutOfRange;
    const sec_sz: usize = store.cfg.sector_size;
    const total_bytes = std.math.mul(usize, @as(usize, count), sec_sz) catch return Error.BufferTooSmall;
    if (src.len < total_bytes) return Error.BufferTooSmall;

    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const off: usize = @as(usize, i) * sec_sz;
        try store.writeSector(@intCast(lba + i), src[off .. off + sec_sz]);
    }
}

fn norReleaseBlocks(ctx: *anyopaque, lba: u64, count: u32) Error!void {
    const store: *NorStore = @ptrCast(@alignCast(ctx));
    if (!store.open_flag) return Error.NotOpen;
    if (lba > store.usable_sectors or count > store.usable_sectors - lba) return Error.OutOfRange;

    var i: u32 = 0;
    while (i < count) : (i += 1) {
        try store.releaseSector(@intCast(lba + i));
    }
}

fn norGetCapacity(ctx: *anyopaque) Error!Capacity {
    const store: *NorStore = @ptrCast(@alignCast(ctx));
    if (!store.open_flag) return Error.NotOpen;
    return .{
        .block_count = store.usable_sectors,
        .block_size = store.cfg.sector_size,
    };
}

fn nandReadBlocks(ctx: *anyopaque, lba: u64, count: u32, dst: []u8) Error!void {
    const store: *NandStore = @ptrCast(@alignCast(ctx));
    if (!store.open_flag) return Error.NotOpen;
    if (lba > store.usable_sectors or count > store.usable_sectors - lba) return Error.OutOfRange;
    const sec_sz: usize = store.cfg.page_size;
    const total_bytes = std.math.mul(usize, @as(usize, count), sec_sz) catch return Error.BufferTooSmall;
    if (dst.len < total_bytes) return Error.BufferTooSmall;

    var i: u32 = 0;
    while (i < count) : (i += 1) {
        const off: usize = @as(usize, i) * sec_sz;
        const slice = dst[off .. off + sec_sz];
        store.readSector(lba + i, slice) catch |err| {
            if (err == Error.SectorNotFound) {
                @memset(slice, erased_byte);
            } else {
                return err;
            }
        };
    }
}

fn nandWriteBlocks(ctx: *anyopaque, lba: u64, count: u32, src: []const u8) Error!void {
    const store: *NandStore = @ptrCast(@alignCast(ctx));
    return store.writeSectors(lba, count, src);
}

fn nandReleaseBlocks(ctx: *anyopaque, lba: u64, count: u32) Error!void {
    const store: *NandStore = @ptrCast(@alignCast(ctx));
    if (!store.open_flag) return Error.NotOpen;
    if (lba > store.usable_sectors or count > store.usable_sectors - lba) return Error.OutOfRange;

    var i: u32 = 0;
    while (i < count) : (i += 1) {
        try store.releaseSector(lba + i);
    }
}

fn nandGetCapacity(ctx: *anyopaque) Error!Capacity {
    const store: *NandStore = @ptrCast(@alignCast(ctx));
    if (!store.open_flag) return Error.NotOpen;
    return .{
        .block_count = store.usable_sectors,
        .block_size = store.cfg.page_size,
    };
}

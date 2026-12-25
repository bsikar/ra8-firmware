//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared erase-count balancing and dynamic/static wear-leveling selection
//! policies for both NOR sector-mapped and NAND block-mapped stores.

const std = @import("std");
const bbt_mod = @import("bbt.zig");
const BadBlockTable = bbt_mod.BadBlockTable;

/// Default maximum allowed erase-count spread (`max - min`) before static
/// wear-leveling relocates a cold live block to rebalance wear.
pub const default_max_wear_delta: u32 = 16;

/// Coarse lifecycle state tracked per physical erase block.
pub const BlockUsage = enum(u8) {
    /// Erased and ready for allocation.
    free = 0,
    /// Partially or fully populated with live data (and possibly obsolete slots).
    in_use = 1,
    /// Contains no live data; waiting to be erased back to `.free`.
    dirty = 2,
    /// Unusable (factory bad, runtime bad, or reserved).
    unusable = 3,
};

/// Select the `.free` usable block with the lowest erase count (dynamic
/// wear-leveling). Tie-breaks deterministically starting from `cursor` so wear
/// rotates evenly across blocks with equal erase counts.
pub fn selectLowestWearFree(
    bbt: *const BadBlockTable,
    erase_counts: []const u32,
    usages: []const BlockUsage,
    cursor: u32,
) ?u32 {
    const n_usize = @min(erase_counts.len, usages.len);
    if (n_usize == 0 or n_usize > std.math.maxInt(u32)) return null;
    const n: u32 = @intCast(n_usize);
    const start = cursor % n;

    var best_block: ?u32 = null;
    var best_erases: u32 = 0xFFFF_FFFF;

    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const blk: u32 = if (i < n - start) start + i else i - (n - start);
        if (!bbt.isUsable(blk)) continue;
        if (usages[blk] != .free) continue;
        const ec = erase_counts[blk];
        if (best_block == null or ec < best_erases) {
            best_block = blk;
            best_erases = ec;
        }
    }
    return best_block;
}

/// Select the `.free` usable block with the HIGHEST erase count. Used as the
/// destination when static wear-leveling relocates cold data out of a low-wear
/// block so that cold data settles onto higher-wear silicon while low-wear
/// blocks re-enter the hot write pool.
pub fn selectHighestWearFree(
    bbt: *const BadBlockTable,
    erase_counts: []const u32,
    usages: []const BlockUsage,
    cursor: u32,
) ?u32 {
    const n_usize = @min(erase_counts.len, usages.len);
    if (n_usize == 0 or n_usize > std.math.maxInt(u32)) return null;
    const n: u32 = @intCast(n_usize);
    const start = cursor % n;

    var best_block: ?u32 = null;
    var best_erases: u32 = 0;

    var i: u32 = 0;
    while (i < n) : (i += 1) {
        const blk: u32 = if (i < n - start) start + i else i - (n - start);
        if (!bbt.isUsable(blk)) continue;
        if (usages[blk] != .free) continue;
        const ec = erase_counts[blk];
        if (best_block == null or ec > best_erases) {
            best_block = blk;
            best_erases = ec;
        }
    }
    return best_block;
}

/// Select the `.dirty` usable block with the lowest erase count for immediate
/// zero-copy reclamation.
pub fn selectLowestWearDirty(
    bbt: *const BadBlockTable,
    erase_counts: []const u32,
    usages: []const BlockUsage,
) ?u32 {
    const n_usize = @min(erase_counts.len, usages.len);
    if (n_usize == 0 or n_usize > std.math.maxInt(u32)) return null;
    const n: u32 = @intCast(n_usize);
    var best_block: ?u32 = null;
    var best_erases: u32 = 0xFFFF_FFFF;

    var blk: u32 = 0;
    while (blk < n) : (blk += 1) {
        if (!bbt.isUsable(blk)) continue;
        if (usages[blk] != .dirty) continue;
        const ec = erase_counts[blk];
        if (best_block == null or ec < best_erases) {
            best_block = blk;
            best_erases = ec;
        }
    }
    return best_block;
}

/// Compute `(min_erase_count, max_erase_count, avg_erase_count)` across all
/// usable blocks.
pub const EraseSummary = struct {
    min: u32 = 0,
    max: u32 = 0,
    avg: u32 = 0,
    usable_count: u32 = 0,
};

pub fn summarizeEraseCounts(bbt: *const BadBlockTable, erase_counts: []const u32) EraseSummary {
    const n_usize = @min(erase_counts.len, @as(usize, std.math.maxInt(u32)));
    const n: u32 = @intCast(n_usize);
    var min_ec: u32 = 0xFFFF_FFFF;
    var max_ec: u32 = 0;
    var sum: u64 = 0;
    var count: u32 = 0;

    var blk: u32 = 0;
    while (blk < n) : (blk += 1) {
        if (!bbt.isUsable(blk)) continue;
        const ec = erase_counts[blk];
        if (ec < min_ec) min_ec = ec;
        if (ec > max_ec) max_ec = ec;
        sum += ec;
        count += 1;
    }

    if (count == 0) return .{};
    return .{
        .min = min_ec,
        .max = max_ec,
        .avg = @intCast(sum / count),
        .usable_count = count,
    };
}

/// Select a cold `.in_use` block to relocate when static wear-leveling triggers
/// (`max - min > max_wear_delta`). Returns `null` if wear is already balanced
/// or no eligible cold in-use block exists.
pub fn selectStaticWearCandidate(
    bbt: *const BadBlockTable,
    erase_counts: []const u32,
    usages: []const BlockUsage,
    max_wear_delta: u32,
    exclude_block: ?u32,
) ?u32 {
    if (max_wear_delta == 0) return null;
    const summary = summarizeEraseCounts(bbt, erase_counts);
    if (summary.usable_count < 2) return null;
    if (summary.max -| summary.min <= max_wear_delta) return null;

    // Pick the `.in_use` block with the strictly lowest erase count, provided
    // it is meaningfully colder than `summary.max`.
    const n_usize = @min(erase_counts.len, usages.len);
    if (n_usize == 0 or n_usize > std.math.maxInt(u32)) return null;
    const n: u32 = @intCast(n_usize);
    var best_block: ?u32 = null;
    var best_erases: u32 = 0xFFFF_FFFF;
    const threshold = summary.max -| (max_wear_delta / 2);

    var blk: u32 = 0;
    while (blk < n) : (blk += 1) {
        if (exclude_block == @as(?u32, blk)) continue;
        if (!bbt.isUsable(blk)) continue;
        if (usages[blk] != .in_use) continue;
        const ec = erase_counts[blk];
        if (ec < threshold and (best_block == null or ec < best_erases)) {
            best_block = blk;
            best_erases = ec;
        }
    }
    return best_block;
}

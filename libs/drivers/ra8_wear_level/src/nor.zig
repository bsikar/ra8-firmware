//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party freestanding NOR sector-mapped flash wear-leveling store
//! (`NorStore`), implementing:
//! - Log-structured per-block sector slots respecting NOR `1 -> 0` physics
//! - Two-phase atomic commit metadata with monotonic 64-bit sequence numbers
//! and IEEE CRC32 protection for both metadata and sector payloads
//! - Optional pluggable `EccHook` stored in inline 16-byte slot spare area
//! - Dynamic wear-leveling (lowest-wear block allocation) + static
//! wear-leveling (cold-block relocation when erase spread exceeds threshold)
//! - Runtime bad-block retirement via `BadBlockTable`
//! - Zero dynamic heap allocation (bounded caller-provided L2P table or
//! direct-mapped sector cache + scratch buffers)
//! - Power-fail atomic recovery on `open()` including incomplete-erase healing
const std = @import("std");

const types = @import("types.zig");
const bbt_mod = @import("bbt.zig");
const wear = @import("wear.zig");
pub const fmt = @import("nor_format.zig");

const Error = types.Error;
const EccHook = types.EccHook;
const WearStats = types.WearStats;
const BadBlockTable = bbt_mod.BadBlockTable;
const BlockUsage = wear.BlockUsage;

const block_header_bytes = fmt.block_header_bytes;
const slot_meta_bytes = fmt.slot_meta_bytes;
const slot_spare_bytes = fmt.slot_spare_bytes;
const invalid_block = fmt.invalid_block;
const invalid_slot = fmt.invalid_slot;
const computeSlotsPerBlock = fmt.computeSlotsPerBlock;
const computeMaxUsableSectors = fmt.computeMaxUsableSectors;
const BlockHeader = fmt.BlockHeader;
const SlotMeta = fmt.SlotMeta;
const header_commit_marker = fmt.header_commit_marker;
const slot_state_writing = fmt.slot_state_writing;
const slot_commit_valid = fmt.slot_commit_valid;
const slot_commit_tombstone = fmt.slot_commit_tombstone;
const meta_flag_has_ecc = fmt.meta_flag_has_ecc;

pub const NorDriver = fmt.NorDriver;
pub const SectorCacheEntry = fmt.SectorCacheEntry;

/// Geometry and policy configuration for `NorStore`.
pub const NorConfig = struct {
    total_blocks: u32,
    block_size: u32,
    sector_size: u16 = 512,
    /// Minimum whole blocks reserved for GC/wear-leveling headroom (`>= 1`).
    spare_blocks: u32 = 1,
    /// Optional logical sector cap (`0` = maximum deadlock-free capacity).
    logical_sectors: u32 = 0,
    /// Trigger static wear-leveling when `max_erase - min_erase > max_wear_delta`.
    /// Set to `0` to disable static wear-leveling.
    max_wear_delta: u32 = wear.default_max_wear_delta,
    /// Verify erased blocks read all-0xFF after erase.
    verify_erased: bool = true,
    /// Optional pluggable ECC hook (must require `<= 16` spare bytes).
    ecc: ?EccHook = null,
};

/// Caller-owned per-physical-block runtime bookkeeping.
pub const NorBlockMeta = struct {
    usage: BlockUsage = .free,
    block_gen: u32 = 0,
    free_slots: u16 = 0,
    live_slots: u16 = 0,
    obsolete_slots: u16 = 0,
    next_free_slot: u16 = 0,
};

/// Caller-supplied bounded working buffers (zero dynamic allocation).
pub const NorBuffers = struct {
    /// Either a full L2P table (`len >= usable_sectors`) or a smaller bounded
    /// direct-mapped cache (`len >= 1`).
    sector_cache: []SectorCacheEntry,
    /// Length `>= total_blocks`.
    erase_counts: []u32,
    /// Length `>= total_blocks`.
    block_meta: []NorBlockMeta,
    /// Length `>= total_blocks`.
    block_usages: []BlockUsage,
    /// Length `>= BadBlockTable.requiredBytes(total_blocks)`.
    bbt_storage: []u8,
    /// Scratch buffer of length `>= sector_size` for GC copies & verification.
    sector_scratch: []u8,
};

const SlotLocation = struct {
    block: u32,
    slot: u16,
    seq: u64,
    is_tombstone: bool,
};

pub const NorStore = struct {
    driver: NorDriver,
    cfg: NorConfig,
    slots_per_block: u16,
    usable_sectors: u32,
    full_map_mode: bool,

    bbt: BadBlockTable,
    sector_cache: []SectorCacheEntry,
    erase_counts: []u32,
    block_meta: []NorBlockMeta,
    block_usages: []BlockUsage,
    sector_scratch: []u8,

    open_flag: bool = false,
    active_block: u32 = invalid_block,
    next_seq: u64 = 1,
    next_block_gen: u32 = 1,
    alloc_cursor: u32 = 0,
    mapped_sectors: u64 = 0,

    total_erases: u64 = 0,
    total_writes: u64 = 0,
    total_reads: u64 = 0,
    reclaim_count: u64 = 0,
    static_wear_moves: u64 = 0,
    ecc_corrections: u64 = 0,
    ecc_failures: u64 = 0,

    /// Construct a `NorStore` handle over caller-supplied driver & buffers.
    /// Does not touch flash until `format()` or `open()` is called.
    pub fn init(driver: NorDriver, cfg: NorConfig, bufs: NorBuffers) Error!NorStore {
        if (cfg.total_blocks < 2) return Error.InvalidGeometry;
        if (cfg.sector_size < 64 or (cfg.sector_size & (cfg.sector_size - 1)) != 0) {
            return Error.InvalidGeometry;
        }
        if (@as(u64, cfg.block_size) < @as(u64, cfg.sector_size) * 2) return Error.InvalidGeometry;
        if (cfg.spare_blocks == 0 or cfg.spare_blocks >= cfg.total_blocks) {
            return Error.InvalidConfig;
        }
        if (cfg.ecc) |ecc| {
            if (ecc.spare_bytes > slot_spare_bytes) return Error.InvalidConfig;
        }

        const slots = computeSlotsPerBlock(cfg.block_size, cfg.sector_size);
        if (slots < 2) return Error.InvalidGeometry;

        const max_usable = computeMaxUsableSectors(cfg.total_blocks, cfg.spare_blocks, slots);
        if (max_usable == 0) return Error.InvalidGeometry;

        const usable = if (cfg.logical_sectors == 0)
            max_usable
        else if (cfg.logical_sectors > max_usable)
            return Error.InvalidConfig
        else
            cfg.logical_sectors;

        if (bufs.sector_cache.len == 0) return Error.BufferTooSmall;
        if (bufs.erase_counts.len < cfg.total_blocks) return Error.BufferTooSmall;
        if (bufs.block_meta.len < cfg.total_blocks) return Error.BufferTooSmall;
        if (bufs.block_usages.len < cfg.total_blocks) return Error.BufferTooSmall;
        if (bufs.sector_scratch.len < cfg.sector_size) return Error.BufferTooSmall;

        const bbt = try BadBlockTable.init(bufs.bbt_storage, cfg.total_blocks);

        @memset(bufs.erase_counts[0..cfg.total_blocks], 0);
        @memset(bufs.block_meta[0..cfg.total_blocks], .{});
        @memset(bufs.block_usages[0..cfg.total_blocks], .free);
        for (bufs.sector_cache) |*entry| entry.* = .{};

        return .{
            .driver = driver,
            .cfg = cfg,
            .slots_per_block = slots,
            .usable_sectors = usable,
            .full_map_mode = bufs.sector_cache.len >= usable,
            .bbt = bbt,
            .sector_cache = bufs.sector_cache,
            .erase_counts = bufs.erase_counts[0..cfg.total_blocks],
            .block_meta = bufs.block_meta[0..cfg.total_blocks],
            .block_usages = bufs.block_usages[0..cfg.total_blocks],
            .sector_scratch = bufs.sector_scratch[0..cfg.sector_size],
        };
    }

    /// Format the NOR flash: erases every usable block, preserves prior erase
    /// counts when readable (so formatting never resets wear history), writes
    /// committed block headers, and opens the store.
    pub fn format(self: *NorStore) Error!void {
        self.open_flag = false;
        self.active_block = invalid_block;
        self.next_seq = 1;
        self.next_block_gen = 1;
        self.mapped_sectors = 0;
        self.invalidateCache();

        var good_count: u32 = 0;
        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) {
                self.markBlockUnusableInMem(blk);
                continue;
            }
            var prev_ec: u32 = 0;
            if (self.readBlockHeader(blk)) |hdr_opt| {
                if (hdr_opt) |hdr| prev_ec = hdr.erase_count;
            } else |err| {
                if (err == Error.PowerLoss) return err;
            }

            self.eraseAndFormatBlock(blk, prev_ec +| 1) catch |err| {
                if (err == Error.PowerLoss) return err;
                try self.bbt.markRuntimeBad(blk);
                self.markBlockUnusableInMem(blk);
                continue;
            };
            good_count += 1;
        }

        if (good_count <= self.cfg.spare_blocks) return Error.NoFreeSpace;
        self.open_flag = true;
    }

    /// Mount an already-formatted NOR flash, recovering from any torn write,
    /// torn commit, duplicate sequence, or mid-erase power loss.
    pub fn open(self: *NorStore) Error!void {
        self.open_flag = false;
        self.active_block = invalid_block;
        self.next_seq = 1;
        self.next_block_gen = 1;
        self.mapped_sectors = 0;
        self.invalidateCache();

        var valid_headers: u32 = 0;
        var sum_ec: u64 = 0;

        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) {
                self.markBlockUnusableInMem(blk);
                continue;
            }

            const hdr_opt = self.readBlockHeader(blk) catch |err| {
                if (err == Error.PowerLoss) return err;
                try self.bbt.markRuntimeBad(blk);
                self.markBlockUnusableInMem(blk);
                continue;
            };

            if (hdr_opt) |hdr| {
                valid_headers += 1;
                self.erase_counts[blk] = hdr.erase_count;
                self.block_meta[blk] = .{
                    .usage = .free,
                    .block_gen = hdr.block_gen,
                    .free_slots = 0,
                    .live_slots = 0,
                    .obsolete_slots = 0,
                    .next_free_slot = self.slots_per_block,
                };
                sum_ec += hdr.erase_count;
                if (hdr.block_gen >= self.next_block_gen) {
                    self.next_block_gen = hdr.block_gen +| 1;
                }
            } else {
                self.block_meta[blk] = .{ .usage = .dirty };
                self.block_usages[blk] = .dirty;
            }
        }

        if (valid_headers == 0) return Error.NotFormatted;

        const avg_ec: u32 = @intCast(@min(sum_ec / valid_headers, std.math.maxInt(u32)));

        blk = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            if (self.block_meta[blk].block_gen == 0 and self.block_usages[blk] == .dirty) {
                self.eraseAndFormatBlock(blk, avg_ec +| 1) catch |err| {
                    if (err == Error.PowerLoss) return err;
                    try self.bbt.markRuntimeBad(blk);
                    self.markBlockUnusableInMem(blk);
                };
            }
        }

        try self.recoverSlotsAndMap();
        self.open_flag = true;
    }

    pub fn close(self: *NorStore) void {
        self.open_flag = false;
        self.active_block = invalid_block;
    }

    /// Read logical sector `lba` into `dst` (length must be `>= sector_size`).
    /// Returns `Error.SectorNotFound` if `lba` is currently unmapped/released.
    pub fn readSector(self: *NorStore, lba: u32, dst: []u8) Error!void {
        if (!self.open_flag) return Error.NotOpen;
        if (lba >= self.usable_sectors) return Error.OutOfRange;
        if (dst.len < self.cfg.sector_size) return Error.BufferTooSmall;

        const loc = (try self.lookupSlot(lba)) orelse return Error.SectorNotFound;
        const meta = try self.readSlotMeta(loc.block, loc.slot);
        try self.readAndVerifySlotPayload(loc.block, loc.slot, &meta, dst[0..self.cfg.sector_size]);
        self.total_reads += 1;
    }

    /// Atomically write `src` (`sector_size` bytes) to logical sector `lba`.
    pub fn writeSector(self: *NorStore, lba: u32, src: []const u8) Error!void {
        if (!self.open_flag) return Error.NotOpen;
        if (lba >= self.usable_sectors) return Error.OutOfRange;
        if (src.len < self.cfg.sector_size) return Error.BufferTooSmall;

        try self.ensureWriteCapacity(null);

        const old_loc = try self.lookupSlot(lba);
        const payload = src[0..self.cfg.sector_size];

        const new_loc = try self.programNewSlotWithRetry(lba, payload, false, null);

        if (old_loc) |old| {
            try self.obsoleteSlot(old.block, old.slot);
        } else {
            self.mapped_sectors += 1;
        }

        self.cacheSet(lba, new_loc.block, new_loc.slot, true);
        self.total_writes += 1;

        try self.maybeStaticWearLevel();
    }

    /// Atomically release (unmap/TRIM) logical sector `lba`.
    /// Succeeds silently if `lba` is already unmapped.
    pub fn releaseSector(self: *NorStore, lba: u32) Error!void {
        if (!self.open_flag) return Error.NotOpen;
        if (lba >= self.usable_sectors) return Error.OutOfRange;

        const old_loc = (try self.lookupSlot(lba)) orelse {
            self.cacheSet(lba, invalid_block, null, false);
            return;
        };

        try self.ensureWriteCapacity(null);

        const tomb_loc = try self.programNewSlotWithRetry(lba, null, true, null);
        try self.obsoleteSlot(old_loc.block, old_loc.slot);
        try self.obsoleteSlot(tomb_loc.block, tomb_loc.slot);

        self.mapped_sectors -|= 1;
        self.cacheSet(lba, invalid_block, null, false);
    }

    /// Return current wear-leveling and capacity telemetry.
    pub fn stats(self: *const NorStore) WearStats {
        const es = wear.summarizeEraseCounts(&self.bbt, self.erase_counts);
        var free_blks: u32 = 0;
        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (self.bbt.isUsable(blk) and self.block_usages[blk] == .free) {
                free_blks += 1;
            }
        }
        return .{
            .total_blocks = self.cfg.total_blocks,
            .good_blocks = self.bbt.countGood(),
            .bad_blocks = self.bbt.countBad(),
            .free_blocks = free_blks,
            .usable_sectors = self.usable_sectors,
            .mapped_sectors = self.mapped_sectors,
            .min_erase_count = es.min,
            .max_erase_count = es.max,
            .avg_erase_count = es.avg,
            .total_erases = self.total_erases,
            .total_writes = self.total_writes,
            .total_reads = self.total_reads,
            .reclaim_count = self.reclaim_count,
            .static_wear_moves = self.static_wear_moves,
            .ecc_corrections = self.ecc_corrections,
            .ecc_failures = self.ecc_failures,
        };
    }

    // Internal Geometry & Serialization Helpers

    fn blockBaseOffset(self: *const NorStore, block: u32) u64 {
        return @as(u64, block) * @as(u64, self.cfg.block_size);
    }

    fn slotMetaOffset(self: *const NorStore, block: u32, slot: u16) u64 {
        return self.blockBaseOffset(block) + block_header_bytes + @as(u64, slot) * slot_meta_bytes;
    }

    fn slotDataOffset(self: *const NorStore, block: u32, slot: u16) u64 {
        const data_region_bytes = @as(u64, self.slots_per_block) * @as(u64, self.cfg.sector_size);
        const data_base = self.blockBaseOffset(block) + @as(u64, self.cfg.block_size) - data_region_bytes;
        return data_base + @as(u64, slot) * @as(u64, self.cfg.sector_size);
    }

    fn readBlockHeader(self: *const NorStore, block: u32) Error!?BlockHeader {
        var raw: [block_header_bytes]u8 = undefined;
        try self.driver.read(self.blockBaseOffset(block), &raw);
        return fmt.decodeBlockHeader(&raw, self.cfg.sector_size, self.slots_per_block);
    }

    fn writeBlockHeader(self: *NorStore, block: u32, erase_count: u32, block_gen: u32) Error!void {
        var body: [28]u8 = undefined;
        fmt.encodeBlockHeaderBody(&body, erase_count, block_gen, self.cfg.sector_size, self.slots_per_block);
        const base = self.blockBaseOffset(block);
        try self.driver.program(base, &body);
        var marker: [4]u8 = undefined;
        types.writeU32Le(&marker, header_commit_marker);
        try self.driver.program(base + 28, &marker);
    }

    fn readSlotMetaRaw(self: *const NorStore, block: u32, slot: u16, raw: *[slot_meta_bytes]u8) Error!SlotMeta {
        try self.driver.read(self.slotMetaOffset(block, slot), raw);
        return fmt.decodeSlotMeta(raw);
    }

    fn readSlotMeta(self: *const NorStore, block: u32, slot: u16) Error!SlotMeta {
        var raw: [slot_meta_bytes]u8 = undefined;
        return self.readSlotMetaRaw(block, slot, &raw);
    }

    fn readAndVerifySlotPayload(
        self: *NorStore,
        block: u32,
        slot: u16,
        meta: *const SlotMeta,
        dst: []u8,
    ) Error!void {
        try self.driver.read(self.slotDataOffset(block, slot), dst);
        if (self.cfg.ecc) |ecc| {
            if ((meta.flags & meta_flag_has_ecc) == 0) {
                const res = try ecc.verifyAndCorrect(dst, &meta.spare);
                switch (res.status) {
                    .ok => {},
                    .corrected => self.ecc_corrections += res.bit_flips,
                    .uncorrectable => {
                        self.ecc_failures += 1;
                        return Error.EccUncorrectable;
                    },
                }
            }
        }
        if (types.crc32(dst) != meta.data_crc32) {
            return Error.CorruptMetadata;
        }
    }

    fn eraseAndFormatBlock(self: *NorStore, block: u32, new_erase_count: u32) Error!void {
        try self.driver.eraseBlock(block);
        self.total_erases += 1;

        if (self.cfg.verify_erased) {
            if (self.driver.verifyErasedFn) |vfn| {
                if (!(try vfn(self.driver.ctx, block))) return Error.EraseVerifyFailed;
            } else {
                try self.verifyBlockErasedByRead(block);
            }
        }

        const gen = self.next_block_gen;
        self.next_block_gen +%= 1;
        if (self.next_block_gen == 0) self.next_block_gen = 1;

        try self.writeBlockHeader(block, new_erase_count, gen);
        self.erase_counts[block] = new_erase_count;
        self.block_meta[block] = .{
            .usage = .free,
            .block_gen = gen,
            .free_slots = self.slots_per_block,
            .live_slots = 0,
            .obsolete_slots = 0,
            .next_free_slot = 0,
        };
        self.block_usages[block] = .free;
    }

    fn verifyBlockErasedByRead(self: *NorStore, block: u32) Error!void {
        var off: u32 = 0;
        const base = self.blockBaseOffset(block);
        while (off < self.cfg.block_size) {
            const chunk: u32 = @min(self.cfg.block_size - off, @as(u32, self.cfg.sector_size));
            try self.driver.read(base + off, self.sector_scratch[0..chunk]);
            if (!types.isAllErased(self.sector_scratch[0..chunk])) {
                return Error.EraseVerifyFailed;
            }
            off += chunk;
        }
    }

    fn markBlockUnusableInMem(self: *NorStore, block: u32) void {
        self.block_meta[block] = .{ .usage = .unusable };
        self.block_usages[block] = .unusable;
        if (self.active_block == block) self.active_block = invalid_block;
    }

    fn updateBlockUsage(self: *NorStore, block: u32) void {
        if (!self.bbt.isUsable(block)) {
            self.block_meta[block].usage = .unusable;
            self.block_usages[block] = .unusable;
            return;
        }
        const bm = &self.block_meta[block];
        const usage: BlockUsage = if (bm.free_slots == self.slots_per_block)
            .free
        else if (bm.live_slots == 0 and bm.free_slots == 0)
            .dirty
        else
            .in_use;
        bm.usage = usage;
        self.block_usages[block] = usage;
    }

    // Recovery & Mapping Cache

    fn invalidateCache(self: *NorStore) void {
        for (self.sector_cache) |*entry| entry.* = .{};
    }

    fn cacheSet(self: *NorStore, lba: u32, block: u32, slot: ?u16, present: bool) void {
        const idx: usize = if (self.full_map_mode)
            lba
        else
            lba % self.sector_cache.len;
        self.sector_cache[idx] = .{
            .logical_sector = lba,
            .block = block,
            .slot = slot,
            .valid = true,
            .present = present,
        };
    }

    fn lookupSlot(self: *NorStore, lba: u32) Error!?SlotLocation {
        const idx: usize = if (self.full_map_mode)
            lba
        else
            lba % self.sector_cache.len;
        const entry = self.sector_cache[idx];
        if (entry.valid and entry.logical_sector == lba) {
            if (!entry.present) return null;
            if (entry.slot) |s| return .{ .block = entry.block, .slot = s, .seq = 0, .is_tombstone = false };
        }
        if (self.full_map_mode) return null;

        const found = try self.scanFlashForLba(lba);
        if (found) |loc| {
            if (loc.is_tombstone) {
                self.cacheSet(lba, invalid_block, null, false);
                return null;
            }
            self.cacheSet(lba, loc.block, loc.slot, true);
            return loc;
        }
        self.cacheSet(lba, invalid_block, null, false);
        return null;
    }

    fn scanFlashForLba(self: *NorStore, target_lba: u32) Error!?SlotLocation {
        var best: ?SlotLocation = null;
        var raw: [slot_meta_bytes]u8 = undefined;

        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            if (self.block_usages[blk] == .free or self.block_usages[blk] == .dirty) continue;

            var slot: u16 = 0;
            while (slot < self.slots_per_block) : (slot += 1) {
                const meta = try self.readSlotMetaRaw(blk, slot, &raw);
                if (meta.logical_sector != target_lba) continue;
                const is_valid = meta.state_commit == slot_commit_valid;
                const is_tomb = meta.state_commit == slot_commit_tombstone;
                if (!is_valid and !is_tomb) continue;
                if (!meta.isMetaCrcValid(&raw)) continue;

                if (if (best) |b| meta.seq > b.seq else true) {
                    if (is_valid) {
                        self.readAndVerifySlotPayload(blk, slot, &meta, self.sector_scratch) catch |err| {
                            if (err == Error.PowerLoss) return err;
                            continue;
                        };
                    }
                    best = .{
                        .block = blk,
                        .slot = slot,
                        .seq = meta.seq,
                        .is_tombstone = is_tomb,
                    };
                }
            }
        }
        return best;
    }

    fn obsoleteRecoverySlot(self: *NorStore, block: u32, slot: u16) Error!void {
        var zero: [4]u8 = .{ 0, 0, 0, 0 };
        try self.driver.program(self.slotMetaOffset(block, slot) + 44, &zero);
        self.block_meta[block].obsolete_slots += 1;
    }

    fn resolveRecoveryCandidate(
        self: *NorStore,
        blk: u32,
        slot: u16,
        meta: *const SlotMeta,
        is_valid: bool,
        win_start: u32,
    ) Error!void {
        const idx: usize = meta.logical_sector - win_start;
        const prev = self.sector_cache[idx];
        if (prev.valid) {
            const prev_meta = try self.readSlotMeta(prev.block, prev.slot.?);
            if (meta.seq <= prev_meta.seq) {
                if (is_valid) try self.obsoleteRecoverySlot(blk, slot);
                return;
            }
        }
        if (is_valid) {
            self.readAndVerifySlotPayload(blk, slot, meta, self.sector_scratch) catch |err| {
                if (err == Error.PowerLoss) return err;
                try self.obsoleteRecoverySlot(blk, slot);
                return;
            };
        }
        if (prev.valid and prev.present) {
            try self.obsoleteRecoverySlot(prev.block, prev.slot.?);
            if (self.block_meta[prev.block].live_slots > 0) self.block_meta[prev.block].live_slots -= 1;
            self.mapped_sectors -|= 1;
        }
        self.sector_cache[idx] = .{
            .logical_sector = meta.logical_sector,
            .block = blk,
            .slot = slot,
            .valid = true,
            .present = is_valid,
        };
        if (is_valid) {
            self.block_meta[blk].live_slots += 1;
            self.mapped_sectors += 1;
        }
    }

    fn recoverSlotsAndMap(self: *NorStore) Error!void {
        var raw: [slot_meta_bytes]u8 = undefined;
        const win_size: u32 = @intCast(@min(self.sector_cache.len, self.usable_sectors));
        var has_tombstones = false;

        // Pass 3a+3b: Windowed O(N) recovery (single pass in full_map_mode;
        // ceil(usable_sectors / cache_len) linear passes in bounded-cache mode).
        var win_start: u32 = 0;
        while (win_start < self.usable_sectors) {
            const remaining = self.usable_sectors - win_start;
            const win_end: u32 = win_start + @min(win_size, remaining);
            if (win_start > 0) self.invalidateCache();

            var blk: u32 = 0;
            while (blk < self.cfg.total_blocks) : (blk += 1) {
                if (!self.bbt.isUsable(blk)) continue;
                if (win_start == 0) {
                    self.block_meta[blk] = .{
                        .usage = .free,
                        .block_gen = self.block_meta[blk].block_gen,
                        .next_free_slot = self.slots_per_block,
                    };
                } else if (self.block_meta[blk].free_slots == self.slots_per_block) continue;

                var slot: u16 = 0;
                while (slot < self.slots_per_block) : (slot += 1) {
                    const meta = try self.readSlotMetaRaw(blk, slot, &raw);
                    if (win_start == 0 and meta.isFree()) {
                        if (self.block_meta[blk].next_free_slot == self.slots_per_block) self.block_meta[blk].next_free_slot = slot;
                        self.block_meta[blk].free_slots += 1;
                        continue;
                    }
                    const is_valid = meta.state_commit == slot_commit_valid;
                    const is_tomb = meta.state_commit == slot_commit_tombstone;
                    if (!(is_valid or is_tomb)) {
                        if (win_start == 0) self.block_meta[blk].obsolete_slots += 1;
                        continue;
                    }
                    if (win_start > 0 and (meta.logical_sector < win_start or meta.logical_sector >= win_end)) continue;
                    if (!meta.isMetaCrcValid(&raw) or meta.logical_sector >= self.usable_sectors) {
                        if (win_start == 0) self.block_meta[blk].obsolete_slots += 1;
                        continue;
                    }
                    if (win_start == 0) {
                        if (meta.seq >= self.next_seq) self.next_seq = std.math.add(u64, meta.seq, 1) catch return Error.CorruptMetadata;
                        if (is_tomb) has_tombstones = true;
                    }
                    if (meta.logical_sector >= win_start and meta.logical_sector < win_end) {
                        try self.resolveRecoveryCandidate(blk, slot, &meta, is_valid, win_start);
                    }
                }
                if (win_start == 0) {
                    self.block_usages[blk] = if (self.block_meta[blk].free_slots == self.slots_per_block) .free else .in_use;
                }
            }
            win_start = win_end;
        }

        // Pass 3c: Clean up committed tombstones and finalize block usages.
        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            if (has_tombstones and self.block_meta[blk].free_slots != self.slots_per_block) {
                var slot: u16 = 0;
                while (slot < self.slots_per_block) : (slot += 1) {
                    const meta = try self.readSlotMetaRaw(blk, slot, &raw);
                    if (meta.state_commit != slot_commit_tombstone) continue;
                    if (!meta.isMetaCrcValid(&raw) or meta.logical_sector >= self.usable_sectors) continue;
                    try self.obsoleteRecoverySlot(blk, slot);
                    if (self.full_map_mode and !self.sector_cache[meta.logical_sector].present) {
                        self.sector_cache[meta.logical_sector] = .{};
                    }
                }
            }
            self.updateBlockUsage(blk);
        }
        if (!self.full_map_mode) self.invalidateCache();
    }

    // Write, Obsolete, Garbage Collection & Wear-Leveling

    fn obsoleteSlot(self: *NorStore, block: u32, slot: u16) Error!void {
        var zero: [4]u8 = .{ 0, 0, 0, 0 };
        try self.driver.program(self.slotMetaOffset(block, slot) + 44, &zero);
        if (self.block_meta[block].live_slots > 0) {
            self.block_meta[block].live_slots -= 1;
        }
        self.block_meta[block].obsolete_slots += 1;
        self.updateBlockUsage(block);
    }

    fn totalFreeSlots(self: *const NorStore) u32 {
        var total: u32 = 0;
        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            total += self.block_meta[blk].free_slots;
        }
        return total;
    }

    fn ensureWriteCapacity(self: *NorStore, exclude_block: ?u32) Error!void {
        var attempts: u32 = 0;
        while (self.totalFreeSlots() <= self.slots_per_block and attempts < self.cfg.total_blocks) : (attempts += 1) {
            try self.reclaimOneBlock(exclude_block);
        }
        if (self.totalFreeSlots() == 0) return Error.NoFreeSpace;
    }

    fn allocateSlot(self: *NorStore, exclude_block: ?u32) Error!struct { block: u32, slot: u16 } {
        if (self.active_block != invalid_block and
            exclude_block != @as(?u32, self.active_block) and
            self.bbt.isUsable(self.active_block) and
            self.block_meta[self.active_block].free_slots > 0)
        {
            if (try self.findNextFreeSlotInBlock(self.active_block)) |slot| {
                return .{ .block = self.active_block, .slot = slot };
            }
        }

        if (wear.selectLowestWearFree(&self.bbt, self.erase_counts, self.block_usages, self.alloc_cursor)) |blk| {
            if (exclude_block != @as(?u32, blk)) {
                self.alloc_cursor = if (blk + 1 < self.cfg.total_blocks) blk + 1 else 0;
                self.active_block = blk;
                if (try self.findNextFreeSlotInBlock(blk)) |slot| {
                    return .{ .block = blk, .slot = slot };
                }
            }
        }

        var best_blk: ?u32 = null;
        var best_ec: u32 = 0xFFFF_FFFF;
        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (exclude_block == @as(?u32, blk)) continue;
            if (!self.bbt.isUsable(blk)) continue;
            if (self.block_meta[blk].free_slots == 0) continue;
            if (best_blk == null or self.erase_counts[blk] < best_ec) {
                best_blk = blk;
                best_ec = self.erase_counts[blk];
            }
        }

        if (best_blk) |b| {
            self.active_block = b;
            if (try self.findNextFreeSlotInBlock(b)) |slot| {
                return .{ .block = b, .slot = slot };
            }
        }
        return Error.NoFreeSpace;
    }

    fn findNextFreeSlotInBlock(self: *NorStore, block: u32) Error!?u16 {
        var slot: u16 = self.block_meta[block].next_free_slot;
        var raw: [slot_meta_bytes]u8 = undefined;
        while (slot < self.slots_per_block) : (slot += 1) {
            const meta = try self.readSlotMetaRaw(block, slot, &raw);
            if (meta.isFree()) {
                self.block_meta[block].next_free_slot = slot + 1;
                return slot;
            }
        }
        self.block_meta[block].free_slots = 0;
        self.updateBlockUsage(block);
        return null;
    }

    fn programNewSlotWithRetry(
        self: *NorStore,
        lba: u32,
        payload_opt: ?[]const u8,
        is_tombstone: bool,
        exclude_block: ?u32,
    ) Error!SlotLocation {
        var retries: u32 = 0;
        while (retries < self.cfg.total_blocks) : (retries += 1) {
            const alloc = try self.allocateSlot(exclude_block);
            self.programSlotAtomic(alloc.block, alloc.slot, lba, payload_opt, is_tombstone) catch |err| {
                if (err == Error.PowerLoss) return err;
                if (self.block_meta[alloc.block].live_slots == 0) {
                    self.retireBadBlock(alloc.block);
                } else {
                    // Stop allocating further slots in this degraded block so
                    // its existing live sectors remain readable for evacuation.
                    self.block_meta[alloc.block].free_slots = 0;
                    self.block_meta[alloc.block].next_free_slot = self.slots_per_block;
                    self.updateBlockUsage(alloc.block);
                    if (self.active_block == alloc.block) self.active_block = invalid_block;
                }
                continue;
            };
            return .{
                .block = alloc.block,
                .slot = alloc.slot,
                .seq = self.next_seq - 1,
                .is_tombstone = is_tombstone,
            };
        }
        return Error.NoFreeSpace;
    }

    fn programSlotAtomic(
        self: *NorStore,
        block: u32,
        slot: u16,
        lba: u32,
        payload_opt: ?[]const u8,
        is_tombstone: bool,
    ) Error!void {
        const meta_off = self.slotMetaOffset(block, slot);
        const seq = self.next_seq;
        self.next_seq += 1;

        // Phase 1: Mark slot allocated/writing (0xFFFF_FFFF -> 0xFFFF_0000).
        var writing_word: [4]u8 = undefined;
        types.writeU32Le(&writing_word, slot_state_writing);
        try self.driver.program(meta_off, &writing_word);

        // Phase 2: Program sector payload (for data writes).
        var data_crc: u32 = 0xFFFF_FFFF;
        var flags: u32 = 0xFFFF_FFFF;
        var spare: [slot_spare_bytes]u8 = @splat(0xFF);
        if (payload_opt) |payload| {
            try self.driver.program(self.slotDataOffset(block, slot), payload);
            data_crc = types.crc32(payload);
            if (self.cfg.ecc) |ecc| {
                try ecc.encode(payload, &spare);
                flags &= ~meta_flag_has_ecc;
            }
        }

        // Phase 3: Program metadata body [4..44].
        var body: [40]u8 = undefined;
        fmt.encodeSlotMetaBody(&body, lba, seq, data_crc, flags, &spare);
        try self.driver.program(meta_off + 4, &body);

        // Phase 4: Atomic commit word [44..48].
        var commit_word: [4]u8 = undefined;
        types.writeU32Le(&commit_word, if (is_tombstone) slot_commit_tombstone else slot_commit_valid);
        try self.driver.program(meta_off + 44, &commit_word);

        if (self.block_meta[block].free_slots > 0) {
            self.block_meta[block].free_slots -= 1;
        }
        self.block_meta[block].live_slots += 1;
        self.updateBlockUsage(block);
    }

    fn retireBadBlock(self: *NorStore, block: u32) void {
        self.bbt.markRuntimeBad(block) catch {};
        self.markBlockUnusableInMem(block);
    }

    fn selectGcVictim(self: *const NorStore, exclude_block: ?u32) ?u32 {
        if (wear.selectLowestWearDirty(&self.bbt, self.erase_counts, self.block_usages)) |dirty_blk| {
            if (exclude_block != @as(?u32, dirty_blk)) return dirty_blk;
        }

        const total_free = self.totalFreeSlots();
        var best_blk: ?u32 = null;
        var best_live: u16 = 0xFFFF;
        var best_ec: u32 = 0xFFFF_FFFF;

        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (exclude_block == @as(?u32, blk)) continue;
            if (!self.bbt.isUsable(blk)) continue;
            const bm = self.block_meta[blk];
            if (bm.usage == .free) continue;
            // Must reclaim at least one obsolete/torn slot, and other blocks
            // must have enough free slots to absorb all live slots from `blk`.
            if (bm.obsolete_slots == 0) continue;
            const free_elsewhere = total_free -| bm.free_slots;
            if (bm.live_slots > free_elsewhere) continue;

            if (best_blk == null or
                bm.live_slots < best_live or
                (bm.live_slots == best_live and self.erase_counts[blk] < best_ec))
            {
                best_blk = blk;
                best_live = bm.live_slots;
                best_ec = self.erase_counts[blk];
            }
        }
        return best_blk;
    }

    fn reclaimOneBlock(self: *NorStore, exclude_block: ?u32) Error!void {
        const victim = self.selectGcVictim(exclude_block) orelse return Error.NoFreeSpace;
        try self.evacuateAndEraseBlock(victim);
        self.reclaim_count += 1;
    }

    fn evacuateAndEraseBlock(self: *NorStore, victim: u32) Error!void {
        if (self.active_block == victim) self.active_block = invalid_block;

        var raw: [slot_meta_bytes]u8 = undefined;
        var slot: u16 = 0;
        while (slot < self.slots_per_block) : (slot += 1) {
            const meta = try self.readSlotMetaRaw(victim, slot, &raw);
            if (meta.state_commit != slot_commit_valid) continue;
            if (!meta.isMetaCrcValid(&raw)) continue;
            if (meta.logical_sector >= self.usable_sectors) continue;

            const cur = (try self.lookupSlot(meta.logical_sector)) orelse continue;
            if (cur.block != victim or cur.slot != slot) continue;

            try self.readAndVerifySlotPayload(victim, slot, &meta, self.sector_scratch);
            const new_loc = try self.programNewSlotWithRetry(
                meta.logical_sector,
                self.sector_scratch,
                false,
                victim,
            );
            try self.obsoleteSlot(victim, slot);
            self.cacheSet(meta.logical_sector, new_loc.block, new_loc.slot, true);
        }

        const next_ec = self.erase_counts[victim] +| 1;
        self.eraseAndFormatBlock(victim, next_ec) catch |err| {
            if (err == Error.PowerLoss) return err;
            self.retireBadBlock(victim);
        };
    }

    fn maybeStaticWearLevel(self: *NorStore) Error!void {
        if (self.cfg.max_wear_delta == 0) return;
        const cold_blk = wear.selectStaticWearCandidate(
            &self.bbt,
            self.erase_counts,
            self.block_usages,
            self.cfg.max_wear_delta,
            self.active_block,
        ) orelse return;

        const free_elsewhere = self.totalFreeSlots() -| self.block_meta[cold_blk].free_slots;
        if (free_elsewhere < self.block_meta[cold_blk].live_slots) return;

        if (wear.selectHighestWearFree(&self.bbt, self.erase_counts, self.block_usages, self.alloc_cursor)) |hi_blk| {
            if (hi_blk != cold_blk) {
                self.active_block = hi_blk;
            }
        }

        try self.evacuateAndEraseBlock(cold_blk);
        self.static_wear_moves += 1;
    }
};

test {
    _ = nor_tests;
}

const nor_tests = struct {
    const lx = @import("root.zig");
    const sim = @import("sim");

    const NorHarness = struct {
        allocator: std.mem.Allocator,
        sim_flash: sim.NorSim,
        cache: []lx.SectorCacheEntry,
        erase_counts: []u32,
        block_meta: []lx.NorBlockMeta,
        block_usages: []lx.BlockUsage,
        bbt_storage: []u8,
        scratch: []u8,
        store: lx.NorStore,

        fn init(
            allocator: std.mem.Allocator,
            cfg: lx.NorConfig,
            cache_entries: usize,
        ) !*NorHarness {
            const h = try allocator.create(NorHarness);
            h.allocator = allocator;
            h.sim_flash = try sim.NorSim.init(allocator, cfg.total_blocks, cfg.block_size);
            h.cache = try allocator.alloc(lx.SectorCacheEntry, cache_entries);
            h.erase_counts = try allocator.alloc(u32, cfg.total_blocks);
            h.block_meta = try allocator.alloc(lx.NorBlockMeta, cfg.total_blocks);
            h.block_usages = try allocator.alloc(lx.BlockUsage, cfg.total_blocks);
            h.bbt_storage = try allocator.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            h.scratch = try allocator.alloc(u8, cfg.sector_size);

            h.store = try lx.NorStore.init(h.sim_flash.driver(), cfg, .{
                .sector_cache = h.cache,
                .erase_counts = h.erase_counts,
                .block_meta = h.block_meta,
                .block_usages = h.block_usages,
                .bbt_storage = h.bbt_storage,
                .sector_scratch = h.scratch,
            });
            return h;
        }

        fn deinit(self: *NorHarness) void {
            self.sim_flash.deinit();
            self.allocator.free(self.cache);
            self.allocator.free(self.erase_counts);
            self.allocator.free(self.block_meta);
            self.allocator.free(self.block_usages);
            self.allocator.free(self.bbt_storage);
            self.allocator.free(self.scratch);
            self.allocator.destroy(self);
        }
    };

    test "NOR unformatted open fails, format/write/read/release/reopen persists" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 8,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 1,
        };
        const h = try NorHarness.init(alloc, cfg, 64);
        defer h.deinit();

        // Exact LevelX density on 4KB blocks: 7 slots/block -> (8-1)*7 - 1 = 48 usable sectors.
        try std.testing.expectEqual(@as(u16, 7), h.store.slots_per_block);
        try std.testing.expectEqual(@as(u32, 48), h.store.usable_sectors);

        // Unformatted flash must return NotFormatted.
        try std.testing.expectError(lx.Error.NotFormatted, h.store.open());

        try h.store.format();

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;

        // Unmapped sector returns SectorNotFound.
        try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(0, &rbuf));

        // Write, overwrite, and release.
        sim.fillPattern(&wbuf, 3, 1);
        try h.store.writeSector(3, &wbuf);
        try h.store.readSector(3, &rbuf);
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

        sim.fillPattern(&wbuf, 3, 2);
        try h.store.writeSector(3, &wbuf);
        try h.store.readSector(3, &rbuf);
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

        sim.fillPattern(&wbuf, 10, 7);
        try h.store.writeSector(10, &wbuf);
        try h.store.releaseSector(3);
        try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(3, &rbuf));

        // Close and remount cleanly.
        h.store.close();
        try h.store.open();
        try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(3, &rbuf));
        try h.store.readSector(10, &rbuf);
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

        // Re-formatting preserves cumulative erase counts rather than resetting to 1.
        const before_min = h.store.stats().min_erase_count;
        try h.store.format();
        try std.testing.expect(h.store.stats().min_erase_count >= before_min + 1);
    }

    test "NOR 100% capacity saturation + random overwrite & release stress (full L2P)" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 6,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 1,
            .max_wear_delta = 6,
        };
        const h = try NorHarness.init(alloc, cfg, 64);
        defer h.deinit();
        try h.store.format();

        const n = h.store.usable_sectors; // (6-1)*7 - 1 = 34 sectors
        const golden_present = try alloc.alloc(bool, n);
        defer alloc.free(golden_present);
        const golden_gen = try alloc.alloc(u32, n);
        defer alloc.free(golden_gen);
        @memset(golden_present, false);
        @memset(golden_gen, 0);

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;
        var expected: [512]u8 = undefined;

        // Fill 100% of usable sectors first.
        for (0..n) |i| {
            const lba: u32 = @intCast(i);
            golden_gen[i] = 1;
            golden_present[i] = true;
            sim.fillPattern(&wbuf, lba, 1);
            try h.store.writeSector(lba, &wbuf);
        }

        // 400 random overwrites / releases / re-writes at full capacity!
        var prng = std.Random.DefaultPrng.init(0xC0FFEE_1611);
        const rng = prng.random();
        for (0..400) |step| {
            const lba = rng.uintLessThan(u32, n);
            if (step % 19 == 0) {
                try h.store.releaseSector(lba);
                golden_present[lba] = false;
            } else {
                golden_gen[lba] += 1;
                golden_present[lba] = true;
                sim.fillPattern(&wbuf, lba, golden_gen[lba]);
                try h.store.writeSector(lba, &wbuf);
            }
        }

        // Remount and verify EVERY logical sector against golden model.
        h.store.close();
        try h.store.open();
        for (0..n) |i| {
            const lba: u32 = @intCast(i);
            if (golden_present[i]) {
                try h.store.readSector(lba, &rbuf);
                sim.fillPattern(&expected, lba, golden_gen[i]);
                try std.testing.expectEqualSlices(u8, &expected, &rbuf);
            } else {
                try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(lba, &rbuf));
            }
        }
        try std.testing.expect(h.store.stats().reclaim_count > 10);
    }

    test "NOR bounded tiny RAM cache mode matches golden model under thrashing" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 8,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 1,
        };
        // Only 4 cache entries for 48 logical sectors!
        const h = try NorHarness.init(alloc, cfg, 4);
        defer h.deinit();
        try std.testing.expect(!h.store.full_map_mode);
        try h.store.format();

        const n = h.store.usable_sectors;
        const golden_gen = try alloc.alloc(u32, n);
        defer alloc.free(golden_gen);
        @memset(golden_gen, 0);

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;
        var expected: [512]u8 = undefined;

        var prng = std.Random.DefaultPrng.init(0xBEEF_0042);
        const rng = prng.random();
        for (0..250) |_| {
            const lba = rng.uintLessThan(u32, n);
            golden_gen[lba] += 1;
            sim.fillPattern(&wbuf, lba, golden_gen[lba]);
            try h.store.writeSector(lba, &wbuf);
        }

        for (0..n) |i| {
            const lba: u32 = @intCast(i);
            if (golden_gen[i] == 0) {
                try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(lba, &rbuf));
            } else {
                try h.store.readSector(lba, &rbuf);
                sim.fillPattern(&expected, lba, golden_gen[i]);
                try std.testing.expectEqualSlices(u8, &expected, &rbuf);
            }
        }
    }

    test "NOR static wear-leveling balances cold blocks under hot-sector hammering" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 8,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 1,
            .max_wear_delta = 4,
        };
        const h = try NorHarness.init(alloc, cfg, 64);
        defer h.deinit();
        try h.store.format();

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;

        // Write 14 cold sectors (fills 2 blocks completely) and NEVER overwrite them.
        for (0..14) |i| {
            sim.fillPattern(&wbuf, i, 1);
            try h.store.writeSector(@intCast(i), &wbuf);
        }

        // Hammer hot sectors 14..17 300 times!
        for (0..300) |iter| {
            const lba: u32 = 14 + @as(u32, @intCast(iter % 4));
            sim.fillPattern(&wbuf, lba, @intCast(iter + 10));
            try h.store.writeSector(lba, &wbuf);
        }

        const st = h.store.stats();
        try std.testing.expect(st.static_wear_moves > 0);
        // Erase counts across ALL blocks (including initially cold blocks) must stay tightly balanced!
        try std.testing.expect(st.wearSpread() <= 8);
        try std.testing.expect(st.min_erase_count >= 3);

        // Every cold sector must still read back byte-for-byte intact.
        for (0..14) |i| {
            try h.store.readSector(@intCast(i), &rbuf);
            sim.fillPattern(&wbuf, i, 1);
            try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        }
    }

    test "NOR runtime bad-block retirement and SoftwareEcc correction/detection" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 8,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 2,
            .ecc = lx.SoftwareEcc.hook(512),
        };
        const h = try NorHarness.init(alloc, cfg, 64);
        defer h.deinit();
        try h.store.format();

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;
        sim.fillPattern(&wbuf, 0, 1);
        try h.store.writeSector(0, &wbuf);

        // Locate physical slot of LBA 0 and flip 1 bit in its flash payload.
        const entry = h.cache[0];
        try std.testing.expect(entry.valid and entry.present);
        const data_region = @as(usize, h.store.slots_per_block) * 512;
        const data_off: usize = @as(usize, entry.block) * 4096 + (4096 - data_region) + @as(usize, entry.slot.?) * 512;
        h.sim_flash.flipBit(data_off + 123, 5);

        // Read must transparently correct the 1-bit flip via SoftwareEcc!
        try h.store.readSector(0, &rbuf);
        try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
        try std.testing.expectEqual(@as(u64, 1), h.store.stats().ecc_corrections);

        // Flip 2 bits in chunk 1 (bytes 256..511) -> must report EccUncorrectable!
        h.sim_flash.flipBit(data_off + 260, 0);
        h.sim_flash.flipBit(data_off + 270, 7);
        try std.testing.expectError(lx.Error.EccUncorrectable, h.store.readSector(0, &rbuf));
        try std.testing.expectEqual(@as(u64, 1), h.store.stats().ecc_failures);

        // Inject runtime erase failure on block 2 and hammer writes to trigger retirement.
        h.sim_flash.fail_erase_block = 2;
        for (0..80) |step| {
            const lba: u32 = @intCast(step % 10);
            sim.fillPattern(&wbuf, lba, @intCast(step + 20));
            try h.store.writeSector(lba, &wbuf);
        }
        try std.testing.expect(h.store.stats().bad_blocks >= 1);
        try std.testing.expect(h.store.bbt.isBad(2));
    }

    test "NOR large 64KB block / 1024B sector geometry and BlockBackend unmapped-0xFF semantics" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 4,
            .block_size = 65536,
            .sector_size = 1024,
            .spare_blocks = 1,
        };
        const h = try NorHarness.init(alloc, cfg, 32);
        defer h.deinit();
        try h.store.format();

        // 65536 - 32 = 65504; 65504 / (1024 + 48) = 61 slots/block -> (4-1)*61 - 1 = 182 usable sectors.
        try std.testing.expectEqual(@as(u16, 61), h.store.slots_per_block);
        try std.testing.expectEqual(@as(u32, 182), h.store.usable_sectors);

        const be = lx.BlockBackend.fromNor(&h.store);
        const cap = try be.getCapacity();
        try std.testing.expectEqual(@as(u64, 182), cap.block_count);
        try std.testing.expectEqual(@as(u32, 1024), cap.block_size);

        var w2: [2048]u8 = undefined;
        sim.fillPattern(w2[0..1024], 4, 11);
        sim.fillPattern(w2[1024..2048], 5, 12);
        try be.writeBlocks(4, 2, &w2);

        // Multi-sector read spanning unmapped (3), mapped (4, 5), unmapped (6).
        var r4: [4096]u8 = undefined;
        try be.readBlocks(3, 4, &r4);
        try std.testing.expect(lx.types.isAllErased(r4[0..1024]));
        try std.testing.expectEqualSlices(u8, w2[0..1024], r4[1024..2048]);
        try std.testing.expectEqualSlices(u8, w2[1024..2048], r4[2048..3072]);
        try std.testing.expect(lx.types.isAllErased(r4[3072..4096]));

        try be.releaseBlocks(4, 1);
        try be.readBlocks(4, 1, r4[0..1024]);
        try std.testing.expect(lx.types.isAllErased(r4[0..1024]));
    }

    test "NOR O(N) mount read count scales linearly in full_map_mode" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 32,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 2,
        };
        const h = try NorHarness.init(alloc, cfg, 256);
        defer h.deinit();
        try h.store.format();

        var wbuf: [512]u8 = undefined;
        var rbuf: [512]u8 = undefined;

        // Populate 180 sectors, overwrite 60, release 20 -> 160 mapped sectors.
        for (0..180) |i| {
            sim.fillPattern(&wbuf, i, 1);
            try h.store.writeSector(@intCast(i), &wbuf);
        }
        for (0..60) |i| {
            sim.fillPattern(&wbuf, i, 2);
            try h.store.writeSector(@intCast(i), &wbuf);
        }
        for (160..180) |i| {
            try h.store.releaseSector(@intCast(i));
        }

        h.store.close();
        h.sim_flash.read_count = 0;
        try h.store.open();
        const mount_reads = h.sim_flash.read_count;

        const total_slots: u64 = @as(u64, cfg.total_blocks) * @as(u64, h.store.slots_per_block);
        const mapped = h.store.stats().mapped_sectors;
        try std.testing.expectEqual(@as(u64, 160), mapped);
        // Single-pass mount reads: block headers + slot metadata + live payload CRCs.
        // O(N^2) mount would execute >35,000 reads here; O(N) must stay <= blocks + slots + mapped.
        try std.testing.expect(mount_reads <= @as(u64, cfg.total_blocks) + total_slots + mapped);

        for (0..180) |i| {
            const lba: u32 = @intCast(i);
            if (i >= 160) {
                try std.testing.expectError(lx.Error.SectorNotFound, h.store.readSector(lba, &rbuf));
            } else {
                const gen: u32 = if (i < 60) 2 else 1;
                sim.fillPattern(&wbuf, i, gen);
                try h.store.readSector(lba, &rbuf);
                try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);
            }
        }
    }

    test "NOR O(N) recovery handles duplicate LBAs, corrupt payloads, and tombstones identically in full and bounded cache" {
        const alloc = std.testing.allocator;
        const cfg: lx.NorConfig = .{
            .total_blocks = 8,
            .block_size = 4096,
            .sector_size = 512,
            .spare_blocks = 2,
        };

        var base = try sim.NorSim.init(alloc, cfg.total_blocks, cfg.block_size);
        defer base.deinit();

        const slots = computeSlotsPerBlock(cfg.block_size, cfg.sector_size);
        const data_region = @as(usize, slots) * cfg.sector_size;
        const writeRawBlockHdr = struct {
            fn call(flash: *sim.NorSim, blk: u32, gen: u32, slots_pb: u16) void {
                const off = @as(usize, blk) * 4096;
                var body: [28]u8 = undefined;
                fmt.encodeBlockHeaderBody(&body, 1, gen, 512, slots_pb);
                @memcpy(flash.data[off .. off + 28], &body);
                types.writeU32Le(flash.data[off + 28 .. off + 32], header_commit_marker);
            }
        }.call;
        const writeRawSlot = struct {
            fn call(
                flash: *sim.NorSim,
                blk: u32,
                slot: u16,
                slots_pb: u16,
                lba: u32,
                seq: u64,
                payload_opt: ?*const [512]u8,
                is_tomb: bool,
                corrupt_data: bool,
            ) void {
                const blk_base = @as(usize, blk) * 4096;
                const meta_off = blk_base + block_header_bytes + @as(usize, slot) * slot_meta_bytes;
                const data_off = blk_base + (4096 - @as(usize, slots_pb) * 512) + @as(usize, slot) * 512;
                types.writeU32Le(flash.data[meta_off .. meta_off + 4], slot_state_writing);
                var data_crc: u32 = 0xFFFF_FFFF;
                const spare: [slot_spare_bytes]u8 = @splat(0xFF);
                if (payload_opt) |p| {
                    @memcpy(flash.data[data_off .. data_off + 512], p);
                    data_crc = types.crc32(p);
                    if (corrupt_data) flash.data[data_off] ^= 0x01;
                }
                var body: [40]u8 = undefined;
                fmt.encodeSlotMetaBody(&body, lba, seq, data_crc, 0xFFFF_FFFF, &spare);
                @memcpy(flash.data[meta_off + 4 .. meta_off + 44], &body);
                types.writeU32Le(
                    flash.data[meta_off + 44 .. meta_off + 48],
                    if (is_tomb) slot_commit_tombstone else slot_commit_valid,
                );
            }
        }.call;
        _ = data_region;

        for (0..cfg.total_blocks) |b| writeRawBlockHdr(&base, @intCast(b), @intCast(b + 1), slots);

        var p_old: [512]u8 = undefined;
        var p_new: [512]u8 = undefined;
        sim.fillPattern(&p_old, 1, 1);
        sim.fillPattern(&p_new, 1, 2);
        // LBA 1: ascending duplicate (seq 10 in blk 0, seq 20 in blk 1 -> seq 20 wins).
        writeRawSlot(&base, 0, 0, slots, 1, 10, &p_old, false, false);
        writeRawSlot(&base, 1, 0, slots, 1, 20, &p_new, false, false);

        var p2_old: [512]u8 = undefined;
        var p2_new: [512]u8 = undefined;
        sim.fillPattern(&p2_old, 2, 1);
        sim.fillPattern(&p2_new, 2, 2);
        // LBA 2: descending duplicate (seq 30 in blk 0, seq 15 in blk 1 -> seq 30 wins).
        writeRawSlot(&base, 0, 1, slots, 2, 30, &p2_new, false, false);
        writeRawSlot(&base, 1, 1, slots, 2, 15, &p2_old, false, false);

        var p3_good: [512]u8 = undefined;
        var p3_bad: [512]u8 = undefined;
        sim.fillPattern(&p3_good, 3, 1);
        sim.fillPattern(&p3_bad, 3, 2);
        // LBA 3: newer seq 40 has corrupt payload -> older seq 25 must survive.
        writeRawSlot(&base, 0, 2, slots, 3, 25, &p3_good, false, false);
        writeRawSlot(&base, 1, 2, slots, 3, 40, &p3_bad, false, true);

        var p4: [512]u8 = undefined;
        sim.fillPattern(&p4, 4, 1);
        // LBA 4: data (seq 50) followed by newer tombstone (seq 60) -> unmapped.
        writeRawSlot(&base, 0, 3, slots, 4, 50, &p4, false, false);
        writeRawSlot(&base, 1, 3, slots, 4, 60, null, true, false);

        var p5: [512]u8 = undefined;
        sim.fillPattern(&p5, 5, 1);
        // LBA 5: newer tombstone (seq 70) before older data (seq 55) -> unmapped.
        writeRawSlot(&base, 0, 4, slots, 5, 70, null, true, false);
        writeRawSlot(&base, 1, 4, slots, 5, 55, &p5, false, false);

        var p6: [512]u8 = undefined;
        sim.fillPattern(&p6, 6, 2);
        // LBA 6: older tombstone (seq 65) superseded by newer data (seq 80) -> mapped.
        writeRawSlot(&base, 0, 5, slots, 6, 65, null, true, false);
        writeRawSlot(&base, 1, 5, slots, 6, 80, &p6, false, false);

        // Also test a higher LBA (> bounded cache size 4) to exercise multi-window recovery.
        var p11_old: [512]u8 = undefined;
        var p11_new: [512]u8 = undefined;
        sim.fillPattern(&p11_old, 11, 1);
        sim.fillPattern(&p11_new, 11, 2);
        writeRawSlot(&base, 2, 0, slots, 11, 90, &p11_old, false, false);
        writeRawSlot(&base, 3, 0, slots, 11, 95, &p11_new, false, false);

        // Mount cloned flash in full_map_mode and in bounded-cache mode (cap=4).
        const cache_sizes = [_]usize{ 64, 4 };
        var snapshots: [2]sim.NorSim = undefined;
        for (cache_sizes, 0..) |csz, idx| {
            var flash = try base.clone(alloc);
            errdefer flash.deinit();

            const cache = try alloc.alloc(lx.SectorCacheEntry, csz);
            defer alloc.free(cache);
            const ecs = try alloc.alloc(u32, cfg.total_blocks);
            defer alloc.free(ecs);
            const bmeta = try alloc.alloc(lx.NorBlockMeta, cfg.total_blocks);
            defer alloc.free(bmeta);
            const usages = try alloc.alloc(lx.BlockUsage, cfg.total_blocks);
            defer alloc.free(usages);
            const bbt_buf = try alloc.alloc(u8, lx.BadBlockTable.requiredBytes(cfg.total_blocks));
            defer alloc.free(bbt_buf);
            const scratch = try alloc.alloc(u8, cfg.sector_size);
            defer alloc.free(scratch);

            var store = try lx.NorStore.init(flash.driver(), cfg, .{
                .sector_cache = cache,
                .erase_counts = ecs,
                .block_meta = bmeta,
                .block_usages = usages,
                .bbt_storage = bbt_buf,
                .sector_scratch = scratch,
            });
            try store.open();

            try std.testing.expectEqual(@as(u64, 5), store.stats().mapped_sectors);
            try std.testing.expectEqual(@as(u64, 96), store.next_seq);

            var rbuf: [512]u8 = undefined;
            try store.readSector(1, &rbuf);
            try std.testing.expectEqualSlices(u8, &p_new, &rbuf);
            try store.readSector(2, &rbuf);
            try std.testing.expectEqualSlices(u8, &p2_new, &rbuf);
            try store.readSector(3, &rbuf);
            try std.testing.expectEqualSlices(u8, &p3_good, &rbuf);
            try std.testing.expectError(lx.Error.SectorNotFound, store.readSector(4, &rbuf));
            try std.testing.expectError(lx.Error.SectorNotFound, store.readSector(5, &rbuf));
            try store.readSector(6, &rbuf);
            try std.testing.expectEqualSlices(u8, &p6, &rbuf);
            try store.readSector(11, &rbuf);
            try std.testing.expectEqualSlices(u8, &p11_new, &rbuf);

            snapshots[idx] = flash;
        }
        defer snapshots[0].deinit();
        defer snapshots[1].deinit();
        try std.testing.expectEqualSlices(u8, snapshots[0].data, snapshots[1].data);
    }
};

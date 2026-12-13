//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party freestanding NOR sector-mapped flash wear-leveling store
//! (`NorStore`), implementing:
//! - Log-structured per-block sector slots respecting NOR `1 -> 0` physics
//! - Two-phase atomic commit metadata with monotonic 64-bit sequence numbers
//!   and IEEE CRC32 protection for both metadata and sector payloads
//! - Optional pluggable `EccHook` stored in inline 16-byte slot spare area
//! - Dynamic wear-leveling (lowest-wear block allocation) + static
//!   wear-leveling (cold-block relocation when erase spread exceeds threshold)
//! - Runtime bad-block retirement via `BadBlockTable`
//! - Zero dynamic heap allocation (bounded caller-provided L2P table or
//!   direct-mapped sector cache + scratch buffers)
//! - Power-fail atomic recovery on `open()` including incomplete-erase healing

const types = @import("types.zig");
const bbt_mod = @import("bbt.zig");
const wear = @import("wear.zig");
pub const fmt = @import("nor_format.zig");

const Error = types.Error;
const EccHook = types.EccHook;
const WearStats = types.WearStats;
const BadBlockTable = bbt_mod.BadBlockTable;
const BlockUsage = wear.BlockUsage;

pub const nor_magic = fmt.nor_magic;
pub const nor_version = fmt.nor_version;
pub const block_header_bytes = fmt.block_header_bytes;
pub const slot_meta_bytes = fmt.slot_meta_bytes;
pub const slot_spare_bytes = fmt.slot_spare_bytes;
pub const invalid_block = fmt.invalid_block;
pub const invalid_slot = fmt.invalid_slot;
pub const computeSlotsPerBlock = fmt.computeSlotsPerBlock;
pub const computeMaxUsableSectors = fmt.computeMaxUsableSectors;

const BlockHeader = fmt.BlockHeader;
const SlotMeta = fmt.SlotMeta;
const header_commit_marker = fmt.header_commit_marker;
const slot_state_writing = fmt.slot_state_writing;
const slot_commit_valid = fmt.slot_commit_valid;
const slot_commit_tombstone = fmt.slot_commit_tombstone;
const meta_flag_has_ecc = fmt.meta_flag_has_ecc;

/// Low-level NOR flash driver interface.
pub const NorDriver = struct {
    ctx: ?*anyopaque = null,
    readFn: *const fn (ctx: ?*anyopaque, byte_offset: u64, dst: []u8) Error!void,
    programFn: *const fn (ctx: ?*anyopaque, byte_offset: u64, src: []const u8) Error!void,
    eraseBlockFn: *const fn (ctx: ?*anyopaque, block: u32) Error!void,
    verifyErasedFn: ?*const fn (ctx: ?*anyopaque, block: u32) Error!bool = null,

    pub fn read(self: NorDriver, byte_offset: u64, dst: []u8) Error!void {
        return self.readFn(self.ctx, byte_offset, dst);
    }

    pub fn program(self: NorDriver, byte_offset: u64, src: []const u8) Error!void {
        return self.programFn(self.ctx, byte_offset, src);
    }

    pub fn eraseBlock(self: NorDriver, block: u32) Error!void {
        return self.eraseBlockFn(self.ctx, block);
    }
};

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

/// Caller-owned RAM entry for the sector-mapping table or bounded sector cache.
pub const SectorCacheEntry = struct {
    logical_sector: u32 = 0,
    block: u32 = invalid_block,
    slot: u16 = invalid_slot,
    valid: bool = false,
    present: bool = false,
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
        if (cfg.block_size < @as(u32, cfg.sector_size) * 2) return Error.InvalidGeometry;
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
            } else |_| {}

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

        const avg_ec: u32 = @intCast(sum_ec / valid_headers);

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
            self.cacheSet(lba, invalid_block, invalid_slot, false);
            return;
        };

        try self.ensureWriteCapacity(null);

        const tomb_loc = try self.programNewSlotWithRetry(lba, null, true, null);
        try self.obsoleteSlot(old_loc.block, old_loc.slot);
        try self.obsoleteSlot(tomb_loc.block, tomb_loc.slot);

        self.mapped_sectors -|= 1;
        self.cacheSet(lba, invalid_block, invalid_slot, false);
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

    // =========================================================================
    // Internal Geometry & Serialization Helpers
    // =========================================================================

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

    // =========================================================================
    // Recovery & Mapping Cache
    // =========================================================================

    fn invalidateCache(self: *NorStore) void {
        for (self.sector_cache) |*entry| entry.* = .{};
    }

    fn cacheSet(self: *NorStore, lba: u32, block: u32, slot: u16, present: bool) void {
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
            return .{ .block = entry.block, .slot = entry.slot, .seq = 0, .is_tombstone = false };
        }
        if (self.full_map_mode) return null;

        const found = try self.scanFlashForLba(lba);
        if (found) |loc| {
            if (loc.is_tombstone) {
                self.cacheSet(lba, invalid_block, invalid_slot, false);
                return null;
            }
            self.cacheSet(lba, loc.block, loc.slot, true);
            return loc;
        }
        self.cacheSet(lba, invalid_block, invalid_slot, false);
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

                if (best == null or meta.seq > best.?.seq) {
                    if (is_valid) {
                        self.readAndVerifySlotPayload(blk, slot, &meta, self.sector_scratch) catch continue;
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

    fn recoverSlotsAndMap(self: *NorStore) Error!void {
        var raw: [slot_meta_bytes]u8 = undefined;

        // Pass 3a: Classify free/torn slots and discover global max sequence number.
        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            var free_c: u16 = 0;
            var obs_c: u16 = 0;
            var first_free: u16 = self.slots_per_block;

            var slot: u16 = 0;
            while (slot < self.slots_per_block) : (slot += 1) {
                const meta = try self.readSlotMetaRaw(blk, slot, &raw);
                if (meta.isFree()) {
                    if (first_free == self.slots_per_block) first_free = slot;
                    free_c += 1;
                    continue;
                }
                const is_valid = meta.state_commit == slot_commit_valid;
                const is_tomb = meta.state_commit == slot_commit_tombstone;
                if ((is_valid or is_tomb) and meta.isMetaCrcValid(&raw) and meta.logical_sector < self.usable_sectors) {
                    if (meta.seq >= self.next_seq) self.next_seq = meta.seq + 1;
                } else {
                    obs_c += 1;
                }
            }
            self.block_meta[blk].free_slots = free_c;
            self.block_meta[blk].live_slots = 0;
            self.block_meta[blk].obsolete_slots = obs_c;
            self.block_meta[blk].next_free_slot = first_free;
            self.block_usages[blk] = if (free_c == self.slots_per_block) .free else .in_use;
        }

        // Pass 3b: Resolve all committed VALID data slots while tombstones remain
        // intact, obsoleting every superseded or tombstoned data slot first.
        blk = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            if (self.block_meta[blk].free_slots == self.slots_per_block) continue;

            var slot: u16 = 0;
            while (slot < self.slots_per_block) : (slot += 1) {
                const meta = try self.readSlotMetaRaw(blk, slot, &raw);
                if (meta.state_commit != slot_commit_valid) continue;
                if (!meta.isMetaCrcValid(&raw) or meta.logical_sector >= self.usable_sectors) continue;

                const winner_opt = try self.scanFlashForLba(meta.logical_sector);
                const is_winner = if (winner_opt) |w|
                    (w.block == blk and w.slot == slot and !w.is_tombstone)
                else
                    false;

                if (is_winner) {
                    self.block_meta[blk].live_slots += 1;
                    self.mapped_sectors += 1;
                    if (self.full_map_mode) {
                        self.cacheSet(meta.logical_sector, blk, slot, true);
                    }
                } else {
                    var zero: [4]u8 = .{ 0, 0, 0, 0 };
                    self.driver.program(self.slotMetaOffset(blk, slot) + 44, &zero) catch {};
                    self.block_meta[blk].obsolete_slots += 1;
                }
            }
        }

        // Pass 3c: Now that all shadowed data slots are durably obsoleted,
        // clean up all committed tombstones so they never resurface or linger.
        blk = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            if (self.block_meta[blk].free_slots == self.slots_per_block) continue;

            var slot: u16 = 0;
            while (slot < self.slots_per_block) : (slot += 1) {
                const meta = try self.readSlotMetaRaw(blk, slot, &raw);
                if (meta.state_commit != slot_commit_tombstone) continue;
                if (!meta.isMetaCrcValid(&raw) or meta.logical_sector >= self.usable_sectors) continue;

                var zero: [4]u8 = .{ 0, 0, 0, 0 };
                self.driver.program(self.slotMetaOffset(blk, slot) + 44, &zero) catch {};
                self.block_meta[blk].obsolete_slots += 1;
            }
            self.updateBlockUsage(blk);
        }
    }

    // =========================================================================
    // Write, Obsolete, Garbage Collection & Wear-Leveling
    // =========================================================================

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
            (exclude_block == null or self.active_block != exclude_block.?) and
            self.bbt.isUsable(self.active_block) and
            self.block_meta[self.active_block].free_slots > 0)
        {
            if (try self.findNextFreeSlotInBlock(self.active_block)) |slot| {
                return .{ .block = self.active_block, .slot = slot };
            }
        }

        if (wear.selectLowestWearFree(&self.bbt, self.erase_counts, self.block_usages, self.alloc_cursor)) |blk| {
            if (exclude_block == null or blk != exclude_block.?) {
                self.alloc_cursor = (blk + 1) % self.cfg.total_blocks;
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
            if (exclude_block != null and blk == exclude_block.?) continue;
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
            if (exclude_block == null or dirty_blk != exclude_block.?) return dirty_blk;
        }

        const total_free = self.totalFreeSlots();
        var best_blk: ?u32 = null;
        var best_live: u16 = 0xFFFF;
        var best_ec: u32 = 0xFFFF_FFFF;

        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (exclude_block != null and blk == exclude_block.?) continue;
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

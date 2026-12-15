//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party freestanding NAND block-mapped flash wear-leveling store
//! (`NandStore`), implementing:
//! - Strict sequential page programming (`0 .. pages_per_block - 1`) with
//!   atomic copy-on-write (COW) block commits marked on the final page
//! - Per-page OOB/spare metadata with factory bad-block marker preservation,
//!   monotonic generation counters, erase counts, and CRC16/CRC32 integrity
//! - Factory bad-block scan + runtime bad-block retirement + dual-slot atomic
//!   persistent Bad-Block Table (`BadBlockTable`) anchor on reserved blocks
//! - Pluggable `EccHook` (e.g. HW BCH or built-in `SoftwareEcc`) with automatic
//!   read-disturb block scrubbing when correctable bit-flips occur
//! - Dynamic wear-leveling (lowest-wear allocation) + static wear-leveling
//!   (cold-block relocation when erase spread exceeds threshold)
//! - Zero dynamic heap allocation (bounded caller-supplied slices)

const types = @import("types.zig");
const bbt_mod = @import("bbt.zig");
const wear = @import("wear.zig");
pub const fmt = @import("nand_format.zig");

const Error = types.Error;
const EccHook = types.EccHook;
const WearStats = types.WearStats;
const BadBlockTable = bbt_mod.BadBlockTable;
const BlockUsage = wear.BlockUsage;

pub const nand_anchor_magic = fmt.nand_anchor_magic;
pub const nand_anchor_version = fmt.nand_anchor_version;
pub const nand_anchor_header_bytes = fmt.nand_anchor_header_bytes;
pub const unmapped_block = fmt.unmapped_block;

const OobMeta = fmt.OobMeta;
const oob_flag_has_ecc = fmt.oob_flag_has_ecc;
const oob_min_bytes = fmt.oob_min_bytes;
const oob_ext_bytes = fmt.oob_ext_bytes;

/// Low-level NAND flash driver interface.
pub const NandDriver = struct {
    ctx: ?*anyopaque = null,
    readPageFn: *const fn (ctx: ?*anyopaque, block: u32, page: u32, data_dst: []u8, spare_dst: []u8) Error!void,
    programPageFn: *const fn (ctx: ?*anyopaque, block: u32, page: u32, data_src: []const u8, spare_src: []const u8) Error!void,
    eraseBlockFn: *const fn (ctx: ?*anyopaque, block: u32) Error!void,
    markBadBlockFn: ?*const fn (ctx: ?*anyopaque, block: u32) Error!void = null,

    pub fn readPage(self: NandDriver, block: u32, page: u32, data_dst: []u8, spare_dst: []u8) Error!void {
        return self.readPageFn(self.ctx, block, page, data_dst, spare_dst);
    }

    pub fn programPage(self: NandDriver, block: u32, page: u32, data_src: []const u8, spare_src: []const u8) Error!void {
        return self.programPageFn(self.ctx, block, page, data_src, spare_src);
    }

    pub fn eraseBlock(self: NandDriver, block: u32) Error!void {
        return self.eraseBlockFn(self.ctx, block);
    }
};

/// Geometry and policy configuration for `NandStore`.
pub const NandConfig = struct {
    total_blocks: u32,
    pages_per_block: u32,
    page_size: u16 = 512,
    spare_size: u16 = 28,
    /// Number of reserved blocks for persistent dual-slot BBT/anchor (`1` or `2`).
    bbt_blocks: u32 = 2,
    /// Minimum spare blocks reserved for COW updates & bad-block replacement (`>= 1`).
    spare_blocks: u32 = 2,
    /// Optional logical block cap (`0` = derived from `total_blocks - bbt - spare`).
    logical_blocks: u32 = 0,
    /// Static wear-leveling threshold (`0` disables static wear-leveling).
    max_wear_delta: u32 = wear.default_max_wear_delta,
    /// Trigger read-disturb block scrubbing when ECC corrects `>= scrub_threshold`
    /// bit-flips on a read (`0` disables automatic scrubbing).
    scrub_threshold: u32 = 1,
    /// Optional pluggable ECC hook (requires `spare_size >= header + ecc.spare_bytes`).
    ecc: ?EccHook = null,
};

/// Caller-supplied bounded working buffers (zero dynamic allocation).
pub const NandBuffers = struct {
    /// Length `>= logical_blocks` (or `total_blocks`).
    l2p_map: []u32,
    /// Length `>= total_blocks`.
    erase_counts: []u32,
    /// Length `>= total_blocks`.
    block_usages: []BlockUsage,
    /// Length `>= total_blocks` (tracks committed generation per physical block).
    block_gens: []u32,
    /// Length `>= BadBlockTable.requiredBytes(total_blocks)`.
    bbt_storage: []u8,
    /// Page-sized scratch buffer (`len >= page_size`).
    page_scratch: []u8,
    /// Spare-sized scratch buffer (`len >= spare_size`).
    spare_scratch: []u8,
};

pub const NandStore = struct {
    driver: NandDriver,
    cfg: NandConfig,
    oob_header_bytes: usize,
    logical_blocks: u32,
    usable_sectors: u64,

    bbt: BadBlockTable,
    bbt_slots: [2]u32 = .{ unmapped_block, unmapped_block },
    bbt_slot_count: u8 = 0,
    bbt_active_idx: u8 = 0,
    bbt_anchor_gen: u32 = 0,

    l2p_map: []u32,
    erase_counts: []u32,
    block_usages: []BlockUsage,
    block_gens: []u32,
    page_scratch: []u8,
    spare_scratch: []u8,

    open_flag: bool = false,
    scrubbing: bool = false,
    next_gen: u32 = 1,
    alloc_cursor: u32 = 0,
    mapped_blocks: u32 = 0,

    total_erases: u64 = 0,
    total_writes: u64 = 0,
    total_reads: u64 = 0,
    reclaim_count: u64 = 0,
    static_wear_moves: u64 = 0,
    ecc_corrections: u64 = 0,
    ecc_failures: u64 = 0,
    scrub_count: u64 = 0,

    /// Construct a `NandStore` handle over caller-supplied driver and bounded
    /// working buffers. Does not touch flash until `format()` or `open()`.
    pub fn init(driver: NandDriver, cfg: NandConfig, bufs: NandBuffers) Error!NandStore {
        if (cfg.total_blocks < 4) return Error.InvalidGeometry;
        if (cfg.pages_per_block < 2) return Error.InvalidGeometry;
        if (cfg.page_size < 128 or (cfg.page_size & (cfg.page_size - 1)) != 0) {
            return Error.InvalidGeometry;
        }
        if (cfg.spare_size < oob_min_bytes) return Error.InvalidGeometry;
        if (cfg.bbt_blocks == 0 or cfg.bbt_blocks > 2) return Error.InvalidConfig;
        if (cfg.spare_blocks == 0) return Error.InvalidConfig;
        if (cfg.bbt_blocks + cfg.spare_blocks >= cfg.total_blocks) return Error.InvalidConfig;

        const oob_hdr: usize = if (cfg.spare_size >= oob_ext_bytes) oob_ext_bytes else oob_min_bytes;
        if (cfg.ecc) |ecc| {
            if (@as(usize, cfg.spare_size) < oob_hdr + ecc.spare_bytes) {
                return Error.InvalidConfig;
            }
        }

        const bbt_img_len = nand_anchor_header_bytes + BadBlockTable.serializedBytes(cfg.total_blocks);
        if (bbt_img_len > cfg.page_size) return Error.InvalidGeometry;

        const max_logical = cfg.total_blocks - cfg.bbt_blocks - cfg.spare_blocks;
        const logical_blks = if (cfg.logical_blocks == 0)
            max_logical
        else if (cfg.logical_blocks > max_logical)
            return Error.InvalidConfig
        else
            cfg.logical_blocks;

        if (bufs.l2p_map.len < logical_blks) return Error.BufferTooSmall;
        if (bufs.erase_counts.len < cfg.total_blocks) return Error.BufferTooSmall;
        if (bufs.block_usages.len < cfg.total_blocks) return Error.BufferTooSmall;
        if (bufs.block_gens.len < cfg.total_blocks) return Error.BufferTooSmall;
        if (bufs.page_scratch.len < cfg.page_size) return Error.BufferTooSmall;
        if (bufs.spare_scratch.len < cfg.spare_size) return Error.BufferTooSmall;

        const bbt = try BadBlockTable.init(bufs.bbt_storage, cfg.total_blocks);

        @memset(bufs.l2p_map[0..logical_blks], unmapped_block);
        @memset(bufs.erase_counts[0..cfg.total_blocks], 0);
        @memset(bufs.block_usages[0..cfg.total_blocks], .free);
        @memset(bufs.block_gens[0..cfg.total_blocks], 0);

        return .{
            .driver = driver,
            .cfg = cfg,
            .oob_header_bytes = oob_hdr,
            .logical_blocks = logical_blks,
            .usable_sectors = @as(u64, logical_blks) * @as(u64, cfg.pages_per_block),
            .bbt = bbt,
            .l2p_map = bufs.l2p_map[0..logical_blks],
            .erase_counts = bufs.erase_counts[0..cfg.total_blocks],
            .block_usages = bufs.block_usages[0..cfg.total_blocks],
            .block_gens = bufs.block_gens[0..cfg.total_blocks],
            .page_scratch = bufs.page_scratch[0..cfg.page_size],
            .spare_scratch = bufs.spare_scratch[0..cfg.spare_size],
        };
    }

    /// Format the NAND device:
    /// 1. Scans factory bad-block markers (page 0 and last page OOB byte 0)
    ///    and NEVER erases factory bad blocks.
    /// 2. Reserves `bbt_blocks` good blocks at the top of the chip for dual-slot
    ///    atomic persistent BBT + volume anchor storage.
    /// 3. Erases remaining good blocks (preserving observed erase counts) and
    ///    commits the persistent BBT anchor.
    pub fn format(self: *NandStore) Error!void {
        self.open_flag = false;
        self.bbt.reset();
        self.bbt_slots = .{ unmapped_block, unmapped_block };
        self.bbt_slot_count = 0;
        self.bbt_active_idx = 0;
        self.bbt_anchor_gen = 0;
        self.next_gen = 1;
        self.mapped_blocks = 0;
        @memset(self.l2p_map, unmapped_block);
        @memset(self.block_gens, 0);

        // Pass 1: Scan factory bad-block markers and preserve prior erase counts.
        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (try self.probeFactoryBad(blk)) {
                try self.bbt.markFactoryBad(blk);
                self.block_usages[blk] = .unusable;
                continue;
            }
            // Check last page OOB for prior erase count if formatted previously.
            var prev_ec: u32 = 0;
            if (self.readPageMetaOnly(blk, self.cfg.pages_per_block - 1)) |m_opt| {
                if (m_opt) |m| prev_ec = m.erase_count;
            } else |_| {}
            self.erase_counts[blk] = prev_ec;
            self.block_usages[blk] = .free;
        }

        // Pass 2: Reserve `bbt_blocks` good blocks from the top of the chip.
        var reserved_found: u8 = 0;
        var rev: u32 = self.cfg.total_blocks;
        while (rev > 0 and reserved_found < self.cfg.bbt_blocks) {
            rev -= 1;
            if (!self.bbt.isUsable(rev)) continue;
            try self.bbt.markReserved(rev);
            self.block_usages[rev] = .unusable;
            self.bbt_slots[reserved_found] = rev;
            reserved_found += 1;
        }
        if (reserved_found == 0) return Error.NoFreeSpace;
        self.bbt_slot_count = reserved_found;

        // Pass 3: Erase all good data blocks.
        var good_data_blocks: u32 = 0;
        blk = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            self.driver.eraseBlock(blk) catch |err| {
                if (err == Error.PowerLoss) return err;
                self.retireBadBlock(blk, false);
                continue;
            };
            self.total_erases += 1;
            self.erase_counts[blk] +|= 1;
            self.block_usages[blk] = .free;
            good_data_blocks += 1;
        }

        if (good_data_blocks < 2) return Error.NoFreeSpace;
        if (self.logical_blocks >= good_data_blocks) {
            self.logical_blocks = good_data_blocks - 1;
            self.usable_sectors = @as(u64, self.logical_blocks) * @as(u64, self.cfg.pages_per_block);
        }

        try self.persistBbtAnchor();
        self.open_flag = true;
    }

    /// Mount an already-formatted NAND flash, loading the latest persistent BBT
    /// anchor and recovering all committed logical-to-physical block mappings.
    pub fn open(self: *NandStore) Error!void {
        self.open_flag = false;
        self.bbt.reset();
        self.bbt_slots = .{ unmapped_block, unmapped_block };
        self.bbt_slot_count = 0;
        self.bbt_active_idx = 0;
        self.bbt_anchor_gen = 0;
        self.next_gen = 1;
        self.mapped_blocks = 0;
        @memset(self.l2p_map, unmapped_block);
        @memset(self.erase_counts, 0);
        @memset(self.block_gens, 0);

        // Pass 1: Locate factory bad blocks and find the highest-generation BBT anchor.
        var best_anchor_blk: ?u32 = null;
        var best_anchor_gen: u32 = 0;
        var anchor_blocks: [2]u32 = .{ unmapped_block, unmapped_block };
        var anchor_count: u8 = 0;

        var blk: u32 = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (try self.probeFactoryBad(blk)) {
                try self.bbt.markFactoryBad(blk);
                self.block_usages[blk] = .unusable;
                continue;
            }
            if (try self.probeBbtAnchor(blk)) |gen| {
                if (anchor_count < 2) {
                    anchor_blocks[anchor_count] = blk;
                    anchor_count += 1;
                }
                if (best_anchor_blk == null or gen > best_anchor_gen) {
                    best_anchor_blk = blk;
                    best_anchor_gen = gen;
                }
            }
        }

        const winning_anchor = best_anchor_blk orelse return Error.NotFormatted;
        try self.loadBbtAnchor(winning_anchor);
        self.bbt_anchor_gen = best_anchor_gen;

        // Reconstruct reserved BBT slot list from the loaded BBT.
        var slot_idx: u8 = 0;
        var rev: u32 = self.cfg.total_blocks;
        while (rev > 0 and slot_idx < 2) {
            rev -= 1;
            if (self.bbt.get(rev) == .reserved) {
                self.bbt_slots[slot_idx] = rev;
                if (rev == winning_anchor) self.bbt_active_idx = slot_idx;
                slot_idx += 1;
            }
        }
        if (slot_idx == 0) {
            self.bbt_slots = anchor_blocks;
            self.bbt_slot_count = anchor_count;
        } else {
            self.bbt_slot_count = slot_idx;
        }

        // Pass 2: Scan every usable block's commit page (last page) to rebuild L2P.
        var ec_sum: u64 = 0;
        var ec_count: u32 = 0;

        blk = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) {
                self.block_usages[blk] = .unusable;
                continue;
            }

            const last_page = self.cfg.pages_per_block - 1;
            const meta_opt = self.readAndValidateCommittedPage(blk, last_page) catch |err| blk_err: {
                if (err == Error.PowerLoss) return err;
                break :blk_err null;
            };

            if (meta_opt) |meta| {
                if (meta.isCommit() and meta.logical_block < self.logical_blocks and meta.generation > 0) {
                    self.erase_counts[blk] = meta.erase_count;
                    self.block_gens[blk] = meta.generation;
                    ec_sum += meta.erase_count;
                    ec_count += 1;
                    if (meta.generation >= self.next_gen) self.next_gen = meta.generation +| 1;

                    const lb = meta.logical_block;
                    const existing = self.l2p_map[lb];
                    if (existing == unmapped_block) {
                        self.l2p_map[lb] = blk;
                        self.block_usages[blk] = .in_use;
                        self.mapped_blocks += 1;
                    } else if (meta.generation > self.block_gens[existing]) {
                        // Newer committed COW block supersedes old generation!
                        self.block_usages[existing] = .dirty;
                        self.l2p_map[lb] = blk;
                        self.block_usages[blk] = .in_use;
                    } else {
                        // Older superseded block from before a crash.
                        self.block_usages[blk] = .dirty;
                    }
                    continue;
                }
            }

            // Not a validly committed block: either already erased (`.free`)
            // or a torn COW write / half-erased block (`.dirty`, to be erased).
            const erased_p0 = try self.isPageErased(blk, 0);
            const erased_last = try self.isPageErased(blk, last_page);
            if (erased_p0 and erased_last) {
                self.block_usages[blk] = .free;
            } else {
                self.block_usages[blk] = .dirty;
            }
        }

        // Assign average erase count to clean erased blocks that had no OOB history,
        // and immediately reclaim any superseded/torn `.dirty` blocks left over
        // from an interrupted COW write or power loss so no stale generation
        // can ever resurface after a subsequent `releaseBlock()`.
        const avg_ec: u32 = if (ec_count > 0) @intCast(ec_sum / ec_count) else 1;
        blk = 0;
        while (blk < self.cfg.total_blocks) : (blk += 1) {
            if (!self.bbt.isUsable(blk)) continue;
            if (self.erase_counts[blk] == 0) {
                self.erase_counts[blk] = avg_ec;
            }
            if (self.block_usages[blk] == .dirty) {
                self.driver.eraseBlock(blk) catch |err| {
                    if (err == Error.PowerLoss) return err;
                    self.retireBadBlock(blk, true);
                    continue;
                };
                self.total_erases += 1;
                self.erase_counts[blk] +|= 1;
                self.block_gens[blk] = 0;
                self.block_usages[blk] = .free;
            }
        }

        self.open_flag = true;
    }

    pub fn close(self: *NandStore) void {
        self.open_flag = false;
    }

    /// Read logical sector `lba` into `dst` (`len >= page_size`).
    /// Returns `Error.SectorNotFound` if the sector/block has not been written.
    pub fn readSector(self: *NandStore, lba: u64, dst: []u8) Error!void {
        if (!self.open_flag) return Error.NotOpen;
        if (lba >= self.usable_sectors) return Error.OutOfRange;
        if (dst.len < self.cfg.page_size) return Error.BufferTooSmall;

        const lb: u32 = @intCast(lba / self.cfg.pages_per_block);
        const page: u32 = @intCast(lba % self.cfg.pages_per_block);
        const pb = self.l2p_map[lb];
        if (pb == unmapped_block) return Error.SectorNotFound;

        var bit_flips: u32 = 0;
        const meta = try self.readAndVerifyPage(pb, page, dst[0..self.cfg.page_size], &bit_flips);
        if (!meta.isPopulated()) return Error.SectorNotFound;

        self.total_reads += 1;

        // Read-disturb scrubbing if ECC corrected bit-flips at or above threshold.
        if (!self.scrubbing and self.cfg.scrub_threshold > 0 and bit_flips >= self.cfg.scrub_threshold) {
            self.scrubBlock(lb) catch |err| {
                if (err == Error.PowerLoss) return err;
            };
        }
    }

    /// Atomically write a single logical sector `lba` via copy-on-write block
    /// commit. Safe against power loss at any page boundary or byte offset.
    pub fn writeSector(self: *NandStore, lba: u64, src: []const u8) Error!void {
        if (!self.open_flag) return Error.NotOpen;
        if (lba >= self.usable_sectors) return Error.OutOfRange;
        if (src.len < self.cfg.page_size) return Error.BufferTooSmall;

        const lb: u32 = @intCast(lba / self.cfg.pages_per_block);
        const page: u32 = @intCast(lba % self.cfg.pages_per_block);
        try self.cowUpdateLogicalBlock(lb, page, 1, src[0..self.cfg.page_size], false);
        self.total_writes += 1;
        try self.maybeStaticWearLevel();
    }

    /// Write `count` contiguous logical sectors starting at `start_lba`.
    /// Coalesces sectors falling within the same logical block into a single
    /// atomic physical block COW commit (eliminating per-page write amplification).
    pub fn writeSectors(self: *NandStore, start_lba: u64, count: u32, src: []const u8) Error!void {
        if (!self.open_flag) return Error.NotOpen;
        if (start_lba + count > self.usable_sectors) return Error.OutOfRange;
        const total_bytes: usize = @as(usize, count) * @as(usize, self.cfg.page_size);
        if (src.len < total_bytes) return Error.BufferTooSmall;

        var done: u32 = 0;
        while (done < count) {
            const cur_lba = start_lba + done;
            const lb: u32 = @intCast(cur_lba / self.cfg.pages_per_block);
            const first_page: u32 = @intCast(cur_lba % self.cfg.pages_per_block);
            const room_in_blk: u32 = self.cfg.pages_per_block - first_page;
            const batch: u32 = @min(count - done, room_in_blk);

            const byte_off: usize = @as(usize, done) * @as(usize, self.cfg.page_size);
            const byte_len: usize = @as(usize, batch) * @as(usize, self.cfg.page_size);
            try self.cowUpdateLogicalBlock(lb, first_page, batch, src[byte_off .. byte_off + byte_len], false);
            self.total_writes += batch;
            done += batch;
        }
        try self.maybeStaticWearLevel();
    }

    /// Release (unmap/TRIM) a single logical sector `lba`.
    pub fn releaseSector(self: *NandStore, lba: u64) Error!void {
        if (!self.open_flag) return Error.NotOpen;
        if (lba >= self.usable_sectors) return Error.OutOfRange;

        const lb: u32 = @intCast(lba / self.cfg.pages_per_block);
        if (self.l2p_map[lb] == unmapped_block) return;
        const page: u32 = @intCast(lba % self.cfg.pages_per_block);
        try self.cowUpdateLogicalBlock(lb, page, 1, &.{}, true);
    }

    /// Atomically release an entire logical block `logical_block`.
    pub fn releaseBlock(self: *NandStore, logical_block: u32) Error!void {
        if (!self.open_flag) return Error.NotOpen;
        if (logical_block >= self.logical_blocks) return Error.OutOfRange;

        const pb = self.l2p_map[logical_block];
        if (pb == unmapped_block) return;

        self.l2p_map[logical_block] = unmapped_block;
        self.mapped_blocks -|= 1;
        self.block_gens[pb] = 0;

        // Erase immediately so unmapping is durable across reboot.
        self.driver.eraseBlock(pb) catch |err| {
            if (err == Error.PowerLoss) return err;
            self.retireBadBlock(pb, true);
            return;
        };
        self.total_erases += 1;
        self.erase_counts[pb] +|= 1;
        self.block_usages[pb] = .free;
    }

    /// Return current wear-leveling, bad-block, and ECC telemetry.
    pub fn stats(self: *const NandStore) WearStats {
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
            .mapped_sectors = @as(u64, self.mapped_blocks) * @as(u64, self.cfg.pages_per_block),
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
            .scrub_count = self.scrub_count,
        };
    }

    // =========================================================================
    // COW Block Update, Reclaim, Scrubbing & Static Wear-Leveling
    // =========================================================================

    fn cowUpdateLogicalBlock(
        self: *NandStore,
        lb: u32,
        update_start_page: u32,
        update_page_count: u32,
        update_data: []const u8,
        is_release: bool,
    ) Error!void {
        return self.cowRelocateWithTarget(lb, update_start_page, update_page_count, update_data, is_release, false);
    }

    fn cowRelocateWithTarget(
        self: *NandStore,
        lb: u32,
        update_start_page: u32,
        update_page_count: u32,
        update_data: []const u8,
        is_release: bool,
        prefer_high_wear: bool,
    ) Error!void {
        const old_pb = self.l2p_map[lb];
        const new_gen = self.next_gen;
        self.next_gen +%= 1;
        if (self.next_gen == 0) self.next_gen = 1;

        var retries: u32 = 0;
        while (retries < self.cfg.total_blocks) : (retries += 1) {
            const new_pb = try self.allocateFreeBlock(prefer_high_wear);
            const ec = self.erase_counts[new_pb];

            var prog_ok = true;
            var page: u32 = 0;
            while (page < self.cfg.pages_per_block) : (page += 1) {
                const is_last = (page == self.cfg.pages_per_block - 1);
                var populated = false;

                if (page >= update_start_page and page < update_start_page + update_page_count) {
                    if (is_release) {
                        @memset(self.page_scratch, 0xFF);
                        populated = false;
                    } else {
                        const rel_idx = page - update_start_page;
                        const byte_off: usize = @as(usize, rel_idx) * @as(usize, self.cfg.page_size);
                        @memcpy(self.page_scratch, update_data[byte_off .. byte_off + self.cfg.page_size]);
                        populated = true;
                    }
                } else if (old_pb != unmapped_block) {
                    var flips: u32 = 0;
                    const prev_meta = self.readAndVerifyPage(old_pb, page, self.page_scratch, &flips) catch |err| {
                        if (err == Error.PowerLoss) return err;
                        return err;
                    };
                    populated = prev_meta.isPopulated();
                    if (!populated) @memset(self.page_scratch, 0xFF);
                } else {
                    @memset(self.page_scratch, 0xFF);
                    populated = false;
                }

                try self.encodeSpare(self.spare_scratch, self.page_scratch, lb, new_gen, ec, page, populated, is_last);
                self.driver.programPage(new_pb, page, self.page_scratch, self.spare_scratch) catch |err| {
                    if (err == Error.PowerLoss) return err;
                    // Runtime program failure on `new_pb`: retire `new_pb` and retry!
                    self.retireBadBlock(new_pb, true);
                    prog_ok = false;
                    break;
                };
            }

            if (!prog_ok) continue;

            // Commit succeeded durably on `new_pb`!
            self.l2p_map[lb] = new_pb;
            self.block_usages[new_pb] = .in_use;
            self.block_gens[new_pb] = new_gen;
            if (old_pb == unmapped_block) {
                self.mapped_blocks += 1;
            } else {
                // Immediately erase the superseded physical block after the new
                // generation is durably committed so at most one committed block
                // exists per logical block at rest (preventing stale resurrection).
                self.block_usages[old_pb] = .dirty;
                self.block_gens[old_pb] = 0;
                self.driver.eraseBlock(old_pb) catch |err| {
                    if (err == Error.PowerLoss) return err;
                    self.retireBadBlock(old_pb, true);
                    return;
                };
                self.total_erases += 1;
                self.reclaim_count += 1;
                self.erase_counts[old_pb] +|= 1;
                self.block_usages[old_pb] = .free;
            }
            return;
        }
        return Error.NoFreeSpace;
    }

    fn allocateFreeBlock(self: *NandStore, prefer_high_wear: bool) Error!u32 {
        var attempts: u32 = 0;
        while (attempts < self.cfg.total_blocks) : (attempts += 1) {
            const candidate = if (prefer_high_wear)
                wear.selectHighestWearFree(&self.bbt, self.erase_counts, self.block_usages, self.alloc_cursor)
            else
                wear.selectLowestWearFree(&self.bbt, self.erase_counts, self.block_usages, self.alloc_cursor);

            if (candidate) |blk| {
                self.alloc_cursor = (blk + 1) % self.cfg.total_blocks;
                return blk;
            }

            // Reclaim a `.dirty` block by erasing it.
            const dirty = wear.selectLowestWearDirty(&self.bbt, self.erase_counts, self.block_usages) orelse {
                return Error.NoFreeSpace;
            };
            self.driver.eraseBlock(dirty) catch |err| {
                if (err == Error.PowerLoss) return err;
                self.retireBadBlock(dirty, true);
                continue;
            };
            self.total_erases += 1;
            self.reclaim_count += 1;
            self.erase_counts[dirty] +|= 1;
            self.block_gens[dirty] = 0;
            self.block_usages[dirty] = .free;
        }
        return Error.NoFreeSpace;
    }

    fn scrubBlock(self: *NandStore, lb: u32) Error!void {
        if (self.l2p_map[lb] == unmapped_block) return;
        self.scrubbing = true;
        defer self.scrubbing = false;
        // Re-copy all pages (with ECC correction applied) into a fresh physical block.
        try self.cowRelocateWithTarget(lb, 0, 0, &.{}, false, false);
        self.scrub_count += 1;
    }

    fn maybeStaticWearLevel(self: *NandStore) Error!void {
        if (self.cfg.max_wear_delta == 0) return;
        const cold_pb = wear.selectStaticWearCandidate(
            &self.bbt,
            self.erase_counts,
            self.block_usages,
            self.cfg.max_wear_delta,
            null,
        ) orelse return;

        // Locate which logical block owns `cold_pb`.
        var lb: u32 = 0;
        while (lb < self.logical_blocks) : (lb += 1) {
            if (self.l2p_map[lb] == cold_pb) {
                // Move cold logical block onto the highest-wear free block!
                try self.cowRelocateWithTarget(lb, 0, 0, &.{}, false, true);
                self.static_wear_moves += 1;
                return;
            }
        }
    }

    fn retireBadBlock(self: *NandStore, block: u32, persist: bool) void {
        self.bbt.markRuntimeBad(block) catch {};
        self.block_usages[block] = .unusable;
        self.block_gens[block] = 0;
        if (self.driver.markBadBlockFn) |mfn| {
            mfn(self.driver.ctx, block) catch {};
        } else {
            // Attempt to clear OOB bad-block marker byte 0 on page 0.
            @memset(self.page_scratch, 0xFF);
            @memset(self.spare_scratch, 0xFF);
            self.spare_scratch[0] = 0x00;
            self.driver.programPage(block, 0, self.page_scratch, self.spare_scratch) catch {};
        }
        if (persist) {
            self.persistBbtAnchor() catch {};
        }
    }

    // =========================================================================
    // OOB / ECC / Factory Bad-Block & Persistent BBT Anchor Helpers
    // =========================================================================

    fn probeFactoryBad(self: *NandStore, block: u32) Error!bool {
        try self.driver.readPage(block, 0, self.page_scratch, self.spare_scratch);
        if (self.spare_scratch[0] != 0xFF) return true;
        try self.driver.readPage(block, self.cfg.pages_per_block - 1, self.page_scratch, self.spare_scratch);
        if (self.spare_scratch[0] != 0xFF) return true;
        return false;
    }

    fn isPageErased(self: *NandStore, block: u32, page: u32) Error!bool {
        try self.driver.readPage(block, page, self.page_scratch, self.spare_scratch);
        return types.isAllErased(self.page_scratch) and types.isAllErased(self.spare_scratch);
    }

    fn encodeSpare(
        self: *NandStore,
        spare_out: []u8,
        page_data: []const u8,
        lb: u32,
        gen: u32,
        erase_count: u32,
        page_idx: u32,
        populated: bool,
        is_commit: bool,
    ) Error!void {
        return fmt.encodeSpare(
            spare_out,
            page_data,
            self.oob_header_bytes,
            self.cfg.ecc,
            lb,
            gen,
            erase_count,
            page_idx,
            populated,
            is_commit,
        );
    }

    fn decodeSpare(self: *const NandStore, spare_in: []const u8, page_data: []const u8, page_idx: u32) ?OobMeta {
        return fmt.decodeSpare(spare_in, page_data, self.oob_header_bytes, page_idx);
    }

    fn readPageMetaOnly(self: *NandStore, block: u32, page: u32) Error!?OobMeta {
        try self.driver.readPage(block, page, self.page_scratch, self.spare_scratch);
        return self.decodeSpare(self.spare_scratch, self.page_scratch, page);
    }

    fn readAndVerifyPage(self: *NandStore, block: u32, page: u32, dst: []u8, bit_flips_out: *u32) Error!OobMeta {
        bit_flips_out.* = 0;
        try self.driver.readPage(block, page, dst, self.spare_scratch);

        if (self.cfg.ecc) |ecc| {
            if ((self.spare_scratch[1] & oob_flag_has_ecc) != 0) {
                const res = try ecc.verifyAndCorrect(dst, self.spare_scratch[self.oob_header_bytes..]);
                switch (res.status) {
                    .ok => {},
                    .corrected => {
                        bit_flips_out.* = res.bit_flips;
                        self.ecc_corrections += res.bit_flips;
                    },
                    .uncorrectable => {
                        self.ecc_failures += 1;
                        return Error.EccUncorrectable;
                    },
                }
            }
        }

        return self.decodeSpare(self.spare_scratch, dst, page) orelse Error.CorruptMetadata;
    }

    fn readAndValidateCommittedPage(self: *NandStore, block: u32, page: u32) Error!?OobMeta {
        var flips: u32 = 0;
        const meta = self.readAndVerifyPage(block, page, self.page_scratch, &flips) catch |err| {
            if (err == Error.PowerLoss) return err;
            return null;
        };
        return meta;
    }

    fn persistBbtAnchor(self: *NandStore) Error!void {
        if (self.bbt_slot_count == 0) return Error.NoFreeSpace;
        const next_idx: u8 = if (self.bbt_slot_count > 1)
            (self.bbt_active_idx + 1) % self.bbt_slot_count
        else
            0;
        const target_blk = self.bbt_slots[next_idx];
        if (target_blk == unmapped_block) return Error.NoFreeSpace;

        self.bbt_anchor_gen +%= 1;
        if (self.bbt_anchor_gen == 0) self.bbt_anchor_gen = 1;

        @memset(self.spare_scratch, 0xFF);
        try fmt.encodeAnchorPage(
            self.page_scratch,
            &self.bbt,
            self.cfg.page_size,
            self.cfg.total_blocks,
            self.cfg.pages_per_block,
            self.logical_blocks,
            self.bbt_anchor_gen,
        );

        try self.driver.eraseBlock(target_blk);
        self.total_erases += 1;
        self.erase_counts[target_blk] +|= 1;

        if (self.cfg.ecc) |ecc| {
            try ecc.encode(self.page_scratch, self.spare_scratch[self.oob_header_bytes..]);
        }
        try self.driver.programPage(target_blk, 0, self.page_scratch, self.spare_scratch);
        self.bbt_active_idx = next_idx;
    }

    fn probeBbtAnchor(self: *NandStore, block: u32) Error!?u32 {
        try self.driver.readPage(block, 0, self.page_scratch, self.spare_scratch);
        if (self.cfg.ecc) |ecc| {
            _ = ecc.verifyAndCorrect(self.page_scratch, self.spare_scratch[self.oob_header_bytes..]) catch {};
        }
        const geom = fmt.decodeAnchorPage(
            self.page_scratch,
            self.cfg.page_size,
            self.cfg.total_blocks,
            self.cfg.pages_per_block,
        ) orelse return null;
        return geom.anchor_gen;
    }

    fn loadBbtAnchor(self: *NandStore, block: u32) Error!void {
        _ = (try self.probeBbtAnchor(block)) orelse return Error.CorruptMetadata;
        const geom = fmt.decodeAnchorPage(
            self.page_scratch,
            self.cfg.page_size,
            self.cfg.total_blocks,
            self.cfg.pages_per_block,
        ) orelse return Error.CorruptMetadata;
        if (geom.logical_blocks > self.l2p_map.len) return Error.InvalidConfig;
        self.logical_blocks = geom.logical_blocks;
        self.usable_sectors = @as(u64, geom.logical_blocks) * @as(u64, self.cfg.pages_per_block);
        _ = try self.bbt.deserialize(self.page_scratch[nand_anchor_header_bytes .. nand_anchor_header_bytes + geom.bbt_len]);
    }
};

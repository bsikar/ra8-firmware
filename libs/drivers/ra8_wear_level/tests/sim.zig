//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-side realistic NOR & NAND flash physics simulators with torn-write,
//! torn-erase, bit-flip, factory bad-block, and runtime bad-block fault injection.

const std = @import("std");
const lx = @import("ra8_wear_level");
const Error = lx.Error;

pub const TornMode = enum {
    /// Power cuts cleanly right before the flash op takes effect.
    cut_before,
    /// Power cuts midway through a program op: only a prefix of bytes lands,
    /// and the boundary byte only clears a subset of its 0 bits.
    torn_prefix,
    /// Power cuts midway through a block erase: leaves indeterminate partial
    /// garbage (mix of old data, 0xFF, and cleared bits).
    torn_erase,
};

pub const NorSim = struct {
    allocator: std.mem.Allocator,
    total_blocks: u32,
    block_size: u32,
    data: []u8,
    erase_counts: []u32,

    strict_nor_physics: bool = true,
    read_count: u64 = 0,
    op_count: u64 = 0,
    power_fail_after: ?u64 = null,
    torn_mode: TornMode = .cut_before,
    torn_fraction_num: u32 = 1,
    torn_fraction_den: u32 = 2,
    power_lost: bool = false,

    fail_erase_block: ?u32 = null,
    fail_program_block: ?u32 = null,
    fail_program_once: bool = false,

    pub fn init(allocator: std.mem.Allocator, total_blocks: u32, block_size: u32) !NorSim {
        const total_bytes: usize = @as(usize, total_blocks) * @as(usize, block_size);
        const data = try allocator.alloc(u8, total_bytes);
        @memset(data, 0xFF);
        const ecs = try allocator.alloc(u32, total_blocks);
        @memset(ecs, 0);
        return .{
            .allocator = allocator,
            .total_blocks = total_blocks,
            .block_size = block_size,
            .data = data,
            .erase_counts = ecs,
        };
    }

    pub fn deinit(self: *NorSim) void {
        self.allocator.free(self.data);
        self.allocator.free(self.erase_counts);
    }

    pub fn clone(self: *const NorSim, allocator: std.mem.Allocator) !NorSim {
        const data = try allocator.dupe(u8, self.data);
        const ecs = try allocator.dupe(u32, self.erase_counts);
        return .{
            .allocator = allocator,
            .total_blocks = self.total_blocks,
            .block_size = self.block_size,
            .data = data,
            .erase_counts = ecs,
            .strict_nor_physics = self.strict_nor_physics,
        };
    }

    pub fn restoreFrom(self: *NorSim, snapshot: *const NorSim) void {
        @memcpy(self.data, snapshot.data);
        @memcpy(self.erase_counts, snapshot.erase_counts);
        self.op_count = 0;
        self.power_fail_after = null;
        self.power_lost = false;
    }

    pub fn armPowerLoss(self: *NorSim, after_ops: u64, mode: TornMode) void {
        self.op_count = 0;
        self.power_fail_after = after_ops;
        self.torn_mode = mode;
        self.power_lost = false;
    }

    pub fn clearPowerLoss(self: *NorSim) void {
        self.power_fail_after = null;
        self.power_lost = false;
    }

    pub fn flipBit(self: *NorSim, byte_offset: usize, bit: u3) void {
        self.data[byte_offset] ^= (@as(u8, 1) << bit);
    }

    pub fn driver(self: *NorSim) lx.NorDriver {
        return .{
            .ctx = self,
            .readFn = readFn,
            .programFn = programFn,
            .eraseBlockFn = eraseBlockFn,
        };
    }

    fn readFn(ctx: ?*anyopaque, byte_offset: u64, dst: []u8) Error!void {
        const self: *NorSim = @ptrCast(@alignCast(ctx.?));
        const off: usize = @intCast(byte_offset);
        if (off + dst.len > self.data.len) return Error.OutOfRange;
        self.read_count += 1;
        @memcpy(dst, self.data[off .. off + dst.len]);
    }

    fn programFn(ctx: ?*anyopaque, byte_offset: u64, src: []const u8) Error!void {
        const self: *NorSim = @ptrCast(@alignCast(ctx.?));
        if (self.power_lost) return Error.PowerLoss;
        const off: usize = @intCast(byte_offset);
        if (off + src.len > self.data.len) return Error.OutOfRange;

        const blk: u32 = @intCast(byte_offset / self.block_size);
        if (self.fail_program_block) |fb| {
            if (fb == blk) {
                if (self.fail_program_once) self.fail_program_block = null;
                return Error.DriverError;
            }
        }

        // Enforce NOR physics: bits may only transition 1 -> 0 without erase.
        if (self.strict_nor_physics) {
            for (src, 0..) |b, i| {
                const old = self.data[off + i];
                if ((old & b) != b) {
                    return Error.DriverError;
                }
            }
        }

        self.op_count += 1;
        if (self.power_fail_after) |limit| {
            if (self.op_count >= limit) {
                self.power_lost = true;
                if (self.torn_mode == .torn_prefix and src.len > 0) {
                    const partial = (src.len * self.torn_fraction_num) / self.torn_fraction_den;
                    for (src[0..partial], 0..) |b, i| {
                        self.data[off + i] &= b;
                    }
                    if (partial < src.len) {
                        // Partially clear half of the 0 bits in the boundary byte.
                        const boundary = src[partial] | 0xAA;
                        self.data[off + partial] &= boundary;
                    }
                }
                return Error.PowerLoss;
            }
        }

        for (src, 0..) |b, i| {
            self.data[off + i] &= b;
        }
    }

    fn eraseBlockFn(ctx: ?*anyopaque, block: u32) Error!void {
        const self: *NorSim = @ptrCast(@alignCast(ctx.?));
        if (self.power_lost) return Error.PowerLoss;
        if (block >= self.total_blocks) return Error.OutOfRange;

        if (self.fail_erase_block) |fb| {
            if (fb == block) return Error.DriverError;
        }

        const base: usize = @as(usize, block) * @as(usize, self.block_size);
        self.op_count += 1;
        if (self.power_fail_after) |limit| {
            if (self.op_count >= limit) {
                self.power_lost = true;
                if (self.torn_mode == .torn_erase) {
                    // Half-erased block: upper half reset to 0xFF, lower half corrupted.
                    const half = self.block_size / 2;
                    for (self.data[base .. base + half], 0..) |*b, idx| {
                        b.* ^= @as(u8, @truncate((idx * 37) ^ 0x55));
                    }
                    @memset(self.data[base + half .. base + self.block_size], 0xFF);
                }
                return Error.PowerLoss;
            }
        }

        @memset(self.data[base .. base + self.block_size], 0xFF);
        self.erase_counts[block] += 1;
    }
};

pub const NandSim = struct {
    allocator: std.mem.Allocator,
    total_blocks: u32,
    pages_per_block: u32,
    page_size: u16,
    spare_size: u16,

    data: []u8,
    spare: []u8,
    erase_counts: []u32,
    /// Tracks next allowed sequential page index per block (`0..pages_per_block`).
    next_prog_page: []u32,
    factory_bad: []bool,

    strict_sequential: bool = true,
    erased_factory_bad_violation: bool = false,
    out_of_order_violation: bool = false,

    op_count: u64 = 0,
    power_fail_after: ?u64 = null,
    torn_mode: TornMode = .cut_before,
    power_lost: bool = false,

    fail_erase_block: ?u32 = null,
    fail_program_block: ?u32 = null,
    fail_program_page: ?u32 = null,

    pub fn init(
        allocator: std.mem.Allocator,
        total_blocks: u32,
        pages_per_block: u32,
        page_size: u16,
        spare_size: u16,
    ) !NandSim {
        const total_pages: usize = @as(usize, total_blocks) * @as(usize, pages_per_block);
        const data = try allocator.alloc(u8, total_pages * page_size);
        const spare = try allocator.alloc(u8, total_pages * spare_size);
        const ecs = try allocator.alloc(u32, total_blocks);
        const next_pg = try allocator.alloc(u32, total_blocks);
        const fbad = try allocator.alloc(bool, total_blocks);

        @memset(data, 0xFF);
        @memset(spare, 0xFF);
        @memset(ecs, 0);
        @memset(next_pg, 0);
        @memset(fbad, false);

        return .{
            .allocator = allocator,
            .total_blocks = total_blocks,
            .pages_per_block = pages_per_block,
            .page_size = page_size,
            .spare_size = spare_size,
            .data = data,
            .spare = spare,
            .erase_counts = ecs,
            .next_prog_page = next_pg,
            .factory_bad = fbad,
        };
    }

    pub fn deinit(self: *NandSim) void {
        self.allocator.free(self.data);
        self.allocator.free(self.spare);
        self.allocator.free(self.erase_counts);
        self.allocator.free(self.next_prog_page);
        self.allocator.free(self.factory_bad);
    }

    pub fn clone(self: *const NandSim, allocator: std.mem.Allocator) !NandSim {
        return .{
            .allocator = allocator,
            .total_blocks = self.total_blocks,
            .pages_per_block = self.pages_per_block,
            .page_size = self.page_size,
            .spare_size = self.spare_size,
            .data = try allocator.dupe(u8, self.data),
            .spare = try allocator.dupe(u8, self.spare),
            .erase_counts = try allocator.dupe(u32, self.erase_counts),
            .next_prog_page = try allocator.dupe(u32, self.next_prog_page),
            .factory_bad = try allocator.dupe(bool, self.factory_bad),
            .strict_sequential = self.strict_sequential,
        };
    }

    pub fn restoreFrom(self: *NandSim, snap: *const NandSim) void {
        @memcpy(self.data, snap.data);
        @memcpy(self.spare, snap.spare);
        @memcpy(self.erase_counts, snap.erase_counts);
        @memcpy(self.next_prog_page, snap.next_prog_page);
        @memcpy(self.factory_bad, snap.factory_bad);
        self.op_count = 0;
        self.power_fail_after = null;
        self.power_lost = false;
        self.erased_factory_bad_violation = false;
        self.out_of_order_violation = false;
    }

    pub fn markFactoryBad(self: *NandSim, block: u32) void {
        self.factory_bad[block] = true;
        const p0_off = self.spareOffset(block, 0);
        const pl_off = self.spareOffset(block, self.pages_per_block - 1);
        self.spare[p0_off] = 0x00;
        self.spare[pl_off] = 0x00;
    }

    pub fn flipDataBit(self: *NandSim, block: u32, page: u32, byte_idx: usize, bit: u3) void {
        const off = self.dataOffset(block, page) + byte_idx;
        self.data[off] ^= (@as(u8, 1) << bit);
    }

    pub fn armPowerLoss(self: *NandSim, after_ops: u64, mode: TornMode) void {
        self.op_count = 0;
        self.power_fail_after = after_ops;
        self.torn_mode = mode;
        self.power_lost = false;
    }

    pub fn clearPowerLoss(self: *NandSim) void {
        self.power_fail_after = null;
        self.power_lost = false;
    }

    pub fn driver(self: *NandSim) lx.NandDriver {
        return .{
            .ctx = self,
            .readPageFn = readPageFn,
            .programPageFn = programPageFn,
            .eraseBlockFn = eraseBlockFn,
            .markBadBlockFn = markBadBlockFn,
        };
    }

    fn dataOffset(self: *const NandSim, block: u32, page: u32) usize {
        return (@as(usize, block) * @as(usize, self.pages_per_block) + @as(usize, page)) * @as(usize, self.page_size);
    }

    fn spareOffset(self: *const NandSim, block: u32, page: u32) usize {
        return (@as(usize, block) * @as(usize, self.pages_per_block) + @as(usize, page)) * @as(usize, self.spare_size);
    }

    fn readPageFn(ctx: ?*anyopaque, block: u32, page: u32, data_dst: []u8, spare_dst: []u8) Error!void {
        const self: *NandSim = @ptrCast(@alignCast(ctx.?));
        if (block >= self.total_blocks or page >= self.pages_per_block) return Error.OutOfRange;
        if (data_dst.len < self.page_size or spare_dst.len < self.spare_size) return Error.BufferTooSmall;
        const doff = self.dataOffset(block, page);
        const soff = self.spareOffset(block, page);
        @memcpy(data_dst[0..self.page_size], self.data[doff .. doff + self.page_size]);
        @memcpy(spare_dst[0..self.spare_size], self.spare[soff .. soff + self.spare_size]);
    }

    fn programPageFn(ctx: ?*anyopaque, block: u32, page: u32, data_src: []const u8, spare_src: []const u8) Error!void {
        const self: *NandSim = @ptrCast(@alignCast(ctx.?));
        if (self.power_lost) return Error.PowerLoss;
        if (block >= self.total_blocks or page >= self.pages_per_block) return Error.OutOfRange;
        if (data_src.len < self.page_size or spare_src.len < self.spare_size) return Error.BufferTooSmall;

        if (self.fail_program_block) |fb| {
            if (fb == block and (self.fail_program_page == null or self.fail_program_page.? == page)) {
                return Error.DriverError;
            }
        }

        if (self.strict_sequential and page < self.next_prog_page[block]) {
            self.out_of_order_violation = true;
            return Error.DriverError;
        }

        const doff = self.dataOffset(block, page);
        const soff = self.spareOffset(block, page);

        self.op_count += 1;
        if (self.power_fail_after) |limit| {
            if (self.op_count >= limit) {
                self.power_lost = true;
                if (self.torn_mode == .torn_prefix) {
                    const half = self.page_size / 2;
                    for (data_src[0..half], 0..) |b, i| {
                        self.data[doff + i] &= b;
                    }
                    // Also partially corrupt spare so torn OOB is exercised.
                    const sp_half = self.spare_size / 2;
                    for (spare_src[0..sp_half], 0..) |b, i| {
                        self.spare[soff + i] &= b;
                    }
                    self.next_prog_page[block] = page + 1;
                }
                return Error.PowerLoss;
            }
        }

        for (data_src[0..self.page_size], 0..) |b, i| {
            self.data[doff + i] &= b;
        }
        for (spare_src[0..self.spare_size], 0..) |b, i| {
            self.spare[soff + i] &= b;
        }
        self.next_prog_page[block] = page + 1;
    }

    fn eraseBlockFn(ctx: ?*anyopaque, block: u32) Error!void {
        const self: *NandSim = @ptrCast(@alignCast(ctx.?));
        if (self.power_lost) return Error.PowerLoss;
        if (block >= self.total_blocks) return Error.OutOfRange;

        if (self.factory_bad[block]) {
            self.erased_factory_bad_violation = true;
            return Error.BadBlock;
        }
        if (self.fail_erase_block) |fb| {
            if (fb == block) return Error.DriverError;
        }

        const dstart = self.dataOffset(block, 0);
        const dlen = @as(usize, self.pages_per_block) * @as(usize, self.page_size);
        const sstart = self.spareOffset(block, 0);
        const slen = @as(usize, self.pages_per_block) * @as(usize, self.spare_size);

        self.op_count += 1;
        if (self.power_fail_after) |limit| {
            if (self.op_count >= limit) {
                self.power_lost = true;
                if (self.torn_mode == .torn_erase) {
                    // Corrupt half the pages and leave others half-erased.
                    for (self.data[dstart .. dstart + dlen / 2], 0..) |*b, idx| {
                        b.* ^= @as(u8, @truncate((idx * 19) ^ 0xA5));
                    }
                    @memset(self.data[dstart + dlen / 2 .. dstart + dlen], 0xFF);
                    for (self.spare[sstart .. sstart + slen / 2]) |*b| {
                        b.* = 0x5A;
                    }
                    // Ensure bad-block marker stays 0xFF so block is recognized as torn, not factory bad.
                    self.spare[self.spareOffset(block, 0)] = 0xFF;
                    self.spare[self.spareOffset(block, self.pages_per_block - 1)] = 0xFF;
                }
                return Error.PowerLoss;
            }
        }

        @memset(self.data[dstart .. dstart + dlen], 0xFF);
        @memset(self.spare[sstart .. sstart + slen], 0xFF);
        self.erase_counts[block] += 1;
        self.next_prog_page[block] = 0;
    }

    fn markBadBlockFn(ctx: ?*anyopaque, block: u32) Error!void {
        const self: *NandSim = @ptrCast(@alignCast(ctx.?));
        if (block >= self.total_blocks) return Error.OutOfRange;
        self.spare[self.spareOffset(block, 0)] = 0x00;
        self.spare[self.spareOffset(block, self.pages_per_block - 1)] = 0x00;
    }
};

/// Deterministic test sector payload generator.
pub fn fillPattern(buf: []u8, lba: u64, generation: u32) void {
    var s: u64 = (lba *% 0x9E37_79B9_7F4A_7C15) ^ (@as(u64, generation) *% 0xBF58_476D_1CE4_E5B9) ^ 0xD1B5_4A32_D192_ED03;
    for (buf, 0..) |*b, i| {
        s = s *% 6364136223846793005 +% 1442695040888963407;
        b.* = @truncate((s >> 32) ^ i);
    }
}

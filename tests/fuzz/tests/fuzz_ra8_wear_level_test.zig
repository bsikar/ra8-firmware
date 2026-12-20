// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `ra8_wear_level` (RA8FW-1716):
//! exercises NOR block header & slot metadata decoders, NAND spare/OOB &
//! anchor page decoders, BadBlockTable deserialization, SoftwareEcc
//! verify/correct, and `NorStore` open recovery over corrupted flash blobs.

const std = @import("std");
const lx = @import("ra8_wear_level");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 8192;
const nor_blocks: u32 = 4;
const nor_block_size: u32 = 1024;
const nor_sector_size: u16 = 256;

var s_in_buf: [max_input]u8 = undefined;
var s_flash_mem: [nor_blocks * nor_block_size]u8 = undefined;

const FuzzNorFlash = struct {
    mem: []u8,

    fn driver(self: *FuzzNorFlash) lx.NorDriver {
        return .{
            .ctx = self,
            .readFn = vtRead,
            .programFn = vtWrite,
            .eraseBlockFn = vtErase,
        };
    }

    fn fromCtx(ctx: ?*anyopaque) *FuzzNorFlash {
        return @ptrCast(@alignCast(ctx.?));
    }

    fn vtRead(ctx: ?*anyopaque, offset: u64, dst: []u8) lx.Error!void {
        const self = fromCtx(ctx);
        if (offset >= self.mem.len or dst.len > self.mem.len - @as(usize, @intCast(offset))) return error.OutOfRange;
        @memcpy(dst, self.mem[@intCast(offset)..][0..dst.len]);
    }

    fn vtWrite(ctx: ?*anyopaque, offset: u64, src: []const u8) lx.Error!void {
        const self = fromCtx(ctx);
        if (offset >= self.mem.len or src.len > self.mem.len - @as(usize, @intCast(offset))) return error.OutOfRange;
        for (self.mem[@intCast(offset)..][0..src.len], src) |*b, s| b.* &= s;
    }

    fn vtErase(ctx: ?*anyopaque, block: u32) lx.Error!void {
        const self = fromCtx(ctx);
        const off = @as(usize, block) * nor_block_size;
        if (off + nor_block_size > self.mem.len) return error.OutOfRange;
        @memset(self.mem[off..][0..nor_block_size], 0xFF);
    }
};

fn fuzzMetadataDecoders(data: []const u8) void {
    const slots = lx.nor.fmt.computeSlotsPerBlock(nor_block_size, nor_sector_size);
    if (data.len >= lx.nor.fmt.block_header_bytes) {
        _ = lx.nor.fmt.decodeBlockHeader(data[0..lx.nor.fmt.block_header_bytes], nor_sector_size, slots);
    }
    if (data.len >= lx.nor.fmt.slot_meta_bytes) {
        const slot = lx.nor.fmt.decodeSlotMeta(data[0..lx.nor.fmt.slot_meta_bytes]);
        std.mem.doNotOptimizeAway(slot.logical_sector);
    }
    if (data.len >= lx.nand.fmt.oob_ext_bytes + 16) {
        _ = lx.nand.fmt.decodeSpare(data[0..lx.nand.fmt.oob_ext_bytes], data[lx.nand.fmt.oob_ext_bytes..], lx.nand.fmt.oob_ext_bytes, 0);
    }
    _ = lx.nand.fmt.decodeAnchorPage(data, 512, 16, 16);

    var bbt_storage: [16]u8 = @splat(0);
    if (lx.BadBlockTable.init(&bbt_storage, 32)) |bbt_init| {
        var bbt = bbt_init;
        _ = bbt.deserialize(data) catch {};
    } else |_| {}
}

fn fuzzEccAndStore(data: []const u8) void {
    if (data.len >= 518) {
        var sector: [512]u8 = undefined;
        var spare: [6]u8 = undefined;
        @memcpy(&sector, data[0..512]);
        @memcpy(&spare, data[512..518]);
        const hook = lx.SoftwareEcc.hook(sector.len);
        _ = hook.verifyAndCorrect(&sector, &spare) catch {};
    }

    @memset(&s_flash_mem, 0xFF);
    const n = @min(data.len, s_flash_mem.len);
    @memcpy(s_flash_mem[0..n], data[0..n]);

    var flash = FuzzNorFlash{ .mem = &s_flash_mem };
    var cache: [16]lx.SectorCacheEntry = undefined;
    var erase_counts: [nor_blocks]u32 = undefined;
    var block_meta: [nor_blocks]lx.NorBlockMeta = undefined;
    var block_usages: [nor_blocks]lx.BlockUsage = undefined;
    var bbt_buf: [8]u8 = undefined;
    var scratch: [nor_sector_size]u8 = undefined;

    var store = lx.NorStore.init(flash.driver(), .{
        .total_blocks = nor_blocks,
        .block_size = nor_block_size,
        .sector_size = nor_sector_size,
        .spare_blocks = 1,
    }, .{
        .sector_cache = &cache,
        .erase_counts = &erase_counts,
        .block_meta = &block_meta,
        .block_usages = &block_usages,
        .bbt_storage = &bbt_buf,
        .sector_scratch = &scratch,
    }) catch return;

    if (store.open()) |_| {
        var out: [nor_sector_size]u8 = undefined;
        _ = store.readSector(0, &out) catch {};
    } else |_| {}
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    fuzzMetadataDecoders(data);
    fuzzEccAndStore(data);
}

// --- tests ---

test "ra8_wear_level corpus seeds replay safely across NOR/NAND metadata, BBT, and ECC" {
    for (fuzz_corpus.ra8_wear_level) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x4C58_464C_0000_1716);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.ra8_wear_level) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: ra8_wear_level nor/nand metadata, bbt, ecc, and mount recovery" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.ra8_wear_level);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}

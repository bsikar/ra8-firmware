//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end tests for the freestanding C ABI (`src/c_abi.zig` / `inc/ra8_zig_levelx.h`)
//! covering both `ra8_lx_nor_*` and `ra8_lx_nand_*` with caller-owned arenas.

const std = @import("std");
const c_abi = @import("c_abi");
const sim = @import("sim.zig");

const CNorSimCtx = struct {
    flash: *sim.NorSim,
};

fn cNorRead(ctx: ?*anyopaque, off: u64, dst: [*]u8, len: u32) callconv(.c) i32 {
    const c: *CNorSimCtx = @ptrCast(@alignCast(ctx.?));
    const drv = c.flash.driver();
    drv.read(off, dst[0..len]) catch return @intFromEnum(c_abi.Status.driver_error);
    return 0;
}

fn cNorProg(ctx: ?*anyopaque, off: u64, src: [*]const u8, len: u32) callconv(.c) i32 {
    const c: *CNorSimCtx = @ptrCast(@alignCast(ctx.?));
    const drv = c.flash.driver();
    drv.program(off, src[0..len]) catch return @intFromEnum(c_abi.Status.driver_error);
    return 0;
}

fn cNorErase(ctx: ?*anyopaque, blk: u32) callconv(.c) i32 {
    const c: *CNorSimCtx = @ptrCast(@alignCast(ctx.?));
    const drv = c.flash.driver();
    drv.eraseBlock(blk) catch return @intFromEnum(c_abi.Status.driver_error);
    return 0;
}

const CNandSimCtx = struct {
    flash: *sim.NandSim,
};

fn cNandRead(ctx: ?*anyopaque, blk: u32, pg: u32, dst: [*]u8, dlen: u32, sp: [*]u8, slen: u32) callconv(.c) i32 {
    const c: *CNandSimCtx = @ptrCast(@alignCast(ctx.?));
    const drv = c.flash.driver();
    drv.readPage(blk, pg, dst[0..dlen], sp[0..slen]) catch return @intFromEnum(c_abi.Status.driver_error);
    return 0;
}

fn cNandProg(ctx: ?*anyopaque, blk: u32, pg: u32, src: [*]const u8, dlen: u32, sp: [*]const u8, slen: u32) callconv(.c) i32 {
    const c: *CNandSimCtx = @ptrCast(@alignCast(ctx.?));
    const drv = c.flash.driver();
    drv.programPage(blk, pg, src[0..dlen], sp[0..slen]) catch return @intFromEnum(c_abi.Status.driver_error);
    return 0;
}

fn cNandErase(ctx: ?*anyopaque, blk: u32) callconv(.c) i32 {
    const c: *CNandSimCtx = @ptrCast(@alignCast(ctx.?));
    const drv = c.flash.driver();
    drv.eraseBlock(blk) catch return @intFromEnum(c_abi.Status.driver_error);
    return 0;
}

test "C ABI NOR format, write, read, release, reopen, stats, and guard checks" {
    const alloc = std.testing.allocator;
    var flash = try sim.NorSim.init(alloc, 8, 4096);
    defer flash.deinit();

    var ctx: CNorSimCtx = .{ .flash = &flash };
    const drv: c_abi.CNorDriver = .{
        .ctx = &ctx,
        .read_fn = cNorRead,
        .program_fn = cNorProg,
        .erase_block_fn = cNorErase,
    };
    const cfg: c_abi.CNorConfig = .{
        .total_blocks = 8,
        .block_size = 4096,
        .sector_size = 512,
        .enable_software_ecc = 1,
        .verify_erased = 1,
        .spare_blocks = 1,
        .max_wear_delta = 8,
        .cache_entries = 16,
    };

    var handle: c_abi.CNorHandle = .{};
    // Null guards & undersized arena rejected cleanly.
    try std.testing.expectEqual(@intFromEnum(c_abi.Status.invalid_arg), c_abi.ra8_lx_nor_init(null, &drv, &cfg, null, 0));
    var tiny: [32]u8 = undefined;
    try std.testing.expectEqual(@intFromEnum(c_abi.Status.buffer_too_small), c_abi.ra8_lx_nor_init(&handle, &drv, &cfg, &tiny, tiny.len));

    const arena_len = c_abi.ra8_lx_nor_required_arena_bytes(&cfg);
    const arena = try alloc.alloc(u8, arena_len);
    defer alloc.free(arena);

    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nor_init(&handle, &drv, &cfg, arena.ptr, arena.len));
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nor_format(&handle));

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;
    sim.fillPattern(&wbuf, 7, 42);
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nor_write_sector(&handle, 7, &wbuf, 512));
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nor_read_sector(&handle, 7, &rbuf, 512));
    try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

    c_abi.ra8_lx_nor_close(&handle);
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nor_open(&handle));
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nor_read_sector(&handle, 7, &rbuf, 512));
    try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

    var st: c_abi.CWearStats = .{};
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nor_stats(&handle, &st));
    try std.testing.expectEqual(@as(u32, 8), st.total_blocks);
    try std.testing.expectEqual(@as(u64, 1), st.mapped_sectors);

    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nor_release_sector(&handle, 7));
    try std.testing.expectEqual(@intFromEnum(c_abi.Status.sector_not_found), c_abi.ra8_lx_nor_read_sector(&handle, 7, &rbuf, 512));
}

test "C ABI NAND format, write, read, release, reopen, and stats" {
    const alloc = std.testing.allocator;
    var flash = try sim.NandSim.init(alloc, 10, 4, 512, 28);
    defer flash.deinit();

    var ctx: CNandSimCtx = .{ .flash = &flash };
    const drv: c_abi.CNandDriver = .{
        .ctx = &ctx,
        .read_page_fn = cNandRead,
        .program_page_fn = cNandProg,
        .erase_block_fn = cNandErase,
    };
    const cfg: c_abi.CNandConfig = .{
        .total_blocks = 10,
        .pages_per_block = 4,
        .page_size = 512,
        .spare_size = 28,
        .bbt_blocks = 2,
        .spare_blocks = 2,
        .enable_software_ecc = 1,
    };

    var handle: c_abi.CNandHandle = .{};
    const arena_len = c_abi.ra8_lx_nand_required_arena_bytes(&cfg);
    const arena = try alloc.alloc(u8, arena_len);
    defer alloc.free(arena);

    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nand_init(&handle, &drv, &cfg, arena.ptr, arena.len));
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nand_format(&handle));

    var wbuf: [512]u8 = undefined;
    var rbuf: [512]u8 = undefined;
    sim.fillPattern(&wbuf, 5, 19);
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nand_write_sector(&handle, 5, &wbuf, 512));

    c_abi.ra8_lx_nand_close(&handle);
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nand_open(&handle));
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nand_read_sector(&handle, 5, &rbuf, 512));
    try std.testing.expectEqualSlices(u8, &wbuf, &rbuf);

    var st: c_abi.CWearStats = .{};
    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nand_stats(&handle, &st));
    try std.testing.expectEqual(@as(u32, 10), st.total_blocks);
    try std.testing.expectEqual(@as(u64, 24), st.usable_sectors);

    try std.testing.expectEqual(@as(i32, 0), c_abi.ra8_lx_nand_release_block(&handle, 1));
    try std.testing.expectEqual(@intFromEnum(c_abi.Status.sector_not_found), c_abi.ra8_lx_nand_read_sector(&handle, 5, &rbuf, 512));
}

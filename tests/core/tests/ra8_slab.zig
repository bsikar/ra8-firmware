// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fw_core = @import("fw_core");
const mem = @import("fw_mem");

const slab_fill_cell_a: u8 = 0xAA;
const slab_fill_cell_b: u8 = 0x55;

const t_cell_bytes: u32 = 16;
const t_cells: u32 = 8;

var pool: [t_cells * t_cell_bytes]u8 = @splat(0);

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "slab init / alloc / exhaust" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var slab: mem.Slab = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        mem.abi.ra8_slab_init(&slab, &pool, pool.len, t_cell_bytes),
    );
    var freec: u32 = 0;
    var total: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_stats(&slab, &freec, &total));
    try std.testing.expectEqual(t_cells, freec);
    try std.testing.expectEqual(t_cells, total);

    var cells: [t_cells]?*anyopaque = @splat(null);
    const base_addr = @intFromPtr(&pool);
    for (0..t_cells) |i| {
        try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_alloc(&slab, &cells[i]));
        try std.testing.expect(cells[i] != null);
        // in range and on a cell boundary
        const off = @intFromPtr(cells[i].?) - base_addr;
        try std.testing.expect(off < pool.len);
        try std.testing.expectEqual(@as(usize, 0), off % t_cell_bytes);
    }
    // all cells distinct (no overlap)
    for (0..t_cells) |i| {
        for (i + 1..t_cells) |j| {
            try std.testing.expect(cells[i] != cells[j]);
        }
    }
    // exhausted
    var extra: ?*anyopaque = null;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.no_mem), mem.abi.ra8_slab_alloc(&slab, &extra));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_stats(&slab, &freec, null));
    try std.testing.expectEqual(@as(u32, 0), freec);
}

test "slab free / reuse / refill" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var slab: mem.Slab = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        mem.abi.ra8_slab_init(&slab, &pool, pool.len, t_cell_bytes),
    );

    var a: ?*anyopaque = null;
    var b: ?*anyopaque = null;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_alloc(&slab, &a));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_alloc(&slab, &b));
    // write through the cells to confirm they are usable, distinct storage
    @memset(@as([*]u8, @ptrCast(a.?))[0..t_cell_bytes], slab_fill_cell_a);
    @memset(@as([*]u8, @ptrCast(b.?))[0..t_cell_bytes], slab_fill_cell_b);
    try std.testing.expectEqual(@as(u8, 0xAA), @as([*]const u8, @ptrCast(a.?))[0]);
    try std.testing.expectEqual(@as(u8, 0x55), @as([*]const u8, @ptrCast(b.?))[0]);

    // free one, the next alloc reuses it (LIFO freelist)
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_free(&slab, a));
    var cell_c: ?*anyopaque = null;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_alloc(&slab, &cell_c));
    try std.testing.expect(cell_c == a);

    // drain fully, then free everything: free count returns to the total
    var rest: [t_cells]?*anyopaque = @splat(null);
    var n: usize = 0;
    while (mem.abi.ra8_slab_alloc(&slab, &rest[n]) == fw_core.err.ok) {
        n += 1;
    }
    var freec: u32 = 0;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_stats(&slab, &freec, null));
    try std.testing.expectEqual(@as(u32, 0), freec);
    for (0..n) |i| {
        try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_free(&slab, rest[i]));
    }
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_free(&slab, b));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_free(&slab, cell_c));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), mem.abi.ra8_slab_stats(&slab, &freec, null));
    try std.testing.expectEqual(t_cells, freec);
}

test "slab validation" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var slab: mem.Slab = .{};
    // init guards
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.null_ptr),
        mem.abi.ra8_slab_init(null, &pool, pool.len, t_cell_bytes),
    );
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.null_ptr),
        mem.abi.ra8_slab_init(&slab, null, pool.len, t_cell_bytes),
    );
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.invalid_size),
        mem.abi.ra8_slab_init(&slab, &pool, pool.len, 2),
    );
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.invalid_size),
        mem.abi.ra8_slab_init(&slab, &pool, pool.len, 6),
    );
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.invalid_size),
        mem.abi.ra8_slab_init(&slab, &pool, 8, 16),
    );

    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        mem.abi.ra8_slab_init(&slab, &pool, pool.len, t_cell_bytes),
    );
    // alloc/free/stats null guards
    var cell: ?*anyopaque = null;
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), mem.abi.ra8_slab_alloc(null, &cell));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), mem.abi.ra8_slab_alloc(&slab, null));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), mem.abi.ra8_slab_free(null, &pool));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), mem.abi.ra8_slab_free(&slab, null));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.null_ptr), mem.abi.ra8_slab_stats(null, null, null));

    // free of a pointer below the pool, past the pool, and mid-cell
    var outside: [16]u8 = @splat(0);
    const pool_end: *anyopaque = @ptrFromInt(@intFromPtr(&pool) + pool.len);
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.invalid_arg), mem.abi.ra8_slab_free(&slab, pool_end));
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.invalid_arg), mem.abi.ra8_slab_free(&slab, &pool[1]));
    if (@intFromPtr(&outside) < @intFromPtr(&pool)) {
        try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.invalid_arg), mem.abi.ra8_slab_free(&slab, &outside));
    }
}

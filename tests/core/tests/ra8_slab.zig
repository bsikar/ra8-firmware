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

fn hostLogSink(context: ?*anyopaque, byte: u8) void {
    _ = context;
    _ = byte;
}

test "slab init / alloc / exhaust" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var slab: mem.Slab = .{};
    try std.testing.expectEqual(mem.Err.ok, slab.init(&pool, pool.len, t_cell_bytes));
    var freec: u32 = 0;
    var total: u32 = 0;
    try std.testing.expectEqual(mem.Err.ok, slab.stats(&freec, &total));
    try std.testing.expectEqual(t_cells, freec);
    try std.testing.expectEqual(t_cells, total);

    var cells: [t_cells]?*anyopaque = @splat(null);
    const base_addr = @intFromPtr(&pool);
    for (0..t_cells) |i| {
        try std.testing.expectEqual(mem.Err.ok, slab.alloc(&cells[i]));
        try std.testing.expect(cells[i] != null);
        const off = @intFromPtr(cells[i].?) - base_addr;
        try std.testing.expect(off < pool.len);
        try std.testing.expectEqual(@as(usize, 0), off % t_cell_bytes);
    }
    for (0..t_cells) |i| {
        for (i + 1..t_cells) |j| {
            try std.testing.expect(cells[i] != cells[j]);
        }
    }
    var extra: ?*anyopaque = null;
    try std.testing.expectEqual(mem.Err.no_mem, slab.alloc(&extra));
    try std.testing.expectEqual(mem.Err.ok, slab.stats(&freec, null));
    try std.testing.expectEqual(@as(u32, 0), freec);
}

test "slab free / reuse / refill" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var slab: mem.Slab = .{};
    try std.testing.expectEqual(mem.Err.ok, slab.init(&pool, pool.len, t_cell_bytes));

    var a: ?*anyopaque = null;
    var b: ?*anyopaque = null;
    try std.testing.expectEqual(mem.Err.ok, slab.alloc(&a));
    try std.testing.expectEqual(mem.Err.ok, slab.alloc(&b));
    @memset(@as([*]u8, @ptrCast(a.?))[0..t_cell_bytes], slab_fill_cell_a);
    @memset(@as([*]u8, @ptrCast(b.?))[0..t_cell_bytes], slab_fill_cell_b);
    try std.testing.expectEqual(@as(u8, 0xAA), @as([*]const u8, @ptrCast(a.?))[0]);
    try std.testing.expectEqual(@as(u8, 0x55), @as([*]const u8, @ptrCast(b.?))[0]);

    try std.testing.expectEqual(mem.Err.ok, slab.free(a.?));
    var cell_c: ?*anyopaque = null;
    try std.testing.expectEqual(mem.Err.ok, slab.alloc(&cell_c));
    try std.testing.expect(cell_c == a);

    var rest: [t_cells]?*anyopaque = @splat(null);
    var n: usize = 0;
    while (slab.alloc(&rest[n]) == .ok) {
        n += 1;
    }
    var freec: u32 = 0;
    try std.testing.expectEqual(mem.Err.ok, slab.stats(&freec, null));
    try std.testing.expectEqual(@as(u32, 0), freec);
    for (0..n) |i| {
        try std.testing.expectEqual(mem.Err.ok, slab.free(rest[i].?));
    }
    try std.testing.expectEqual(mem.Err.ok, slab.free(b.?));
    try std.testing.expectEqual(mem.Err.ok, slab.free(cell_c.?));
    try std.testing.expectEqual(mem.Err.ok, slab.stats(&freec, null));
    try std.testing.expectEqual(t_cells, freec);
}

test "slab validation" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var slab: mem.Slab = .{};
    try std.testing.expectEqual(mem.Err.invalid_size, slab.init(&pool, pool.len, 2));
    try std.testing.expectEqual(mem.Err.invalid_size, slab.init(&pool, pool.len, 6));
    try std.testing.expectEqual(mem.Err.invalid_size, slab.init(&pool, 8, 16));

    try std.testing.expectEqual(mem.Err.ok, slab.init(&pool, pool.len, t_cell_bytes));

    var outside: [16]u8 = @splat(0);
    const pool_end: *anyopaque = @ptrFromInt(@intFromPtr(&pool) + pool.len);
    try std.testing.expectEqual(mem.Err.invalid_arg, slab.free(pool_end));
    try std.testing.expectEqual(mem.Err.invalid_arg, slab.free(&pool[1]));
    if (@intFromPtr(&outside) < @intFromPtr(&pool)) {
        try std.testing.expectEqual(mem.Err.invalid_arg, slab.free(&outside));
    }
}

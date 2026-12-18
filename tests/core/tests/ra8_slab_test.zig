// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_slab.c`.

const std = @import("std");
const c = @import("core_if_test_compat");
const mem = @import("fw_mem");

const k_slab_fill_cell_a: u8 = 0xAA;
const k_slab_fill_cell_b: u8 = 0x55;

const k_t_cell_bytes: u32 = 16;
const k_t_cells: u32 = 8;

var s_pool: [k_t_cells * k_t_cell_bytes]u8 = @splat(0);

fn internalHostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "slab init / alloc / exhaust" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var slab: mem.Slab = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        mem.abi.ra8_slab_init(&slab, &s_pool, s_pool.len, k_t_cell_bytes),
    );
    var freec: u32 = 0;
    var total: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_stats(&slab, &freec, &total));
    try std.testing.expectEqual(k_t_cells, freec);
    try std.testing.expectEqual(k_t_cells, total);

    var cells: [k_t_cells]?*anyopaque = @splat(null);
    const base_addr = @intFromPtr(&s_pool);
    for (0..k_t_cells) |i| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_alloc(&slab, &cells[i]));
        try std.testing.expect(cells[i] != null);
        // in range and on a cell boundary
        const off = @intFromPtr(cells[i].?) - base_addr;
        try std.testing.expect(off < s_pool.len);
        try std.testing.expectEqual(@as(usize, 0), off % k_t_cell_bytes);
    }
    // all cells distinct (no overlap)
    for (0..k_t_cells) |i| {
        for (i + 1..k_t_cells) |j| {
            try std.testing.expect(cells[i] != cells[j]);
        }
    }
    // exhausted
    var extra: ?*anyopaque = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), mem.abi.ra8_slab_alloc(&slab, &extra));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_stats(&slab, &freec, null));
    try std.testing.expectEqual(@as(u32, 0), freec);
}

test "slab free / reuse / refill" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var slab: mem.Slab = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        mem.abi.ra8_slab_init(&slab, &s_pool, s_pool.len, k_t_cell_bytes),
    );

    var a: ?*anyopaque = null;
    var b: ?*anyopaque = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_alloc(&slab, &a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_alloc(&slab, &b));
    // write through the cells to confirm they are usable, distinct storage
    @memset(@as([*]u8, @ptrCast(a.?))[0..k_t_cell_bytes], k_slab_fill_cell_a);
    @memset(@as([*]u8, @ptrCast(b.?))[0..k_t_cell_bytes], k_slab_fill_cell_b);
    try std.testing.expectEqual(@as(u8, 0xAA), @as([*]const u8, @ptrCast(a.?))[0]);
    try std.testing.expectEqual(@as(u8, 0x55), @as([*]const u8, @ptrCast(b.?))[0]);

    // free one, the next alloc reuses it (LIFO freelist)
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_free(&slab, a));
    var cell_c: ?*anyopaque = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_alloc(&slab, &cell_c));
    try std.testing.expect(cell_c == a);

    // drain fully, then free everything: free count returns to the total
    var rest: [k_t_cells]?*anyopaque = @splat(null);
    var n: usize = 0;
    while (mem.abi.ra8_slab_alloc(&slab, &rest[n]) == c.k_ra8_ok) {
        n += 1;
    }
    var freec: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_stats(&slab, &freec, null));
    try std.testing.expectEqual(@as(u32, 0), freec);
    for (0..n) |i| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_free(&slab, rest[i]));
    }
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_free(&slab, b));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_free(&slab, cell_c));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), mem.abi.ra8_slab_stats(&slab, &freec, null));
    try std.testing.expectEqual(k_t_cells, freec);
}

test "slab validation" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var slab: mem.Slab = .{};
    // init guards
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        mem.abi.ra8_slab_init(null, &s_pool, s_pool.len, k_t_cell_bytes),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_null_ptr),
        mem.abi.ra8_slab_init(&slab, null, s_pool.len, k_t_cell_bytes),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_size),
        mem.abi.ra8_slab_init(&slab, &s_pool, s_pool.len, 2),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_size),
        mem.abi.ra8_slab_init(&slab, &s_pool, s_pool.len, 6),
    );
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_err_invalid_size),
        mem.abi.ra8_slab_init(&slab, &s_pool, 8, 16),
    );

    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        mem.abi.ra8_slab_init(&slab, &s_pool, s_pool.len, k_t_cell_bytes),
    );
    // alloc/free/stats null guards
    var cell: ?*anyopaque = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), mem.abi.ra8_slab_alloc(null, &cell));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), mem.abi.ra8_slab_alloc(&slab, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), mem.abi.ra8_slab_free(null, &s_pool));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), mem.abi.ra8_slab_free(&slab, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), mem.abi.ra8_slab_stats(null, null, null));

    // free of a pointer below the pool, past the pool, and mid-cell
    var outside: [16]u8 = @splat(0);
    const pool_end: *anyopaque = @ptrFromInt(@intFromPtr(&s_pool) + s_pool.len);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), mem.abi.ra8_slab_free(&slab, pool_end));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), mem.abi.ra8_slab_free(&slab, &s_pool[1]));
    if (@intFromPtr(&outside) < @intFromPtr(&s_pool)) {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), mem.abi.ra8_slab_free(&slab, &outside));
    }
}

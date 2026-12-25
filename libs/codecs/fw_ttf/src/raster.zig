//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap scanline rasterizers driven by directed edges:
//! - 8-bit antialiased analytical trapezoidal area-coverage rasterizer
//!   (non-zero winding rule, exact sub-pixel area integration).
//! - 1-bit monochrome midpoint-crossing scanline rasterizer supporting both
//!   MSB-first (matching `fw_gfx`) and LSB-first packed bit order.

const std = @import("std");
const r = @import("reader.zig");
const fl = @import("flatten.zig");
const sc = @import("scratch.zig");

pub const Error = r.Error;
pub const Edge = fl.Edge;
pub const Scratch = sc.Scratch;

/// Bit packing order for 1-bit monochrome bitmaps.
pub const BitOrder = enum {
    /// Pixel 0 in bit 7 (`0x80`), matching `fw_gfx` bitmap fonts.
    msb_first,
    /// Pixel 0 in bit 0 (`0x01`).
    lsb_first,
};

const ActiveEdge = struct {
    x0: f32,
    y0: f32,
    y1: f32,
    dx_dy: f32,
    dir: f32,
};

const Crossing = struct {
    x: f32,
    dir: i8,
};

/// Rasterize directed edges into an 8-bit antialiased coverage bitmap
/// (`0` = background, `255` = fully covered) using exact analytical scanline
/// area integration and the non-zero winding rule.
///
/// `edges` is sorted in-place by `y0`. All working arrays live on `scratch`
/// back memory and are released before returning.
pub fn rasterizeGray8(
    edges: []Edge,
    out: []u8,
    width: u32,
    height: u32,
    stride: usize,
    scratch: *Scratch,
) Error!void {
    const w: usize = width;
    const h: usize = height;
    if (w == 0 or h == 0) return;
    if (stride < w) return error.InvalidBitmap;
    const needed_bytes = std.math.add(usize, std.math.mul(usize, h - 1, stride) catch return error.InvalidBitmap, w) catch return error.InvalidBitmap;
    if (out.len < needed_bytes) return error.InvalidBitmap;

    const valid_edges = filterFiniteEdges(edges);
    if (valid_edges.len == 0) {
        var row: usize = 0;
        while (row < h) : (row += 1) {
            @memset(out[row * stride .. row * stride + w], 0);
        }
        return;
    }

    sortEdgesByY0(valid_edges);

    const back_mark = scratch.saveBack();
    defer scratch.restoreBack(back_mark);

    const w_plus_1 = std.math.add(usize, w, 1) catch return error.InvalidBitmap;
    const scanline = try scratch.allocBack(f32, w);
    const scanline_fill = try scratch.allocBack(f32, w_plus_1);
    const active = try scratch.allocBack(ActiveEdge, valid_edges.len);

    var active_len: usize = 0;
    var next_edge: usize = 0;
    const w_f: f32 = @floatFromInt(w);

    var y: usize = 0;
    while (y < h) : (y += 1) {
        const y_top: f32 = @floatFromInt(y);
        const y_bot: f32 = y_top + 1.0;

        // 1. Prune active edges that finished at or above `y_top`.
        var dst: usize = 0;
        for (active[0..active_len]) |ae| {
            if (ae.y1 > y_top) {
                active[dst] = ae;
                dst += 1;
            }
        }
        active_len = dst;

        // 2. Admit newly starting edges with `y0 < y_bot`.
        while (next_edge < valid_edges.len and valid_edges[next_edge].y0 < y_bot) : (next_edge += 1) {
            const e = valid_edges[next_edge];
            if (e.y1 <= y_top) continue;
            const dy = e.y1 - e.y0;
            if (dy <= 0.0 or !std.math.isFinite(dy)) continue;
            const dx_dy = (e.x1 - e.x0) / dy;
            if (!std.math.isFinite(dx_dy)) continue;
            active[active_len] = .{
                .x0 = e.x0,
                .y0 = e.y0,
                .y1 = e.y1,
                .dx_dy = dx_dy,
                .dir = @floatFromInt(e.dir),
            };
            active_len += 1;
        }

        @memset(scanline, 0.0);
        @memset(scanline_fill, 0.0);

        // 3. Integrate exact signed trapezoidal coverage for every active edge.
        for (active[0..active_len]) |ae| {
            const sy0 = @max(ae.y0, y_top);
            const sy1 = @min(ae.y1, y_bot);
            const dy_seg = sy1 - sy0;
            if (dy_seg <= 0.0) continue;

            const sx0 = ae.x0 + (sy0 - ae.y0) * ae.dx_dy;
            const sx1 = ae.x0 + (sy1 - ae.y0) * ae.dx_dy;
            accumulateEdgeCoverage(scanline, scanline_fill, w, w_f, sx0, sx1, dy_seg, ae.dir);
        }

        // 4. Prefix-sum winding coverage into 8-bit antialiased output row.
        const row_out = out[y * stride .. y * stride + w];
        var sum: f32 = 0.0;
        for (0..w) |x| {
            sum += scanline_fill[x];
            const cov = @abs(sum + scanline[x]);
            const clamped = if (std.math.isFinite(cov)) @min(cov, 1.0) else 0.0;
            const q: i32 = @intFromFloat(clamped * 255.0 + 0.5);
            row_out[x] = @intCast(std.math.clamp(q, 0, 255));
        }
    }
}

fn accumulateEdgeCoverage(
    scanline: []f32,
    scanline_fill: []f32,
    w: usize,
    w_f: f32,
    sx0: f32,
    sx1: f32,
    dy_seg: f32,
    dir: f32,
) void {
    if (!std.math.isFinite(sx0) or !std.math.isFinite(sx1) or !std.math.isFinite(dy_seg)) return;
    const x_left = @min(sx0, sx1);
    const x_right = @max(sx0, sx1);

    if (x_right <= 0.0) {
        scanline_fill[0] += dir * dy_seg;
        return;
    }
    if (x_left >= w_f) return;

    const dx_span = x_right - x_left;
    const x_l_floor = @floor(x_left);
    const x_r_floor = @floor(x_right);

    if (dx_span < 1e-6 or x_l_floor == x_r_floor) {
        const x_mid = 0.5 * (x_left + x_right);
        if (!std.math.isFinite(x_mid)) return;
        if (x_mid < 0.0) {
            scanline_fill[0] += dir * dy_seg;
        } else if (x_mid < w_f) {
            const ux: usize = @intFromFloat(@floor(x_mid));
            if (ux < w) {
                const frac = std.math.clamp(@as(f32, @floatFromInt(ux + 1)) - x_mid, 0.0, 1.0);
                scanline[ux] += dir * dy_seg * frac;
                scanline_fill[ux + 1] += dir * dy_seg;
            }
        }
        return;
    }

    const dy_dx = dy_seg / dx_span;
    var cur_x = x_left;

    // Portion of segment strictly to the left of x = 0 adds full winding at x = 0.
    if (cur_x < 0.0) {
        const dy_left = (0.0 - cur_x) * dy_dx;
        scanline_fill[0] += dir * dy_left;
        cur_x = 0.0;
    }

    const end_x = @min(x_right, w_f);
    var ix: usize = @intFromFloat(@floor(cur_x));
    while (cur_x < end_x and ix < w) : (ix += 1) {
        const cell_right: f32 = @floatFromInt(ix + 1);
        const next_x = @min(end_x, cell_right);
        const seg_dx = next_x - cur_x;
        if (seg_dx > 0.0) {
            const dy_cell = seg_dx * dy_dx;
            const x_mid = 0.5 * (cur_x + next_x);
            const frac = std.math.clamp(cell_right - x_mid, 0.0, 1.0);
            scanline[ix] += dir * dy_cell * frac;
            scanline_fill[ix + 1] += dir * dy_cell;
        }
        cur_x = next_x;
    }
}

/// Rasterize directed edges into a packed 1-bit monochrome bitmap using exact
/// pixel-center (`x + 0.5, y + 0.5`) non-zero winding scanline crossings.
///
/// Requires `stride_bytes >= (width + 7) / 8` and `out.len >= height * stride_bytes`.
pub fn rasterizeMono1(
    edges: []Edge,
    out: []u8,
    width: u32,
    height: u32,
    stride_bytes: usize,
    bit_order: BitOrder,
    scratch: *Scratch,
) Error!void {
    const w: usize = width;
    const h: usize = height;
    if (w == 0 or h == 0) return;
    const row_bytes = ((w - 1) >> 3) + 1;
    if (stride_bytes < row_bytes) return error.InvalidBitmap;
    const needed = std.math.add(usize, std.math.mul(usize, h - 1, stride_bytes) catch return error.InvalidBitmap, row_bytes) catch return error.InvalidBitmap;
    if (out.len < needed) return error.InvalidBitmap;

    var row: usize = 0;
    while (row < h) : (row += 1) {
        @memset(out[row * stride_bytes .. row * stride_bytes + row_bytes], 0);
    }
    const valid_edges = filterFiniteEdges(edges);
    if (valid_edges.len == 0) return;

    sortEdgesByY0(valid_edges);

    const back_mark = scratch.saveBack();
    defer scratch.restoreBack(back_mark);

    const active = try scratch.allocBack(ActiveEdge, valid_edges.len);
    const crossings = try scratch.allocBack(Crossing, valid_edges.len);

    var active_len: usize = 0;
    var next_edge: usize = 0;

    var y: usize = 0;
    while (y < h) : (y += 1) {
        const y_sample: f32 = @as(f32, @floatFromInt(y)) + 0.5;

        var dst: usize = 0;
        for (active[0..active_len]) |ae| {
            if (ae.y1 > y_sample) {
                active[dst] = ae;
                dst += 1;
            }
        }
        active_len = dst;

        while (next_edge < valid_edges.len and valid_edges[next_edge].y0 <= y_sample) : (next_edge += 1) {
            const e = valid_edges[next_edge];
            if (e.y1 <= y_sample) continue;
            const dy = e.y1 - e.y0;
            if (dy <= 0.0 or !std.math.isFinite(dy)) continue;
            const dx_dy = (e.x1 - e.x0) / dy;
            if (!std.math.isFinite(dx_dy)) continue;
            active[active_len] = .{
                .x0 = e.x0,
                .y0 = e.y0,
                .y1 = e.y1,
                .dx_dy = dx_dy,
                .dir = @floatFromInt(e.dir),
            };
            active_len += 1;
        }

        if (active_len == 0) continue;

        var c_len: usize = 0;
        for (active[0..active_len]) |ae| {
            // Half-open [y0, y1) avoids double-counting shared vertices.
            if (ae.y0 <= y_sample and ae.y1 > y_sample) {
                const x_hit = ae.x0 + (y_sample - ae.y0) * ae.dx_dy;
                if (!std.math.isFinite(x_hit)) continue;
                crossings[c_len] = .{
                    .x = x_hit,
                    .dir = if (ae.dir > 0.0) 1 else -1,
                };
                c_len += 1;
            }
        }
        if (c_len == 0) continue;

        sortCrossingsByX(crossings[0..c_len]);

        const row_buf = out[y * stride_bytes .. y * stride_bytes + row_bytes];
        var winding: i32 = 0;
        var c_idx: usize = 0;

        for (0..w) |x| {
            const x_sample: f32 = @as(f32, @floatFromInt(x)) + 0.5;
            while (c_idx < c_len and crossings[c_idx].x <= x_sample) : (c_idx += 1) {
                winding += crossings[c_idx].dir;
            }
            if (winding != 0) {
                const byte_idx = x >> 3;
                const bit: u3 = @intCast(x & 7);
                const mask: u8 = switch (bit_order) {
                    .msb_first => @as(u8, 0x80) >> bit,
                    .lsb_first => @as(u8, 0x01) << bit,
                };
                row_buf[byte_idx] |= mask;
            }
        }
    }
}

fn filterFiniteEdges(edges: []Edge) []Edge {
    var out_len: usize = 0;
    for (edges) |e| {
        if (!std.math.isFinite(e.x0) or !std.math.isFinite(e.y0) or !std.math.isFinite(e.x1) or !std.math.isFinite(e.y1)) continue;
        if (e.y1 <= e.y0) continue;
        edges[out_len] = e;
        out_len += 1;
    }
    return edges[0..out_len];
}

fn edgeLess(_: void, a: Edge, b: Edge) bool {
    return a.y0 < b.y0;
}

fn crossingLess(_: void, a: Crossing, b: Crossing) bool {
    return a.x < b.x;
}

fn sortEdgesByY0(edges: []Edge) void {
    std.sort.heap(Edge, edges, {}, edgeLess);
}

fn sortCrossingsByX(crossings: []Crossing) void {
    std.sort.heap(Crossing, crossings, {}, crossingLess);
}

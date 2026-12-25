//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Adaptive iterative quadratic Bezier flattening and contour-to-directed-edge
//! conversion in bitmap pixel space (zero heap allocation, bounded stack).

const std = @import("std");
const r = @import("reader.zig");
const glyf = @import("glyf.zig");
const sc = @import("scratch.zig");

pub const Error = r.Error;
pub const Scratch = sc.Scratch;
pub const Vertex = glyf.Vertex;

/// Maximum adaptive subdivision depth per quadratic curve (2^16 segments max).
const max_subdiv_depth: u8 = 16;

/// Default flatness tolerance in pixels for quadratic Bezier flattening.
pub const default_flatness: f32 = 0.20;

/// Directed scanline edge with `y0 < y1` in bitmap coordinates (`y` downward).
pub const Edge = struct {
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    /// `+1` if the contour traversed downward (increasing screen Y), `-1` upward.
    dir: i8,
};

const QuadTask = struct {
    x0: f32,
    y0: f32,
    cx: f32,
    cy: f32,
    x2: f32,
    y2: f32,
    depth: u8,
};

/// Scale font-space outline vertices into bitmap coordinates and flatten all
/// quadratic Bezier curves into directed edges (`y0 < y1`) on `scratch` front.
pub fn flattenVertices(
    vertices: []const Vertex,
    scale_x: f32,
    scale_y: f32,
    shift_x: f32,
    shift_y: f32,
    origin_x: f32,
    origin_y: f32,
    flatness: f32,
    scratch: *Scratch,
) Error![]Edge {
    var edges = try Scratch.FrontList(Edge).init(scratch);
    const tol = if (flatness > 0.01) flatness else 0.01;
    // Maximum chord deviation of a quadratic Bezier is 0.5 * ||0.5*(P0+P2) - P1||.
    const flat_limit_sq = 4.0 * tol * tol;

    var has_contour = false;
    var start_x: f32 = 0.0;
    var start_y: f32 = 0.0;
    var cur_x: f32 = 0.0;
    var cur_y: f32 = 0.0;

    for (vertices) |v| {
        const px = v.x * scale_x + shift_x - origin_x;
        const py = -v.y * scale_y + shift_y - origin_y;

        switch (v.kind) {
            .move_to => {
                if (has_contour) {
                    try emitEdge(&edges, cur_x, cur_y, start_x, start_y);
                }
                start_x = px;
                start_y = py;
                cur_x = px;
                cur_y = py;
                has_contour = true;
            },
            .line_to => {
                if (!has_contour) {
                    start_x = px;
                    start_y = py;
                    has_contour = true;
                } else {
                    try emitEdge(&edges, cur_x, cur_y, px, py);
                }
                cur_x = px;
                cur_y = py;
            },
            .quad_to => {
                if (!has_contour) {
                    start_x = px;
                    start_y = py;
                    cur_x = px;
                    cur_y = py;
                    has_contour = true;
                } else {
                    const pcx = v.cx * scale_x + shift_x - origin_x;
                    const pcy = -v.cy * scale_y + shift_y - origin_y;
                    try flattenQuad(&edges, cur_x, cur_y, pcx, pcy, px, py, flat_limit_sq);
                    cur_x = px;
                    cur_y = py;
                }
            },
        }
    }

    if (has_contour) {
        try emitEdge(&edges, cur_x, cur_y, start_x, start_y);
    }

    return edges.items();
}

/// Flatten a single quadratic Bezier `(x0, y0) -> (cx, cy) -> (x2, y2)` into
/// directed line edges using an explicit bounded stack.
pub fn flattenQuad(
    edges: *Scratch.FrontList(Edge),
    x0: f32,
    y0: f32,
    cx: f32,
    cy: f32,
    x2: f32,
    y2: f32,
    flat_limit_sq: f32,
) Error!void {
    var stack: [max_subdiv_depth + 2]QuadTask = undefined;
    var sp: usize = 1;
    stack[0] = .{
        .x0 = x0,
        .y0 = y0,
        .cx = cx,
        .cy = cy,
        .x2 = x2,
        .y2 = y2,
        .depth = 0,
    };

    while (sp > 0) {
        sp -= 1;
        const q = stack[sp];

        const dx = 0.5 * (q.x0 + q.x2) - q.cx;
        const dy = 0.5 * (q.y0 + q.y2) - q.cy;
        const dist_sq = dx * dx + dy * dy;
        if (!std.math.isFinite(dist_sq)) continue;

        if (dist_sq <= flat_limit_sq or q.depth >= max_subdiv_depth) {
            try emitEdge(edges, q.x0, q.y0, q.x2, q.y2);
            continue;
        }

        const x01 = 0.5 * (q.x0 + q.cx);
        const y01 = 0.5 * (q.y0 + q.cy);
        const x12 = 0.5 * (q.cx + q.x2);
        const y12 = 0.5 * (q.cy + q.y2);
        const xm = 0.5 * (x01 + x12);
        const ym = 0.5 * (y01 + y12);
        const next_depth = q.depth + 1;

        // Push right half first so left half is processed first (preserves order).
        stack[sp] = .{
            .x0 = xm,
            .y0 = ym,
            .cx = x12,
            .cy = y12,
            .x2 = q.x2,
            .y2 = q.y2,
            .depth = next_depth,
        };
        sp += 1;
        stack[sp] = .{
            .x0 = q.x0,
            .y0 = q.y0,
            .cx = x01,
            .cy = y01,
            .x2 = xm,
            .y2 = ym,
            .depth = next_depth,
        };
        sp += 1;
    }
}

inline fn emitEdge(
    edges: *Scratch.FrontList(Edge),
    ax: f32,
    ay: f32,
    bx: f32,
    by: f32,
) Error!void {
    if (!std.math.isFinite(ax) or !std.math.isFinite(ay) or
        !std.math.isFinite(bx) or !std.math.isFinite(by)) return;
    if (ay == by) return;
    if (ay < by) {
        try edges.append(.{ .x0 = ax, .y0 = ay, .x1 = bx, .y1 = by, .dir = 1 });
    } else {
        try edges.append(.{ .x0 = bx, .y0 = by, .x1 = ax, .y1 = ay, .dir = -1 });
    }
}

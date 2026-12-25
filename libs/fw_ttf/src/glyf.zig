//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TrueType `glyf` outline decoder supporting both simple glyphs (flags, repeat
//! counts, delta coordinates, implicit on-curve midpoint synthesis) and
//! recursive compound glyphs (2x2 F2Dot14 affine transforms, scaled/unscaled
//! offsets, and anchor point matching), using only caller-supplied `Scratch`.

const std = @import("std");
const r = @import("reader.zig");
const sfnt = @import("sfnt.zig");
const sc = @import("scratch.zig");

pub const Error = r.Error;
pub const Reader = r.Reader;
const Cursor = r.Cursor;
pub const Scratch = sc.Scratch;

/// Maximum compound glyph recursion depth.
pub const max_compound_depth: u8 = 16;

/// Maximum components processed in one compound glyph (DoS guard).
pub const max_compound_components: usize = 256;

/// Maximum raw points accepted in one simple glyph (DoS guard).
pub const max_simple_points: usize = 32768;

/// Maximum raw points recorded for compound point-matching anchors.
const max_anchor_points: usize = 4096;

/// Outline vertex primitive in font coordinates (`y` upward).
pub const VertexKind = enum(u8) {
    move_to,
    line_to,
    quad_to,
};

/// Single TrueType outline vertex.
pub const Vertex = struct {
    kind: VertexKind,
    x: f32,
    y: f32,
    cx: f32 = 0.0,
    cy: f32 = 0.0,
};

/// 2D affine transform applied during compound glyph expansion:
/// `x' = a * x + c * y + dx`
/// `y' = b * x + d * y + dy`
pub const Transform = struct {
    a: f32 = 1.0,
    b: f32 = 0.0,
    c: f32 = 0.0,
    d: f32 = 1.0,
    dx: f32 = 0.0,
    dy: f32 = 0.0,

    pub const identity: Transform = .{};

    pub inline fn applyX(self: Transform, x: f32, y: f32) f32 {
        return self.a * x + self.c * y + self.dx;
    }

    pub inline fn applyY(self: Transform, x: f32, y: f32) f32 {
        return self.b * x + self.d * y + self.dy;
    }

    /// Compose `parent(child(p))`.
    pub fn concat(parent: Transform, child: Transform) Transform {
        return .{
            .a = parent.a * child.a + parent.c * child.b,
            .b = parent.b * child.a + parent.d * child.b,
            .c = parent.a * child.c + parent.c * child.d,
            .d = parent.b * child.c + parent.d * child.d,
            .dx = parent.a * child.dx + parent.c * child.dy + parent.dx,
            .dy = parent.b * child.dx + parent.d * child.dy + parent.dy,
        };
    }
};

const RawPoint = struct {
    x: f32,
    y: f32,
};

const RawPointBuf = struct {
    items: []RawPoint,
    len: usize = 0,

    fn append(self: *RawPointBuf, x: f32, y: f32) Error!void {
        if (self.len >= self.items.len) return error.ScratchExhausted;
        self.items[self.len] = .{ .x = x, .y = y };
        self.len += 1;
    }
};

// Simple glyph point flag bits.
const flag_on_curve: u8 = 0x01;
const flag_x_short: u8 = 0x02;
const flag_y_short: u8 = 0x04;
const flag_repeat: u8 = 0x08;
const flag_x_same_or_pos: u8 = 0x10;
const flag_y_same_or_pos: u8 = 0x20;

// Compound glyph component flag bits.
const comp_args_are_words: u16 = 0x0001;
const comp_args_are_xy: u16 = 0x0002;
const comp_have_scale: u16 = 0x0008;
const comp_more_components: u16 = 0x0020;
const comp_have_xy_scale: u16 = 0x0040;
const comp_have_two_by_two: u16 = 0x0080;
const comp_scaled_offset: u16 = 0x0800;
const comp_unscaled_offset: u16 = 0x1000;

/// Read the font-unit bounding box from a glyph's `glyf` header without
/// decoding its contours. Returns `null` for empty glyphs (e.g. space).
pub fn glyphBox(
    glyf_bytes: []const u8,
    loca_bytes: []const u8,
    index_to_loc_format: i16,
    num_glyphs: u16,
    glyph_id: u16,
) Error!?sfnt.BBox {
    const range = try sfnt.glyphByteRange(loca_bytes, glyf_bytes.len, index_to_loc_format, num_glyphs, glyph_id);
    if (range.isEmpty()) return null;
    if (range.end - range.start < 10) return error.InvalidGlyph;
    const rd = Reader.init(glyf_bytes[range.start..range.end]);
    return .{
        .x0 = try rd.i16At(2),
        .y0 = try rd.i16At(4),
        .x1 = try rd.i16At(6),
        .y1 = try rd.i16At(8),
    };
}

/// Decode a glyph's simple or compound outline into vertices allocated from
/// the front of `scratch`. All temporary buffers use `scratch` back memory and
/// are released before returning.
pub fn decodeOutline(
    glyf_bytes: []const u8,
    loca_bytes: []const u8,
    index_to_loc_format: i16,
    num_glyphs: u16,
    glyph_id: u16,
    scratch: *Scratch,
) Error![]const Vertex {
    var verts = try Scratch.FrontList(Vertex).init(scratch);
    var component_budget: usize = 1024;
    try decodeGlyphInto(
        glyf_bytes,
        loca_bytes,
        index_to_loc_format,
        num_glyphs,
        glyph_id,
        0,
        Transform.identity,
        &verts,
        scratch,
        null,
        &component_budget,
    );
    return verts.constItems();
}

fn decodeGlyphInto(
    glyf_bytes: []const u8,
    loca_bytes: []const u8,
    index_to_loc_format: i16,
    num_glyphs: u16,
    glyph_id: u16,
    depth: u8,
    xform: Transform,
    verts: *Scratch.FrontList(Vertex),
    scratch: *Scratch,
    raw_pts: ?*RawPointBuf,
    component_budget: *usize,
) Error!void {
    if (depth > max_compound_depth) return error.CompoundDepthExceeded;

    const range = try sfnt.glyphByteRange(loca_bytes, glyf_bytes.len, index_to_loc_format, num_glyphs, glyph_id);
    if (range.isEmpty()) return;
    if (range.end - range.start < 10) return error.InvalidGlyph;

    const gdata = glyf_bytes[range.start..range.end];
    const rd = Reader.init(gdata);
    const num_contours = try rd.i16At(0);

    if (num_contours > 0) {
        try decodeSimpleGlyph(gdata, @intCast(num_contours), xform, verts, scratch, raw_pts);
    } else if (num_contours < 0) {
        try decodeCompoundGlyph(
            glyf_bytes,
            loca_bytes,
            index_to_loc_format,
            num_glyphs,
            gdata,
            depth,
            xform,
            verts,
            scratch,
            raw_pts,
            component_budget,
        );
    }
}

fn decodeSimpleGlyph(
    gdata: []const u8,
    num_contours: usize,
    xform: Transform,
    verts: *Scratch.FrontList(Vertex),
    scratch: *Scratch,
    raw_pts: ?*RawPointBuf,
) Error!void {
    const rd = Reader.init(gdata);
    const end_pts_bytes = std.math.mul(usize, num_contours, 2) catch return error.InvalidOutline;
    const instr_len_off = std.math.add(usize, 10, end_pts_bytes) catch return error.InvalidOutline;
    if (instr_len_off + 2 > gdata.len) return error.UnexpectedEof;

    var prev_end: u16 = 0;
    var c: usize = 0;
    while (c < num_contours) : (c += 1) {
        const ep = try rd.u16At(10 + c * 2);
        if (c > 0 and ep <= prev_end) return error.InvalidOutline;
        prev_end = ep;
    }
    const total_points: usize = @as(usize, prev_end) + 1;
    if (total_points > max_simple_points) return error.InvalidOutline;

    const instr_len: usize = try rd.u16At(instr_len_off);
    const data_start = std.math.add(usize, instr_len_off + 2, instr_len) catch return error.UnexpectedEof;
    if (data_start > gdata.len) return error.UnexpectedEof;

    var cur = Cursor.init(gdata[data_start..]);

    const back_mark = scratch.saveBack();
    defer scratch.restoreBack(back_mark);

    const flags = try scratch.allocBack(u8, total_points);
    const xs = try scratch.allocBack(i32, total_points);
    const ys = try scratch.allocBack(i32, total_points);

    // 1. Decode point flags with repeat expansion.
    var p: usize = 0;
    while (p < total_points) {
        const flag = try cur.readU8();
        flags[p] = flag;
        p += 1;
        if ((flag & flag_repeat) != 0) {
            const rep = try cur.readU8();
            if (p + rep > total_points) return error.InvalidOutline;
            @memset(flags[p .. p + rep], flag);
            p += rep;
        }
    }

    // 2. Delta-decode X coordinates.
    var acc_x: i32 = 0;
    for (flags, 0..) |flag, idx| {
        const x_short = (flag & flag_x_short) != 0;
        const x_same = (flag & flag_x_same_or_pos) != 0;
        if (x_short) {
            const dx: i32 = try cur.readU8();
            acc_x += if (x_same) dx else -dx;
        } else if (!x_same) {
            acc_x += try cur.readI16();
        }
        xs[idx] = acc_x;
    }

    // 3. Delta-decode Y coordinates.
    var acc_y: i32 = 0;
    for (flags, 0..) |flag, idx| {
        const y_short = (flag & flag_y_short) != 0;
        const y_same = (flag & flag_y_same_or_pos) != 0;
        if (y_short) {
            const dy: i32 = try cur.readU8();
            acc_y += if (y_same) dy else -dy;
        } else if (!y_same) {
            acc_y += try cur.readI16();
        }
        ys[idx] = acc_y;
    }

    if (raw_pts) |rp| {
        for (0..total_points) |idx| {
            const fx: f32 = @floatFromInt(xs[idx]);
            const fy: f32 = @floatFromInt(ys[idx]);
            try rp.append(xform.applyX(fx, fy), xform.applyY(fx, fy));
        }
    }

    // 4. Emit quadratic Bezier contour vertices with implicit midpoint synthesis.
    var start_pt: usize = 0;
    c = 0;
    while (c < num_contours) : (c += 1) {
        const end_pt: usize = try rd.u16At(10 + c * 2);
        if (end_pt < start_pt or end_pt >= total_points) return error.InvalidOutline;
        try emitContour(flags, xs, ys, start_pt, end_pt, xform, verts);
        start_pt = end_pt + 1;
    }
}

fn emitContour(
    flags: []const u8,
    xs: []const i32,
    ys: []const i32,
    start_pt: usize,
    end_pt: usize,
    xform: Transform,
    verts: *Scratch.FrontList(Vertex),
) Error!void {
    const first_on = (flags[start_pt] & flag_on_curve) != 0;
    const last_on = (flags[end_pt] & flag_on_curve) != 0;

    const p0x = xform.applyX(@floatFromInt(xs[start_pt]), @floatFromInt(ys[start_pt]));
    const p0y = xform.applyY(@floatFromInt(xs[start_pt]), @floatFromInt(ys[start_pt]));
    const pnx = xform.applyX(@floatFromInt(xs[end_pt]), @floatFromInt(ys[end_pt]));
    const pny = xform.applyY(@floatFromInt(xs[end_pt]), @floatFromInt(ys[end_pt]));

    var sx: f32 = undefined;
    var sy: f32 = undefined;
    var loop_start: usize = undefined;
    var loop_end_excl: usize = undefined;

    if (first_on) {
        sx = p0x;
        sy = p0y;
        loop_start = start_pt + 1;
        loop_end_excl = end_pt + 1;
    } else if (last_on) {
        sx = pnx;
        sy = pny;
        loop_start = start_pt;
        loop_end_excl = end_pt;
    } else {
        sx = 0.5 * (pnx + p0x);
        sy = 0.5 * (pny + p0y);
        loop_start = start_pt;
        loop_end_excl = end_pt + 1;
    }

    try verts.append(.{ .kind = .move_to, .x = sx, .y = sy });

    var was_off = false;
    var cx: f32 = 0.0;
    var cy: f32 = 0.0;

    var idx = loop_start;
    while (idx < loop_end_excl) : (idx += 1) {
        const fx: f32 = @floatFromInt(xs[idx]);
        const fy: f32 = @floatFromInt(ys[idx]);
        const px = xform.applyX(fx, fy);
        const py = xform.applyY(fx, fy);
        const on = (flags[idx] & flag_on_curve) != 0;

        if (on) {
            if (was_off) {
                try verts.append(.{ .kind = .quad_to, .x = px, .y = py, .cx = cx, .cy = cy });
                was_off = false;
            } else {
                try verts.append(.{ .kind = .line_to, .x = px, .y = py });
            }
        } else {
            if (was_off) {
                const mx = 0.5 * (cx + px);
                const my = 0.5 * (cy + py);
                try verts.append(.{ .kind = .quad_to, .x = mx, .y = my, .cx = cx, .cy = cy });
            }
            cx = px;
            cy = py;
            was_off = true;
        }
    }

    if (was_off) {
        try verts.append(.{ .kind = .quad_to, .x = sx, .y = sy, .cx = cx, .cy = cy });
    } else {
        try verts.append(.{ .kind = .line_to, .x = sx, .y = sy });
    }
}

fn compoundNeedsAnchorPoints(gdata: []const u8) Error!bool {
    var cur = Cursor.init(gdata[10..]);
    var count: usize = 0;
    while (count < max_compound_components) : (count += 1) {
        const flags = try cur.readU16();
        _ = try cur.readU16(); // glyph_index
        if ((flags & comp_args_are_xy) == 0) return true;
        try cur.skip(if ((flags & comp_args_are_words) != 0) 4 else 2);
        if ((flags & comp_have_scale) != 0) {
            try cur.skip(2);
        } else if ((flags & comp_have_xy_scale) != 0) {
            try cur.skip(4);
        } else if ((flags & comp_have_two_by_two) != 0) {
            try cur.skip(8);
        }
        if ((flags & comp_more_components) == 0) return false;
    }
    return error.InvalidOutline;
}

fn decodeCompoundGlyph(
    glyf_bytes: []const u8,
    loca_bytes: []const u8,
    index_to_loc_format: i16,
    num_glyphs: u16,
    gdata: []const u8,
    depth: u8,
    parent_xform: Transform,
    verts: *Scratch.FrontList(Vertex),
    scratch: *Scratch,
    parent_raw_pts: ?*RawPointBuf,
    component_budget: *usize,
) Error!void {
    const needs_anchors = try compoundNeedsAnchorPoints(gdata);
    const anchor_mark = scratch.saveBack();
    defer scratch.restoreBack(anchor_mark);

    var local_anchor_buf: RawPointBuf = undefined;
    const active_raw_pts: ?*RawPointBuf = if (parent_raw_pts) |p| p else if (needs_anchors) blk: {
        // Use up to 1/4 of remaining scratch (capped at max_anchor_points) for anchor points.
        const cap_by_mem = (scratch.remainingBytes() / 4) / @sizeOf(RawPoint);
        const cap = @min(max_anchor_points, @max(@as(usize, 64), cap_by_mem));
        local_anchor_buf = .{ .items = try scratch.allocBack(RawPoint, cap), .len = 0 };
        break :blk &local_anchor_buf;
    } else null;

    var cur = Cursor.init(gdata[10..]);
    var comp_count: usize = 0;
    const compound_pt_base: usize = if (active_raw_pts) |rp| rp.len else 0;

    while (true) {
        if (comp_count >= max_compound_components) return error.InvalidOutline;
        if (component_budget.* == 0) return error.InvalidOutline;
        component_budget.* -= 1;
        comp_count += 1;

        const flags = try cur.readU16();
        const comp_gid = try cur.readU16();
        if (comp_gid >= num_glyphs) return error.InvalidGlyph;

        var arg1_i32: i32 = 0;
        var arg2_i32: i32 = 0;
        var arg1_u16: u16 = 0;
        var arg2_u16: u16 = 0;

        if ((flags & comp_args_are_xy) != 0) {
            if ((flags & comp_args_are_words) != 0) {
                arg1_i32 = try cur.readI16();
                arg2_i32 = try cur.readI16();
            } else {
                arg1_i32 = try cur.readI8();
                arg2_i32 = try cur.readI8();
            }
        } else {
            if ((flags & comp_args_are_words) != 0) {
                arg1_u16 = try cur.readU16();
                arg2_u16 = try cur.readU16();
            } else {
                arg1_u16 = try cur.readU8();
                arg2_u16 = try cur.readU8();
            }
        }

        var local = Transform.identity;
        if ((flags & comp_have_scale) != 0) {
            const s = try cur.readF2Dot14();
            local.a = s;
            local.d = s;
        } else if ((flags & comp_have_xy_scale) != 0) {
            local.a = try cur.readF2Dot14();
            local.d = try cur.readF2Dot14();
        } else if ((flags & comp_have_two_by_two) != 0) {
            local.a = try cur.readF2Dot14();
            local.b = try cur.readF2Dot14();
            local.c = try cur.readF2Dot14();
            local.d = try cur.readF2Dot14();
        }

        if ((flags & comp_args_are_xy) != 0) {
            const raw_dx: f32 = @floatFromInt(arg1_i32);
            const raw_dy: f32 = @floatFromInt(arg2_i32);
            const use_scaled = (flags & comp_scaled_offset) != 0 and (flags & comp_unscaled_offset) == 0;
            if (use_scaled) {
                local.dx = local.a * raw_dx + local.c * raw_dy;
                local.dy = local.b * raw_dx + local.d * raw_dy;
            } else {
                local.dx = raw_dx;
                local.dy = raw_dy;
            }
            const combined = Transform.concat(parent_xform, local);
            try decodeGlyphInto(
                glyf_bytes,
                loca_bytes,
                index_to_loc_format,
                num_glyphs,
                comp_gid,
                depth + 1,
                combined,
                verts,
                scratch,
                active_raw_pts,
                component_budget,
            );
        } else {
            // Point-matching alignment: decode child with linear transform first,
            // then shift its emitted vertices and raw points so anchor points coincide.
            const rp = active_raw_pts orelse return error.InvalidOutline;
            const child_vert_start = verts.len;
            const child_pt_start = rp.len;
            const combined = Transform.concat(parent_xform, local);

            try decodeGlyphInto(
                glyf_bytes,
                loca_bytes,
                index_to_loc_format,
                num_glyphs,
                comp_gid,
                depth + 1,
                combined,
                verts,
                scratch,
                rp,
                component_budget,
            );

            const parent_idx = compound_pt_base + @as(usize, arg1_u16);
            const child_idx = child_pt_start + @as(usize, arg2_u16);
            if (parent_idx < child_pt_start and child_idx < rp.len) {
                const shift_x = rp.items[parent_idx].x - rp.items[child_idx].x;
                const shift_y = rp.items[parent_idx].y - rp.items[child_idx].y;
                for (verts.items()[child_vert_start..]) |*v| {
                    v.x += shift_x;
                    v.y += shift_y;
                    if (v.kind == .quad_to) {
                        v.cx += shift_x;
                        v.cy += shift_y;
                    }
                }
                for (rp.items[child_pt_start..rp.len]) |*pt| {
                    pt.x += shift_x;
                    pt.y += shift_y;
                }
            }
        }

        if ((flags & comp_more_components) == 0) break;
    }
}

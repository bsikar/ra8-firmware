//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TrueType/OpenType `cmap` character-to-glyph index decoder.
//! Supports Format 12 (full Unicode), Format 4 (BMP segmented), plus Format 0,
//! Format 6, and Format 13 fallbacks with strict bounds checking.

const std = @import("std");
const r = @import("reader.zig");

pub const Error = r.Error;
pub const Reader = r.Reader;

pub const Format = enum {
    format0,
    format4,
    format6,
    format12,
    format13,
};

/// Selected best Unicode `cmap` subtable.
pub const Cmap = struct {
    format: Format,
    subtable: []const u8,

    /// Parse the `cmap` table directory and pick the highest-priority valid
    /// Unicode subtable (preferring Format 12 > Format 4 > Format 6/0).
    pub fn parse(cmap_bytes: []const u8) Error!Cmap {
        if (cmap_bytes.len < 4) return error.InvalidTable;
        const rd = Reader.init(cmap_bytes);
        const num_tables = try rd.u16At(2);
        const dir_bytes = std.math.mul(usize, @as(usize, num_tables), 8) catch return error.InvalidTable;
        const dir_end = std.math.add(usize, 4, dir_bytes) catch return error.InvalidTable;
        if (dir_end > cmap_bytes.len) return error.InvalidTable;

        var best: ?Cmap = null;
        var best_score: u16 = 0;

        var i: usize = 0;
        while (i < num_tables) : (i += 1) {
            const rec = 4 + i * 8;
            const platform_id = try rd.u16At(rec);
            const encoding_id = try rd.u16At(rec + 2);
            const sub_off: usize = try rd.u32At(rec + 4);
            const sub_end = std.math.add(usize, sub_off, 2) catch continue;
            if (sub_end > cmap_bytes.len) continue;

            const sub = cmap_bytes[sub_off..];
            const fmt_id = Reader.init(sub).u16At(0) catch continue;

            const parsed_fmt: Format = switch (fmt_id) {
                0 => .format0,
                4 => .format4,
                6 => .format6,
                12 => .format12,
                13 => .format13,
                else => continue,
            };

            if (!validateSubtable(parsed_fmt, sub)) continue;

            const score = scoreEncoding(platform_id, encoding_id, parsed_fmt);
            if (score > best_score) {
                best_score = score;
                best = .{ .format = parsed_fmt, .subtable = sub };
            }
        }

        return best orelse error.UnsupportedFormat;
    }

    /// Map a Unicode scalar value (`codepoint`) to a glyph index (`0` = `.notdef`).
    pub fn findGlyph(self: Cmap, codepoint: u21, num_glyphs: u16) u16 {
        const gid: u16 = switch (self.format) {
            .format0 => lookupFormat0(self.subtable, codepoint),
            .format4 => lookupFormat4(self.subtable, codepoint),
            .format6 => lookupFormat6(self.subtable, codepoint),
            .format12 => lookupFormat12(self.subtable, codepoint),
            .format13 => lookupFormat13(self.subtable, codepoint),
        };
        return if (gid < num_glyphs) gid else 0;
    }
};

fn scoreEncoding(platform_id: u16, encoding_id: u16, fmt: Format) u16 {
    return switch (fmt) {
        .format12 => blk: {
            if (platform_id == 0) break :blk 100;
            if (platform_id == 3 and encoding_id == 10) break :blk 98;
            break :blk 70;
        },
        .format13 => blk: {
            if (platform_id == 0 or (platform_id == 3 and encoding_id == 10)) break :blk 90;
            break :blk 65;
        },
        .format4 => blk: {
            if (platform_id == 3 and encoding_id == 1) break :blk 85;
            if (platform_id == 0) break :blk 84;
            if (platform_id == 3 and encoding_id == 0) break :blk 50;
            break :blk 45;
        },
        .format6 => blk: {
            if (platform_id == 0 or (platform_id == 3 and encoding_id == 1)) break :blk 40;
            if (platform_id == 1 and encoding_id == 0) break :blk 30;
            break :blk 20;
        },
        .format0 => blk: {
            if (platform_id == 1 and encoding_id == 0) break :blk 15;
            break :blk 10;
        },
    };
}

fn validateSubtable(fmt: Format, sub: []const u8) bool {
    const rd = Reader.init(sub);
    return switch (fmt) {
        .format0 => sub.len >= 262,
        .format4 => blk: {
            if (sub.len < 16) break :blk false;
            const seg_count_x2 = rd.u16At(6) catch break :blk false;
            if (seg_count_x2 == 0 or (seg_count_x2 & 1) != 0) break :blk false;
            const min_len = 16 + @as(usize, seg_count_x2) * 4;
            break :blk sub.len >= min_len;
        },
        .format6 => blk: {
            if (sub.len < 10) break :blk false;
            const count = rd.u16At(8) catch break :blk false;
            break :blk sub.len >= 10 + @as(usize, count) * 2;
        },
        .format12, .format13 => blk: {
            if (sub.len < 16) break :blk false;
            const num_groups = rd.u32At(12) catch break :blk false;
            const group_bytes = std.math.mul(usize, @as(usize, num_groups), 12) catch break :blk false;
            const min_len = std.math.add(usize, 16, group_bytes) catch break :blk false;
            break :blk sub.len >= min_len;
        },
    };
}

fn lookupFormat0(sub: []const u8, codepoint: u21) u16 {
    if (codepoint > 255 or sub.len < 262) return 0;
    return sub[6 + @as(usize, codepoint)];
}

fn lookupFormat6(sub: []const u8, codepoint: u21) u16 {
    if (codepoint > 0xFFFF) return 0;
    const rd = Reader.init(sub);
    const first_code = rd.u16At(6) catch return 0;
    const entry_count = rd.u16At(8) catch return 0;
    if (codepoint < first_code) return 0;
    const idx = @as(usize, codepoint - first_code);
    if (idx >= entry_count) return 0;
    return rd.u16At(10 + idx * 2) catch 0;
}

fn lookupFormat4(sub: []const u8, codepoint: u21) u16 {
    if (codepoint > 0xFFFF) return 0;
    const cp: u16 = @intCast(codepoint);
    const rd = Reader.init(sub);

    const seg_count_x2: usize = rd.u16At(6) catch return 0;
    const seg_count = seg_count_x2 >> 1;
    if (seg_count == 0) return 0;

    const end_code_off: usize = 14;
    const start_code_off: usize = end_code_off + seg_count_x2 + 2;
    const id_delta_off: usize = start_code_off + seg_count_x2;
    const id_range_off: usize = id_delta_off + seg_count_x2;
    if (id_range_off > sub.len or seg_count_x2 > sub.len - id_range_off) return 0;

    var lo: usize = 0;
    var hi: usize = seg_count;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const end_code = rd.u16At(end_code_off + mid * 2) catch return 0;
        if (end_code < cp) {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    if (lo >= seg_count) return 0;

    const end_code = rd.u16At(end_code_off + lo * 2) catch return 0;
    const start_code = rd.u16At(start_code_off + lo * 2) catch return 0;
    if (cp < start_code or cp > end_code) return 0;

    const id_delta = rd.i16At(id_delta_off + lo * 2) catch return 0;
    const range_field_off = id_range_off + lo * 2;
    const range_offset = rd.u16At(range_field_off) catch return 0;

    if (range_offset == 0) {
        return cp +% @as(u16, @bitCast(id_delta));
    }

    const glyph_off = range_field_off + @as(usize, range_offset) + @as(usize, cp - start_code) * 2;
    const raw_gid = rd.u16At(glyph_off) catch return 0;
    if (raw_gid == 0) return 0;
    return raw_gid +% @as(u16, @bitCast(id_delta));
}

fn lookupFormat12(sub: []const u8, codepoint: u21) u16 {
    const rd = Reader.init(sub);
    const num_groups: usize = rd.u32At(12) catch return 0;
    if (num_groups == 0) return 0;

    var lo: usize = 0;
    var hi: usize = num_groups;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const g_off = 16 + mid * 12;
        const start_cp = rd.u32At(g_off) catch return 0;
        const end_cp = rd.u32At(g_off + 4) catch return 0;
        if (codepoint < start_cp) {
            hi = mid;
        } else if (codepoint > end_cp) {
            lo = mid + 1;
        } else {
            const start_gid = rd.u32At(g_off + 8) catch return 0;
            const gid = std.math.add(u32, start_gid, @as(u32, codepoint) - start_cp) catch return 0;
            return if (gid <= std.math.maxInt(u16)) @intCast(gid) else 0;
        }
    }
    return 0;
}

fn lookupFormat13(sub: []const u8, codepoint: u21) u16 {
    const rd = Reader.init(sub);
    const num_groups: usize = rd.u32At(12) catch return 0;
    if (num_groups == 0) return 0;

    var lo: usize = 0;
    var hi: usize = num_groups;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const g_off = 16 + mid * 12;
        const start_cp = rd.u32At(g_off) catch return 0;
        const end_cp = rd.u32At(g_off + 4) catch return 0;
        if (codepoint < start_cp) {
            hi = mid;
        } else if (codepoint > end_cp) {
            lo = mid + 1;
        } else {
            const gid = rd.u32At(g_off + 8) catch return 0;
            return if (gid <= std.math.maxInt(u16)) @intCast(gid) else 0;
        }
    }
    return 0;
}

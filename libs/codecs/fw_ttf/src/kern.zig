//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap kerning table decoder supporting:
//! - TrueType `kern` Format 0 (Microsoft/OpenType v0 and Apple v1 headers)
//! - OpenType `GPOS` `"kern"` feature `PairPos` Format 1 (pair sets), Format 2
//!   (class-based pair matrix), and LookupType 9 (`ExtensionPos`) wrappers.

const std = @import("std");
const r = @import("reader.zig");

pub const Reader = r.Reader;

const tag_kern = r.tagU32("kern");
const tag_vkrn = r.tagU32("vkrn");

/// Maximum distinct `GPOS` `"kern"` / `"vkrn"` lookup indices cached at `Font.init`.
pub const max_gpos_kern_lookups: usize = 32;

/// Full OpenType `GPOS` PairPos adjustment for glyph pair `(g1, g2)` in font units.
pub const PairPosition = struct {
    x_placement1: i16 = 0,
    y_placement1: i16 = 0,
    x_advance1: i16 = 0,
    y_advance1: i16 = 0,
    x_placement2: i16 = 0,
    y_placement2: i16 = 0,
    x_advance2: i16 = 0,
    y_advance2: i16 = 0,

    pub inline fn isZero(self: PairPosition) bool {
        return self.x_placement1 == 0 and self.y_placement1 == 0 and
            self.x_advance1 == 0 and self.y_advance1 == 0 and
            self.x_placement2 == 0 and self.y_placement2 == 0 and
            self.x_advance2 == 0 and self.y_advance2 == 0;
    }

    pub fn add(self: *PairPosition, other: PairPosition) void {
        self.x_placement1 = satAdd(self.x_placement1, other.x_placement1);
        self.y_placement1 = satAdd(self.y_placement1, other.y_placement1);
        self.x_advance1 = satAdd(self.x_advance1, other.x_advance1);
        self.y_advance1 = satAdd(self.y_advance1, other.y_advance1);
        self.x_placement2 = satAdd(self.x_placement2, other.x_placement2);
        self.y_placement2 = satAdd(self.y_placement2, other.y_placement2);
        self.x_advance2 = satAdd(self.x_advance2, other.x_advance2);
        self.y_advance2 = satAdd(self.y_advance2, other.y_advance2);
    }
};

inline fn satAdd(a: i16, b: i16) i16 {
    const sum: i32 = @as(i32, a) + @as(i32, b);
    return @intCast(std.math.clamp(sum, std.math.minInt(i16), std.math.maxInt(i16)));
}

/// Parsed kerning handles (`kern` and/or `GPOS`) stored inside `Font`.
pub const Kerner = struct {
    kern_table: ?[]const u8 = null,
    gpos_table: ?[]const u8 = null,
    gpos_lookup_list_off: usize = 0,
    gpos_kern_lookups: [max_gpos_kern_lookups]u16 = @splat(0),
    gpos_kern_count: u8 = 0,
    gpos_vkrn_lookups: [max_gpos_kern_lookups]u16 = @splat(0),
    gpos_vkrn_count: u8 = 0,

    pub fn init(kern_table: ?[]const u8, gpos_table: ?[]const u8) Kerner {
        var self = Kerner{
            .kern_table = kern_table,
            .gpos_table = gpos_table,
        };
        if (gpos_table) |gpos| {
            self.discoverGposKernLookups(gpos);
        }
        return self;
    }

    /// Return horizontal kerning advance in font units for glyph pair `(g1, g2)`.
    /// Checks `kern` table first, falling back to `GPOS` `"kern"` lookups when
    /// `kern` is absent or returns 0.
    pub fn glyphKernAdvance(self: *const Kerner, g1: u16, g2: u16) i16 {
        if (self.kern_table) |kt| {
            const k = lookupKernTable(kt, g1, g2);
            if (k != 0) return k;
        }
        if (self.gpos_table) |gpos| {
            if (self.gpos_kern_count > 0) {
                return self.lookupGposKern(gpos, g1, g2);
            }
        }
        return 0;
    }

    /// Return full `PairPosition` adjustments (placement + advance for both glyphs)
    /// for `(g1, g2)` from `GPOS` `"kern"` lookups, falling back to legacy `kern`.
    pub fn glyphPairPos(self: *const Kerner, g1: u16, g2: u16) PairPosition {
        if (self.gpos_table) |gpos| {
            if (self.gpos_kern_count > 0) {
                const pos = self.lookupGposPairPos(gpos, self.gpos_kern_lookups[0..self.gpos_kern_count], g1, g2);
                if (!pos.isZero()) return pos;
            }
        }
        if (self.kern_table) |kt| {
            const k = lookupKernTable(kt, g1, g2);
            if (k != 0) return .{ .x_advance1 = k };
        }
        return .{};
    }

    /// Return vertical kerning adjustment in font units for glyph pair `(g1, g2)`.
    /// Checks `GPOS` `"vkrn"` lookups first, falling back to vertical `kern` subtables.
    pub fn glyphVertKernAdvance(self: *const Kerner, g1: u16, g2: u16) i16 {
        if (self.gpos_table) |gpos| {
            if (self.gpos_vkrn_count > 0) {
                const pos = self.lookupGposPairPos(gpos, self.gpos_vkrn_lookups[0..self.gpos_vkrn_count], g1, g2);
                if (pos.y_advance1 != 0) return pos.y_advance1;
                if (pos.y_placement1 != 0) return pos.y_placement1;
            }
        }
        if (self.kern_table) |kt| {
            return lookupKernTableVertical(kt, g1, g2);
        }
        return 0;
    }

    fn discoverGposKernLookups(self: *Kerner, gpos: []const u8) void {
        if (gpos.len < 10) return;
        const rd = Reader.init(gpos);
        const major = rd.u16At(0) catch return;
        const minor = rd.u16At(2) catch return;
        if (major != 1 or minor > 1) return;

        const feat_list_off: usize = rd.u16At(6) catch return;
        const lookup_list_off: usize = rd.u16At(8) catch return;
        if (feat_list_off + 2 > gpos.len or lookup_list_off + 2 > gpos.len) return;
        self.gpos_lookup_list_off = lookup_list_off;

        const feat_count = rd.u16At(feat_list_off) catch return;
        const lookup_total = rd.u16At(lookup_list_off) catch return;

        var i: usize = 0;
        while (i < feat_count) : (i += 1) {
            const rec_off = feat_list_off + 2 + i * 6;
            const tag = rd.u32At(rec_off) catch break;
            const rel_off: usize = rd.u16At(rec_off + 4) catch break;
            const is_kern = (tag == tag_kern);
            const is_vkrn = (tag == tag_vkrn);
            if (!is_kern and !is_vkrn) continue;

            const f_off = std.math.add(usize, feat_list_off, rel_off) catch continue;
            const l_count = rd.u16At(f_off + 2) catch continue;
            var j: usize = 0;
            while (j < l_count) : (j += 1) {
                const l_idx = rd.u16At(f_off + 4 + j * 2) catch break;
                if (l_idx >= lookup_total) continue;
                if (is_kern) {
                    addUniqueLookupTo(&self.gpos_kern_lookups, &self.gpos_kern_count, l_idx);
                } else {
                    addUniqueLookupTo(&self.gpos_vkrn_lookups, &self.gpos_vkrn_count, l_idx);
                }
            }
        }
    }

    fn addUniqueLookupTo(buf: *[max_gpos_kern_lookups]u16, count: *u8, idx: u16) void {
        for (buf[0..count.*]) |existing| {
            if (existing == idx) return;
        }
        if (count.* < max_gpos_kern_lookups) {
            buf[count.*] = idx;
            count.* += 1;
        }
    }

    fn lookupGposPairPos(self: *const Kerner, gpos: []const u8, lookups: []const u16, g1: u16, g2: u16) PairPosition {
        const rd = Reader.init(gpos);
        const list_off = self.gpos_lookup_list_off;
        var total = PairPosition{};

        for (lookups) |lookup_idx| {
            const rel_off: usize = rd.u16At(list_off + 2 + @as(usize, lookup_idx) * 2) catch continue;
            const lookup_off = std.math.add(usize, list_off, rel_off) catch continue;
            const lookup_type = rd.u16At(lookup_off) catch continue;
            const sub_count = rd.u16At(lookup_off + 4) catch continue;

            var s: usize = 0;
            while (s < sub_count) : (s += 1) {
                const sub_rel: usize = rd.u16At(lookup_off + 6 + s * 2) catch break;
                const sub_off = std.math.add(usize, lookup_off, sub_rel) catch continue;

                const resolved_off: usize = if (lookup_type == 2) blk: {
                    break :blk sub_off;
                } else if (lookup_type == 9) blk: {
                    const ext_fmt = rd.u16At(sub_off) catch continue;
                    const ext_type = rd.u16At(sub_off + 2) catch continue;
                    const ext_rel: usize = rd.u32At(sub_off + 4) catch continue;
                    if (ext_fmt != 1 or ext_type != 2) continue;
                    break :blk std.math.add(usize, sub_off, ext_rel) catch continue;
                } else continue;

                if (resolved_off >= gpos.len) continue;
                if (evalPairPosFull(gpos[resolved_off..], g1, g2)) |delta| {
                    total.add(delta);
                    break;
                }
            }
        }
        return total;
    }

    fn lookupGposKern(self: *const Kerner, gpos: []const u8, g1: u16, g2: u16) i16 {
        const rd = Reader.init(gpos);
        const list_off = self.gpos_lookup_list_off;
        var total: i32 = 0;

        for (self.gpos_kern_lookups[0..self.gpos_kern_count]) |lookup_idx| {
            const rel_off: usize = rd.u16At(list_off + 2 + @as(usize, lookup_idx) * 2) catch continue;
            const lookup_off = std.math.add(usize, list_off, rel_off) catch continue;
            const lookup_type = rd.u16At(lookup_off) catch continue;
            const sub_count = rd.u16At(lookup_off + 4) catch continue;

            var s: usize = 0;
            while (s < sub_count) : (s += 1) {
                const sub_rel: usize = rd.u16At(lookup_off + 6 + s * 2) catch break;
                const sub_off = std.math.add(usize, lookup_off, sub_rel) catch continue;

                const resolved_off: usize = if (lookup_type == 2) blk: {
                    break :blk sub_off;
                } else if (lookup_type == 9) blk: {
                    const ext_fmt = rd.u16At(sub_off) catch continue;
                    const ext_type = rd.u16At(sub_off + 2) catch continue;
                    const ext_rel: usize = rd.u32At(sub_off + 4) catch continue;
                    if (ext_fmt != 1 or ext_type != 2) continue;
                    break :blk std.math.add(usize, sub_off, ext_rel) catch continue;
                } else continue;

                if (resolved_off >= gpos.len) continue;
                if (evalPairPos(gpos[resolved_off..], g1, g2)) |delta| {
                    total += delta;
                    break;
                }
            }
        }

        return @intCast(std.math.clamp(total, std.math.minInt(i16), std.math.maxInt(i16)));
    }
};

/// Evaluate a legacy TrueType `kern` table (Windows v0 or Apple v1, Format 0).
pub fn lookupKernTable(kern_bytes: []const u8, g1: u16, g2: u16) i16 {
    if (kern_bytes.len < 4) return 0;
    const rd = Reader.init(kern_bytes);
    const v0 = rd.u16At(0) catch return 0;

    if (v0 == 0) {
        const n_tables = rd.u16At(2) catch return 0;
        var pos: usize = 4;
        var total: i32 = 0;
        var i: usize = 0;
        while (i < n_tables and pos + 6 <= kern_bytes.len) : (i += 1) {
            const sub_len: usize = rd.u16At(pos + 2) catch break;
            const coverage = rd.u16At(pos + 4) catch break;
            if (sub_len < 6 or pos + sub_len > kern_bytes.len) break;
            const format = (coverage >> 8) & 0xFF;
            const horizontal = (coverage & 0x0001) != 0;
            const minimum = (coverage & 0x0002) != 0;
            const cross_stream = (coverage & 0x0004) != 0;
            if (format == 0 and horizontal and !minimum and !cross_stream) {
                total += lookupKernFormat0(kern_bytes[pos + 6 .. pos + sub_len], g1, g2);
            }
            pos += sub_len;
        }
        return @intCast(std.math.clamp(total, std.math.minInt(i16), std.math.maxInt(i16)));
    }

    const v32 = rd.u32At(0) catch return 0;
    if (v32 == 0x00010000 and kern_bytes.len >= 8) {
        const n_tables = rd.u32At(4) catch return 0;
        var pos: usize = 8;
        var total: i32 = 0;
        var i: u32 = 0;
        while (i < n_tables and pos + 8 <= kern_bytes.len) : (i += 1) {
            const sub_len: usize = rd.u32At(pos) catch break;
            const coverage = rd.u16At(pos + 4) catch break;
            const sub_end = std.math.add(usize, pos, sub_len) catch break;
            if (sub_len < 8 or sub_end > kern_bytes.len) break;
            const format = coverage & 0x00FF;
            const vertical = (coverage & 0x8000) != 0;
            const cross_stream = (coverage & 0x4000) != 0;
            const variation = (coverage & 0x2000) != 0;
            if (format == 0 and !vertical and !cross_stream and !variation) {
                total += lookupKernFormat0(kern_bytes[pos + 8 .. pos + sub_len], g1, g2);
            }
            pos += sub_len;
        }
        return @intCast(std.math.clamp(total, std.math.minInt(i16), std.math.maxInt(i16)));
    }

    return 0;
}

fn lookupKernFormat0(body: []const u8, g1: u16, g2: u16) i16 {
    if (body.len < 8) return 0;
    const rd = Reader.init(body);
    const n_pairs: usize = rd.u16At(0) catch return 0;
    if (n_pairs == 0) return 0;
    const needed = std.math.add(usize, 8, std.math.mul(usize, n_pairs, 6) catch return 0) catch return 0;
    if (needed > body.len) return 0;

    const needle: u32 = (@as(u32, g1) << 16) | @as(u32, g2);
    var lo: usize = 0;
    var hi: usize = n_pairs;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const off = 8 + mid * 6;
        const key = rd.u32At(off) catch return 0;
        if (key < needle) {
            lo = mid + 1;
        } else if (key > needle) {
            hi = mid;
        } else {
            return rd.i16At(off + 4) catch 0;
        }
    }
    return 0;
}

fn evalPairPos(sub: []const u8, g1: u16, g2: u16) ?i16 {
    const rd = Reader.init(sub);
    const pos_format = rd.u16At(0) catch return null;
    const cov_off: usize = rd.u16At(2) catch return null;
    const vf1 = rd.u16At(4) catch return null;
    const vf2 = rd.u16At(6) catch return null;

    if (((vf1 | vf2) & 0xFF00) != 0) return null;
    if (cov_off >= sub.len) return null;

    const cov_idx = lookupCoverage(sub[cov_off..], g1) orelse return null;
    const v1_size = valueRecordSize(vf1);
    const v2_size = valueRecordSize(vf2);

    if (pos_format == 1) {
        const pair_set_count: usize = rd.u16At(8) catch return null;
        if (cov_idx >= pair_set_count) return null;
        const ps_off: usize = rd.u16At(10 + cov_idx * 2) catch return null;
        if (ps_off + 2 > sub.len) return null;

        const pair_val_count: usize = rd.u16At(ps_off) catch return null;
        const rec_stride = 2 + v1_size + v2_size;
        const recs_base = ps_off + 2;
        const recs_end = std.math.add(usize, recs_base, std.math.mul(usize, pair_val_count, rec_stride) catch return null) catch return null;
        if (recs_end > sub.len) return null;

        var lo: usize = 0;
        var hi: usize = pair_val_count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const rec_off = recs_base + mid * rec_stride;
            const second_gid = rd.u16At(rec_off) catch return null;
            if (second_gid < g2) {
                lo = mid + 1;
            } else if (second_gid > g2) {
                hi = mid;
            } else {
                return readXAdvance(rd, rec_off + 2, vf1);
            }
        }
        return null;
    }

    if (pos_format == 2) {
        const cd1_off: usize = rd.u16At(8) catch return null;
        const cd2_off: usize = rd.u16At(10) catch return null;
        const c1_count: usize = rd.u16At(12) catch return null;
        const c2_count: usize = rd.u16At(14) catch return null;
        if (cd1_off >= sub.len or cd2_off >= sub.len) return null;

        const c1 = lookupClassDef(sub[cd1_off..], g1);
        const c2 = lookupClassDef(sub[cd2_off..], g2);
        if (c1 >= c1_count or c2 >= c2_count) return null;

        const cell_size = v1_size + v2_size;
        const cell_index = std.math.mul(usize, c1, c2_count) catch return null;
        const flat_index = std.math.add(usize, cell_index, c2) catch return null;
        const cell_off = std.math.add(usize, 16, std.math.mul(usize, flat_index, cell_size) catch return null) catch return null;
        const cell_end = std.math.add(usize, cell_off, cell_size) catch return null;
        if (cell_end > sub.len) return null;

        return readXAdvance(rd, cell_off, vf1);
    }

    return null;
}

inline fn valueRecordSize(vf: u16) usize {
    return @as(usize, @popCount(vf & 0x00FF)) * 2;
}

fn readXAdvance(rd: Reader, value_record_off: usize, vf: u16) i16 {
    if ((vf & 0x0004) == 0) return 0;
    const x_adv_rel = @as(usize, @popCount(vf & 0x0003)) * 2;
    return rd.i16At(value_record_off + x_adv_rel) catch 0;
}

pub fn lookupCoverage(cov: []const u8, glyph_id: u16) ?usize {
    const rd = Reader.init(cov);
    const fmt = rd.u16At(0) catch return null;
    if (fmt == 1) {
        const count: usize = rd.u16At(2) catch return null;
        if (4 + count * 2 > cov.len) return null;
        var lo: usize = 0;
        var hi: usize = count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const g = rd.u16At(4 + mid * 2) catch return null;
            if (g < glyph_id) {
                lo = mid + 1;
            } else if (g > glyph_id) {
                hi = mid;
            } else {
                return mid;
            }
        }
        return null;
    }
    if (fmt == 2) {
        const count: usize = rd.u16At(2) catch return null;
        if (4 + count * 6 > cov.len) return null;
        var lo: usize = 0;
        var hi: usize = count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const off = 4 + mid * 6;
            const start_g = rd.u16At(off) catch return null;
            const end_g = rd.u16At(off + 2) catch return null;
            if (glyph_id < start_g) {
                hi = mid;
            } else if (glyph_id > end_g) {
                lo = mid + 1;
            } else {
                const start_cov = rd.u16At(off + 4) catch return null;
                return @as(usize, start_cov) + @as(usize, glyph_id - start_g);
            }
        }
        return null;
    }
    return null;
}

pub fn lookupClassDef(cd: []const u8, glyph_id: u16) usize {
    const rd = Reader.init(cd);
    const fmt = rd.u16At(0) catch return 0;
    if (fmt == 1) {
        const start_g = rd.u16At(2) catch return 0;
        const count: usize = rd.u16At(4) catch return 0;
        if (glyph_id < start_g) return 0;
        const idx = @as(usize, glyph_id - start_g);
        if (idx >= count) return 0;
        return rd.u16At(6 + idx * 2) catch 0;
    }
    if (fmt == 2) {
        const count: usize = rd.u16At(2) catch return 0;
        if (4 + count * 6 > cd.len) return 0;
        var lo: usize = 0;
        var hi: usize = count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const off = 4 + mid * 6;
            const start_g = rd.u16At(off) catch return 0;
            const end_g = rd.u16At(off + 2) catch return 0;
            if (glyph_id < start_g) {
                hi = mid;
            } else if (glyph_id > end_g) {
                lo = mid + 1;
            } else {
                return rd.u16At(off + 4) catch 0;
            }
        }
        return 0;
    }
    return 0;
}

/// Evaluate vertical subtables of a legacy TrueType `kern` table (Win v0 or Apple v1).
pub fn lookupKernTableVertical(kern_bytes: []const u8, g1: u16, g2: u16) i16 {
    if (kern_bytes.len < 4) return 0;
    const rd = Reader.init(kern_bytes);
    const v0 = rd.u16At(0) catch return 0;

    if (v0 == 0) {
        const n_tables = rd.u16At(2) catch return 0;
        var pos: usize = 4;
        var total: i32 = 0;
        var i: usize = 0;
        while (i < n_tables and pos + 6 <= kern_bytes.len) : (i += 1) {
            const sub_len: usize = rd.u16At(pos + 2) catch break;
            const coverage = rd.u16At(pos + 4) catch break;
            if (sub_len < 6 or pos + sub_len > kern_bytes.len) break;
            const format = (coverage >> 8) & 0xFF;
            const horizontal = (coverage & 0x0001) != 0;
            const minimum = (coverage & 0x0002) != 0;
            const cross_stream = (coverage & 0x0004) != 0;
            if (format == 0 and !horizontal and !minimum and !cross_stream) {
                total += lookupKernFormat0(kern_bytes[pos + 6 .. pos + sub_len], g1, g2);
            }
            pos += sub_len;
        }
        return @intCast(std.math.clamp(total, std.math.minInt(i16), std.math.maxInt(i16)));
    }

    const v32 = rd.u32At(0) catch return 0;
    if (v32 == 0x00010000 and kern_bytes.len >= 8) {
        const n_tables = rd.u32At(4) catch return 0;
        var pos: usize = 8;
        var total: i32 = 0;
        var i: u32 = 0;
        while (i < n_tables and pos + 8 <= kern_bytes.len) : (i += 1) {
            const sub_len: usize = rd.u32At(pos) catch break;
            const coverage = rd.u16At(pos + 4) catch break;
            const sub_end = std.math.add(usize, pos, sub_len) catch break;
            if (sub_len < 8 or sub_end > kern_bytes.len) break;
            const format = coverage & 0x00FF;
            const vertical = (coverage & 0x8000) != 0;
            const cross_stream = (coverage & 0x4000) != 0;
            const variation = (coverage & 0x2000) != 0;
            if (format == 0 and vertical and !cross_stream and !variation) {
                total += lookupKernFormat0(kern_bytes[pos + 8 .. pos + sub_len], g1, g2);
            }
            pos += sub_len;
        }
        return @intCast(std.math.clamp(total, std.math.minInt(i16), std.math.maxInt(i16)));
    }

    return 0;
}

fn readValueRecord(rd: Reader, base_off: usize, vf: u16) [4]i16 {
    var out = [4]i16{ 0, 0, 0, 0 };
    var off = base_off;
    if ((vf & 0x0001) != 0) {
        out[0] = rd.i16At(off) catch 0;
        off += 2;
    }
    if ((vf & 0x0002) != 0) {
        out[1] = rd.i16At(off) catch 0;
        off += 2;
    }
    if ((vf & 0x0004) != 0) {
        out[2] = rd.i16At(off) catch 0;
        off += 2;
    }
    if ((vf & 0x0008) != 0) {
        out[3] = rd.i16At(off) catch 0;
    }
    return out;
}

fn evalPairPosFull(sub: []const u8, g1: u16, g2: u16) ?PairPosition {
    const rd = Reader.init(sub);
    const pos_format = rd.u16At(0) catch return null;
    const cov_off: usize = rd.u16At(2) catch return null;
    const vf1 = rd.u16At(4) catch return null;
    const vf2 = rd.u16At(6) catch return null;
    if (((vf1 | vf2) & 0xFF00) != 0) return null;
    if (cov_off >= sub.len) return null;

    const cov_idx = lookupCoverage(sub[cov_off..], g1) orelse return null;
    const v1_size = valueRecordSize(vf1);
    const v2_size = valueRecordSize(vf2);

    if (pos_format == 1) {
        const pair_set_count: usize = rd.u16At(8) catch return null;
        if (cov_idx >= pair_set_count) return null;
        const ps_off: usize = rd.u16At(10 + cov_idx * 2) catch return null;
        if (ps_off + 2 > sub.len) return null;

        const pair_val_count: usize = rd.u16At(ps_off) catch return null;
        const rec_stride = 2 + v1_size + v2_size;
        const recs_base = ps_off + 2;
        const recs_end = std.math.add(usize, recs_base, std.math.mul(usize, pair_val_count, rec_stride) catch return null) catch return null;
        if (recs_end > sub.len) return null;

        var lo: usize = 0;
        var hi: usize = pair_val_count;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const rec_off = recs_base + mid * rec_stride;
            const second_gid = rd.u16At(rec_off) catch return null;
            if (second_gid < g2) {
                lo = mid + 1;
            } else if (second_gid > g2) {
                hi = mid;
            } else {
                const v1 = readValueRecord(rd, rec_off + 2, vf1);
                const v2 = readValueRecord(rd, rec_off + 2 + v1_size, vf2);
                return .{
                    .x_placement1 = v1[0],
                    .y_placement1 = v1[1],
                    .x_advance1 = v1[2],
                    .y_advance1 = v1[3],
                    .x_placement2 = v2[0],
                    .y_placement2 = v2[1],
                    .x_advance2 = v2[2],
                    .y_advance2 = v2[3],
                };
            }
        }
        return null;
    }

    if (pos_format == 2) {
        const cd1_off: usize = rd.u16At(8) catch return null;
        const cd2_off: usize = rd.u16At(10) catch return null;
        const c1_count: usize = rd.u16At(12) catch return null;
        const c2_count: usize = rd.u16At(14) catch return null;
        if (cd1_off >= sub.len or cd2_off >= sub.len) return null;

        const c1 = lookupClassDef(sub[cd1_off..], g1);
        const c2 = lookupClassDef(sub[cd2_off..], g2);
        if (c1 >= c1_count or c2 >= c2_count) return null;

        const cell_size = v1_size + v2_size;
        const cell_index = std.math.mul(usize, c1, c2_count) catch return null;
        const flat_index = std.math.add(usize, cell_index, c2) catch return null;
        const cell_off = std.math.add(usize, 16, std.math.mul(usize, flat_index, cell_size) catch return null) catch return null;
        const cell_end = std.math.add(usize, cell_off, cell_size) catch return null;
        if (cell_end > sub.len) return null;

        const v1 = readValueRecord(rd, cell_off, vf1);
        const v2 = readValueRecord(rd, cell_off + v1_size, vf2);
        return .{
            .x_placement1 = v1[0],
            .y_placement1 = v1[1],
            .x_advance1 = v1[2],
            .y_advance1 = v1[3],
            .x_placement2 = v2[0],
            .y_placement2 = v2[1],
            .x_advance2 = v2[2],
            .y_advance2 = v2[3],
        };
    }

    return null;
}

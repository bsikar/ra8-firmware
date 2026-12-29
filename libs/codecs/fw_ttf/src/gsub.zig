//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap OpenType `GSUB` table decoder (RA8FW-1772):
//! - LookupType 1 (`SingleSubst` Format 1 delta & Format 2 glyph array) for
//!   vertical glyph forms (`vert`, `vrt2`) and arbitrary single substitutions.
//! - LookupType 4 (`LigatureSubst` Format 1) for standard/contextual/required
//!   ligatures (`liga`, `clig`, `rlig`) and discretionary ligatures (`dlig`).
//! - LookupType 7 (`ExtensionSubst` Format 1) wrapping Type 1 or Type 4.

const std = @import("std");
const r = @import("reader.zig");
const kern = @import("kern.zig");

pub const Reader = r.Reader;

pub const tag_liga = r.tagU32("liga");
pub const tag_clig = r.tagU32("clig");
pub const tag_rlig = r.tagU32("rlig");
pub const tag_dlig = r.tagU32("dlig");
pub const tag_vert = r.tagU32("vert");
pub const tag_vrt2 = r.tagU32("vrt2");

/// Maximum cached lookup indices per feature category at `Font.init`.
pub const max_lookups_per_group: usize = 32;

/// Successful ligature substitution match at the start of an input glyph slice.
pub const LigatureMatch = struct {
    ligature_glyph: u16,
    consumed: usize,
};

/// Parsed zero-heap `GSUB` handle stored inside `Font`.
pub const Gsub = struct {
    table: ?[]const u8 = null,
    lookup_list_off: usize = 0,
    liga_lookups: [max_lookups_per_group]u16 = @splat(0),
    liga_count: u8 = 0,
    dlig_lookups: [max_lookups_per_group]u16 = @splat(0),
    dlig_count: u8 = 0,
    vert_lookups: [max_lookups_per_group]u16 = @splat(0),
    vert_count: u8 = 0,
    vrt2_lookups: [max_lookups_per_group]u16 = @splat(0),
    vrt2_count: u8 = 0,

    pub fn init(gsub_table: ?[]const u8) Gsub {
        var self = Gsub{ .table = gsub_table };
        if (gsub_table) |gsub| {
            self.discoverLookups(gsub);
        }
        return self;
    }

    pub inline fn hasLigatures(self: *const Gsub) bool {
        return self.liga_count > 0 or self.dlig_count > 0;
    }

    pub inline fn hasVertical(self: *const Gsub) bool {
        return self.vert_count > 0 or self.vrt2_count > 0;
    }

    /// Return true if `feature_tag` appears in the `GSUB` FeatureList.
    pub fn hasFeature(self: *const Gsub, feature_tag: u32) bool {
        const gsub = self.table orelse return false;
        if (gsub.len < 10) return false;
        const rd = Reader.init(gsub);
        const major = rd.u16At(0) catch return false;
        const minor = rd.u16At(2) catch return false;
        if (major != 1 or minor > 1) return false;
        const feat_list_off: usize = rd.u16At(6) catch return false;
        if (feat_list_off > gsub.len or gsub.len - feat_list_off < 2) return false;
        const feat_count = rd.u16At(feat_list_off) catch return false;
        var i: usize = 0;
        while (i < feat_count) : (i += 1) {
            const tag = rd.u32At(feat_list_off + 2 + i * 6) catch break;
            if (tag == feature_tag) return true;
        }
        return false;
    }

    /// Substitute a single glyph for vertical writing mode (`vrt2` / `vert`).
    /// When `prefer_vrt2` is true, tries `vrt2` first and falls back to `vert`.
    /// Returns the original `glyph_id` when no substitution applies.
    pub fn substituteVertical(self: *const Gsub, glyph_id: u16, prefer_vrt2: bool) u16 {
        const gsub = self.table orelse return glyph_id;
        if (prefer_vrt2 and self.vrt2_count > 0) {
            if (applySingleLookupList(gsub, self.lookup_list_off, self.vrt2_lookups[0..self.vrt2_count], glyph_id)) |sub| {
                return sub;
            }
        }
        if (self.vert_count > 0) {
            if (applySingleLookupList(gsub, self.lookup_list_off, self.vert_lookups[0..self.vert_count], glyph_id)) |sub| {
                return sub;
            }
        }
        if (!prefer_vrt2 and self.vrt2_count > 0) {
            if (applySingleLookupList(gsub, self.lookup_list_off, self.vrt2_lookups[0..self.vrt2_count], glyph_id)) |sub| {
                return sub;
            }
        }
        return glyph_id;
    }

    /// Match a ligature starting at `glyphs[0]` using standard (`liga`/`clig`/`rlig`)
    /// lookups and optionally discretionary (`dlig`) lookups.
    pub fn substituteLigature(self: *const Gsub, glyphs: []const u16, include_discretionary: bool) ?LigatureMatch {
        const gsub = self.table orelse return null;
        if (glyphs.len < 2) return null;
        if (self.liga_count > 0) {
            if (applyLigatureLookupList(gsub, self.lookup_list_off, self.liga_lookups[0..self.liga_count], glyphs)) |m| {
                return m;
            }
        }
        if (include_discretionary and self.dlig_count > 0) {
            if (applyLigatureLookupList(gsub, self.lookup_list_off, self.dlig_lookups[0..self.dlig_count], glyphs)) |m| {
                return m;
            }
        }
        return null;
    }

    /// Apply ligature substitutions across `in_glyphs` into caller buffer `out_glyphs`.
    /// Safe for in-place operation (`out_glyphs.ptr == in_glyphs.ptr`) because
    /// every ligature shrinks (`consumed >= 2`, writes 1 glyph). Returns written length.
    pub fn applyLigatures(self: *const Gsub, in_glyphs: []const u16, out_glyphs: []u16, include_discretionary: bool) usize {
        var src: usize = 0;
        var dst: usize = 0;
        while (src < in_glyphs.len and dst < out_glyphs.len) {
            if (self.substituteLigature(in_glyphs[src..], include_discretionary)) |m| {
                out_glyphs[dst] = m.ligature_glyph;
                dst += 1;
                src += m.consumed;
            } else {
                out_glyphs[dst] = in_glyphs[src];
                dst += 1;
                src += 1;
            }
        }
        return dst;
    }

    /// Substitute every glyph in `glyphs` in-place using `vrt2`/`vert`.
    pub fn applyVertical(self: *const Gsub, glyphs: []u16, prefer_vrt2: bool) void {
        if (!self.hasVertical()) return;
        for (glyphs) |*g| {
            g.* = self.substituteVertical(g.*, prefer_vrt2);
        }
    }

    fn discoverLookups(self: *Gsub, gsub: []const u8) void {
        if (gsub.len < 10) return;
        const rd = Reader.init(gsub);
        const major = rd.u16At(0) catch return;
        const minor = rd.u16At(2) catch return;
        if (major != 1 or minor > 1) return;

        const feat_list_off: usize = rd.u16At(6) catch return;
        const lookup_list_off: usize = rd.u16At(8) catch return;
        if (feat_list_off > gsub.len or gsub.len - feat_list_off < 2 or lookup_list_off > gsub.len or gsub.len - lookup_list_off < 2) return;
        self.lookup_list_off = lookup_list_off;

        const feat_count = rd.u16At(feat_list_off) catch return;
        const lookup_total = rd.u16At(lookup_list_off) catch return;

        var i: usize = 0;
        while (i < feat_count) : (i += 1) {
            const rec_off = feat_list_off + 2 + i * 6;
            const tag = rd.u32At(rec_off) catch break;
            const rel_off: usize = rd.u16At(rec_off + 4) catch break;

            const bucket: ?struct { buf: *[max_lookups_per_group]u16, count: *u8 } = switch (tag) {
                tag_liga, tag_clig, tag_rlig => .{ .buf = &self.liga_lookups, .count = &self.liga_count },
                tag_dlig => .{ .buf = &self.dlig_lookups, .count = &self.dlig_count },
                tag_vert => .{ .buf = &self.vert_lookups, .count = &self.vert_count },
                tag_vrt2 => .{ .buf = &self.vrt2_lookups, .count = &self.vrt2_count },
                else => null,
            };
            const target = bucket orelse continue;

            const f_off = std.math.add(usize, feat_list_off, rel_off) catch continue;
            const l_count = rd.u16At(f_off + 2) catch continue;
            var j: usize = 0;
            while (j < l_count) : (j += 1) {
                const l_idx = rd.u16At(f_off + 4 + j * 2) catch break;
                if (l_idx >= lookup_total) continue;
                addUnique(target.buf, target.count, l_idx);
            }
        }
    }
};

/// Direct lookup of a SingleSubst (`Type 1` or `Extension Type 7->1`) for an
/// arbitrary 4-byte `feature_tag` in raw `GSUB` table bytes.
pub fn lookupFeatureSingle(gsub: []const u8, feature_tag: u32, glyph_id: u16) ?u16 {
    var lookups: [max_lookups_per_group]u16 = @splat(0);
    var count: u8 = 0;
    const list_off = collectFeatureLookups(gsub, feature_tag, &lookups, &count) orelse return null;
    if (count == 0) return null;
    return applySingleLookupList(gsub, list_off, lookups[0..count], glyph_id);
}

/// Direct lookup of a LigatureSubst (`Type 4` or `Extension Type 7->4`) for an
/// arbitrary 4-byte `feature_tag` in raw `GSUB` table bytes.
pub fn lookupFeatureLigature(gsub: []const u8, feature_tag: u32, glyphs: []const u16) ?LigatureMatch {
    if (glyphs.len < 2) return null;
    var lookups: [max_lookups_per_group]u16 = @splat(0);
    var count: u8 = 0;
    const list_off = collectFeatureLookups(gsub, feature_tag, &lookups, &count) orelse return null;
    if (count == 0) return null;
    return applyLigatureLookupList(gsub, list_off, lookups[0..count], glyphs);
}

fn addUnique(buf: *[max_lookups_per_group]u16, count: *u8, idx: u16) void {
    for (buf[0..count.*]) |existing| {
        if (existing == idx) return;
    }
    if (count.* < max_lookups_per_group) {
        buf[count.*] = idx;
        count.* += 1;
    }
}

fn collectFeatureLookups(
    gsub: []const u8,
    feature_tag: u32,
    out_lookups: *[max_lookups_per_group]u16,
    out_count: *u8,
) ?usize {
    if (gsub.len < 10) return null;
    const rd = Reader.init(gsub);
    const major = rd.u16At(0) catch return null;
    const minor = rd.u16At(2) catch return null;
    if (major != 1 or minor > 1) return null;
    const feat_list_off: usize = rd.u16At(6) catch return null;
    const lookup_list_off: usize = rd.u16At(8) catch return null;
    if (feat_list_off > gsub.len or gsub.len - feat_list_off < 2 or lookup_list_off > gsub.len or gsub.len - lookup_list_off < 2) return null;

    const feat_count = rd.u16At(feat_list_off) catch return null;
    const lookup_total = rd.u16At(lookup_list_off) catch return null;
    var i: usize = 0;
    while (i < feat_count) : (i += 1) {
        const rec_off = feat_list_off + 2 + i * 6;
        const tag = rd.u32At(rec_off) catch break;
        const rel_off: usize = rd.u16At(rec_off + 4) catch break;
        if (tag != feature_tag) continue;
        const f_off = std.math.add(usize, feat_list_off, rel_off) catch continue;
        const l_count = rd.u16At(f_off + 2) catch continue;
        var j: usize = 0;
        while (j < l_count) : (j += 1) {
            const l_idx = rd.u16At(f_off + 4 + j * 2) catch break;
            if (l_idx >= lookup_total) continue;
            addUnique(out_lookups, out_count, l_idx);
        }
    }
    return lookup_list_off;
}

fn resolveSubtable(gsub: []const u8, lookup_type: u16, expected_type: u16, sub_off: usize) ?[]const u8 {
    if (sub_off >= gsub.len) return null;
    if (lookup_type == expected_type) {
        return gsub[sub_off..];
    }
    if (lookup_type == 7) {
        const rd = Reader.init(gsub);
        const ext_fmt = rd.u16At(sub_off) catch return null;
        const ext_type = rd.u16At(sub_off + 2) catch return null;
        const ext_rel: usize = rd.u32At(sub_off + 4) catch return null;
        if (ext_fmt != 1 or ext_type != expected_type) return null;
        const resolved = std.math.add(usize, sub_off, ext_rel) catch return null;
        if (resolved >= gsub.len) return null;
        return gsub[resolved..];
    }
    return null;
}

fn applySingleLookupList(gsub: []const u8, list_off: usize, lookups: []const u16, glyph_id: u16) ?u16 {
    const rd = Reader.init(gsub);
    var cur = glyph_id;
    var changed = false;

    for (lookups) |lookup_idx| {
        const rel_off: usize = rd.u16At(list_off + 2 + @as(usize, lookup_idx) * 2) catch continue;
        const lookup_off = std.math.add(usize, list_off, rel_off) catch continue;
        const lookup_type = rd.u16At(lookup_off) catch continue;
        const sub_count = rd.u16At(lookup_off + 4) catch continue;

        var s: usize = 0;
        while (s < sub_count) : (s += 1) {
            const sub_rel: usize = rd.u16At(lookup_off + 6 + s * 2) catch break;
            const sub_off = std.math.add(usize, lookup_off, sub_rel) catch continue;
            const sub = resolveSubtable(gsub, lookup_type, 1, sub_off) orelse continue;
            if (evalSingleSubst(sub, cur)) |mapped| {
                cur = mapped;
                changed = true;
                break;
            }
        }
    }
    return if (changed) cur else null;
}

fn evalSingleSubst(sub: []const u8, glyph_id: u16) ?u16 {
    const rd = Reader.init(sub);
    const fmt = rd.u16At(0) catch return null;
    const cov_off: usize = rd.u16At(2) catch return null;
    if (cov_off >= sub.len) return null;
    const cov_idx = kern.lookupCoverage(sub[cov_off..], glyph_id) orelse return null;

    if (fmt == 1) {
        const delta = rd.i16At(4) catch return null;
        const sum: i32 = @as(i32, glyph_id) + @as(i32, delta);
        return @intCast(@as(u16, @truncate(@as(u32, @bitCast(sum)))));
    }
    if (fmt == 2) {
        const count: usize = rd.u16At(4) catch return null;
        if (cov_idx >= count) return null;
        return rd.u16At(6 + cov_idx * 2) catch null;
    }
    return null;
}

fn applyLigatureLookupList(gsub: []const u8, list_off: usize, lookups: []const u16, glyphs: []const u16) ?LigatureMatch {
    const rd = Reader.init(gsub);

    for (lookups) |lookup_idx| {
        const rel_off: usize = rd.u16At(list_off + 2 + @as(usize, lookup_idx) * 2) catch continue;
        const lookup_off = std.math.add(usize, list_off, rel_off) catch continue;
        const lookup_type = rd.u16At(lookup_off) catch continue;
        const sub_count = rd.u16At(lookup_off + 4) catch continue;

        var s: usize = 0;
        while (s < sub_count) : (s += 1) {
            const sub_rel: usize = rd.u16At(lookup_off + 6 + s * 2) catch break;
            const sub_off = std.math.add(usize, lookup_off, sub_rel) catch continue;
            const sub = resolveSubtable(gsub, lookup_type, 4, sub_off) orelse continue;
            if (evalLigatureSubst(sub, glyphs)) |m| {
                return m;
            }
        }
    }
    return null;
}

fn evalLigatureSubst(sub: []const u8, glyphs: []const u16) ?LigatureMatch {
    if (glyphs.len < 2) return null;
    const rd = Reader.init(sub);
    const fmt = rd.u16At(0) catch return null;
    if (fmt != 1) return null;
    const cov_off: usize = rd.u16At(2) catch return null;
    const lig_set_count: usize = rd.u16At(4) catch return null;
    if (cov_off >= sub.len) return null;

    const cov_idx = kern.lookupCoverage(sub[cov_off..], glyphs[0]) orelse return null;
    if (cov_idx >= lig_set_count) return null;

    const set_off: usize = rd.u16At(6 + cov_idx * 2) catch return null;
    if (set_off + 2 > sub.len) return null;
    const lig_count: usize = rd.u16At(set_off) catch return null;

    var i: usize = 0;
    while (i < lig_count) : (i += 1) {
        const lig_rel: usize = rd.u16At(set_off + 2 + i * 2) catch break;
        const lig_off = std.math.add(usize, set_off, lig_rel) catch continue;
        const lig_gid = rd.u16At(lig_off) catch continue;
        const comp_count: usize = rd.u16At(lig_off + 2) catch continue;
        if (comp_count < 2 or comp_count > glyphs.len) continue;

        var matched = true;
        var c: usize = 1;
        while (c < comp_count) : (c += 1) {
            const expected_gid = rd.u16At(lig_off + 4 + (c - 1) * 2) catch {
                matched = false;
                break;
            };
            if (glyphs[c] != expected_gid) {
                matched = false;
                break;
            }
        }
        if (matched) {
            return .{
                .ligature_glyph = lig_gid,
                .consumed = comp_count,
            };
        }
    }
    return null;
}

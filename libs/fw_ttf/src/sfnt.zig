//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounds-checked SFNT & TrueType Collection (`ttcf`) directory parser and
//! required core table decoders (`head`, `hhea`, `maxp`, `hmtx`, `loca`, `OS/2`).

const std = @import("std");
const r = @import("reader.zig");

pub const Error = r.Error;
pub const Reader = r.Reader;

pub const tag_ttcf = r.tagU32("ttcf");
pub const tag_true = r.tagU32("true");
pub const tag_typ1 = r.tagU32("typ1");
pub const tag_otto = r.tagU32("OTTO");
pub const sfnt_version_truetype: u32 = 0x00010000;

pub const tag_head = r.tagU32("head");
pub const tag_hhea = r.tagU32("hhea");
pub const tag_hmtx = r.tagU32("hmtx");
pub const tag_maxp = r.tagU32("maxp");
pub const tag_loca = r.tagU32("loca");
pub const tag_glyf = r.tagU32("glyf");
pub const tag_cmap = r.tagU32("cmap");
pub const tag_kern = r.tagU32("kern");
pub const tag_gpos = r.tagU32("GPOS");
pub const tag_gsub = r.tagU32("GSUB");
pub const tag_vhea = r.tagU32("vhea");
pub const tag_vmtx = r.tagU32("vmtx");
pub const tag_os2 = r.tagU32("OS/2");

/// Font-unit bounding box (`y` increases upward in font space).
pub const BBox = struct {
    x0: i16,
    y0: i16,
    x1: i16,
    y1: i16,
};

/// Font-wide vertical metrics in font units (from `hhea`).
pub const VMetrics = struct {
    ascent: i16,
    descent: i16,
    line_gap: i16,
};

/// Optional typographic & Windows metrics from `OS/2`.
pub const Os2Metrics = struct {
    typo_ascent: i16,
    typo_descent: i16,
    typo_line_gap: i16,
    win_ascent: u16,
    win_descent: u16,
};

/// Per-glyph horizontal metrics in font units (from `hmtx`).
pub const HMetrics = struct {
    advance_width: u16,
    left_side_bearing: i16,
};

/// Per-glyph vertical metrics in font units (from `vmtx`).
pub const GlyphVMetrics = struct {
    advance_height: u16,
    top_side_bearing: i16,
};

/// Parsed `vhea` table summary.
pub const Vhea = struct {
    ascent: i16,
    descent: i16,
    line_gap: i16,
    advance_height_max: u16,
    num_of_long_ver_metrics: u16,
};

/// Parsed `head` table summary.
pub const Head = struct {
    units_per_em: u16,
    bbox: BBox,
    index_to_loc_format: i16,
};

/// Parsed `hhea` table summary.
pub const Hhea = struct {
    vmetrics: VMetrics,
    advance_width_max: u16,
    number_of_h_metrics: u16,
};

/// Parsed `maxp` table summary.
pub const Maxp = struct {
    num_glyphs: u16,
};

/// Byte slice range inside the `glyf` table for one glyph.
pub const GlyphRange = struct {
    start: usize,
    end: usize,

    pub inline fn isEmpty(self: GlyphRange) bool {
        return self.start == self.end;
    }
};

/// Return true if `ver` is a recognized single-font SFNT scaler version.
pub fn isValidSfntVersion(ver: u32) bool {
    return ver == sfnt_version_truetype or
        ver == tag_true or
        ver == tag_typ1 or
        ver == tag_otto;
}

/// Return how many fonts are declared in a 12-byte SFNT or `ttcf` header
/// without requiring the full collection slice (for legacy length-free C APIs).
pub fn getNumberOfFontsHeader(header: *const [12]u8) u32 {
    const rd = Reader.init(header);
    const magic = rd.u32At(0) catch return 0;
    if (isValidSfntVersion(magic)) return 1;
    if (magic == tag_ttcf) {
        const version = rd.u32At(4) catch return 0;
        if (version != 0x00010000 and version != 0x00020000) return 0;
        return rd.u32At(8) catch 0;
    }
    return 0;
}

/// Return the byte offset of font `index` from a length-free pointer to an SFNT
/// or `ttcf` header/offset table (validates `index < numFonts` before reading
/// entry `12 + index * 4`).
pub fn getFontOffsetForIndexUnbounded(data: [*]const u8, index: u32) Error!u32 {
    const header = Reader.init(data[0..12]);
    const magic = try header.u32At(0);
    if (isValidSfntVersion(magic)) {
        if (index != 0) return error.InvalidHeader;
        return 0;
    }
    if (magic == tag_ttcf) {
        const version = try header.u32At(4);
        if (version != 0x00010000 and version != 0x00020000) return error.InvalidHeader;
        const count = try header.u32At(8);
        if (index >= count) return error.InvalidHeader;
        const scaled = std.math.mul(usize, @as(usize, index), 4) catch return error.InvalidHeader;
        const entry_off = std.math.add(usize, 12, scaled) catch return error.InvalidHeader;
        const need = std.math.add(usize, entry_off, 4) catch return error.InvalidHeader;
        return Reader.init(data[0..need]).u32At(entry_off);
    }
    return error.InvalidHeader;
}

/// Return how many fonts are contained in `data` (1 for single SFNT, `numFonts`
/// for a TrueType Collection `ttcf`, or 0 for unrecognized/truncated input).
pub fn getNumberOfFonts(data: []const u8) u32 {
    const rd = Reader.init(data);
    const magic = rd.u32At(0) catch return 0;
    if (isValidSfntVersion(magic)) return 1;
    if (magic == tag_ttcf) {
        const version = rd.u32At(4) catch return 0;
        if (version != 0x00010000 and version != 0x00020000) return 0;
        const count = rd.u32At(8) catch return 0;
        const table_bytes = std.math.mul(usize, @as(usize, count), 4) catch return 0;
        const end = std.math.add(usize, 12, table_bytes) catch return 0;
        if (end > data.len) return 0;
        return count;
    }
    return 0;
}

/// Return the byte offset of font `index` inside `data` (single SFNT or `ttcf`).
pub fn getFontOffsetForIndex(data: []const u8, index: u32) Error!u32 {
    const rd = Reader.init(data);
    const magic = rd.u32At(0) catch return error.InvalidHeader;
    if (isValidSfntVersion(magic)) {
        if (index != 0) return error.InvalidHeader;
        return 0;
    }
    if (magic == tag_ttcf) {
        const version = rd.u32At(4) catch return error.InvalidHeader;
        if (version != 0x00010000 and version != 0x00020000) return error.InvalidHeader;
        const count = rd.u32At(8) catch return error.InvalidHeader;
        if (index >= count) return error.InvalidHeader;
        const scaled = std.math.mul(usize, @as(usize, index), 4) catch return error.InvalidHeader;
        const entry_off = std.math.add(usize, 12, scaled) catch return error.InvalidHeader;
        const font_off = rd.u32At(entry_off) catch return error.UnexpectedEof;
        if (@as(usize, font_off) >= data.len) return error.InvalidHeader;
        return font_off;
    }
    return error.InvalidHeader;
}

/// Validate that the SFNT offset table, full table directory, and every
/// declared table extent `[offset, offset + length)` stay inside `data`.
/// Also validates table-internal headers (`cmap`, `head`, `maxp`), subsuming
/// the legacy `ra8_stbtt_sfnt_dir_in_bounds` contract.
pub fn sfntDirInBounds(data: []const u8, font_offset: u32) bool {
    const rd = Reader.init(data);
    const start: usize = font_offset;
    const version = rd.u32At(start) catch return false;
    if (!isValidSfntVersion(version)) return false;
    const num_tables = rd.u16At(start + 4) catch return false;
    const dir_bytes = std.math.mul(usize, @as(usize, num_tables), 16) catch return false;
    const dir_start = std.math.add(usize, start, 12) catch return false;
    const dir_end = std.math.add(usize, dir_start, dir_bytes) catch return false;
    if (dir_end > data.len) return false;

    var i: usize = 0;
    while (i < num_tables) : (i += 1) {
        const rec = dir_start + i * 16;
        const tag = rd.u32At(rec) catch return false;
        const t_off: usize = rd.u32At(rec + 8) catch return false;
        const t_len: usize = rd.u32At(rec + 12) catch return false;
        const t_end = std.math.add(usize, t_off, t_len) catch return false;
        if (t_end > data.len) return false;

        if (tag == tag_cmap) {
            if (t_len < 4) return false;
            const sub_tables = rd.u16At(t_off + 2) catch return false;
            const sub_bytes = std.math.mul(usize, @as(usize, sub_tables), 8) catch return false;
            const sub_end = std.math.add(usize, t_off + 4, sub_bytes) catch return false;
            if (sub_end > t_end) return false;
        } else if (tag == tag_head) {
            if (t_len < 54) return false;
        } else if (tag == tag_maxp) {
            if (t_len < 6) return false;
        }
    }
    return true;
}

/// Core table slices extracted and bounds-validated from an SFNT font.
pub const Tables = struct {
    head: []const u8,
    hhea: []const u8,
    hmtx: []const u8,
    maxp: []const u8,
    loca: []const u8,
    glyf: []const u8,
    cmap: []const u8,
    kern: ?[]const u8 = null,
    gpos: ?[]const u8 = null,
    gsub: ?[]const u8 = null,
    vhea: ?[]const u8 = null,
    vmtx: ?[]const u8 = null,
    os2: ?[]const u8 = null,
};

/// Parse and bounds-validate the SFNT table directory at `font_offset`.
pub fn parseTables(data: []const u8, font_offset: u32) Error!Tables {
    const rd = Reader.init(data);
    const start: usize = font_offset;
    const version = rd.u32At(start) catch return error.InvalidHeader;
    if (!isValidSfntVersion(version)) return error.InvalidHeader;
    if (version == tag_otto) return error.UnsupportedFormat;

    const num_tables = rd.u16At(start + 4) catch return error.InvalidHeader;
    const dir_start = std.math.add(usize, start, 12) catch return error.InvalidHeader;
    const dir_bytes = std.math.mul(usize, @as(usize, num_tables), 16) catch return error.InvalidHeader;
    const dir_end = std.math.add(usize, dir_start, dir_bytes) catch return error.InvalidHeader;
    if (dir_end > data.len) return error.UnexpectedEof;

    var head: ?[]const u8 = null;
    var hhea: ?[]const u8 = null;
    var hmtx: ?[]const u8 = null;
    var maxp: ?[]const u8 = null;
    var loca: ?[]const u8 = null;
    var glyf: ?[]const u8 = null;
    var cmap: ?[]const u8 = null;
    var kern: ?[]const u8 = null;
    var gpos: ?[]const u8 = null;
    var gsub: ?[]const u8 = null;
    var vhea: ?[]const u8 = null;
    var vmtx: ?[]const u8 = null;
    var os2: ?[]const u8 = null;

    var i: usize = 0;
    while (i < num_tables) : (i += 1) {
        const rec = dir_start + i * 16;
        const tag = try rd.u32At(rec);
        const t_off: usize = try rd.u32At(rec + 8);
        const t_len: usize = try rd.u32At(rec + 12);
        const slice = rd.sliceAt(t_off, t_len) catch return error.InvalidTable;

        if (tag == tag_head) {
            head = slice;
        } else if (tag == tag_hhea) {
            hhea = slice;
        } else if (tag == tag_hmtx) {
            hmtx = slice;
        } else if (tag == tag_maxp) {
            maxp = slice;
        } else if (tag == tag_loca) {
            loca = slice;
        } else if (tag == tag_glyf) {
            glyf = slice;
        } else if (tag == tag_cmap) {
            cmap = slice;
        } else if (tag == tag_kern) {
            kern = slice;
        } else if (tag == tag_gpos) {
            gpos = slice;
        } else if (tag == tag_gsub) {
            gsub = slice;
        } else if (tag == tag_vhea) {
            vhea = slice;
        } else if (tag == tag_vmtx) {
            vmtx = slice;
        } else if (tag == tag_os2) {
            os2 = slice;
        }
    }

    return .{
        .head = head orelse return error.MissingRequiredTable,
        .hhea = hhea orelse return error.MissingRequiredTable,
        .hmtx = hmtx orelse return error.MissingRequiredTable,
        .maxp = maxp orelse return error.MissingRequiredTable,
        .loca = loca orelse return error.MissingRequiredTable,
        .glyf = glyf orelse return error.MissingRequiredTable,
        .cmap = cmap orelse return error.MissingRequiredTable,
        .kern = kern,
        .gpos = gpos,
        .gsub = gsub,
        .vhea = vhea,
        .vmtx = vmtx,
        .os2 = os2,
    };
}

/// Find an arbitrary SFNT table slice by 4-byte tag.
pub fn findTable(data: []const u8, font_offset: u32, target_tag: u32) ?[]const u8 {
    const rd = Reader.init(data);
    const start: usize = font_offset;
    const version = rd.u32At(start) catch return null;
    if (!isValidSfntVersion(version)) return null;
    const num_tables = rd.u16At(start + 4) catch return null;
    const dir_start = std.math.add(usize, start, 12) catch return null;
    const dir_bytes = std.math.mul(usize, @as(usize, num_tables), 16) catch return null;
    const dir_end = std.math.add(usize, dir_start, dir_bytes) catch return null;
    if (dir_end > data.len) return null;

    var i: usize = 0;
    while (i < num_tables) : (i += 1) {
        const rec = dir_start + i * 16;
        const tag = rd.u32At(rec) catch return null;
        if (tag == target_tag) {
            const t_off: usize = rd.u32At(rec + 8) catch return null;
            const t_len: usize = rd.u32At(rec + 12) catch return null;
            return rd.sliceAt(t_off, t_len) catch null;
        }
    }
    return null;
}

pub fn parseHead(head_bytes: []const u8) Error!Head {
    if (head_bytes.len < 54) return error.InvalidTable;
    const rd = Reader.init(head_bytes);
    const units_per_em = try rd.u16At(18);
    if (units_per_em == 0) return error.InvalidTable;
    const x_min = try rd.i16At(36);
    const y_min = try rd.i16At(38);
    const x_max = try rd.i16At(40);
    const y_max = try rd.i16At(42);
    const loc_fmt = try rd.i16At(50);
    if (loc_fmt != 0 and loc_fmt != 1) return error.InvalidTable;
    return .{
        .units_per_em = units_per_em,
        .bbox = .{ .x0 = x_min, .y0 = y_min, .x1 = x_max, .y1 = y_max },
        .index_to_loc_format = loc_fmt,
    };
}

pub fn parseHhea(hhea_bytes: []const u8) Error!Hhea {
    if (hhea_bytes.len < 36) return error.InvalidTable;
    const rd = Reader.init(hhea_bytes);
    const ascent = try rd.i16At(4);
    const descent = try rd.i16At(6);
    const line_gap = try rd.i16At(8);
    const adv_max = try rd.u16At(10);
    const num_h_metrics = try rd.u16At(34);
    if (num_h_metrics == 0) return error.InvalidTable;
    return .{
        .vmetrics = .{
            .ascent = ascent,
            .descent = descent,
            .line_gap = line_gap,
        },
        .advance_width_max = adv_max,
        .number_of_h_metrics = num_h_metrics,
    };
}

pub fn parseMaxp(maxp_bytes: []const u8) Error!Maxp {
    if (maxp_bytes.len < 6) return error.InvalidTable;
    const rd = Reader.init(maxp_bytes);
    const num_glyphs = try rd.u16At(4);
    if (num_glyphs == 0) return error.InvalidTable;
    return .{ .num_glyphs = num_glyphs };
}

pub fn parseOs2(os2_bytes: []const u8) ?Os2Metrics {
    if (os2_bytes.len < 78) return null;
    const rd = Reader.init(os2_bytes);
    return .{
        .typo_ascent = rd.i16At(68) catch return null,
        .typo_descent = rd.i16At(70) catch return null,
        .typo_line_gap = rd.i16At(72) catch return null,
        .win_ascent = rd.u16At(74) catch return null,
        .win_descent = rd.u16At(76) catch return null,
    };
}

/// Validate that `hmtx` and `loca` have sufficient bytes for the declared glyph counts.
pub fn validateHmtxAndLoca(
    hmtx_bytes: []const u8,
    loca_bytes: []const u8,
    num_h_metrics: u16,
    num_glyphs: u16,
    index_to_loc_format: i16,
) Error!void {
    const min_hmtx = @as(usize, num_h_metrics) * 4;
    if (hmtx_bytes.len < min_hmtx) return error.InvalidTable;

    const entries = @as(usize, num_glyphs) + 1;
    const min_loca = if (index_to_loc_format == 0) entries * 2 else entries * 4;
    if (loca_bytes.len < min_loca) return error.InvalidTable;
}

/// Look up horizontal advance width and left side bearing in `hmtx`.
pub fn glyphHMetrics(
    hmtx_bytes: []const u8,
    num_h_metrics: u16,
    num_glyphs: u16,
    glyph_id: u16,
) HMetrics {
    if (num_h_metrics == 0 or glyph_id >= num_glyphs) {
        return .{ .advance_width = 0, .left_side_bearing = 0 };
    }
    const rd = Reader.init(hmtx_bytes);
    if (glyph_id < num_h_metrics) {
        const base = @as(usize, glyph_id) * 4;
        return .{
            .advance_width = rd.u16At(base) catch 0,
            .left_side_bearing = rd.i16At(base + 2) catch 0,
        };
    }
    const last_adv_off = @as(usize, num_h_metrics - 1) * 4;
    const adv = rd.u16At(last_adv_off) catch 0;
    const lsb_off = @as(usize, num_h_metrics) * 4 + @as(usize, glyph_id - num_h_metrics) * 2;
    const lsb = rd.i16At(lsb_off) catch 0;
    return .{
        .advance_width = adv,
        .left_side_bearing = lsb,
    };
}

/// Resolve `[start, end)` byte offsets inside `glyf` for `glyph_id` via `loca`.
pub fn glyphByteRange(
    loca_bytes: []const u8,
    glyf_len: usize,
    index_to_loc_format: i16,
    num_glyphs: u16,
    glyph_id: u16,
) Error!GlyphRange {
    if (glyph_id >= num_glyphs) return error.InvalidGlyph;
    const rd = Reader.init(loca_bytes);
    const start: usize, const end: usize = if (index_to_loc_format == 0) blk: {
        const off = @as(usize, glyph_id) * 2;
        const s = @as(usize, try rd.u16At(off)) * 2;
        const e = @as(usize, try rd.u16At(off + 2)) * 2;
        break :blk .{ s, e };
    } else blk: {
        const off = @as(usize, glyph_id) * 4;
        const s: usize = try rd.u32At(off);
        const e: usize = try rd.u32At(off + 4);
        break :blk .{ s, e };
    };
    if (start > end or end > glyf_len) return error.InvalidTable;
    return .{ .start = start, .end = end };
}

/// Parse optional vertical header (`vhea`) table. Returns `null` if malformed.
pub fn parseVhea(vhea_bytes: []const u8) ?Vhea {
    if (vhea_bytes.len < 36) return null;
    const rd = Reader.init(vhea_bytes);
    const num_ver = rd.u16At(34) catch return null;
    if (num_ver == 0) return null;
    return .{
        .ascent = rd.i16At(4) catch return null,
        .descent = rd.i16At(6) catch return null,
        .line_gap = rd.i16At(8) catch return null,
        .advance_height_max = rd.u16At(10) catch return null,
        .num_of_long_ver_metrics = num_ver,
    };
}

/// Look up vertical advance height and top side bearing for `glyph_id` from `vmtx`.
pub fn glyphVMetrics(
    vmtx_bytes: []const u8,
    num_v_metrics: u16,
    num_glyphs: u16,
    glyph_id: u16,
    fallback_advance: u16,
) GlyphVMetrics {
    if (glyph_id >= num_glyphs or num_v_metrics == 0) {
        return .{ .advance_height = fallback_advance, .top_side_bearing = 0 };
    }
    const rd = Reader.init(vmtx_bytes);
    if (glyph_id < num_v_metrics) {
        const off = @as(usize, glyph_id) * 4;
        return .{
            .advance_height = rd.u16At(off) catch fallback_advance,
            .top_side_bearing = rd.i16At(off + 2) catch 0,
        };
    }
    const last_adv_off = @as(usize, num_v_metrics - 1) * 4;
    const adv = rd.u16At(last_adv_off) catch fallback_advance;
    const tsb_off = @as(usize, num_v_metrics) * 4 + @as(usize, glyph_id - num_v_metrics) * 2;
    const tsb = rd.i16At(tsb_off) catch 0;
    return .{
        .advance_height = adv,
        .top_side_bearing = tsb,
    };
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Catalog and metadata for the curated font assets owned by `fw_fonts`.

const std = @import("std");

/// Identifiers for bundled TrueType font assets in `fw_fonts`.
pub const FontId = enum {
    literata_regular,
    literata_latin1,
    ui_sans_regular,
    ui_sans_bold,
};

/// Metadata describing one curated TrueType asset in `fw_fonts`.
pub const FontSpec = struct {
    id: FontId,
    /// Relative path inside the `fw_fonts` asset directory.
    rel_path: []const u8,
    /// Display family name tracked for font licensing and lookup.
    family: []const u8,
    /// License notice file alongside the font assets.
    license_rel_path: []const u8,
    bold: bool,
};

/// Zig `@embedFile` module exposing the baked Latin-1 fallback symbols.
pub const baked_zig_module = "literata_latin1.zig";
/// Exported symbol name of the baked Latin-1 byte array.
pub const baked_symbol_name = "g_ra8_font_literata_latin1";
/// Exported symbol name of the baked Latin-1 byte length.
pub const baked_length_symbol_name = "g_ra8_font_literata_latin1_len";

/// Complete ordered catalog of bundled font assets.
pub const all_fonts = [_]FontSpec{
    .{
        .id = .literata_regular,
        .rel_path = "Literata-Regular.ttf",
        .family = "Literata",
        .license_rel_path = "Literata-OFL.txt",
        .bold = false,
    },
    .{
        .id = .literata_latin1,
        .rel_path = "literata_latin1.ttf",
        .family = "Literata",
        .license_rel_path = "Literata-OFL.txt",
        .bold = false,
    },
    .{
        .id = .ui_sans_regular,
        .rel_path = "RA8UISans/RA8UISans-Regular.ttf",
        .family = "RA8UISans",
        .license_rel_path = "DejaVu-LICENSE.txt",
        .bold = false,
    },
    .{
        .id = .ui_sans_bold,
        .rel_path = "RA8UISans/RA8UISans-Bold.ttf",
        .family = "RA8UISans",
        .license_rel_path = "DejaVu-LICENSE.txt",
        .bold = true,
    },
};

/// Returns the catalog specification for `id`.
pub fn spec(id: FontId) FontSpec {
    for (all_fonts) |entry| {
        if (entry.id == id) return entry;
    }
    unreachable;
}

/// Finds a catalog entry matching `rel_path` (exact match within the asset tree).
pub fn findByPath(rel_path: []const u8) ?FontSpec {
    for (all_fonts) |entry| {
        if (std.mem.eql(u8, entry.rel_path, rel_path)) return entry;
    }
    return null;
}

/// Returns true if `bytes` begins with a standard TrueType or OpenType sfnt tag.
pub fn isSfntHeader(bytes: []const u8) bool {
    if (bytes.len < 4) return false;
    const tag: [4]u8 = bytes[0..4].*;
    return std.mem.eql(u8, &tag, &.{ 0x00, 0x01, 0x00, 0x00 }) or
        std.mem.eql(u8, &tag, "OTTO") or
        std.mem.eql(u8, &tag, "true");
}

test "isSfntHeader recognizes TrueType, OpenType, and Apple true tags" {
    try std.testing.expect(isSfntHeader(&.{ 0x00, 0x01, 0x00, 0x00, 0x00 }));
    try std.testing.expect(isSfntHeader("OTTO\x00"));
    try std.testing.expect(isSfntHeader("true"));
    try std.testing.expect(!isSfntHeader("OT"));
    try std.testing.expect(!isSfntHeader("FAKE"));
}

test "spec and findByPath round-trip every catalog entry" {
    for (all_fonts) |entry| {
        try std.testing.expectEqual(entry.id, spec(entry.id).id);
        const found = findByPath(entry.rel_path) orelse return error.TestUnexpectedResult;
        try std.testing.expectEqual(entry.id, found.id);
    }
    try std.testing.expectEqual(@as(?FontSpec, null), findByPath("nonexistent.ttf"));
}

const fonts = @This();

test "every FontId has a unique entry and non-empty metadata" {
    const ids = std.meta.tags(fonts.FontId);
    try std.testing.expectEqual(ids.len, fonts.all_fonts.len);
    for (ids, 0..) |id, idx| {
        const entry = fonts.spec(id);
        try std.testing.expectEqual(id, entry.id);
        try std.testing.expect(entry.rel_path.len > 0);
        try std.testing.expect(entry.family.len > 0);
        try std.testing.expect(entry.license_rel_path.len > 0);
        for (ids[idx + 1 ..]) |other_id| {
            const other = fonts.spec(other_id);
            try std.testing.expect(!std.mem.eql(u8, entry.rel_path, other.rel_path));
        }
    }
}

test "findByPath resolves bundled font paths and rejects unknown ones" {
    const latin1 = fonts.findByPath("literata_latin1.ttf").?;
    try std.testing.expectEqual(fonts.FontId.literata_latin1, latin1.id);
    try std.testing.expect(!latin1.bold);

    const ui_bold = fonts.findByPath("RA8UISans/RA8UISans-Bold.ttf").?;
    try std.testing.expectEqual(fonts.FontId.ui_sans_bold, ui_bold.id);
    try std.testing.expect(ui_bold.bold);

    try std.testing.expect(fonts.findByPath("does_not_exist.ttf") == null);
}

test "baked font module and symbol identifiers match literata_latin1.zig" {
    try std.testing.expectEqualStrings("literata_latin1.zig", fonts.baked_zig_module);
    try std.testing.expectEqualStrings("g_ra8_font_literata_latin1", fonts.baked_symbol_name);
    try std.testing.expectEqualStrings("g_ra8_font_literata_latin1_len", fonts.baked_length_symbol_name);
}

test "isSfntHeader recognizes TrueType/OTF magic bytes and rejects short or invalid inputs" {
    try std.testing.expect(fonts.isSfntHeader(&.{ 0x00, 0x01, 0x00, 0x00, 0x00 }));
    try std.testing.expect(fonts.isSfntHeader("OTTO\x00\x0c"));
    try std.testing.expect(fonts.isSfntHeader("true\x00\x0c"));
    try std.testing.expect(!fonts.isSfntHeader("OT"));
    try std.testing.expect(!fonts.isSfntHeader("NOTF\x00"));
}

test "findByPath enforces exact case/separator boundaries and isSfntHeader handles empty/short slices" {
    try std.testing.expect(fonts.findByPath("") == null);
    try std.testing.expect(fonts.findByPath("LITERATA_LATIN1.TTF") == null);
    try std.testing.expect(fonts.findByPath("./literata_latin1.ttf") == null);
    try std.testing.expect(fonts.findByPath("RA8UISans\\RA8UISans-Bold.ttf") == null);
    try std.testing.expect(!fonts.isSfntHeader(""));
    try std.testing.expect(!fonts.isSfntHeader("\x00\x01\x00"));
    try std.testing.expect(fonts.isSfntHeader(&.{ 0x00, 0x01, 0x00, 0x00 }));
    try std.testing.expect(fonts.isSfntHeader("OTTO"));
    try std.testing.expect(fonts.isSfntHeader("true"));
    try std.testing.expect(!fonts.isSfntHeader("otto"));
    try std.testing.expect(!fonts.isSfntHeader("ttcf"));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for OpenType `GPOS` full PairPosition / `vkrn` vertical kerning,
//! `GSUB` ligatures (`liga`/`dlig`), vertical alternates (`vert`/`vrt2`),
//! `ExtensionSubst` (Type 7), and `vhea`/`vmtx` vertical metrics (RA8FW-1772).

const std = @import("std");
const ttf = @import("fw_ttf");

fn appendU16(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: u16) !void {
    try list.appendSlice(alloc, &.{ @intCast((v >> 8) & 0xFF), @intCast(v & 0xFF) });
}

fn appendI16(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: i16) !void {
    try appendU16(list, alloc, @bitCast(v));
}

fn appendU32(list: *std.ArrayList(u8), alloc: std.mem.Allocator, v: u32) !void {
    try list.appendSlice(alloc, &.{
        @intCast((v >> 24) & 0xFF),
        @intCast((v >> 16) & 0xFF),
        @intCast((v >> 8) & 0xFF),
        @intCast(v & 0xFF),
    });
}

test "GSUB ligatures (liga/dlig), vertical substitution (vert/vrt2), and ExtensionSubst (Type 7)" {
    const alloc = std.testing.allocator;

    var gsub: std.ArrayList(u8) = .empty;
    defer gsub.deinit(alloc);

    const feat_list_off: u16 = 12;
    const lookup_list_off: u16 = 62;

    try appendU16(&gsub, alloc, 1);
    try appendU16(&gsub, alloc, 0);
    try appendU16(&gsub, alloc, 10);
    try appendU16(&gsub, alloc, feat_list_off);
    try appendU16(&gsub, alloc, lookup_list_off);

    try appendU16(&gsub, alloc, 0); // ScriptList

    try appendU16(&gsub, alloc, 4);
    try gsub.appendSlice(alloc, "dlig");
    try appendU16(&gsub, alloc, 26 + 0 * 6);
    try gsub.appendSlice(alloc, "liga");
    try appendU16(&gsub, alloc, 26 + 1 * 6);
    try gsub.appendSlice(alloc, "vert");
    try appendU16(&gsub, alloc, 26 + 2 * 6);
    try gsub.appendSlice(alloc, "vrt2");
    try appendU16(&gsub, alloc, 26 + 3 * 6);

    for ([_]u16{ 1, 0, 2, 3 }) |lidx| {
        try appendU16(&gsub, alloc, 0);
        try appendU16(&gsub, alloc, 1);
        try appendU16(&gsub, alloc, lidx);
    }
    try std.testing.expectEqual(@as(usize, lookup_list_off), gsub.items.len);

    // Lookup 0: Type 4 LigatureSubst ([2,3,4]->11, [2,3]->10, [2,5]->12)
    var l0: std.ArrayList(u8) = .empty;
    defer l0.deinit(alloc);
    try appendU16(&l0, alloc, 4);
    try appendU16(&l0, alloc, 0);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 8);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 8);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 14);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 2);
    try appendU16(&l0, alloc, 3);
    try appendU16(&l0, alloc, 8);
    try appendU16(&l0, alloc, 16);
    try appendU16(&l0, alloc, 22);
    try appendU16(&l0, alloc, 11);
    try appendU16(&l0, alloc, 3);
    try appendU16(&l0, alloc, 3);
    try appendU16(&l0, alloc, 4);
    try appendU16(&l0, alloc, 10);
    try appendU16(&l0, alloc, 2);
    try appendU16(&l0, alloc, 3);
    try appendU16(&l0, alloc, 12);
    try appendU16(&l0, alloc, 2);
    try appendU16(&l0, alloc, 5);

    // Lookup 1: Type 7 ExtensionSubst -> Type 4 LigatureSubst ([6,7]->13)
    var l1: std.ArrayList(u8) = .empty;
    defer l1.deinit(alloc);
    try appendU16(&l1, alloc, 7);
    try appendU16(&l1, alloc, 0);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 8);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 4);
    try appendU32(&l1, alloc, 8);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 8);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 14);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 6);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 4);
    try appendU16(&l1, alloc, 13);
    try appendU16(&l1, alloc, 2);
    try appendU16(&l1, alloc, 7);

    // Lookup 2: Type 1 SingleSubst Format 2 (20->120, 21->121)
    var l2: std.ArrayList(u8) = .empty;
    defer l2.deinit(alloc);
    try appendU16(&l2, alloc, 1);
    try appendU16(&l2, alloc, 0);
    try appendU16(&l2, alloc, 1);
    try appendU16(&l2, alloc, 8);
    try appendU16(&l2, alloc, 2);
    try appendU16(&l2, alloc, 10);
    try appendU16(&l2, alloc, 2);
    try appendU16(&l2, alloc, 120);
    try appendU16(&l2, alloc, 121);
    try appendU16(&l2, alloc, 2);
    try appendU16(&l2, alloc, 1);
    try appendU16(&l2, alloc, 20);
    try appendU16(&l2, alloc, 21);
    try appendU16(&l2, alloc, 0);

    // Lookup 3: Type 7 Extension -> Type 1 SingleSubst Format 1 (delta +200 for 21..22)
    var l3: std.ArrayList(u8) = .empty;
    defer l3.deinit(alloc);
    try appendU16(&l3, alloc, 7);
    try appendU16(&l3, alloc, 0);
    try appendU16(&l3, alloc, 1);
    try appendU16(&l3, alloc, 8);
    try appendU16(&l3, alloc, 1);
    try appendU16(&l3, alloc, 1);
    try appendU32(&l3, alloc, 8);
    try appendU16(&l3, alloc, 1);
    try appendU16(&l3, alloc, 6);
    try appendI16(&l3, alloc, 200);
    try appendU16(&l3, alloc, 1);
    try appendU16(&l3, alloc, 2);
    try appendU16(&l3, alloc, 21);
    try appendU16(&l3, alloc, 22);

    const o0: u16 = 10;
    const o1: u16 = o0 + @as(u16, @intCast(l0.items.len));
    const o2: u16 = o1 + @as(u16, @intCast(l1.items.len));
    const o3: u16 = o2 + @as(u16, @intCast(l2.items.len));
    try appendU16(&gsub, alloc, 4);
    try appendU16(&gsub, alloc, o0);
    try appendU16(&gsub, alloc, o1);
    try appendU16(&gsub, alloc, o2);
    try appendU16(&gsub, alloc, o3);
    try gsub.appendSlice(alloc, l0.items);
    try gsub.appendSlice(alloc, l1.items);
    try gsub.appendSlice(alloc, l2.items);
    try gsub.appendSlice(alloc, l3.items);

    const g = ttf.Gsub.init(gsub.items);
    try std.testing.expect(g.hasLigatures());
    try std.testing.expect(g.hasVertical());
    try std.testing.expect(g.hasFeature(ttf.gsub_mod.tag_liga));
    try std.testing.expect(g.hasFeature(ttf.gsub_mod.tag_vert));
    try std.testing.expect(g.hasFeature(ttf.gsub_mod.tag_vrt2));

    const m3 = g.substituteLigature(&.{ 2, 3, 4, 9 }, false).?;
    try std.testing.expectEqual(@as(u16, 11), m3.ligature_glyph);
    try std.testing.expectEqual(@as(usize, 3), m3.consumed);

    const m2 = g.substituteLigature(&.{ 2, 3, 9 }, false).?;
    try std.testing.expectEqual(@as(u16, 10), m2.ligature_glyph);
    try std.testing.expectEqual(@as(usize, 2), m2.consumed);

    try std.testing.expectEqual(@as(?ttf.LigatureMatch, null), g.substituteLigature(&.{ 6, 7 }, false));
    const md = g.substituteLigature(&.{ 6, 7 }, true).?;
    try std.testing.expectEqual(@as(u16, 13), md.ligature_glyph);
    try std.testing.expectEqual(@as(usize, 2), md.consumed);

    const input = [_]u16{ 1, 2, 3, 4, 2, 5, 6, 7, 8 };
    var out_std: [16]u16 = undefined;
    const n_std = g.applyLigatures(&input, &out_std, false);
    try std.testing.expectEqualSlices(u16, &.{ 1, 11, 12, 6, 7, 8 }, out_std[0..n_std]);

    var out_all: [16]u16 = undefined;
    const n_all = g.applyLigatures(&input, &out_all, true);
    try std.testing.expectEqualSlices(u16, &.{ 1, 11, 12, 13, 8 }, out_all[0..n_all]);

    try std.testing.expectEqual(@as(u16, 120), g.substituteVertical(20, true));
    try std.testing.expectEqual(@as(u16, 221), g.substituteVertical(21, true));
    try std.testing.expectEqual(@as(u16, 222), g.substituteVertical(22, true));
    try std.testing.expectEqual(@as(u16, 121), g.substituteVertical(21, false));
    try std.testing.expectEqual(@as(u16, 222), g.substituteVertical(22, false));
    try std.testing.expectEqual(@as(u16, 99), g.substituteVertical(99, true));

    var vseq = [_]u16{ 20, 21, 22, 50 };
    g.applyVertical(&vseq, true);
    try std.testing.expectEqualSlices(u16, &.{ 120, 221, 222, 50 }, &vseq);
}

test "GPOS full PairPosition (ValueRecord1 + ValueRecord2), vkrn vertical kerning, and vhea/vmtx" {
    const alloc = std.testing.allocator;

    var gpos: std.ArrayList(u8) = .empty;
    defer gpos.deinit(alloc);

    const feat_off: u16 = 12;
    const lookup_off: u16 = 38;
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 10);
    try appendU16(&gpos, alloc, feat_off);
    try appendU16(&gpos, alloc, lookup_off);
    try appendU16(&gpos, alloc, 0);

    try appendU16(&gpos, alloc, 2);
    try gpos.appendSlice(alloc, "kern");
    try appendU16(&gpos, alloc, 14);
    try gpos.appendSlice(alloc, "vkrn");
    try appendU16(&gpos, alloc, 20);
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 0);
    try appendU16(&gpos, alloc, 1);
    try appendU16(&gpos, alloc, 1);
    try std.testing.expectEqual(@as(usize, lookup_off), gpos.items.len);

    var l0: std.ArrayList(u8) = .empty;
    defer l0.deinit(alloc);
    try appendU16(&l0, alloc, 2);
    try appendU16(&l0, alloc, 0);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 8);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 12);
    try appendU16(&l0, alloc, 0x0005);
    try appendU16(&l0, alloc, 0x0001);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 18);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 5);
    try appendU16(&l0, alloc, 1);
    try appendU16(&l0, alloc, 9);
    try appendI16(&l0, alloc, -10);
    try appendI16(&l0, alloc, -65);
    try appendI16(&l0, alloc, -5);

    var l1: std.ArrayList(u8) = .empty;
    defer l1.deinit(alloc);
    try appendU16(&l1, alloc, 2);
    try appendU16(&l1, alloc, 0);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 8);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 12);
    try appendU16(&l1, alloc, 0x0008);
    try appendU16(&l1, alloc, 0x0000);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 18);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 30);
    try appendU16(&l1, alloc, 1);
    try appendU16(&l1, alloc, 31);
    try appendI16(&l1, alloc, -120);

    const o0: u16 = 6;
    const o1: u16 = o0 + @as(u16, @intCast(l0.items.len));
    try appendU16(&gpos, alloc, 2);
    try appendU16(&gpos, alloc, o0);
    try appendU16(&gpos, alloc, o1);
    try gpos.appendSlice(alloc, l0.items);
    try gpos.appendSlice(alloc, l1.items);

    const kerner = ttf.kern_mod.Kerner.init(null, gpos.items);
    try std.testing.expectEqual(@as(i16, -65), kerner.glyphKernAdvance(5, 9));
    const pp = kerner.glyphPairPos(5, 9);
    try std.testing.expectEqual(@as(i16, -10), pp.x_placement1);
    try std.testing.expectEqual(@as(i16, -65), pp.x_advance1);
    try std.testing.expectEqual(@as(i16, -5), pp.x_placement2);
    try std.testing.expectEqual(@as(i16, -120), kerner.glyphVertKernAdvance(30, 31));
    try std.testing.expectEqual(@as(i16, 0), kerner.glyphVertKernAdvance(30, 32));

    // vhea + vmtx decoding
    var vhea_bytes: [36]u8 = @splat(0);
    vhea_bytes[35] = 2; // num_of_long_ver_metrics = 2
    const vh = ttf.sfnt.parseVhea(&vhea_bytes).?;
    try std.testing.expectEqual(@as(u16, 2), vh.num_of_long_ver_metrics);
    const vmtx_bytes = [_]u8{
        0x03, 0xE8, 0x00, 0x32, // gid 0: adv=1000, tsb=50
        0x04, 0x00, 0xFF, 0xF6, // gid 1: adv=1024, tsb=-10
        0x00, 0x14, // gid 2: tsb=20 (inherits adv=1024)
    };
    const vm0 = ttf.sfnt.glyphVMetrics(&vmtx_bytes, 2, 3, 0, 1000);
    const vm2 = ttf.sfnt.glyphVMetrics(&vmtx_bytes, 2, 3, 2, 1000);
    try std.testing.expectEqual(@as(u16, 1000), vm0.advance_height);
    try std.testing.expectEqual(@as(i16, 50), vm0.top_side_bearing);
    try std.testing.expectEqual(@as(u16, 1024), vm2.advance_height);
    try std.testing.expectEqual(@as(i16, 20), vm2.top_side_bearing);
}

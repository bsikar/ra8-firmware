//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct pure-Zig bridge to internal `fw_fs` helpers for `tests/storage/tests/*`,
//! replacing the retired `compat_exports.zig` C-ABI `priv_*` export table.

const std = @import("std");
const c = @import("fs_test_bridge.zig");
const fw_fs = @import("fw_fs");

comptime {
    std.debug.assert(@sizeOf(c.Ra8FsMount) == @sizeOf(fw_fs.c.FsMount));
    std.debug.assert(@sizeOf(c.Ra8FsBackend) == @sizeOf(fw_fs.c.FsBackend));
    std.debug.assert(@sizeOf(c.Ra8FsDirent) == @sizeOf(fw_fs.c.FsDirent));
    std.debug.assert(@sizeOf(c.DirWalk) == @sizeOf(fw_fs.c.DirWalk));
    std.debug.assert(@sizeOf(c.DirLoc) == @sizeOf(fw_fs.c.DirLoc));
    std.debug.assert(@sizeOf(c.DirSlot) == @sizeOf(fw_fs.c.DirSlot));
    std.debug.assert(@sizeOf(c.LfnState) == @sizeOf(fw_fs.c.LfnState));
    std.debug.assert(@sizeOf(c.ExfatCursor) == @sizeOf(fw_fs.c.ExfatCursor));
    std.debug.assert(@sizeOf(c.Ra8FsFmtGeom) == @sizeOf(fw_fs.c.FsFmtGeom));
}

pub fn allocStateBind(m: ?*const c.Ra8FsMount) void {
    fw_fs.alloc.alloc_state_bind(@ptrCast(m));
}

pub fn exfatBitmapLba(m: ?*const c.Ra8FsMount, out_lba: *u64) c.Ra8Err {
    return fw_fs.alloc.exfat_bitmap_lba(@ptrCast(m), out_lba);
}

pub fn allocStateRelease(m: ?*const c.Ra8FsMount) void {
    fw_fs.alloc.alloc_state_release(@ptrCast(m));
}

pub fn allocHintGet(m: ?*const c.Ra8FsMount) u32 {
    return fw_fs.alloc.alloc_hint_get(@ptrCast(m));
}

pub fn allocHintSet(m: ?*const c.Ra8FsMount, cluster: u32) void {
    fw_fs.alloc.alloc_hint_set(@ptrCast(m), cluster);
}

pub fn allocHintLower(m: ?*const c.Ra8FsMount, cluster: u32) void {
    fw_fs.alloc.alloc_hint_lower(@ptrCast(m), cluster);
}

pub fn freeCountTook(m: ?*const c.Ra8FsMount, n: u32) void {
    fw_fs.alloc.free_count_took(@ptrCast(m), n);
}

pub fn freeCountGave(m: ?*const c.Ra8FsMount, n: u32) void {
    fw_fs.alloc.free_count_gave(@ptrCast(m), n);
}

pub fn fsinfoSeed(m: ?*const c.Ra8FsMount) c.Ra8Err {
    return fw_fs.alloc.fsinfo_seed(@ptrCast(m));
}

pub fn fsinfoFlush(m: ?*const c.Ra8FsMount) c.Ra8Err {
    return fw_fs.alloc.fsinfo_flush(@ptrCast(m));
}

pub fn dirFindFreeRun(m: ?*const c.Ra8FsMount, loc: ?*const c.DirLoc, need: u32, out: ?*c.DirSlot) c.Ra8Err {
    return fw_fs.dir_run.dir_find_free_run(@ptrCast(m.?), @ptrCast(loc.?), need, @ptrCast(out.?));
}

pub fn dirWalkNextSector(m: ?*const c.Ra8FsMount, w: ?*c.DirWalk, out_eod: ?*u8) c.Ra8Err {
    return fw_fs.dir_walk.dir_walk_next_sector(@ptrCast(m.?), @ptrCast(w.?), out_eod.?);
}

pub fn exfatFreeClusters(m: ?*const c.Ra8FsMount, strm: ?[*]const u8) c.Ra8Err {
    return fw_fs.exfat_mutate.exfat_free_clusters(@ptrCast(m.?), strm.?);
}

pub fn exfatDirNext(m: ?*const c.Ra8FsMount, cur: ?*c.ExfatCursor, out: ?*c.Ra8FsDirent, out_entry: ?*bool) c.Ra8Err {
    return fw_fs.exfat_mutate.exfat_dir_next(@ptrCast(m.?), @ptrCast(cur.?), @ptrCast(out.?), out_entry.?);
}

pub fn asciiUpper(ch: u8) u8 {
    return fw_fs.exfat_read.ascii_upper(ch);
}

pub fn exfatNextEntry(m: ?*const c.Ra8FsMount, cur: ?*c.ExfatCursor, out: ?[*]u8) c.Ra8Err {
    return fw_fs.exfat_read.exfat_next_entry(@ptrCast(m.?), @ptrCast(cur.?), out.?);
}

pub fn exfatNameChunkEq(entry: ?[*]const u8, name: ?[*]const u16, pos: u32, nlen: u32) u8 {
    return fw_fs.exfat_read.exfat_name_chunk_eq(entry.?, name.?, pos, nlen);
}

pub fn exfatBmpSwitch(m: ?*const c.Ra8FsMount, lba: u64, loaded: ?*u64, sec: ?[*]u8) c.Ra8Err {
    return fw_fs.exfat_write.exfat_bmp_switch(@ptrCast(m), lba, loaded.?, sec.?);
}

pub fn wr32(p: ?[*]u8, v: u32) void {
    fw_fs.fat_core.wr32(p.?, v);
}

pub fn wr64(p: ?[*]u8, v: u64) void {
    fw_fs.fat_core.wr64(p.?, v);
}

pub fn fatGet(m: ?*const c.Ra8FsMount, cluster: u32, out_value: ?*u32) c.Ra8Err {
    return fw_fs.fat_entry.fat_get(@ptrCast(m.?), cluster, out_value.?);
}

pub fn fatSet(m: ?*const c.Ra8FsMount, cluster: u32, value: u32) c.Ra8Err {
    return fw_fs.fat_entry.fat_set(@ptrCast(m.?), cluster, value);
}

pub fn parseBpbIntoMount(m: ?*c.Ra8FsMount) c.Ra8Err {
    return fw_fs.fat_mount.parse_bpb_into_mount(@ptrCast(m.?));
}

pub fn rd16(p: ?[*]const u8) u16 {
    return fw_fs.prim.rd16(p.?);
}

pub fn wr16(p: ?[*]u8, v: u16) void {
    fw_fs.prim.wr16(p.?, v);
}

pub fn fmtChooseGeometry(g: ?*c.Ra8FsFmtGeom, spc_hint: u32) c.Ra8Err {
    return fw_fs.fmt.fmt_choose_geometry(@ptrCast(g.?), spc_hint);
}

pub fn fmtClearRegion(backend: ?*const c.Ra8FsBackend, lba: u64, count: u64, bps: u32) c.Ra8Err {
    return fw_fs.fmt.fmt_clear_region(@ptrCast(backend.?), lba, count, bps);
}

pub fn freeChain(m: ?*const c.Ra8FsMount, start: u32) c.Ra8Err {
    return fw_fs.free_chain.free_chain(@ptrCast(m.?), start);
}

pub fn sfnChecksum(name83: ?[*]const u8) u8 {
    return fw_fs.lfn.sfn_checksum(name83.?);
}

pub fn lfnFillSlot(ent: ?[*]u8, name: ?[*]const u16, nlen: u32, order: u32, is_last: u8, csum: u8) void {
    fw_fs.lfn.lfn_fill_slot(ent.?, name.?, nlen, order, is_last != 0, csum);
}

pub fn lfnReset(s: ?*c.LfnState) void {
    fw_fs.lfn.lfn_reset(@ptrCast(s.?));
}

pub fn lfnAdd(s: ?*c.LfnState, ent: ?[*]const u8) void {
    fw_fs.lfn.lfn_add(@ptrCast(s.?), ent.?);
}

pub fn toUpper(ch: u8) u8 {
    return fw_fs.lfn.to_upper(ch);
}

pub fn pathTo83(path: ?[*:0]const u8, out11: ?[*]u8) u8 {
    return fw_fs.lfn.path_to_83(path, out11);
}

pub fn nameClassify(
    leaf: ?[*:0]const u8,
    out_units: ?[*]u16,
    out_nunits: ?*u32,
    out83: ?[*]u8,
    out_ntres: ?*u8,
) c.Ra8FsNameKind {
    return fw_fs.lfn.name_classify(leaf, out_units, out_nunits, out83, out_ntres);
}

pub fn lfnAliasBasis(leaf: ?[*]const u16, n: u32, tail: u32, out11: ?[*]u8) void {
    fw_fs.lfn.lfn_alias_basis(leaf.?, n, tail, out11.?);
}

pub fn sfn83ToStr(in11: ?[*]const u8, ntres: u8, out13: ?[*]u8) void {
    fw_fs.lfn.sfn83_to_str(in11.?, ntres, out13.?);
}

pub fn dirFindLong(
    m: ?*const c.Ra8FsMount,
    loc: ?*const c.DirLoc,
    want: ?[*:0]const u8,
    out_lba: ?*u64,
    out_entry_off: ?*u32,
    out_entry: ?[*]u8,
) c.Ra8Err {
    return fw_fs.lfn_find.dir_find_long(@ptrCast(m.?), @ptrCast(loc.?), want, out_lba.?, out_entry_off.?, out_entry.?);
}

pub fn exfatUpcaseUnit(unit: u16) u16 {
    return fw_fs.upcase.exfat_upcase_unit(unit);
}

pub fn exfatUpcaseChecksum() u32 {
    return fw_fs.upcase.exfat_upcase_checksum();
}

pub fn utf8ToUtf16(in: ?[*:0]const u8, out: ?[*]u16, cap: u32, out_units: ?*u32) c.Ra8Err {
    return fw_fs.utf.utf8_to_utf16(in, out, cap, out_units);
}

pub fn utf16ToUtf8(in: ?[*]const u16, units: u32, out: ?[*]u8, cap: u32) c.Ra8Err {
    return fw_fs.utf.utf16_to_utf8(in, units, out, cap);
}

pub fn utf16Ieq(a: ?[*]const u16, an: u32, b: ?[*]const u16, bn: u32) u8 {
    return fw_fs.utf.utf16_ieq(a.?, an, b.?, bn);
}

pub fn utf16AllAscii(in: ?[*]const u16, units: u32) u8 {
    return fw_fs.utf.utf16_all_ascii(in.?, units);
}

pub fn lfnUnitsFor(s: ?*const c.LfnState, name83: ?[*]const u8, out_units: ?*u32) ?[*]const u16 {
    return fw_fs.lfn.lfn_units_for(@ptrCast(s.?), name83.?, out_units.?);
}

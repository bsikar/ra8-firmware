//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Thin C-ABI compatibility export table for the 45 internal `fw_fs` helper
//! symbols still linked by `tests/support/zig/storage_api.zig`.
//! Ready for deletion by `@fw-final-integrator` once `storage_api.zig` is retired.

const c = @import("standalone_fs_types.zig");
const root = @import("root.zig");

fn abi_alloc_state_bind(m: ?*const c.FsMount) callconv(.c) void {
    return root.alloc.alloc_state_bind(m);
}

fn abi_exfat_bitmap_lba(m: ?*const c.FsMount, out_lba: *u64) callconv(.c) u16 {
    return root.alloc.exfat_bitmap_lba(m, out_lba);
}

fn abi_alloc_state_release(m: ?*const c.FsMount) callconv(.c) void {
    return root.alloc.alloc_state_release(m);
}

fn abi_alloc_hint_get(m: ?*const c.FsMount) callconv(.c) u32 {
    return root.alloc.alloc_hint_get(m);
}

fn abi_alloc_hint_set(m: ?*const c.FsMount, cluster: u32) callconv(.c) void {
    return root.alloc.alloc_hint_set(m, cluster);
}

fn abi_alloc_hint_lower(m: ?*const c.FsMount, cluster: u32) callconv(.c) void {
    return root.alloc.alloc_hint_lower(m, cluster);
}

fn abi_free_count_took(m: ?*const c.FsMount, n: u32) callconv(.c) void {
    return root.alloc.free_count_took(m, n);
}

fn abi_free_count_gave(m: ?*const c.FsMount, n: u32) callconv(.c) void {
    return root.alloc.free_count_gave(m, n);
}

fn abi_fsinfo_seed(m: ?*const c.FsMount) callconv(.c) u16 {
    return root.alloc.fsinfo_seed(m);
}

fn abi_fsinfo_flush(m: ?*const c.FsMount) callconv(.c) u16 {
    return root.alloc.fsinfo_flush(m);
}

fn abi_dir_find_free_run(m: *const c.FsMount, loc: *const c.DirLoc, need: u32, out: *c.DirSlot) callconv(.c) u16 {
    return root.dir_run.dir_find_free_run(m, loc, need, out);
}

fn abi_dir_walk_next_sector(m: *const c.FsMount, w: *c.DirWalk, out_eod: *u8) callconv(.c) u16 {
    return root.dir_walk.dir_walk_next_sector(m, w, out_eod);
}

fn abi_exfat_free_clusters(m: *const c.FsMount, strm: [*]const u8) callconv(.c) u16 {
    return root.exfat_mutate.exfat_free_clusters(m, strm);
}

fn abi_exfat_dir_next(m: *const c.FsMount, cur: *c.ExfatCursor, out: *c.FsDirent, out_entry: *bool) callconv(.c) u16 {
    return root.exfat_mutate.exfat_dir_next(m, cur, out, out_entry);
}

fn abi_ascii_upper(ch: u8) callconv(.c) u8 {
    return root.exfat_read.ascii_upper(ch);
}

fn abi_exfat_next_entry(m: *const c.FsMount, cur: *c.ExfatCursor, out: [*]u8) callconv(.c) u16 {
    return root.exfat_read.exfat_next_entry(m, cur, out);
}

fn abi_exfat_name_chunk_eq(entry: [*]const u8, name: [*]const u16, pos: u32, nlen: u32) callconv(.c) u8 {
    return root.exfat_read.exfat_name_chunk_eq(entry, name, pos, nlen);
}

fn abi_exfat_bmp_switch(m: ?*const c.FsMount, lba: u64, loaded: *u64, sec: [*]u8) callconv(.c) u16 {
    return root.exfat_write.exfat_bmp_switch(m, lba, loaded, sec);
}

fn abi_wr32(p: [*]u8, v: u32) callconv(.c) void {
    return root.fat_core.wr32(p, v);
}

fn abi_wr64(p: [*]u8, v: u64) callconv(.c) void {
    return root.fat_core.wr64(p, v);
}

fn abi_fat_get(m: *const c.FsMount, cluster: u32, out_value: *u32) callconv(.c) u16 {
    return root.fat_entry.fat_get(m, cluster, out_value);
}

fn abi_fat_set(m: *const c.FsMount, cluster: u32, value: u32) callconv(.c) u16 {
    return root.fat_entry.fat_set(m, cluster, value);
}

fn abi_parse_bpb_into_mount(m: *c.FsMount) callconv(.c) c.Ra8Err {
    return root.fat_mount.parse_bpb_into_mount(m);
}

fn abi_rd16(p: [*]const u8) callconv(.c) u16 {
    return root.prim.rd16(p);
}

fn abi_wr16(p: [*]u8, v: u16) callconv(.c) void {
    return root.prim.wr16(p, v);
}

fn abi_fmt_choose_geometry(g: *c.FsFmtGeom, spc_hint: u32) callconv(.c) u16 {
    return root.fmt.fmt_choose_geometry(g, spc_hint);
}

fn abi_fmt_clear_region(backend: *const c.FsBackend, lba: u64, count: u64, bps: u32) callconv(.c) u16 {
    return root.fmt.fmt_clear_region(backend, lba, count, bps);
}

fn abi_free_chain(m: *const c.FsMount, start: u32) callconv(.c) u16 {
    return root.free_chain.free_chain(m, start);
}

fn abi_sfn_checksum(name83: [*]const u8) callconv(.c) u8 {
    return root.lfn.sfn_checksum(name83);
}

fn abi_lfn_fill_slot(ent: [*]u8, name: [*]const u16, nlen: u32, order: u32, is_last: u8, csum: u8) callconv(.c) void {
    return root.lfn.lfn_fill_slot(ent, name, nlen, order, is_last != 0, csum);
}

fn abi_lfn_reset(s: *c.LfnState) callconv(.c) void {
    return root.lfn.lfn_reset(s);
}

fn abi_lfn_add(s: *c.LfnState, ent: [*]const u8) callconv(.c) void {
    return root.lfn.lfn_add(s, ent);
}

fn abi_to_upper(ch: u8) callconv(.c) u8 {
    return root.lfn.to_upper(ch);
}

fn abi_path_to_83(path: ?[*:0]const u8, out11: ?[*]u8) callconv(.c) u8 {
    return root.lfn.path_to_83(path, out11);
}

fn abi_name_classify(leaf: ?[*:0]const u8, out_units: ?[*]u16, out_nunits: ?*u32, out83: ?[*]u8, out_ntres: ?*u8) callconv(.c) c.FsNameKind {
    return root.lfn.name_classify(leaf, out_units, out_nunits, out83, out_ntres);
}

fn abi_lfn_alias_basis(leaf: [*]const u16, n: u32, tail: u32, out11: [*]u8) callconv(.c) void {
    return root.lfn.lfn_alias_basis(leaf, n, tail, out11);
}

fn abi_sfn83_to_str(in11: [*]const u8, ntres: u8, out13: [*]u8) callconv(.c) void {
    return root.lfn.sfn83_to_str(in11, ntres, out13);
}

fn abi_dir_find_long(m: *const c.FsMount, loc: *const c.DirLoc, want: ?[*:0]const u8, out_lba: *u64, out_entry_off: *u32, out_entry: [*]u8) callconv(.c) u16 {
    return root.lfn_find.dir_find_long(m, loc, want, out_lba, out_entry_off, out_entry);
}

fn abi_exfat_upcase_unit(unit: u16) callconv(.c) u16 {
    return root.upcase.exfat_upcase_unit(unit);
}

fn abi_exfat_upcase_checksum() callconv(.c) u32 {
    return root.upcase.exfat_upcase_checksum();
}

fn abi_utf8_to_utf16(in: ?[*:0]const u8, out: ?[*]u16, cap: u32, out_units: ?*u32) callconv(.c) u16 {
    return root.utf.utf8_to_utf16(in, out, cap, out_units);
}

fn abi_utf16_to_utf8(in: ?[*]const u16, units: u32, out: ?[*]u8, cap: u32) callconv(.c) u16 {
    return root.utf.utf16_to_utf8(in, units, out, cap);
}

fn abi_utf16_ieq(a: [*]const u16, an: u32, b: [*]const u16, bn: u32) callconv(.c) u8 {
    return root.utf.utf16_ieq(a, an, b, bn);
}

fn abi_utf16_all_ascii(in: [*]const u16, units: u32) callconv(.c) u8 {
    return root.utf.utf16_all_ascii(in, units);
}

fn abi_lfn_units_for(s: *const c.LfnState, name83: [*]const u8, out_units: *u32) callconv(.c) ?[*]const u16 {
    return root.lfn.lfn_units_for(s, name83, out_units);
}

comptime {
    @export(&abi_lfn_units_for, .{ .name = "priv_lfn_units_for" });
    @export(&abi_alloc_state_bind, .{ .name = "priv_alloc_state_bind" });
    @export(&abi_exfat_bitmap_lba, .{ .name = "priv_exfat_bitmap_lba" });
    @export(&abi_alloc_state_release, .{ .name = "priv_alloc_state_release" });
    @export(&abi_alloc_hint_get, .{ .name = "priv_alloc_hint_get" });
    @export(&abi_alloc_hint_set, .{ .name = "priv_alloc_hint_set" });
    @export(&abi_alloc_hint_lower, .{ .name = "priv_alloc_hint_lower" });
    @export(&abi_free_count_took, .{ .name = "priv_free_count_took" });
    @export(&abi_free_count_gave, .{ .name = "priv_free_count_gave" });
    @export(&abi_fsinfo_seed, .{ .name = "priv_fsinfo_seed" });
    @export(&abi_fsinfo_flush, .{ .name = "priv_fsinfo_flush" });
    @export(&abi_dir_find_free_run, .{ .name = "priv_dir_find_free_run" });
    @export(&abi_dir_walk_next_sector, .{ .name = "priv_dir_walk_next_sector" });
    @export(&abi_exfat_free_clusters, .{ .name = "priv_exfat_free_clusters" });
    @export(&abi_exfat_dir_next, .{ .name = "priv_exfat_dir_next" });
    @export(&abi_ascii_upper, .{ .name = "priv_ascii_upper" });
    @export(&abi_exfat_next_entry, .{ .name = "priv_exfat_next_entry" });
    @export(&abi_exfat_name_chunk_eq, .{ .name = "priv_exfat_name_chunk_eq" });
    @export(&abi_exfat_bmp_switch, .{ .name = "priv_exfat_bmp_switch" });
    @export(&abi_wr32, .{ .name = "priv_wr32" });
    @export(&abi_wr64, .{ .name = "priv_wr64" });
    @export(&abi_fat_get, .{ .name = "priv_fat_get" });
    @export(&abi_fat_set, .{ .name = "priv_fat_set" });
    @export(&abi_parse_bpb_into_mount, .{ .name = "priv_parse_bpb_into_mount" });
    @export(&abi_rd16, .{ .name = "priv_rd16" });
    @export(&abi_wr16, .{ .name = "priv_wr16" });
    @export(&abi_fmt_choose_geometry, .{ .name = "priv_fmt_choose_geometry" });
    @export(&abi_fmt_clear_region, .{ .name = "priv_fmt_clear_region" });
    @export(&abi_free_chain, .{ .name = "priv_free_chain" });
    @export(&abi_sfn_checksum, .{ .name = "priv_sfn_checksum" });
    @export(&abi_lfn_fill_slot, .{ .name = "priv_lfn_fill_slot" });
    @export(&abi_lfn_reset, .{ .name = "priv_lfn_reset" });
    @export(&abi_lfn_add, .{ .name = "priv_lfn_add" });
    @export(&abi_to_upper, .{ .name = "priv_to_upper" });
    @export(&abi_path_to_83, .{ .name = "priv_path_to_83" });
    @export(&abi_name_classify, .{ .name = "priv_name_classify" });
    @export(&abi_lfn_alias_basis, .{ .name = "priv_lfn_alias_basis" });
    @export(&abi_sfn83_to_str, .{ .name = "priv_83_to_str" });
    @export(&abi_dir_find_long, .{ .name = "priv_dir_find_long" });
    @export(&abi_exfat_upcase_unit, .{ .name = "priv_exfat_upcase_unit" });
    @export(&abi_exfat_upcase_checksum, .{ .name = "priv_exfat_upcase_checksum" });
    @export(&abi_utf8_to_utf16, .{ .name = "priv_utf8_to_utf16" });
    @export(&abi_utf16_to_utf8, .{ .name = "priv_utf16_to_utf8" });
    @export(&abi_utf16_ieq, .{ .name = "priv_utf16_ieq" });
    @export(&abi_utf16_all_ascii, .{ .name = "priv_utf16_all_ascii" });
}

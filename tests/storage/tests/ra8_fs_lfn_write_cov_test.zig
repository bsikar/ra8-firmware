const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);
const lfn_util = @import("fs_lfn_write_test_util.zig").forC(c);

const k_lwc_budget_cap: u32 = 256;
const k_lwc_root_entries: u32 = 64;
const k_lwc_fat_sectors: u32 = 32;
const k_lwc_total_sec: u32 = 8192;
const k_lwc_planted_lfn: u32 = 21;
const k_lwc_sub_fill: u32 = 13;
const k_lwc_erase_cap: u32 = 20;
const k_lwc_root_fill: u32 = 15;
const k_lwc_ord_mask: u8 = 0x1F;
const k_lwc_f32_blocks: u32 = 70000;
const k_lwc_f32_fat_secs: u32 = 512;
const k_lwc_f32_root_cl: u32 = 2;
const k_lwc_f32_eoc: u32 = 0x0FFFFFFF;
const k_lwc_off_tot32: usize = 32;
const k_lwc_off_fatsz32: usize = 36;
const k_lwc_off_rootclus: usize = 44;
const k_lwc_f32_fill: u32 = 15;
const k_lwc_fat_copies: u32 = 2;

fn put32(p: [*]u8, off: usize, v: u32) void {
    var i: u5 = 0;
    while (i < 4) : (i += 1) {
        p[off + i] = @truncate(v >> (i * 8));
    }
}

fn fillPayload(buf: []u8) void {
    for (buf, 0..) |*b, i| {
        const v: u32 = @as(u32, @intCast(i)) *% lfn_util.k_lw_stride +% lfn_util.k_lw_seed;
        b.* = @truncate(v);
    }
}

fn writeAndVerify(h: *c.ra8_fs_mount_t, path: [*:0]const u8) !void {
    var payload: [lfn_util.k_lw_payload]u8 = @splat(0);
    fillPayload(&payload);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, path, c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, lfn_util.k_lw_payload));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    var back: [lfn_util.k_lw_payload]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, path, c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &back, lfn_util.k_lw_payload, &got));
    try std.testing.expectEqual(@as(u32, lfn_util.k_lw_payload), got);
    try std.testing.expectEqualSlices(u8, &payload, &back);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn collectCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    const list: *lfn_util.name_list_t = @ptrCast(@alignCast(ctx orelse return));
    if (list.count < lfn_util.k_lw_names_cap) {
        const src = std.mem.span(@as([*:0]const u8, @ptrCast(name)));
        const dst = &list.name[list.count];
        @memset(dst, 0);
        const copy_len = @min(src.len, lfn_util.k_lw_name_cap - 1);
        @memcpy(dst[0..copy_len], src[0..copy_len]);
        list.count += 1;
    }
}

fn listNameAt(l: *const lfn_util.name_list_t, idx: usize) []const u8 {
    const len = std.mem.indexOfScalar(u8, &l.name[idx], 0) orelse l.name[idx].len;
    return l.name[idx][0..len];
}

fn createEmptyFiles(h: *c.ra8_fs_mount_t, dir_path: []const u8, count: u32) !void {
    for (0..count) |i| {
        var name_buf: [32]u8 = @splat(0);
        const s = if (std.mem.eql(u8, dir_path, "/"))
            try std.fmt.bufPrint(&name_buf, "/F{d:0>2}.TXT", .{i})
        else
            try std.fmt.bufPrint(&name_buf, "{s}/G{d:0>2}.TXT", .{ dir_path, i });
        name_buf[s.len] = 0;

        var f: ?*c.ra8_fs_file_t = null;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_fs_open(h, name_buf[0..s.len :0].ptr, c.k_ra8_fs_mode_write, &f),
        );
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    }
}

fn buildFat16BigRoot() !void {
    fat_dir.internal_free_vol();
    fat_dir.s_disk.byte_count = k_lwc_total_sec * fat_dir.k_geo_blk_sz;
    const ptr = std.c.calloc(1, fat_dir.s_disk.byte_count) orelse return error.OutOfMemory;
    fat_dir.s_disk.bytes = @ptrCast(ptr);
    fat_dir.s_disk.block_count = k_lwc_total_sec;

    const bpb: [*]u8 = fat_dir.s_disk.bytes;
    fat_dir.internal_put16(bpb, fat_dir.k_bpb_off_bytes_per_sec, fat_dir.k_geo_blk_sz);
    bpb[fat_dir.k_bpb_off_sec_per_clus] = 1;
    fat_dir.internal_put16(bpb, fat_dir.k_bpb_off_rsvd_sec_cnt, 1);
    bpb[fat_dir.k_bpb_off_num_fats] = 2;
    fat_dir.internal_put16(bpb, fat_dir.k_bpb_off_root_ent_cnt, k_lwc_root_entries);
    fat_dir.internal_put16(bpb, fat_dir.k_bpb_off_tot_sec16, k_lwc_total_sec);
    fat_dir.internal_put16(bpb, fat_dir.k_bpb_off_fat_sz16, k_lwc_fat_sectors);
    bpb[fat_dir.k_bpb_off_sig0] = fat_dir.k_bpb_sig0_val;
    bpb[fat_dir.k_bpb_off_sig1] = fat_dir.k_bpb_sig1_val;
}

fn buildFat32OneSectorRoot() !void {
    fat_dir.internal_free_vol();
    fat_dir.s_disk.byte_count = k_lwc_f32_blocks * fat_dir.k_geo_blk_sz;
    const ptr = std.c.calloc(1, fat_dir.s_disk.byte_count) orelse return error.OutOfMemory;
    fat_dir.s_disk.bytes = @ptrCast(ptr);
    fat_dir.s_disk.block_count = k_lwc_f32_blocks;

    const bpb: [*]u8 = fat_dir.s_disk.bytes;
    fat_dir.internal_put16(bpb, fat_dir.k_bpb_off_bytes_per_sec, fat_dir.k_geo_blk_sz);
    bpb[fat_dir.k_bpb_off_sec_per_clus] = 1;
    fat_dir.internal_put16(bpb, fat_dir.k_bpb_off_rsvd_sec_cnt, 1);
    bpb[fat_dir.k_bpb_off_num_fats] = 2;
    fat_dir.internal_put16(bpb, fat_dir.k_bpb_off_root_ent_cnt, 0);
    put32(bpb, k_lwc_off_tot32, k_lwc_f32_blocks);
    put32(bpb, k_lwc_off_fatsz32, k_lwc_f32_fat_secs);
    put32(bpb, k_lwc_off_rootclus, k_lwc_f32_root_cl);
    bpb[fat_dir.k_bpb_off_sig0] = fat_dir.k_bpb_sig0_val;
    bpb[fat_dir.k_bpb_off_sig1] = fat_dir.k_bpb_sig1_val;

    for (0..k_lwc_fat_copies) |copy| {
        const fat_byte: usize = ((1 + (copy * k_lwc_f32_fat_secs)) * fat_dir.k_geo_blk_sz) +
            (k_lwc_f32_root_cl * 4);
        put32(bpb, fat_byte, k_lwc_f32_eoc);
    }
}

const SetupFn = *const fn () anyerror!*c.ra8_fs_mount_t;
const StepFn = *const fn (*c.ra8_fs_mount_t) anyerror!c.ra8_err_t;

fn stepCreateLong(h: *c.ra8_fs_mount_t) !c.ra8_err_t {
    var f: ?*c.ra8_fs_file_t = null;
    const err = c.ra8_fs_open(h, "/A Long Enough Name.txt", c.k_ra8_fs_mode_write, &f);
    if (err == c.k_ra8_ok) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    }
    return err;
}

fn stepUnlinkLong(h: *c.ra8_fs_mount_t) !c.ra8_err_t {
    return c.ra8_fs_unlink(h, "/A Long Enough Name.txt");
}

fn stepRenameLong(h: *c.ra8_fs_mount_t) !c.ra8_err_t {
    return c.ra8_fs_rename(h, "/A Long Enough Name.txt", "/Another Long Name Here.txt");
}

fn stepCreateInFullSub(h: *c.ra8_fs_mount_t) !c.ra8_err_t {
    var f: ?*c.ra8_fs_file_t = null;
    const err = c.ra8_fs_open(h, "/SUB/Spilling Over The Edge.txt", c.k_ra8_fs_mode_write, &f);
    if (err == c.k_ra8_ok) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    }
    return err;
}

fn setupEmpty() !*c.ra8_fs_mount_t {
    fat_dir.internal_build_fat16_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    return h.?;
}

fn setupWithLongFile() !*c.ra8_fs_mount_t {
    const h = try setupEmpty();
    try std.testing.expectEqual(c.k_ra8_ok, try stepCreateLong(h));
    return h;
}

fn setupFullSub() !*c.ra8_fs_mount_t {
    const h = try setupEmpty();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/SUB"));
    try createEmptyFiles(h, "/SUB", k_lwc_sub_fill);
    return h;
}

fn sweepIo(setup: SetupFn, step: StepFn, writes: bool) !u32 {
    for (0..k_lwc_budget_cap) |budget_usize| {
        const budget: u32 = @intCast(budget_usize);
        const h = try setup();
        const saved = h.backend;
        if (writes) {
            fat_dir.internal_swap_to_wcount(h, budget);
        } else {
            fat_dir.internal_swap_to_inject(h, budget, 0);
        }
        const err = try step(h);
        h.backend = saved;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
        fat_dir.internal_free_vol();
        if (err == c.k_ra8_ok) {
            return budget;
        }
    }
    return error.SweepNeverSucceeded;
}

test "lfn cov: create read/write failure sweeps" {
    defer fat_dir.internal_free_vol();
    try std.testing.expect((try sweepIo(setupEmpty, stepCreateLong, false)) > 0);
    try std.testing.expect((try sweepIo(setupEmpty, stepCreateLong, true)) > 0);
}

test "lfn cov: unlink read/write failure sweeps" {
    defer fat_dir.internal_free_vol();
    try std.testing.expect((try sweepIo(setupWithLongFile, stepUnlinkLong, false)) > 0);
    try std.testing.expect((try sweepIo(setupWithLongFile, stepUnlinkLong, true)) > 0);
}

test "lfn cov: rename read/write failure sweeps" {
    defer fat_dir.internal_free_vol();
    try std.testing.expect((try sweepIo(setupWithLongFile, stepRenameLong, false)) > 0);
    try std.testing.expect((try sweepIo(setupWithLongFile, stepRenameLong, true)) > 0);
}

test "lfn cov: directory-growth failure sweeps" {
    defer fat_dir.internal_free_vol();
    try std.testing.expect((try sweepIo(setupFullSub, stepCreateInFullSub, false)) > 0);
    try std.testing.expect((try sweepIo(setupFullSub, stepCreateInFullSub, true)) > 0);

    const h = try setupFullSub();
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(c.k_ra8_ok, try stepCreateInFullSub(h));

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/SUB", collectCb, &l));
    try std.testing.expectEqual(k_lwc_sub_fill + 1, l.count);
    try std.testing.expectEqualStrings("Spilling Over The Edge.txt", listNameAt(&l, k_lwc_sub_fill));
}

test "lfn cov: a chain across a sector boundary" {
    try buildFat16BigRoot();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    try std.testing.expectEqual(k_lwc_root_entries, mount.root_entries);

    try createEmptyFiles(mount, "/", k_lwc_root_fill);
    try writeAndVerify(mount, "/Straddling The Boundary.txt");
    try std.testing.expectEqual(@as(u32, 0), lfn_util.internal_count_orphan_slots(mount));

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", collectCb, &l));
    try std.testing.expectEqual(k_lwc_root_fill + 1, l.count);
    try std.testing.expectEqualStrings("Straddling The Boundary.txt", listNameAt(&l, k_lwc_root_fill));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/Straddling The Boundary.txt"));
    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(k_lwc_root_fill, r.live);
    try std.testing.expectEqual(@as(u32, 0), r.lfn_slots);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);
}

test "lfn cov: a FAT32 root grows to fit a chain" {
    try buildFat32OneSectorRoot();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    try std.testing.expectEqual(c.k_ra8_fs_type_fat32, mount.type);

    try createEmptyFiles(mount, "/", k_lwc_f32_fill);
    try writeAndVerify(mount, "/Grown Into A New Cluster.txt");

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", collectCb, &l));
    try std.testing.expectEqual(k_lwc_f32_fill + 1, l.count);
    try std.testing.expectEqualStrings("Grown Into A New Cluster.txt", listNameAt(&l, k_lwc_f32_fill));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/Grown Into A New Cluster.txt"));
}

test "lfn cov: an over-long planted chain is capped" {
    try buildFat16BigRoot();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/VICTIM.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    var entry: [lfn_util.k_lw_entry]u8 = @splat(0);
    const slot0 = lfn_util.internal_root_slot(mount, 0);
    @memcpy(&entry, slot0[0..lfn_util.k_lw_entry]);
    const csum = lfn_util.internal_spec_checksum(&entry[lfn_util.k_lw_off_name]);
    const target_slot = lfn_util.internal_root_slot(mount, k_lwc_planted_lfn);
    @memcpy(target_slot[0..lfn_util.k_lw_entry], &entry);

    for (0..k_lwc_planted_lfn) |i| {
        const slot = lfn_util.internal_root_slot(mount, @intCast(i));
        @memset(slot[0..lfn_util.k_lw_entry], 0);
        slot[lfn_util.k_lw_off_name] = @as(u8, @intCast(k_lwc_planted_lfn - i)) & k_lwc_ord_mask;
        slot[lfn_util.k_lw_off_attr] = lfn_util.k_lw_attr_lfn;
        slot[lfn_util.k_lw_off_csum] = csum;
    }

    var before: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &before);
    try std.testing.expectEqual(k_lwc_planted_lfn, before.lfn_slots);
    try std.testing.expectEqual(k_lwc_planted_lfn, before.chained);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/VICTIM.TXT"));

    var after: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &after);
    try std.testing.expectEqual(@as(u32, 0), after.live);
    try std.testing.expectEqual(k_lwc_planted_lfn - k_lwc_erase_cap, after.lfn_slots);
}

test "lfn cov: a backend error during the alias probe" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    const saved = mount.backend;
    fat_dir.internal_swap_to_inject(mount, 2, 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_error,
        c.ra8_fs_open(mount, "/A Long Enough Name.txt", c.k_ra8_fs_mode_write, &f),
    );
    mount.backend = saved;

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 0), r.live);
    try std.testing.expectEqual(@as(u32, 0), r.lfn_slots);
}

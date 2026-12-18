const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);
const lfn_util = @import("fs_lfn_write_test_util.zig").forC(c);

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

fn listdirIsExactly(h: *c.ra8_fs_mount_t, path: [*:0]const u8, want: []const u8) !bool {
    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    if (c.ra8_fs_listdir(h, path, collectCb, &l) != c.k_ra8_ok) {
        return false;
    }
    if (l.count != 1) {
        return false;
    }
    const len = std.mem.indexOfScalar(u8, &l.name[0], 0) orelse l.name[0].len;
    return std.mem.eql(u8, l.name[0][0..len], want);
}

fn maybeDumpImage(tag: []const u8) void {
    const base_c = std.c.getenv("RA8_FS600_DUMP") orelse return;
    const base = std.mem.span(base_c);
    var path_buf: [lfn_util.k_lw_path_cap]u8 = @splat(0);
    const path = std.fmt.bufPrint(&path_buf, "{s}.{s}", .{ base, tag }) catch return;
    path_buf[path.len] = 0;

    const fp = std.c.fopen(path_buf[0..path.len :0].ptr, "wb") orelse return;
    defer _ = std.c.fclose(fp);
    const bytes: [*]const u8 = fat_dir.s_disk.bytes orelse return;
    _ = std.c.fwrite(bytes, 1, fat_dir.s_disk.byte_count, fp);
}

fn buildFormattedFat16() !void {
    fat_dir.internal_free_vol();
    fat_dir.s_disk.byte_count = lfn_util.k_lw_fmt_blocks * fat_dir.k_geo_blk_sz;
    const ptr = std.c.calloc(1, fat_dir.s_disk.byte_count) orelse return error.OutOfMemory;
    fat_dir.s_disk.bytes = @ptrCast(ptr);
    fat_dir.s_disk.block_count = lfn_util.k_lw_fmt_blocks;

    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fat_dir.s_backend, &opts));
}

test "lfn erase: unlink removes the whole chain" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try writeAndVerify(mount, "/Quarterly Report 2026.pdf");
    var before: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &before);
    try std.testing.expectEqual(@as(u32, 1), before.live);
    try std.testing.expectEqual(@as(u32, 2), before.lfn_slots);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/Quarterly Report 2026.pdf"));

    var after: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &after);
    try std.testing.expectEqual(@as(u32, 0), after.live);
    try std.testing.expectEqual(@as(u32, 0), after.lfn_slots);
    try std.testing.expectEqual(@as(u32, 0), after.orphans);

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", collectCb, &l));
    try std.testing.expectEqual(@as(u32, 0), l.count);
}

test "lfn erase: the orphan scanner fires on the pre-fix deletion" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try writeAndVerify(mount, "/Quarterly Report 2026.pdf");
    try std.testing.expectEqual(@as(u32, 0), lfn_util.internal_count_orphan_slots(mount));

    const ent83 = lfn_util.internal_root_slot(mount, 2);
    try std.testing.expect(ent83[lfn_util.k_lw_off_attr] != lfn_util.k_lw_attr_lfn);
    ent83[lfn_util.k_lw_off_name] = lfn_util.k_lw_free_used;

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 0), r.live);
    try std.testing.expectEqual(@as(u32, 2), r.lfn_slots);
    try std.testing.expectEqual(@as(u32, 2), r.orphans);
    try std.testing.expectEqual(@as(u32, 0), r.chained);
}

test "lfn erase: rename rebuilds the chain" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try writeAndVerify(mount, "/Draft Chapter One.txt");
    try writeAndVerify(mount, "/Occupied Name Here.txt");
    try std.testing.expectEqual(
        c.k_ra8_err_exists,
        c.ra8_fs_rename(mount, "/Draft Chapter One.txt", "/Occupied Name Here.txt"),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/Occupied Name Here.txt"));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_rename(mount, "/Draft Chapter One.txt", "/Final Chapter One Revised.txt"),
    );
    try std.testing.expect(try listdirIsExactly(mount, "/", "Final Chapter One Revised.txt"));
    try std.testing.expectEqual(@as(u32, 0), lfn_util.internal_count_orphan_slots(mount));

    var back: [lfn_util.k_lw_payload]u8 = @splat(0);
    var want: [lfn_util.k_lw_payload]u8 = @splat(0);
    var got: u32 = 0;
    fillPayload(&want);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_open(mount, "/Final Chapter One Revised.txt", c.k_ra8_fs_mode_read, &f),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &back, lfn_util.k_lw_payload, &got));
    try std.testing.expectEqual(@as(u32, lfn_util.k_lw_payload), got);
    try std.testing.expectEqualSlices(u8, &want, &back);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_rename(mount, "/Final Chapter One Revised.txt", "/CH1.TXT"),
    );
    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 1), r.live);
    try std.testing.expectEqual(@as(u32, 0), r.lfn_slots);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);
    try std.testing.expect(try listdirIsExactly(mount, "/", "CH1.TXT"));
}

test "lfn erase: a long-named directory, and paths through it" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/Reading List"));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_fs_mkdir(mount, "/Reading List"));
    try std.testing.expect(try listdirIsExactly(mount, "/", "Reading List"));

    try writeAndVerify(mount, "/Reading List/Chapter One.txt");
    try std.testing.expect(try listdirIsExactly(mount, "/Reading List", "Chapter One.txt"));

    var st: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/Reading List", &st));
    try std.testing.expect(st.is_directory);

    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.ra8_fs_rmdir(mount, "/Reading List"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/Reading List/Chapter One.txt"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(mount, "/Reading List"));

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 0), r.live);
    try std.testing.expectEqual(@as(u32, 0), r.lfn_slots);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);
}

test "lfn erase: formatted-volume images for fsck.fat" {
    try buildFormattedFat16();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    errdefer if (h) |m| {
        _ = c.ra8_fs_unmount(m);
    };
    const m1 = h.?;
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, m1.type);

    try writeAndVerify(m1, "/Quarterly Report 2026.pdf");
    try writeAndVerify(m1, "/Meeting Notes 2026-08-04.md");
    maybeDumpImage("populated");

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(m1, &r);
    try std.testing.expectEqual(@as(u32, 2), r.live);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);
    const chain_len: u32 = 2;
    lfn_util.internal_root_slot(m1, chain_len)[lfn_util.k_lw_off_name] = lfn_util.k_lw_free_used;
    lfn_util.internal_scan_root_of(m1, &r);
    try std.testing.expectEqual(chain_len, r.orphans);
    maybeDumpImage("orphan_control");

    try buildFormattedFat16();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m1));
    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const m2 = h.?;
    try writeAndVerify(m2, "/Quarterly Report 2026.pdf");
    try writeAndVerify(m2, "/Meeting Notes 2026-08-04.md");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(m2, "/Quarterly Report 2026.pdf"));
    lfn_util.internal_scan_root_of(m2, &r);
    try std.testing.expectEqual(@as(u32, 1), r.live);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);
    maybeDumpImage("after_unlink");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m2));
    h = null;
}

const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);
const lfn_util = @import("fs_lfn_write_test_util.zig").forC(c);

const k_lww_sub_fill: u32 = 13;
const k_lww_root_fill: u32 = 14;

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

fn listdirIsExactly(h: *c.ra8_fs_mount_t, path: [*:0]const u8, want: []const u8) !bool {
    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    if (c.ra8_fs_listdir(h, path, collectCb, &l) != c.k_ra8_ok) {
        return false;
    }
    if (l.count != 1) {
        return false;
    }
    return std.mem.eql(u8, listNameAt(&l, 0), want);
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

test "lfn write: a 26-character name round-trips" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try writeAndVerify(mount, "/My Long Document Name.txt");
    try std.testing.expect(try listdirIsExactly(mount, "/", "My Long Document Name.txt"));

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 1), r.live);
    try std.testing.expectEqual(@as(u32, 2), r.lfn_slots);
    try std.testing.expectEqual(@as(u32, 2), r.chained);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);
}

test "lfn write: 13 / 14 / 26-character group boundaries" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    const n13 = "/Thirteen1.chr";
    const n14 = "/Fourteen12.chr";
    const n26 = "/TwentySixCharsHere.picture";
    try std.testing.expectEqual(@as(usize, 13), n13[1..].len);
    try std.testing.expectEqual(@as(usize, 14), n14[1..].len);
    try std.testing.expectEqual(@as(usize, 26), n26[1..].len);

    try writeAndVerify(mount, n13);
    try writeAndVerify(mount, n14);
    try writeAndVerify(mount, n26);

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", collectCb, &l));
    try std.testing.expectEqual(@as(u32, 3), l.count);
    try std.testing.expectEqualStrings("Thirteen1.chr", listNameAt(&l, 0));
    try std.testing.expectEqualStrings("Fourteen12.chr", listNameAt(&l, 1));
    try std.testing.expectEqualStrings("TwentySixCharsHere.picture", listNameAt(&l, 2));

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 3), r.live);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);
    try std.testing.expectEqual(@as(u32, 5), r.lfn_slots);
    try std.testing.expectEqual(@as(u32, 5), r.chained);
}

test "lfn write: colliding basis names get ~1 ~2 ~3" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try writeAndVerify(mount, "/Long Document One.txt");
    try writeAndVerify(mount, "/Long Document Two.txt");
    try writeAndVerify(mount, "/Long Document Three.txt");

    const want = [3][]const u8{ "LONGDO~1TXT", "LONGDO~2TXT", "LONGDO~3TXT" };
    var found: u32 = 0;
    for (0..lfn_util.k_lw_per_sec) |i| {
        const ent = lfn_util.internal_root_slot(mount, @intCast(i));
        if (ent[lfn_util.k_lw_off_name] == lfn_util.k_lw_free_perm) break;
        if (ent[lfn_util.k_lw_off_attr] == lfn_util.k_lw_attr_lfn) continue;
        try std.testing.expect(found < 3);
        try std.testing.expectEqualSlices(u8, want[found], ent[0..lfn_util.k_lw_name_len]);
        found += 1;
    }
    try std.testing.expectEqual(@as(u32, 3), found);

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", collectCb, &l));
    try std.testing.expectEqual(@as(u32, 3), l.count);
    try std.testing.expectEqualStrings("Long Document Three.txt", listNameAt(&l, 2));
    try std.testing.expectEqual(@as(u32, 0), lfn_util.internal_count_orphan_slots(mount));
}

test "lfn write: NTRes case flags instead of a chain" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try writeAndVerify(mount, "/data.log");
    try std.testing.expect(try listdirIsExactly(mount, "/", "data.log"));

    const ent = lfn_util.internal_root_slot(mount, 0);
    try std.testing.expectEqualSlices(u8, "DATA    LOG", ent[0..lfn_util.k_lw_name_len]);
    try std.testing.expectEqual(@as(u8, lfn_util.k_lw_ntres_base | lfn_util.k_lw_ntres_ext), ent[lfn_util.k_lw_off_ntres]);

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 1), r.live);
    try std.testing.expectEqual(@as(u32, 0), r.lfn_slots);

    try writeAndVerify(mount, "/Mix.Log");
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 2), r.live);
    try std.testing.expectEqual(@as(u32, 1), r.lfn_slots);
    try std.testing.expectEqual(@as(u32, 1), r.chained);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", collectCb, &l));
    try std.testing.expectEqual(@as(u32, 2), l.count);
    try std.testing.expectEqualStrings("data.log", listNameAt(&l, 0));
    try std.testing.expectEqualStrings("Mix.Log", listNameAt(&l, 1));
}

test "lfn write: base and extension case flags are independent" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try writeAndVerify(mount, "/readme.TXT");
    try writeAndVerify(mount, "/NOTICE.txt");
    try writeAndVerify(mount, "/0123.log");
    try writeAndVerify(mount, "/a1b2{x.log");

    try std.testing.expectEqual(@as(u8, lfn_util.k_lw_ntres_base), lfn_util.internal_root_slot(mount, 0)[lfn_util.k_lw_off_ntres]);
    try std.testing.expectEqual(@as(u8, lfn_util.k_lw_ntres_ext), lfn_util.internal_root_slot(mount, 1)[lfn_util.k_lw_off_ntres]);
    try std.testing.expectEqual(@as(u8, lfn_util.k_lw_ntres_ext), lfn_util.internal_root_slot(mount, 2)[lfn_util.k_lw_off_ntres]);

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", collectCb, &l));
    try std.testing.expectEqual(@as(u32, 4), l.count);
    try std.testing.expectEqualStrings("readme.TXT", listNameAt(&l, 0));
    try std.testing.expectEqualStrings("NOTICE.txt", listNameAt(&l, 1));
    try std.testing.expectEqualStrings("0123.log", listNameAt(&l, 2));
    try std.testing.expectEqualStrings("a1b2{x.log", listNameAt(&l, 3));

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(@as(u32, 0), r.lfn_slots);
}

test "lfn write: a run that does not fit grows the directory" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/SUB"));
    try createEmptyFiles(mount, "/SUB", k_lww_sub_fill);

    try writeAndVerify(mount, "/SUB/Spilling Over The Edge.txt");

    var l: lfn_util.name_list_t = std.mem.zeroes(lfn_util.name_list_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/SUB", collectCb, &l));
    try std.testing.expectEqual(k_lww_sub_fill + 1, l.count);
    try std.testing.expectEqualStrings("Spilling Over The Edge.txt", listNameAt(&l, k_lww_sub_fill));
}

test "lfn write: the fixed root cannot grow -> no_mem" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try createEmptyFiles(mount, "/", k_lww_root_fill);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_fs_open(mount, "/Needs Three Slots Here.txt", c.k_ra8_fs_mode_write, &f),
    );

    var r: lfn_util.scan_result_t = std.mem.zeroes(lfn_util.scan_result_t);
    lfn_util.internal_scan_root_of(mount, &r);
    try std.testing.expectEqual(k_lww_root_fill, r.live);
    try std.testing.expectEqual(@as(u32, 0), r.lfn_slots);
    try std.testing.expectEqual(@as(u32, 0), r.orphans);
}

test "lfn write: unstorable names are refused" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_open(mount, "/who?.txt", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_open(mount, "/", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(mount, "/bad|name"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/D"));
    var toolong: [lfn_util.k_lw_path_cap]u8 = @splat(0);
    const prefix = "/D/";
    @memcpy(toolong[0..prefix.len], prefix);
    const lead: usize = prefix.len;
    @memset(toolong[lead .. lead + lfn_util.k_lw_max_name + 1], 'x');
    toolong[lead + lfn_util.k_lw_max_name + 1] = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_fs_open(mount, toolong[0 .. lead + lfn_util.k_lw_max_name + 1 :0].ptr, c.k_ra8_fs_mode_write, &f),
    );

    toolong[lead + lfn_util.k_lw_max_name] = 0;
    const leaf = toolong[lead .. lead + lfn_util.k_lw_max_name];
    try std.testing.expectEqual(@as(usize, lfn_util.k_lw_max_name), leaf.len);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_open(mount, toolong[0 .. lead + lfn_util.k_lw_max_name :0].ptr, c.k_ra8_fs_mode_write, &f),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expect(try listdirIsExactly(mount, "/D", leaf));
    try std.testing.expectEqual(@as(u32, 0), lfn_util.internal_count_orphan_slots(mount));
}

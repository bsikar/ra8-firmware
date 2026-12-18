const std = @import("std");
const c = @import("storage_test_compat");
const ff_util = @import("fs_fat_file_test_util.zig").forC(c);

const k_oc_lfn_utf8_cap: usize = 742;
const k_stale_sentinel: u64 = 99;
const k_root_dir_lba: usize = 65;
const k_de_off_clus_hi: usize = 20;
const k_de_off_clus_lo: usize = 26;
const k_deep_path_cap: usize = 200;
const k_dec_base: u32 = 10;

fn pathAppend(path: []u8, base_len: usize, seg: []const u8) !usize {
    if ((base_len + seg.len) >= path.len) {
        return error.BufferOverflow;
    }
    @memcpy(path[base_len .. base_len + seg.len], seg);
    const len = base_len + seg.len;
    path[len] = 0;
    return len;
}

fn mkdirNestedChain(h: *c.ra8_fs_mount_t, path: []u8) !usize {
    var base_len: usize = 0;
    for (0..32) |i| {
        const idx: u32 = @intCast(i);
        var seg: [5]u8 = undefined;
        seg[0] = '/';
        seg[1] = 'D';
        seg[2] = '0' + @as(u8, @intCast(idx / k_dec_base));
        seg[3] = '0' + @as(u8, @intCast(idx % k_dec_base));
        seg[4] = 0;
        base_len = try pathAppend(path, base_len, seg[0..4]);
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, @ptrCast(path.ptr)));
    }
    return base_len;
}

test "ra8_fs_fat_file cov: reopen in write mode calls truncate" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    const one: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "DATA.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &one, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "DATA.TXT", c.k_ra8_fs_mode_write, &f));
    var sz: u64 = k_stale_sentinel;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(u64, 0), sz);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs_fat_file cov: open existing in append mode" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    const payload = [_]u8{ 1, 2, 3, 4 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "APND.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &payload, payload.len));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "APND.TXT", c.k_ra8_fs_mode_append, &f));
    var pos: u64 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(@as(u64, 4), pos);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "APND.TXT", c.k_ra8_fs_mode_read, &f));
    pos = k_stale_sentinel;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(@as(u64, 0), pos);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs_fat_file cov: open existing file with full file table" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var tmp: ?*c.ra8_fs_file_t = null;
    for ([_][*:0]const u8{ "A.TXT", "B.TXT", "C.TXT", "D.TXT", "E.TXT" }) |name| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &tmp));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(tmp));
    }

    var fa: ?*c.ra8_fs_file_t = null;
    var fb: ?*c.ra8_fs_file_t = null;
    var fc: ?*c.ra8_fs_file_t = null;
    var fd: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_read, &fa));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "B.TXT", c.k_ra8_fs_mode_read, &fb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "C.TXT", c.k_ra8_fs_mode_read, &fc));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "D.TXT", c.k_ra8_fs_mode_read, &fd));

    var fe: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_open(h, "E.TXT", c.k_ra8_fs_mode_read, &fe));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fa));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fc));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fd));
}

test "ra8_fs_fat_file cov: subdir component name too long" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var path: [k_oc_lfn_utf8_cap + 16]u8 = @splat(0);
    path[0] = '/';
    @memset(path[1 .. 1 + k_oc_lfn_utf8_cap], 'A');
    const suffix = "/FILE.TXT";
    @memcpy(path[1 + k_oc_lfn_utf8_cap .. 1 + k_oc_lfn_utf8_cap + suffix.len], suffix);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, @ptrCast(&path), c.k_ra8_fs_mode_read, &f));
}

test "ra8_fs_fat_file cov: subdir component fails 8.3 pack" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_open(h, "/.HIDDEN/FILE.TXT", c.k_ra8_fs_mode_read, &f));
}

test "ra8_fs_fat_file cov: subdir entry has cluster 0" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/CORR"));

    const off: usize = k_root_dir_lba * @as(usize, @intCast(ff_util.k_cov_block_size));
    ff_util.s_disk.bytes[off + k_de_off_clus_hi] = 0;
    ff_util.s_disk.bytes[off + k_de_off_clus_hi + 1] = 0;
    ff_util.s_disk.bytes[off + k_de_off_clus_lo] = 0;
    ff_util.s_disk.bytes[off + k_de_off_clus_lo + 1] = 0;

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_protocol_error), c.ra8_fs_open(h, "/CORR/FILE.TXT", c.k_ra8_fs_mode_read, &f));
}

test "ra8_fs_fat_file cov: path depth exceeds k_path_max_depth" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var mkdir_path: [k_deep_path_cap]u8 = @splat(0);
    const base_len = try mkdirNestedChain(h.?, &mkdir_path);
    _ = try pathAppend(&mkdir_path, base_len, "/LEAF.TXT");

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, @ptrCast(&mkdir_path), c.k_ra8_fs_mode_read, &f));
}

test "ra8_fs_fat_file cov: resolve_dir propagates not-found error" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var count: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_listdir(h, "/NOMATCH/SUB", ff_util.internal_count_cb, &count));
}

test "ra8_fs_fat_file cov: trailing slash resolves to parent dir" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/SUB"));

    var count: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/SUB/", ff_util.internal_count_cb, &count));
    try std.testing.expectEqual(@as(u32, 0), count);
}

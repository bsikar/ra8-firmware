const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const k_payload_len: usize = 8;

test "unlink: unmounted -> invalid_state (line 395)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    h.?.in_use = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_fs_unlink(h, "/F.TXT"));
    h.?.in_use = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "unlink: missing parent dir -> err (line 404)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_unlink(h, "/NODIR/F.TXT"));
}

test "unlink: a long name that is absent -> not_found" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_unlink(h, "/bad name!"));
}

test "unlink: free_chain FAT read fails -> err (line 421)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    var payload: [k_payload_len]u8 = undefined;
    for (&payload, 0..) |*b, i| {
        b.* = @truncate(i + 1);
    }
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "/DATA.TXT", &payload, payload.len));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_inject(h, 1, 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_unlink(h, "/DATA.TXT"));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "unlink: empty file, dir sector re-read fails -> err (line 427)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "/EMPTY.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_inject(h, 1, 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_unlink(h, "/EMPTY.TXT"));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "rename: null handle/old/new -> null_ptr (lines 582,585,588)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_rename(null, "/A.TXT", "/B.TXT"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_rename(h, null, "/B.TXT"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_rename(h, "/A.TXT", null));
}

test "rename: unmounted -> invalid_state (line 591)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    h.?.in_use = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_fs_rename(h, "/A.TXT", "/B.TXT"));
    h.?.in_use = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "rename: new_path missing parent -> err (line 474)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_rename(h, "/F.TXT", "/NODIR/G.TXT"));
}

test "rename: root vs subdir -> not_supported (line 480)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/SUB"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.ra8_fs_rename(h, "/F.TXT", "/SUB/F.TXT"));
}

test "rename: different subdirs -> not_supported (line 487)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/A"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/B"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.ra8_fs_rename(h, "/A/F.TXT", "/B/F.TXT"));
}

test "rename: absent long old leaf -> not_found" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_rename(h, "/bad name!", "/NEW.TXT"));
}

test "rename: unstorable new leaf -> invalid_arg" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "/OLD.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_rename(h, "/OLD.TXT", "/bad?name"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "/OLD.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "rename: new name already exists -> exists (line 545)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "/A.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "/B.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_exists), c.ra8_fs_rename(h, "/A.TXT", "/B.TXT"));
}

test "rename: old name not found -> not_found (line 552)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_rename(h, "/NOEXIST.TXT", "/NEW.TXT"));
}

test "rename: sector re-read fails after finding old name -> err (line 557)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "/F.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_inject(h, 2, 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_rename(h, "/F.TXT", "/G.TXT"));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

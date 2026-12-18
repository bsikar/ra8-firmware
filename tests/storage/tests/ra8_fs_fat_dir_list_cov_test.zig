const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const k_fill_subdir_files: u32 = 14;
const k_fill_spc2_sub_files: u32 = 15;

test "listdir: unmounted -> invalid_state (line 123)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    h.?.in_use = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_fs_listdir(h, "/", fat_dir.internal_count_cb, null));
    h.?.in_use = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "listdir: exFAT relative name -> not_found" {
    fat_dir.internal_build_exfat_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_listdir(h, "noslash", fat_dir.internal_count_cb, null));
}

test "listdir: exFAT missing subdirectory -> not_found" {
    fat_dir.internal_build_exfat_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_listdir(h, "/sub", fat_dir.internal_count_cb, null));
}

test "listdir: immediate read error -> err (line 149)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_inject(h, 0, 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_listdir(h, "/", fat_dir.internal_count_cb, null));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "listdir: full subdir sector, walk fails -> err (line 156)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/SUB"));
    fat_dir.internal_create_empty_files(h, "/SUB", k_fill_subdir_files);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
    h = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_inject(h, 2, 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_listdir(h, "/SUB", fat_dir.internal_count_cb, null));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "listdir: 16-entry root, no EoD -> k_ra8_ok at line 159" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    fat_dir.internal_create_empty_files(h, "/", 16);
    var cnt: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", fat_dir.internal_count_cb, &cnt));
    try std.testing.expectEqual(@as(u32, 16), cnt);
}

test "dir cursor MC/DC: sector runs out with no entry and no end marker" {
    fat_dir.internal_build_fat16_spc2_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/SUB"));
    fat_dir.internal_create_empty_files(h, "/SUB", k_fill_spc2_sub_files);
    fat_dir.internal_unlink_empty_files(h, "/SUB", k_fill_subdir_files);

    var directory = std.mem.zeroes(c.ra8_fs_dir_t);
    var entry = std.mem.zeroes(c.ra8_fs_dirent_t);
    var present: bool = false;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_dir_open(h, "/SUB", &directory));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_dir_next(&directory, &entry, &present));
    try std.testing.expect(present);
    try std.testing.expectEqualStrings("G14.TXT", std.mem.sliceTo(&entry.name, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_dir_next(&directory, &entry, &present));
    try std.testing.expect(!present);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_dir_close(&directory));
}

test "mkdir: unmounted -> invalid_state (line 355)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    h.?.in_use = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_fs_mkdir(h, "/NEWDIR"));
    h.?.in_use = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "mkdir: exFAT volume -> the exFAT creator" {
    fat_dir.internal_build_exfat_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/DIR"));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_stat(h, "/DIR", &st));
    try std.testing.expect(st.is_directory);
}

test "mkdir: unstorable leaf -> invalid_arg" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_mkdir(h, "/bad?name"));
}

test "mkdir: root dir full -> no_mem from dir_find_free (line 295)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    fat_dir.internal_create_empty_files(h, "/", 16);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_mkdir(h, "/NOROOM"));
}

test "mkdir: alloc_eoc_cluster write fails -> err (line 300)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_wcount(h, 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_mkdir(h, "/NEWDIR"));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "mkdir: cluster_init sector-0 write fails -> free+return (lines 233,305-306)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_wcount(h, 2);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_mkdir(h, "/NEWDIR"));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "mkdir: write_new_dir_entry fails -> free+return (lines 315-316)" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_wcount(h, 3);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_mkdir(h, "/NEWDIR"));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "mkdir SPC=2: extra-sector loop succeeds (lines 237-238, 241)" {
    fat_dir.internal_build_fat16_spc2_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/SUB2"));
    var cnt: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", fat_dir.internal_count_cb, &cnt));
    try std.testing.expectEqual(@as(u32, 1), cnt);
}

test "mkdir SPC=2: extra-sector write fails -> err (line 239)" {
    fat_dir.internal_build_fat16_spc2_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const saved = h.?.backend;
    fat_dir.internal_swap_to_wcount(h, 3);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_mkdir(h, "/NEWDIR"));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

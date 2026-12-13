const std = @import("std");
const c = @import("c");

test "exfat write cov: empty path -> invalid_arg (line 548)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_write_file(h, "/", &dummy, 1));
}

test "exfat write cov: 65-char name -> invalid_arg (line 551)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const k_long_name = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";
    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_write_file(h, k_long_name, &dummy, 1));
}

test "exfat write cov: len=0 creates an empty file" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "X.TXT", &dummy, 0));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_stat(h, "X.TXT", &st));
    try std.testing.expectEqual(@as(u64, 0), st.size_bytes);
}

test "exfat write cov: W1 write fail in write_data (lines 240,494,561)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_wr_remaining = c.k_wc_wr_at_w1;
    const dummy: u8 = 'X';
    try std.testing.expect(c.ra8_fs_write_file(h, "X.TXT", &dummy, 1) != c.k_ra8_ok);
    c.s_wr_remaining = c.k_wc_wr_never;
}

test "exfat write cov: R4 read fail -> lines 273,341,531" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_rd_remaining = c.k_wc_rd_at_r4;
    const dummy: u8 = 'X';
    try std.testing.expect(c.ra8_fs_write_file(h, "X.TXT", &dummy, 1) != c.k_ra8_ok);
    c.s_rd_remaining = c.k_wc_rd_never;
}

test "exfat write cov: a full root grows on the FAT-EOC arm" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.internal_patch_root_full(h, @intCast(c.k_wc_patch_start));
    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "X.TXT", &dummy, 1));
}

test "exfat write cov: R132 fat_get fail -> line 359" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.internal_patch_root_full(h, @intCast(c.k_wc_patch_start));
    c.s_rd_remaining = c.k_wc_rd_fat_get;
    const dummy: u8 = 'X';
    try std.testing.expect(c.ra8_fs_write_file(h, "X.TXT", &dummy, 1) != c.k_ra8_ok);
    c.s_rd_remaining = c.k_wc_rd_never;
}

test "exfat write cov: FAT chain to cluster cluster_g -> lines 364,365" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.internal_patch_root_full(h, @intCast(c.k_wc_patch_start));

    const cluster_g: u32 = h.?.root_cluster + @as(u32, @intCast(c.k_wc_chain_offset));
    const cluster_g_lba: u64 = @as(u64, h.?.partition_base_lba) + h.?.first_data_lba + (@as(u64, cluster_g - 2) * h.?.sectors_per_cluster);

    for (0..h.?.sectors_per_cluster) |s| {
        const off: usize = @intCast((cluster_g_lba + s) * @as(u64, @intCast(c.k_wc_block_size)));
        @memset(c.s_disk.bytes[off .. off + @as(usize, @intCast(c.k_wc_block_size))], 0x00);
    }

    c.internal_disk_set_u32le(c.internal_fat_entry_off(h, h.?.root_cluster), cluster_g);
    c.internal_disk_set_u32le(c.internal_fat_entry_off(h, cluster_g), @intCast(c.k_wc_fat_eoc));

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "X.TXT", &dummy, 1));
}

test "exfat write cov: R10 write_dir_set read fail -> line 441" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_rd_remaining = c.k_wc_rd_at_r10;
    const dummy: u8 = 'X';
    try std.testing.expect(c.ra8_fs_write_file(h, "X.TXT", &dummy, 1) != c.k_ra8_ok);
    c.s_rd_remaining = c.k_wc_rd_never;
}

test "exfat write cov: W3 write_dir_set write fail -> line 448" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_wr_remaining = c.k_wc_wr_at_w3;
    const dummy: u8 = 'X';
    try std.testing.expect(c.ra8_fs_write_file(h, "X.TXT", &dummy, 1) != c.k_ra8_ok);
    c.s_wr_remaining = c.k_wc_wr_never;
}

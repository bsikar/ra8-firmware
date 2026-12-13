const std = @import("std");
const c = @import("c");

test "exfat write cov: EOD hides bitmap -> not_found (lines 82,485,561)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_disk.bytes[c.internal_root_entry_off(h, 0)] = @intCast(c.k_wc_entry_eod);

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_write_file(h, "X.TXT", &dummy, 1));
}

test "exfat write cov: R1 read fail -> error at line 79" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_rd_remaining = c.k_wc_rd_at_r1;
    const dummy: u8 = 'X';
    try std.testing.expect(c.ra8_fs_write_file(h, "X.TXT", &dummy, 1) != c.k_ra8_ok);
    c.s_rd_remaining = c.k_wc_rd_never;
}

test "exfat write cov: R2 read fail -> error at line 124" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_rd_remaining = c.k_wc_rd_at_r2;
    const dummy: u8 = 'X';
    try std.testing.expect(c.ra8_fs_write_file(h, "X.TXT", &dummy, 1) != c.k_ra8_ok);
    c.s_rd_remaining = c.k_wc_rd_never;
}

test "exfat write cov: all clusters used -> no_mem at line 143" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const bmp_lba: u64 = @as(u64, h.?.partition_base_lba) + h.?.first_data_lba;
    for (0..h.?.sectors_per_cluster) |s| {
        const off: usize = @intCast((bmp_lba + s) * @as(u64, @intCast(c.k_wc_block_size)));
        @memset(c.s_disk.bytes[off .. off + @as(usize, @intCast(c.k_wc_block_size))], @intCast(c.k_wc_mask_byte));
    }

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_write_file(h, "X.TXT", &dummy, 1));
}

test "exfat write cov: bmp_switch old-sector write fails (lines 153-155)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_wr_remaining = c.k_wc_wr_at_w1;
    var loaded: u64 = h.?.first_fat_lba;
    var sec: [c.k_wc_block_size]u8 = @splat(0);
    try std.testing.expect(c.priv_exfat_bmp_switch(h, h.?.first_fat_lba + 1, &loaded, &sec) != c.k_ra8_ok);
    c.s_wr_remaining = c.k_wc_wr_never;
}

test "exfat write cov: bmp_switch flush+load -> k_ra8_ok (lines 153,154,157)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var loaded: u64 = h.?.first_fat_lba;
    var sec: [c.k_wc_block_size]u8 = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.priv_exfat_bmp_switch(h, h.?.first_fat_lba + 1, &loaded, &sec));
}

test "exfat write cov: R3 read fail in bmp_switch (lines 160,197,561)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_ctrl_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    c.s_rd_remaining = c.k_wc_rd_at_r3;
    const dummy: u8 = 'X';
    try std.testing.expect(c.ra8_fs_write_file(h, "X.TXT", &dummy, 1) != c.k_ra8_ok);
    c.s_rd_remaining = c.k_wc_rd_never;
}

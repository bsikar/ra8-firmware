const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);

var s_payload: [mut_util.k_mut_payload_two_cls]u8 = @splat(0);

test "exfat mutate cov: unlink nonexistent file -> not_found (line 206)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_unlink(h, "NOFILE.TXT"));
}

test "exfat mutate cov: rename when target exists -> exists (line 429)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "B.TXT", &dummy, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_exists), c.ra8_fs_rename(h, "A.TXT", "B.TXT"));
}

test "exfat mutate cov: rename nonexistent file -> not_found (line 442)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_rename(h, "GHOST.TXT", "OTHER.TXT"));
}

test "exfat mutate cov: stream type mismatch -> matched=0 (lines 131-133)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    mut_util.s_disk.bytes[strm_off] = @intCast(mut_util.k_mut_type_bogus);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: name entry type mismatch -> matched=0 (lines 145-147)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const name_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_name0_idx));
    mut_util.s_disk.bytes[name_off] = 0x00;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: name chunk mismatch (lines 150-152)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "B.TXT", &dummy, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "B.TXT"));
}

test "exfat mutate cov: first_cluster=0 -> early return (lines 283-284)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    mut_util.internal_disk_set_u32le(strm_off + @as(u32, @intCast(mut_util.k_mut_strm_off_clus)), 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: size=0 -> early return (lines 286-287)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    mut_util.internal_disk_set_u32le(strm_off + @as(u32, @intCast(mut_util.k_mut_strm_off_dlen)), 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: FAT-chain 2-cluster free (lines 303-318)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    for (&s_payload, 0..) |*b, i| {
        b.* = @truncate(i & @as(usize, @intCast(mut_util.k_mut_mask_byte)));
    }
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &s_payload, @intCast(mut_util.k_mut_payload_two_cls)));

    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    const first_clus = mut_util.internal_disk_get_u32le(strm_off + @as(u32, @intCast(mut_util.k_mut_strm_off_clus)));
    const second_clus = first_clus + 1;

    mut_util.s_disk.bytes[strm_off + @as(usize, @intCast(mut_util.k_mut_strm_off_flags))] &= ~@as(u8, @intCast(mut_util.k_mut_no_fat_bit));
    mut_util.internal_disk_set_u32le(mut_util.internal_fat_byte(h, first_clus), second_clus);
    mut_util.internal_disk_set_u32le(mut_util.internal_fat_byte(h, second_clus), @intCast(mut_util.k_mut_fat_eoc));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: cyclic FAT chain reports protocol error" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const payload: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &payload, 1));

    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    const first_clus = mut_util.internal_disk_get_u32le(strm_off + @as(u32, @intCast(mut_util.k_mut_strm_off_clus)));
    mut_util.s_disk.bytes[strm_off + @as(usize, @intCast(mut_util.k_mut_strm_off_flags))] &= ~@as(u8, @intCast(mut_util.k_mut_no_fat_bit));
    mut_util.internal_disk_set_u32le(mut_util.internal_fat_byte(h, first_clus), first_clus);

    const saved_count = h.?.count_of_clusters;
    h.?.count_of_clusters = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_protocol_error), c.ra8_fs_unlink(h, "A.TXT"));
    h.?.count_of_clusters = saved_count;
}

test "exfat mutate cov: sec-count 19 -> no_mem (lines 214,332)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const file_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_file0_idx));
    mut_util.s_disk.bytes[file_off + @as(usize, @intCast(mut_util.k_mut_file_secnt_off))] = @intCast(mut_util.k_mut_max_secondary);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: bad stream type -> listdir skip (lines 529-530)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    mut_util.s_disk.bytes[strm_off] = @intCast(mut_util.k_mut_type_bogus);

    var ctx = std.mem.zeroes(mut_util.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", mut_util.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);
}

test "exfat mutate cov: non-name secondary skipped in gather_name (lines 488-489)" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const name_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_name0_idx));
    mut_util.s_disk.bytes[name_off] = @intCast(mut_util.k_mut_type_bogus);

    var ctx = std.mem.zeroes(mut_util.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", mut_util.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);
}

test "exfat mutate cov: listdir propagates a backend read fault" {
    mut_util.internal_build_exfat_volume();
    defer mut_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&mut_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    var ctx = std.mem.zeroes(mut_util.mut_list_ctx_t);
    mut_util.s_mut_rd_fail_in = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.ra8_fs_listdir(h, "/", mut_util.internal_count_cb, &ctx));
    mut_util.s_mut_rd_fail_in = @intCast(mut_util.k_mut_fault_never);
    try std.testing.expectEqual(@as(u32, 0), ctx.count);
}

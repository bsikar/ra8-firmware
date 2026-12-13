const std = @import("std");
const c = @import("c");

var s_payload: [c.k_mut_payload_two_cls]u8 = @splat(0);

test "exfat mutate cov: unlink nonexistent file -> not_found (line 206)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_unlink(h, "NOFILE.TXT"));
}

test "exfat mutate cov: rename when target exists -> exists (line 429)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "B.TXT", &dummy, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_exists), c.ra8_fs_rename(h, "A.TXT", "B.TXT"));
}

test "exfat mutate cov: rename nonexistent file -> not_found (line 442)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_rename(h, "GHOST.TXT", "OTHER.TXT"));
}

test "exfat mutate cov: stream type mismatch -> matched=0 (lines 131-133)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const strm_off = c.internal_root_byte(h, @intCast(c.k_mut_root_strm0_idx));
    c.s_disk.bytes[strm_off] = @intCast(c.k_mut_type_bogus);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: name entry type mismatch -> matched=0 (lines 145-147)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const name_off = c.internal_root_byte(h, @intCast(c.k_mut_root_name0_idx));
    c.s_disk.bytes[name_off] = 0x00;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: name chunk mismatch (lines 150-152)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "B.TXT", &dummy, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "B.TXT"));
}

test "exfat mutate cov: first_cluster=0 -> early return (lines 283-284)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const strm_off = c.internal_root_byte(h, @intCast(c.k_mut_root_strm0_idx));
    c.internal_disk_set_u32le(strm_off + @as(u32, @intCast(c.k_mut_strm_off_clus)), 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: size=0 -> early return (lines 286-287)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const strm_off = c.internal_root_byte(h, @intCast(c.k_mut_root_strm0_idx));
    c.internal_disk_set_u32le(strm_off + @as(u32, @intCast(c.k_mut_strm_off_dlen)), 0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: FAT-chain 2-cluster free (lines 303-318)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    for (&s_payload, 0..) |*b, i| {
        b.* = @truncate(i & @as(usize, @intCast(c.k_mut_mask_byte)));
    }
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &s_payload, @intCast(c.k_mut_payload_two_cls)));

    const strm_off = c.internal_root_byte(h, @intCast(c.k_mut_root_strm0_idx));
    const first_clus = c.internal_disk_get_u32le(strm_off + @as(u32, @intCast(c.k_mut_strm_off_clus)));
    const second_clus = first_clus + 1;

    c.s_disk.bytes[strm_off + @as(usize, @intCast(c.k_mut_strm_off_flags))] &= ~@as(u8, @intCast(c.k_mut_no_fat_bit));
    c.internal_disk_set_u32le(c.internal_fat_byte(h, first_clus), second_clus);
    c.internal_disk_set_u32le(c.internal_fat_byte(h, second_clus), @intCast(c.k_mut_fat_eoc));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: cyclic FAT chain reports protocol error" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const payload: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &payload, 1));

    const strm_off = c.internal_root_byte(h, @intCast(c.k_mut_root_strm0_idx));
    const first_clus = c.internal_disk_get_u32le(strm_off + @as(u32, @intCast(c.k_mut_strm_off_clus)));
    c.s_disk.bytes[strm_off + @as(usize, @intCast(c.k_mut_strm_off_flags))] &= ~@as(u8, @intCast(c.k_mut_no_fat_bit));
    c.internal_disk_set_u32le(c.internal_fat_byte(h, first_clus), first_clus);

    const saved_count = h.?.count_of_clusters;
    h.?.count_of_clusters = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_protocol_error), c.ra8_fs_unlink(h, "A.TXT"));
    h.?.count_of_clusters = saved_count;
}

test "exfat mutate cov: sec-count 19 -> no_mem (lines 214,332)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const file_off = c.internal_root_byte(h, @intCast(c.k_mut_root_file0_idx));
    c.s_disk.bytes[file_off + @as(usize, @intCast(c.k_mut_file_secnt_off))] = @intCast(c.k_mut_max_secondary);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_unlink(h, "A.TXT"));
}

test "exfat mutate cov: bad stream type -> listdir skip (lines 529-530)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const strm_off = c.internal_root_byte(h, @intCast(c.k_mut_root_strm0_idx));
    c.s_disk.bytes[strm_off] = @intCast(c.k_mut_type_bogus);

    var ctx = std.mem.zeroes(c.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", c.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);
}

test "exfat mutate cov: non-name secondary skipped in gather_name (lines 488-489)" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    const name_off = c.internal_root_byte(h, @intCast(c.k_mut_root_name0_idx));
    c.s_disk.bytes[name_off] = @intCast(c.k_mut_type_bogus);

    var ctx = std.mem.zeroes(c.mut_list_ctx_t);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", c.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);
}

test "exfat mutate cov: listdir propagates a backend read fault" {
    c.internal_build_exfat_volume();
    defer c.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&c.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    const dummy: u8 = 'A';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write_file(h, "A.TXT", &dummy, 1));

    var ctx = std.mem.zeroes(c.mut_list_ctx_t);
    c.s_mut_rd_fail_in = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_out_of_range), c.ra8_fs_listdir(h, "/", c.internal_count_cb, &ctx));
    c.s_mut_rd_fail_in = @intCast(c.k_mut_fault_never);
    try std.testing.expectEqual(@as(u32, 0), ctx.count);
}

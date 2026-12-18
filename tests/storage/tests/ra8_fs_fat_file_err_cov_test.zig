const std = @import("std");
const c = @import("storage_test_compat");
const ff_util = @import("fs_fat_file_test_util.zig").forC(c);

test "ra8_fs_fat_file cov: root directory full returns no_mem" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var tmp: ?*c.ra8_fs_file_t = null;
    const names = [_][*:0]const u8{
        "F00.TXT", "F01.TXT", "F02.TXT", "F03.TXT",
        "F04.TXT", "F05.TXT", "F06.TXT", "F07.TXT",
        "F08.TXT", "F09.TXT", "F10.TXT", "F11.TXT",
        "F12.TXT", "F13.TXT", "F14.TXT", "F15.TXT",
    };
    for (names) |name| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &tmp));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(tmp));
    }
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_open(h, "F16.TXT", c.k_ra8_fs_mode_write, &tmp));
}

test "ra8_fs_fat_file cov: create new file with full slot table" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var tmp: ?*c.ra8_fs_file_t = null;
    for ([_][*:0]const u8{ "PA.TXT", "PB.TXT", "PC.TXT", "PD.TXT" }) |name| {
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &tmp));
        try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(tmp));
    }

    var fa: ?*c.ra8_fs_file_t = null;
    var fb: ?*c.ra8_fs_file_t = null;
    var fc: ?*c.ra8_fs_file_t = null;
    var fd: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "PA.TXT", c.k_ra8_fs_mode_read, &fa));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "PB.TXT", c.k_ra8_fs_mode_read, &fb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "PC.TXT", c.k_ra8_fs_mode_read, &fc));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "PD.TXT", c.k_ra8_fs_mode_read, &fd));

    var fn_h: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_fs_open(h, "NEW.TXT", c.k_ra8_fs_mode_write, &fn_h));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fa));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fc));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(fd));
}

test "ra8_fs_fat_file cov: ra8_fs_open on unmounted handle" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_fs_open(h, "DEAD.TXT", c.k_ra8_fs_mode_read, &f));
}

test "ra8_fs_fat_file cov: ra8_fs_open dispatches to exFAT" {
    ff_util.internal_build_exfat_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_open(h, "EFILE.TXT", c.k_ra8_fs_mode_read, &f));
}

test "ra8_fs_fat_file cov: free_chain write error propagates through truncate" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));

    var f: ?*c.ra8_fs_file_t = null;
    const one: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "WFAIL.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &one, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const saved = h.?.backend;
    ff_util.internal_swap_to_inject(h, @intCast(ff_util.k_cov_reads_inf), 1);
    var f2: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_open(h, "WFAIL.TXT", c.k_ra8_fs_mode_write, &f2));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "ra8_fs_fat_file cov: directory read error inside priv_truncate_existing" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));

    var f: ?*c.ra8_fs_file_t = null;
    const one: u8 = 'Y';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "RFAIL.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &one, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));

    const saved = h.?.backend;
    ff_util.internal_swap_to_inject(h, 2, 0);
    var f2: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_open(h, "RFAIL.TXT", c.k_ra8_fs_mode_write, &f2));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "ra8_fs_fat_file cov: read error in priv_write_new_dir_entry" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));

    const saved = h.?.backend;
    ff_util.internal_swap_to_inject(h, 3, 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_open(h, "NDIR.TXT", c.k_ra8_fs_mode_write, &f));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

test "ra8_fs_fat_file cov: dir_find I/O error propagated at ra8_fs_open line 484" {
    ff_util.internal_build_fat16_volume();
    defer ff_util.internal_free_volume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&ff_util.s_backend, &h));

    const saved = h.?.backend;
    ff_util.internal_swap_to_inject(h, 0, 0);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_fs_open(h, "FIND.TXT", c.k_ra8_fs_mode_read, &f));
    h.?.backend = saved;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
}

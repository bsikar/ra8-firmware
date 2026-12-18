const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_mc_entry_size: usize = 32;
const k_mc_attr_off: usize = 11;
const k_mc_attr_lfn: u8 = 0x0F;
const k_mc_first_clus: u32 = 2;
const k_mc_xf_lbl_off: usize = 64;
const k_mc_xf_lbl_cnt: usize = 1;
const k_mc_bad_count: u8 = 20;
const k_mc_entries_per_sector: u32 = 16;

fn fmtFaultMount(blocks: u32, fs_type: c.ra8_fs_type_t) !*c.ra8_fs_mount_t {
    fmt_fix.internal_alloc_garbage_card(blocks);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = fs_type;
    opts.label = "COV";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    fmt_fix.internal_fault_reset();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
    fmt_fix.internal_fault_reset();
    return h.?;
}

fn exfatRootByte(h: *const c.ra8_fs_mount_t) usize {
    const lba: u64 = h.partition_base_lba + h.first_data_lba +
        (@as(u64, h.root_cluster - k_mc_first_clus) * @as(u64, h.sectors_per_cluster));
    return @intCast(lba * @as(u64, fmt_fix.k_fmt_block_size));
}

fn cStrSlice(buf: []const u8) []const u8 {
    const len = std.mem.indexOfScalar(u8, buf, 0) orelse buf.len;
    return buf[0..len];
}

test "fw_fs free_space cov: FAT scan + exFAT bitmap read errors" {
    defer fmt_fix.internal_free_volume();
    var sp: c.ra8_fs_space_t = std.mem.zeroes(c.ra8_fs_space_t);

    const fat = try fmtFaultMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16);
    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_free_space(fat, &sp));
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(fat));
    fmt_fix.internal_free_volume();

    const exf = try fmtFaultMount(fmt_fix.k_fmt_blocks_exfat, c.k_ra8_fs_type_exfat);
    defer _ = c.ra8_fs_unmount(exf);
    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_free_space(exf, &sp));
    fmt_fix.internal_fault_reset();
    fmt_fix.s_fault_read_at = 2;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_free_space(exf, &sp));
    fmt_fix.internal_fault_reset();
}

test "fw_fs label cov: FAT get/set read + write errors" {
    defer fmt_fix.internal_free_volume();
    var out: [c.k_ra8_fs_label_cap]u8 = @splat(0);

    const h = try fmtFaultMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16);
    defer _ = c.ra8_fs_unmount(h);

    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_get_label(h, &out, out.len));
    fmt_fix.internal_fault_reset();

    fmt_fix.s_fault_read_at = 2;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_get_label(h, &out, out.len));
    fmt_fix.internal_fault_reset();

    fmt_fix.s_fault_write_all = true;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(h, "X"));
    fmt_fix.internal_fault_reset();

    fmt_fix.s_fault_read_at = 2;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(h, "X"));
    fmt_fix.internal_fault_reset();
}

test "fw_fs label cov: volume-label scan skips a long-name entry" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();

    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "HASLFN";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    const root: usize = @intCast((mount.partition_base_lba + mount.first_root_lba) * @as(u64, fmt_fix.k_fmt_block_size));
    const disk: [*]u8 = fmt_fix.s_disk.bytes;
    @memset(disk[root .. root + k_mc_entry_size], 'A');
    disk[root + k_mc_attr_off] = k_mc_attr_lfn;
    @memset(disk[root + k_mc_entry_size .. root + (2 * k_mc_entry_size)], 0);

    var out: [c.k_ra8_fs_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_get_label(mount, &out, out.len));
    try std.testing.expectEqualStrings("HASLFN", cStrSlice(&out));
}

test "fw_fs label cov: scans walk into the second root sector" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();

    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "FULLSEC";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    const body = [_]u8{ 'z', 'z' };
    for (0..k_mc_entries_per_sector) |i| {
        var name_buf: [16]u8 = @splat(0);
        const s = try std.fmt.bufPrint(&name_buf, "F{d}.BIN", .{i});
        name_buf[s.len] = 0;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_fs_write_file(mount, name_buf[0..s.len :0].ptr, &body, body.len),
        );
    }

    var out: [c.k_ra8_fs_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_get_label(mount, &out, out.len));
    try std.testing.expectEqualStrings("FULLSEC", cStrSlice(&out));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(mount, "WALKED"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_get_label(mount, &out, out.len));
    try std.testing.expectEqualStrings("WALKED", cStrSlice(&out));
}

test "fw_fs label cov: set_label deep read errors (create + clear)" {
    defer fmt_fix.internal_free_volume();

    const h = try fmtFaultMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16);
    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(h, "X"));
    fmt_fix.internal_fault_reset();

    fmt_fix.s_fault_read_at = 3;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(h, "X"));
    fmt_fix.internal_fault_reset();

    fmt_fix.s_fault_read_at = 4;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(h, "X"));
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    fmt_fix.internal_free_volume();

    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "HAVE";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    var p: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &p));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(p.?, "HAVE"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(p.?));
    p = null;
    fmt_fix.internal_fault_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &p));
    const pm = p.?;
    defer _ = c.ra8_fs_unmount(pm);
    fmt_fix.internal_fault_reset();

    fmt_fix.s_fault_read_at = 3;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(pm, "NEW"));
    fmt_fix.internal_fault_reset();

    fmt_fix.s_fault_read_at = 3;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(pm, null));
    fmt_fix.internal_fault_reset();
}

test "fw_fs label cov: exFAT absent/over-long label + I/O errors" {
    defer fmt_fix.internal_free_volume();
    var out: [c.k_ra8_fs_label_cap]u8 = @splat(0);

    const h = try fmtFaultMount(fmt_fix.k_fmt_blocks_exfat, c.k_ra8_fs_type_exfat);
    defer _ = c.ra8_fs_unmount(h);
    const root = exfatRootByte(h);
    const disk: [*]u8 = fmt_fix.s_disk.bytes;

    @memset(disk[root + k_mc_xf_lbl_off .. root + k_mc_xf_lbl_off + k_mc_entry_size], 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_get_label(h, &out, out.len));
    try std.testing.expectEqualStrings("", cStrSlice(&out));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "ABCDEFGHIJK"));
    disk[root + k_mc_xf_lbl_off + k_mc_xf_lbl_cnt] = k_mc_bad_count;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_get_label(h, &out, out.len));
    try std.testing.expectEqual(@as(usize, c.k_ra8_fs_label_cap - 1), cStrSlice(&out).len);

    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_get_label(h, &out, out.len));
    fmt_fix.internal_fault_reset();

    fmt_fix.s_fault_write_all = true;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(h, "Y"));
    fmt_fix.internal_fault_reset();
}

test "fw_fs utime cov: FAT + exFAT resolve/read/write errors" {
    defer fmt_fix.internal_free_volume();
    const body = [_]u8{ 'x', 'y', 'z', 'w' };
    var when: c.ra8_fs_datetime_t = std.mem.zeroes(c.ra8_fs_datetime_t);
    when.year = 2020;
    when.month = 1;
    when.day = 1;

    const fat = try fmtFaultMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(fat, "U.BIN", &body, body.len));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_utime(fat, "/NODIR/x", &when, null, null));
    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_utime(fat, "U.BIN", &when, null, null));
    fmt_fix.internal_fault_reset();
    fmt_fix.s_fault_write_all = true;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_utime(fat, "U.BIN", &when, null, null));
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(fat));
    fmt_fix.internal_free_volume();

    const exf = try fmtFaultMount(fmt_fix.k_fmt_blocks_exfat, c.k_ra8_fs_type_exfat);
    defer _ = c.ra8_fs_unmount(exf);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(exf, "V.BIN", &body, body.len));
    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_utime(exf, "V.BIN", &when, null, null));
    fmt_fix.internal_fault_reset();
    fmt_fix.s_fault_write_all = true;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_utime(exf, "V.BIN", &when, null, null));
    fmt_fix.internal_fault_reset();
}

test "fw_fs set_attr cov: FAT + exFAT resolve/read/write errors" {
    defer fmt_fix.internal_free_volume();
    const body = [_]u8{ 'x', 'y', 'z', 'w' };
    const arc: u8 = @intCast(c.k_ra8_fs_attr_archive);

    const fat = try fmtFaultMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(fat, "U.BIN", &body, body.len));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_set_attr(fat, "/NODIR/x", arc, 0));
    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_attr(fat, "U.BIN", arc, 0));
    fmt_fix.internal_fault_reset();
    fmt_fix.s_fault_write_all = true;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_attr(fat, "U.BIN", arc, 0));
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(fat));
    fmt_fix.internal_free_volume();

    const exf = try fmtFaultMount(fmt_fix.k_fmt_blocks_exfat, c.k_ra8_fs_type_exfat);
    defer _ = c.ra8_fs_unmount(exf);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(exf, "V.BIN", &body, body.len));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_set_attr(exf, "NOPE.BIN", arc, 0));
    fmt_fix.s_fault_read_at = 1;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_attr(exf, "V.BIN", arc, 0));
    fmt_fix.internal_fault_reset();
    fmt_fix.s_fault_write_all = true;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_attr(exf, "V.BIN", arc, 0));
    fmt_fix.internal_fault_reset();
}

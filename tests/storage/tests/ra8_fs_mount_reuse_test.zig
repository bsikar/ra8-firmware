const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_reuse_blocks: u64 = 131072;

fn formatAndMount(fs_type: c.ra8_fs_type_t, label: [*:0]const u8) !*c.ra8_fs_mount_t {
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = fs_type;
    opts.label = label;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    try std.testing.expect(h != null);
    try std.testing.expectEqual(fs_type, h.?.type);
    return h.?;
}

test "fw_fs mount reuse: FAT16 slot reused for exFAT keeps no stale field" {
    fmt_fix.internal_alloc_garbage_card(@intCast(k_reuse_blocks));
    defer fmt_fix.internal_free_volume();

    const fat = try formatAndMount(c.k_ra8_fs_type_fat16, "FIRSTFAT");
    try std.testing.expect(fat.root_entries != 0);
    try std.testing.expect(fat.first_root_lba != 0);
    try std.testing.expect(fat.total_sectors != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(fat));

    const exf = try formatAndMount(c.k_ra8_fs_type_exfat, "SECONDEXF");
    defer _ = c.ra8_fs_unmount(exf);
    try std.testing.expectEqual(fat, exf);
    try std.testing.expectEqual(@as(u16, 0), exf.root_entries);
    try std.testing.expectEqual(@as(u64, 0), exf.first_root_lba);
    try std.testing.expectEqual(k_reuse_blocks - exf.partition_base_lba, exf.total_sectors);
    try std.testing.expect(exf.root_cluster >= 2);
    try std.testing.expect(exf.count_of_clusters != 0);
    try std.testing.expect(exf.partition_base_lba != 0);
}

test "fw_fs mount reuse: exFAT slot reused for FAT16 keeps no stale field" {
    fmt_fix.internal_alloc_garbage_card(@intCast(k_reuse_blocks));
    defer fmt_fix.internal_free_volume();

    const exf = try formatAndMount(c.k_ra8_fs_type_exfat, "EXFFIRST");
    const exf_root = exf.root_cluster;
    try std.testing.expect(exf_root >= 2);
    try std.testing.expect(exf.partition_base_lba != 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(exf));

    const fat = try formatAndMount(c.k_ra8_fs_type_fat16, "FATSECOND");
    defer _ = c.ra8_fs_unmount(fat);
    try std.testing.expectEqual(exf, fat);
    try std.testing.expectEqual(@as(u64, 0), fat.partition_base_lba);
    try std.testing.expect(fat.root_entries != 0);
    try std.testing.expect(fat.first_root_lba != 0);
    try std.testing.expect(fat.total_sectors != 0);
}

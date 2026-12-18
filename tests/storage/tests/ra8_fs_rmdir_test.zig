const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const k_rd_off_name: usize = 0;
const k_rd_off_attr: usize = 11;
const k_rd_off_clus_hi: usize = 20;
const k_rd_off_clus_lo: usize = 26;
const k_rd_name_len: usize = 11;
const k_rd_entry_bytes: usize = 32;
const k_rd_per_sector: usize = 16;
const k_rd_dot_slots: u32 = 2;

const k_rd_marker_deleted: u8 = 0xE5;
const k_rd_attr_lfn: u8 = 0x0F;
const k_rd_lfn_seq: u8 = 0x41;
const k_rd_cluster_first: u32 = 2;
const k_rd_payload: usize = 64;
const k_rd_seed: u32 = 0x33;
const k_rd_seed_stride: u32 = 7;
const k_rd_io_budget_cap: u32 = 64;
const k_rd_entries_none: u32 = 0;
const k_rd_entries_one: u32 = 1;

fn fillPayload(buf: []u8) void {
    for (buf, 0..) |*b, i| {
        const v: u32 = @as(u32, @intCast(i)) *% k_rd_seed_stride +% k_rd_seed;
        b.* = @truncate(v);
    }
}

fn rootDirByte(h: *const c.ra8_fs_mount_t) usize {
    return @intCast((h.partition_base_lba + h.first_root_lba) * @as(u64, fat_dir.k_geo_blk_sz));
}

fn clusterByte(h: *const c.ra8_fs_mount_t, cluster: u32) usize {
    const lba: u64 = h.partition_base_lba + h.first_data_lba +
        (@as(u64, cluster - k_rd_cluster_first) * @as(u64, h.sectors_per_cluster));
    return @intCast(lba * @as(u64, fat_dir.k_geo_blk_sz));
}

fn rootEntryByte(h: *const c.ra8_fs_mount_t, name11: []const u8) !usize {
    const base = rootDirByte(h);
    const disk: [*]const u8 = fat_dir.s_disk.bytes;
    for (0..k_rd_per_sector) |slot| {
        const off = base + (slot * k_rd_entry_bytes);
        if (std.mem.eql(u8, disk[off + k_rd_off_name .. off + k_rd_off_name + k_rd_name_len], name11)) {
            return off;
        }
    }
    return error.RootEntryNotFound;
}

fn entryCluster(entry_off: usize) u32 {
    const e: [*]const u8 = @ptrCast(&fat_dir.s_disk.bytes[entry_off]);
    const hi: u32 = @as(u32, e[k_rd_off_clus_hi]) | (@as(u32, e[k_rd_off_clus_hi + 1]) << 8);
    const lo: u32 = @as(u32, e[k_rd_off_clus_lo]) | (@as(u32, e[k_rd_off_clus_lo + 1]) << 8);
    return (hi << 16) | lo;
}

fn pokeDirSlot(h: *const c.ra8_fs_mount_t, cluster: u32, slot: u32, name0: u8, attr: u8) void {
    const off = clusterByte(h, cluster) + (@as(usize, slot) * k_rd_entry_bytes);
    fat_dir.s_disk.bytes[off + k_rd_off_name] = name0;
    fat_dir.s_disk.bytes[off + k_rd_off_attr] = attr;
}

fn listingSize(h: *c.ra8_fs_mount_t, path: [*:0]const u8) !u32 {
    var count: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, path, fat_dir.internal_count_cb, &count));
    return count;
}

test "rmdir: an empty directory is removed and its cluster reused" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
    try std.testing.expectEqual(k_rd_entries_one, try listingSize(mount, "/"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(mount, "/LOGS"));
    try std.testing.expectEqual(k_rd_entries_none, try listingSize(mount, "/"));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_rmdir(mount, "/LOGS"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
}

test "rmdir: nested directory, then its parent" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS/SCIFI"));

    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.ra8_fs_rmdir(mount, "/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(mount, "/BOOKS/SCIFI"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(mount, "/BOOKS"));
    try std.testing.expectEqual(k_rd_entries_none, try listingSize(mount, "/"));
}

test "rmdir: a non-empty directory is refused and left intact" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
    var data: [k_rd_payload]u8 = @splat(0);
    fillPayload(&data);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/LOGS/A.TXT", &data, k_rd_payload));

    try std.testing.expectEqual(c.k_ra8_err_not_empty, c.ra8_fs_rmdir(mount, "/LOGS"));

    try std.testing.expectEqual(k_rd_entries_one, try listingSize(mount, "/LOGS"));
    var f: ?*c.ra8_fs_file_t = null;
    var got: [k_rd_payload]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/LOGS/A.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, k_rd_payload, &got_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(u32, k_rd_payload), got_len);
    try std.testing.expectEqualSlices(u8, &data, &got);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/LOGS/A.TXT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(mount, "/LOGS"));
}

test "rmdir: a stranded long-name slot is not contents" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
    const cluster = entryCluster(try rootEntryByte(mount, "LOGS       "));
    pokeDirSlot(mount, cluster, k_rd_dot_slots, k_rd_lfn_seq, k_rd_attr_lfn);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(mount, "/LOGS"));
    try std.testing.expectEqual(k_rd_entries_none, try listingSize(mount, "/"));
}

test "rmdir: a sector of deleted slots with no free marker reads as empty" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
    const cluster = entryCluster(try rootEntryByte(mount, "LOGS       "));
    for (k_rd_dot_slots..k_rd_per_sector) |slot| {
        pokeDirSlot(mount, cluster, @intCast(slot), k_rd_marker_deleted, 0);
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(mount, "/LOGS"));
    try std.testing.expectEqual(k_rd_entries_none, try listingSize(mount, "/"));
}

test "rmdir: a regular file is refused" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var data: [k_rd_payload]u8 = @splat(0);
    fillPayload(&data);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/F.TXT", &data, k_rd_payload));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rmdir(mount, "/F.TXT"));
    try std.testing.expectEqual(k_rd_entries_one, try listingSize(mount, "/"));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/F.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "rmdir: argument, root, and lookup guards" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_rmdir(null, "/LOGS"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_rmdir(mount, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rmdir(mount, "/"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rmdir(mount, ""));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_rmdir(mount, "/VERYLONGNAME.TXT"));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_rmdir(mount, "/NOPE"));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_rmdir(mount, "/NOPE/X"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_rmdir(mount, "/LOGS"));
}

test "rmdir: a directory entry with no cluster is corrupt, not empty" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
    const entry_off = try rootEntryByte(mount, "LOGS       ");
    fat_dir.s_disk.bytes[entry_off + k_rd_off_clus_lo] = 0;
    fat_dir.s_disk.bytes[entry_off + k_rd_off_clus_lo + 1] = 0;
    fat_dir.s_disk.bytes[entry_off + k_rd_off_clus_hi] = 0;
    fat_dir.s_disk.bytes[entry_off + k_rd_off_clus_hi + 1] = 0;

    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_fs_rmdir(mount, "/LOGS"));
}

test "rmdir: every read failure on the path is reported" {
    defer fat_dir.internal_free_vol();
    var succeeded = false;
    for (0..k_rd_io_budget_cap) |budget| {
        fat_dir.internal_build_fat16_vol();
        var h: ?*c.ra8_fs_mount_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
        const mount = h.?;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));

        const saved = mount.backend;
        fat_dir.internal_swap_to_inject(mount, @intCast(budget), 0);
        const e = c.ra8_fs_rmdir(mount, "/LOGS");
        mount.backend = saved;

        if (e == c.k_ra8_ok) {
            succeeded = true;
        } else {
            try std.testing.expectEqual(c.k_ra8_err_hw_error, e);
        }
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
        fat_dir.internal_free_vol();
        if (succeeded) break;
    }
    try std.testing.expect(succeeded);
}

test "rmdir: every write failure on the path is reported" {
    defer fat_dir.internal_free_vol();
    var succeeded = false;
    for (0..k_rd_io_budget_cap) |budget| {
        fat_dir.internal_build_fat16_vol();
        var h: ?*c.ra8_fs_mount_t = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
        const mount = h.?;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));

        const saved = mount.backend;
        fat_dir.internal_swap_to_wcount(mount, @intCast(budget));
        const e = c.ra8_fs_rmdir(mount, "/LOGS");
        mount.backend = saved;

        if (e == c.k_ra8_ok) {
            succeeded = true;
        } else {
            try std.testing.expectEqual(c.k_ra8_err_hw_error, e);
        }
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
        fat_dir.internal_free_vol();
        if (succeeded) break;
    }
    try std.testing.expect(succeeded);
}

test "unlink: a directory is refused, its contents are not orphaned" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
    var data: [k_rd_payload]u8 = @splat(0);
    fillPayload(&data);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/LOGS/A.TXT", &data, k_rd_payload));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_unlink(mount, "/LOGS"));

    try std.testing.expectEqual(k_rd_entries_one, try listingSize(mount, "/"));
    try std.testing.expectEqual(k_rd_entries_one, try listingSize(mount, "/LOGS"));
    var f: ?*c.ra8_fs_file_t = null;
    var got: [k_rd_payload]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/LOGS/A.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, k_rd_payload, &got_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(u32, k_rd_payload), got_len);
    try std.testing.expectEqualSlices(u8, &data, &got);
}

test "open: a directory is refused in every mode, and not truncated" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
    var data: [k_rd_payload]u8 = @splat(0);
    fillPayload(&data);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/LOGS/A.TXT", &data, k_rd_payload));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_open(mount, "/LOGS", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_open(mount, "/LOGS", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_open(mount, "/LOGS", c.k_ra8_fs_mode_append, &f));

    try std.testing.expectEqual(k_rd_entries_one, try listingSize(mount, "/LOGS"));
    var got: [k_rd_payload]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/LOGS/A.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, k_rd_payload, &got_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(u32, k_rd_payload), got_len);
    try std.testing.expectEqualSlices(u8, &data, &got);
}

test "write_file: writing over a FAT directory name is refused" {
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));
    var data: [k_rd_payload]u8 = @splat(0);
    fillPayload(&data);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/LOGS/A.TXT", &data, k_rd_payload));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_write_file(mount, "/LOGS", &data, k_rd_payload));
    try std.testing.expectEqual(k_rd_entries_one, try listingSize(mount, "/LOGS"));
}

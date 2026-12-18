const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_sp_fat16_ent: usize = 2;
const k_sp_fat32_ent: usize = 4;
const k_sp_fat32_mask: u32 = 0x0FFFFFFF;
const k_sp_first_clus: u32 = 2;
const k_sp_entry_size: usize = 32;
const k_sp_entries_ps: usize = 16;
const k_sp_bitmap_tag: u8 = 0x81;
const k_sp_de_clus: usize = 20;
const k_sp_bits_byte: usize = 8;
const k_sp_payload: usize = 1300;

fn diskRd32(byte_off: usize) u32 {
    const b: [*]const u8 = fmt_fix.s_disk.bytes;
    return @as(u32, b[byte_off]) |
        (@as(u32, b[byte_off + 1]) << 8) |
        (@as(u32, b[byte_off + 2]) << 16) |
        (@as(u32, b[byte_off + 3]) << 24);
}

fn indepFatFree(h: *const c.ra8_fs_mount_t) u32 {
    const fat_byte: usize = @intCast((h.partition_base_lba + h.first_fat_lba) * @as(u64, fmt_fix.k_fmt_block_size));
    const width: usize = if (h.type == c.k_ra8_fs_type_fat32) k_sp_fat32_ent else k_sp_fat16_ent;
    const disk: [*]const u8 = fmt_fix.s_disk.bytes;
    var free_cnt: u32 = 0;
    var cl: u32 = k_sp_first_clus;
    while (cl < k_sp_first_clus + h.count_of_clusters) : (cl += 1) {
        const off = fat_byte + (@as(usize, cl) * width);
        const v: u32 = if (h.type == c.k_ra8_fs_type_fat32)
            diskRd32(off) & k_sp_fat32_mask
        else
            @as(u32, disk[off]) | (@as(u32, disk[off + 1]) << 8);
        if (v == 0) {
            free_cnt += 1;
        }
    }
    return free_cnt;
}

fn clusByte(h: *const c.ra8_fs_mount_t, cluster: u32) usize {
    const lba: u64 = h.partition_base_lba + h.first_data_lba +
        (@as(u64, cluster - k_sp_first_clus) * @as(u64, h.sectors_per_cluster));
    return @intCast(lba * @as(u64, fmt_fix.k_fmt_block_size));
}

fn indepExfatFree(h: *const c.ra8_fs_mount_t) !u32 {
    const root = clusByte(h, h.root_cluster);
    const disk: [*]const u8 = fmt_fix.s_disk.bytes;
    var bmp_clus: u32 = 0;
    for (0..k_sp_entries_ps) |e| {
        const eo = root + (e * k_sp_entry_size);
        if (disk[eo] == k_sp_bitmap_tag) {
            bmp_clus = diskRd32(eo + k_sp_de_clus);
            break;
        }
    }
    try std.testing.expect(bmp_clus >= k_sp_first_clus);
    const bmp = clusByte(h, bmp_clus);
    var used: u32 = 0;
    for (0..h.count_of_clusters) |i| {
        const byte = disk[bmp + (i / k_sp_bits_byte)];
        const shift: u3 = @intCast(i % k_sp_bits_byte);
        if (((byte >> shift) & 1) != 0) {
            used += 1;
        }
    }
    return h.count_of_clusters - used;
}

fn indepFree(h: *const c.ra8_fs_mount_t) !u32 {
    if (h.type == c.k_ra8_fs_type_exfat) {
        return indepExfatFree(h);
    }
    return indepFatFree(h);
}

fn checkInvariants(h: *const c.ra8_fs_mount_t, sp: *const c.ra8_fs_space_t) !void {
    try std.testing.expectEqual(@as(u64, h.count_of_clusters), sp.total_clusters);
    try std.testing.expectEqual(sp.total_clusters, sp.used_clusters + sp.free_clusters);
    try std.testing.expectEqual(h.sectors_per_cluster * fmt_fix.k_fmt_block_size, sp.bytes_per_cluster);
    try std.testing.expectEqual(sp.total_clusters * sp.bytes_per_cluster, sp.total_bytes);
    try std.testing.expectEqual(sp.free_clusters * sp.bytes_per_cluster, sp.free_bytes);
    try std.testing.expectEqual(sp.used_clusters * sp.bytes_per_cluster, sp.used_bytes);
}

fn spaceCycle(blocks: u32, fs_type: c.ra8_fs_type_t, label: [*:0]const u8) !void {
    fmt_fix.internal_alloc_garbage_card(blocks);
    defer fmt_fix.internal_free_volume();

    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = fs_type;
    opts.label = label;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var before: c.ra8_fs_space_t = std.mem.zeroes(c.ra8_fs_space_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_free_space(mount, &before));
    try checkInvariants(mount, &before);
    try std.testing.expectEqual(@as(u64, try indepFree(mount)), before.free_clusters);
    try std.testing.expect(before.free_clusters > 0);

    var again: c.ra8_fs_space_t = std.mem.zeroes(c.ra8_fs_space_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_free_space(mount, &again));
    try std.testing.expectEqual(before.free_clusters, again.free_clusters);

    var payload: [k_sp_payload]u8 = @splat(0);
    for (&payload, 0..) |*b, i| {
        const v: u32 = @as(u32, @intCast(i)) *% fmt_fix.k_fs_pattern_stride +% fmt_fix.k_fs_pattern_bias;
        b.* = @truncate(v);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "DATA.BIN", &payload, payload.len));

    var after: c.ra8_fs_space_t = std.mem.zeroes(c.ra8_fs_space_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_free_space(mount, &after));
    try checkInvariants(mount, &after);
    try std.testing.expect(after.free_clusters < before.free_clusters);
    try std.testing.expectEqual(@as(u64, try indepFree(mount)), after.free_clusters);
}

test "fw_fs free_space: FAT16 vs an independent FAT scan" {
    try spaceCycle(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, "SPACE16");
}

test "fw_fs free_space: FAT32 (FSInfo cache) vs an independent FAT scan" {
    try spaceCycle(fmt_fix.k_fmt_blocks_fat32, c.k_ra8_fs_type_fat32, "SPACE32");
}

test "fw_fs free_space: exFAT vs an independent bitmap popcount" {
    try spaceCycle(fmt_fix.k_fmt_blocks_exfat, c.k_ra8_fs_type_exfat, "SPACEXF");
}

test "fw_fs free_space MC/DC: (handle||out) NULL pair + invalid_state" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();

    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "GUARD";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;

    var sp: c.ra8_fs_space_t = std.mem.zeroes(c.ra8_fs_space_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_free_space(mount, &sp));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_free_space(null, &sp));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_free_space(mount, null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_free_space(mount, &sp));
}

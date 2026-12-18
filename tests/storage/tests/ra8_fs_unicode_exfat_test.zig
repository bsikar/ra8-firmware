//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-ASCII names on exFAT and NameHash verification against the volume upcase table.

const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const ux_util = @import("fs_unicode_exfat_test_util.zig").forC(c);

var s_volume_upcase: [ux_util.k_ux_bmp_units]u16 = @splat(0);

fn clusterByte(h: [*c]const c.ra8_fs_mount_t, cluster: u32) u32 {
    const lba = h.*.partition_base_lba + h.*.first_data_lba +
        (@as(u64, cluster - 2) * h.*.sectors_per_cluster);
    return @intCast(lba * mut_util.k_mut_block_size);
}

fn diskRd32(off: u32) u32 {
    return ux_util.internal_disk_rd16(off) | (ux_util.internal_disk_rd16(off + 2) << @intCast(mut_util.k_mut_shift_byte16));
}

fn expandVolumeUpcase(base: u32, words: u32) void {
    var idx: u32 = 0;
    var w: u32 = 0;
    while (w < words and idx < ux_util.k_ux_bmp_units) {
        const v = ux_util.internal_disk_rd16(base + (w * 2));
        w += 1;
        if (v != ux_util.k_ux_run_tag) {
            s_volume_upcase[idx] = @intCast(v);
            idx += 1;
            continue;
        }
        if (w >= words) {
            break;
        }
        idx += ux_util.internal_disk_rd16(base + (w * 2));
        w += 1;
    }
}

fn loadVolumeUpcase(h: [*c]const c.ra8_fs_mount_t, out_csum: *u32) !void {
    for (0..ux_util.k_ux_bmp_units) |u| {
        s_volume_upcase[u] = @intCast(u);
    }
    var entry_off: u32 = 0;
    var found = false;
    for (0..ux_util.k_ux_scan_slots) |i| {
        const off = mut_util.internal_root_byte(h, @intCast(i));
        if (mut_util.s_disk.bytes[off] == ux_util.k_ux_type_upcase) {
            entry_off = off;
            found = true;
            break;
        }
    }
    try std.testing.expect(found);
    out_csum.* = diskRd32(entry_off + ux_util.k_ux_upc_off_csum);
    const cluster = diskRd32(entry_off + mut_util.k_mut_strm_off_clus);
    const bytes = diskRd32(entry_off + mut_util.k_mut_strm_off_dlen);
    expandVolumeUpcase(clusterByte(h, cluster), bytes / 2);
}

fn expectedNameHash(units: []const u16) u32 {
    var h: u32 = 0;
    for (units) |unit| {
        const u: u32 = s_volume_upcase[unit];
        const lo: u32 = u & mut_util.k_mut_mask_byte;
        const hi: u32 = (u >> @intCast(mut_util.k_mut_shift_byte8)) & mut_util.k_mut_mask_byte;
        h = ((if ((h & 1) != 0) ux_util.k_ux_csum_hi_bit else 0) + (h >> 1) + lo) & ux_util.k_ux_csum_mask;
        h = ((if ((h & 1) != 0) ux_util.k_ux_csum_hi_bit else 0) + (h >> 1) + hi) & ux_util.k_ux_csum_mask;
    }
    return h;
}

fn seenCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    const want: *?[*:0]const u8 = @ptrCast(@alignCast(ctx));
    if (want.*) |w| {
        if (std.mem.eql(u8, std.mem.sliceTo(name, 0), std.mem.sliceTo(w, 0))) {
            want.* = null;
        }
    }
}

fn listingHolds(h: [*c]c.ra8_fs_mount_t, want: [*:0]const u8) bool {
    var probe: ?[*:0]const u8 = want;
    if (c.ra8_fs_listdir(h, "/", seenCb, @ptrCast(&probe)) != c.k_ra8_ok) {
        return false;
    }
    return probe == null;
}

test "exfat unicode: 2-, 3- and 4-byte names survive every verb" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    const names = [_][*:0]const u8{
        @ptrCast(&ux_util.s_acc_u8),
        @ptrCast(&ux_util.s_cjk_u8),
        @ptrCast(&ux_util.s_emoji_u8),
    };
    const tags = [_][*:0]const u8{
        "unicode_name_2byte",
        "unicode_name_3byte",
        "unicode_name_4byte",
    };

    var payload: [ux_util.k_ux_payload]u8 = @splat(0);
    for (0..ux_util.k_ux_payload) |i| {
        payload[i] = @intCast(i + 1);
    }

    for (names, tags) |name, tag| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, name, &payload, ux_util.k_ux_payload));
        try std.testing.expect(listingHolds(h, name));
        ux_util.internal_unicode_dump_image(tag, @intCast(h.*.partition_base_lba));

        var f: [*c]c.ra8_fs_file_t = null;
        var back: [ux_util.k_ux_payload]u8 = @splat(0);
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_read, &f));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &back, ux_util.k_ux_payload, &got));
        try std.testing.expectEqual(@as(u32, ux_util.k_ux_payload), got);
        try std.testing.expectEqualSlices(u8, &payload, &back);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

        var renamed_buf: [ux_util.k_ux_path_cap]u8 = @splat(0);
        const renamed = try std.mem.printSentinel(&renamed_buf, "x{s}", .{std.mem.sliceTo(name, 0)}, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(h, name, renamed.ptr));
        try std.testing.expect(!listingHolds(h, name));
        try std.testing.expect(listingHolds(h, renamed.ptr));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, renamed.ptr));
        try std.testing.expect(!listingHolds(h, renamed.ptr));
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat unicode: Name entries hold units, NameLength counts units" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    const payload: [1]u8 = .{'x'};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, @ptrCast(&ux_util.s_acc_u8), &payload, 1));

    const strm = mut_util.internal_root_byte(h, mut_util.k_mut_root_strm0_idx);
    const name = mut_util.internal_root_byte(h, mut_util.k_mut_root_name0_idx);
    const want: u32 = ux_util.s_acc_units.len;

    try std.testing.expectEqual(@as(u8, @intCast(want)), mut_util.s_disk.bytes[strm + ux_util.k_ux_strm_off_len]);
    for (0..want) |i| {
        const off: u32 = name + ux_util.k_ux_name_off + @as(u32, @intCast(i * 2));
        try std.testing.expectEqual(@as(u32, ux_util.s_acc_units[i]), ux_util.internal_disk_rd16(off));
    }
    try std.testing.expectEqual(@as(u32, 0), ux_util.internal_disk_rd16(name + ux_util.k_ux_name_off + (want * 2)));

    ux_util.internal_unicode_dump_image("unicode_name_units", @intCast(h.*.partition_base_lba));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat unicode: the stored NameHash is the one a host recomputes" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    var stored_csum: u32 = 0;
    try loadVolumeUpcase(h, &stored_csum);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));

    const names = [_][*:0]const u8{
        @ptrCast(&ux_util.s_acc_u8),
        @ptrCast(&ux_util.s_cjk_u8),
        @ptrCast(&ux_util.s_emoji_u8),
    };
    const unit_slices = [_][]const u16{
        &ux_util.s_acc_units,
        &ux_util.s_cjk_units,
        &ux_util.s_emoji_units,
    };

    const payload: [1]u8 = .{'x'};
    for (names, unit_slices) |name, units| {
        mut_util.internal_build_exfat_volume();
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
        try loadVolumeUpcase(h, &stored_csum);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, name, &payload, 1));

        const strm = mut_util.internal_root_byte(h, mut_util.k_mut_root_strm0_idx);
        try std.testing.expectEqual(@as(u8, @intCast(units.len)), mut_util.s_disk.bytes[strm + ux_util.k_ux_strm_off_len]);
        try std.testing.expectEqual(expectedNameHash(units), ux_util.internal_disk_rd16(strm + ux_util.k_ux_strm_off_hsh));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }

    mut_util.internal_build_exfat_volume();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    try loadVolumeUpcase(h, &stored_csum);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "PLAIN.TXT", &payload, 1));
    const plain_units = [_]u16{ 'P', 'L', 'A', 'I', 'N', '.', 'T', 'X', 'T' };
    const strm = mut_util.internal_root_byte(h, mut_util.k_mut_root_strm0_idx);
    try std.testing.expectEqual(expectedNameHash(&plain_units), ux_util.internal_disk_rd16(strm + ux_util.k_ux_strm_off_hsh));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat unicode: the fold agrees with the volume's own table" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    var stored_csum: u32 = 0;
    try loadVolumeUpcase(h, &stored_csum);
    try std.testing.expectEqual(@as(u32, ux_util.k_ux_upcase_csum), stored_csum);
    try std.testing.expectEqual(@as(u32, ux_util.k_ux_upcase_csum), c.priv_exfat_upcase_checksum());
    try std.testing.expectEqual(@as(u8, 1), h.*.exfat_upcase_ok);

    var mismatches: u32 = 0;
    for (0..ux_util.k_ux_bmp_units) |u| {
        if (c.priv_exfat_upcase_unit(@intCast(u)) != s_volume_upcase[u]) {
            mismatches += 1;
        }
    }
    try std.testing.expectEqual(@as(u32, 0), mismatches);

    var mapped: u32 = 0;
    for (0..ux_util.k_ux_bmp_units) |u| {
        if (s_volume_upcase[u] != @as(u16, @intCast(u))) {
            mapped += 1;
        }
    }
    try std.testing.expect(mapped > ux_util.k_ux_mapped_floor);
    try std.testing.expectEqual(@as(u16, 0x00C9), s_volume_upcase[0x00E9]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat unicode: an upper-case spelling opens an accented name" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));

    const payload: [1]u8 = .{'x'};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, @ptrCast(&ux_util.s_acc_u8), &payload, 1));

    var f: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, @ptrCast(&ux_util.s_acc_upper_u8), c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(h, "CAFE.TXT", c.k_ra8_fs_mode_read, &f));

    try std.testing.expect(listingHolds(h, @ptrCast(&ux_util.s_acc_u8)));
    ux_util.internal_unicode_dump_image("unicode_mixed_case", @intCast(h.*.partition_base_lba));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat unicode: a foreign up-case table refuses non-ASCII, loudly" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();

    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    const upc = mut_util.internal_root_byte(h, mut_util.k_mut_root_upcase_idx);
    try std.testing.expectEqual(@as(u8, ux_util.k_ux_type_upcase), mut_util.s_disk.bytes[upc]);
    try std.testing.expectEqual(@as(u8, 1), h.*.exfat_upcase_ok);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    mut_util.s_disk.bytes[upc + ux_util.k_ux_upc_off_csum] ^= 1;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    try std.testing.expectEqual(@as(u8, 0), h.*.exfat_upcase_ok);

    const payload: [1]u8 = .{'x'};
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_fs_write_file(h, @ptrCast(&ux_util.s_acc_u8), &payload, 1),
    );
    var f: [*c]c.ra8_fs_file_t = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_fs_open(h, @ptrCast(&ux_util.s_acc_u8), c.k_ra8_fs_mode_read, &f),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "PLAIN.TXT", &payload, 1));
    try std.testing.expect(listingHolds(h, "PLAIN.TXT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "PLAIN.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

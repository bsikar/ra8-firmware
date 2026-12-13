//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage test building exFAT unicode images and negative-control NameHash corruption.

const std = @import("std");
const c = @import("c");

fn legacyNameHash(path: [*:0]const u8) u32 {
    var h: u32 = 0;
    for (std.mem.sliceTo(path, 0)) |ch| {
        var uc: u32 = ch;
        if (uc >= 'a' and uc <= 'z') {
            uc -= 'a' - 'A';
        }
        h = ((if ((h & 1) != 0) c.k_ux_csum_hi_bit else 0) + (h >> 1) + uc) & c.k_ux_csum_mask;
        h = ((if ((h & 1) != 0) c.k_ux_csum_hi_bit else 0) + (h >> 1)) & c.k_ux_csum_mask;
    }
    return h;
}

fn setChecksumOf(file_off: u32) u32 {
    var cs: u32 = 0;
    for (0..(c.k_mut_entry_bytes * 3)) |i| {
        if (i == c.k_ux_file_off_csum or i == c.k_ux_file_off_csum + 1) {
            continue;
        }
        const b: u32 = c.s_disk.bytes[file_off + @as(u32, @intCast(i))];
        cs = ((if ((cs & 1) != 0) c.k_ux_csum_hi_bit else 0) + (cs >> 1) + b) & c.k_ux_csum_mask;
    }
    return cs;
}

test "exfat unicode: images for the out-of-band fsck.exfat run" {
    defer c.internal_free_volume();
    c.internal_build_exfat_volume();
    var h: [*c]c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&c.s_backend, &h));

    const payload: [1]u8 = .{'x'};
    const names = [_][*:0]const u8{
        @ptrCast(&c.s_acc_u8),
        @ptrCast(&c.s_cjk_u8),
        @ptrCast(&c.s_emoji_u8),
    };
    for (names) |name| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, name, &payload, 1));
    }
    const base: u32 = @intCast(h.*.partition_base_lba);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    c.internal_unicode_dump_image("unicode_files_three", base);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&c.s_backend, &h));
    const file = c.internal_root_byte(h, c.k_mut_root_file0_idx);
    const strm = c.internal_root_byte(h, c.k_mut_root_strm0_idx);
    const old = legacyNameHash(@ptrCast(&c.s_acc_u8));
    try std.testing.expect(old != c.internal_disk_rd16(strm + c.k_ux_strm_off_hsh));

    c.s_disk.bytes[strm + c.k_ux_strm_off_hsh] = @intCast(old & c.k_mut_mask_byte);
    c.s_disk.bytes[strm + c.k_ux_strm_off_hsh + 1] =
        @intCast((old >> @intCast(c.k_mut_shift_byte8)) & c.k_mut_mask_byte);
    const cs = setChecksumOf(file);
    c.s_disk.bytes[file + c.k_ux_file_off_csum] = @intCast(cs & c.k_mut_mask_byte);
    c.s_disk.bytes[file + c.k_ux_file_off_csum + 1] =
        @intCast((cs >> @intCast(c.k_mut_shift_byte8)) & c.k_mut_mask_byte);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    c.internal_unicode_dump_image("unicode_files_badhash", base);
}

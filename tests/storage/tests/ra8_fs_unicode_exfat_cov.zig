//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage test building exFAT unicode images and negative-control NameHash corruption.

const std = @import("std");
const c = @import("storage_api");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const ux_util = @import("fs_unicode_exfat_test_util.zig").forC(c);

fn legacyNameHash(path: [*:0]const u8) u32 {
    var h: u32 = 0;
    for (std.mem.sliceTo(path, 0)) |ch| {
        var uc: u32 = ch;
        if (uc >= 'a' and uc <= 'z') {
            uc -= 'a' - 'A';
        }
        h = ((if ((h & 1) != 0) ux_util.ux_csum_hi_bit else 0) + (h >> 1) + uc) & ux_util.ux_csum_mask;
        h = ((if ((h & 1) != 0) ux_util.ux_csum_hi_bit else 0) + (h >> 1)) & ux_util.ux_csum_mask;
    }
    return h;
}

fn setChecksumOf(file_off: u32) u32 {
    var cs: u32 = 0;
    for (0..(mut_util.mut_entry_bytes * 3)) |i| {
        if (i == ux_util.ux_file_off_csum or i == ux_util.ux_file_off_csum + 1) {
            continue;
        }
        const b: u32 = mut_util.disk.bytes[file_off + @as(u32, @intCast(i))];
        cs = ((if ((cs & 1) != 0) ux_util.ux_csum_hi_bit else 0) + (cs >> 1) + b) & ux_util.ux_csum_mask;
    }
    return cs;
}

test "exfat unicode: images for the out-of-band fsck.exfat run" {
    defer mut_util.freeVolume();
    mut_util.buildExfatVolume();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));

    const payload: [1]u8 = .{'x'};
    const names = [_][*:0]const u8{
        @ptrCast(&ux_util.acc_u8),
        @ptrCast(&ux_util.cjk_u8),
        @ptrCast(&ux_util.emoji_u8),
    };
    for (names) |name| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, name, &payload, 1));
    }
    const base: u32 = @intCast(h.?.partition_base_lba);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    ux_util.unicodeDumpImage("unicode_files_three", base);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.backend, &h));
    const file = mut_util.rootByte(h, mut_util.mut_root_file0_idx);
    const strm = mut_util.rootByte(h, mut_util.mut_root_strm0_idx);
    const old = legacyNameHash(@ptrCast(&ux_util.acc_u8));
    try std.testing.expect(old != ux_util.diskRd16(strm + ux_util.ux_strm_off_hsh));

    mut_util.disk.bytes[strm + ux_util.ux_strm_off_hsh] = @intCast(old & mut_util.mut_mask_byte);
    mut_util.disk.bytes[strm + ux_util.ux_strm_off_hsh + 1] =
        @intCast((old >> @intCast(mut_util.mut_shift_byte8)) & mut_util.mut_mask_byte);
    const cs = setChecksumOf(file);
    mut_util.disk.bytes[file + ux_util.ux_file_off_csum] = @intCast(cs & mut_util.mut_mask_byte);
    mut_util.disk.bytes[file + ux_util.ux_file_off_csum + 1] =
        @intCast((cs >> @intCast(mut_util.mut_shift_byte8)) & mut_util.mut_mask_byte);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    ux_util.unicodeDumpImage("unicode_files_badhash", base);
}

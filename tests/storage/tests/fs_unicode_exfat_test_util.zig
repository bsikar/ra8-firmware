// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixtures for the exFAT non-ASCII name suites.

const std = @import("std");
const mut_mod = @import("fs_fat_exfat_mutate_test_util.zig");

pub fn forC(comptime C: type) type {
    const m = mut_mod.forC(C);
    return struct {
        pub const ux_path_cap: u32 = 320;
        pub const ux_units_cap: u32 = 64;
        pub const ux_bmp_units: u32 = 65536;
        pub const ux_upc_off_csum: u32 = 4;
        pub const ux_strm_off_len: u32 = 3;
        pub const ux_strm_off_hsh: u32 = 4;
        pub const ux_name_off: u32 = 2;
        pub const ux_per_entry: u32 = 15;
        pub const ux_type_upcase: u32 = 0x82;
        pub const ux_run_tag: u32 = 0xFFFF;
        pub const ux_csum_hi_bit: u32 = 0x8000;
        pub const ux_upcase_csum: u32 = 0xE619D30D;
        pub const ux_payload: u32 = 64;
        pub const ux_scan_slots: u32 = 64;
        pub const ux_mapped_floor: u32 = 800;
        pub const ux_file_off_csum: u32 = 2;
        pub const ux_csum_mask: u32 = 0xFFFF;

        pub const acc_u8 = [_:0]u8{ 'C', 'a', 'f', 0xC3, 0xA9, '.', 't', 'x', 't' };
        pub const acc_units = [_]u16{ 'C', 'a', 'f', 0x00E9, '.', 't', 'x', 't' };
        pub const cjk_u8 = [_:0]u8{ 0xE4, 0xBD, 0xA0, 0xE5, 0xA5, 0xBD, '.', 't', 'x', 't' };
        pub const cjk_units = [_]u16{ 0x4F60, 0x597D, '.', 't', 'x', 't' };
        pub const emoji_u8 = [_:0]u8{ 0xF0, 0x9F, 0x98, 0x80, '.', 't', 'x', 't' };
        pub const emoji_units = [_]u16{ 0xD83D, 0xDE00, '.', 't', 'x', 't' };
        pub const acc_upper_u8 = [_:0]u8{ 'C', 'A', 'F', 0xC3, 0x89, '.', 'T', 'X', 'T' };

        pub fn diskRd16(off: u32) u32 {
            return @as(u32, m.disk.bytes[off]) |
                (@as(u32, m.disk.bytes[off + 1]) << @intCast(m.mut_shift_byte8));
        }

        pub fn unicodeDumpImage(tag: []const u8, base_lba: u32) void {
            const dir = std.testing.environ.getPosix("RA8_EXFAT_DUMP_DIR") orelse return;
            if (m.disk.bytes.len == 0) return;
            var path_buf: [ux_path_cap]u8 = undefined;
            const path_s = std.fmt.bufPrint(&path_buf, "{s}/{s}.img", .{ dir, tag }) catch return;
            const base: usize = @as(usize, base_lba) * m.mut_block_size;
            const total: usize = @as(usize, m.disk.block_count) * m.mut_block_size;
            std.Io.Dir.cwd().writeFile(std.testing.io, .{
                .sub_path = path_s,
                .data = m.disk.bytes[base..total],
            }) catch @panic("short dump write");
        }
    };
}

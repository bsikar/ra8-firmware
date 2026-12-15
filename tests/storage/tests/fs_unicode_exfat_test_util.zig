// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixtures for the exFAT non-ASCII name suites.

const std = @import("std");
const mut_mod = @import("fs_fat_exfat_mutate_test_util.zig");

pub fn forC(comptime C: type) type {
    const m = mut_mod.forC(C);
    return struct {
        pub const k_ux_path_cap: u32 = 320;
        pub const k_ux_units_cap: u32 = 64;
        pub const k_ux_bmp_units: u32 = 65536;
        pub const k_ux_upc_off_csum: u32 = 4;
        pub const k_ux_strm_off_len: u32 = 3;
        pub const k_ux_strm_off_hsh: u32 = 4;
        pub const k_ux_name_off: u32 = 2;
        pub const k_ux_per_entry: u32 = 15;
        pub const k_ux_type_upcase: u32 = 0x82;
        pub const k_ux_run_tag: u32 = 0xFFFF;
        pub const k_ux_csum_hi_bit: u32 = 0x8000;
        pub const k_ux_upcase_csum: u32 = 0xE619D30D;
        pub const k_ux_payload: u32 = 64;
        pub const k_ux_scan_slots: u32 = 64;
        pub const k_ux_mapped_floor: u32 = 800;
        pub const k_ux_file_off_csum: u32 = 2;
        pub const k_ux_csum_mask: u32 = 0xFFFF;

        pub const s_acc_u8 = [_:0]u8{ 'C', 'a', 'f', 0xC3, 0xA9, '.', 't', 'x', 't' };
        pub const s_acc_units = [_]u16{ 'C', 'a', 'f', 0x00E9, '.', 't', 'x', 't' };
        pub const s_cjk_u8 = [_:0]u8{ 0xE4, 0xBD, 0xA0, 0xE5, 0xA5, 0xBD, '.', 't', 'x', 't' };
        pub const s_cjk_units = [_]u16{ 0x4F60, 0x597D, '.', 't', 'x', 't' };
        pub const s_emoji_u8 = [_:0]u8{ 0xF0, 0x9F, 0x98, 0x80, '.', 't', 'x', 't' };
        pub const s_emoji_units = [_]u16{ 0xD83D, 0xDE00, '.', 't', 'x', 't' };
        pub const s_acc_upper_u8 = [_:0]u8{ 'C', 'A', 'F', 0xC3, 0x89, '.', 'T', 'X', 'T' };

        pub fn internal_disk_rd16(off: u32) u32 {
            return @as(u32, m.s_disk.bytes[off]) |
                (@as(u32, m.s_disk.bytes[off + 1]) << @intCast(m.k_mut_shift_byte8));
        }

        pub fn internal_unicode_dump_image(tag: [*:0]const u8, base_lba: u32) void {
            const dir_ptr = std.c.getenv("RA8_EXFAT_DUMP_DIR") orelse return;
            if (m.s_disk.bytes == null) return;
            var path_buf: [k_ux_path_cap]u8 = undefined;
            const path_s = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "{s}/{s}.img", .{ std.mem.span(dir_ptr), std.mem.span(tag) }) catch return;
            path_buf[path_s.len] = 0;
            const path: [*:0]const u8 = @ptrCast(&path_buf);
            const fp = std.c.fopen(path, "wb") orelse @panic("short dump write");
            defer _ = std.c.fclose(fp);
            const base: usize = @as(usize, base_lba) * m.k_mut_block_size;
            const total: usize = @as(usize, m.s_disk.block_count) * m.k_mut_block_size;
            if (std.c.fwrite(m.s_disk.bytes + base, 1, total - base, fp) != total - base) {
                @panic("short dump write");
            }
        }
    };
}

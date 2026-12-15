// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for the exFAT streaming-write test executables.

const std = @import("std");
const mut_mod = @import("fs_fat_exfat_mutate_test_util.zig");

pub fn forC(comptime C: type) type {
    const m = mut_mod.forC(C);
    return struct {
        pub const k_xs_sub_sector: u32 = 300;
        pub const k_xs_one_cluster: u32 = 4096;
        pub const k_xs_multi_cluster: u32 = 13777;
        pub const k_xs_chunk: u32 = 333;
        pub const k_xs_big_chunk: u32 = 65536;
        pub const k_xs_seed_a: u32 = 0x11;
        pub const k_xs_seed_b: u32 = 0x6D;
        pub const k_xs_seed_stride: u32 = 7;
        pub const k_xs_off_strm_valid: u32 = 8;
        pub const k_xs_off_strm_dlen: u32 = 0x18;
        pub const k_xs_off_dlen_hi: u32 = 0x1C;
        pub const k_xs_off_strm_clus: u32 = 0x14;
        pub const k_xs_off_strm_flags: u32 = 1;
        pub const k_xs_off_file_csum: u32 = 2;
        pub const k_xs_flag_poss: u32 = 0x01;
        pub const k_xs_flag_contig: u32 = 0x03;
        pub const k_xs_csum_hi_bit: u32 = 0x8000;
        pub const k_xs_dump_path_cap: u32 = 512;

        pub fn internal_stream_byte_at(pos: u32, seed: u8) u8 {
            return @truncate((pos * k_xs_seed_stride) + seed);
        }

        pub fn internal_stream_fill_at(buf: [*c]u8, len: u32, pos: u32, seed: u8) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                buf[i] = internal_stream_byte_at(pos + i, seed);
            }
        }

        var s_write_buf: [k_xs_big_chunk]u8 = @splat(0);
        var s_read_buf: [k_xs_big_chunk]u8 = @splat(0);

        pub fn internal_stream_write_pattern(f: ?*C.ra8_fs_file_t, total: u32, chunk: u32, base: u32, seed: u8) void {
            var done: u32 = 0;
            while (done < total) {
                const n = @min(total - done, chunk);
                internal_stream_fill_at(&s_write_buf, n, base + done, seed);
                if (C.ra8_fs_write(f, &s_write_buf, n) != C.k_ra8_ok) @panic("stream write failed");
                done += n;
            }
        }

        pub fn internal_stream_expect_span(got: [*c]const u8, len: u32, pos: u32, seed: u8) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                if (got[i] != internal_stream_byte_at(pos + i, seed)) {
                    std.debug.print("content mismatch at offset {d}\n", .{pos + i});
                    @panic("internal_stream_expect_span mismatch");
                }
            }
        }

        pub fn internal_stream_expect_contents(h: ?*C.ra8_fs_mount_t, name: [*:0]const u8, total: u32, seed: u8) void {
            var f: ?*C.ra8_fs_file_t = null;
            if (C.ra8_fs_open(h, name, C.k_ra8_fs_mode_read, &f) != C.k_ra8_ok) @panic("open read failed");
            var size: u64 = 0;
            if (C.ra8_fs_size(f, &size) != C.k_ra8_ok or size != total) @panic("size mismatch");
            var pos: u32 = 0;
            while (pos < total) {
                const want = @min(total - pos, k_xs_big_chunk);
                var got: u32 = 0;
                if (C.ra8_fs_read(f, &s_read_buf, want, &got) != C.k_ra8_ok or got != want) @panic("read failed");
                internal_stream_expect_span(&s_read_buf, got, pos, seed);
                pos += got;
            }
            if (C.ra8_fs_close(f) != C.k_ra8_ok) @panic("close failed");
        }

        pub fn internal_stream_strm0_off(h: ?*const C.ra8_fs_mount_t) u32 {
            return m.internal_root_byte(h, m.k_mut_root_strm0_idx);
        }

        pub fn internal_stream_set_checksum(h: ?*const C.ra8_fs_mount_t, file_idx: u32, count: u32) u16 {
            const base = m.internal_root_byte(h, file_idx);
            const bytes = count * m.k_mut_entry_bytes;
            var cs: u16 = 0;
            var i: u32 = 0;
            while (i < bytes) : (i += 1) {
                if (i == k_xs_off_file_csum or i == k_xs_off_file_csum + 1) continue;
                const hi: u16 = if ((cs & 1) != 0) @intCast(k_xs_csum_hi_bit) else 0;
                cs = hi +% (cs >> 1) +% @as(u16, m.s_disk.bytes[base + i]);
            }
            return cs;
        }

        pub fn internal_stream_dump_image(tag: [*:0]const u8, h_in: ?*const C.ra8_fs_mount_t) void {
            const h = h_in.?;
            const dir_ptr = std.c.getenv("RA8_EXFAT_DUMP_DIR") orelse return;
            if (m.s_disk.bytes == null) return;
            var path_buf: [k_xs_dump_path_cap]u8 = undefined;
            const path_s = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "{s}/{s}.img", .{ std.mem.span(dir_ptr), std.mem.span(tag) }) catch return;
            path_buf[path_s.len] = 0;
            const path: [*:0]const u8 = @ptrCast(&path_buf);
            const fp = std.c.fopen(path, "wb") orelse @panic("short dump write");
            defer _ = std.c.fclose(fp);
            const base: usize = @as(usize, h.partition_base_lba) * m.k_mut_block_size;
            const total: usize = @as(usize, m.s_disk.block_count) * m.k_mut_block_size;
            if (std.c.fwrite(m.s_disk.bytes + base, 1, total - base, fp) != total - base) {
                @panic("short dump write");
            }
        }
    };
}

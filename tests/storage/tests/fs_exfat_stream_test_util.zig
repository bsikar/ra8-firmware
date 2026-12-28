// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for the exFAT streaming-write test executables.

const std = @import("std");
const mut_mod = @import("fs_fat_exfat_mutate_test_util.zig");

pub fn forC(comptime C: type) type {
    const m = mut_mod.forC(C);
    return struct {
        pub const xs_sub_sector: u32 = 300;
        pub const xs_one_cluster: u32 = 4096;
        pub const xs_multi_cluster: u32 = 13777;
        pub const xs_chunk: u32 = 333;
        pub const xs_big_chunk: u32 = 65536;
        pub const xs_seed_a: u32 = 0x11;
        pub const xs_seed_b: u32 = 0x6D;
        pub const xs_seed_stride: u32 = 7;
        pub const xs_off_strm_valid: u32 = 8;
        pub const xs_off_strm_dlen: u32 = 0x18;
        pub const xs_off_dlen_hi: u32 = 0x1C;
        pub const xs_off_strm_clus: u32 = 0x14;
        pub const xs_off_strm_flags: u32 = 1;
        pub const xs_off_file_csum: u32 = 2;
        pub const xs_flag_poss: u32 = 0x01;
        pub const xs_flag_contig: u32 = 0x03;
        pub const xs_csum_hi_bit: u32 = 0x8000;
        pub const xs_dump_path_cap: u32 = 512;

        pub fn streamByteAt(pos: u32, seed: u8) u8 {
            return @truncate((pos * xs_seed_stride) + seed);
        }

        pub fn streamFillAt(buf: ?[*]u8, len: u32, pos: u32, seed: u8) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                buf.?[i] = streamByteAt(pos + i, seed);
            }
        }

        var write_buf: [xs_big_chunk]u8 = @splat(0);
        var read_buf: [xs_big_chunk]u8 = @splat(0);

        pub fn streamWritePattern(f: ?*C.Ra8FsFile, total: u32, chunk: u32, base: u32, seed: u8) void {
            var done: u32 = 0;
            while (done < total) {
                const n = @min(total - done, chunk);
                streamFillAt(&write_buf, n, base + done, seed);
                if (C.ra8_fs_write(f, &write_buf, n) != C.k_ra8_ok) @panic("stream write failed");
                done += n;
            }
        }

        pub fn streamExpectSpan(got: ?[*]const u8, len: u32, pos: u32, seed: u8) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                if (got.?[i] != streamByteAt(pos + i, seed)) {
                    std.debug.print("content mismatch at offset {d}\n", .{pos + i});
                    @panic("internal_stream_expect_span mismatch");
                }
            }
        }

        pub fn streamExpectContents(h: ?*C.Ra8FsMount, name: [*:0]const u8, total: u32, seed: u8) void {
            var f: ?*C.Ra8FsFile = null;
            if (C.ra8_fs_open(h, name, C.k_ra8_fs_mode_read, &f) != C.k_ra8_ok) @panic("open read failed");
            var size: u64 = 0;
            if (C.ra8_fs_size(f, &size) != C.k_ra8_ok or size != total) @panic("size mismatch");
            var pos: u32 = 0;
            while (pos < total) {
                const want = @min(total - pos, xs_big_chunk);
                var got: u32 = 0;
                if (C.ra8_fs_read(f, &read_buf, want, &got) != C.k_ra8_ok or got != want) @panic("read failed");
                streamExpectSpan(&read_buf, got, pos, seed);
                pos += got;
            }
            if (C.ra8_fs_close(f) != C.k_ra8_ok) @panic("close failed");
        }

        pub fn streamStrm0Off(h: ?*const C.Ra8FsMount) u32 {
            return m.rootByte(h, m.mut_root_strm0_idx);
        }

        pub fn streamSetChecksum(h: ?*const C.Ra8FsMount, file_idx: u32, count: u32) u16 {
            const base = m.rootByte(h, file_idx);
            const bytes = count * m.mut_entry_bytes;
            var cs: u16 = 0;
            var i: u32 = 0;
            while (i < bytes) : (i += 1) {
                if (i == xs_off_file_csum or i == xs_off_file_csum + 1) continue;
                const hi: u16 = if ((cs & 1) != 0) @intCast(xs_csum_hi_bit) else 0;
                cs = hi +% (cs >> 1) +% @as(u16, m.disk.bytes[base + i]);
            }
            return cs;
        }

        pub fn streamDumpImage(tag: []const u8, h_in: ?*const C.Ra8FsMount) void {
            const h = h_in.?;
            const dir = std.testing.environ.getPosix("RA8_EXFAT_DUMP_DIR") orelse return;
            if (m.disk.bytes.len == 0) return;
            var path_buf: [xs_dump_path_cap]u8 = undefined;
            const path_s = std.fmt.bufPrint(&path_buf, "{s}/{s}.img", .{ dir, tag }) catch return;
            const base: usize = @as(usize, h.partition_base_lba) * m.mut_block_size;
            const total: usize = @as(usize, m.disk.block_count) * m.mut_block_size;
            std.Io.Dir.cwd().writeFile(std.testing.io, .{
                .sub_path = path_s,
                .data = m.disk.bytes[base..total],
            }) catch @panic("short dump write");
        }
    };
}

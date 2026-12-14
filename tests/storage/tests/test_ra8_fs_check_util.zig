// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared scaffolding for the `ra8_fs_check()` test suites.

const std = @import("std");
const fmt_mod = @import("test_ra8_fs_format_fixture.zig");

pub fn forC(comptime C: type) type {
    const fmt = fmt_mod.forC(C);
    return struct {
        pub const k_chk_fat16_ent: u32 = 2;
        pub const k_chk_first_clus: u32 = 2;
        pub const k_chk_dir_ent: u32 = 32;
        pub const k_chk_dir_ents_ps: u32 = 16;
        pub const k_chk_off_attr: u32 = 11;
        pub const k_chk_off_fst_hi: u32 = 20;
        pub const k_chk_off_fst_lo: u32 = 26;
        pub const k_chk_exfat_eod: u32 = 0x00;
        pub const k_chk_exfat_bitmap: u32 = 0x81;
        pub const k_chk_exfat_upcase: u32 = 0x82;
        pub const k_chk_strm_off_nlen: u32 = 3;
        pub const k_chk_exfat_name_cap: u32 = 64;
        pub const k_chk_nlen_over_cap: u32 = 100;
        pub const k_chk_exfat_file: u32 = 0x85;
        pub const k_chk_off_file_secnt: u32 = 1;
        pub const k_chk_off_set_csum: u32 = 2;
        pub const k_chk_strm_off_hash: u32 = 4;
        pub const k_chk_strm_off_clus: u32 = 0x14;
        pub const k_chk_strm_off_dlen: u32 = 0x18;
        pub const k_chk_csum_hi_bit: u32 = 0x8000;
        pub const k_chk_set_max_bytes: u32 = 608;
        pub const k_chk_payload_mc: u32 = 2600;
        pub const k_chk_payload_ex: u32 = 6000;
        pub const k_chk_eoc_fat16: u32 = 0xFFFF;
        pub const k_chk_bad_fat_val: u32 = 0x0001;
        pub const k_chk_huge_lo: u32 = 0xFFFE;
        pub const k_chk_huge_hi: u32 = 0x0FFF;
        pub const k_chk_hash_flip: u32 = 0xAAAA;
        pub const k_chk_csum_flip: u32 = 0xFFFF;
        pub const k_chk_byte_full: u32 = 0xFF;
        pub const k_chk_byte_bits: u32 = 8;
        pub const k_chk_shl_b1: u32 = 8;
        pub const k_chk_shl_b2: u32 = 16;
        pub const k_chk_shl_b3: u32 = 24;
        pub const k_chk_pattern_stride: u32 = 31;
        pub const k_chk_pattern_bias: u32 = 7;
        pub const k_chk_exfat_fat_ent: u32 = 4;
        pub const k_chk_bound_clusters: u32 = 4;

        pub const k_chk_small: u32 = 64;
        pub const k_chk_many: u32 = 20;
        pub const k_chk_cluster_ex: u32 = 4096;
        pub const k_chk_fsi_off_num: u32 = 48;
        pub const k_chk_fsi_off_free: u32 = 488;
        pub const k_chk_defective: u32 = 0xFFF7;
        pub const k_chk_huge_dlen: u32 = 0x08000000;
        pub const k_chk_name_cap: u32 = 16;
        pub const k_chk_fsi_off_lead: u32 = 0;
        pub const k_chk_fsi_off_struct: u32 = 484;
        pub const k_chk_fsi_off_trail: u32 = 508;
        pub const k_chk_wreck: u32 = 0xDEADBEEF;
        pub const k_chk_fsi_unknown: u32 = 0xFFFFFFFF;
        pub const k_chk_fsi_far: u32 = 999;
        pub const k_chk_secnt_over: u32 = 200;
        pub const k_chk_bmp_bytes: u32 = 16384;
        pub const k_chk_bit_mask: u32 = 7;
        pub const k_chk_byte_shift: u32 = 3;
        pub const k_chk_inuse_clear: u32 = 0x7F;
        pub const k_chk_exfat_deleted: u32 = 0x01;
        pub const k_chk_fat_deleted: u32 = 0xE5;
        pub const k_chk_scan_limit: u32 = 65536;
        pub const k_chk_report_fill: u32 = 0xA5;
        pub const k_chk_exfat_fat_eoc: u32 = 0xFFFFFFFF;
        pub const k_chk_overflow_clus: u32 = 123;

        pub var s_chk_bitmap: [k_chk_bmp_bytes]u8 = @splat(0);
        pub var s_chk_payload: [k_chk_payload_ex]u8 = @splat(0);

        pub fn internal_disk_rd16(off: u32) u16 {
            std.debug.assert(fmt.s_disk.bytes != null);
            return @as(u16, fmt.s_disk.bytes[off]) |
                (@as(u16, fmt.s_disk.bytes[off + 1]) << @intCast(k_chk_shl_b1));
        }

        pub fn internal_disk_wr16(off: u32, v: u16) void {
            std.debug.assert(fmt.s_disk.bytes != null);
            fmt.s_disk.bytes[off] = @intCast(v & k_chk_byte_full);
            fmt.s_disk.bytes[off + 1] = @intCast((v >> @intCast(k_chk_shl_b1)) & k_chk_byte_full);
        }

        pub fn internal_disk_rd32(off: u32) u32 {
            std.debug.assert(fmt.s_disk.bytes != null);
            return @as(u32, fmt.s_disk.bytes[off]) |
                (@as(u32, fmt.s_disk.bytes[off + 1]) << @intCast(k_chk_shl_b1)) |
                (@as(u32, fmt.s_disk.bytes[off + 2]) << @intCast(k_chk_shl_b2)) |
                (@as(u32, fmt.s_disk.bytes[off + 3]) << @intCast(k_chk_shl_b3));
        }

        pub fn internal_disk_wr32(off: u32, v: u32) void {
            std.debug.assert(fmt.s_disk.bytes != null);
            fmt.s_disk.bytes[off] = @intCast(v & k_chk_byte_full);
            fmt.s_disk.bytes[off + 1] = @intCast((v >> @intCast(k_chk_shl_b1)) & k_chk_byte_full);
            fmt.s_disk.bytes[off + 2] = @intCast((v >> @intCast(k_chk_shl_b2)) & k_chk_byte_full);
            fmt.s_disk.bytes[off + 3] = @intCast((v >> @intCast(k_chk_shl_b3)) & k_chk_byte_full);
        }

        pub fn internal_fat16_off(h_in: ?*const C.ra8_fs_mount_t, clus: u32) u32 {
            const h = h_in.?;
            return @as(u32, @intCast((h.partition_base_lba + h.first_fat_lba) * fmt.k_fmt_block_size)) +
                @as(u32, @intCast(@as(u64, clus) * k_chk_fat16_ent));
        }

        pub fn internal_fat_root_entry(h_in: ?*const C.ra8_fs_mount_t, n11: [*c]const u8) u32 {
            const h = h_in.?;
            std.debug.assert(fmt.s_disk.bytes != null);
            const base: u32 = @intCast((h.partition_base_lba + h.first_root_lba) * fmt.k_fmt_block_size);
            const ents: u32 = (h.root_entries / k_chk_dir_ents_ps) * k_chk_dir_ents_ps;
            var i: u32 = 0;
            while (i < ents) : (i += 1) {
                const off = base + (i * k_chk_dir_ent);
                if (fmt.s_disk.bytes[off] == 0) return 0;
                if (std.mem.eql(u8, fmt.s_disk.bytes[off..][0..k_chk_off_attr], n11[0..k_chk_off_attr])) {
                    return off;
                }
            }
            return 0;
        }

        pub fn internal_exfat_clus_off(h_in: ?*const C.ra8_fs_mount_t, clus: u32) u32 {
            const h = h_in.?;
            const vlba: u64 = h.first_data_lba +
                (@as(u64, clus - k_chk_first_clus) * h.sectors_per_cluster);
            return @intCast((h.partition_base_lba + vlba) * fmt.k_fmt_block_size);
        }

        pub fn internal_exfat_first_file(h_in: ?*const C.ra8_fs_mount_t) u32 {
            const h = h_in.?;
            std.debug.assert(fmt.s_disk.bytes != null);
            const base = internal_exfat_clus_off(h, h.root_cluster);
            const nb: u32 = h.sectors_per_cluster * fmt.k_fmt_block_size;
            var o: u32 = 0;
            while (o < nb) : (o += k_chk_dir_ent) {
                const t = fmt.s_disk.bytes[base + o];
                if (t == k_chk_exfat_eod) return 0;
                if (t == k_chk_exfat_file) return base + o;
            }
            return 0;
        }

        pub fn internal_exfat_bitmap_clus(h_in: ?*const C.ra8_fs_mount_t) u32 {
            const h = h_in.?;
            std.debug.assert(fmt.s_disk.bytes != null);
            const base = internal_exfat_clus_off(h, h.root_cluster);
            const nb: u32 = h.sectors_per_cluster * fmt.k_fmt_block_size;
            var o: u32 = 0;
            while (o < nb) : (o += k_chk_dir_ent) {
                if (fmt.s_disk.bytes[base + o] == k_chk_exfat_bitmap) {
                    return internal_disk_rd32(base + o + k_chk_strm_off_clus);
                }
            }
            return 0;
        }

        pub fn internal_chk_set_checksum(set: [*]const u8, bytes: u32) u16 {
            var cs: u16 = 0;
            var i: u32 = 0;
            while (i < bytes) : (i += 1) {
                if (i == k_chk_off_set_csum or i == k_chk_off_set_csum + 1) continue;
                const hi: u16 = if ((cs & 1) != 0) @intCast(k_chk_csum_hi_bit) else 0;
                cs = hi +% (cs >> 1) +% @as(u16, set[i]);
            }
            return cs;
        }

        pub fn internal_exfat_reseal(fe: u32) void {
            std.debug.assert(fmt.s_disk.bytes != null);
            const count: u32 = 1 + @as(u32, fmt.s_disk.bytes[fe + k_chk_off_file_secnt]);
            var set: [k_chk_set_max_bytes]u8 = @splat(0);
            const bytes: u32 = count * k_chk_dir_ent;
            @memcpy(set[0..bytes], fmt.s_disk.bytes[fe..][0..bytes]);
            internal_disk_wr16(fe + k_chk_off_set_csum, internal_chk_set_checksum(&set, bytes));
        }

        pub fn internal_exfat_set_spare_bit(h_in: ?*const C.ra8_fs_mount_t) void {
            const h = h_in.?;
            std.debug.assert(fmt.s_disk.bytes != null);
            const bmp = internal_exfat_clus_off(h, internal_exfat_bitmap_clus(h));
            const nb: u32 = h.sectors_per_cluster * fmt.k_fmt_block_size;
            var by: u32 = 0;
            while (by < nb) : (by += 1) {
                const b = fmt.s_disk.bytes[bmp + by];
                if (b == k_chk_byte_full) continue;
                var bit: u3 = 0;
                while (true) : (bit += 1) {
                    if (((b >> bit) & 1) == 0) {
                        fmt.s_disk.bytes[bmp + by] = b | (@as(u8, 1) << bit);
                        return;
                    }
                    if (bit == 7) break;
                }
            }
        }

        pub fn internal_exfat_clear_ref_bit(h_in: ?*const C.ra8_fs_mount_t, cluster: u32) void {
            const h = h_in.?;
            std.debug.assert(fmt.s_disk.bytes != null);
            const bmp = internal_exfat_clus_off(h, internal_exfat_bitmap_clus(h));
            const idx: u32 = cluster - k_chk_first_clus;
            fmt.s_disk.bytes[bmp + (idx >> @intCast(k_chk_byte_shift))] &=
                ~(@as(u8, 1) << @intCast(idx & k_chk_bit_mask));
        }

        pub fn internal_exfat_fat_off(h_in: ?*const C.ra8_fs_mount_t, cluster: u32) u32 {
            const h = h_in.?;
            const offset: u64 =
                ((@as(u64, h.partition_base_lba) + h.first_fat_lba) * fmt.k_fmt_block_size) +
                (@as(u64, cluster) * k_chk_exfat_fat_ent);
            return @intCast(offset);
        }

        pub fn internal_exfat_cluster_allocated(h: ?*const C.ra8_fs_mount_t, cluster: u32) bool {
            const bmp = internal_exfat_clus_off(h, internal_exfat_bitmap_clus(h));
            const idx: u32 = cluster - k_chk_first_clus;
            return (fmt.s_disk.bytes[bmp + (idx >> @intCast(k_chk_byte_shift))] &
                (@as(u8, 1) << @intCast(idx & k_chk_bit_mask))) != 0;
        }

        pub fn internal_exfat_set_allocated(h: ?*const C.ra8_fs_mount_t, cluster: u32) void {
            const bmp = internal_exfat_clus_off(h, internal_exfat_bitmap_clus(h));
            const idx: u32 = cluster - k_chk_first_clus;
            fmt.s_disk.bytes[bmp + (idx >> @intCast(k_chk_byte_shift))] |=
                @as(u8, 1) << @intCast(idx & k_chk_bit_mask);
        }

        pub fn internal_exfat_find_free_run(h_in: ?*const C.ra8_fs_mount_t, need: u32) u32 {
            const h = h_in.?;
            var start: u32 = 0;
            var run: u32 = 0;
            var idx: u32 = 0;
            while (idx < h.count_of_clusters) : (idx += 1) {
                const cluster = idx + k_chk_first_clus;
                if (internal_exfat_cluster_allocated(h, cluster)) {
                    run = 0;
                    continue;
                }
                if (run == 0) start = cluster;
                run += 1;
                if (run >= need) return start;
            }
            @panic("internal_exfat_find_free_run exhausted");
        }

        pub fn internal_exfat_build_bound_directory(h_in: ?*const C.ra8_fs_mount_t, clusters: u32) void {
            const h = h_in.?;
            const cbytes: u32 = h.sectors_per_cluster * fmt.k_fmt_block_size;
            const root = internal_exfat_clus_off(h, h.root_cluster);
            var eod: u32 = cbytes;
            var off: u32 = 0;
            while (off < cbytes) : (off += k_chk_dir_ent) {
                if (fmt.s_disk.bytes[root + off] == k_chk_exfat_eod) {
                    eod = off;
                    break;
                }
            }
            std.debug.assert(eod < cbytes);
            off = eod;
            while (off < cbytes) : (off += k_chk_dir_ent) {
                @memset(fmt.s_disk.bytes[root + off ..][0..k_chk_dir_ent], 0);
                fmt.s_disk.bytes[root + off] = @intCast(k_chk_exfat_deleted);
            }
            const extras = clusters - 1;
            if (extras == 0) {
                internal_disk_wr32(internal_exfat_fat_off(h, h.root_cluster), k_chk_exfat_fat_eoc);
                return;
            }
            const first = internal_exfat_find_free_run(h, extras);
            internal_disk_wr32(internal_exfat_fat_off(h, h.root_cluster), first);
            var i: u32 = 0;
            while (i < extras) : (i += 1) {
                const cluster = first + i;
                const next = if (i + 1 < extras) cluster + 1 else k_chk_exfat_fat_eoc;
                internal_disk_wr32(internal_exfat_fat_off(h, cluster), next);
                internal_exfat_set_allocated(h, cluster);
                const base = internal_exfat_clus_off(h, cluster);
                var doff: u32 = 0;
                while (doff < cbytes) : (doff += k_chk_dir_ent) {
                    @memset(fmt.s_disk.bytes[base + doff ..][0..k_chk_dir_ent], 0);
                    fmt.s_disk.bytes[base + doff] = @intCast(k_chk_exfat_deleted);
                }
            }
        }

        pub fn internal_chk_setup(blocks: u32, t: C.ra8_fs_type_t, name: ?[*:0]const u8, len: u32) *C.ra8_fs_mount_t {
            fmt.internal_alloc_garbage_card(blocks);
            var opts: C.ra8_fs_format_opts_t = .{};
            opts.type = t;
            opts.label = "CHK";
            if (C.ra8_fs_format(&fmt.s_backend, &opts) != C.k_ra8_ok) @panic("format failed");
            var h: ?*C.ra8_fs_mount_t = null;
            if (C.ra8_fs_mount(&fmt.s_backend, &h) != C.k_ra8_ok) @panic("mount failed");
            if (name) |nm| {
                var i: u32 = 0;
                while (i < len) : (i += 1) {
                    s_chk_payload[i] = @truncate((i * k_chk_pattern_stride) + k_chk_pattern_bias);
                }
                if (C.ra8_fs_write_file(h, nm, &s_chk_payload, len) != C.k_ra8_ok) @panic("write_file failed");
            }
            return h.?;
        }

        pub fn internal_chk_run(h: ?*C.ra8_fs_mount_t, r: *C.ra8_fs_check_report_t) C.ra8_err_t {
            r.* = .{};
            return C.ra8_fs_check(h, &s_chk_bitmap, s_chk_bitmap.len, r);
        }

        pub fn internal_chk_teardown(h: ?*C.ra8_fs_mount_t) void {
            if (C.ra8_fs_unmount(h) != C.k_ra8_ok) @panic("unmount failed");
            fmt.internal_free_volume();
        }

        pub fn internal_exfat_build_rich(h: ?*C.ra8_fs_mount_t) void {
            var i: u32 = 0;
            while (i < k_chk_cluster_ex) : (i += 1) {
                s_chk_payload[i] = @truncate(i);
            }
            if (C.ra8_fs_write_file(h, "T.BIN", &s_chk_payload, k_chk_small) != C.k_ra8_ok) @panic("write T.BIN");
            if (C.ra8_fs_mkdir(h, "/SUB") != C.k_ra8_ok) @panic("mkdir SUB");
            var fa: ?*C.ra8_fs_file_t = null;
            if (C.ra8_fs_open(h, "A.BIN", C.k_ra8_fs_mode_write, &fa) != C.k_ra8_ok) @panic("open A.BIN");
            if (C.ra8_fs_write(fa, &s_chk_payload, k_chk_cluster_ex) != C.k_ra8_ok) @panic("write A.BIN");
            if (C.ra8_fs_close(fa) != C.k_ra8_ok) @panic("close A.BIN");
            if (C.ra8_fs_write_file(h, "B.BIN", &s_chk_payload, k_chk_small) != C.k_ra8_ok) @panic("write B.BIN");
            if (C.ra8_fs_open(h, "A.BIN", C.k_ra8_fs_mode_append, &fa) != C.k_ra8_ok) @panic("append A.BIN");
            if (C.ra8_fs_write(fa, &s_chk_payload, k_chk_cluster_ex) != C.k_ra8_ok) @panic("write append A.BIN");
            if (C.ra8_fs_close(fa) != C.k_ra8_ok) @panic("close append A.BIN");
        }
    };
}

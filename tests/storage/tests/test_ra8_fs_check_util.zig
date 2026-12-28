// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared scaffolding for the `ra8_fs_check()` test suites.

const std = @import("std");
const fmt_mod = @import("test_ra8_fs_format_fixture.zig");

pub fn forC(comptime C: type) type {
    const fmt = fmt_mod.forC(C);
    return struct {
        pub const chk_fat16_ent: u32 = 2;
        pub const chk_first_clus: u32 = 2;
        pub const chk_dir_ent: u32 = 32;
        pub const chk_dir_ents_ps: u32 = 16;
        pub const chk_off_attr: u32 = 11;
        pub const chk_off_fst_hi: u32 = 20;
        pub const chk_off_fst_lo: u32 = 26;
        pub const chk_exfat_eod: u32 = 0x00;
        pub const chk_exfat_bitmap: u32 = 0x81;
        pub const chk_exfat_upcase: u32 = 0x82;
        pub const chk_strm_off_nlen: u32 = 3;
        pub const chk_exfat_name_cap: u32 = 64;
        pub const chk_nlen_over_cap: u32 = 100;
        pub const chk_exfat_file: u32 = 0x85;
        pub const chk_off_file_secnt: u32 = 1;
        pub const chk_off_set_csum: u32 = 2;
        pub const chk_strm_off_hash: u32 = 4;
        pub const chk_strm_off_clus: u32 = 0x14;
        pub const chk_strm_off_dlen: u32 = 0x18;
        pub const chk_csum_hi_bit: u32 = 0x8000;
        pub const chk_set_max_bytes: u32 = 608;
        pub const chk_payload_mc: u32 = 2600;
        pub const chk_payload_ex: u32 = 6000;
        pub const chk_eoc_fat16: u32 = 0xFFFF;
        pub const chk_bad_fat_val: u32 = 0x0001;
        pub const chk_huge_lo: u32 = 0xFFFE;
        pub const chk_huge_hi: u32 = 0x0FFF;
        pub const chk_hash_flip: u32 = 0xAAAA;
        pub const chk_csum_flip: u32 = 0xFFFF;
        pub const chk_byte_full: u32 = 0xFF;
        pub const chk_byte_bits: u32 = 8;
        pub const chk_shl_b1: u32 = 8;
        pub const chk_shl_b2: u32 = 16;
        pub const chk_shl_b3: u32 = 24;
        pub const chk_pattern_stride: u32 = 31;
        pub const chk_pattern_bias: u32 = 7;
        pub const chk_exfat_fat_ent: u32 = 4;
        pub const chk_bound_clusters: u32 = 4;

        pub const chk_small: u32 = 64;
        pub const chk_many: u32 = 20;
        pub const chk_cluster_ex: u32 = 4096;
        pub const chk_fsi_off_num: u32 = 48;
        pub const chk_fsi_off_free: u32 = 488;
        pub const chk_defective: u32 = 0xFFF7;
        pub const chk_huge_dlen: u32 = 0x08000000;
        pub const chk_name_cap: u32 = 16;
        pub const chk_fsi_off_lead: u32 = 0;
        pub const chk_fsi_off_struct: u32 = 484;
        pub const chk_fsi_off_trail: u32 = 508;
        pub const chk_wreck: u32 = 0xDEADBEEF;
        pub const chk_fsi_unknown: u32 = 0xFFFFFFFF;
        pub const chk_fsi_far: u32 = 999;
        pub const chk_secnt_over: u32 = 200;
        pub const chk_bmp_bytes: u32 = 16384;
        pub const chk_bit_mask: u32 = 7;
        pub const chk_byte_shift: u32 = 3;
        pub const chk_inuse_clear: u32 = 0x7F;
        pub const chk_exfat_deleted: u32 = 0x01;
        pub const chk_fat_deleted: u32 = 0xE5;
        pub const chk_scan_limit: u32 = 65536;
        pub const chk_report_fill: u32 = 0xA5;
        pub const chk_exfat_fat_eoc: u32 = 0xFFFFFFFF;
        pub const chk_overflow_clus: u32 = 123;

        pub var chk_bitmap: [chk_bmp_bytes]u8 = @splat(0);
        pub var chk_payload: [chk_payload_ex]u8 = @splat(0);

        pub fn diskRd16(off: u32) u16 {
            std.debug.assert(fmt.disk.bytes.len != 0);
            return @as(u16, fmt.disk.bytes[off]) |
                (@as(u16, fmt.disk.bytes[off + 1]) << @intCast(chk_shl_b1));
        }

        pub fn diskWr16(off: u32, v: u16) void {
            std.debug.assert(fmt.disk.bytes.len != 0);
            fmt.disk.bytes[off] = @intCast(v & chk_byte_full);
            fmt.disk.bytes[off + 1] = @intCast((v >> @intCast(chk_shl_b1)) & chk_byte_full);
        }

        pub fn diskRd32(off: u32) u32 {
            std.debug.assert(fmt.disk.bytes.len != 0);
            return @as(u32, fmt.disk.bytes[off]) |
                (@as(u32, fmt.disk.bytes[off + 1]) << @intCast(chk_shl_b1)) |
                (@as(u32, fmt.disk.bytes[off + 2]) << @intCast(chk_shl_b2)) |
                (@as(u32, fmt.disk.bytes[off + 3]) << @intCast(chk_shl_b3));
        }

        pub fn diskWr32(off: u32, v: u32) void {
            std.debug.assert(fmt.disk.bytes.len != 0);
            fmt.disk.bytes[off] = @intCast(v & chk_byte_full);
            fmt.disk.bytes[off + 1] = @intCast((v >> @intCast(chk_shl_b1)) & chk_byte_full);
            fmt.disk.bytes[off + 2] = @intCast((v >> @intCast(chk_shl_b2)) & chk_byte_full);
            fmt.disk.bytes[off + 3] = @intCast((v >> @intCast(chk_shl_b3)) & chk_byte_full);
        }

        pub fn fat16Off(h_in: ?*const C.Ra8FsMount, clus: u32) u32 {
            const h = h_in.?;
            return @as(u32, @intCast((h.partition_base_lba + h.first_fat_lba) * fmt.fmt_block_size)) +
                @as(u32, @intCast(@as(u64, clus) * chk_fat16_ent));
        }

        pub fn fatRootEntry(h_in: ?*const C.Ra8FsMount, n11: ?[*]const u8) u32 {
            const h = h_in.?;
            std.debug.assert(fmt.disk.bytes.len != 0);
            const base: u32 = @intCast((h.partition_base_lba + h.first_root_lba) * fmt.fmt_block_size);
            const ents: u32 = (h.root_entries / chk_dir_ents_ps) * chk_dir_ents_ps;
            var i: u32 = 0;
            while (i < ents) : (i += 1) {
                const off = base + (i * chk_dir_ent);
                if (fmt.disk.bytes[off] == 0) return 0;
                if (std.mem.eql(u8, fmt.disk.bytes[off..][0..chk_off_attr], n11.?[0..chk_off_attr])) {
                    return off;
                }
            }
            return 0;
        }

        pub fn exfatClusOff(h_in: ?*const C.Ra8FsMount, clus: u32) u32 {
            const h = h_in.?;
            const vlba: u64 = h.first_data_lba +
                (@as(u64, clus - chk_first_clus) * h.sectors_per_cluster);
            return @intCast((h.partition_base_lba + vlba) * fmt.fmt_block_size);
        }

        pub fn exfatFirstFile(h_in: ?*const C.Ra8FsMount) u32 {
            const h = h_in.?;
            std.debug.assert(fmt.disk.bytes.len != 0);
            const base = exfatClusOff(h, h.root_cluster);
            const nb: u32 = h.sectors_per_cluster * fmt.fmt_block_size;
            var o: u32 = 0;
            while (o < nb) : (o += chk_dir_ent) {
                const t = fmt.disk.bytes[base + o];
                if (t == chk_exfat_eod) return 0;
                if (t == chk_exfat_file) return base + o;
            }
            return 0;
        }

        pub fn exfatBitmapClus(h_in: ?*const C.Ra8FsMount) u32 {
            const h = h_in.?;
            std.debug.assert(fmt.disk.bytes.len != 0);
            const base = exfatClusOff(h, h.root_cluster);
            const nb: u32 = h.sectors_per_cluster * fmt.fmt_block_size;
            var o: u32 = 0;
            while (o < nb) : (o += chk_dir_ent) {
                if (fmt.disk.bytes[base + o] == chk_exfat_bitmap) {
                    return diskRd32(base + o + chk_strm_off_clus);
                }
            }
            return 0;
        }

        pub fn chkSetChecksum(set: [*]const u8, bytes: u32) u16 {
            var cs: u16 = 0;
            var i: u32 = 0;
            while (i < bytes) : (i += 1) {
                if (i == chk_off_set_csum or i == chk_off_set_csum + 1) continue;
                const hi: u16 = if ((cs & 1) != 0) @intCast(chk_csum_hi_bit) else 0;
                cs = hi +% (cs >> 1) +% @as(u16, set[i]);
            }
            return cs;
        }

        pub fn exfatReseal(fe: u32) void {
            std.debug.assert(fmt.disk.bytes.len != 0);
            const count: u32 = 1 + @as(u32, fmt.disk.bytes[fe + chk_off_file_secnt]);
            var set: [chk_set_max_bytes]u8 = @splat(0);
            const bytes: u32 = count * chk_dir_ent;
            @memcpy(set[0..bytes], fmt.disk.bytes[fe..][0..bytes]);
            diskWr16(fe + chk_off_set_csum, chkSetChecksum(&set, bytes));
        }

        pub fn exfatSetSpareBit(h_in: ?*const C.Ra8FsMount) void {
            const h = h_in.?;
            std.debug.assert(fmt.disk.bytes.len != 0);
            const bmp = exfatClusOff(h, exfatBitmapClus(h));
            const nb: u32 = h.sectors_per_cluster * fmt.fmt_block_size;
            var by: u32 = 0;
            while (by < nb) : (by += 1) {
                const b = fmt.disk.bytes[bmp + by];
                if (b == chk_byte_full) continue;
                var bit: u3 = 0;
                while (true) : (bit += 1) {
                    if (((b >> bit) & 1) == 0) {
                        fmt.disk.bytes[bmp + by] = b | (@as(u8, 1) << bit);
                        return;
                    }
                    if (bit == 7) break;
                }
            }
        }

        pub fn exfatClearRefBit(h_in: ?*const C.Ra8FsMount, cluster: u32) void {
            const h = h_in.?;
            std.debug.assert(fmt.disk.bytes.len != 0);
            const bmp = exfatClusOff(h, exfatBitmapClus(h));
            const idx: u32 = cluster - chk_first_clus;
            fmt.disk.bytes[bmp + (idx >> @intCast(chk_byte_shift))] &=
                ~(@as(u8, 1) << @intCast(idx & chk_bit_mask));
        }

        pub fn exfatFatOff(h_in: ?*const C.Ra8FsMount, cluster: u32) u32 {
            const h = h_in.?;
            const offset: u64 =
                ((@as(u64, h.partition_base_lba) + h.first_fat_lba) * fmt.fmt_block_size) +
                (@as(u64, cluster) * chk_exfat_fat_ent);
            return @intCast(offset);
        }

        pub fn exfatClusterAllocated(h: ?*const C.Ra8FsMount, cluster: u32) bool {
            const bmp = exfatClusOff(h, exfatBitmapClus(h));
            const idx: u32 = cluster - chk_first_clus;
            return (fmt.disk.bytes[bmp + (idx >> @intCast(chk_byte_shift))] &
                (@as(u8, 1) << @intCast(idx & chk_bit_mask))) != 0;
        }

        pub fn exfatSetAllocated(h: ?*const C.Ra8FsMount, cluster: u32) void {
            const bmp = exfatClusOff(h, exfatBitmapClus(h));
            const idx: u32 = cluster - chk_first_clus;
            fmt.disk.bytes[bmp + (idx >> @intCast(chk_byte_shift))] |=
                @as(u8, 1) << @intCast(idx & chk_bit_mask);
        }

        pub fn exfatFindFreeRun(h_in: ?*const C.Ra8FsMount, need: u32) u32 {
            const h = h_in.?;
            var start: u32 = 0;
            var run: u32 = 0;
            var idx: u32 = 0;
            while (idx < h.count_of_clusters) : (idx += 1) {
                const cluster = idx + chk_first_clus;
                if (exfatClusterAllocated(h, cluster)) {
                    run = 0;
                    continue;
                }
                if (run == 0) start = cluster;
                run += 1;
                if (run >= need) return start;
            }
            @panic("internal_exfat_find_free_run exhausted");
        }

        pub fn exfatBuildBoundDirectory(h_in: ?*const C.Ra8FsMount, clusters: u32) void {
            const h = h_in.?;
            const cbytes: u32 = h.sectors_per_cluster * fmt.fmt_block_size;
            const root = exfatClusOff(h, h.root_cluster);
            var eod: u32 = cbytes;
            var off: u32 = 0;
            while (off < cbytes) : (off += chk_dir_ent) {
                if (fmt.disk.bytes[root + off] == chk_exfat_eod) {
                    eod = off;
                    break;
                }
            }
            std.debug.assert(eod < cbytes);
            off = eod;
            while (off < cbytes) : (off += chk_dir_ent) {
                @memset(fmt.disk.bytes[root + off ..][0..chk_dir_ent], 0);
                fmt.disk.bytes[root + off] = @intCast(chk_exfat_deleted);
            }
            const extras = clusters - 1;
            if (extras == 0) {
                diskWr32(exfatFatOff(h, h.root_cluster), chk_exfat_fat_eoc);
                return;
            }
            const first = exfatFindFreeRun(h, extras);
            diskWr32(exfatFatOff(h, h.root_cluster), first);
            var i: u32 = 0;
            while (i < extras) : (i += 1) {
                const cluster = first + i;
                const next = if (i + 1 < extras) cluster + 1 else chk_exfat_fat_eoc;
                diskWr32(exfatFatOff(h, cluster), next);
                exfatSetAllocated(h, cluster);
                const base = exfatClusOff(h, cluster);
                var doff: u32 = 0;
                while (doff < cbytes) : (doff += chk_dir_ent) {
                    @memset(fmt.disk.bytes[base + doff ..][0..chk_dir_ent], 0);
                    fmt.disk.bytes[base + doff] = @intCast(chk_exfat_deleted);
                }
            }
        }

        pub fn chkSetup(blocks: u32, t: C.Ra8FsType, name: ?[*:0]const u8, len: u32) *C.Ra8FsMount {
            fmt.allocGarbageCard(blocks);
            var opts: C.Ra8FsFormatOpts = .{};
            opts.type = t;
            opts.label = "CHK";
            if (C.ra8_fs_format(&fmt.backend, &opts) != C.k_ra8_ok) @panic("format failed");
            var h: ?*C.Ra8FsMount = null;
            if (C.ra8_fs_mount(&fmt.backend, &h) != C.k_ra8_ok) @panic("mount failed");
            if (name) |nm| {
                var i: u32 = 0;
                while (i < len) : (i += 1) {
                    chk_payload[i] = @truncate((i * chk_pattern_stride) + chk_pattern_bias);
                }
                if (C.ra8_fs_write_file(h, nm, &chk_payload, len) != C.k_ra8_ok) @panic("write_file failed");
            }
            return h.?;
        }

        pub fn chkRun(h: ?*C.Ra8FsMount, r: *C.Ra8FsCheckReport) C.Ra8Err {
            r.* = .{};
            return C.ra8_fs_check(h, &chk_bitmap, chk_bitmap.len, r);
        }

        pub fn chkTeardown(h: ?*C.Ra8FsMount) void {
            if (C.ra8_fs_unmount(h) != C.k_ra8_ok) @panic("unmount failed");
            fmt.freeVolume();
        }

        pub fn exfatBuildRich(h: ?*C.Ra8FsMount) void {
            var i: u32 = 0;
            while (i < chk_cluster_ex) : (i += 1) {
                chk_payload[i] = @truncate(i);
            }
            if (C.ra8_fs_write_file(h, "T.BIN", &chk_payload, chk_small) != C.k_ra8_ok) @panic("write T.BIN");
            if (C.ra8_fs_mkdir(h, "/SUB") != C.k_ra8_ok) @panic("mkdir SUB");
            var fa: ?*C.Ra8FsFile = null;
            if (C.ra8_fs_open(h, "A.BIN", C.k_ra8_fs_mode_write, &fa) != C.k_ra8_ok) @panic("open A.BIN");
            if (C.ra8_fs_write(fa, &chk_payload, chk_cluster_ex) != C.k_ra8_ok) @panic("write A.BIN");
            if (C.ra8_fs_close(fa) != C.k_ra8_ok) @panic("close A.BIN");
            if (C.ra8_fs_write_file(h, "B.BIN", &chk_payload, chk_small) != C.k_ra8_ok) @panic("write B.BIN");
            if (C.ra8_fs_open(h, "A.BIN", C.k_ra8_fs_mode_append, &fa) != C.k_ra8_ok) @panic("append A.BIN");
            if (C.ra8_fs_write(fa, &chk_payload, chk_cluster_ex) != C.k_ra8_ok) @panic("write append A.BIN");
            if (C.ra8_fs_close(fa) != C.k_ra8_ok) @panic("close append A.BIN");
        }
    };
}

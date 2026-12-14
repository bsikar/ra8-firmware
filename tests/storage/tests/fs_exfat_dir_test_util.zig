// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared structural scanner and image dumper for exFAT directory suites.

const std = @import("std");
const mut_mod = @import("fs_fat_exfat_mutate_test_util.zig");
const upc_mod = @import("fs_exfat_upcase_test_util.zig");

pub fn forC(comptime C: type) type {
    const m = mut_mod.forC(C);
    const upc = upc_mod.forC(C);
    return struct {
        pub const k_chk_type_eod: u32 = 0x00;
        pub const k_chk_type_bitmap: u32 = 0x81;
        pub const k_chk_type_upcase: u32 = 0x82;
        pub const k_chk_type_label: u32 = 0x83;
        pub const k_chk_inuse_bit: u32 = 0x80;
        pub const k_chk_off_secnt: u32 = 1;
        pub const k_chk_off_csum: u32 = 2;
        pub const k_chk_off_attr: u32 = 4;
        pub const k_chk_off_strm_flags: u32 = 1;
        pub const k_chk_off_strm_nlen: u32 = 3;
        pub const k_chk_off_strm_hash: u32 = 4;
        pub const k_chk_off_name_chars: u32 = 2;
        pub const k_chk_name_per_entry: u32 = 15;
        pub const k_chk_attr_directory: u32 = 0x10;
        pub const k_chk_nofat_bit: u32 = 0x02;
        pub const k_chk_csum_hi_bit: u32 = 0x8000;
        pub const k_chk_pending_cap: u32 = 512;
        pub const k_chk_msg_cap: u32 = 160;
        pub const k_chk_entries_cap: u32 = 65536;
        pub const k_chk_eoc_min: u32 = 0xFFFFFFF8;

        pub const exfat_chk_t = extern struct {
            seen: [*c]u8 = null,
            clusters: u32 = 0,
            ok: u8 = 0,
            msg: [k_chk_msg_cap]u8 = @splat(0),
        };

        pub fn internal_clus_byte(h_in: ?*const C.ra8_fs_mount_t, clus: u32) u32 {
            const h = h_in.?;
            const lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, clus - m.k_mut_cluster_first) * h.sectors_per_cluster));
            return lba * m.k_mut_block_size;
        }

        pub fn internal_dir_entry_byte(h: ?*const C.ra8_fs_mount_t, clus: u32, idx: u32) u32 {
            return internal_clus_byte(h, clus) + (idx * m.k_mut_entry_bytes);
        }

        pub fn internal_entries_per_cluster(h_in: ?*const C.ra8_fs_mount_t) u32 {
            const h = h_in.?;
            return (h.sectors_per_cluster * m.k_mut_block_size) / m.k_mut_entry_bytes;
        }

        pub fn internal_chk_csum_step(cs: u16, b: u8) u16 {
            const hi: u16 = if ((cs & 1) != 0) @intCast(k_chk_csum_hi_bit) else 0;
            return hi +% (cs >> 1) +% @as(u16, b);
        }

        pub fn internal_chk_fail(chk: *exfat_chk_t, msg: [*:0]const u8) void {
            if (chk.ok == 0) return;
            chk.ok = 0;
            const src = std.mem.span(msg);
            const copy_len = @min(src.len, chk.msg.len - 1);
            @memcpy(chk.msg[0..copy_len], src[0..copy_len]);
            chk.msg[copy_len] = 0;
        }

        pub fn internal_chk_claim(chk: *exfat_chk_t, clus: u32) void {
            if (clus < m.k_mut_cluster_first) {
                internal_chk_fail(chk, "entry set claims a cluster below the heap");
                return;
            }
            const idx = clus - m.k_mut_cluster_first;
            if (idx >= chk.clusters) {
                internal_chk_fail(chk, "entry set claims a cluster past the end of the volume");
                return;
            }
            if (chk.seen[idx] != 0) {
                internal_chk_fail(chk, "two entry sets claim the same cluster (cross-link)");
                return;
            }
            chk.seen[idx] = 1;
        }

        pub fn internal_chk_claim_run(chk: *exfat_chk_t, h_in: ?*const C.ra8_fs_mount_t, first: u32, bytes: u32, nofat: u8) void {
            const h = h_in.?;
            if (bytes == 0) return;
            const cbytes = h.sectors_per_cluster * m.k_mut_block_size;
            const count = (bytes + cbytes - 1) / cbytes;
            if (nofat != 0) {
                var k: u32 = 0;
                while (k < count) : (k += 1) {
                    internal_chk_claim(chk, first + k);
                }
                return;
            }
            var clus = first;
            var k: u32 = 0;
            while (k < count) : (k += 1) {
                internal_chk_claim(chk, clus);
                const next = m.internal_disk_get_u32le(m.internal_fat_byte(h, clus));
                if (next >= k_chk_eoc_min) {
                    if (k + 1 != count) {
                        internal_chk_fail(chk, "FAT chain ends before the recorded DataLength");
                    }
                    return;
                }
                clus = next;
            }
        }

        pub fn internal_chk_set_checksum(h: ?*const C.ra8_fs_mount_t, clus: u32, idx: u32, total: u32) u16 {
            var cs: u16 = 0;
            var e: u32 = 0;
            while (e < total) : (e += 1) {
                const off = internal_dir_entry_byte(h, clus, idx + e);
                var b: u32 = 0;
                while (b < m.k_mut_entry_bytes) : (b += 1) {
                    if (e == 0 and (b == k_chk_off_csum or b == k_chk_off_csum + 1)) continue;
                    cs = internal_chk_csum_step(cs, m.s_disk.bytes[off + b]);
                }
            }
            return cs;
        }

        pub fn internal_chk_name_hash(h: ?*const C.ra8_fs_mount_t, clus: u32, idx: u32, nlen: u32) u16 {
            var hash: u16 = 0;
            var k: u32 = 0;
            while (k < nlen) : (k += 1) {
                const which = k / k_chk_name_per_entry;
                const slot = k % k_chk_name_per_entry;
                const noff = internal_dir_entry_byte(h, clus, idx + 2 + which);
                const bpos = noff + k_chk_off_name_chars + (slot * 2);
                const raw: u32 = @as(u32, m.s_disk.bytes[bpos]) |
                    (@as(u32, m.s_disk.bytes[bpos + 1]) << @intCast(m.k_mut_shift_byte8));
                const unit: u32 = upc.s_upc_table[raw];
                hash = internal_chk_csum_step(hash, @intCast(unit & m.k_mut_mask_byte));
                hash = internal_chk_csum_step(hash, @intCast((unit >> @intCast(m.k_mut_shift_byte8)) & m.k_mut_mask_byte));
            }
            return hash;
        }

        pub fn internal_disk_get_u16le(off: u32) u32 {
            return @as(u32, m.s_disk.bytes[off]) |
                (@as(u32, m.s_disk.bytes[off + 1]) << @intCast(m.k_mut_shift_byte8));
        }

        pub fn internal_chk_visit_set(
            chk: *exfat_chk_t,
            h: ?*const C.ra8_fs_mount_t,
            clus: u32,
            idx: u32,
            out_dir: *u32,
            out_size: *u32,
            out_flag: *u8,
        ) u32 {
            out_dir.* = 0;
            out_size.* = 0;
            out_flag.* = 0;
            const file_off = internal_dir_entry_byte(h, clus, idx);
            const total: u32 = 1 + @as(u32, m.s_disk.bytes[file_off + k_chk_off_secnt]);
            if (@as(u32, internal_chk_set_checksum(h, clus, idx, total)) != internal_disk_get_u16le(file_off + k_chk_off_csum)) {
                internal_chk_fail(chk, "entry set SetChecksum does not cover its own bytes");
            }
            const strm_off = internal_dir_entry_byte(h, clus, idx + 1);
            const nlen: u32 = m.s_disk.bytes[strm_off + k_chk_off_strm_nlen];
            const first = m.internal_disk_get_u32le(strm_off + m.k_mut_strm_off_clus);
            const dlen = m.internal_disk_get_u32le(strm_off + m.k_mut_strm_off_dlen);
            const flags = m.s_disk.bytes[strm_off + k_chk_off_strm_flags];
            if (@as(u32, internal_chk_name_hash(h, clus, idx, nlen)) != internal_disk_get_u16le(strm_off + k_chk_off_strm_hash)) {
                internal_chk_fail(chk, "entry set NameHash disagrees with the name it stores");
            }
            internal_chk_claim_run(chk, h, first, dlen, if ((flags & k_chk_nofat_bit) != 0) 1 else 0);
            if ((m.s_disk.bytes[file_off + k_chk_off_attr] & k_chk_attr_directory) != 0) {
                out_dir.* = first;
                out_size.* = dlen;
                out_flag.* = flags;
            }
            return total;
        }

        pub fn internal_chk_walk_cluster(
            chk: *exfat_chk_t,
            h: ?*const C.ra8_fs_mount_t,
            clus: u32,
            stack: *[k_chk_pending_cap][3]u32,
            depth: *u32,
        ) u8 {
            const per = internal_entries_per_cluster(h);
            var idx: u32 = 0;
            while (idx < per) {
                const off = internal_dir_entry_byte(h, clus, idx);
                const etype = m.s_disk.bytes[off];
                if (etype == k_chk_type_eod) return 1;
                if (etype != m.k_mut_type_file) {
                    if (etype == k_chk_type_bitmap or etype == k_chk_type_upcase) {
                        internal_chk_claim_run(
                            chk,
                            h,
                            m.internal_disk_get_u32le(off + m.k_mut_strm_off_clus),
                            m.internal_disk_get_u32le(off + m.k_mut_strm_off_dlen),
                            0,
                        );
                    }
                    idx += 1;
                    continue;
                }
                var sub: u32 = 0;
                var ssize: u32 = 0;
                var sflag: u8 = 0;
                idx += internal_chk_visit_set(chk, h, clus, idx, &sub, &ssize, &sflag);
                if (sub == 0) continue;
                if (depth.* >= k_chk_pending_cap) {
                    internal_chk_fail(chk, "more directories pending than the scanner can hold");
                    return 1;
                }
                stack[depth.*][0] = sub;
                stack[depth.*][1] = ssize;
                stack[depth.*][2] = if ((sflag & k_chk_nofat_bit) != 0) 1 else 0;
                depth.* += 1;
            }
            return 0;
        }

        pub fn internal_chk_next_cluster(h: ?*const C.ra8_fs_mount_t, clus: u32, run_end: u32, out_next: *u32) u8 {
            if (run_end != 0) {
                const adjacent = clus + 1;
                if (adjacent >= run_end) return 0;
                out_next.* = adjacent;
                return 1;
            }
            const next = m.internal_disk_get_u32le(m.internal_fat_byte(h, clus));
            if (next >= k_chk_eoc_min) return 0;
            out_next.* = next;
            return 1;
        }

        pub fn internal_chk_walk_dir(
            chk: *exfat_chk_t,
            h_in: ?*const C.ra8_fs_mount_t,
            first: u32,
            bytes: u32,
            nofat: u8,
            stack: *[k_chk_pending_cap][3]u32,
            depth: *u32,
        ) void {
            const h = h_in.?;
            const cbytes = h.sectors_per_cluster * m.k_mut_block_size;
            const run_end: u32 = if (nofat != 0) first + ((bytes + cbytes - 1) / cbytes) else 0;
            var clus = first;
            var guard: u32 = 0;
            while (guard < k_chk_entries_cap) : (guard += 1) {
                if (internal_chk_walk_cluster(chk, h, clus, stack, depth) != 0) return;
                var next: u32 = 0;
                if (internal_chk_next_cluster(h, clus, run_end, &next) == 0) return;
                clus = next;
            }
        }

        pub fn internal_chk_claim_root(chk: *exfat_chk_t, h_in: ?*const C.ra8_fs_mount_t) void {
            const h = h_in.?;
            var clus = h.root_cluster;
            var k: u32 = 0;
            while (k < chk.clusters) : (k += 1) {
                internal_chk_claim(chk, clus);
                var next: u32 = 0;
                if (internal_chk_next_cluster(h, clus, 0, &next) == 0) return;
                clus = next;
            }
        }

        pub fn internal_chk_compare_bitmap(chk: *exfat_chk_t, h_in: ?*const C.ra8_fs_mount_t) void {
            const h = h_in.?;
            const bmp_entry = m.internal_root_byte(h, m.k_mut_root_bitmap_idx);
            const bmp_clus = m.internal_disk_get_u32le(bmp_entry + m.k_mut_strm_off_clus);
            const bmp_base = internal_clus_byte(h, bmp_clus);
            var i: u32 = 0;
            while (i < chk.clusters) : (i += 1) {
                const byte = m.s_disk.bytes[bmp_base + (i / m.k_mut_bits_per_byte)];
                const used: u8 = @intCast((byte >> @intCast(i % m.k_mut_bits_per_byte)) & 1);
                if (used != 0 and chk.seen[i] == 0) {
                    internal_chk_fail(chk, "a cluster is marked used but no entry set references it (orphan)");
                }
                if (used == 0 and chk.seen[i] != 0) {
                    internal_chk_fail(chk, "an entry set references a cluster the bitmap calls free (dangling)");
                }
            }
        }

        pub fn internal_exfat_scan(h_in: ?*const C.ra8_fs_mount_t, msg: [*c]u8, cap: u32) u8 {
            const h = h_in.?;
            upc.internal_upc_load(h);
            var chk: exfat_chk_t = .{};
            chk.clusters = h.count_of_clusters;
            chk.ok = 1;
            const raw = std.c.calloc(chk.clusters, 1) orelse {
                const s = "calloc failed for the scanner cluster map";
                const n = @min(s.len, cap - 1);
                @memcpy(msg[0..n], s[0..n]);
                msg[n] = 0;
                return 0;
            };
            chk.seen = @ptrCast(raw);
            defer std.c.free(chk.seen);

            internal_chk_claim_root(&chk, h);
            var stack: [k_chk_pending_cap][3]u32 = @splat(@splat(0));
            var depth: u32 = 0;
            internal_chk_walk_dir(&chk, h, h.root_cluster, 0, 0, &stack, &depth);
            while (depth > 0) {
                depth -= 1;
                const first = stack[depth][0];
                const size = stack[depth][1];
                const nofat: u8 = @intCast(stack[depth][2]);
                internal_chk_walk_dir(&chk, h, first, size, nofat, &stack, &depth);
            }
            internal_chk_compare_bitmap(&chk, h);
            const src = std.mem.sliceTo(&chk.msg, 0);
            const n = @min(src.len, cap - 1);
            @memcpy(msg[0..n], src[0..n]);
            msg[n] = 0;
            return chk.ok;
        }

        pub fn internal_exfat_check(h: ?*const C.ra8_fs_mount_t, tag: [*:0]const u8) void {
            var msg: [k_chk_msg_cap]u8 = @splat(0);
            if (internal_exfat_scan(h, &msg, k_chk_msg_cap) == 0) {
                std.debug.print("internal_exfat_check({s}): {s}\n", .{ std.mem.span(tag), std.mem.sliceTo(&msg, 0) });
                @panic("internal_exfat_check failed");
            }
        }

        pub fn internal_exfat_dump(h_in: ?*const C.ra8_fs_mount_t, tag: [*:0]const u8) void {
            const h = h_in.?;
            const dir_ptr = std.c.getenv("RA8_FS_EXFAT_DUMP") orelse return;
            if (m.s_disk.bytes == null) return;
            var path_buf: [k_chk_msg_cap]u8 = undefined;
            const path_s = std.fmt.bufPrint(path_buf[0 .. path_buf.len - 1], "{s}/{s}.img", .{ std.mem.span(dir_ptr), std.mem.span(tag) }) catch return;
            path_buf[path_s.len] = 0;
            const path: [*:0]const u8 = @ptrCast(&path_buf);
            const fp = std.c.fopen(path, "wb") orelse @panic("could not open dump file");
            defer _ = std.c.fclose(fp);
            const base: usize = @as(usize, h.partition_base_lba) * m.k_mut_block_size;
            const total: usize = @as(usize, m.s_disk.block_count) * m.k_mut_block_size;
            if (std.c.fwrite(m.s_disk.bytes + base, 1, total - base, fp) != total - base) {
                @panic("could not write dump file");
            }
        }

        pub fn internal_exfat_verify(h: ?*const C.ra8_fs_mount_t, tag: [*:0]const u8) void {
            internal_exfat_check(h, tag);
            internal_exfat_dump(h, tag);
        }
    };
}

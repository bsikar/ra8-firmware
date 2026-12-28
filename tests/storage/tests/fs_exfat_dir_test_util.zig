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
        pub const chk_type_eod: u32 = 0x00;
        pub const chk_type_bitmap: u32 = 0x81;
        pub const chk_type_upcase: u32 = 0x82;
        pub const chk_type_label: u32 = 0x83;
        pub const chk_inuse_bit: u32 = 0x80;
        pub const chk_off_secnt: u32 = 1;
        pub const chk_off_csum: u32 = 2;
        pub const chk_off_attr: u32 = 4;
        pub const chk_off_strm_flags: u32 = 1;
        pub const chk_off_strm_nlen: u32 = 3;
        pub const chk_off_strm_hash: u32 = 4;
        pub const chk_off_name_chars: u32 = 2;
        pub const chk_name_per_entry: u32 = 15;
        pub const chk_attr_directory: u32 = 0x10;
        pub const chk_nofat_bit: u32 = 0x02;
        pub const chk_csum_hi_bit: u32 = 0x8000;
        pub const chk_pending_cap: u32 = 512;
        pub const chk_msg_cap: u32 = 160;
        pub const chk_entries_cap: u32 = 65536;
        pub const chk_eoc_min: u32 = 0xFFFFFFF8;

        pub const ExfatChk = struct {
            seen: []u8 = &.{},
            clusters: u32 = 0,
            ok: u8 = 0,
            msg: [chk_msg_cap]u8 = @splat(0),
        };

        pub fn clusByte(h_in: ?*const C.Ra8FsMount, clus: u32) u32 {
            const h = h_in.?;
            const lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, clus - m.mut_cluster_first) * h.sectors_per_cluster));
            return lba * m.mut_block_size;
        }

        pub fn dirEntryByte(h: ?*const C.Ra8FsMount, clus: u32, idx: u32) u32 {
            return clusByte(h, clus) + (idx * m.mut_entry_bytes);
        }

        pub fn entriesPerCluster(h_in: ?*const C.Ra8FsMount) u32 {
            const h = h_in.?;
            return (h.sectors_per_cluster * m.mut_block_size) / m.mut_entry_bytes;
        }

        pub fn chkCsumStep(cs: u16, b: u8) u16 {
            const hi: u16 = if ((cs & 1) != 0) @intCast(chk_csum_hi_bit) else 0;
            return hi +% (cs >> 1) +% @as(u16, b);
        }

        pub fn chkFail(chk: *ExfatChk, msg: []const u8) void {
            if (chk.ok == 0) return;
            chk.ok = 0;
            const copy_len = @min(msg.len, chk.msg.len - 1);
            @memcpy(chk.msg[0..copy_len], msg[0..copy_len]);
            chk.msg[copy_len] = 0;
        }

        pub fn chkClaim(chk: *ExfatChk, clus: u32) void {
            if (clus < m.mut_cluster_first) {
                chkFail(chk, "entry set claims a cluster below the heap");
                return;
            }
            const idx = clus - m.mut_cluster_first;
            if (idx >= chk.clusters) {
                chkFail(chk, "entry set claims a cluster past the end of the volume");
                return;
            }
            if (chk.seen[idx] != 0) {
                chkFail(chk, "two entry sets claim the same cluster (cross-link)");
                return;
            }
            chk.seen[idx] = 1;
        }

        pub fn chkClaimRun(chk: *ExfatChk, h_in: ?*const C.Ra8FsMount, first: u32, bytes: u32, nofat: u8) void {
            const h = h_in.?;
            if (bytes == 0) return;
            const cbytes = h.sectors_per_cluster * m.mut_block_size;
            const count = (bytes + cbytes - 1) / cbytes;
            if (nofat != 0) {
                var k: u32 = 0;
                while (k < count) : (k += 1) {
                    chkClaim(chk, first + k);
                }
                return;
            }
            var clus = first;
            var k: u32 = 0;
            while (k < count) : (k += 1) {
                chkClaim(chk, clus);
                const next = m.diskGetU32le(m.fatByte(h, clus));
                if (next >= chk_eoc_min) {
                    if (k + 1 != count) {
                        chkFail(chk, "FAT chain ends before the recorded DataLength");
                    }
                    return;
                }
                clus = next;
            }
        }

        pub fn chkSetChecksum(h: ?*const C.Ra8FsMount, clus: u32, idx: u32, total: u32) u16 {
            var cs: u16 = 0;
            var e: u32 = 0;
            while (e < total) : (e += 1) {
                const off = dirEntryByte(h, clus, idx + e);
                var b: u32 = 0;
                while (b < m.mut_entry_bytes) : (b += 1) {
                    if (e == 0 and (b == chk_off_csum or b == chk_off_csum + 1)) continue;
                    cs = chkCsumStep(cs, m.disk.bytes[off + b]);
                }
            }
            return cs;
        }

        pub fn chkNameHash(h: ?*const C.Ra8FsMount, clus: u32, idx: u32, nlen: u32) u16 {
            var hash: u16 = 0;
            var k: u32 = 0;
            while (k < nlen) : (k += 1) {
                const which = k / chk_name_per_entry;
                const slot = k % chk_name_per_entry;
                const noff = dirEntryByte(h, clus, idx + 2 + which);
                const bpos = noff + chk_off_name_chars + (slot * 2);
                const raw: u32 = @as(u32, m.disk.bytes[bpos]) |
                    (@as(u32, m.disk.bytes[bpos + 1]) << @intCast(m.mut_shift_byte8));
                const unit: u32 = upc.upc_table[raw];
                hash = chkCsumStep(hash, @intCast(unit & m.mut_mask_byte));
                hash = chkCsumStep(hash, @intCast((unit >> @intCast(m.mut_shift_byte8)) & m.mut_mask_byte));
            }
            return hash;
        }

        pub fn diskGetU16le(off: u32) u32 {
            return @as(u32, m.disk.bytes[off]) |
                (@as(u32, m.disk.bytes[off + 1]) << @intCast(m.mut_shift_byte8));
        }

        pub fn chkVisitSet(
            chk: *ExfatChk,
            h: ?*const C.Ra8FsMount,
            clus: u32,
            idx: u32,
            out_dir: *u32,
            out_size: *u32,
            out_flag: *u8,
        ) u32 {
            out_dir.* = 0;
            out_size.* = 0;
            out_flag.* = 0;
            const file_off = dirEntryByte(h, clus, idx);
            const total: u32 = 1 + @as(u32, m.disk.bytes[file_off + chk_off_secnt]);
            if (@as(u32, chkSetChecksum(h, clus, idx, total)) != diskGetU16le(file_off + chk_off_csum)) {
                chkFail(chk, "entry set SetChecksum does not cover its own bytes");
            }
            const strm_off = dirEntryByte(h, clus, idx + 1);
            const nlen: u32 = m.disk.bytes[strm_off + chk_off_strm_nlen];
            const first = m.diskGetU32le(strm_off + m.mut_strm_off_clus);
            const dlen = m.diskGetU32le(strm_off + m.mut_strm_off_dlen);
            const flags = m.disk.bytes[strm_off + chk_off_strm_flags];
            if (@as(u32, chkNameHash(h, clus, idx, nlen)) != diskGetU16le(strm_off + chk_off_strm_hash)) {
                chkFail(chk, "entry set NameHash disagrees with the name it stores");
            }
            chkClaimRun(chk, h, first, dlen, if ((flags & chk_nofat_bit) != 0) 1 else 0);
            if ((m.disk.bytes[file_off + chk_off_attr] & chk_attr_directory) != 0) {
                out_dir.* = first;
                out_size.* = dlen;
                out_flag.* = flags;
            }
            return total;
        }

        pub fn chkWalkCluster(
            chk: *ExfatChk,
            h: ?*const C.Ra8FsMount,
            clus: u32,
            stack: *[chk_pending_cap][3]u32,
            depth: *u32,
        ) u8 {
            const per = entriesPerCluster(h);
            var idx: u32 = 0;
            while (idx < per) {
                const off = dirEntryByte(h, clus, idx);
                const etype = m.disk.bytes[off];
                if (etype == chk_type_eod) return 1;
                if (etype != m.mut_type_file) {
                    if (etype == chk_type_bitmap or etype == chk_type_upcase) {
                        chkClaimRun(
                            chk,
                            h,
                            m.diskGetU32le(off + m.mut_strm_off_clus),
                            m.diskGetU32le(off + m.mut_strm_off_dlen),
                            0,
                        );
                    }
                    idx += 1;
                    continue;
                }
                var sub: u32 = 0;
                var ssize: u32 = 0;
                var sflag: u8 = 0;
                idx += chkVisitSet(chk, h, clus, idx, &sub, &ssize, &sflag);
                if (sub == 0) continue;
                if (depth.* >= chk_pending_cap) {
                    chkFail(chk, "more directories pending than the scanner can hold");
                    return 1;
                }
                stack[depth.*][0] = sub;
                stack[depth.*][1] = ssize;
                stack[depth.*][2] = if ((sflag & chk_nofat_bit) != 0) 1 else 0;
                depth.* += 1;
            }
            return 0;
        }

        pub fn chkNextCluster(h: ?*const C.Ra8FsMount, clus: u32, run_end: u32, out_next: *u32) u8 {
            if (run_end != 0) {
                const adjacent = clus + 1;
                if (adjacent >= run_end) return 0;
                out_next.* = adjacent;
                return 1;
            }
            const next = m.diskGetU32le(m.fatByte(h, clus));
            if (next >= chk_eoc_min) return 0;
            out_next.* = next;
            return 1;
        }

        pub fn chkWalkDir(
            chk: *ExfatChk,
            h_in: ?*const C.Ra8FsMount,
            first: u32,
            bytes: u32,
            nofat: u8,
            stack: *[chk_pending_cap][3]u32,
            depth: *u32,
        ) void {
            const h = h_in.?;
            const cbytes = h.sectors_per_cluster * m.mut_block_size;
            const run_end: u32 = if (nofat != 0) first + ((bytes + cbytes - 1) / cbytes) else 0;
            var clus = first;
            var guard: u32 = 0;
            while (guard < chk_entries_cap) : (guard += 1) {
                if (chkWalkCluster(chk, h, clus, stack, depth) != 0) return;
                var next: u32 = 0;
                if (chkNextCluster(h, clus, run_end, &next) == 0) return;
                clus = next;
            }
        }

        pub fn chkClaimRoot(chk: *ExfatChk, h_in: ?*const C.Ra8FsMount) void {
            const h = h_in.?;
            var clus = h.root_cluster;
            var k: u32 = 0;
            while (k < chk.clusters) : (k += 1) {
                chkClaim(chk, clus);
                var next: u32 = 0;
                if (chkNextCluster(h, clus, 0, &next) == 0) return;
                clus = next;
            }
        }

        pub fn chkCompareBitmap(chk: *ExfatChk, h_in: ?*const C.Ra8FsMount) void {
            const h = h_in.?;
            const bmp_entry = m.rootByte(h, m.mut_root_bitmap_idx);
            const bmp_clus = m.diskGetU32le(bmp_entry + m.mut_strm_off_clus);
            const bmp_base = clusByte(h, bmp_clus);
            var i: u32 = 0;
            while (i < chk.clusters) : (i += 1) {
                const byte = m.disk.bytes[bmp_base + (i / m.mut_bits_per_byte)];
                const used: u8 = @intCast((byte >> @intCast(i % m.mut_bits_per_byte)) & 1);
                if (used != 0 and chk.seen[i] == 0) {
                    chkFail(chk, "a cluster is marked used but no entry set references it (orphan)");
                }
                if (used == 0 and chk.seen[i] != 0) {
                    chkFail(chk, "an entry set references a cluster the bitmap calls free (dangling)");
                }
            }
        }

        pub fn exfatScan(h_in: ?*const C.Ra8FsMount, msg: ?[*]u8, cap: u32) u8 {
            const h = h_in.?;
            upc.upcLoad(h);
            var chk: ExfatChk = .{};
            chk.clusters = h.count_of_clusters;
            chk.ok = 1;
            chk.seen = std.testing.allocator.alloc(u8, chk.clusters) catch {
                const s = "alloc failed for the scanner cluster map";
                const n = @min(s.len, cap - 1);
                @memcpy(msg.?[0..n], s[0..n]);
                msg.?[n] = 0;
                return 0;
            };
            @memset(chk.seen, 0);
            defer std.testing.allocator.free(chk.seen);

            chkClaimRoot(&chk, h);
            var stack: [chk_pending_cap][3]u32 = @splat(@splat(0));
            var depth: u32 = 0;
            chkWalkDir(&chk, h, h.root_cluster, 0, 0, &stack, &depth);
            while (depth > 0) {
                depth -= 1;
                const first = stack[depth][0];
                const size = stack[depth][1];
                const nofat: u8 = @intCast(stack[depth][2]);
                chkWalkDir(&chk, h, first, size, nofat, &stack, &depth);
            }
            chkCompareBitmap(&chk, h);
            const src = std.mem.sliceTo(&chk.msg, 0);
            const n = @min(src.len, cap - 1);
            @memcpy(msg.?[0..n], src[0..n]);
            msg.?[n] = 0;
            return chk.ok;
        }

        pub fn exfatCheck(h: ?*const C.Ra8FsMount, tag: []const u8) void {
            var msg: [chk_msg_cap]u8 = @splat(0);
            if (exfatScan(h, &msg, chk_msg_cap) == 0) {
                std.debug.print("internal_exfat_check({s}): {s}\n", .{ tag, std.mem.sliceTo(&msg, 0) });
                @panic("internal_exfat_check failed");
            }
        }

        pub fn exfatDump(h_in: ?*const C.Ra8FsMount, tag: []const u8) void {
            const h = h_in.?;
            const dir = std.testing.environ.getPosix("RA8_FS_EXFAT_DUMP") orelse return;
            if (m.disk.bytes.len == 0) return;
            var path_buf: [chk_msg_cap]u8 = undefined;
            const path_s = std.fmt.bufPrint(&path_buf, "{s}/{s}.img", .{ dir, tag }) catch return;
            const base: usize = @as(usize, h.partition_base_lba) * m.mut_block_size;
            const total: usize = @as(usize, m.disk.block_count) * m.mut_block_size;
            std.Io.Dir.cwd().writeFile(std.testing.io, .{
                .sub_path = path_s,
                .data = m.disk.bytes[base..total],
            }) catch @panic("could not write dump file");
        }

        pub fn exfatVerify(h: ?*const C.Ra8FsMount, tag: []const u8) void {
            exfatCheck(h, tag);
            exfatDump(h, tag);
        }
    };
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for the VFAT long-name write suites.

const std = @import("std");
const fat_dir_mod = @import("fs_fat_dir_test_util.zig");

pub fn forC(comptime C: type) type {
    const fd = fat_dir_mod.forC(C);
    return struct {
        pub const lw_off_name: u8 = 0;
        pub const lw_off_attr: u8 = 11;
        pub const lw_off_ntres: u8 = 12;
        pub const lw_off_csum: u8 = 13;
        pub const lw_name_len: u8 = 11;
        pub const lw_entry: u8 = 32;
        pub const lw_per_sec: u8 = 16;

        pub const lw_free_perm: u32 = 0x00;
        pub const lw_free_used: u32 = 0xE5;
        pub const lw_attr_lfn: u32 = 0x0F;
        pub const lw_ntres_base: u32 = 0x08;
        pub const lw_ntres_ext: u32 = 0x10;
        pub const lw_csum_hibit: u32 = 0x80;
        pub const lw_scan_slots: u32 = 4096;
        pub const lw_payload: u32 = 96;
        pub const lw_seed: u32 = 0x5A;
        pub const lw_stride: u32 = 11;
        pub const lw_names_cap: u32 = 16;
        pub const lw_name_cap: u32 = 260;
        pub const lw_fmt_blocks: u32 = 131072;
        pub const lw_path_cap: u32 = 320;
        pub const lw_max_name: u32 = 247;

        pub fn rootDirByte(h_in: ?*const C.Ra8FsMount) u32 {
            const h = h_in.?;
            return @intCast((h.partition_base_lba + h.first_root_lba) * fd.geo_blk_sz);
        }

        pub fn rootSlot(h_in: ?*const C.Ra8FsMount, idx: u32) [*]u8 {
            return fd.disk.bytes.ptr + rootDirByte(h_in) + (idx * lw_entry);
        }

        pub fn specChecksum(name83: ?[*]const u8) u8 {
            var sum: u8 = 0;
            var i: u32 = 0;
            while (i < lw_name_len) : (i += 1) {
                const hi: u8 = if ((sum & 1) != 0) @intCast(lw_csum_hibit) else 0;
                sum = hi +% (sum >> 1) +% name83.?[i];
            }
            return sum;
        }

        pub const ScanResult = extern struct {
            live: u32 = 0,
            lfn_slots: u32 = 0,
            orphans: u32 = 0,
            chained: u32 = 0,
        };

        pub fn scanRoot(base: ?[*]const u8, slots: u32, out: *ScanResult) void {
            var r: ScanResult = .{};
            var run: u32 = 0;
            var run_sum: u8 = 0;
            const cap = @min(slots, lw_scan_slots);
            var i: u32 = 0;
            while (i < cap) : (i += 1) {
                const ent = base.? + (@as(usize, i) * lw_entry);
                if (ent[lw_off_name] == lw_free_perm) break;
                if (ent[lw_off_name] == lw_free_used) {
                    r.orphans += run;
                    run = 0;
                    continue;
                }
                if (ent[lw_off_attr] == lw_attr_lfn) {
                    r.lfn_slots += 1;
                    if (run != 0 and ent[lw_off_csum] != run_sum) {
                        r.orphans += run;
                        run = 0;
                    }
                    run_sum = ent[lw_off_csum];
                    run += 1;
                    continue;
                }
                r.live += 1;
                if (run != 0) {
                    if (specChecksum(ent + lw_off_name) == run_sum) {
                        r.chained += run;
                    } else {
                        r.orphans += run;
                    }
                    run = 0;
                }
            }
            r.orphans += run;
            out.* = r;
        }

        pub fn scanRootOf(h_in: ?*const C.Ra8FsMount, out: *ScanResult) void {
            const h = h_in.?;
            scanRoot(fd.disk.bytes.ptr + rootDirByte(h), h.root_entries, out);
        }

        pub fn countOrphanSlots(h: ?*const C.Ra8FsMount) u32 {
            var r: ScanResult = .{};
            scanRootOf(h, &r);
            return r.orphans;
        }

        pub const NameList = extern struct {
            name: [lw_names_cap][lw_name_cap]u8 = @splat(@splat(0)),
            count: u32 = 0,
        };

        pub fn collectCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            _ = attr;
            _ = size;
            const l: *NameList = @ptrCast(@alignCast(ctx orelse return));
            if (l.count < lw_names_cap) {
                const src = std.mem.sliceTo(name orelse return, 0);
                const copy_len = @min(src.len, lw_name_cap - 1);
                @memcpy(l.name[l.count][0..copy_len], src[0..copy_len]);
                l.name[l.count][copy_len] = 0;
                l.count += 1;
            }
        }

        pub fn listdirIsExactly(h: ?*C.Ra8FsMount, path: [:0]const u8, want: []const u8) u8 {
            var l: NameList = .{};
            if (C.ra8_fs_listdir(h, path.ptr, @ptrCast(&collectCb), &l) != C.k_ra8_ok) return 0;
            if (l.count != 1) return 0;
            return if (std.mem.eql(u8, std.mem.sliceTo(&l.name[0], 0), want)) 1 else 0;
        }

        pub fn fillPayload(buf: ?[*]u8, len: u32) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                buf.?[i] = @truncate((i * lw_stride) + lw_seed);
            }
        }

        pub fn writeAndVerify(h: ?*C.Ra8FsMount, path: [:0]const u8) void {
            var payload: [lw_payload]u8 = @splat(0);
            fillPayload(&payload, lw_payload);
            var f: ?*C.Ra8FsFile = null;
            if (C.ra8_fs_open(h, path.ptr, C.k_ra8_fs_mode_write, &f) != C.k_ra8_ok) @panic("open write failed");
            if (C.ra8_fs_write(f, &payload, lw_payload) != C.k_ra8_ok) @panic("write failed");
            if (C.ra8_fs_close(f) != C.k_ra8_ok) @panic("close failed");

            var back: [lw_payload]u8 = @splat(0);
            var got: u32 = 0;
            if (C.ra8_fs_open(h, path.ptr, C.k_ra8_fs_mode_read, &f) != C.k_ra8_ok) @panic("open read failed");
            if (C.ra8_fs_read(f, &back, lw_payload, &got) != C.k_ra8_ok) @panic("read failed");
            if (got != lw_payload or !std.mem.eql(u8, &payload, &back)) @panic("verify mismatch");
            if (C.ra8_fs_close(f) != C.k_ra8_ok) @panic("close read failed");
        }
    };
}

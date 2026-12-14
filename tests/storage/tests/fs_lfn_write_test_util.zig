// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for the VFAT long-name write suites.

const std = @import("std");
const fat_dir_mod = @import("fs_fat_dir_test_util.zig");

pub fn forC(comptime C: type) type {
    const fd = fat_dir_mod.forC(C);
    return struct {
        pub const k_lw_off_name: u8 = 0;
        pub const k_lw_off_attr: u8 = 11;
        pub const k_lw_off_ntres: u8 = 12;
        pub const k_lw_off_csum: u8 = 13;
        pub const k_lw_name_len: u8 = 11;
        pub const k_lw_entry: u8 = 32;
        pub const k_lw_per_sec: u8 = 16;

        pub const k_lw_free_perm: u32 = 0x00;
        pub const k_lw_free_used: u32 = 0xE5;
        pub const k_lw_attr_lfn: u32 = 0x0F;
        pub const k_lw_ntres_base: u32 = 0x08;
        pub const k_lw_ntres_ext: u32 = 0x10;
        pub const k_lw_csum_hibit: u32 = 0x80;
        pub const k_lw_scan_slots: u32 = 4096;
        pub const k_lw_payload: u32 = 96;
        pub const k_lw_seed: u32 = 0x5A;
        pub const k_lw_stride: u32 = 11;
        pub const k_lw_names_cap: u32 = 16;
        pub const k_lw_name_cap: u32 = 260;
        pub const k_lw_fmt_blocks: u32 = 131072;
        pub const k_lw_path_cap: u32 = 320;
        pub const k_lw_max_name: u32 = 247;

        pub fn internal_root_dir_byte(h_in: ?*const C.ra8_fs_mount_t) u32 {
            const h = h_in.?;
            return @intCast((h.partition_base_lba + h.first_root_lba) * fd.k_geo_blk_sz);
        }

        pub fn internal_root_slot(h_in: ?*const C.ra8_fs_mount_t, idx: u32) [*]u8 {
            return @ptrCast(fd.s_disk.bytes + internal_root_dir_byte(h_in) + (idx * k_lw_entry));
        }

        pub fn internal_spec_checksum(name83: [*c]const u8) u8 {
            var sum: u8 = 0;
            var i: u32 = 0;
            while (i < k_lw_name_len) : (i += 1) {
                const hi: u8 = if ((sum & 1) != 0) @intCast(k_lw_csum_hibit) else 0;
                sum = hi +% (sum >> 1) +% name83[i];
            }
            return sum;
        }

        pub const scan_result_t = extern struct {
            live: u32 = 0,
            lfn_slots: u32 = 0,
            orphans: u32 = 0,
            chained: u32 = 0,
        };

        pub fn internal_scan_root(base: [*c]const u8, slots: u32, out: *scan_result_t) void {
            var r: scan_result_t = .{};
            var run: u32 = 0;
            var run_sum: u8 = 0;
            const cap = @min(slots, k_lw_scan_slots);
            var i: u32 = 0;
            while (i < cap) : (i += 1) {
                const ent = base + (@as(usize, i) * k_lw_entry);
                if (ent[k_lw_off_name] == k_lw_free_perm) break;
                if (ent[k_lw_off_name] == k_lw_free_used) {
                    r.orphans += run;
                    run = 0;
                    continue;
                }
                if (ent[k_lw_off_attr] == k_lw_attr_lfn) {
                    r.lfn_slots += 1;
                    if (run != 0 and ent[k_lw_off_csum] != run_sum) {
                        r.orphans += run;
                        run = 0;
                    }
                    run_sum = ent[k_lw_off_csum];
                    run += 1;
                    continue;
                }
                r.live += 1;
                if (run != 0) {
                    if (internal_spec_checksum(ent + k_lw_off_name) == run_sum) {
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

        pub fn internal_scan_root_of(h_in: ?*const C.ra8_fs_mount_t, out: *scan_result_t) void {
            const h = h_in.?;
            internal_scan_root(@ptrCast(fd.s_disk.bytes + internal_root_dir_byte(h)), h.root_entries, out);
        }

        pub fn internal_count_orphan_slots(h: ?*const C.ra8_fs_mount_t) u32 {
            var r: scan_result_t = .{};
            internal_scan_root_of(h, &r);
            return r.orphans;
        }

        pub const name_list_t = extern struct {
            name: [k_lw_names_cap][k_lw_name_cap]u8 = @splat(@splat(0)),
            count: u32 = 0,
        };

        pub fn internal_collect_cb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            _ = attr;
            _ = size;
            const l: *name_list_t = @ptrCast(@alignCast(ctx orelse return));
            if (l.count < k_lw_names_cap) {
                const src = std.mem.span(name orelse return);
                const copy_len = @min(src.len, k_lw_name_cap - 1);
                @memcpy(l.name[l.count][0..copy_len], src[0..copy_len]);
                l.name[l.count][copy_len] = 0;
                l.count += 1;
            }
        }

        pub fn internal_listdir_is_exactly(h: ?*C.ra8_fs_mount_t, path: [*:0]const u8, want: [*:0]const u8) u8 {
            var l: name_list_t = .{};
            if (C.ra8_fs_listdir(h, path, @ptrCast(&internal_collect_cb), &l) != C.k_ra8_ok) return 0;
            if (l.count != 1) return 0;
            return if (std.mem.eql(u8, std.mem.sliceTo(&l.name[0], 0), std.mem.span(want))) 1 else 0;
        }

        pub fn internal_fill_payload(buf: [*c]u8, len: u32) void {
            var i: u32 = 0;
            while (i < len) : (i += 1) {
                buf[i] = @truncate((i * k_lw_stride) + k_lw_seed);
            }
        }

        pub fn internal_write_and_verify(h: ?*C.ra8_fs_mount_t, path: [*:0]const u8) void {
            var payload: [k_lw_payload]u8 = @splat(0);
            internal_fill_payload(&payload, k_lw_payload);
            var f: ?*C.ra8_fs_file_t = null;
            if (C.ra8_fs_open(h, path, C.k_ra8_fs_mode_write, &f) != C.k_ra8_ok) @panic("open write failed");
            if (C.ra8_fs_write(f, &payload, k_lw_payload) != C.k_ra8_ok) @panic("write failed");
            if (C.ra8_fs_close(f) != C.k_ra8_ok) @panic("close failed");

            var back: [k_lw_payload]u8 = @splat(0);
            var got: u32 = 0;
            if (C.ra8_fs_open(h, path, C.k_ra8_fs_mode_read, &f) != C.k_ra8_ok) @panic("open read failed");
            if (C.ra8_fs_read(f, &back, k_lw_payload, &got) != C.k_ra8_ok) @panic("read failed");
            if (got != k_lw_payload or !std.mem.eql(u8, &payload, &back)) @panic("verify mismatch");
            if (C.ra8_fs_close(f) != C.k_ra8_ok) @panic("close read failed");
        }
    };
}

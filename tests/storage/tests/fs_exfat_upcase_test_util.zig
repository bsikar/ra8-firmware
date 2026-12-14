// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! The mounted volume's OWN up-case table, expanded for the exFAT scanner.

const mut_mod = @import("fs_fat_exfat_mutate_test_util.zig");

pub fn forC(comptime C: type) type {
    const m = mut_mod.forC(C);
    return struct {
        pub const k_upc_type: u32 = 0x82;
        pub const k_upc_run_tag: u32 = 0xFFFF;
        pub const k_upc_bmp_units: u32 = 65536;
        pub const k_upc_entry_size: u32 = 32;
        pub const k_upc_root_scan: u32 = 64;

        pub var s_upc_table: [k_upc_bmp_units]u16 = @splat(0);

        pub fn internal_upc_clus_byte(h_in: ?*const C.ra8_fs_mount_t, clus: u32) u32 {
            const h = h_in.?;
            const lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, clus - m.k_mut_cluster_first) * h.sectors_per_cluster));
            return lba * m.k_mut_block_size;
        }

        pub fn internal_upc_rd16(off: u32) u32 {
            return @as(u32, m.s_disk.bytes[off]) |
                (@as(u32, m.s_disk.bytes[off + 1]) << @intCast(m.k_mut_shift_byte8));
        }

        pub fn internal_upc_load(h_in: ?*const C.ra8_fs_mount_t) void {
            const h = h_in.?;
            var u: u32 = 0;
            while (u < k_upc_bmp_units) : (u += 1) {
                s_upc_table[u] = @intCast(u);
            }
            const root = internal_upc_clus_byte(h, h.root_cluster);
            var i: u32 = 0;
            while (i < k_upc_root_scan) : (i += 1) {
                const off = root + (i * k_upc_entry_size);
                if (m.s_disk.bytes[off] != k_upc_type) continue;
                const base = internal_upc_clus_byte(h, m.internal_disk_get_u32le(off + m.k_mut_strm_off_clus));
                const words = m.internal_disk_get_u32le(off + m.k_mut_strm_off_dlen) / 2;
                var idx: u32 = 0;
                var w: u32 = 0;
                while (w < words and idx < k_upc_bmp_units) {
                    const v = internal_upc_rd16(base + (w * 2));
                    w += 1;
                    if (v != k_upc_run_tag) {
                        s_upc_table[idx] = @intCast(v);
                        idx += 1;
                        continue;
                    }
                    if (w >= words) break;
                    idx += internal_upc_rd16(base + (w * 2));
                    w += 1;
                }
                return;
            }
        }
    };
}

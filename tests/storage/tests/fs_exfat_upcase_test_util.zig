// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! The mounted volume's OWN up-case table, expanded for the exFAT scanner.

const mut_mod = @import("fs_fat_exfat_mutate_test_util.zig");

pub fn forC(comptime C: type) type {
    const m = mut_mod.forC(C);
    return struct {
        pub const upc_type: u32 = 0x82;
        pub const upc_run_tag: u32 = 0xFFFF;
        pub const upc_bmp_units: u32 = 65536;
        pub const upc_entry_size: u32 = 32;
        pub const upc_root_scan: u32 = 64;

        pub var upc_table: [upc_bmp_units]u16 = @splat(0);

        pub fn upcClusByte(h_in: ?*const C.Ra8FsMount, clus: u32) u32 {
            const h = h_in.?;
            const lba: u32 = @as(u32, @intCast(h.partition_base_lba + h.first_data_lba)) +
                @as(u32, @intCast(@as(u64, clus - m.mut_cluster_first) * h.sectors_per_cluster));
            return lba * m.mut_block_size;
        }

        pub fn upcRd16(off: u32) u32 {
            return @as(u32, m.disk.bytes[off]) |
                (@as(u32, m.disk.bytes[off + 1]) << @intCast(m.mut_shift_byte8));
        }

        pub fn upcLoad(h_in: ?*const C.Ra8FsMount) void {
            const h = h_in.?;
            var u: u32 = 0;
            while (u < upc_bmp_units) : (u += 1) {
                upc_table[u] = @intCast(u);
            }
            const root = upcClusByte(h, h.root_cluster);
            var i: u32 = 0;
            while (i < upc_root_scan) : (i += 1) {
                const off = root + (i * upc_entry_size);
                if (m.disk.bytes[off] != upc_type) continue;
                const base = upcClusByte(h, m.diskGetU32le(off + m.mut_strm_off_clus));
                const words = m.diskGetU32le(off + m.mut_strm_off_dlen) / 2;
                var idx: u32 = 0;
                var w: u32 = 0;
                while (w < words and idx < upc_bmp_units) {
                    const v = upcRd16(base + (w * 2));
                    w += 1;
                    if (v != upc_run_tag) {
                        upc_table[idx] = @intCast(v);
                        idx += 1;
                        continue;
                    }
                    if (w >= words) break;
                    idx += upcRd16(base + (w * 2));
                    w += 1;
                }
                return;
            }
        }
    };
}

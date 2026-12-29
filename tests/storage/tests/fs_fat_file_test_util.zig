// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_file_{open,err}_cov`.

const common = @import("fs_fat_common_test_util.zig");

pub fn forC(comptime C: type) type {
    const cu = common.forC(C);
    const md = cu.md;
    return struct {
        pub const bpb_off_bytes_per_sec = common.bpb_off_bytes_per_sec;
        pub const bpb_off_sec_per_clus = common.bpb_off_sec_per_clus;
        pub const bpb_off_rsvd_sec_cnt = common.bpb_off_rsvd_sec_cnt;
        pub const bpb_off_num_fats = common.bpb_off_num_fats;
        pub const bpb_off_root_ent_cnt = common.bpb_off_root_ent_cnt;
        pub const bpb_off_tot_sec16 = common.bpb_off_tot_sec16;
        pub const bpb_off_fat_sz16 = common.bpb_off_fat_sz16;
        pub const bpb_off_sig0 = common.bpb_off_sig0;
        pub const bpb_off_sig1 = common.bpb_off_sig1;

        pub const bpb_sig0_val = common.bpb_sig0_val;
        pub const bpb_sig1_val = common.bpb_sig1_val;
        pub const byte_mask = common.byte_mask;

        pub const cov_block_size = common.block_size;
        pub const cov_blocks_fat16 = common.blocks_fat16_spc1;
        pub const cov_blocks_exfat = common.blocks_exfat;
        pub const cov_reads_inf = common.reads_inf;

        pub const MemDisk = common.MemDisk;
        pub var disk: MemDisk = .{};
        pub const memRead = md.read;
        pub const memWrite = md.write;
        pub const memCapacity = md.capacity;
        pub const InjectDisk = common.InjectDisk;
        pub var inject: InjectDisk = .{};
        pub const injRead = md.injRead;
        pub const injWrite = md.injWrite;
        pub const injCapacity = md.injCapacity;

        pub const state_backend: C.Ra8FsBackend = md.backend(&disk);

        pub const put16 = common.put16;

        pub fn buildFat16Volume() void {
            common.buildFat16(&disk, cov_blocks_fat16, 1);
        }

        pub fn buildExfatVolume() void {
            cu.buildExfat(&disk, &state_backend, cov_blocks_exfat);
        }

        pub fn freeVolume() void {
            disk.free();
        }

        pub const countCb = common.countCb;

        pub fn swapToInject(h_in: ?*C.Ra8FsMount, reads_left: u32, writes_fail: u8) void {
            cu.swapToInject(&inject, &disk, h_in, reads_left, writes_fail);
        }
    };
}

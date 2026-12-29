// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared FAT/exFAT BPB constants and volume-setup helpers for `fs_fat_*_test_util.zig`.

const std = @import("std");
const mem_disk = @import("mem_disk_fixture.zig");

pub const bpb_off_bytes_per_sec: u16 = 11;
pub const bpb_off_sec_per_clus: u16 = 13;
pub const bpb_off_rsvd_sec_cnt: u16 = 14;
pub const bpb_off_num_fats: u16 = 16;
pub const bpb_off_root_ent_cnt: u16 = 17;
pub const bpb_off_tot_sec16: u16 = 19;
pub const bpb_off_fat_sz16: u16 = 22;
pub const bpb_off_sig0: u16 = 510;
pub const bpb_off_sig1: u16 = 511;

pub const bpb_sig0_val: u8 = 0x55;
pub const bpb_sig1_val: u8 = 0xAA;
pub const byte_mask: u8 = 0xFF;

pub const block_size: u32 = mem_disk.default_block_size;
pub const blocks_fat16_spc1: u32 = 8 * 1024;
pub const blocks_fat16_spc2: u32 = 16 * 1024;
pub const blocks_exfat: u32 = 131072;
pub const reads_inf: u32 = mem_disk.reads_inf;

pub const MemDisk = mem_disk.MemDisk;
pub const InjectDisk = mem_disk.InjectDisk;

pub fn put16(p: [*]u8, off: u32, v: u16) void {
    mem_disk.put16(p[0 .. off + 2], off, v);
}

pub fn put32(p: [*]u8, off: u32, v: u32) void {
    mem_disk.put32(p[0 .. off + 4], off, v);
}

pub fn buildFat16(disk: *MemDisk, blocks: u32, sec_per_clus: u8) void {
    const buf = disk.alloc(blocks, block_size) catch @panic("alloc failed");
    const bpb: [*]u8 = buf.ptr;
    put16(bpb, bpb_off_bytes_per_sec, @intCast(block_size));
    bpb[bpb_off_sec_per_clus] = sec_per_clus;
    put16(bpb, bpb_off_rsvd_sec_cnt, 1);
    bpb[bpb_off_num_fats] = 2;
    put16(bpb, bpb_off_root_ent_cnt, 16);
    put16(bpb, bpb_off_tot_sec16, @intCast(blocks));
    put16(bpb, bpb_off_fat_sz16, 32);
    bpb[bpb_off_sig0] = bpb_sig0_val;
    bpb[bpb_off_sig1] = bpb_sig1_val;
}

pub fn countCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
    _ = name;
    _ = attr;
    _ = size;
    const p: *u32 = @ptrCast(@alignCast(ctx orelse return));
    p.* += 1;
}

pub fn forC(comptime C: type) type {
    return struct {
        pub const md = mem_disk.forC(C, block_size);

        pub fn buildExfat(disk: *MemDisk, backend: *const C.Ra8FsBackend, blocks: u32) void {
            _ = disk.alloc(blocks, block_size) catch @panic("alloc failed");
            var opts: C.Ra8FsFormatOpts = .{};
            opts.type = C.ra8_fs_type_exfat;
            if (C.ra8_fs_format(backend, &opts) != C.ok) @panic("format failed");
        }

        pub fn swapToInject(
            inject: *InjectDisk,
            disk: *const MemDisk,
            h_in: ?*C.Ra8FsMount,
            reads_left: u32,
            writes_fail: u8,
        ) void {
            const h = h_in.?;
            inject.* = .{
                .bytes = disk.bytes,
                .block_count = disk.block_count,
                .byte_count = disk.byte_count,
                .reads_left = reads_left,
                .writes_fail = writes_fail,
            };
            h.backend.read_block = @ptrCast(&md.injRead);
            h.backend.write_block = @ptrCast(&md.injWrite);
            h.backend.get_capacity = @ptrCast(&md.injCapacity);
            h.backend.ctx = inject;
        }
    };
}

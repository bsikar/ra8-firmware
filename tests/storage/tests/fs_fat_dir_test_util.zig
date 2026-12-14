// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture for `test_ra8_fs_fat_dir_*_cov`, `alloc_*`, `rmdir`, and `timestamps*`.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_bpb_off_bytes_per_sec: u16 = 11;
        pub const k_bpb_off_sec_per_clus: u16 = 13;
        pub const k_bpb_off_rsvd_sec_cnt: u16 = 14;
        pub const k_bpb_off_num_fats: u16 = 16;
        pub const k_bpb_off_root_ent_cnt: u16 = 17;
        pub const k_bpb_off_tot_sec16: u16 = 19;
        pub const k_bpb_off_fat_sz16: u16 = 22;
        pub const k_bpb_off_sig0: u16 = 510;
        pub const k_bpb_off_sig1: u16 = 511;

        pub const k_bpb_sig0_val: u8 = 0x55;
        pub const k_bpb_sig1_val: u8 = 0xAA;
        pub const k_byte_mask: u8 = 0xFF;

        pub const k_geo_blk_sz: u32 = 512;
        pub const k_geo_fat16_spc1: u32 = 8 * 1024;
        pub const k_geo_fat16_spc2: u32 = 16 * 1024;
        pub const k_geo_exfat: u32 = 131072;
        pub const k_geo_reads_inf: u32 = 0xFFFFFFFF;

        pub const mem_disk_t = extern struct {
            bytes: [*c]u8 = null,
            block_count: u32 = 0,
            byte_count: u32 = 0,
        };

        pub var s_disk: mem_disk_t = .{};

        pub fn internal_mem_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            const d: *const mem_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * k_geo_blk_sz;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_mem_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            const d: *mem_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * k_geo_blk_sz;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_mem_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const d: *const mem_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = k_geo_blk_sz;
            return C.k_ra8_ok;
        }

        pub const s_backend: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_mem_read),
            .write_block = @ptrCast(&internal_mem_write),
            .get_capacity = @ptrCast(&internal_mem_capacity),
            .ctx = &s_disk,
        };

        pub const inject_disk_t = extern struct {
            bytes: [*c]u8 = null,
            block_count: u32 = 0,
            byte_count: u32 = 0,
            reads_left: u32 = 0,
            writes_fail: u8 = 0,
        };

        pub var s_inject: inject_disk_t = .{};

        pub fn internal_inj_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            const d: *inject_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (d.reads_left == 0) return C.k_ra8_err_hw_error;
            if (d.reads_left != k_geo_reads_inf) d.reads_left -= 1;
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * k_geo_blk_sz;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_inj_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            const d: *inject_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (d.writes_fail != 0) return C.k_ra8_err_hw_error;
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * k_geo_blk_sz;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_inj_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const d: *const inject_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = k_geo_blk_sz;
            return C.k_ra8_ok;
        }

        pub const wcount_disk_t = extern struct {
            bytes: [*c]u8 = null,
            block_count: u32 = 0,
            byte_count: u32 = 0,
            writes_left: u32 = 0,
        };

        pub var s_wcount: wcount_disk_t = .{};

        pub fn internal_wco_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            const d: *const wcount_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * k_geo_blk_sz;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_wco_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            const d: *wcount_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (d.writes_left == 0) return C.k_ra8_err_hw_error;
            d.writes_left -= 1;
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_geo_blk_sz;
            const off: usize = @as(usize, @intCast(lba)) * k_geo_blk_sz;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_wco_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const d: *const wcount_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = k_geo_blk_sz;
            return C.k_ra8_ok;
        }

        pub fn internal_put16(p: [*c]u8, off: u32, v: u16) void {
            p[off] = @intCast(v & k_byte_mask);
            p[off + 1] = @intCast((v >> 8) & k_byte_mask);
        }

        pub fn internal_build_fat16_vol() void {
            if (s_disk.bytes != null) {
                std.c.free(s_disk.bytes);
                s_disk.bytes = null;
            }
            s_disk.byte_count = k_geo_fat16_spc1 * k_geo_blk_sz;
            s_disk.bytes = @ptrCast(std.c.calloc(1, s_disk.byte_count) orelse @panic("calloc failed"));
            s_disk.block_count = k_geo_fat16_spc1;
            const bpb: [*]u8 = @ptrCast(s_disk.bytes);
            internal_put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_geo_blk_sz));
            bpb[k_bpb_off_sec_per_clus] = 1;
            internal_put16(bpb, k_bpb_off_rsvd_sec_cnt, 1);
            bpb[k_bpb_off_num_fats] = 2;
            internal_put16(bpb, k_bpb_off_root_ent_cnt, 16);
            internal_put16(bpb, k_bpb_off_tot_sec16, @intCast(k_geo_fat16_spc1));
            internal_put16(bpb, k_bpb_off_fat_sz16, 32);
            bpb[k_bpb_off_sig0] = k_bpb_sig0_val;
            bpb[k_bpb_off_sig1] = k_bpb_sig1_val;
        }

        pub fn internal_build_fat16_spc2_vol() void {
            if (s_disk.bytes != null) {
                std.c.free(s_disk.bytes);
                s_disk.bytes = null;
            }
            s_disk.byte_count = k_geo_fat16_spc2 * k_geo_blk_sz;
            s_disk.bytes = @ptrCast(std.c.calloc(1, s_disk.byte_count) orelse @panic("calloc failed"));
            s_disk.block_count = k_geo_fat16_spc2;
            const bpb: [*]u8 = @ptrCast(s_disk.bytes);
            internal_put16(bpb, k_bpb_off_bytes_per_sec, @intCast(k_geo_blk_sz));
            bpb[k_bpb_off_sec_per_clus] = 2;
            internal_put16(bpb, k_bpb_off_rsvd_sec_cnt, 1);
            bpb[k_bpb_off_num_fats] = 2;
            internal_put16(bpb, k_bpb_off_root_ent_cnt, 16);
            internal_put16(bpb, k_bpb_off_tot_sec16, @intCast(k_geo_fat16_spc2));
            internal_put16(bpb, k_bpb_off_fat_sz16, 32);
            bpb[k_bpb_off_sig0] = k_bpb_sig0_val;
            bpb[k_bpb_off_sig1] = k_bpb_sig1_val;
        }

        pub fn internal_build_exfat_vol() void {
            if (s_disk.bytes != null) {
                std.c.free(s_disk.bytes);
                s_disk.bytes = null;
            }
            s_disk.byte_count = k_geo_exfat * k_geo_blk_sz;
            s_disk.bytes = @ptrCast(std.c.calloc(1, s_disk.byte_count) orelse @panic("calloc failed"));
            s_disk.block_count = k_geo_exfat;
            var opts: C.ra8_fs_format_opts_t = .{};
            opts.type = C.k_ra8_fs_type_exfat;
            if (C.ra8_fs_format(&s_backend, &opts) != C.k_ra8_ok) @panic("format failed");
        }

        pub fn internal_free_vol() void {
            if (s_disk.bytes != null) {
                std.c.free(s_disk.bytes);
                s_disk.bytes = null;
            }
        }

        pub fn internal_count_cb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            _ = name;
            _ = attr;
            _ = size;
            const p: *u32 = @ptrCast(@alignCast(ctx orelse return));
            p.* += 1;
        }

        pub fn internal_swap_to_inject(h_in: ?*C.ra8_fs_mount_t, reads_left: u32, writes_fail: u8) void {
            const h = h_in.?;
            s_inject.bytes = s_disk.bytes;
            s_inject.block_count = s_disk.block_count;
            s_inject.byte_count = s_disk.byte_count;
            s_inject.reads_left = reads_left;
            s_inject.writes_fail = writes_fail;
            h.backend.read_block = @ptrCast(&internal_inj_read);
            h.backend.write_block = @ptrCast(&internal_inj_write);
            h.backend.get_capacity = @ptrCast(&internal_inj_capacity);
            h.backend.ctx = &s_inject;
        }

        pub fn internal_swap_to_wcount(h_in: ?*C.ra8_fs_mount_t, writes_left: u32) void {
            const h = h_in.?;
            s_wcount.bytes = s_disk.bytes;
            s_wcount.block_count = s_disk.block_count;
            s_wcount.byte_count = s_disk.byte_count;
            s_wcount.writes_left = writes_left;
            h.backend.read_block = @ptrCast(&internal_wco_read);
            h.backend.write_block = @ptrCast(&internal_wco_write);
            h.backend.get_capacity = @ptrCast(&internal_wco_capacity);
            h.backend.ctx = &s_wcount;
        }

        pub fn internal_create_empty_files(h_in: ?*C.ra8_fs_mount_t, dir_path: [*:0]const u8, count: u32) void {
            const h = h_in.?;
            const dp = std.mem.span(dir_path);
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                var buf: [32]u8 = undefined;
                const name = if (std.mem.eql(u8, dp, "/"))
                    std.fmt.bufPrint(buf[0 .. buf.len - 1], "/F{d:0>2}.TXT", .{i}) catch unreachable
                else
                    std.fmt.bufPrint(buf[0 .. buf.len - 1], "{s}/G{d:0>2}.TXT", .{ dp, i }) catch unreachable;
                buf[name.len] = 0;
                const name_ptr: [*:0]const u8 = @ptrCast(&buf);
                var f: ?*C.ra8_fs_file_t = null;
                if (C.ra8_fs_open(h, name_ptr, C.k_ra8_fs_mode_write, &f) != C.k_ra8_ok) @panic("create open failed");
                if (C.ra8_fs_close(f) != C.k_ra8_ok) @panic("create close failed");
            }
        }

        pub fn internal_unlink_empty_files(h_in: ?*C.ra8_fs_mount_t, dir_path: [*:0]const u8, count: u32) void {
            const h = h_in.?;
            const dp = std.mem.span(dir_path);
            var i: u32 = 0;
            while (i < count) : (i += 1) {
                var buf: [32]u8 = undefined;
                const name = if (std.mem.eql(u8, dp, "/"))
                    std.fmt.bufPrint(buf[0 .. buf.len - 1], "/F{d:0>2}.TXT", .{i}) catch unreachable
                else
                    std.fmt.bufPrint(buf[0 .. buf.len - 1], "{s}/G{d:0>2}.TXT", .{ dp, i }) catch unreachable;
                buf[name.len] = 0;
                const name_ptr: [*:0]const u8 = @ptrCast(&buf);
                if (C.ra8_fs_unlink(h, name_ptr) != C.k_ra8_ok) @panic("unlink failed");
            }
        }
    };
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! RAM-backed block device and helpers shared by the formatter tests.

const std = @import("std");

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_fmt_fill_unformatted: u8 = 0xA5;

        pub const k_fs_pattern_stride: u8 = 31;
        pub const k_fs_spc_max: u8 = 128;
        pub const k_fs_pattern_bias: u8 = 7;

        pub const k_fs_block_size_unsupported: u16 = 8192;

        pub const k_fmt_block_size: u32 = 512;
        pub const k_fmt_blocks_fat12: u32 = 1024;
        pub const k_fmt_blocks_fat16: u32 = 8192;
        pub const k_fmt_blocks_fat32: u32 = 73728;
        pub const k_fmt_blocks_tiny: u32 = 64;
        pub const k_fmt_payload_bytes: u32 = 1300;
        pub const k_fmt_blocks_exfat: u32 = 131072;

        pub const k_exfat_de_spc_off: u32 = 109;
        pub const k_exfat_blk_64m: u32 = 131072;
        pub const k_exfat_blk_1g: u32 = 2097152;
        pub const k_exfat_blk_64g: u32 = 134217728;
        pub const k_exfat_blk_512g: u32 = 1073741824;
        pub const k_exfat_spc_64m: u32 = 3;
        pub const k_exfat_spc_1g: u32 = 6;
        pub const k_exfat_spc_64g: u32 = 8;
        pub const k_exfat_spc_512g: u32 = 9;

        pub const k_exfat_test_part_lba: u32 = 2048;

        pub const mem_disk_t = extern struct {
            bytes: [*c]u8 = null,
            block_count: u32 = 0,
        };

        pub const list_ctx_t = extern struct {
            count: u32 = 0,
            last: [C.k_ra8_fs_short_name_len]u8 = @splat(0),
        };

        pub var s_disk: mem_disk_t = .{};

        pub fn internal_mem_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            const d: *mem_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_fmt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_fmt_block_size;
            @memcpy((buf orelse return C.k_ra8_err_null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_mem_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            const d: *mem_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, count) * k_fmt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_fmt_block_size;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.k_ra8_err_null_ptr)[0..n]);
            return C.k_ra8_ok;
        }

        pub fn internal_mem_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const d: *mem_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = k_fmt_block_size;
            return C.k_ra8_ok;
        }

        pub const s_backend: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_mem_read),
            .write_block = @ptrCast(&internal_mem_write),
            .get_capacity = @ptrCast(&internal_mem_capacity),
            .ctx = &s_disk,
        };

        pub var s_sink_boot: [k_fmt_block_size]u8 = @splat(0);
        pub var s_sink_vbr: [k_fmt_block_size]u8 = @splat(0);
        pub var s_sink_blocks: u32 = 0;

        pub fn internal_sink_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            _ = ctx;
            _ = lba;
            const n: usize = @as(usize, count) * k_fmt_block_size;
            @memset((buf orelse return C.k_ra8_err_null_ptr)[0..n], 0);
            return C.k_ra8_ok;
        }

        pub fn internal_sink_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            _ = ctx;
            const b = buf orelse return C.k_ra8_err_null_ptr;
            if (lba == 0 and count >= 1) {
                @memcpy(&s_sink_boot, b[0..k_fmt_block_size]);
            }
            if (lba == k_exfat_test_part_lba and count >= 1) {
                @memcpy(&s_sink_vbr, b[0..k_fmt_block_size]);
            }
            return C.k_ra8_ok;
        }

        pub fn internal_sink_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            _ = ctx;
            block_count.?.* = s_sink_blocks;
            block_size.?.* = k_fmt_block_size;
            return C.k_ra8_ok;
        }

        pub const s_sink_backend: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_sink_read),
            .write_block = @ptrCast(&internal_sink_write),
            .get_capacity = @ptrCast(&internal_sink_capacity),
            .ctx = null,
        };

        pub const erase_mode_t = u8;
        pub const k_erase_mode_zero: erase_mode_t = 0;
        pub const k_erase_mode_unsupported: erase_mode_t = 1;
        pub const k_erase_mode_error: erase_mode_t = 2;

        pub var s_erase_mode: erase_mode_t = k_erase_mode_zero;
        pub var s_erase_calls: u32 = 0;

        pub fn internal_mem_erase(ctx: ?*anyopaque, lba: u64, count: u64) callconv(.c) C.ra8_err_t {
            const d: *mem_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            s_erase_calls += 1;
            if (s_erase_mode == k_erase_mode_unsupported) return C.k_ra8_err_not_supported;
            if (s_erase_mode == k_erase_mode_error) return C.k_ra8_err_out_of_range;
            if (lba + count > d.block_count) return C.k_ra8_err_out_of_range;
            const n: usize = @as(usize, @intCast(count)) * k_fmt_block_size;
            const off: usize = @as(usize, @intCast(lba)) * k_fmt_block_size;
            @memset(d.bytes[off..][0..n], 0);
            return C.k_ra8_ok;
        }

        pub const s_backend_erase: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_mem_read),
            .write_block = @ptrCast(&internal_mem_write),
            .get_capacity = @ptrCast(&internal_mem_capacity),
            .erase_blocks = @ptrCast(&internal_mem_erase),
            .ctx = &s_disk,
        };

        pub var s_fault_read_at: u32 = 0;
        pub var s_fault_read_seen: u32 = 0;
        pub var s_fault_write_all: bool = false;
        pub var s_fault_read_lba: u64 = 0;
        pub var s_fault_lba_skip: u32 = 0;
        pub var s_fault_lba_armed: bool = false;

        pub fn internal_fault_reset() void {
            s_fault_read_at = 0;
            s_fault_read_seen = 0;
            s_fault_write_all = false;
            s_fault_read_lba = 0;
            s_fault_lba_skip = 0;
            s_fault_lba_armed = false;
        }

        pub fn internal_fault_read_lba(lba: u64, skip: u32) void {
            s_fault_read_lba = lba;
            s_fault_lba_skip = skip;
            s_fault_lba_armed = true;
        }

        pub fn internal_fault_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            if (s_fault_lba_armed and lba == s_fault_read_lba) {
                if (s_fault_lba_skip == 0) {
                    s_fault_lba_armed = false;
                    return C.k_ra8_err_hw_error;
                }
                s_fault_lba_skip -= 1;
            }
            s_fault_read_seen += 1;
            if (s_fault_read_at != 0 and s_fault_read_seen >= s_fault_read_at) {
                return C.k_ra8_err_hw_error;
            }
            return internal_mem_read(ctx, lba, count, buf);
        }

        pub fn internal_fault_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            if (s_fault_write_all) return C.k_ra8_err_hw_error;
            return internal_mem_write(ctx, lba, count, buf);
        }

        pub const s_fault_backend: C.ra8_fs_backend_t = .{
            .read_block = @ptrCast(&internal_fault_read),
            .write_block = @ptrCast(&internal_fault_write),
            .get_capacity = @ptrCast(&internal_mem_capacity),
            .ctx = &s_disk,
        };

        pub fn internal_free_volume() void {
            if (s_disk.bytes != null) {
                std.c.free(s_disk.bytes);
                s_disk.bytes = null;
            }
        }

        pub fn internal_alloc_garbage_card(blocks: u32) void {
            internal_free_volume();
            const total: usize = @as(usize, blocks) * k_fmt_block_size;
            const raw = std.c.malloc(total) orelse @panic("malloc failed");
            s_disk.bytes = @ptrCast(raw);
            s_disk.block_count = blocks;
            @memset(s_disk.bytes[0..total], k_fmt_fill_unformatted);
        }

        pub fn internal_count_cb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
            _ = attr;
            _ = size;
            const lc: *list_ctx_t = @ptrCast(@alignCast(ctx orelse return));
            lc.count += 1;
            const src = std.mem.span(name orelse return);
            const copy_len = @min(src.len, lc.last.len - 1);
            @memcpy(lc.last[0..copy_len], src[0..copy_len]);
            lc.last[copy_len] = 0;
        }
    };
}

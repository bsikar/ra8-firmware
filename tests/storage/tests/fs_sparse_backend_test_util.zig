// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Sparse (windowed) fake block device for huge-media `ra8_fs` tests.

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_sp_slots: u32 = 8192;
        pub const k_sp_sector_max: u32 = 4096;
        pub const k_sp_probe_max: u32 = 8192;

        pub const sparse_disk_t = extern struct {
            block_count: u64 = 0,
            bps: u32 = 0,
            stored: u32 = 0,
            max_written: u64 = 0,
            max_read: u64 = 0,
            lba: [k_sp_slots]u64 = @splat(0),
            used: [k_sp_slots]u8 = @splat(0),
            data: [k_sp_slots][k_sp_sector_max]u8 = @splat(@splat(0)),
        };

        pub const sparse_window_t = extern struct {
            disk: ?*sparse_disk_t = null,
            base: u64 = 0,
            count: u64 = 0,
        };

        pub fn internal_sp_slot(d: *const sparse_disk_t, lba: u64, out_found: *u8) u32 {
            var i: u32 = @intCast(lba % k_sp_slots);
            var probe: u32 = 0;
            while (probe < k_sp_probe_max) : (probe += 1) {
                if (d.used[i] == 0) {
                    out_found.* = 0;
                    return i;
                }
                if (d.lba[i] == lba) {
                    out_found.* = 1;
                    return i;
                }
                i = (i + 1) % k_sp_slots;
            }
            out_found.* = 0;
            return k_sp_slots;
        }

        pub fn internal_sp_all_zero(buf: [*]const u8, n: u32) u8 {
            var i: u32 = 0;
            while (i < n) : (i += 1) {
                if (buf[i] != 0) return 0;
            }
            return 1;
        }

        pub fn internal_sp_init(d: *sparse_disk_t, blocks: u64, bps: u32) void {
            d.* = .{};
            d.block_count = blocks;
            d.bps = bps;
        }

        pub fn internal_sp_peek(d: *sparse_disk_t, lba: u64, out: [*]u8) void {
            var found: u8 = 0;
            const i = internal_sp_slot(d, lba, &found);
            if (found != 0) {
                @memcpy(out[0..d.bps], d.data[i][0..d.bps]);
            } else {
                @memset(out[0..d.bps], 0);
            }
        }

        pub fn internal_sp_poke(d: *sparse_disk_t, lba: u64, src: [*]const u8) void {
            var found: u8 = 0;
            const i = internal_sp_slot(d, lba, &found);
            if (i >= k_sp_slots) return;
            if (found == 0) {
                if (internal_sp_all_zero(src, d.bps) != 0) return;
                d.used[i] = 1;
                d.lba[i] = lba;
                d.stored += 1;
            }
            @memcpy(d.data[i][0..d.bps], src[0..d.bps]);
        }

        pub fn internal_sp_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            const d: *sparse_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba >= d.block_count or count > (d.block_count - lba)) return C.k_ra8_err_out_of_range;
            const b = buf orelse return C.k_ra8_err_null_ptr;
            var k: u32 = 0;
            while (k < count) : (k += 1) {
                internal_sp_peek(d, lba + k, b + (@as(usize, k) * d.bps));
            }
            if (count != 0 and (lba + count - 1) > d.max_read) {
                d.max_read = lba + count - 1;
            }
            return C.k_ra8_ok;
        }

        pub fn internal_sp_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            const d: *sparse_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba >= d.block_count or count > (d.block_count - lba)) return C.k_ra8_err_out_of_range;
            const b = buf orelse return C.k_ra8_err_null_ptr;
            var k: u32 = 0;
            while (k < count) : (k += 1) {
                internal_sp_poke(d, lba + k, b + (@as(usize, k) * d.bps));
            }
            if (count != 0 and (lba + count - 1) > d.max_written) {
                d.max_written = lba + count - 1;
            }
            return C.k_ra8_ok;
        }

        pub fn internal_sp_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const d: *const sparse_disk_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = d.bps;
            return C.k_ra8_ok;
        }

        pub fn internal_sp_backend(d: *sparse_disk_t) C.ra8_fs_backend_t {
            return .{
                .read_block = @ptrCast(&internal_sp_read),
                .write_block = @ptrCast(&internal_sp_write),
                .get_capacity = @ptrCast(&internal_sp_capacity),
                .erase_blocks = null,
                .ctx = d,
            };
        }

        pub fn internal_spw_read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.ra8_err_t {
            const w: *sparse_window_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba >= w.count or count > (w.count - lba)) return C.k_ra8_err_out_of_range;
            return internal_sp_read(w.disk, w.base + lba, count, buf);
        }

        pub fn internal_spw_write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.ra8_err_t {
            const w: *sparse_window_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba >= w.count or count > (w.count - lba)) return C.k_ra8_err_out_of_range;
            return internal_sp_write(w.disk, w.base + lba, count, buf);
        }

        pub fn internal_spw_capacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.ra8_err_t {
            const w: *const sparse_window_t = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = w.count;
            block_size.?.* = w.disk.?.bps;
            return C.k_ra8_ok;
        }

        pub fn internal_spw_backend(w: *sparse_window_t) C.ra8_fs_backend_t {
            return .{
                .read_block = @ptrCast(&internal_spw_read),
                .write_block = @ptrCast(&internal_spw_write),
                .get_capacity = @ptrCast(&internal_spw_capacity),
                .erase_blocks = null,
                .ctx = w,
            };
        }
    };
}

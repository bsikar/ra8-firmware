// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Sparse (windowed) fake block device for huge-media `fw_fs` tests.

pub fn forC(comptime C: type) type {
    return struct {
        pub const sp_slots: u32 = 8192;
        pub const sp_sector_max: u32 = 4096;
        pub const sp_probe_max: u32 = 8192;

        pub const SparseDisk = extern struct {
            block_count: u64 = 0,
            bps: u32 = 0,
            stored: u32 = 0,
            max_written: u64 = 0,
            max_read: u64 = 0,
            lba: [sp_slots]u64 = @splat(0),
            used: [sp_slots]u8 = @splat(0),
            data: [sp_slots][sp_sector_max]u8 = @splat(@splat(0)),
        };

        pub const SparseWindow = extern struct {
            disk: ?*SparseDisk = null,
            base: u64 = 0,
            count: u64 = 0,
        };

        pub fn spSlot(d: *const SparseDisk, lba: u64, out_found: *u8) u32 {
            var i: u32 = @intCast(lba % sp_slots);
            var probe: u32 = 0;
            while (probe < sp_probe_max) : (probe += 1) {
                if (d.used[i] == 0) {
                    out_found.* = 0;
                    return i;
                }
                if (d.lba[i] == lba) {
                    out_found.* = 1;
                    return i;
                }
                i = (i + 1) % sp_slots;
            }
            out_found.* = 0;
            return sp_slots;
        }

        pub fn spAllZero(buf: [*]const u8, n: u32) u8 {
            var i: u32 = 0;
            while (i < n) : (i += 1) {
                if (buf[i] != 0) return 0;
            }
            return 1;
        }

        pub fn spInit(d: *SparseDisk, blocks: u64, bps: u32) void {
            d.* = .{};
            d.block_count = blocks;
            d.bps = bps;
        }

        pub fn spPeek(d: *SparseDisk, lba: u64, out: [*]u8) void {
            var found: u8 = 0;
            const i = spSlot(d, lba, &found);
            if (found != 0) {
                @memcpy(out[0..d.bps], d.data[i][0..d.bps]);
            } else {
                @memset(out[0..d.bps], 0);
            }
        }

        pub fn spPoke(d: *SparseDisk, lba: u64, src: [*]const u8) void {
            var found: u8 = 0;
            const i = spSlot(d, lba, &found);
            if (i >= sp_slots) return;
            if (found == 0) {
                if (spAllZero(src, d.bps) != 0) return;
                d.used[i] = 1;
                d.lba[i] = lba;
                d.stored += 1;
            }
            @memcpy(d.data[i][0..d.bps], src[0..d.bps]);
        }

        pub fn spRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            const d: *SparseDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba >= d.block_count or count > (d.block_count - lba)) return C.k_ra8_err_out_of_range;
            const b = buf orelse return C.k_ra8_err_null_ptr;
            var k: u32 = 0;
            while (k < count) : (k += 1) {
                spPeek(d, lba + k, b + (@as(usize, k) * d.bps));
            }
            if (count != 0 and (lba + count - 1) > d.max_read) {
                d.max_read = lba + count - 1;
            }
            return C.k_ra8_ok;
        }

        pub fn spWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            const d: *SparseDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba >= d.block_count or count > (d.block_count - lba)) return C.k_ra8_err_out_of_range;
            const b = buf orelse return C.k_ra8_err_null_ptr;
            var k: u32 = 0;
            while (k < count) : (k += 1) {
                spPoke(d, lba + k, b + (@as(usize, k) * d.bps));
            }
            if (count != 0 and (lba + count - 1) > d.max_written) {
                d.max_written = lba + count - 1;
            }
            return C.k_ra8_ok;
        }

        pub fn spCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            const d: *const SparseDisk = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = d.block_count;
            block_size.?.* = d.bps;
            return C.k_ra8_ok;
        }

        pub fn spBackend(d: *SparseDisk) C.Ra8FsBackend {
            return .{
                .read_block = @ptrCast(&spRead),
                .write_block = @ptrCast(&spWrite),
                .get_capacity = @ptrCast(&spCapacity),
                .erase_blocks = null,
                .ctx = d,
            };
        }

        pub fn spwRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) C.Ra8Err {
            const w: *SparseWindow = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba >= w.count or count > (w.count - lba)) return C.k_ra8_err_out_of_range;
            return spRead(w.disk, w.base + lba, count, buf);
        }

        pub fn spwWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) C.Ra8Err {
            const w: *SparseWindow = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            if (lba >= w.count or count > (w.count - lba)) return C.k_ra8_err_out_of_range;
            return spWrite(w.disk, w.base + lba, count, buf);
        }

        pub fn spwCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) C.Ra8Err {
            const w: *const SparseWindow = @ptrCast(@alignCast(ctx orelse return C.k_ra8_err_invalid_arg));
            block_count.?.* = w.count;
            block_size.?.* = w.disk.?.bps;
            return C.k_ra8_ok;
        }

        pub fn spwBackend(w: *SparseWindow) C.Ra8FsBackend {
            return .{
                .read_block = @ptrCast(&spwRead),
                .write_block = @ptrCast(&spwWrite),
                .get_capacity = @ptrCast(&spwCapacity),
                .erase_blocks = null,
                .ctx = w,
            };
        }
    };
}

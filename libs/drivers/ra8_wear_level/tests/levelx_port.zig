//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig unit tests for `port/levelx` (`lx_fs_backend`).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");
const backend = @import("lx_fs_backend");
const lx_types = backend.lx_types;

var stub_read_rc: lx_types.UINT = lx_types.lx_success;
var stub_write_rc: lx_types.UINT = lx_types.lx_success;
var stub_sector_data: [512]u8 = @splat(0);

fn stubSectorRead(
    _: ?*lx_types.LX_NOR_FLASH,
    _: lx_types.ULONG,
    buffer: [*]lx_types.ULONG,
) lx_types.UINT {
    if (stub_read_rc == lx_types.lx_success) {
        const dst: [*]u8 = @ptrCast(buffer);
        @memcpy(dst[0..512], &stub_sector_data);
    }
    return stub_read_rc;
}

fn stubSectorWrite(
    _: ?*lx_types.LX_NOR_FLASH,
    _: lx_types.ULONG,
    buffer: [*]lx_types.ULONG,
) lx_types.UINT {
    if (stub_write_rc == lx_types.lx_success) {
        const src: [*]const u8 = @ptrCast(buffer);
        @memcpy(&stub_sector_data, src[0..512]);
    }
    return stub_write_rc;
}

test "lx_fs_backend_bind validates pointers and geometry" {
    backend.setSectorHooks(.{ .read = stubSectorRead, .write = stubSectorWrite });
    var flash: lx_types.LX_NOR_FLASH = .{};
    var be: fw_fs.Backend = .{};

    try std.testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, backend.lx_fs_backend_bind(null, &be));
    try std.testing.expectEqual(fw_core.err.k_ra8_err_null_ptr, backend.lx_fs_backend_bind(&flash, null));
    try std.testing.expectEqual(fw_core.err.k_ra8_err_not_initialized, backend.lx_fs_backend_bind(&flash, &be));

    flash.lx_nor_flash_total_blocks = 8;
    flash.lx_nor_flash_physical_sectors_per_block = 7;
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, backend.lx_fs_backend_bind(&flash, &be));
    try std.testing.expect(be.erase_blocks == null);

    var blocks: u64 = 0;
    var blk_size: u32 = 0;
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, be.get_capacity.?(be.ctx, &blocks, &blk_size));
    try std.testing.expectEqual(@as(u64, 48), blocks);
    try std.testing.expectEqual(@as(u32, 512), blk_size);
}

test "lx_fs_backend read/write handles unmapped, valid, and out-of-range sectors" {
    backend.setSectorHooks(.{ .read = stubSectorRead, .write = stubSectorWrite });
    var flash: lx_types.LX_NOR_FLASH = .{};
    flash.lx_nor_flash_total_blocks = 4;
    flash.lx_nor_flash_physical_sectors_per_block = 3;
    var be: fw_fs.Backend = .{};
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, backend.lx_fs_backend_bind(&flash, &be));

    var buf: [512]u8 = @splat(0x11);
    stub_read_rc = lx_types.lx_sector_not_found;
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, be.read_block.?(be.ctx, 0, 1, &buf));
    try std.testing.expectEqual(@as(u8, 0xFF), buf[0]);
    try std.testing.expectEqual(@as(u8, 0xFF), buf[511]);

    var src: [512]u8 = @splat(0xA5);
    stub_write_rc = lx_types.lx_success;
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, be.write_block.?(be.ctx, 1, 1, &src));
    backend.setSectorHooks(.{ .read = stubSectorRead, .write = stubSectorWrite });
    stub_read_rc = lx_types.lx_success;
    try std.testing.expectEqual(fw_core.err.k_ra8_ok, be.read_block.?(be.ctx, 1, 1, &buf));
    try std.testing.expectEqual(@as(u8, 0xA5), buf[0]);

    try std.testing.expectEqual(fw_core.err.k_ra8_err_out_of_range, be.read_block.?(be.ctx, 8, 1, &buf));
    try std.testing.expectEqual(fw_core.err.k_ra8_err_out_of_range, be.write_block.?(be.ctx, 8, 1, &src));
}

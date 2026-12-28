//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RP2350 QMI XIP QSPI Flash HAL adapter implementing the neutral `libs/core/if`
//! `fw_if.blockdev` LBA seam (4 KiB erase sector, 256-byte page program,
//! 512-byte logical blocks) (RA8FW-1829).

const std = @import("std");
const builtin = @import("builtin");
const fw_if_api = @import("fw_if_api");
const fw_if = @import("fw_if");

const core = fw_if_api.err;
const blockdev = fw_if.blockdev;

pub const is_cortex_m33: bool =
    builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

/// RP2350 QMI (QSPI Memory Interface) and XIP flash geometry.
pub const regs = struct {
    pub const xip_base: usize = 0x1000_0000;
    pub const qmi_base: usize = 0x400D_0000;
    pub const qmi_direct_csr: usize = qmi_base + 0x000;
    pub const qmi_direct_tx: usize = qmi_base + 0x004;
    pub const qmi_direct_rx: usize = qmi_base + 0x008;

    pub const direct_csr_en: u32 = 1 << 0;
    pub const direct_csr_busy: u32 = 1 << 1;

    /// Standard QSPI NOR flash commands.
    pub const cmd_write_enable: u8 = 0x06;
    pub const cmd_page_program: u8 = 0x02;
    pub const cmd_sector_erase_4k: u8 = 0x20;
    pub const cmd_read_status_1: u8 = 0x05;
};

pub const logical_block_bytes: u16 = blockdev.block_bytes; // 512 B
pub const erase_sector_bytes: u32 = 4096;
pub const erase_unit_blocks: u32 = erase_sector_bytes / logical_block_bytes; // 8 LBAs
pub const program_page_bytes: u32 = 256;

/// Caller-owned RP2350 flash block device.
///
/// Backed by either an XIP flash partition (read-only XIP reads + QMI direct
/// mode erase/program metadata on Cortex-M33) or a caller-provided byte slice
/// (enforcing NOR flash `erase_value == 0xFF` and `must_erase_before_write`
/// semantics for deterministic host testing).
pub const FlashDevice = struct {
    storage: ?[]u8 = null,
    xip_offset: usize = 0,
    block_count: u32 = 0,
    read_only: bool = false,
    erase_ops: u32 = 0,
    program_ops: u32 = 0,
    sync_ops: u32 = 0,

    /// Initialize an in-memory simulated NOR flash partition (erased to `0xFF`).
    pub fn initMemory(buf: []u8) error{UnalignedCapacity}!FlashDevice {
        if (buf.len == 0 or (buf.len % erase_sector_bytes) != 0) {
            return error.UnalignedCapacity;
        }
        @memset(buf, blockdev.erase_value_ones);
        return .{
            .storage = buf,
            .block_count = @intCast(buf.len / logical_block_bytes),
            .read_only = false,
        };
    }

    /// Initialize a target XIP flash partition descriptor (`xip_offset` from
    /// `0x1000_0000`, `size_bytes` a multiple of 4 KiB).
    pub fn initXipPartition(xip_offset: usize, size_bytes: u32, read_only: bool) error{UnalignedCapacity}!FlashDevice {
        if (size_bytes == 0 or (size_bytes % erase_sector_bytes) != 0) {
            return error.UnalignedCapacity;
        }
        return .{
            .storage = null,
            .xip_offset = xip_offset,
            .block_count = size_bytes / logical_block_bytes,
            .read_only = read_only,
        };
    }

    pub fn asBlockdev(self: *FlashDevice) blockdev.Device {
        return .{ .iface = &vtable, .ctx = self };
    }

    pub fn caps(self: *const FlashDevice) blockdev.Caps {
        return .{
            .block_count = self.block_count,
            .erase_unit_blocks = erase_unit_blocks,
            .program_size_bytes = program_page_bytes,
            .logical_block_bytes = logical_block_bytes,
            .erase_value = blockdev.erase_value_ones,
            .must_erase_before_write = true,
            .read_only = self.read_only,
        };
    }

    fn rangeValid(self: *const FlashDevice, lba: u32, count: u32) bool {
        if (count == 0) return true;
        return @as(u64, lba) + @as(u64, count) <= @as(u64, self.block_count);
    }

    pub fn readBlocks(self: *const FlashDevice, lba: u32, count: u32, dst: []u8) u16 {
        if (!self.rangeValid(lba, count)) return core.err_out_of_range;
        const byte_off: usize = @as(usize, lba) * logical_block_bytes;
        const byte_len: usize = @as(usize, count) * logical_block_bytes;

        if (self.storage) |buf| {
            @memcpy(dst[0..byte_len], buf[byte_off .. byte_off + byte_len]);
            return blockdev.err_ok;
        }
        if (comptime is_cortex_m33) {
            const xip_src: [*]const u8 = @ptrFromInt(regs.xip_base + self.xip_offset + byte_off);
            @memcpy(dst[0..byte_len], xip_src[0..byte_len]);
            return blockdev.err_ok;
        }
        return blockdev.err_not_supported;
    }

    pub fn eraseBlocks(self: *FlashDevice, lba: u32, count: u32) u16 {
        if (self.read_only) return core.err_access_denied;
        if (!self.rangeValid(lba, count)) return core.err_out_of_range;
        if ((lba % erase_unit_blocks) != 0 or (count % erase_unit_blocks) != 0) {
            return core.err_invalid_arg;
        }
        if (self.storage) |buf| {
            const byte_off: usize = @as(usize, lba) * logical_block_bytes;
            const byte_len: usize = @as(usize, count) * logical_block_bytes;
            @memset(buf[byte_off .. byte_off + byte_len], blockdev.erase_value_ones);
            self.erase_ops += count / erase_unit_blocks;
            return blockdev.err_ok;
        }
        return blockdev.err_not_supported;
    }

    pub fn writeBlocks(self: *FlashDevice, lba: u32, count: u32, src: []const u8) u16 {
        if (self.read_only) return core.err_access_denied;
        if (!self.rangeValid(lba, count)) return core.err_out_of_range;

        if (self.storage) |buf| {
            const byte_off: usize = @as(usize, lba) * logical_block_bytes;
            const byte_len: usize = @as(usize, count) * logical_block_bytes;
            // Enforce NOR flash semantics: cannot flip 0 -> 1 without erase.
            for (0..byte_len) |i| {
                const cur = buf[byte_off + i];
                const want = src[i];
                if ((cur & want) != want) return core.err_invalid_state;
            }
            for (0..byte_len) |i| {
                buf[byte_off + i] &= src[i];
            }
            self.program_ops += count;
            return blockdev.err_ok;
        }
        return blockdev.err_not_supported;
    }
};

fn ifaceRead(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]u8) callconv(.c) u16 {
    const dev: *const FlashDevice = @ptrCast(@alignCast(ctx orelse return blockdev.err_null_ptr));
    const ptr = buf orelse return blockdev.err_null_ptr;
    const byte_len: usize = @as(usize, count) * logical_block_bytes;
    return dev.readBlocks(lba, count, ptr[0..byte_len]);
}

fn ifaceWrite(ctx: ?*anyopaque, lba: u32, count: u32, buf: ?[*]const u8) callconv(.c) u16 {
    const dev: *FlashDevice = @ptrCast(@alignCast(ctx orelse return blockdev.err_null_ptr));
    const ptr = buf orelse return blockdev.err_null_ptr;
    const byte_len: usize = @as(usize, count) * logical_block_bytes;
    return dev.writeBlocks(lba, count, ptr[0..byte_len]);
}

fn ifaceErase(ctx: ?*anyopaque, lba: u32, count: u32) callconv(.c) u16 {
    const dev: *FlashDevice = @ptrCast(@alignCast(ctx orelse return blockdev.err_null_ptr));
    return dev.eraseBlocks(lba, count);
}

fn ifaceGetCaps(ctx: ?*const anyopaque, out: ?*blockdev.Caps) callconv(.c) u16 {
    const dev: *const FlashDevice = @ptrCast(@alignCast(ctx orelse return blockdev.err_null_ptr));
    const dst = out orelse return blockdev.err_null_ptr;
    dst.* = dev.caps();
    return blockdev.err_ok;
}

fn ifaceSync(ctx: ?*anyopaque) callconv(.c) u16 {
    const dev: *FlashDevice = @ptrCast(@alignCast(ctx orelse return blockdev.err_null_ptr));
    dev.sync_ops += 1;
    return blockdev.err_ok;
}

pub const vtable: blockdev.Iface = .{
    .read = &ifaceRead,
    .write = &ifaceWrite,
    .erase = &ifaceErase,
    .get_caps = &ifaceGetCaps,
    .sync = &ifaceSync,
};

test "RP2350 Flash adapter enforces NOR erase-before-write and blockdev caps" {
    var backing: [8192]u8 = undefined;
    var flash = try FlashDevice.initMemory(&backing);
    const bd = flash.asBlockdev();

    var caps: blockdev.Caps = .{};
    try std.testing.expectEqual(blockdev.err_ok, blockdev.getCaps(&bd, &caps));
    try std.testing.expectEqual(@as(u32, 16), caps.block_count);
    try std.testing.expectEqual(@as(u32, 8), caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u8, 0xFF), caps.erase_value);
    try std.testing.expect(caps.must_erase_before_write);

    var blk_a: [512]u8 = @splat(0x5A);
    var blk_b: [512]u8 = @splat(0xA5);
    var rd: [512]u8 = @splat(0);

    try std.testing.expectEqual(blockdev.err_ok, blockdev.write(&bd, 0, 1, &blk_a));
    try std.testing.expectEqual(blockdev.err_ok, blockdev.read(&bd, 0, 1, &rd));
    try std.testing.expectEqualSlices(u8, &blk_a, &rd);

    // Writing 0xA5 over 0x5A requires flipping 0 -> 1 and must fail before erase.
    try std.testing.expectEqual(core.err_invalid_state, blockdev.write(&bd, 0, 1, &blk_b));

    // Unaligned erase must fail; aligned 8-block (4 KiB) erase succeeds.
    try std.testing.expectEqual(core.err_invalid_arg, blockdev.erase(&bd, 1, 8));
    try std.testing.expectEqual(blockdev.err_ok, blockdev.erase(&bd, 0, 8));
    try std.testing.expectEqual(blockdev.err_ok, blockdev.write(&bd, 0, 1, &blk_b));
    try std.testing.expectEqual(blockdev.err_ok, blockdev.sync(&bd));
    try std.testing.expectEqual(@as(u32, 1), flash.erase_ops);
    try std.testing.expectEqual(@as(u32, 1), flash.sync_ops);
}

test "inline flash iface callbacks reject null pointers and sync cleanly" {
    var backing: [4096]u8 = undefined;
    var dev = try FlashDevice.initMemory(&backing);
    var buf: [512]u8 = @splat(0);
    var caps_out: blockdev.Caps = undefined;

    try std.testing.expectEqual(blockdev.err_null_ptr, ifaceRead(null, 0, 1, &buf));
    try std.testing.expectEqual(blockdev.err_null_ptr, ifaceRead(&dev, 0, 1, null));
    try std.testing.expectEqual(blockdev.err_null_ptr, ifaceWrite(null, 0, 1, &buf));
    try std.testing.expectEqual(blockdev.err_null_ptr, ifaceWrite(&dev, 0, 1, null));
    try std.testing.expectEqual(blockdev.err_null_ptr, ifaceErase(null, 0, 8));
    try std.testing.expectEqual(blockdev.err_null_ptr, ifaceGetCaps(null, &caps_out));
    try std.testing.expectEqual(blockdev.err_null_ptr, ifaceGetCaps(&dev, null));
    try std.testing.expectEqual(blockdev.err_null_ptr, ifaceSync(null));

    try std.testing.expectEqual(blockdev.err_ok, ifaceGetCaps(&dev, &caps_out));
    try std.testing.expectEqual(@as(u32, 8), caps_out.block_count);
    try std.testing.expectEqual(blockdev.err_ok, ifaceSync(&dev));
    try std.testing.expectEqual(@as(usize, 1), dev.sync_ops);
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-boost tests for ra8_io_blockdev_xspi.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const cov_bd_blocks_per_sector: u32 = 8;
const cov_bd_base_valid: u32 = 0;
const cov_bd_lba_zero: u32 = 0;
const cov_bd_lba_at_end: u32 = 8;
const cov_bd_lba_unaligned: u32 = 1;
const cov_bd_count_too_big: u32 = 9;
const cov_bd_count_two: u32 = 2;
const cov_bd_lba_near_end: u32 = 7;
const cov_bd_count_unaligned: u32 = 1;
const cov_bd_nth_erase_se: u32 = 513;
const cov_bd_nth_first_pp: u32 = 516;

fn prep() void {
    mocks.ra8_fake_mmio_reset();
    mocks.ra8_fake_xspi_flash_install();
}

fn fixtureInitValid(bd: *ra8_io.blockdev.Device, state: *ra8_io.blockdev_xspi.State) !void {
    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(bd, state, 0, cov_bd_base_valid, cov_bd_blocks_per_sector, false),
    );
}

fn fixtureInitReadOnly(bd: *ra8_io.blockdev.Device, state: *ra8_io.blockdev_xspi.State) !void {
    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_io.blockdev_xspi.ra8_io_blockdev_xspi_init(bd, state, 0, cov_bd_base_valid, cov_bd_blocks_per_sector, true),
    );
}

test "xspi_bounds count > block_count" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    var buf: [cov_bd_blocks_per_sector * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        ra8_io.blockdev.ra8_io_blockdev_read(&bd, cov_bd_lba_zero, cov_bd_count_too_big, &buf),
    );
}

test "xspi_bounds lba + count > block_count" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    var buf: [cov_bd_count_two * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        ra8_io.blockdev.ra8_io_blockdev_read(&bd, cov_bd_lba_near_end, cov_bd_count_two, &buf),
    );
}

test "xspi_read_chunked HAL error propagation" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_xspi_init(0, soc.ospi.ra8_xspi_lio_1s1s1s));
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    const reg = soc.ospi.ra8_xspi(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.INTS));
    var buf: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    const e = ra8_io.blockdev.ra8_io_blockdev_read(&bd, cov_bd_lba_zero, 1, &buf);
    try std.testing.expect(e != fw_core.err.ok);
}

test "xspi_write read-only rejection" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitReadOnly(&bd, &state);
    const buf: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.not_supported,
        ra8_io.blockdev.ra8_io_blockdev_write(&bd, cov_bd_lba_zero, 1, &buf),
    );
}

test "xspi_write bounds overflow" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    const buf: [ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        ra8_io.blockdev.ra8_io_blockdev_write(&bd, cov_bd_lba_at_end, 1, &buf),
    );
}

test "xspi_write HAL error propagation via write_one_sector" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_xspi_init(0, soc.ospi.ra8_xspi_lio_1s1s1s));
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    const reg = soc.ospi.ra8_xspi(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.INTS));
    const buf: [cov_bd_blocks_per_sector * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    const e = ra8_io.blockdev.ra8_io_blockdev_write(&bd, cov_bd_lba_zero, cov_bd_blocks_per_sector, &buf);
    try std.testing.expect(e != fw_core.err.ok);
}

test "write_one_sector erase-leg error propagation" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_xspi_init(0, soc.ospi.ra8_xspi_lio_1s1s1s));
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    const reg = soc.ospi.ra8_xspi(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.INTS, cov_bd_nth_erase_se));
    const buf: [cov_bd_blocks_per_sector * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    const e = ra8_io.blockdev.ra8_io_blockdev_write(&bd, cov_bd_lba_zero, cov_bd_blocks_per_sector, &buf);
    try std.testing.expect(e != fw_core.err.ok);
}

test "xspi_program_chunked program-leg error propagation" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_xspi_init(0, soc.ospi.ra8_xspi_lio_1s1s1s));
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    const reg = soc.ospi.ra8_xspi(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.INTS, cov_bd_nth_first_pp));
    const buf: [cov_bd_blocks_per_sector * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    const e = ra8_io.blockdev.ra8_io_blockdev_write(&bd, cov_bd_lba_zero, cov_bd_blocks_per_sector, &buf);
    try std.testing.expect(e != fw_core.err.ok);
}

test "xspi_erase read-only rejection" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitReadOnly(&bd, &state);
    try std.testing.expectEqual(
        fw_core.err.not_supported,
        ra8_io.blockdev.ra8_io_blockdev_erase(&bd, cov_bd_lba_zero, cov_bd_blocks_per_sector),
    );
}

test "xspi_erase lba not sector-aligned" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        ra8_io.blockdev.ra8_io_blockdev_erase(&bd, cov_bd_lba_unaligned, cov_bd_blocks_per_sector),
    );
}

test "xspi_erase count not sector-aligned" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        ra8_io.blockdev.ra8_io_blockdev_erase(&bd, cov_bd_lba_zero, cov_bd_count_unaligned),
    );
}

test "xspi_erase bounds overflow" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        ra8_io.blockdev.ra8_io_blockdev_erase(&bd, cov_bd_lba_at_end, cov_bd_blocks_per_sector),
    );
}

test "xspi_erase HAL erase-sector failure propagation" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_xspi_init(0, soc.ospi.ra8_xspi_lio_1s1s1s));
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);
    const reg = soc.ospi.ra8_xspi(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.INTS));
    const e = ra8_io.blockdev.ra8_io_blockdev_erase(&bd, cov_bd_lba_zero, cov_bd_blocks_per_sector);
    try std.testing.expect(e != fw_core.err.ok);
}

test "xspi_get_caps full body coverage" {
    prep();
    var bd: ra8_io.blockdev.Device = .{};
    var state: ra8_io.blockdev_xspi.State = undefined;
    try fixtureInitValid(&bd, &state);

    var caps: ra8_io.blockdev.Caps = .{};
    try std.testing.expectEqual(fw_core.err.ok, ra8_io.blockdev.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(cov_bd_blocks_per_sector, caps.block_count);
    try std.testing.expectEqual(cov_bd_blocks_per_sector, caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u16, ra8_io.blockdev_sdhi.block_bytes), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u8, ra8_io.blockdev_mram.erase_value_ones), caps.erase_value);
    try std.testing.expect(caps.must_erase_before_write);
    try std.testing.expect(!caps.read_only);
}

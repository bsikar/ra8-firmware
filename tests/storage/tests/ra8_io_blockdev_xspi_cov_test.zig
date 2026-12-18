//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-boost tests for ra8_io_blockdev_xspi.c.

const std = @import("std");
const c = @import("storage_test_compat");

const k_cov_bd_blocks_per_sector: u32 = 8;
const k_cov_bd_base_valid: u32 = 0;
const k_cov_bd_lba_zero: u32 = 0;
const k_cov_bd_lba_at_end: u32 = 8;
const k_cov_bd_lba_unaligned: u32 = 1;
const k_cov_bd_count_too_big: u32 = 9;
const k_cov_bd_count_two: u32 = 2;
const k_cov_bd_lba_near_end: u32 = 7;
const k_cov_bd_count_unaligned: u32 = 1;
const k_cov_bd_nth_erase_se: u32 = 513;
const k_cov_bd_nth_first_pp: u32 = 516;

fn prep() void {
    c.ra8_fake_mmio_reset();
    c.ra8_fake_xspi_flash_install();
}

fn fixtureInitValid(bd: *c.ra8_io_blockdev_t, state: *c.ra8_io_blockdev_xspi_state_t) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_xspi_init(bd, state, 0, k_cov_bd_base_valid, k_cov_bd_blocks_per_sector, false),
    );
}

fn fixtureInitReadOnly(bd: *c.ra8_io_blockdev_t, state: *c.ra8_io_blockdev_xspi_state_t) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_blockdev_xspi_init(bd, state, 0, k_cov_bd_base_valid, k_cov_bd_blocks_per_sector, true),
    );
}

test "xspi_bounds count > block_count" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    var buf: [k_cov_bd_blocks_per_sector * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_io_blockdev_read(&bd, k_cov_bd_lba_zero, k_cov_bd_count_too_big, &buf),
    );
}

test "xspi_bounds lba + count > block_count" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    var buf: [k_cov_bd_count_two * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_io_blockdev_read(&bd, k_cov_bd_lba_near_end, k_cov_bd_count_two, &buf),
    );
}

test "xspi_read_chunked HAL error propagation" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(0, c.k_ra8_xspi_lio_1s1s1s));
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    const reg = c.ra8_xspi(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.INTS));
    var buf: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    const e = c.ra8_io_blockdev_read(&bd, k_cov_bd_lba_zero, 1, &buf);
    try std.testing.expect(e != c.k_ra8_ok);
}

test "xspi_write read-only rejection" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitReadOnly(&bd, &state);
    const buf: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_io_blockdev_write(&bd, k_cov_bd_lba_zero, 1, &buf),
    );
}

test "xspi_write bounds overflow" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    const buf: [c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_io_blockdev_write(&bd, k_cov_bd_lba_at_end, 1, &buf),
    );
}

test "xspi_write HAL error propagation via write_one_sector" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(0, c.k_ra8_xspi_lio_1s1s1s));
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    const reg = c.ra8_xspi(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.INTS));
    const buf: [k_cov_bd_blocks_per_sector * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    const e = c.ra8_io_blockdev_write(&bd, k_cov_bd_lba_zero, k_cov_bd_blocks_per_sector, &buf);
    try std.testing.expect(e != c.k_ra8_ok);
}

test "write_one_sector erase-leg error propagation" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(0, c.k_ra8_xspi_lio_1s1s1s));
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    const reg = c.ra8_xspi(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.*.INTS, k_cov_bd_nth_erase_se));
    const buf: [k_cov_bd_blocks_per_sector * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    const e = c.ra8_io_blockdev_write(&bd, k_cov_bd_lba_zero, k_cov_bd_blocks_per_sector, &buf);
    try std.testing.expect(e != c.k_ra8_ok);
}

test "xspi_program_chunked program-leg error propagation" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(0, c.k_ra8_xspi_lio_1s1s1s));
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    const reg = c.ra8_xspi(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.*.INTS, k_cov_bd_nth_first_pp));
    const buf: [k_cov_bd_blocks_per_sector * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    const e = c.ra8_io_blockdev_write(&bd, k_cov_bd_lba_zero, k_cov_bd_blocks_per_sector, &buf);
    try std.testing.expect(e != c.k_ra8_ok);
}

test "xspi_erase read-only rejection" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitReadOnly(&bd, &state);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_io_blockdev_erase(&bd, k_cov_bd_lba_zero, k_cov_bd_blocks_per_sector),
    );
}

test "xspi_erase lba not sector-aligned" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_io_blockdev_erase(&bd, k_cov_bd_lba_unaligned, k_cov_bd_blocks_per_sector),
    );
}

test "xspi_erase count not sector-aligned" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_io_blockdev_erase(&bd, k_cov_bd_lba_zero, k_cov_bd_count_unaligned),
    );
}

test "xspi_erase bounds overflow" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_io_blockdev_erase(&bd, k_cov_bd_lba_at_end, k_cov_bd_blocks_per_sector),
    );
}

test "xspi_erase HAL erase-sector failure propagation" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(0, c.k_ra8_xspi_lio_1s1s1s));
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);
    const reg = c.ra8_xspi(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.INTS));
    const e = c.ra8_io_blockdev_erase(&bd, k_cov_bd_lba_zero, k_cov_bd_blocks_per_sector);
    try std.testing.expect(e != c.k_ra8_ok);
}

test "xspi_get_caps full body coverage" {
    prep();
    var bd: c.ra8_io_blockdev_t = .{};
    var state: c.ra8_io_blockdev_xspi_state_t = .{};
    try fixtureInitValid(&bd, &state);

    var caps: c.ra8_io_blockdev_caps_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_io_blockdev_get_caps(&bd, &caps));
    try std.testing.expectEqual(k_cov_bd_blocks_per_sector, caps.block_count);
    try std.testing.expectEqual(k_cov_bd_blocks_per_sector, caps.erase_unit_blocks);
    try std.testing.expectEqual(@as(u16, c.k_ra8_io_block_size_bytes), caps.logical_block_bytes);
    try std.testing.expectEqual(@as(u8, c.k_ra8_io_erase_value_ones), caps.erase_value);
    try std.testing.expect(caps.must_erase_before_write);
    try std.testing.expect(!caps.read_only);
}

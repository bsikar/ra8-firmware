//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the xSPI driver (init, direct-command, flash read, status/ID).

const std = @import("std");
const c = @import("c");

const k_xspi_lit_x11: u8 = 0x11;
const k_xspi_lit_x22: u8 = 0x22;
const k_xspi_lit_x33: u8 = 0x33;
const k_xspi_lit_x44: u8 = 0x44;
const k_xspi_lit_x55: u8 = 0x55;

test "ra8_xspi_init instance 0" {
    c.prep_flash();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(c.k_test_xspi_valid_inst0, c.k_ra8_xspi_lio_1s1s1s));

    const reg = c.ra8_xspi(c.k_test_xspi_valid_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0), reg.*.WRAPCFG);
    try std.testing.expectEqual(@as(u32, 0), reg.*.COMCFG);
    try std.testing.expectEqual(@as(u32, c.k_ra8_xspi_lio_1s1s1s), reg.*.LIOCFGCS[1]);
}

test "ra8_xspi_init instance 1" {
    c.prep_flash();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_init(c.k_test_xspi_valid_inst1, c.k_ra8_xspi_lio_1s8s8s));

    const reg = c.ra8_xspi(c.k_test_xspi_valid_inst1);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, c.k_ra8_xspi_lio_1s8s8s), reg.*.LIOCFGCS[1]);
}

test "ra8_xspi_init rejects out-of-range instance" {
    c.prep_flash();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_xspi_init(c.k_test_xspi_bad_instance, c.k_ra8_xspi_lio_1s1s1s));
}

test "ra8_xspi_direct_command rejects NULL buf" {
    c.prep_flash();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_xspi_direct_command(c.k_test_xspi_valid_inst0, null, 4));
}

test "ra8_xspi_direct_command rejects len > 16" {
    c.prep_flash();
    const buf: [32]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_xspi_direct_command(c.k_test_xspi_valid_inst0, &buf, c.k_test_xspi_too_many),
    );
}

test "ra8_xspi_direct_command rejects bad instance" {
    c.prep_flash();
    const buf = [_]u8{ 0x01, 0x02, 0x03, 0x04 };
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_xspi_direct_command(c.k_test_xspi_bad_instance, &buf, 4),
    );
}

test "ra8_xspi_direct_command packs 4-byte-aligned payload" {
    c.prep_flash();
    const buf = [_]u8{ k_xspi_lit_x11, k_xspi_lit_x22, k_xspi_lit_x33, k_xspi_lit_x44 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_direct_command(c.k_test_xspi_valid_inst0, &buf, 4));

    const reg = c.ra8_xspi(c.k_test_xspi_valid_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0x44332211), reg.*.CDBUF[0]);
}

test "ra8_xspi_direct_command flushes trailing partial word" {
    c.prep_flash();
    const buf = [_]u8{ k_xspi_lit_x11, k_xspi_lit_x22, k_xspi_lit_x33, k_xspi_lit_x44, k_xspi_lit_x55 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_direct_command(c.k_test_xspi_valid_inst0, &buf, 5));

    const reg = c.ra8_xspi(c.k_test_xspi_valid_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0x44332211), reg.*.CDBUF[0]);
    try std.testing.expectEqual(@as(u32, 0x55), reg.*.CDBUF[1]);
}

test "ra8_xspi_direct_command accepts len=0" {
    c.prep_flash();
    const buf = [_]u8{0};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_direct_command(c.k_test_xspi_valid_inst0, &buf, 0));
}

test "ra8_xspi_direct_command packs 16-byte payload" {
    c.prep_flash();
    var buf: [16]u8 = undefined;
    for (&buf, 0..) |*b, i| {
        b.* = @intCast(i + 1);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_direct_command(c.k_test_xspi_valid_inst0, &buf, 16));

    const reg = c.ra8_xspi(c.k_test_xspi_valid_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0x04030201), reg.*.CDBUF[0]);
    try std.testing.expectEqual(@as(u32, 0x08070605), reg.*.CDBUF[1]);
    try std.testing.expectEqual(@as(u32, 0x0C0B0A09), reg.*.CDBUF[2]);
    try std.testing.expectEqual(@as(u32, 0x100F0E0D), reg.*.CDBUF[3]);
}

test "ra8_xspi_flash_read rejects NULL buf" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, null, c.k_test_xspi_len_small),
    );
}

test "ra8_xspi_flash_read rejects len=0" {
    c.prep_flash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, &buf, c.k_test_xspi_len_zero),
    );
}

test "ra8_xspi_flash_read rejects len > max" {
    c.prep_flash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, &buf, c.k_test_xspi_len_too_big),
    );
}

test "ra8_xspi_flash_read rejects bad instance" {
    c.prep_flash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_xspi_flash_read(c.k_test_xspi_bad_instance, c.k_test_xspi_flash_addr_start, &buf, c.k_test_xspi_len_small),
    );
}

test "ra8_xspi_flash_read rejects addr past 3-byte space" {
    c.prep_flash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_overflow, &buf, c.k_test_xspi_len_small),
    );
}

test "ra8_xspi_flash_read rejects addr + len past 3-byte space" {
    c.prep_flash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_near_top, &buf, c.k_test_xspi_len_small),
    );
}

test "ra8_xspi_flash_read_status happy" {
    c.prep_flash();
    var status: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_flash_read_status(c.k_test_xspi_valid_inst0, &status));
    try std.testing.expectEqual(@as(u8, c.k_test_xspi_expected_status), status);
}

test "ra8_xspi_flash_read_status rejects NULL out" {
    c.prep_flash();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_xspi_flash_read_status(c.k_test_xspi_valid_inst0, null));
}

test "ra8_xspi_flash_read_status rejects bad instance" {
    c.prep_flash();
    var status: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_xspi_flash_read_status(c.k_test_xspi_bad_instance, &status));
}

test "ra8_xspi_flash_read_id happy" {
    c.prep_flash();
    var id: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_xspi_flash_read_id(c.k_test_xspi_valid_inst0, &id));
    try std.testing.expectEqual(@as(u32, c.k_test_xspi_expected_jedec), id);
}

test "ra8_xspi_flash_read_id rejects NULL out" {
    c.prep_flash();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_xspi_flash_read_id(c.k_test_xspi_valid_inst0, null));
}

test "ra8_xspi_flash_read_id rejects bad instance" {
    c.prep_flash();
    var id: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_xspi_flash_read_id(c.k_test_xspi_bad_instance, &id));
}

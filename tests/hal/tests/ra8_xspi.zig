//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the xSPI driver (init, direct-command, flash read, status/ID).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");
const xspi_util = @import("xspi_test_util.zig");

const xspi_lit_x11: u8 = 0x11;
const xspi_lit_x22: u8 = 0x22;
const xspi_lit_x33: u8 = 0x33;
const xspi_lit_x44: u8 = 0x44;
const xspi_lit_x55: u8 = 0x55;

test "ra8_xspi_init instance 0" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s1s1s));

    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.WRAPCFG);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.COMCFG);
    try std.testing.expectEqual(@as(u32, soc.ospi.ra8_xspi_lio_1s1s1s), reg.?.*.LIOCFGCS[1]);
}

test "ra8_xspi_init instance 1" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_init(xspi_util.test_xspi_valid_inst1, soc.ospi.ra8_xspi_lio_1s8s8s));

    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst1);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, soc.ospi.ra8_xspi_lio_1s8s8s), reg.?.*.LIOCFGCS[1]);
}

test "ra8_xspi_init rejects out-of-range instance" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_xspi_init(xspi_util.test_xspi_bad_instance, soc.ospi.ra8_xspi_lio_1s1s1s));
}

test "ra8_xspi_direct_command rejects NULL buf" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_xspi_direct_command(xspi_util.test_xspi_valid_inst0, null, 4));
}

test "ra8_xspi_direct_command rejects len > 16" {
    xspi_util.prepFlash();
    const buf: [32]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.invalid_size,
        hal.direct.ra8_xspi_direct_command(xspi_util.test_xspi_valid_inst0, &buf, xspi_util.test_xspi_too_many),
    );
}

test "ra8_xspi_direct_command rejects bad instance" {
    xspi_util.prepFlash();
    const buf = [_]u8{ 0x01, 0x02, 0x03, 0x04 };
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        hal.direct.ra8_xspi_direct_command(xspi_util.test_xspi_bad_instance, &buf, 4),
    );
}

test "ra8_xspi_direct_command packs 4-byte-aligned payload" {
    xspi_util.prepFlash();
    const buf = [_]u8{ xspi_lit_x11, xspi_lit_x22, xspi_lit_x33, xspi_lit_x44 };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_direct_command(xspi_util.test_xspi_valid_inst0, &buf, 4));

    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0x44332211), reg.?.*.CDBUF[0]);
}

test "ra8_xspi_direct_command flushes trailing partial word" {
    xspi_util.prepFlash();
    const buf = [_]u8{ xspi_lit_x11, xspi_lit_x22, xspi_lit_x33, xspi_lit_x44, xspi_lit_x55 };
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_direct_command(xspi_util.test_xspi_valid_inst0, &buf, 5));

    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0x44332211), reg.?.*.CDBUF[0]);
    try std.testing.expectEqual(@as(u32, 0x55), reg.?.*.CDBUF[1]);
}

test "ra8_xspi_direct_command accepts len=0" {
    xspi_util.prepFlash();
    const buf = [_]u8{0};
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_direct_command(xspi_util.test_xspi_valid_inst0, &buf, 0));
}

test "ra8_xspi_direct_command packs 16-byte payload" {
    xspi_util.prepFlash();
    var buf: [16]u8 = undefined;
    for (&buf, 0..) |*b, i| {
        b.* = @intCast(i + 1);
    }
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_direct_command(xspi_util.test_xspi_valid_inst0, &buf, 16));

    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0x04030201), reg.?.*.CDBUF[0]);
    try std.testing.expectEqual(@as(u32, 0x08070605), reg.?.*.CDBUF[1]);
    try std.testing.expectEqual(@as(u32, 0x0C0B0A09), reg.?.*.CDBUF[2]);
    try std.testing.expectEqual(@as(u32, 0x100F0E0D), reg.?.*.CDBUF[3]);
}

test "ra8_xspi_flash_read rejects NULL buf" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, null, xspi_util.test_xspi_len_small),
    );
}

test "ra8_xspi_flash_read rejects len=0" {
    xspi_util.prepFlash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, &buf, xspi_util.test_xspi_len_zero),
    );
}

test "ra8_xspi_flash_read rejects len > max" {
    xspi_util.prepFlash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, &buf, xspi_util.test_xspi_len_too_big),
    );
}

test "ra8_xspi_flash_read rejects bad instance" {
    xspi_util.prepFlash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_bad_instance, xspi_util.test_xspi_flash_addr_start, &buf, xspi_util.test_xspi_len_small),
    );
}

test "ra8_xspi_flash_read rejects addr past 3-byte space" {
    xspi_util.prepFlash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_overflow, &buf, xspi_util.test_xspi_len_small),
    );
}

test "ra8_xspi_flash_read rejects addr + len past 3-byte space" {
    xspi_util.prepFlash();
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_near_top, &buf, xspi_util.test_xspi_len_small),
    );
}

test "ra8_xspi_flash_read_status happy" {
    xspi_util.prepFlash();
    var status: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_flash_read_status(xspi_util.test_xspi_valid_inst0, &status));
    try std.testing.expectEqual(@as(u8, xspi_util.test_xspi_expected_status), status);
}

test "ra8_xspi_flash_read_status rejects NULL out" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_xspi_flash_read_status(xspi_util.test_xspi_valid_inst0, null));
}

test "ra8_xspi_flash_read_status rejects bad instance" {
    xspi_util.prepFlash();
    var status: u8 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_xspi_flash_read_status(xspi_util.test_xspi_bad_instance, &status));
}

test "ra8_xspi_flash_read_id happy" {
    xspi_util.prepFlash();
    var id: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_flash_read_id(xspi_util.test_xspi_valid_inst0, &id));
    try std.testing.expectEqual(@as(u32, xspi_util.test_xspi_expected_jedec), id);
}

test "ra8_xspi_flash_read_id rejects NULL out" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_xspi_flash_read_id(xspi_util.test_xspi_valid_inst0, null));
}

test "ra8_xspi_flash_read_id rejects bad instance" {
    xspi_util.prepFlash();
    var id: u32 = 0;
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_xspi_flash_read_id(xspi_util.test_xspi_bad_instance, &id));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the xSPI flash program/erase path and WIP/INTS timeout legs.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const xspi_util = @import("xspi_test_util.zig");

const xspi_program_lit_xff: u8 = 0xFF;
const xspi_program_lit_x60: u8 = 0x60;
const xspi_program_lit_x40: u8 = 0x40;

test "ra8_xspi_flash_program rejects addr past 3-byte space" {
    xspi_util.prepFlash();
    const src: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_overflow, &src, xspi_util.test_xspi_len_small),
    );
}

test "ra8_xspi_flash_program + read round-trip" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_erase_sector(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle),
    );

    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i + 0x10);
    }
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle, &src, xspi_util.test_xspi_len_small),
    );

    var dst: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle, &dst, xspi_util.test_xspi_len_small),
    );
    try std.testing.expectEqualSlices(u8, &src, &dst);
}

test "ra8_xspi_flash_program + read round-trip across a page boundary" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_erase_sector(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start),
    );

    var src: [xspi_util.test_xspi_len_multipage]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @truncate(i & xspi_program_lit_xff);
    }
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle, &src, xspi_util.test_xspi_len_multipage),
    );

    var dst: [xspi_util.test_xspi_len_multipage]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle, &dst, xspi_util.test_xspi_len_multipage),
    );
    try std.testing.expectEqualSlices(u8, &src, &dst);
}

test "ra8_xspi_flash_program rejects NULL data" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, null, xspi_util.test_xspi_len_small),
    );
}

test "ra8_xspi_flash_program rejects len=0" {
    xspi_util.prepFlash();
    const src = [_]u8{0};
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, &src, xspi_util.test_xspi_len_zero),
    );
}

test "ra8_xspi_flash_program rejects len > max" {
    xspi_util.prepFlash();
    const src = [_]u8{0};
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, &src, xspi_util.test_xspi_len_too_big),
    );
}

test "ra8_xspi_flash_program rejects bad instance" {
    xspi_util.prepFlash();
    const src: [4]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_bad_instance, xspi_util.test_xspi_flash_addr_start, &src, xspi_util.test_xspi_len_small),
    );
}

test "ra8_xspi_flash_erase_sector happy" {
    xspi_util.prepFlash();
    var pattern: [16]u8 = undefined;
    for (&pattern, 0..) |*b, i| {
        b.* = @intCast(i);
    }
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_erase_sector(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, &pattern, xspi_util.test_xspi_len_small),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_erase_sector(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start),
    );

    var verify: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, &verify, xspi_util.test_xspi_len_small),
    );
    for (verify) |b| {
        try std.testing.expectEqual(@as(u8, 0xFF), b);
    }
}

test "ra8_xspi_flash_erase_sector rejects bad instance" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_xspi_flash_erase_sector(xspi_util.test_xspi_bad_instance, xspi_util.test_xspi_flash_addr_start),
    );
}

test "ra8_xspi_flash_erase_sector rejects addr past 3-byte space" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_xspi_flash_erase_sector(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_overflow),
    );
}

test "ra8_xspi_flash_program WIP-clear timeout" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_xspi_flash_set_busy_polls(xspi_util.test_xspi_valid_inst0, mocks.ra8_fake_xspi_flash_busy_forever),
    );

    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i);
    }
    try std.testing.expectEqual(
        fw_core.err.timeout,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle, &src, xspi_util.test_xspi_len_small),
    );
}

test "ra8_xspi_flash_program WIP-clear succeeds after N polls" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_xspi_flash_set_busy_polls(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_wip_busy_polls),
    );

    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i + 0x20);
    }
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle, &src, xspi_util.test_xspi_len_small),
    );

    var back: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle, &back, xspi_util.test_xspi_len_small),
    );
    try std.testing.expectEqualSlices(u8, &src, &back);
}

test "ra8_xspi_flash_program clamps a chunk at the page boundary" {
    xspi_util.prepFlash();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_erase_sector(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start),
    );

    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i + xspi_program_lit_x60);
    }
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_pagetail, &src, xspi_util.test_xspi_len_small),
    );

    var back: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_pagetail, &back, xspi_util.test_xspi_len_small),
    );
    try std.testing.expectEqualSlices(u8, &src, &back);
}

test "ra8_xspi_flash_program per-command CMDCMP timeout legs" {
    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i + xspi_program_lit_x40);
    }

    for ([_]u32{ xspi_util.test_xspi_nth_wren, xspi_util.test_xspi_nth_pp_or_se, xspi_util.test_xspi_nth_rdsr }) |nth| {
        xspi_util.prepFlash();
        const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
        try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.INTS, nth));
        try std.testing.expectEqual(
            fw_core.err.hw_timeout,
            hal.direct.ra8_xspi_flash_program(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_middle, &src, xspi_util.test_xspi_len_small),
        );
    }
}

test "ra8_xspi_flash_erase_sector per-command CMDCMP timeout legs" {
    for ([_]u32{ xspi_util.test_xspi_nth_wren, xspi_util.test_xspi_nth_pp_or_se }) |nth| {
        xspi_util.prepFlash();
        const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
        try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.INTS, nth));
        try std.testing.expectEqual(
            fw_core.err.hw_timeout,
            hal.direct.ra8_xspi_flash_erase_sector(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start),
        );
    }
}

test "ra8_xspi flash ops surface a CMDCMP timeout" {
    xspi_util.prepFlash();
    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.INTS));

    var buf: [8]u8 = @splat(0);
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.direct.ra8_xspi_flash_read(xspi_util.test_xspi_valid_inst0, xspi_util.test_xspi_flash_addr_start, &buf, buf.len),
    );

    var status: u8 = 0;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_xspi_flash_read_status(xspi_util.test_xspi_valid_inst0, &status));

    var id: u32 = 0;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_xspi_flash_read_id(xspi_util.test_xspi_valid_inst0, &id));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the xSPI flash program/erase path and WIP/INTS timeout legs.

const std = @import("std");
const c = @import("c");

const k_xspi_program_lit_xff: u8 = 0xFF;
const k_xspi_program_lit_x60: u8 = 0x60;
const k_xspi_program_lit_x40: u8 = 0x40;

test "ra8_xspi_flash_program rejects addr past 3-byte space" {
    c.prep_flash();
    const src: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_overflow, &src, c.k_test_xspi_len_small),
    );
}

test "ra8_xspi_flash_program + read round-trip" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_erase_sector(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle),
    );

    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i + 0x10);
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle, &src, c.k_test_xspi_len_small),
    );

    var dst: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle, &dst, c.k_test_xspi_len_small),
    );
    try std.testing.expectEqualSlices(u8, &src, &dst);
}

test "ra8_xspi_flash_program + read round-trip across a page boundary" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_erase_sector(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start),
    );

    var src: [c.k_test_xspi_len_multipage]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @truncate(i & k_xspi_program_lit_xff);
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle, &src, c.k_test_xspi_len_multipage),
    );

    var dst: [c.k_test_xspi_len_multipage]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle, &dst, c.k_test_xspi_len_multipage),
    );
    try std.testing.expectEqualSlices(u8, &src, &dst);
}

test "ra8_xspi_flash_program rejects NULL data" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, null, c.k_test_xspi_len_small),
    );
}

test "ra8_xspi_flash_program rejects len=0" {
    c.prep_flash();
    const src = [_]u8{0};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, &src, c.k_test_xspi_len_zero),
    );
}

test "ra8_xspi_flash_program rejects len > max" {
    c.prep_flash();
    const src = [_]u8{0};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, &src, c.k_test_xspi_len_too_big),
    );
}

test "ra8_xspi_flash_program rejects bad instance" {
    c.prep_flash();
    const src: [4]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_xspi_flash_program(c.k_test_xspi_bad_instance, c.k_test_xspi_flash_addr_start, &src, c.k_test_xspi_len_small),
    );
}

test "ra8_xspi_flash_erase_sector happy" {
    c.prep_flash();
    var pattern: [16]u8 = undefined;
    for (&pattern, 0..) |*b, i| {
        b.* = @intCast(i);
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_erase_sector(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, &pattern, c.k_test_xspi_len_small),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_erase_sector(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start),
    );

    var verify: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, &verify, c.k_test_xspi_len_small),
    );
    for (verify) |b| {
        try std.testing.expectEqual(@as(u8, 0xFF), b);
    }
}

test "ra8_xspi_flash_erase_sector rejects bad instance" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_xspi_flash_erase_sector(c.k_test_xspi_bad_instance, c.k_test_xspi_flash_addr_start),
    );
}

test "ra8_xspi_flash_erase_sector rejects addr past 3-byte space" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_xspi_flash_erase_sector(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_overflow),
    );
}

test "ra8_xspi_flash_program WIP-clear timeout" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fake_xspi_flash_set_busy_polls(c.k_test_xspi_valid_inst0, c.k_ra8_fake_xspi_flash_busy_forever),
    );

    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i);
    }
    try std.testing.expectEqual(
        c.k_ra8_err_timeout,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle, &src, c.k_test_xspi_len_small),
    );
}

test "ra8_xspi_flash_program WIP-clear succeeds after N polls" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fake_xspi_flash_set_busy_polls(c.k_test_xspi_valid_inst0, c.k_test_xspi_wip_busy_polls),
    );

    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i + 0x20);
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle, &src, c.k_test_xspi_len_small),
    );

    var back: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle, &back, c.k_test_xspi_len_small),
    );
    try std.testing.expectEqualSlices(u8, &src, &back);
}

test "ra8_xspi_flash_program clamps a chunk at the page boundary" {
    c.prep_flash();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_erase_sector(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start),
    );

    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i + k_xspi_program_lit_x60);
    }
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_pagetail, &src, c.k_test_xspi_len_small),
    );

    var back: [16]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_pagetail, &back, c.k_test_xspi_len_small),
    );
    try std.testing.expectEqualSlices(u8, &src, &back);
}

test "ra8_xspi_flash_program per-command CMDCMP timeout legs" {
    var src: [16]u8 = undefined;
    for (&src, 0..) |*b, i| {
        b.* = @intCast(i + k_xspi_program_lit_x40);
    }

    for ([_]u32{ c.k_test_xspi_nth_wren, c.k_test_xspi_nth_pp_or_se, c.k_test_xspi_nth_rdsr }) |nth| {
        c.prep_flash();
        const reg = c.ra8_xspi(c.k_test_xspi_valid_inst0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.*.INTS, nth));
        try std.testing.expectEqual(
            c.k_ra8_err_hw_timeout,
            c.ra8_xspi_flash_program(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_middle, &src, c.k_test_xspi_len_small),
        );
    }
}

test "ra8_xspi_flash_erase_sector per-command CMDCMP timeout legs" {
    for ([_]u32{ c.k_test_xspi_nth_wren, c.k_test_xspi_nth_pp_or_se }) |nth| {
        c.prep_flash();
        const reg = c.ra8_xspi(c.k_test_xspi_valid_inst0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.*.INTS, nth));
        try std.testing.expectEqual(
            c.k_ra8_err_hw_timeout,
            c.ra8_xspi_flash_erase_sector(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start),
        );
    }
}

test "ra8_xspi flash ops surface a CMDCMP timeout" {
    c.prep_flash();
    const reg = c.ra8_xspi(c.k_test_xspi_valid_inst0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.INTS));

    var buf: [8]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_xspi_flash_read(c.k_test_xspi_valid_inst0, c.k_test_xspi_flash_addr_start, &buf, buf.len),
    );

    var status: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_xspi_flash_read_status(c.k_test_xspi_valid_inst0, &status));

    var id: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_xspi_flash_read_id(c.k_test_xspi_valid_inst0, &id));
}

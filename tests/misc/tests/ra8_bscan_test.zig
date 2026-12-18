// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_bscan.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_ra8_bscan_test_idcode_expected: u32 = 0x085DA447;
const k_ra8_bscan_test_bad_mask: u32 = 0xDEADBEEF;
const k_ra8_bscan_test_instr_reserved_2: u8 = 0x2;
const k_ra8_bscan_test_instr_reserved_4: u8 = 0x4;
const k_ra8_bscan_test_instr_reserved_a: u8 = 0xA;

test "bscan init happy" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_deinit();

    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_init());

    var status: hal.bscan.Status = .{
        .initialized = false,
        .last_instruction = soc.bscan.k_ra8_bscan_instr_extest,
        .expected_idcode = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_get_status(&status));
    try std.testing.expect(status.initialized);
    try std.testing.expectEqual(soc.bscan.k_ra8_bscan_instr_bypass, status.last_instruction);
    try std.testing.expectEqual(k_ra8_bscan_test_idcode_expected, status.expected_idcode);
}

test "bscan get_idcode happy" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_deinit();
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_init());

    var idcode: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_get_idcode(&idcode));
    try std.testing.expectEqual(k_ra8_bscan_test_idcode_expected, idcode);
}

test "bscan get_idcode null" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_init();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.bscan.ra8_bscan_get_idcode(null));
}

test "bscan get_idcode not initialized" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_deinit();

    var idcode: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.bscan.ra8_bscan_get_idcode(&idcode));
}

test "bscan get_status null" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.bscan.ra8_bscan_get_status(null));
}

test "bscan set_instruction happy" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_deinit();
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_init());

    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_set_instruction(soc.bscan.k_ra8_bscan_instr_idcode));

    var status: hal.bscan.Status = .{
        .initialized = false,
        .last_instruction = soc.bscan.k_ra8_bscan_instr_bypass,
        .expected_idcode = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_get_status(&status));
    try std.testing.expectEqual(soc.bscan.k_ra8_bscan_instr_idcode, status.last_instruction);
}

test "bscan set_instruction reserved" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_deinit();
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_init());

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.bscan.ra8_bscan_set_instruction(k_ra8_bscan_test_instr_reserved_2),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.bscan.ra8_bscan_set_instruction(k_ra8_bscan_test_instr_reserved_4),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.bscan.ra8_bscan_set_instruction(k_ra8_bscan_test_instr_reserved_a),
    );
}

test "bscan set_instruction not initialized" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_deinit();

    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.bscan.ra8_bscan_set_instruction(soc.bscan.k_ra8_bscan_instr_extest));
}

test "bscan clear_status happy" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_deinit();
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_set_instruction(soc.bscan.k_ra8_bscan_instr_extest));

    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_clear_status(0));

    var status: hal.bscan.Status = .{
        .initialized = false,
        .last_instruction = soc.bscan.k_ra8_bscan_instr_extest,
        .expected_idcode = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_get_status(&status));
    try std.testing.expectEqual(soc.bscan.k_ra8_bscan_instr_bypass, status.last_instruction);
    try std.testing.expect(status.initialized);
}

test "bscan clear_status bad mask" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_init();

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.bscan.ra8_bscan_clear_status(k_ra8_bscan_test_bad_mask));
}

test "bscan clear_status not initialized" {
    c.ra8_fake_mmap_reset();
    _ = hal.bscan.ra8_bscan_deinit();

    try std.testing.expectEqual(c.k_ra8_err_not_initialized, hal.bscan.ra8_bscan_clear_status(0));
}

test "bscan deinit idempotent" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_deinit());
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_deinit());

    var status: hal.bscan.Status = .{
        .initialized = true,
        .last_instruction = soc.bscan.k_ra8_bscan_instr_extest,
        .expected_idcode = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.bscan.ra8_bscan_get_status(&status));
    try std.testing.expect(!status.initialized);
    try std.testing.expectEqual(soc.bscan.k_ra8_bscan_instr_bypass, status.last_instruction);
}

test "bscan idcode constant matches header" {
    try std.testing.expectEqual(k_ra8_bscan_test_idcode_expected, @as(u32, soc.bscan.k_ra8_bscan_jtidr_reset));
}

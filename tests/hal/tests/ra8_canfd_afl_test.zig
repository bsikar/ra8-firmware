//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the CANFD Acceptance-Filter-List config API.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_ra8_canfd_afl_test_channel_0: u8 = 0;
const k_ra8_canfd_afl_test_channel_1: u8 = 1;
const k_ra8_canfd_afl_test_channel_bad: u8 = 2;

const k_afl_std_id: u32 = 0x123;
const k_afl_std_mask: u32 = 0x7FF;
const k_afl_ext_id: u32 = 0x1FABCDEF;
const k_afl_ext_mask: u32 = 0x1FFFFFFF;
const k_afl_std_overflow: u32 = 0x800;
const k_afl_ext_overflow: u32 = 0x20000000;
const k_afl_ide_bit: u32 = 0x80000000;
const k_afl_rtr_bit: u32 = 0x40000000;
const k_afl_compare_bits: u32 = 0xC0000000;
const k_afl_rnc_two: u32 = 0x00020000;
const k_afl_p1_fifo0: u32 = 0x00000001;
const k_afl_p1_fifo1: u32 = 0x00000002;

fn prepAfl() void {
    c.ra8_fake_mmap_reset();
}

test "canfd set_accept_filter programs two rules" {
    prepAfl();

    var rules: [2]c.ra8_canfd_afl_rule_t = .{ .{}, .{} };
    rules[0].id = k_afl_std_id;
    rules[0].mask = k_afl_std_mask;
    rules[0].extended = false;
    rules[0].rtr = false;
    rules[0].target_rx = 0;
    rules[1].id = k_afl_ext_id;
    rules[1].mask = k_afl_ext_mask;
    rules[1].extended = true;
    rules[1].rtr = false;
    rules[1].target_rx = 1;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, &rules, 2),
    );

    const reg = c.ra8_canfd(k_ra8_canfd_afl_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(k_afl_std_id, reg.?.*.CFDGAFL[0].ID);
    try std.testing.expectEqual(k_afl_std_mask | k_afl_compare_bits, reg.?.*.CFDGAFL[0].M);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDGAFL[0].P0);
    try std.testing.expectEqual(k_afl_p1_fifo0, reg.?.*.CFDGAFL[0].P1);
    try std.testing.expectEqual(k_afl_ext_id | k_afl_ide_bit, reg.?.*.CFDGAFL[1].ID);
    try std.testing.expectEqual(k_afl_ext_mask | k_afl_compare_bits, reg.?.*.CFDGAFL[1].M);
    try std.testing.expectEqual(k_afl_p1_fifo1, reg.?.*.CFDGAFL[1].P1);
    try std.testing.expectEqual(k_afl_rnc_two, reg.?.*.CFDGAFLCFG0);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDGAFLECTR);
}

test "canfd set_accept_filter standard rule" {
    prepAfl();

    var rule: c.ra8_canfd_afl_rule_t = .{};
    rule.id = k_afl_std_id;
    rule.mask = k_afl_std_mask;
    rule.extended = false;
    rule.rtr = false;
    rule.target_rx = 0;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, @ptrCast(&rule), 1),
    );

    const reg = c.ra8_canfd(k_ra8_canfd_afl_test_channel_0);
    try std.testing.expect((reg.?.*.CFDGAFL[0].ID & k_afl_ide_bit) == 0);
    try std.testing.expect((reg.?.*.CFDGAFL[0].ID & k_afl_rtr_bit) == 0);
    try std.testing.expect((reg.?.*.CFDGAFL[0].M & k_afl_compare_bits) == k_afl_compare_bits);
}

test "canfd set_accept_filter extended RTR rule" {
    prepAfl();

    var rule: c.ra8_canfd_afl_rule_t = .{};
    rule.id = k_afl_ext_id;
    rule.mask = k_afl_ext_mask;
    rule.extended = true;
    rule.rtr = true;
    rule.target_rx = 1;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_1, @ptrCast(&rule), 1),
    );

    const reg = c.ra8_canfd(k_ra8_canfd_afl_test_channel_1);
    try std.testing.expect((reg.?.*.CFDGAFL[0].ID & k_afl_ide_bit) != 0);
    try std.testing.expect((reg.?.*.CFDGAFL[0].ID & k_afl_rtr_bit) != 0);
    try std.testing.expectEqual(k_afl_ext_id | k_afl_ide_bit | k_afl_rtr_bit, reg.?.*.CFDGAFL[0].ID);
    try std.testing.expectEqual(k_afl_p1_fifo1, reg.?.*.CFDGAFL[0].P1);
}

test "canfd set_accept_filter rejects NULL rules" {
    prepAfl();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, null, 1),
    );
}

test "canfd set_accept_filter rejects bad channel" {
    prepAfl();

    var rule: c.ra8_canfd_afl_rule_t = .{};
    rule.mask = k_afl_std_mask;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_bad, @ptrCast(&rule), 1),
    );
}

test "canfd set_accept_filter rejects zero count" {
    prepAfl();

    const rule: c.ra8_canfd_afl_rule_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, @ptrCast(&rule), 0),
    );
}

test "canfd set_accept_filter rejects count over capacity" {
    prepAfl();

    const rule: c.ra8_canfd_afl_rule_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_set_accept_filter(
            k_ra8_canfd_afl_test_channel_0,
            @ptrCast(&rule),
            c.k_ra8_canfd_afl_rule_capacity + 1,
        ),
    );
}

test "canfd set_accept_filter rejects 11-bit overflow" {
    prepAfl();

    var id_rule: c.ra8_canfd_afl_rule_t = .{};
    id_rule.id = k_afl_std_overflow;
    id_rule.extended = false;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, @ptrCast(&id_rule), 1),
    );

    var mask_rule: c.ra8_canfd_afl_rule_t = .{};
    mask_rule.mask = k_afl_std_overflow;
    mask_rule.extended = false;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, @ptrCast(&mask_rule), 1),
    );
}

test "canfd set_accept_filter rejects 29-bit overflow" {
    prepAfl();

    var id_rule: c.ra8_canfd_afl_rule_t = .{};
    id_rule.id = k_afl_ext_overflow;
    id_rule.extended = true;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, @ptrCast(&id_rule), 1),
    );

    var mask_rule: c.ra8_canfd_afl_rule_t = .{};
    mask_rule.mask = k_afl_ext_overflow;
    mask_rule.extended = true;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, @ptrCast(&mask_rule), 1),
    );
}

test "canfd set_accept_filter rejects bad target_rx" {
    prepAfl();

    var rule: c.ra8_canfd_afl_rule_t = .{};
    rule.id = k_afl_std_id;
    rule.mask = k_afl_std_mask;
    rule.target_rx = c.k_ra8_canfd_rx_fifo_count;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_set_accept_filter(k_ra8_canfd_afl_test_channel_0, @ptrCast(&rule), 1),
    );
}

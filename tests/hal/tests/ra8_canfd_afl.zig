//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the CANFD Acceptance-Filter-List config API.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const ra8_canfd_afl_test_channel_0: u8 = 0;
const ra8_canfd_afl_test_channel_1: u8 = 1;
const ra8_canfd_afl_test_channel_bad: u8 = 2;

const afl_std_id: u32 = 0x123;
const afl_std_mask: u32 = 0x7FF;
const afl_ext_id: u32 = 0x1FABCDEF;
const afl_ext_mask: u32 = 0x1FFFFFFF;
const afl_std_overflow: u32 = 0x800;
const afl_ext_overflow: u32 = 0x20000000;
const afl_ide_bit: u32 = 0x80000000;
const afl_rtr_bit: u32 = 0x40000000;
const afl_compare_bits: u32 = 0xC0000000;
const afl_rnc_two: u32 = 0x00020000;
const afl_p1_fifo0: u32 = 0x00000001;
const afl_p1_fifo1: u32 = 0x00000002;

fn prepAfl() void {
    mocks.ra8_fake_mmap_reset();
}

test "canfd set_accept_filter programs two rules" {
    prepAfl();

    var rules: [2]ht.Ra8CanfdAflRule = .{ .{}, .{} };
    rules[0].id = afl_std_id;
    rules[0].mask = afl_std_mask;
    rules[0].extended = false;
    rules[0].rtr = false;
    rules[0].target_rx = 0;
    rules[1].id = afl_ext_id;
    rules[1].mask = afl_ext_mask;
    rules[1].extended = true;
    rules[1].rtr = false;
    rules[1].target_rx = 1;

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, &rules, 2),
    );

    const reg = soc.canfd.ra8_canfd(ra8_canfd_afl_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(afl_std_id, reg.?.*.CFDGAFL[0].ID);
    try std.testing.expectEqual(afl_std_mask | afl_compare_bits, reg.?.*.CFDGAFL[0].M);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDGAFL[0].P0);
    try std.testing.expectEqual(afl_p1_fifo0, reg.?.*.CFDGAFL[0].P1);
    try std.testing.expectEqual(afl_ext_id | afl_ide_bit, reg.?.*.CFDGAFL[1].ID);
    try std.testing.expectEqual(afl_ext_mask | afl_compare_bits, reg.?.*.CFDGAFL[1].M);
    try std.testing.expectEqual(afl_p1_fifo1, reg.?.*.CFDGAFL[1].P1);
    try std.testing.expectEqual(afl_rnc_two, reg.?.*.CFDGAFLCFG0);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDGAFLECTR);
}

test "canfd set_accept_filter standard rule" {
    prepAfl();

    var rule: ht.Ra8CanfdAflRule = .{};
    rule.id = afl_std_id;
    rule.mask = afl_std_mask;
    rule.extended = false;
    rule.rtr = false;
    rule.target_rx = 0;

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, &rule, 1),
    );

    const reg = soc.canfd.ra8_canfd(ra8_canfd_afl_test_channel_0);
    try std.testing.expect((reg.?.*.CFDGAFL[0].ID & afl_ide_bit) == 0);
    try std.testing.expect((reg.?.*.CFDGAFL[0].ID & afl_rtr_bit) == 0);
    try std.testing.expect((reg.?.*.CFDGAFL[0].M & afl_compare_bits) == afl_compare_bits);
}

test "canfd set_accept_filter extended RTR rule" {
    prepAfl();

    var rule: ht.Ra8CanfdAflRule = .{};
    rule.id = afl_ext_id;
    rule.mask = afl_ext_mask;
    rule.extended = true;
    rule.rtr = true;
    rule.target_rx = 1;

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_1, &rule, 1),
    );

    const reg = soc.canfd.ra8_canfd(ra8_canfd_afl_test_channel_1);
    try std.testing.expect((reg.?.*.CFDGAFL[0].ID & afl_ide_bit) != 0);
    try std.testing.expect((reg.?.*.CFDGAFL[0].ID & afl_rtr_bit) != 0);
    try std.testing.expectEqual(afl_ext_id | afl_ide_bit | afl_rtr_bit, reg.?.*.CFDGAFL[0].ID);
    try std.testing.expectEqual(afl_p1_fifo1, reg.?.*.CFDGAFL[0].P1);
}

test "canfd set_accept_filter rejects NULL rules" {
    prepAfl();

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, null, 1),
    );
}

test "canfd set_accept_filter rejects bad channel" {
    prepAfl();

    var rule: ht.Ra8CanfdAflRule = .{};
    rule.mask = afl_std_mask;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_bad, &rule, 1),
    );
}

test "canfd set_accept_filter rejects zero count" {
    prepAfl();

    const rule: ht.Ra8CanfdAflRule = .{};
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, &rule, 0),
    );
}

test "canfd set_accept_filter rejects count over capacity" {
    prepAfl();

    const rule: ht.Ra8CanfdAflRule = .{};
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_accept_filter(
            ra8_canfd_afl_test_channel_0,
            &rule,
            ht.ra8_canfd_afl_rule_capacity + 1,
        ),
    );
}

test "canfd set_accept_filter rejects 11-bit overflow" {
    prepAfl();

    var id_rule: ht.Ra8CanfdAflRule = .{};
    id_rule.id = afl_std_overflow;
    id_rule.extended = false;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, &id_rule, 1),
    );

    var mask_rule: ht.Ra8CanfdAflRule = .{};
    mask_rule.mask = afl_std_overflow;
    mask_rule.extended = false;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, &mask_rule, 1),
    );
}

test "canfd set_accept_filter rejects 29-bit overflow" {
    prepAfl();

    var id_rule: ht.Ra8CanfdAflRule = .{};
    id_rule.id = afl_ext_overflow;
    id_rule.extended = true;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, &id_rule, 1),
    );

    var mask_rule: ht.Ra8CanfdAflRule = .{};
    mask_rule.mask = afl_ext_overflow;
    mask_rule.extended = true;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, &mask_rule, 1),
    );
}

test "canfd set_accept_filter rejects bad target_rx" {
    prepAfl();

    var rule: ht.Ra8CanfdAflRule = .{};
    rule.id = afl_std_id;
    rule.mask = afl_std_mask;
    rule.target_rx = soc.canfd.ra8_canfd_rx_fifo_count;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_accept_filter(ra8_canfd_afl_test_channel_0, &rule, 1),
    );
}

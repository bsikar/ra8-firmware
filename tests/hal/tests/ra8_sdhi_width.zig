//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SDHI bus-width setter + ACMD6/CMD6 negotiation.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const test_inst_0: u8 = 0;
const test_inst_1: u8 = 1;
const test_inst_bad: u8 = 9;

const test_r1_ack: u32 = @as(u32, soc.sdhi.ra8_sdhi_r1_app_cmd_mask);
const test_r1_no_appcmd: u32 = 0x00000000;
const test_r1_error: u32 = @as(u32, soc.sdhi.ra8_sdhi_r1_app_cmd_mask) | @as(u32, soc.sdhi.ra8_sdhi_r1_illegal_command);
const test_r1_clean: u32 = 0x00000900;
const test_bad_width: u8 = 2;
const test_rca: u16 = 0xB368;
const sdhi_srv_rspend: u32 = 0x00000001;

var srv_inst: u8 = 0;

fn rspendHook() void {
    const reg = soc.sdhi.ra8_sdhi(srv_inst);
    if (reg != null) {
        reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | sdhi_srv_rspend;
    }
}

fn rspendHookArm(inst: u8) void {
    srv_inst = inst;
    mocks.ra8_fake_mmio_set_poll_hook(rspendHook);
}

fn rspendHookDisarm() void {
    mocks.ra8_fake_mmio_set_poll_hook(null);
}

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn seedResponse(inst: u8, r1: u32) void {
    const reg = soc.sdhi.ra8_sdhi(inst);
    reg.?.*.SD_RSP10 = r1;
    reg.?.*.SD_INFO1 = 1;
}

test "sdhi set_bus_width: width validation MC/DC" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_0));
    const reg = soc.sdhi.ra8_sdhi(test_inst_0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_0, ht.ra8_sdhi_bus_width_1bit));
    try std.testing.expectEqual(
        @as(u32, soc.sdhi.ra8_sdhi_option_width_bit),
        reg.?.*.SD_OPTION & @as(u32, soc.sdhi.ra8_sdhi_option_width_mask),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_0, ht.ra8_sdhi_bus_width_4bit));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SD_OPTION & @as(u32, soc.sdhi.ra8_sdhi_option_width_mask));

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_0, ht.ra8_sdhi_bus_width_8bit));
    try std.testing.expectEqual(
        @as(u32, soc.sdhi.ra8_sdhi_option_width8_bit),
        reg.?.*.SD_OPTION & @as(u32, soc.sdhi.ra8_sdhi_option_width_mask),
    );

    const before = reg.?.*.SD_OPTION;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_sdhi_set_bus_width(test_inst_0, @as(ht.Ra8SdhiBusWidth, test_bad_width)),
    );
    try std.testing.expectEqual(before, reg.?.*.SD_OPTION);
}

test "sdhi set_bus_width: RMW preserves timeout fields" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_1));
    const reg = soc.sdhi.ra8_sdhi(test_inst_1);

    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_1bit), reg.?.*.SD_OPTION);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_1, ht.ra8_sdhi_bus_width_4bit));
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_4bit), reg.?.*.SD_OPTION);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_1, ht.ra8_sdhi_bus_width_8bit));
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_8bit), reg.?.*.SD_OPTION);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_1, ht.ra8_sdhi_bus_width_1bit));
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_1bit), reg.?.*.SD_OPTION);
}

test "sdhi set_bus_width: bad instance" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_set_bus_width(test_inst_bad, ht.ra8_sdhi_bus_width_4bit));
}

test "sdhi acmd6: card ACK widens host to 4-bit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_0));
    seedResponse(test_inst_0, test_r1_ack);
    rspendHookArm(test_inst_0);

    const err = hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_0, test_rca);
    rspendHookDisarm();

    try std.testing.expectEqual(fw_core.err.ok, err);
    const reg = soc.sdhi.ra8_sdhi(test_inst_0);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_4bit), reg.?.*.SD_OPTION);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_cmd_set_bus_width), reg.?.*.SD_CMD);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_acmd6_arg_4bit), reg.?.*.SD_ARG);
}

test "sdhi acmd6: missing APP_CMD echo stays 1-bit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_1));
    seedResponse(test_inst_1, test_r1_no_appcmd);
    rspendHookArm(test_inst_1);

    const err = hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_1, test_rca);
    rspendHookDisarm();

    try std.testing.expectEqual(fw_core.err.not_supported, err);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_1bit), soc.sdhi.ra8_sdhi(test_inst_1).?.*.SD_OPTION);
}

test "sdhi acmd6: R1 error bit stays 1-bit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_0));
    seedResponse(test_inst_0, test_r1_error);
    rspendHookArm(test_inst_0);

    const err = hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_0, test_rca);
    rspendHookDisarm();

    try std.testing.expectEqual(fw_core.err.not_supported, err);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_1bit), soc.sdhi.ra8_sdhi(test_inst_0).?.*.SD_OPTION);
}

test "sdhi acmd6: CMD55 timeout propagates" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_0));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_0, test_rca));
}

test "sdhi acmd6: bad instance" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_bad, test_rca));
}

test "sdhi cmd6: eMMC ACK widens host to 8-bit" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_0));
    seedResponse(test_inst_0, test_r1_clean);
    rspendHookArm(test_inst_0);

    const err = hal.direct.ra8_sdhi_set_bus_width_8bit(test_inst_0);
    rspendHookDisarm();

    try std.testing.expectEqual(fw_core.err.ok, err);
    const reg = soc.sdhi.ra8_sdhi(test_inst_0);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_8bit), reg.?.*.SD_OPTION);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_cmd_emmc_switch), reg.?.*.SD_CMD);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_cmd6_arg_8bit), reg.?.*.SD_ARG);
}

test "sdhi cmd6: R1 error bit stays narrow" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_1));
    seedResponse(test_inst_1, test_r1_error);
    rspendHookArm(test_inst_1);

    const err = hal.direct.ra8_sdhi_set_bus_width_8bit(test_inst_1);
    rspendHookDisarm();

    try std.testing.expectEqual(fw_core.err.not_supported, err);
    try std.testing.expectEqual(@as(u32, soc.sdhi.ra8_sdhi_option_bus_1bit), soc.sdhi.ra8_sdhi(test_inst_1).?.*.SD_OPTION);
}

test "sdhi cmd6: CMD6 timeout propagates" {
    prep();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdhi_init(test_inst_0));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sdhi_set_bus_width_8bit(test_inst_0));
}

test "sdhi cmd6: bad instance" {
    prep();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdhi_set_bus_width_8bit(test_inst_bad));
}

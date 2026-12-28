//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SDHI bus-width setter + ACMD6/CMD6 negotiation.

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const test_inst_0: u8 = 0;
const test_inst_1: u8 = 1;
const test_inst_bad: u8 = 9;

const test_r1_ack: u32 = @as(u32, c.k_ra8_sdhi_r1_app_cmd_mask);
const test_r1_no_appcmd: u32 = 0x00000000;
const test_r1_error: u32 = @as(u32, c.k_ra8_sdhi_r1_app_cmd_mask) | @as(u32, c.k_ra8_sdhi_r1_illegal_command);
const test_r1_clean: u32 = 0x00000900;
const test_bad_width: u8 = 2;
const test_rca: u16 = 0xB368;
const sdhi_srv_rspend: u32 = 0x00000001;

var srv_inst: u8 = 0;

fn rspendHook() callconv(.c) void {
    const reg = c.ra8_sdhi(srv_inst);
    if (reg != null) {
        reg.?.*.SD_INFO1 = reg.?.*.SD_INFO1 | sdhi_srv_rspend;
    }
}

fn rspendHookArm(inst: u8) void {
    srv_inst = inst;
    c.ra8_fake_mmio_set_poll_hook(rspendHook);
}

fn rspendHookDisarm() void {
    c.ra8_fake_mmio_set_poll_hook(null);
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
}

fn seedResponse(inst: u8, r1: u32) void {
    const reg = c.ra8_sdhi(inst);
    reg.?.*.SD_RSP10 = r1;
    reg.?.*.SD_INFO1 = 1;
}

test "sdhi set_bus_width: width validation MC/DC" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_0));
    const reg = c.ra8_sdhi(test_inst_0);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_0, c.k_ra8_sdhi_bus_width_1bit));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_sdhi_option_width_bit),
        reg.?.*.SD_OPTION & @as(u32, c.k_ra8_sdhi_option_width_mask),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_0, c.k_ra8_sdhi_bus_width_4bit));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.SD_OPTION & @as(u32, c.k_ra8_sdhi_option_width_mask));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_0, c.k_ra8_sdhi_bus_width_8bit));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_sdhi_option_width8_bit),
        reg.?.*.SD_OPTION & @as(u32, c.k_ra8_sdhi_option_width_mask),
    );

    const before = reg.?.*.SD_OPTION;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.direct.ra8_sdhi_set_bus_width(test_inst_0, @as(c.Ra8SdhiBusWidth, test_bad_width)),
    );
    try std.testing.expectEqual(before, reg.?.*.SD_OPTION);
}

test "sdhi set_bus_width: RMW preserves timeout fields" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_1));
    const reg = c.ra8_sdhi(test_inst_1);

    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_1bit), reg.?.*.SD_OPTION);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_1, c.k_ra8_sdhi_bus_width_4bit));
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_4bit), reg.?.*.SD_OPTION);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_1, c.k_ra8_sdhi_bus_width_8bit));
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_8bit), reg.?.*.SD_OPTION);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_set_bus_width(test_inst_1, c.k_ra8_sdhi_bus_width_1bit));
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_1bit), reg.?.*.SD_OPTION);
}

test "sdhi set_bus_width: bad instance" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_sdhi_set_bus_width(test_inst_bad, c.k_ra8_sdhi_bus_width_4bit));
}

test "sdhi acmd6: card ACK widens host to 4-bit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_0));
    seedResponse(test_inst_0, test_r1_ack);
    rspendHookArm(test_inst_0);

    const err = hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_0, test_rca);
    rspendHookDisarm();

    try std.testing.expectEqual(c.k_ra8_ok, err);
    const reg = c.ra8_sdhi(test_inst_0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_4bit), reg.?.*.SD_OPTION);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_cmd_set_bus_width), reg.?.*.SD_CMD);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_acmd6_arg_4bit), reg.?.*.SD_ARG);
}

test "sdhi acmd6: missing APP_CMD echo stays 1-bit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_1));
    seedResponse(test_inst_1, test_r1_no_appcmd);
    rspendHookArm(test_inst_1);

    const err = hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_1, test_rca);
    rspendHookDisarm();

    try std.testing.expectEqual(c.k_ra8_err_not_supported, err);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_1bit), c.ra8_sdhi(test_inst_1).?.*.SD_OPTION);
}

test "sdhi acmd6: R1 error bit stays 1-bit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_0));
    seedResponse(test_inst_0, test_r1_error);
    rspendHookArm(test_inst_0);

    const err = hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_0, test_rca);
    rspendHookDisarm();

    try std.testing.expectEqual(c.k_ra8_err_not_supported, err);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_1bit), c.ra8_sdhi(test_inst_0).?.*.SD_OPTION);
}

test "sdhi acmd6: CMD55 timeout propagates" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_0));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_0, test_rca));
}

test "sdhi acmd6: bad instance" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_sdhi_set_bus_width_4bit(test_inst_bad, test_rca));
}

test "sdhi cmd6: eMMC ACK widens host to 8-bit" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_0));
    seedResponse(test_inst_0, test_r1_clean);
    rspendHookArm(test_inst_0);

    const err = hal.direct.ra8_sdhi_set_bus_width_8bit(test_inst_0);
    rspendHookDisarm();

    try std.testing.expectEqual(c.k_ra8_ok, err);
    const reg = c.ra8_sdhi(test_inst_0);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_8bit), reg.?.*.SD_OPTION);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_cmd_emmc_switch), reg.?.*.SD_CMD);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_cmd6_arg_8bit), reg.?.*.SD_ARG);
}

test "sdhi cmd6: R1 error bit stays narrow" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_1));
    seedResponse(test_inst_1, test_r1_error);
    rspendHookArm(test_inst_1);

    const err = hal.direct.ra8_sdhi_set_bus_width_8bit(test_inst_1);
    rspendHookDisarm();

    try std.testing.expectEqual(c.k_ra8_err_not_supported, err);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sdhi_option_bus_1bit), c.ra8_sdhi(test_inst_1).?.*.SD_OPTION);
}

test "sdhi cmd6: CMD6 timeout propagates" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sdhi_init(test_inst_0));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_sdhi_set_bus_width_8bit(test_inst_0));
}

test "sdhi cmd6: bad instance" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_sdhi_set_bus_width_8bit(test_inst_bad));
}

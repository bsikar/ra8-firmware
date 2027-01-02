//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the xSPI controller lifecycle, XIP/DTR/DQS, and MC/DC surface.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const xspi_util = @import("xspi_test_util.zig");

const xspi_ctrl_stamp_comstt: u32 = 0x12345678;
const xspi_ctrl_stamp_ints: u32 = 0xCAFEBABE;

const test_xspi_addr_bytes_3: u8 = 3;
const test_xspi_addr_bytes_4: u8 = 4;
const test_xspi_addr_bytes_bad: u8 = 5;
const test_xspi_reset_bytes_1s: u8 = 1;
const test_xspi_reset_bytes_8d: u8 = 2;
const test_xspi_reset_bytes_bad: u8 = 3;
const test_xspi_xip_read_cmd: u8 = 0xEB;

var xspi_cb_count: u32 = 0;
var xspi_cb_last_mask: u32 = 0;

fn stubXspiCb(ctx: ?*anyopaque, mask: u32) void {
    _ = ctx;
    xspi_cb_count += 1;
    xspi_cb_last_mask = mask;
}

fn prepW51() void {
    xspi_util.prepFlash();
    _ = hal.mstp.init();
    xspi_cb_count = 0;
    xspi_cb_last_mask = 0;
}

// Runs first: the OCTACKCR handshake is a one-shot latch that only sets on
// success, so its timeout legs are reachable only before the first successful
// ra8_xspi_init in this process.
test "xspi OCTACKCR handshake timeout legs" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_octackcr(), 0));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s1s1s),
    );

    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_octackcr(), 1));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s1s1s),
    );
}

test "xspi deinit" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s1s1s));
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.deinit(xspi_util.test_xspi_valid_inst0));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.ospi.deinit(xspi_util.test_xspi_bad_instance));
}

test "xspi status read + clear" {
    prepW51();
    soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0).?.*.COMSTT = xspi_ctrl_stamp_comstt;

    var mask: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.getStatus(xspi_util.test_xspi_valid_inst0, &mask));
    try std.testing.expectEqual(@as(u32, 0x12345678), mask);
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.clearStatus(xspi_util.test_xspi_valid_inst0, 0xFFFFFFFF));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.ospi.getStatus(xspi_util.test_xspi_valid_inst0, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.ospi.clearStatus(xspi_util.test_xspi_bad_instance, 0));
}

test "xspi attach + dispatch" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.attachHandler(xspi_util.test_xspi_valid_inst0, stubXspiCb, null));
    soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0).?.*.INTS = xspi_ctrl_stamp_ints;
    hal.ospi.dispatch(xspi_util.test_xspi_valid_inst0);
    try std.testing.expectEqual(@as(u32, 1), xspi_cb_count);
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), xspi_cb_last_mask);

    hal.ospi.dispatch(xspi_util.test_xspi_bad_instance);
    try std.testing.expectEqual(@as(u32, 1), xspi_cb_count);
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.ospi.attachHandler(xspi_util.test_xspi_bad_instance, stubXspiCb, null));
}

test "xspi power transition" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s1s1s));
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.enterStop(xspi_util.test_xspi_valid_inst0));
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.exitStop(xspi_util.test_xspi_valid_inst0));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.ospi.enterStop(xspi_util.test_xspi_bad_instance));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.ospi.exitStop(xspi_util.test_xspi_bad_instance));
}

test "xspi set_xip_mode enable+disable" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s8s8s));

    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.setXipMode(xspi_util.test_xspi_valid_inst0, true, 0xEB, 3));
    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
    try std.testing.expectEqual(@as(u32, soc.ospi.ra8_xspi_bmctl0_read_only), reg.?.*.BMCTL0);
    try std.testing.expectEqual(@as(u32, soc.ospi.ra8_xspi_cmctlch_xipen_mask), reg.?.*.CMCTLCH[0]);
    try std.testing.expectEqual(@as(u32, soc.ospi.ra8_xspi_cmctlch_xipen_mask), reg.?.*.CMCTLCH[1]);

    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.setXipMode(xspi_util.test_xspi_valid_inst0, false, 0xEB, 3));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CMCTLCH[0]);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CMCTLCH[1]);
    try std.testing.expectEqual(@as(u32, soc.ospi.ra8_xspi_bmctl0_read_write), reg.?.*.BMCTL0);
}

test "xspi set_xip_mode rejects bad args" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.ospi.setXipMode(xspi_util.test_xspi_bad_instance, true, 0xEB, 3));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.ospi.setXipMode(xspi_util.test_xspi_valid_inst0, true, 0xEB, 5));
}

test "xspi set_dtr_mode toggles DDREN" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_8d8d8d));

    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.setDtrMode(xspi_util.test_xspi_valid_inst0, true));
    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);
    try std.testing.expectEqual(
        @as(u32, soc.ospi.ra8_xspi_liocfgcs_mask_ddren),
        reg.?.*.LIOCFGCS[0] & @as(u32, soc.ospi.ra8_xspi_liocfgcs_mask_ddren),
    );

    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.setDtrMode(xspi_util.test_xspi_valid_inst0, false));
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.LIOCFGCS[0] & @as(u32, soc.ospi.ra8_xspi_liocfgcs_mask_ddren));

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.ospi.setDtrMode(xspi_util.test_xspi_bad_instance, true));
}

test "xspi calibrate_dqs happy / retry / timeout legs" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_8d8d8d));
    const reg = soc.ospi.ra8_xspi(xspi_util.test_xspi_valid_inst0);

    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.calibrateDqs(xspi_util.test_xspi_valid_inst0));
    try std.testing.expectEqual(
        @as(u32, soc.ospi.ra8_xspi_ccctl0_mask_caen),
        reg.?.*.CCCTLCS[0] & @as(u32, soc.ospi.ra8_xspi_ccctl0_mask_caen),
    );

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CCCTLCS[0], 3));
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.calibrateDqs(xspi_util.test_xspi_valid_inst0));
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.?.*.CCCTLCS[0]));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.ospi.calibrateDqs(xspi_util.test_xspi_valid_inst0));
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.ospi.calibrateDqs(xspi_util.test_xspi_bad_instance));
}

test "xspi suspend + resume" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s1s1s));
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.suspendOp(xspi_util.test_xspi_valid_inst0));
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.resumeOp(xspi_util.test_xspi_valid_inst0));
}

test "xspi suspend / resume reject bad instance" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.ospi.suspendOp(xspi_util.test_xspi_bad_instance));
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.ospi.resumeOp(xspi_util.test_xspi_bad_instance));
}

test "xspi set_xip_mode MC/DC: addr_bytes != 3 && addr_bytes != 4" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s8s8s));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.ospi.setXipMode(xspi_util.test_xspi_valid_inst0, false, test_xspi_xip_read_cmd, test_xspi_addr_bytes_3),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.ospi.setXipMode(xspi_util.test_xspi_valid_inst0, false, test_xspi_xip_read_cmd, test_xspi_addr_bytes_4),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.ospi.setXipMode(xspi_util.test_xspi_valid_inst0, false, test_xspi_xip_read_cmd, test_xspi_addr_bytes_bad),
    );
}

test "xspi software_reset MC/DC: cmd_bytes != 1 && cmd_bytes != 2" {
    prepW51();
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.init(xspi_util.test_xspi_valid_inst0, soc.ospi.ra8_xspi_lio_1s1s1s));

    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.softwareReset(xspi_util.test_xspi_valid_inst0, test_xspi_reset_bytes_1s));
    try std.testing.expectEqual(fw_core.err.ok, hal.ospi.softwareReset(xspi_util.test_xspi_valid_inst0, test_xspi_reset_bytes_8d));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.ospi.softwareReset(xspi_util.test_xspi_valid_inst0, test_xspi_reset_bytes_bad),
    );
}

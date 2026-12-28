//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Supplemental host coverage for the xSPI XIP enter/exit surface.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const test_xspi_cov_inst0: u8 = 0;
const test_xspi_cov_bad: u8 = 99;
const test_xspi_cov_enter_code: u8 = 0xA5;
const test_xspi_cov_exit_code: u8 = 0x5A;

fn prepXip() !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_init(test_xspi_cov_inst0, soc.ospi.ra8_xspi_lio_1s8s8s));
}

test "ra8_xspi_xip_enter arms XIPEN + read-only map" {
    try prepXip();

    const code_word: u32 = (@as(u32, test_xspi_cov_enter_code) << @intCast(soc.ospi.ra8_xspi_cmctlch_xipencode_pos)) |
        (@as(u32, test_xspi_cov_exit_code) << @intCast(soc.ospi.ra8_xspi_cmctlch_xipexcode_pos));
    const expect_ch: u32 = code_word | @as(u32, soc.ospi.ra8_xspi_cmctlch_xipen_mask);

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_xip_enter(test_xspi_cov_inst0, test_xspi_cov_enter_code, test_xspi_cov_exit_code),
    );

    const reg = soc.ospi.ra8_xspi(test_xspi_cov_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, soc.ospi.ra8_xspi_bmctl0_read_only), reg.?.*.BMCTL0);
    try std.testing.expectEqual(expect_ch, reg.?.*.CMCTLCH[0]);
    try std.testing.expectEqual(expect_ch, reg.?.*.CMCTLCH[1]);
}

test "ra8_xspi_xip_enter rejects out-of-range instance" {
    try prepXip();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_xspi_xip_enter(test_xspi_cov_bad, test_xspi_cov_enter_code, test_xspi_cov_exit_code),
    );
}

test "ra8_xspi_xip_exit disarms XIPEN + restores read/write" {
    try prepXip();
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_xspi_xip_enter(test_xspi_cov_inst0, test_xspi_cov_enter_code, test_xspi_cov_exit_code),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_xspi_xip_exit(test_xspi_cov_inst0));

    const reg = soc.ospi.ra8_xspi(test_xspi_cov_inst0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CMCTLCH[0]);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CMCTLCH[1]);
    try std.testing.expectEqual(@as(u32, soc.ospi.ra8_xspi_bmctl0_read_write), reg.?.*.BMCTL0);
}

test "ra8_xspi_xip_exit rejects out-of-range instance" {
    try prepXip();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_xspi_xip_exit(test_xspi_cov_bad));
}

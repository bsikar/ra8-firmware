//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SDRAMC driver (ra8_sdramc).

const std = @import("std");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const fw_core = @import("fw_core");

const test_sdccr_enabled: u8 = 0x11;
const test_sdamod_be: u8 = 0x01;
const test_sdadr_mxc: u8 = 0x01;
const test_sdir: u16 = 0x0088;
const test_sdmod: u16 = 0x0230;
const test_sdrfcr: u16 = 0xB383;
const test_sdtr: u32 = 0x00053703;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

test "ra8_sdramc_init programs the IS42S32160F register image" {
    resetWorld();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_init());

    const reg = soc.sdramc.ra8_sdramc();
    try std.testing.expectEqual(test_sdccr_enabled, reg.*.SDCCR);
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDCMOD);
    try std.testing.expectEqual(test_sdamod_be, reg.*.SDAMOD);
    try std.testing.expectEqual(test_sdir, reg.*.SDIR);
    try std.testing.expectEqual(test_sdmod, reg.*.SDMOD);
    try std.testing.expectEqual(test_sdtr, reg.*.SDTR);
    try std.testing.expectEqual(test_sdadr_mxc, reg.*.SDADR);
    try std.testing.expectEqual(test_sdrfcr, reg.*.SDRFCR);
    try std.testing.expectEqual(@as(u8, 1), reg.*.SDRFEN);
    try std.testing.expectEqual(@as(u8, 1), reg.*.SDICR);
    try std.testing.expectEqual(@as(u8, 1), soc.sdramc.ra8_sdramc_sdckocr().*);
}

test "sdramc deinit" {
    resetWorld();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_deinit());
    const reg = soc.sdramc.ra8_sdramc();
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDCCR);
}

test "sdramc set_refresh_interval" {
    resetWorld();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_set_refresh_interval(0x00AB));
    try std.testing.expectEqual(@as(u16, 0x00AB), soc.sdramc.ra8_sdramc().*.SDRFCR);
}

test "sdramc get_status" {
    resetWorld();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_init());

    var enabled: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_get_status(&enabled));
    try std.testing.expectEqual(@as(u8, 1), enabled);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_sdramc_get_status(null));
}

test "sdramc power transition" {
    resetWorld();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_enter_stop());
    try std.testing.expectEqual(@as(u8, 0), soc.sdramc.ra8_sdramc().*.SDRFEN);
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_exit_stop());
    try std.testing.expectEqual(@as(u8, 1), soc.sdramc.ra8_sdramc().*.SDRFEN);
}

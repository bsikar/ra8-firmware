//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for SDRAMC self-refresh entry and exit.

const std = @import("std");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const fw_core = @import("fw_core");

const test_sdsr_srfst: u8 = 0x10;
const test_sdsr_inist: u8 = 0x08;
const test_sdself_sfen: u8 = 0x01;
const test_sdrfen_rfen: u8 = 0x01;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

test "sdramc enter_self_refresh: happy path sets SDSELF and clears SDRFEN" {
    resetWorld();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_enter_self_refresh());
    const reg = soc.sdramc.ra8_sdramc();
    try std.testing.expectEqual(test_sdself_sfen, reg.*.SDSELF);
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
}

test "sdramc exit_self_refresh: happy path clears SDSELF and re-enables SDRFEN" {
    resetWorld();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_exit_self_refresh());
    const reg = soc.sdramc.ra8_sdramc();
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDSELF);
    try std.testing.expectEqual(test_sdrfen_rfen, reg.*.SDRFEN);
}

test "sdramc enter_self_refresh: SDSR busy returns invalid_state" {
    resetWorld();
    const reg = soc.sdramc.ra8_sdramc();
    reg.*.SDSR = test_sdsr_srfst;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDSELF);
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
}

test "sdramc enter_self_refresh: SFEN already 1 returns invalid_state" {
    resetWorld();
    const reg = soc.sdramc.ra8_sdramc();
    reg.*.SDSELF = test_sdself_sfen;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(test_sdself_sfen, reg.*.SDSELF);
}

test "sdramc enter_self_refresh: SDSR.INIST set returns invalid_state" {
    resetWorld();
    const reg = soc.sdramc.ra8_sdramc();
    reg.*.SDSR = test_sdsr_inist;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_sdramc_enter_self_refresh());
}

test "sdramc exit_self_refresh: SFEN==0 returns invalid_state" {
    resetWorld();
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_sdramc_exit_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), soc.sdramc.ra8_sdramc().*.SDRFEN);
}

test "sdramc exit_self_refresh: SDSR.SRFST busy returns invalid_state" {
    resetWorld();
    const reg = soc.sdramc.ra8_sdramc();
    reg.*.SDSELF = test_sdself_sfen;
    reg.*.SDSR = test_sdsr_srfst;
    try std.testing.expectEqual(fw_core.err.invalid_state, hal.direct.ra8_sdramc_exit_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
}

test "sdramc enter_self_refresh: SDRFEN cleared, then SDSELF set" {
    resetWorld();
    const reg = soc.sdramc.ra8_sdramc();
    reg.*.SDRFEN = test_sdrfen_rfen;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
    try std.testing.expectEqual(test_sdself_sfen, reg.*.SDSELF);
}

test "sdramc exit_self_refresh: SDSELF cleared, then SDRFEN re-enabled" {
    resetWorld();
    const reg = soc.sdramc.ra8_sdramc();
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_sdramc_exit_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDSELF);
    try std.testing.expectEqual(test_sdrfen_rfen, reg.*.SDRFEN);
}

test "ra8_sdramc_init: SDSR stuck busy -> bounded-poll timeout" {
    resetWorld();
    fw_core.pin_validator.reset();
    const reg = soc.sdramc.ra8_sdramc();
    reg.*.SDSR = test_sdsr_inist;
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.direct.ra8_sdramc_init());
}

test "ra8_sdramc_init: pre-claimed bus pin -> routing conflict" {
    resetWorld();
    fw_core.pin_validator.reset();
    const a0: soc.common.Ra8PortPin = (@as(u16, soc.common.ra8_port_10) << 8) | @as(u16, soc.common.ra8_pin_3);
    const ra8_psel_bus: u8 = 0x0B;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_pfs_route_peripheral(a0, ra8_psel_bus, "test_conflict"));
    try std.testing.expectEqual(fw_core.err.gpio_conflict, hal.direct.ra8_sdramc_init());
}

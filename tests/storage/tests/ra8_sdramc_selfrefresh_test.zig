//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for SDRAMC self-refresh entry and exit.

const std = @import("std");
const c = @import("storage_test_compat");
const fw_core = @import("fw_core");

const k_test_sdsr_srfst: u8 = 0x10;
const k_test_sdsr_inist: u8 = 0x08;
const k_test_sdself_sfen: u8 = 0x01;
const k_test_sdrfen_rfen: u8 = 0x01;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

test "sdramc enter_self_refresh: happy path sets SDSELF and clears SDRFEN" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdramc_enter_self_refresh());
    const reg = c.ra8_sdramc();
    try std.testing.expectEqual(k_test_sdself_sfen, reg.*.SDSELF);
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
}

test "sdramc exit_self_refresh: happy path clears SDSELF and re-enables SDRFEN" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdramc_exit_self_refresh());
    const reg = c.ra8_sdramc();
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDSELF);
    try std.testing.expectEqual(k_test_sdrfen_rfen, reg.*.SDRFEN);
}

test "sdramc enter_self_refresh: SDSR busy returns invalid_state" {
    resetWorld();
    const reg = c.ra8_sdramc();
    reg.*.SDSR = k_test_sdsr_srfst;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDSELF);
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
}

test "sdramc enter_self_refresh: SFEN already 1 returns invalid_state" {
    resetWorld();
    const reg = c.ra8_sdramc();
    reg.*.SDSELF = k_test_sdself_sfen;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(k_test_sdself_sfen, reg.*.SDSELF);
}

test "sdramc enter_self_refresh: SDSR.INIST set returns invalid_state" {
    resetWorld();
    const reg = c.ra8_sdramc();
    reg.*.SDSR = k_test_sdsr_inist;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdramc_enter_self_refresh());
}

test "sdramc exit_self_refresh: SFEN==0 returns invalid_state" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdramc_exit_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), c.ra8_sdramc().*.SDRFEN);
}

test "sdramc exit_self_refresh: SDSR.SRFST busy returns invalid_state" {
    resetWorld();
    const reg = c.ra8_sdramc();
    reg.*.SDSELF = k_test_sdself_sfen;
    reg.*.SDSR = k_test_sdsr_srfst;
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_sdramc_exit_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
}

test "sdramc enter_self_refresh: SDRFEN cleared, then SDSELF set" {
    resetWorld();
    const reg = c.ra8_sdramc();
    reg.*.SDRFEN = k_test_sdrfen_rfen;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDRFEN);
    try std.testing.expectEqual(k_test_sdself_sfen, reg.*.SDSELF);
}

test "sdramc exit_self_refresh: SDSELF cleared, then SDRFEN re-enabled" {
    resetWorld();
    const reg = c.ra8_sdramc();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdramc_enter_self_refresh());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_sdramc_exit_self_refresh());
    try std.testing.expectEqual(@as(u8, 0), reg.*.SDSELF);
    try std.testing.expectEqual(k_test_sdrfen_rfen, reg.*.SDRFEN);
}

test "ra8_sdramc_init: SDSR stuck busy -> bounded-poll timeout" {
    resetWorld();
    fw_core.pin_validator.reset();
    const reg = c.ra8_sdramc();
    reg.*.SDSR = k_test_sdsr_inist;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_sdramc_init());
}

test "ra8_sdramc_init: pre-claimed bus pin -> routing conflict" {
    resetWorld();
    fw_core.pin_validator.reset();
    const a0 = c.RA8_PIN(c.k_ra8_port_10, c.k_ra8_pin_3);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(a0, c.k_ra8_psel_bus, "test_conflict"));
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8_sdramc_init());
}

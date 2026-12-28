//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` low-power mode (LPM) ABI.

const lpm_mod = @import("../internal/lpm.zig");

pub const Config = lpm_mod.Config;
pub const LdoCfg = lpm_mod.LdoCfg;
pub const RamRetention = lpm_mod.RamRetention;

extern fn ra8_lpm_init(cfg: ?*const Config) callconv(.c) u16;
extern fn ra8_lpm_deinit() callconv(.c) u16;
extern fn ra8_lpm_prcr_unlock() callconv(.c) u16;
extern fn ra8_lpm_prcr_relock() callconv(.c) u16;
extern fn ra8_lpm_set_wakeup_sources(wupen0: u32, wupen1: u32) callconv(.c) u16;
extern fn ra8_lpm_arm_wupen0_bits(bits: u32) callconv(.c) u16;
extern fn ra8_lpm_clear_wupen0_bits(bits: u32) callconv(.c) u16;
extern fn ra8_lpm_arm_wupen1_bits(bits: u32) callconv(.c) u16;
extern fn ra8_lpm_clear_wupen1_bits(bits: u32) callconv(.c) u16;
extern fn ra8_lpm_arm_dpsier(idx: u8, value: u8) callconv(.c) u16;
extern fn ra8_lpm_clear_dpsifr(idx: u8) callconv(.c) u16;
extern fn ra8_lpm_set_dpsiegr(idx: u8, value: u8) callconv(.c) u16;
extern fn ra8_lpm_set_ram_retention(cfg: ?*const RamRetention) callconv(.c) u16;
extern fn ra8_lpm_set_ldo_standby(cfg: ?*const LdoCfg) callconv(.c) u16;
extern fn ra8_lpm_set_clock_stop(clock: u8, stop: bool) callconv(.c) u16;
extern fn ra8_lpm_get_clock_stop(clock: u8, stop: ?*bool) callconv(.c) u16;
extern fn ra8_lpm_get_opccr(opccr: ?*u8) callconv(.c) u16;
extern fn ra8_lpm_wait_for_opccr(poll_limit: u32) callconv(.c) u16;
extern fn ra8_lpm_enter_sleep(mode: u8) callconv(.c) u16;
extern fn ra8_lpm_enter_deep_standby() callconv(.c) u16;

pub fn init(cfg: *const Config) u16 {
    return ra8_lpm_init(cfg);
}

pub const deinit = ra8_lpm_deinit;

pub const prcrUnlock = ra8_lpm_prcr_unlock;

pub const prcrRelock = ra8_lpm_prcr_relock;

pub const setWakeupSources = ra8_lpm_set_wakeup_sources;

pub const armWupen0Bits = ra8_lpm_arm_wupen0_bits;

pub const clearWupen0Bits = ra8_lpm_clear_wupen0_bits;

pub const armWupen1Bits = ra8_lpm_arm_wupen1_bits;

pub const clearWupen1Bits = ra8_lpm_clear_wupen1_bits;

pub const armDpsier = ra8_lpm_arm_dpsier;

pub const clearDpsifr = ra8_lpm_clear_dpsifr;

pub const setDpsiegr = ra8_lpm_set_dpsiegr;

pub fn setRamRetention(cfg: *const RamRetention) u16 {
    return ra8_lpm_set_ram_retention(cfg);
}

pub fn setLdoStandby(cfg: *const LdoCfg) u16 {
    return ra8_lpm_set_ldo_standby(cfg);
}

pub const setClockStop = ra8_lpm_set_clock_stop;

pub fn getClockStop(clock: u8, stop: *bool) u16 {
    return ra8_lpm_get_clock_stop(clock, stop);
}

pub fn getOpccr(opccr: *u8) u16 {
    return ra8_lpm_get_opccr(opccr);
}

pub const waitForOpccr = ra8_lpm_wait_for_opccr;

pub const enterSleep = ra8_lpm_enter_sleep;

pub const enterDeepStandby = ra8_lpm_enter_deep_standby;

test "lpm facade exposes sleep and wakeup wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "setWakeupSources"));
    try std.testing.expect(@hasDecl(@This(), "enterSleep"));
    try std.testing.expect(@hasDecl(@This(), "enterDeepStandby"));
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_hal` low-power mode (LPM) ABI.

const lpm_mod = @import("../internal/lpm.zig");

pub const Config = lpm_mod.Config;
pub const LdoCfg = lpm_mod.LdoCfg;
pub const RamRetention = lpm_mod.RamRetention;

const ra8_lpm_init = @import("../direct/lpm.zig").ra8_lpm_init;
const ra8_lpm_deinit = @import("../direct/lpm.zig").ra8_lpm_deinit;
const ra8_lpm_prcr_unlock = @import("../direct/lpm.zig").ra8_lpm_prcr_unlock;
const ra8_lpm_prcr_relock = @import("../direct/lpm.zig").ra8_lpm_prcr_relock;
const ra8_lpm_set_wakeup_sources = @import("../direct/lpm.zig").ra8_lpm_set_wakeup_sources;
const ra8_lpm_arm_wupen0_bits = @import("../direct/lpm.zig").ra8_lpm_arm_wupen0_bits;
const ra8_lpm_clear_wupen0_bits = @import("../direct/lpm.zig").ra8_lpm_clear_wupen0_bits;
const ra8_lpm_arm_wupen1_bits = @import("../direct/lpm.zig").ra8_lpm_arm_wupen1_bits;
const ra8_lpm_clear_wupen1_bits = @import("../direct/lpm.zig").ra8_lpm_clear_wupen1_bits;
const ra8_lpm_arm_dpsier = @import("../direct/lpm.zig").ra8_lpm_arm_dpsier;
const ra8_lpm_clear_dpsifr = @import("../direct/lpm.zig").ra8_lpm_clear_dpsifr;
const ra8_lpm_set_dpsiegr = @import("../direct/lpm.zig").ra8_lpm_set_dpsiegr;
const ra8_lpm_set_ram_retention = @import("../direct/lpm.zig").ra8_lpm_set_ram_retention;
const ra8_lpm_set_ldo_standby = @import("../direct/lpm.zig").ra8_lpm_set_ldo_standby;
const ra8_lpm_set_clock_stop = @import("../direct/lpm.zig").ra8_lpm_set_clock_stop;
const ra8_lpm_get_clock_stop = @import("../direct/lpm.zig").ra8_lpm_get_clock_stop;
const ra8_lpm_get_opccr = @import("../direct/lpm.zig").ra8_lpm_get_opccr;
const ra8_lpm_wait_for_opccr = @import("../direct/lpm.zig").ra8_lpm_wait_for_opccr;
const ra8_lpm_enter_sleep = @import("../direct/lpm.zig").ra8_lpm_enter_sleep;
const ra8_lpm_enter_deep_standby = @import("../direct/lpm.zig").ra8_lpm_enter_deep_standby;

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

pub const getDpsiState = @import("../direct/lpm.zig").ra8_lpm_get_dpsi_state;
pub const getExitCause = @import("../direct/lpm.zig").ra8_lpm_get_exit_cause;
pub const getStatus = @import("../direct/lpm.zig").ra8_lpm_get_status;
pub const snoozeSetEndSources = @import("../direct/lpm.zig").ra8_lpm_snooze_set_end_sources;
pub const snoozeSetRequestSources = @import("../direct/lpm.zig").ra8_lpm_snooze_set_request_sources;

pub const graphicsPowerOn = @import("../direct/lpm_graphics.zig").ra8_lpm_graphics_power_on;

pub const ulptMsToTicks = @import("../direct/lpm_ulpt.zig").ra8_lpm_ulpt_ms_to_ticks;
pub const ulptStandbyMs = @import("../direct/lpm_ulpt.zig").ra8_lpm_ulpt_standby_ms;
pub const ulptStandbyTicks = @import("../direct/lpm_ulpt.zig").ra8_lpm_ulpt_standby_ticks;
pub const ulptWakeDisarm = @import("../direct/lpm_ulpt.zig").ra8_lpm_ulpt_wake_disarm;
pub const ulptWakePrepare = @import("../direct/lpm_ulpt.zig").ra8_lpm_ulpt_wake_prepare;

pub const initRaw = @import("../direct/lpm.zig").ra8_lpm_init;
pub const setRamRetentionRaw = @import("../direct/lpm.zig").ra8_lpm_set_ram_retention;
pub const setLdoStandbyRaw = @import("../direct/lpm.zig").ra8_lpm_set_ldo_standby;
pub const getClockStopRaw = @import("../direct/lpm.zig").ra8_lpm_get_clock_stop;
pub const getOpccrRaw = @import("../direct/lpm.zig").ra8_lpm_get_opccr;

test "lpm facade exposes sleep and wakeup wrappers" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "setWakeupSources"));
    try std.testing.expect(@hasDecl(@This(), "enterSleep"));
    try std.testing.expect(@hasDecl(@This(), "enterDeepStandby"));
}
pub const enterSleepMasked = @import("../direct/lpm.zig").enterSleepMasked;

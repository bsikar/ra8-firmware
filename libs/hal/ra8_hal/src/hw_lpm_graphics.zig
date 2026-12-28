//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-exporting Zig MMIO helper for graphics power domain bring-up.

const common = @import("hal_common.zig");
const gfx = @import("internal/lpm_graphics.zig");
const k_ra8_ok = common.k_ra8_ok;
const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;

const tag = "LPM";

fn logReturn(msg: [:0]const u8) void {
    common.logError(tag, msg);
    common.logErrorVal(tag, "Error", k_ra8_err_hw_timeout);
}

fn logFailure(err: gfx.Error) u16 {
    switch (err) {
        error.ZeroTimeout => {
            common.logError(tag, "graphics_power_on: timeout_iters == 0");
            return k_ra8_err_invalid_arg;
        },
        error.BusyBeforeOn => {
            logReturn("graphics_power_on: PDCSF busy");
            logReturn("graphics_power_on: not ready");
        },
        error.NotReady => logReturn("graphics_power_on: not ready"),
        error.StuckAfterOn => {
            logReturn("graphics_power_on: PDCSF stuck");
            logReturn("graphics_power_on: still gated");
        },
        error.StillGated => logReturn("graphics_power_on: still gated"),
    }
    return k_ra8_err_hw_timeout;
}

pub fn powerOn(timeout_iters: u32) u16 {
    const outcome = gfx.powerOn(.{ .base = gfx.base }, timeout_iters) catch |err| return logFailure(err);
    if (outcome == .powered_on) common.logInfo(tag, "graphics power domain on");
    return k_ra8_ok;
}

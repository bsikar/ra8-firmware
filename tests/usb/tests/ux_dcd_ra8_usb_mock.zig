//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `ux_dcd_ra8_usb` used by `ra8_usb_role_flip`
//! and `usb_role_flip_steps` (zero `export fn`, zero `extern fn`).

const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");

pub var init_ret: fw_err.Err = fw_err.ok;
pub var deinit_ret: fw_err.Err = fw_err.ok;
pub var init_calls: u32 = 0;
pub var deinit_calls: u32 = 0;
pub var last_speed: u8 = hal.usb.speed_fs;

pub fn reset() void {
    init_ret = fw_err.ok;
    deinit_ret = fw_err.ok;
    init_calls = 0;
    deinit_calls = 0;
    last_speed = hal.usb.speed_fs;
}

pub fn ux_dcd_ra8_usb_initialize(speed: u8) fw_err.Err {
    init_calls += 1;
    last_speed = speed;
    return init_ret;
}

pub fn ux_dcd_ra8_usb_uninitialize() fw_err.Err {
    deinit_calls += 1;
    return deinit_ret;
}

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Implementation of runtime USB role swap choreography.

const Ra8Err = u16;
const k_ra8_ok: Ra8Err = 0;

const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_speed_hs: u8 = 1;

const k_ra8_board_usb_port_fs: u8 = 0;
const k_ra8_board_usb_port_hs: u8 = 1;
const k_ra8_board_usb_role_device: u8 = 0;
const k_ra8_board_usb_role_host: u8 = 1;

const k_ra8_board_usbfs_pin_dp: u16 = 2062;
const k_ra8_board_usbfs_pin_dm: u16 = 2063;
const k_ra8_board_usbfs_pin_vbus: u16 = 1031;
const k_ra8_board_usbfs_pin_vbusen: u16 = 1280;
const k_ra8_board_usbhs_pin_pwr: u16 = 3335;

const core = @import("fw_core");
const ux_dcd = @import("ux_dcd_ra8_usb");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");

inline fn ra8_board_usb_port_init(port: u8, role: u8) Ra8Err {
    return board.usb.portInit(port, role);
}
const ra8_pin_validator_release = core.pin_validator.release;
const ra8_usb_pal_init = usb_pal.abi.ra8_usb_pal_init;
const ra8_usb_pal_deinit = usb_pal.abi.ra8_usb_pal_deinit;
inline fn ra8_usb_pal_attach(attached: bool) Ra8Err {
    return usb_pal.abi.ra8_usb_pal_attach(@intFromBool(attached));
}
const ra8_usb_device_attach = hal.abi.ra8_usb_device_attach;
const ra8_usb_host_init = hal.abi.ra8_usb_host_init;
const ra8_usb_host_deinit = hal.abi.ra8_usb_host_deinit;
const ux_dcd_ra8_usb_initialize = ux_dcd.ux_dcd_ra8_usb_initialize;
const ux_dcd_ra8_usb_uninitialize = ux_dcd.ux_dcd_ra8_usb_uninitialize;

fn usbRoleFlipReleasePins() void {
    _ = ra8_pin_validator_release(k_ra8_board_usbfs_pin_vbus);
    _ = ra8_pin_validator_release(k_ra8_board_usbfs_pin_dp);
    _ = ra8_pin_validator_release(k_ra8_board_usbfs_pin_dm);
    _ = ra8_pin_validator_release(k_ra8_board_usbfs_pin_vbusen);
    _ = ra8_pin_validator_release(k_ra8_board_usbhs_pin_pwr);
}

pub export fn usb_role_flip_setup_cfg_a() callconv(.c) Ra8Err {
    var err = ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_device);
    if (err != k_ra8_ok) return err;
    err = ra8_board_usb_port_init(k_ra8_board_usb_port_hs, k_ra8_board_usb_role_host);
    if (err != k_ra8_ok) return err;
    err = ra8_usb_pal_init(k_ra8_usb_speed_fs);
    if (err != k_ra8_ok) return err;
    err = ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_fs);
    if (err != k_ra8_ok) {
        _ = ra8_usb_pal_deinit();
        return err;
    }
    err = ra8_usb_host_init(k_ra8_usb_speed_hs);
    if (err != k_ra8_ok) {
        _ = ux_dcd_ra8_usb_uninitialize();
        _ = ra8_usb_pal_deinit();
        return err;
    }
    _ = ra8_usb_device_attach(k_ra8_usb_speed_fs, true);
    _ = ra8_usb_pal_attach(true);
    return k_ra8_ok;
}

pub export fn usb_role_flip_teardown_cfg_a() callconv(.c) Ra8Err {
    _ = ra8_usb_pal_attach(false);
    _ = ra8_usb_device_attach(k_ra8_usb_speed_fs, false);
    const dcd_err = ux_dcd_ra8_usb_uninitialize();
    if (dcd_err != k_ra8_ok) return dcd_err;
    const pal_err = ra8_usb_pal_deinit();
    if (pal_err != k_ra8_ok) return pal_err;
    const hcd_err = ra8_usb_host_deinit(k_ra8_usb_speed_hs);
    if (hcd_err != k_ra8_ok) return hcd_err;
    usbRoleFlipReleasePins();
    return k_ra8_ok;
}

pub export fn usb_role_flip_setup_cfg_b() callconv(.c) Ra8Err {
    var err = ra8_board_usb_port_init(k_ra8_board_usb_port_fs, k_ra8_board_usb_role_host);
    if (err != k_ra8_ok) return err;
    err = ra8_board_usb_port_init(k_ra8_board_usb_port_hs, k_ra8_board_usb_role_device);
    if (err != k_ra8_ok) return err;
    err = ra8_usb_pal_init(k_ra8_usb_speed_hs);
    if (err != k_ra8_ok) return err;
    err = ux_dcd_ra8_usb_initialize(k_ra8_usb_speed_hs);
    if (err != k_ra8_ok) {
        _ = ra8_usb_pal_deinit();
        return err;
    }
    err = ra8_usb_host_init(k_ra8_usb_speed_fs);
    if (err != k_ra8_ok) {
        _ = ux_dcd_ra8_usb_uninitialize();
        _ = ra8_usb_pal_deinit();
        return err;
    }
    _ = ra8_usb_device_attach(k_ra8_usb_speed_hs, true);
    _ = ra8_usb_pal_attach(true);
    return k_ra8_ok;
}

pub export fn usb_role_flip_teardown_cfg_b() callconv(.c) Ra8Err {
    _ = ra8_usb_pal_attach(false);
    _ = ra8_usb_device_attach(k_ra8_usb_speed_hs, false);
    const dcd_err = ux_dcd_ra8_usb_uninitialize();
    if (dcd_err != k_ra8_ok) return dcd_err;
    const pal_err = ra8_usb_pal_deinit();
    if (pal_err != k_ra8_ok) return pal_err;
    const hcd_err = ra8_usb_host_deinit(k_ra8_usb_speed_fs);
    if (hcd_err != k_ra8_ok) return hcd_err;
    usbRoleFlipReleasePins();
    return k_ra8_ok;
}

pub export fn usb_role_flip_run_cycle() callconv(.c) Ra8Err {
    var err = usb_role_flip_setup_cfg_a();
    if (err != k_ra8_ok) return err;
    err = usb_role_flip_teardown_cfg_a();
    if (err != k_ra8_ok) return err;
    err = usb_role_flip_setup_cfg_b();
    if (err != k_ra8_ok) return err;
    return usb_role_flip_teardown_cfg_b();
}

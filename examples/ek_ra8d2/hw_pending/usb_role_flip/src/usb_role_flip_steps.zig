// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Implementation of runtime USB role swap choreography.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;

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

inline fn ra8_board_usb_port_init(port: u8, role: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_usb_port_init(port: u8, role: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usb_port_init(port, role));
}
extern fn ra8_pin_validator_release(pin: u16) callconv(.c) ra8_err_t;
extern fn ra8_usb_pal_init(speed: u8) callconv(.c) ra8_err_t;
extern fn ra8_usb_pal_deinit() callconv(.c) ra8_err_t;
extern fn ra8_usb_pal_attach(attached: bool) callconv(.c) ra8_err_t;
extern fn ra8_usb_device_attach(speed: u8, attached: bool) callconv(.c) ra8_err_t;
extern fn ra8_usb_host_init(speed: u8) callconv(.c) ra8_err_t;
extern fn ra8_usb_host_deinit(speed: u8) callconv(.c) ra8_err_t;
extern fn ux_dcd_ra8_usb_initialize(speed: u8) callconv(.c) ra8_err_t;
extern fn ux_dcd_ra8_usb_uninitialize() callconv(.c) ra8_err_t;

fn usbRoleFlipReleasePins() void {
    _ = ra8_pin_validator_release(k_ra8_board_usbfs_pin_vbus);
    _ = ra8_pin_validator_release(k_ra8_board_usbfs_pin_dp);
    _ = ra8_pin_validator_release(k_ra8_board_usbfs_pin_dm);
    _ = ra8_pin_validator_release(k_ra8_board_usbfs_pin_vbusen);
    _ = ra8_pin_validator_release(k_ra8_board_usbhs_pin_pwr);
}

pub export fn usb_role_flip_setup_cfg_a() callconv(.c) ra8_err_t {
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

pub export fn usb_role_flip_teardown_cfg_a() callconv(.c) ra8_err_t {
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

pub export fn usb_role_flip_setup_cfg_b() callconv(.c) ra8_err_t {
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

pub export fn usb_role_flip_teardown_cfg_b() callconv(.c) ra8_err_t {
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

pub export fn usb_role_flip_run_cycle() callconv(.c) ra8_err_t {
    var err = usb_role_flip_setup_cfg_a();
    if (err != k_ra8_ok) return err;
    err = usb_role_flip_teardown_cfg_a();
    if (err != k_ra8_ok) return err;
    err = usb_role_flip_setup_cfg_b();
    if (err != k_ra8_ok) return err;
    return usb_role_flip_teardown_cfg_b();
}

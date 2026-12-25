//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host MSC + fw_fs file-operations exerciser for EK-RA8D2 (USB-HS).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const fs = @import("fw_fs");
const steps = @import("usb_host_file_ops_steps.zig");

const Ra8UsbHmscDevice = extern struct {
    device_address: u8 = 0,
    bulk_in_ep: u8 = 0,
    bulk_out_ep: u8 = 0,
    max_lun: u8 = 0,
    interface_number: u8 = 0,
    bulk_in_max_packet: u16 = 0,
    bulk_out_max_packet: u16 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
};

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led2: u32 = 2;
const k_ra8_usb_speed_fs: u8 = 0;
const k_ra8_usb_speed_hs: u8 = 1;
const k_ra8_psel_usb_fs: u8 = 19;
const k_ra8_psel_usb_hs: u8 = 20;

const k_fileops_pin_hs_vbus: u16 = 0x0408;
const k_fileops_pin_fs_vbus: u16 = 0x0407;
const k_fileops_pin_fs_vbusen: u16 = 0x0500;
const k_fileops_pin_fs_dp: u16 = 0x080E;
const k_fileops_pin_fs_dm: u16 = 0x080F;

extern fn ra8_usb_hmsc_init(speed: u8) callconv(.c) u16;
extern fn ra8_usb_hmsc_close() callconv(.c) u16;
extern fn ra8_usb_hmsc_enumerate(out_device: *Ra8UsbHmscDevice) callconv(.c) u16;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn routeUsbOrHalt() void {
    if (board.io_expander.setUsbhsHostMode() != k_ra8_ok) panicHalt();
    if (board.usb.hsPowerSet(true) != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(k_fileops_pin_hs_vbus, k_ra8_psel_usb_hs, "fileops.hs_vbus") != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(k_fileops_pin_fs_vbus, k_ra8_psel_usb_fs, "fileops.fs_vbus") != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(k_fileops_pin_fs_vbusen, k_ra8_psel_usb_fs, "fileops.fs_vbusen") != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(k_fileops_pin_fs_dp, k_ra8_psel_usb_fs, "fileops.fs_dp") != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_pfs_route_peripheral(k_fileops_pin_fs_dm, k_ra8_psel_usb_fs, "fileops.fs_dm") != k_ra8_ok) panicHalt();
}

fn setupOrHalt() void {
    const bringup_cfg = board.bringup.Cfg{
        .console_baud = steps.k_fileops_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_cgc_usbhs_pll_enable() != k_ra8_ok) panicHalt();
    if (hal.abi.ra8_cgc_usbfs_clock_enable() != k_ra8_ok) panicHalt();
    routeUsbOrHalt();
}

fn portName(speed: u8) [*:0]const u8 {
    return if (speed == k_ra8_usb_speed_hs) "USB-HS" else "USB-FS";
}

fn printAttach(device: *const Ra8UsbHmscDevice, speed: u8) u16 {
    var err = steps.print("ra8d2 fileops: device attached vid=0x");
    if (err != k_ra8_ok) return err;
    err = steps.printHex(device.vendor_id, steps.k_fileops_hex_chars_u16);
    if (err != k_ra8_ok) return err;
    err = steps.print(" pid=0x");
    if (err != k_ra8_ok) return err;
    err = steps.printHex(device.product_id, steps.k_fileops_hex_chars_u16);
    if (err != k_ra8_ok) return err;
    err = steps.print(" port=");
    if (err != k_ra8_ok) return err;
    err = steps.print(portName(speed));
    if (err != k_ra8_ok) return err;
    return steps.print("\r\n");
}

fn runLadder(speed: u8) u16 {
    var err = steps.print("ra8d2 fileops: probing ");
    if (err != k_ra8_ok) return err;
    err = steps.print(portName(speed));
    if (err != k_ra8_ok) return err;
    err = steps.print("\r\n");
    if (err != k_ra8_ok) return err;
    err = ra8_usb_hmsc_init(speed);
    if (err != k_ra8_ok) {
        _ = steps.printFail("host init", err);
        return err;
    }

    var device = Ra8UsbHmscDevice{};
    err = ra8_usb_hmsc_enumerate(&device);
    if (err != k_ra8_ok) {
        _ = ra8_usb_hmsc_close();
        return err;
    }
    err = printAttach(&device, speed);
    if (err != k_ra8_ok) {
        _ = ra8_usb_hmsc_close();
        return err;
    }

    var mount: ?*steps.Ra8FsMount = null;
    err = steps.mountVolume(&mount);
    if (err != k_ra8_ok) {
        steps.probeLayout();
        _ = ra8_usb_hmsc_close();
        return err;
    }

    const mounted = mount orelse {
        _ = ra8_usb_hmsc_close();
        return core.err.invalid_state;
    };
    err = steps.suiteCreate(mounted);
    if (err == k_ra8_ok) {
        err = steps.suiteMutate(mounted);
    }
    _ = fs.abi.ra8_fs_unmount(mount);
    if (err != k_ra8_ok) {
        _ = ra8_usb_hmsc_close();
        return err;
    }

    err = steps.print("ra8d2 fileops: ALL FILE OPS PASSED\r\n");
    if (err != k_ra8_ok) return err;
    _ = board.leds.on(k_ra8_board_led1);
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    if (steps.print("ra8d2 fileops: ready, plug a USB drive into either USB jack\r\n") != k_ra8_ok) panicHalt();

    var speed: u8 = k_ra8_usb_speed_hs;
    var err = runLadder(speed);
    while (err != k_ra8_ok) {
        _ = steps.printFail("ladder", err);
        _ = steps.print("ra8d2 fileops: trying the other port in 5 s\r\n");
        core.time.delayMs(steps.k_fileops_retry_ms);
        speed = if (speed == k_ra8_usb_speed_hs) k_ra8_usb_speed_fs else k_ra8_usb_speed_hs;
        err = runLadder(speed);
    }

    while (true) {
        core.time.delayMs(steps.k_fileops_idle_ms);
        asm volatile ("wfi");
    }
}

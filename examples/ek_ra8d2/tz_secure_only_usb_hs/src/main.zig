//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-world-only fw_rtos + ra8_usb_core CDC ACM echo for EK-RA8D2 (USB-HS).

const core = @import("fw_core");
const example_helpers = @import("example_helpers");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const steps = @import("tz_secure_only_usb_hs_steps.zig");
comptime {
    _ = steps;
}

const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_usbhs_pin_vbus: u16 = 0x0408;
const k_ra8_psel_usb_hs: u8 = 20;

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn demoPinsInit() u16 {
    const err = hal.abi.ra8_pfs_route_peripheral(k_ra8_board_usbhs_pin_vbus, k_ra8_psel_usb_hs, "usb_cdc_hs.vbus");
    if (err != k_ra8_ok) return err;
    return board.usb.hsPowerSet(false);
}

pub fn main() void {
    const bringup_cfg = board.bringup.Cfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) demoPanicHalt();
    if (hal.abi.ra8_cgc_usbhs_pll_enable() != k_ra8_ok) demoPanicHalt();
    if (demoPinsInit() != k_ra8_ok) demoPanicHalt();
    core.log.init();
    core.log.emitInfo("TZSECONLYHS", "tz_secure_only_usb_hs boot, CGC OK, USBHS pin routed");
    hal.isr.enableGlobals();
    example_helpers.usb_api._tx_initialize_kernel_enter();
}

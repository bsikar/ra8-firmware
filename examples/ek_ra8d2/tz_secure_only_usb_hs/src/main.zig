//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-world-only fw_rtos + ra8_usb_core CDC ACM echo for EK-RA8D2 (USB-HS).

const tx_rt = @import("ra8_c6proto").tx_types;
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const steps = @import("tz_secure_only_usb_hs_steps.zig");
comptime {
    _ = steps;
}

const ok: u16 = 0;
const ra8_board_bringup_led1: u32 = 1;
const ra8_board_usbhs_pin_vbus: u16 = 0x0408;
const ra8_psel_usb_hs: u8 = 20;

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn demoPinsInit() u16 {
    const err = hal.abi.ra8_pfs_route_peripheral(ra8_board_usbhs_pin_vbus, ra8_psel_usb_hs, "usb_cdc_hs.vbus");
    if (err != ok) return err;
    return board.usb.hsPowerSet(false);
}

pub fn main() void {
    const bringup_cfg = board.bringup.Cfg{ .leds_mask = ra8_board_bringup_led1 };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) demoPanicHalt();
    if (hal.abi.ra8_cgc_usbhs_pll_enable() != ok) demoPanicHalt();
    if (demoPinsInit() != ok) demoPanicHalt();
    core.log.init();
    core.log.emitInfo("TZSECONLYHS", "tz_secure_only_usb_hs boot, CGC OK, USBHS pin routed");
    hal.isr.enableGlobals();
    tx_rt.setAppDefine(&steps.txApplicationDefine);
    tx_rt._tx_initialize_kernel_enter();
}

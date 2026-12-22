//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-world-only ThreadX + USBX CDC ACM echo for EK-RA8D2 (USB-HS).

const steps = @import("tz_secure_only_usb_hs_steps.zig");
comptime {
    _ = steps;
}

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_usbhs_pin_vbus: u16 = 0x0408;
const k_ra8_psel_usb_hs: u8 = 20;

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
extern fn ra8_cgc_usbhs_pll_enable() callconv(.c) u16;
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) callconv(.c) u16;
inline fn ra8_board_usbhs_pwr_set(on: bool) u16 {
    const Abi = struct {
        extern fn ra8_board_usbhs_pwr_set(on: bool) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_usbhs_pwr_set(on));
}
extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
extern fn ra8_isr_globals_enable() callconv(.c) void;
inline fn _tx_initialize_kernel_enter() noreturn {
    const Abi = struct {
        extern fn _tx_initialize_kernel_enter() callconv(.c) void;
    };
    Abi._tx_initialize_kernel_enter();
    while (true) {}
}

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn demoPinsInit() u16 {
    const err = ra8_pfs_route_peripheral(k_ra8_board_usbhs_pin_vbus, k_ra8_psel_usb_hs, "usb_cdc_hs.vbus");
    if (err != k_ra8_ok) return err;
    return ra8_board_usbhs_pwr_set(false);
}

pub fn main() void {
    const bringup_cfg = Ra8BoardBringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) demoPanicHalt();
    if (ra8_cgc_usbhs_pll_enable() != k_ra8_ok) demoPanicHalt();
    if (demoPinsInit() != k_ra8_ok) demoPanicHalt();
    ra8_log_init();
    ra8_log_emit_info("TZSECONLYHS", "tz_secure_only_usb_hs boot, CGC OK, USBHS pin routed");
    ra8_isr_globals_enable();
    _tx_initialize_kernel_enter();
}

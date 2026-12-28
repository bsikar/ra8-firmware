// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for `ra8_mpc` (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        pub const Ra8MpcPsel = u8;
        pub const k_ra8_mpc_psel_gpio: Ra8MpcPsel = 0x00;
        pub const k_ra8_mpc_psel_agt: Ra8MpcPsel = 0x01;
        pub const k_ra8_mpc_psel_gpt0: Ra8MpcPsel = 0x02;
        pub const k_ra8_mpc_psel_gpt1: Ra8MpcPsel = 0x03;
        pub const k_ra8_mpc_psel_sci0: Ra8MpcPsel = 0x04;
        pub const k_ra8_mpc_psel_sci1: Ra8MpcPsel = 0x05;
        pub const k_ra8_mpc_psel_spi: Ra8MpcPsel = 0x06;
        pub const k_ra8_mpc_psel_iic: Ra8MpcPsel = 0x07;
        pub const k_ra8_mpc_psel_key: Ra8MpcPsel = 0x08;
        pub const k_ra8_mpc_psel_clkout_rtc: Ra8MpcPsel = 0x09;
        pub const k_ra8_mpc_psel_cac_adc: Ra8MpcPsel = 0x0A;
        pub const k_ra8_mpc_psel_bus: Ra8MpcPsel = 0x0B;
        pub const k_ra8_mpc_psel_acmphs: Ra8MpcPsel = 0x0C;
        pub const k_ra8_mpc_psel_lcdc: Ra8MpcPsel = 0x0D;
        pub const k_ra8_mpc_psel_ceu: Ra8MpcPsel = 0x0F;
        pub const k_ra8_mpc_psel_canfd: Ra8MpcPsel = 0x10;
        pub const k_ra8_mpc_psel_qspi: Ra8MpcPsel = 0x11;
        pub const k_ra8_mpc_psel_ssi: Ra8MpcPsel = 0x12;
        pub const k_ra8_mpc_psel_usbfs: Ra8MpcPsel = 0x13;
        pub const k_ra8_mpc_psel_usbhs: Ra8MpcPsel = 0x14;
        pub const k_ra8_mpc_psel_sdhi: Ra8MpcPsel = 0x15;
        pub const k_ra8_mpc_psel_ether_mii: Ra8MpcPsel = 0x16;
        pub const k_ra8_mpc_psel_ether_rmii: Ra8MpcPsel = 0x17;
        pub const k_ra8_mpc_psel_pdc: Ra8MpcPsel = 0x18;
        pub const k_ra8_mpc_psel_ether_rgmii: Ra8MpcPsel = 0x18;
        pub const k_ra8_mpc_psel_glcdc: Ra8MpcPsel = 0x19;
        pub const k_ra8_mpc_psel_trace: Ra8MpcPsel = 0x1A;
        pub const k_ra8_mpc_psel_pdm: Ra8MpcPsel = 0x1B;
        pub const k_ra8_mpc_psel_ospi: Ra8MpcPsel = 0x1C;
        pub const k_ra8_mpc_psel_cec: Ra8MpcPsel = 0x1D;
        pub const k_ra8_mpc_psel_ulpt: Ra8MpcPsel = 0x1E;
        pub const k_ra8_mpc_psel_mipi: Ra8MpcPsel = 0x1F;

        pub const Ra8MpcDir = u8;
        pub const k_ra8_mpc_dir_input: Ra8MpcDir = 0;
        pub const k_ra8_mpc_dir_output: Ra8MpcDir = 1;

        pub const Ra8MpcPull = u8;
        pub const k_ra8_mpc_pull_off: Ra8MpcPull = 0;
        pub const k_ra8_mpc_pull_up: Ra8MpcPull = 1;

        pub extern fn ra8_mpc_route_peripheral(port: C.Ra8Port, pin: C.Ra8Pin, psel: Ra8MpcPsel) C.Ra8Err;
        pub extern fn ra8_mpc_set_gpio(port: C.Ra8Port, pin: C.Ra8Pin, dir: Ra8MpcDir) C.Ra8Err;
        pub extern fn ra8_mpc_set_analog(port: C.Ra8Port, pin: C.Ra8Pin) C.Ra8Err;
        pub extern fn ra8_mpc_set_irq(port: C.Ra8Port, pin: C.Ra8Pin) C.Ra8Err;
        pub extern fn ra8_mpc_set_pull(port: C.Ra8Port, pin: C.Ra8Pin, pull: Ra8MpcPull) C.Ra8Err;
        pub extern fn ra8_mpc_set_open_drain(port: C.Ra8Port, pin: C.Ra8Pin, enable: bool) C.Ra8Err;
        pub extern fn ra8_mpc_read_pfs(port: C.Ra8Port, pin: C.Ra8Pin, out_val: ?*u32) C.Ra8Err;
    };
}

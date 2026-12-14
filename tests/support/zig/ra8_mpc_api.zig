// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for `ra8_mpc` (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        pub const ra8_mpc_psel_t = u8;
        pub const k_ra8_mpc_psel_gpio: ra8_mpc_psel_t = 0x00;
        pub const k_ra8_mpc_psel_agt: ra8_mpc_psel_t = 0x01;
        pub const k_ra8_mpc_psel_gpt0: ra8_mpc_psel_t = 0x02;
        pub const k_ra8_mpc_psel_gpt1: ra8_mpc_psel_t = 0x03;
        pub const k_ra8_mpc_psel_sci0: ra8_mpc_psel_t = 0x04;
        pub const k_ra8_mpc_psel_sci1: ra8_mpc_psel_t = 0x05;
        pub const k_ra8_mpc_psel_spi: ra8_mpc_psel_t = 0x06;
        pub const k_ra8_mpc_psel_iic: ra8_mpc_psel_t = 0x07;
        pub const k_ra8_mpc_psel_key: ra8_mpc_psel_t = 0x08;
        pub const k_ra8_mpc_psel_clkout_rtc: ra8_mpc_psel_t = 0x09;
        pub const k_ra8_mpc_psel_cac_adc: ra8_mpc_psel_t = 0x0A;
        pub const k_ra8_mpc_psel_bus: ra8_mpc_psel_t = 0x0B;
        pub const k_ra8_mpc_psel_acmphs: ra8_mpc_psel_t = 0x0C;
        pub const k_ra8_mpc_psel_lcdc: ra8_mpc_psel_t = 0x0D;
        pub const k_ra8_mpc_psel_ceu: ra8_mpc_psel_t = 0x0F;
        pub const k_ra8_mpc_psel_canfd: ra8_mpc_psel_t = 0x10;
        pub const k_ra8_mpc_psel_qspi: ra8_mpc_psel_t = 0x11;
        pub const k_ra8_mpc_psel_ssi: ra8_mpc_psel_t = 0x12;
        pub const k_ra8_mpc_psel_usbfs: ra8_mpc_psel_t = 0x13;
        pub const k_ra8_mpc_psel_usbhs: ra8_mpc_psel_t = 0x14;
        pub const k_ra8_mpc_psel_sdhi: ra8_mpc_psel_t = 0x15;
        pub const k_ra8_mpc_psel_ether_mii: ra8_mpc_psel_t = 0x16;
        pub const k_ra8_mpc_psel_ether_rmii: ra8_mpc_psel_t = 0x17;
        pub const k_ra8_mpc_psel_pdc: ra8_mpc_psel_t = 0x18;
        pub const k_ra8_mpc_psel_ether_rgmii: ra8_mpc_psel_t = 0x18;
        pub const k_ra8_mpc_psel_glcdc: ra8_mpc_psel_t = 0x19;
        pub const k_ra8_mpc_psel_trace: ra8_mpc_psel_t = 0x1A;
        pub const k_ra8_mpc_psel_pdm: ra8_mpc_psel_t = 0x1B;
        pub const k_ra8_mpc_psel_ospi: ra8_mpc_psel_t = 0x1C;
        pub const k_ra8_mpc_psel_cec: ra8_mpc_psel_t = 0x1D;
        pub const k_ra8_mpc_psel_ulpt: ra8_mpc_psel_t = 0x1E;
        pub const k_ra8_mpc_psel_mipi: ra8_mpc_psel_t = 0x1F;

        pub const ra8_mpc_dir_t = u8;
        pub const k_ra8_mpc_dir_input: ra8_mpc_dir_t = 0;
        pub const k_ra8_mpc_dir_output: ra8_mpc_dir_t = 1;

        pub const ra8_mpc_pull_t = u8;
        pub const k_ra8_mpc_pull_off: ra8_mpc_pull_t = 0;
        pub const k_ra8_mpc_pull_up: ra8_mpc_pull_t = 1;

        pub extern fn ra8_mpc_route_peripheral(port: C.ra8_port_t, pin: C.ra8_pin_t, psel: ra8_mpc_psel_t) C.ra8_err_t;
        pub extern fn ra8_mpc_set_gpio(port: C.ra8_port_t, pin: C.ra8_pin_t, dir: ra8_mpc_dir_t) C.ra8_err_t;
        pub extern fn ra8_mpc_set_analog(port: C.ra8_port_t, pin: C.ra8_pin_t) C.ra8_err_t;
        pub extern fn ra8_mpc_set_irq(port: C.ra8_port_t, pin: C.ra8_pin_t) C.ra8_err_t;
        pub extern fn ra8_mpc_set_pull(port: C.ra8_port_t, pin: C.ra8_pin_t, pull: ra8_mpc_pull_t) C.ra8_err_t;
        pub extern fn ra8_mpc_set_open_drain(port: C.ra8_port_t, pin: C.ra8_pin_t, enable: bool) C.ra8_err_t;
        pub extern fn ra8_mpc_read_pfs(port: C.ra8_port_t, pin: C.ra8_pin_t, out_val: [*c]u32) C.ra8_err_t;
    };
}

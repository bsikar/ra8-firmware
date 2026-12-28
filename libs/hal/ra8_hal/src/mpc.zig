//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `mpc` forwarding to `direct/mpc.zig`.

const impl = @import("direct/mpc.zig");

export fn ra8_mpc_route_peripheral(port: u8, pin: u8, psel: u8) u16 {
    return impl.ra8_mpc_route_peripheral(port, pin, psel);
}

export fn ra8_mpc_set_gpio(port: u8, pin: u8, dir: u8) u16 {
    return impl.ra8_mpc_set_gpio(port, pin, dir);
}

export fn ra8_mpc_set_analog(port: u8, pin: u8) u16 {
    return impl.ra8_mpc_set_analog(port, pin);
}

export fn ra8_mpc_set_irq(port: u8, pin: u8) u16 {
    return impl.ra8_mpc_set_irq(port, pin);
}

export fn ra8_mpc_set_pull(port: u8, pin: u8, pull: u8) u16 {
    return impl.ra8_mpc_set_pull(port, pin, pull);
}

export fn ra8_mpc_set_open_drain(port: u8, pin: u8, enable: bool) u16 {
    return impl.ra8_mpc_set_open_drain(port, pin, enable);
}

export fn ra8_mpc_read_pfs(port: u8, pin: u8, out_val: ?*u32) u16 {
    return impl.ra8_mpc_read_pfs(port, pin, out_val);
}

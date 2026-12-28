//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `gpio` forwarding to `direct/gpio.zig`.

const impl = @import("direct/gpio.zig");
const PinInterface = impl.PinInterface;
const IrqCfg = impl.IrqCfg;
const Handler = impl.Handler;

export fn ra8_gpio_output_init(pin: u16, init_level: u8) u16 {
    return impl.ra8_gpio_output_init(pin, init_level);
}

export fn ra8_gpio_input_init(pin: u16, pull: u8) u16 {
    return impl.ra8_gpio_input_init(pin, pull);
}

export fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: ?[*:0]const u8) u16 {
    return impl.ra8_pfs_route_peripheral(pin, psel, owner);
}

export fn ra8_gpio_attach_irq(pin: u16, irq_num: u8, cfg: ?*const IrqCfg, handler: ?Handler, ctx: ?*anyopaque) u16 {
    return impl.ra8_gpio_attach_irq(pin, irq_num, cfg, handler, ctx);
}

export fn ra8_gpio_detach_irq(pin: u16, irq_num: u8) u16 {
    return impl.ra8_gpio_detach_irq(pin, irq_num);
}

export fn ra8_pin_interface_default() *const PinInterface {
    return impl.ra8_pin_interface_default();
}

export const g_ra8_gpio_pin_interface: PinInterface = impl.g_ra8_gpio_pin_interface;

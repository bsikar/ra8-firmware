//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `gpio_pins` forwarding to `direct/gpio_pins.zig`.

const impl = @import("direct/gpio_pins.zig");

export fn ra8_gpio_write(pin: u16, level: u8) u16 {
    return impl.ra8_gpio_write(pin, level);
}

export fn ra8_gpio_toggle(pin: u16) u16 {
    return impl.ra8_gpio_toggle(pin);
}

export fn ra8_gpio_read(pin: u16, out_level: ?*u8) u16 {
    return impl.ra8_gpio_read(pin, out_level);
}

export fn ra8_pfs_set_drive_strength(pin: u16, dscr: u8) u16 {
    return impl.ra8_pfs_set_drive_strength(pin, dscr);
}

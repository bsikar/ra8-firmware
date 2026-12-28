//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `ra8_board_ek_ra8d2` used by `ra8_display_pal` unit tests.

pub const abi = struct {
    pub const PowerOnFn = *const fn () u16;
    pub const GlcdcInitFn = *const fn (u8) u16;

    pub var on_lcd_panel_power_on: ?PowerOnFn = null;
    pub var on_glcdc_init: ?GlcdcInitFn = null;

    pub fn ra8_board_lcd_panel_power_on() u16 {
        if (on_lcd_panel_power_on) |cb| return cb();
        return 0;
    }

    pub fn ra8_board_glcdc_init(fmt: u8) u16 {
        if (on_glcdc_init) |cb| return cb(fmt);
        return 0;
    }
};

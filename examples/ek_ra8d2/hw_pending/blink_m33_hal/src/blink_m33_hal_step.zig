// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! One-iteration LED1 blink step for the HAL-based M33 example.

const c = @import("c");

fn pinPort(pin: c.ra8_port_pin_t) c.ra8_port_t {
    return @intCast((@as(u16, @intCast(pin)) >> 8) & 0xFF);
}

fn pinPin(pin: c.ra8_port_pin_t) c.ra8_pin_t {
    return @intCast(@as(u16, @intCast(pin)) & 0xFF);
}

/// Advance the blink by one step: toggle `level` and drive LED1 to the new level.
pub fn step(level: c.ra8_level_t) c.ra8_level_t {
    const next: c.ra8_level_t = if (level == c.k_ra8_level_high)
        c.k_ra8_level_low
    else
        c.k_ra8_level_high;
    _ = c.ra8_pcntr_set_output(pinPort(c.k_ra8_pin_led1), pinPin(c.k_ra8_pin_led1), next);
    return next;
}

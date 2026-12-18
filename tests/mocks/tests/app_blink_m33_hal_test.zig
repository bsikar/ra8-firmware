// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_blink_m33_hal.c`.
//! Exercises `blink_m33_hal_step()` against the `ra8_fake_mmap` peripheral-RAM backing.

const std = @import("std");
const c = @import("mocks_part1_compat");
const blink = @import("blink_m33_hal");

const k_blink_sibling_pin: u32 = 3;
const k_blink_iters: u32 = 4;

fn resetState() void {
    c.ra8_fake_mmap_reset();
}

fn pinPort(pin: c.ra8_port_pin_t) c.ra8_port_t {
    return @intCast((@as(u16, @intCast(pin)) >> 8) & 0xFF);
}

fn pinPin(pin: c.ra8_port_pin_t) u32 {
    return @as(u32, @as(u16, @intCast(pin)) & 0xFF);
}

fn pdrMask(pin: u32) u32 {
    return @as(u32, 1) << @as(u5, @intCast(pin));
}

fn podrMask(pin: u32) u32 {
    return (@as(u32, 1) << @as(u5, @intCast(pin))) << @as(u5, @intCast(c.k_ra8_pcntr_high_half_shift));
}

test "blink_m33_hal: step from low drives LED1 high" {
    resetState();

    const next = blink.step(c.k_ra8_level_low);
    try std.testing.expectEqual(c.k_ra8_level_high, next);

    const led_pin = pinPin(c.k_ra8_pin_led1);
    const reg = c.ra8_port(pinPort(c.k_ra8_pin_led1));
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(pdrMask(led_pin) | podrMask(led_pin), reg.?.PCNTR1);
}

test "blink_m33_hal: step from high drives LED1 low" {
    resetState();

    const next = blink.step(c.k_ra8_level_high);
    try std.testing.expectEqual(c.k_ra8_level_low, next);

    const led_pin = pinPin(c.k_ra8_pin_led1);
    const reg = c.ra8_port(pinPort(c.k_ra8_pin_led1));
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(pdrMask(led_pin), reg.?.PCNTR1);
}

test "blink_m33_hal: step preserves a sibling pin" {
    resetState();

    const reg = c.ra8_port(pinPort(c.k_ra8_pin_led1));
    try std.testing.expect(reg != null);
    reg.?.PCNTR1 = pdrMask(k_blink_sibling_pin) | podrMask(k_blink_sibling_pin);

    _ = blink.step(c.k_ra8_level_low);

    const led_pin = pinPin(c.k_ra8_pin_led1);
    const expected = pdrMask(k_blink_sibling_pin) |
        podrMask(k_blink_sibling_pin) |
        pdrMask(led_pin) |
        podrMask(led_pin);
    try std.testing.expectEqual(expected, reg.?.PCNTR1);
}

test "blink_m33_hal: bounded blink loop alternates LED1" {
    resetState();

    const led_pin = pinPin(c.k_ra8_pin_led1);
    const reg = c.ra8_port(pinPort(c.k_ra8_pin_led1));
    try std.testing.expect(reg != null);

    var level: c.ra8_level_t = c.k_ra8_level_low;
    var i: u32 = 0;
    while (i < k_blink_iters) : (i += 1) {
        level = blink.step(level);
        const expect_high = (i % 2) == 0;
        try std.testing.expectEqual(
            if (expect_high) c.k_ra8_level_high else c.k_ra8_level_low,
            level,
        );
        const expected = if (expect_high) (pdrMask(led_pin) | podrMask(led_pin)) else pdrMask(led_pin);
        try std.testing.expectEqual(expected, reg.?.PCNTR1);
    }
}

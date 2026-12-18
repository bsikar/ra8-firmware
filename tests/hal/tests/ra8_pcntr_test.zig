//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the CPU1-safe PCNTR PORT primitive (`ra8_soc.port`).

const std = @import("std");
const c = @import("hal_part2_compat");

const k_pcntr_test_port: u8 = 1;
const k_pcntr_test_pin: u8 = 2;
const k_pcntr_test_sibling: u8 = 5;
const k_pcntr_test_bad_port: u8 = 15;
const k_pcntr_test_bad_pin: u8 = 16;
const k_pcntr_poison_level: u8 = 0x5A;

fn pdrMask(pin: u5) u32 {
    return @as(u32, 1) << pin;
}

fn podrMask(pin: u5) u32 {
    return (@as(u32, 1) << pin) << @intCast(c.k_ra8_pcntr_high_half_shift);
}

test "pcntr set_output high" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pcntr_set_output(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            c.k_ra8_level_high,
        ),
    );

    const reg = c.ra8_port(@as(c.ra8_port_t, k_pcntr_test_port));
    try std.testing.expect(reg != null);
    const expected: u32 = pdrMask(k_pcntr_test_pin) | podrMask(k_pcntr_test_pin);
    try std.testing.expectEqual(expected, reg.*.PCNTR1);
}

test "pcntr set_output low" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pcntr_set_output(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            c.k_ra8_level_low,
        ),
    );

    const reg = c.ra8_port(@as(c.ra8_port_t, k_pcntr_test_port));
    try std.testing.expectEqual(pdrMask(k_pcntr_test_pin), reg.*.PCNTR1);
}

test "pcntr set_output preserves sibling (high)" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_port(@as(c.ra8_port_t, k_pcntr_test_port));
    reg.*.PCNTR1 = pdrMask(k_pcntr_test_sibling) | podrMask(k_pcntr_test_sibling);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pcntr_set_output(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            c.k_ra8_level_high,
        ),
    );

    const expected: u32 = pdrMask(k_pcntr_test_sibling) |
        podrMask(k_pcntr_test_sibling) |
        pdrMask(k_pcntr_test_pin) |
        podrMask(k_pcntr_test_pin);
    try std.testing.expectEqual(expected, reg.*.PCNTR1);
}

test "pcntr set_output low clears only target" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_port(@as(c.ra8_port_t, k_pcntr_test_port));
    reg.*.PCNTR1 = pdrMask(k_pcntr_test_sibling) |
        podrMask(k_pcntr_test_sibling) |
        pdrMask(k_pcntr_test_pin) |
        podrMask(k_pcntr_test_pin);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pcntr_set_output(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            c.k_ra8_level_low,
        ),
    );

    const expected: u32 = pdrMask(k_pcntr_test_sibling) |
        podrMask(k_pcntr_test_sibling) |
        pdrMask(k_pcntr_test_pin);
    try std.testing.expectEqual(expected, reg.*.PCNTR1);
}

test "pcntr set_output invalid port" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        c.ra8_pcntr_set_output(
            @as(c.ra8_port_t, k_pcntr_test_bad_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            c.k_ra8_level_high,
        ),
    );
}

test "pcntr set_output invalid pin" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        c.ra8_pcntr_set_output(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_bad_pin),
            c.k_ra8_level_high,
        ),
    );
}

test "pcntr read high" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_port(@as(c.ra8_port_t, k_pcntr_test_port));
    reg.*.PCNTR2 = pdrMask(k_pcntr_test_pin);

    var got: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pcntr_read(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            &got,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_level_high, got);
}

test "pcntr read low" {
    c.ra8_fake_mmap_reset();

    const reg = c.ra8_port(@as(c.ra8_port_t, k_pcntr_test_port));
    reg.*.PCNTR2 = 0;

    var got: c.ra8_level_t = c.k_ra8_level_high;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_pcntr_read(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            &got,
        ),
    );
    try std.testing.expectEqual(c.k_ra8_level_low, got);
}

test "pcntr read null out" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_pcntr_read(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            null,
        ),
    );
}

test "pcntr read invalid port" {
    c.ra8_fake_mmap_reset();

    var got: c.ra8_level_t = @as(c.ra8_level_t, k_pcntr_poison_level);
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        c.ra8_pcntr_read(
            @as(c.ra8_port_t, k_pcntr_test_bad_port),
            @as(c.ra8_pin_t, k_pcntr_test_pin),
            &got,
        ),
    );
    try std.testing.expectEqual(@as(c.ra8_level_t, k_pcntr_poison_level), got);
}

test "pcntr read invalid pin" {
    c.ra8_fake_mmap_reset();

    var got: c.ra8_level_t = @as(c.ra8_level_t, k_pcntr_poison_level);
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        c.ra8_pcntr_read(
            @as(c.ra8_port_t, k_pcntr_test_port),
            @as(c.ra8_pin_t, k_pcntr_test_bad_pin),
            &got,
        ),
    );
    try std.testing.expectEqual(@as(c.ra8_level_t, k_pcntr_poison_level), got);
}

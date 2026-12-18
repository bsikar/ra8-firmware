// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_bringup.c`.
//!
//! Test ordering is significant: the console-skipped case must run before any
//! successful console init in this binary, because the console's "is it up"
//! flag is module state that never clears.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_bringup_oscsf_all_ready: u8 = 0xFF;
const k_bringup_console_baud: u32 = 115200;
const k_bringup_poison_hz: u32 = 0xDEAD;

fn resetState() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
}

fn oscsfPreseed() void {
    soc.system.ra8_sys_oscsf().* = k_bringup_oscsf_all_ready;
}

test "bringup: null cfg rejected" {
    resetState();
    var out = std.mem.zeroes(c.ra8_board_bringup_out_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_board_bringup(null, &out));
}

test "bringup: null out rejected" {
    resetState();
    const cfg = std.mem.zeroes(c.ra8_board_bringup_cfg_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_board_bringup(&cfg, null));
}

test "bringup: unknown leds_mask bit rejected" {
    resetState();
    var cfg = std.mem.zeroes(c.ra8_board_bringup_cfg_t);
    cfg.leds_mask = @as(u32, c.k_ra8_board_bringup_leds_all) + 1;
    var out = std.mem.zeroes(c.ra8_board_bringup_out_t);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_bringup(&cfg, &out));
}

test "bringup: clock failure propagated, out untouched" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.system.ra8_sys_oscsf()));
    const cfg = std.mem.zeroes(c.ra8_board_bringup_cfg_t);
    var out: c.ra8_board_bringup_out_t = .{
        .cpuclk0_hz = k_bringup_poison_hz,
        .pclka_hz = k_bringup_poison_hz,
    };
    try std.testing.expect(c.ra8_board_bringup(&cfg, &out) != c.k_ra8_ok);
    try std.testing.expectEqual(k_bringup_poison_hz, out.cpuclk0_hz);
    try std.testing.expectEqual(k_bringup_poison_hz, out.pclka_hz);
}

test "bringup: zero baud skips the console" {
    resetState();
    oscsfPreseed();
    const cfg = std.mem.zeroes(c.ra8_board_bringup_cfg_t);
    var out = std.mem.zeroes(c.ra8_board_bringup_out_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_bringup(&cfg, &out));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cpuclk0_hz), out.cpuclk0_hz);
    try std.testing.expectEqual(@as(u32, c.k_ra8_pclka_hz), out.pclka_hz);
    const byte: u8 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_board_uart_console_write(&byte, 1),
    );
}

test "bringup: LED pin conflict propagated" {
    resetState();
    oscsfPreseed();
    var led1_pin: c.ra8_port_pin_t = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_pin(c.k_ra8_board_led1, &led1_pin));
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(led1_pin, "test.led1.conflict"));
    var cfg = std.mem.zeroes(c.ra8_board_bringup_cfg_t);
    cfg.leds_mask = c.k_ra8_board_bringup_led1;
    var out = std.mem.zeroes(c.ra8_board_bringup_out_t);
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.ra8_board_bringup(&cfg, &out));
}

test "bringup: full prologue, console + LEDs + interrupts" {
    resetState();
    oscsfPreseed();
    const cfg: c.ra8_board_bringup_cfg_t = .{
        .console_baud = k_bringup_console_baud,
        .leds_mask = c.k_ra8_board_bringup_leds_all,
        .enable_interrupts = true,
    };
    var out = std.mem.zeroes(c.ra8_board_bringup_out_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_bringup(&cfg, &out));
    try std.testing.expectEqual(@as(u32, c.k_ra8_cpuclk0_hz), out.cpuclk0_hz);
    try std.testing.expectEqual(@as(u32, c.k_ra8_pclka_hz), out.pclka_hz);

    const byte: u8 = 0x41;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_uart_console_write(&byte, 1));

    var led: u8 = 0;
    while (led < c.k_ra8_board_led_count) : (led += 1) {
        var pin: c.ra8_port_pin_t = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_pin(led, &pin));
        try std.testing.expect(fw_core.pin_validator.claim(pin, "test.led.after") != c.k_ra8_ok);
    }
}

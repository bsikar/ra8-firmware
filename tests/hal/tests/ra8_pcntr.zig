//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the CPU1-safe PCNTR PORT primitive (`ra8_regs.port`).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");

fn ra8_pcntr_set_output(port: ht.Ra8Port, pin: ht.Ra8Pin, level: ht.Ra8Level) fw_core.err.Err {
    if (port > @as(ht.Ra8Port, 14)) return fw_core.err.gpio_invalid_port;
    if (pin > @as(ht.Ra8Pin, 15)) return fw_core.err.gpio_invalid_pin;
    const port_regs = soc.port.ra8_port(port) orelse return fw_core.err.hw_unmapped;
    const pdr_mask: u32 = @as(u32, 1) << @as(u5, @intCast(pin));
    const podr_mask: u32 = pdr_mask << @as(u5, @intCast(soc.port.ra8_pcntr_high_half_shift));
    var pcntr1: u32 = port_regs.PCNTR1;
    pcntr1 |= pdr_mask;
    if (level == ht.ra8_level_high) {
        pcntr1 |= podr_mask;
    } else {
        pcntr1 &= ~podr_mask;
    }
    port_regs.PCNTR1 = pcntr1;
    return fw_core.err.ok;
}

fn ra8_pcntr_read(port: ht.Ra8Port, pin: ht.Ra8Pin, out_level: ?*ht.Ra8Level) fw_core.err.Err {
    const dst = out_level orelse return fw_core.err.null_ptr;
    if (port > @as(ht.Ra8Port, 14)) return fw_core.err.gpio_invalid_port;
    if (pin > @as(ht.Ra8Pin, 15)) return fw_core.err.gpio_invalid_pin;
    const port_regs = soc.port.ra8_port(port) orelse return fw_core.err.hw_unmapped;
    const pidr: u32 = port_regs.PCNTR2;
    const pin_mask: u32 = @as(u32, 1) << @as(u5, @intCast(pin));
    dst.* = if ((pidr & pin_mask) != 0) ht.ra8_level_high else ht.ra8_level_low;
    return fw_core.err.ok;
}

const pcntr_test_port: u8 = 1;
const pcntr_test_pin: u8 = 2;
const pcntr_test_sibling: u8 = 5;
const pcntr_test_bad_port: u8 = 15;
const pcntr_test_bad_pin: u8 = 16;
const pcntr_poison_level: u8 = 0x5A;

fn pdrMask(pin: u5) u32 {
    return @as(u32, 1) << pin;
}

fn podrMask(pin: u5) u32 {
    return (@as(u32, 1) << pin) << @intCast(soc.port.ra8_pcntr_high_half_shift);
}

test "pcntr set_output high" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_pcntr_set_output(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            ht.ra8_level_high,
        ),
    );

    const reg = soc.port.ra8_port(@as(ht.Ra8Port, pcntr_test_port));
    try std.testing.expect(reg != null);
    const expected: u32 = pdrMask(pcntr_test_pin) | podrMask(pcntr_test_pin);
    try std.testing.expectEqual(expected, reg.?.*.PCNTR1);
}

test "pcntr set_output low" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_pcntr_set_output(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            ht.ra8_level_low,
        ),
    );

    const reg = soc.port.ra8_port(@as(ht.Ra8Port, pcntr_test_port));
    try std.testing.expectEqual(pdrMask(pcntr_test_pin), reg.?.*.PCNTR1);
}

test "pcntr set_output preserves sibling (high)" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.port.ra8_port(@as(ht.Ra8Port, pcntr_test_port));
    reg.?.*.PCNTR1 = pdrMask(pcntr_test_sibling) | podrMask(pcntr_test_sibling);

    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_pcntr_set_output(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            ht.ra8_level_high,
        ),
    );

    const expected: u32 = pdrMask(pcntr_test_sibling) |
        podrMask(pcntr_test_sibling) |
        pdrMask(pcntr_test_pin) |
        podrMask(pcntr_test_pin);
    try std.testing.expectEqual(expected, reg.?.*.PCNTR1);
}

test "pcntr set_output low clears only target" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.port.ra8_port(@as(ht.Ra8Port, pcntr_test_port));
    reg.?.*.PCNTR1 = pdrMask(pcntr_test_sibling) |
        podrMask(pcntr_test_sibling) |
        pdrMask(pcntr_test_pin) |
        podrMask(pcntr_test_pin);

    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_pcntr_set_output(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            ht.ra8_level_low,
        ),
    );

    const expected: u32 = pdrMask(pcntr_test_sibling) |
        podrMask(pcntr_test_sibling) |
        pdrMask(pcntr_test_pin);
    try std.testing.expectEqual(expected, reg.?.*.PCNTR1);
}

test "pcntr set_output invalid port" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_port,
        ra8_pcntr_set_output(
            @as(ht.Ra8Port, pcntr_test_bad_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            ht.ra8_level_high,
        ),
    );
}

test "pcntr set_output invalid pin" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_pin,
        ra8_pcntr_set_output(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_bad_pin),
            ht.ra8_level_high,
        ),
    );
}

test "pcntr read high" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.port.ra8_port(@as(ht.Ra8Port, pcntr_test_port));
    reg.?.*.PCNTR2 = pdrMask(pcntr_test_pin);

    var got: ht.Ra8Level = ht.ra8_level_low;
    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_pcntr_read(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            &got,
        ),
    );
    try std.testing.expectEqual(ht.ra8_level_high, got);
}

test "pcntr read low" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.port.ra8_port(@as(ht.Ra8Port, pcntr_test_port));
    reg.?.*.PCNTR2 = 0;

    var got: ht.Ra8Level = ht.ra8_level_high;
    try std.testing.expectEqual(
        fw_core.err.ok,
        ra8_pcntr_read(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            &got,
        ),
    );
    try std.testing.expectEqual(ht.ra8_level_low, got);
}

test "pcntr read null out" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        ra8_pcntr_read(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            null,
        ),
    );
}

test "pcntr read invalid port" {
    mocks.ra8_fake_mmap_reset();

    var got: ht.Ra8Level = @as(ht.Ra8Level, pcntr_poison_level);
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_port,
        ra8_pcntr_read(
            @as(ht.Ra8Port, pcntr_test_bad_port),
            @as(ht.Ra8Pin, pcntr_test_pin),
            &got,
        ),
    );
    try std.testing.expectEqual(@as(ht.Ra8Level, pcntr_poison_level), got);
}

test "pcntr read invalid pin" {
    mocks.ra8_fake_mmap_reset();

    var got: ht.Ra8Level = @as(ht.Ra8Level, pcntr_poison_level);
    try std.testing.expectEqual(
        fw_core.err.gpio_invalid_pin,
        ra8_pcntr_read(
            @as(ht.Ra8Port, pcntr_test_port),
            @as(ht.Ra8Pin, pcntr_test_bad_pin),
            &got,
        ),
    );
    try std.testing.expectEqual(@as(ht.Ra8Level, pcntr_poison_level), got);
}

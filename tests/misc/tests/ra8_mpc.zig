// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_mpc`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const p = @import("periph_test_helpers.zig");

const ra8_mpc_psel_gpio: u8 = 0x00;
const ra8_mpc_psel_sci0: u8 = 0x04;
const ra8_mpc_dir_input: u8 = 0;
const ra8_mpc_dir_output: u8 = 1;
const ra8_mpc_pull_off: u8 = 0;
const ra8_mpc_pull_up: u8 = 1;

const t_pfs_all_ones: u32 = 0xFFFF_FFFF;
const t_pfs_pattern: u32 = 0xDEAD_BEEF;

test "ra8_mpc_route_peripheral: PMR+PSEL set" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        err.ok,
        hal.direct.mpc.ra8_mpc_route_peripheral(p.ra8_port_1, 5, ra8_mpc_psel_sci0),
    );

    const pfs = soc.pfs.ra8_pfs_pmn(p.ra8_port_1, p.ra8_pin_5);
    try std.testing.expect(pfs != null);
    try std.testing.expect((pfs.?.* & soc.pfs.ra8_pfs_mask_pmr) != 0);
    const expected_psel: u32 = (@as(u32, ra8_mpc_psel_sci0) << @intCast(soc.pfs.ra8_pfs_bit_psel0)) &
        soc.pfs.ra8_pfs_mask_psel;
    try std.testing.expectEqual(expected_psel, pfs.?.* & soc.pfs.ra8_pfs_mask_psel);
}

test "ra8_mpc_set_gpio output: clears PMR, sets PDR" {
    mocks.ra8_fake_mmap_reset();

    const pfs = soc.pfs.ra8_pfs_pmn(p.ra8_port_3, p.ra8_pin_7);
    try std.testing.expect(pfs != null);
    pfs.?.* = t_pfs_all_ones;

    try std.testing.expectEqual(
        err.ok,
        hal.direct.mpc.ra8_mpc_set_gpio(p.ra8_port_3, 7, ra8_mpc_dir_output),
    );
    try std.testing.expectEqual(@as(u32, soc.pfs.ra8_pfs_mask_pdr), soc.pfs.ra8_pfs_pmn(p.ra8_port_3, 7).?.*);
}

test "ra8_mpc_set_gpio input: all bits clear" {
    mocks.ra8_fake_mmap_reset();

    const pfs = soc.pfs.ra8_pfs_pmn(p.ra8_port_2, 0);
    try std.testing.expect(pfs != null);
    pfs.?.* = t_pfs_pattern;

    try std.testing.expectEqual(
        err.ok,
        hal.direct.mpc.ra8_mpc_set_gpio(p.ra8_port_2, 0, ra8_mpc_dir_input),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.pfs.ra8_pfs_pmn(p.ra8_port_2, 0).?.*);
}

test "ra8_mpc_set_analog: ASEL set" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.direct.mpc.ra8_mpc_set_analog(p.ra8_port_0, 1));
    try std.testing.expectEqual(@as(u32, soc.pfs.ra8_pfs_mask_asel), soc.pfs.ra8_pfs_pmn(p.ra8_port_0, 1).?.*);
}

test "ra8_mpc_set_irq: ISEL set" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.direct.mpc.ra8_mpc_set_irq(p.ra8_port_4, 2));
    try std.testing.expectEqual(@as(u32, soc.pfs.ra8_pfs_mask_isel), soc.pfs.ra8_pfs_pmn(p.ra8_port_4, 2).?.*);
}

test "ra8_mpc_set_pull: up -> off" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        err.ok,
        hal.direct.mpc.ra8_mpc_set_pull(p.ra8_port_5, 3, ra8_mpc_pull_up),
    );
    const pfs = soc.pfs.ra8_pfs_pmn(p.ra8_port_5, 3);
    try std.testing.expect((pfs.?.* & soc.pfs.ra8_pfs_mask_pcr) != 0);

    try std.testing.expectEqual(
        err.ok,
        hal.direct.mpc.ra8_mpc_set_pull(p.ra8_port_5, 3, ra8_mpc_pull_off),
    );
    try std.testing.expectEqual(@as(u32, 0), pfs.?.* & soc.pfs.ra8_pfs_mask_pcr);
}

test "ra8_mpc_set_open_drain: NCODR toggled" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err.ok, hal.direct.mpc.ra8_mpc_set_open_drain(p.ra8_port_6, 4, true));
    const pfs = soc.pfs.ra8_pfs_pmn(p.ra8_port_6, 4);
    try std.testing.expect((pfs.?.* & soc.pfs.ra8_pfs_mask_ncodr) != 0);

    try std.testing.expectEqual(err.ok, hal.direct.mpc.ra8_mpc_set_open_drain(p.ra8_port_6, 4, false));
    try std.testing.expectEqual(@as(u32, 0), pfs.?.* & soc.pfs.ra8_pfs_mask_ncodr);
}

test "ra8_mpc_read_pfs: NULL out rejected" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.null_ptr, hal.direct.mpc.ra8_mpc_read_pfs(p.ra8_port_0, 0, null));
}

test "ra8_mpc_read_pfs: round-trip" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.direct.mpc.ra8_mpc_set_analog(p.ra8_port_0, 2));
    var v: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.direct.mpc.ra8_mpc_read_pfs(p.ra8_port_0, 2, &v));
    try std.testing.expectEqual(@as(u32, soc.pfs.ra8_pfs_mask_asel), v);
}

test "ra8_mpc: bounds checks" {
    mocks.ra8_fake_mmap_reset();

    const bad_port: p.Ra8Port = p.ra8_port_max + 1;
    const bad_pin: p.Ra8Pin = p.ra8_pin_max + 1;
    try std.testing.expectEqual(
        err.gpio_invalid_port,
        hal.direct.mpc.ra8_mpc_set_gpio(bad_port, 0, ra8_mpc_dir_input),
    );
    try std.testing.expectEqual(
        err.gpio_invalid_pin,
        hal.direct.mpc.ra8_mpc_set_gpio(p.ra8_port_0, bad_pin, ra8_mpc_dir_input),
    );

    try std.testing.expectEqual(err.gpio_invalid_port, hal.direct.mpc.ra8_mpc_set_analog(bad_port, 0));
    try std.testing.expectEqual(err.gpio_invalid_pin, hal.direct.mpc.ra8_mpc_set_irq(p.ra8_port_0, bad_pin));
    try std.testing.expectEqual(
        err.gpio_invalid_port,
        hal.direct.mpc.ra8_mpc_set_pull(bad_port, 0, ra8_mpc_pull_off),
    );
    try std.testing.expectEqual(
        err.gpio_invalid_pin,
        hal.direct.mpc.ra8_mpc_set_open_drain(p.ra8_port_0, bad_pin, false),
    );
    try std.testing.expectEqual(
        err.gpio_invalid_port,
        hal.direct.mpc.ra8_mpc_route_peripheral(bad_port, 0, ra8_mpc_psel_gpio),
    );
    var v: u32 = 0;
    try std.testing.expectEqual(err.gpio_invalid_pin, hal.direct.mpc.ra8_mpc_read_pfs(p.ra8_port_0, bad_pin, &v));
}

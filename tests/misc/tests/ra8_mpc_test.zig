// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_mpc.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");
const soc = @import("soc_ra8");
const hal_mpc = @import("ra8_hal_ext").mpc(c);

const k_t_pfs_all_ones: u32 = 0xFFFF_FFFF;
const k_t_pfs_pattern: u32 = 0xDEAD_BEEF;

test "ra8_mpc_route_peripheral: PMR+PSEL set" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_mpc.ra8_mpc_route_peripheral(c.k_ra8_port_1, 5, hal_mpc.k_ra8_mpc_psel_sci0),
    );

    const pfs = soc.pfs.ra8_pfs_pmn(c.k_ra8_port_1, c.k_ra8_pin_5);
    try std.testing.expect(pfs != null);
    try std.testing.expect((pfs.?.* & soc.pfs.k_ra8_pfs_mask_pmr) != 0);
    const expected_psel: u32 = (@as(u32, hal_mpc.k_ra8_mpc_psel_sci0) << @intCast(soc.pfs.k_ra8_pfs_bit_psel0)) &
        soc.pfs.k_ra8_pfs_mask_psel;
    try std.testing.expectEqual(expected_psel, pfs.?.* & soc.pfs.k_ra8_pfs_mask_psel);
}

test "ra8_mpc_set_gpio output: clears PMR, sets PDR" {
    c.ra8_fake_mmap_reset();

    const pfs = soc.pfs.ra8_pfs_pmn(c.k_ra8_port_3, c.k_ra8_pin_7);
    try std.testing.expect(pfs != null);
    pfs.?.* = k_t_pfs_all_ones;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_mpc.ra8_mpc_set_gpio(c.k_ra8_port_3, 7, hal_mpc.k_ra8_mpc_dir_output),
    );
    try std.testing.expectEqual(@as(u32, soc.pfs.k_ra8_pfs_mask_pdr), soc.pfs.ra8_pfs_pmn(c.k_ra8_port_3, 7).?.*);
}

test "ra8_mpc_set_gpio input: all bits clear" {
    c.ra8_fake_mmap_reset();

    const pfs = soc.pfs.ra8_pfs_pmn(c.k_ra8_port_2, 0);
    try std.testing.expect(pfs != null);
    pfs.?.* = k_t_pfs_pattern;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_mpc.ra8_mpc_set_gpio(c.k_ra8_port_2, 0, hal_mpc.k_ra8_mpc_dir_input),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.pfs.ra8_pfs_pmn(c.k_ra8_port_2, 0).?.*);
}

test "ra8_mpc_set_analog: ASEL set" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_mpc.ra8_mpc_set_analog(c.k_ra8_port_0, 1));
    try std.testing.expectEqual(@as(u32, soc.pfs.k_ra8_pfs_mask_asel), soc.pfs.ra8_pfs_pmn(c.k_ra8_port_0, 1).?.*);
}

test "ra8_mpc_set_irq: ISEL set" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_mpc.ra8_mpc_set_irq(c.k_ra8_port_4, 2));
    try std.testing.expectEqual(@as(u32, soc.pfs.k_ra8_pfs_mask_isel), soc.pfs.ra8_pfs_pmn(c.k_ra8_port_4, 2).?.*);
}

test "ra8_mpc_set_pull: up -> off" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_mpc.ra8_mpc_set_pull(c.k_ra8_port_5, 3, hal_mpc.k_ra8_mpc_pull_up),
    );
    const pfs = soc.pfs.ra8_pfs_pmn(c.k_ra8_port_5, 3);
    try std.testing.expect((pfs.?.* & soc.pfs.k_ra8_pfs_mask_pcr) != 0);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal_mpc.ra8_mpc_set_pull(c.k_ra8_port_5, 3, hal_mpc.k_ra8_mpc_pull_off),
    );
    try std.testing.expectEqual(@as(u32, 0), pfs.?.* & soc.pfs.k_ra8_pfs_mask_pcr);
}

test "ra8_mpc_set_open_drain: NCODR toggled" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, hal_mpc.ra8_mpc_set_open_drain(c.k_ra8_port_6, 4, true));
    const pfs = soc.pfs.ra8_pfs_pmn(c.k_ra8_port_6, 4);
    try std.testing.expect((pfs.?.* & soc.pfs.k_ra8_pfs_mask_ncodr) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal_mpc.ra8_mpc_set_open_drain(c.k_ra8_port_6, 4, false));
    try std.testing.expectEqual(@as(u32, 0), pfs.?.* & soc.pfs.k_ra8_pfs_mask_ncodr);
}

test "ra8_mpc_read_pfs: NULL out rejected" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_mpc.ra8_mpc_read_pfs(c.k_ra8_port_0, 0, null));
}

test "ra8_mpc_read_pfs: round-trip" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, hal_mpc.ra8_mpc_set_analog(c.k_ra8_port_0, 2));
    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_mpc.ra8_mpc_read_pfs(c.k_ra8_port_0, 2, &v));
    try std.testing.expectEqual(@as(u32, soc.pfs.k_ra8_pfs_mask_asel), v);
}

test "ra8_mpc: bounds checks" {
    c.ra8_fake_mmap_reset();

    const bad_port: c.ra8_port_t = c.k_ra8_port_max + 1;
    const bad_pin: c.ra8_pin_t = c.k_ra8_pin_max + 1;
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        hal_mpc.ra8_mpc_set_gpio(bad_port, 0, hal_mpc.k_ra8_mpc_dir_input),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        hal_mpc.ra8_mpc_set_gpio(c.k_ra8_port_0, bad_pin, hal_mpc.k_ra8_mpc_dir_input),
    );

    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_port, hal_mpc.ra8_mpc_set_analog(bad_port, 0));
    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_pin, hal_mpc.ra8_mpc_set_irq(c.k_ra8_port_0, bad_pin));
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        hal_mpc.ra8_mpc_set_pull(bad_port, 0, hal_mpc.k_ra8_mpc_pull_off),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        hal_mpc.ra8_mpc_set_open_drain(c.k_ra8_port_0, bad_pin, false),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_port,
        hal_mpc.ra8_mpc_route_peripheral(bad_port, 0, hal_mpc.k_ra8_mpc_psel_gpio),
    );
    var v: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_gpio_invalid_pin, hal_mpc.ra8_mpc_read_pfs(c.k_ra8_port_0, bad_pin, &v));
}

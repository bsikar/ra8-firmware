// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_etha_tas.c`.

const std = @import("std");
const c = @import("misc_part2_eth_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_etha_tas_test_gsr_bit: u32 = 28;
const k_etha_tas_test_gate_ns: u32 = 4242;

fn internalPrep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn internalConfigModeCfg() hal.etha.Config {
    return .{
        .initial_mode = soc.etha.k_ra8_etha_opc_config,
        .eaeie0_mask = 0,
        .eaeie1_mask = 0,
        .eaeie2_mask = 0,
    };
}

test "etha tas schedule + enable" {
    internalPrep();
    const cfg = internalConfigModeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    const entries = [_]hal.etha.TasEntry{
        .{ .gate_time_ns = 1000, .gate_open = true },
        .{ .gate_time_ns = 2000, .gate_open = false },
    };
    var queues: [soc.etha.k_ra8_etha_tc_count]hal.etha.TasQueue = @splat(std.mem.zeroes(hal.etha.TasQueue));
    queues[soc.etha.k_ra8_etha_tc_7].entries = &entries;
    queues[soc.etha.k_ra8_etha_tc_7].count = 2;

    try std.testing.expectEqual(
        c.k_ra8_ok,
        hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, &queues, 0x80, 100000, 0xCAFEBABEDEADBEEF),
    );
    const etha = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), etha.*.EATASCSTC0);
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), etha.*.EATASCSTC1);
    try std.testing.expectEqual(@as(u32, 100000), etha.*.EATASCTC);
    try std.testing.expectEqual(@as(u32, 0x80), etha.*.EATASIGSC);
    try std.testing.expectEqual(@as(u32, 2), etha.*.EATASENC[soc.etha.k_ra8_etha_tc_7]);
    try std.testing.expectEqual(@as(u32, 0), etha.*.EATASENC[soc.etha.k_ra8_etha_tc_0]);
    try std.testing.expectEqual(@as(u32, 1), etha.*.EATASGL0);
    try std.testing.expectEqual(@as(u32, 2000), etha.*.EATASGL1);
    try std.testing.expectEqual(@as(u32, 0), (etha.*.EATASC >> 1) & 1);
    try std.testing.expectEqual(@as(u32, 1), (etha.*.EATASC >> 0) & 1);
}

test "etha tas live reprogram + enable" {
    internalPrep();
    const cfg = internalConfigModeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    const entries = [_]hal.etha.TasEntry{
        .{ .gate_time_ns = 1000, .gate_open = true },
        .{ .gate_time_ns = 2000, .gate_open = false },
    };
    var queues: [soc.etha.k_ra8_etha_tc_count]hal.etha.TasQueue = @splat(std.mem.zeroes(hal.etha.TasQueue));
    queues[soc.etha.k_ra8_etha_tc_7].entries = &entries;
    queues[soc.etha.k_ra8_etha_tc_7].count = 2;

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, &queues, 0x80, 100000, 0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, &queues, 0x01, 200000, 0));

    const etha = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 1), (etha.*.EATASC >> 1) & 1);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_enable_tas(soc.etha.k_ra8_etha_port_0, 1));
    try std.testing.expectEqual(@as(u32, 1), (etha.*.EATASC >> 0) & 1);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_enable_tas(soc.etha.k_ra8_etha_port_0, 0));
    try std.testing.expectEqual(@as(u32, 0), (etha.*.EATASC >> 0) & 1);
}

test "etha tas schedule rejects bad input" {
    internalPrep();
    const cfg = internalConfigModeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    var queues: [soc.etha.k_ra8_etha_tc_count]hal.etha.TasQueue = @splat(std.mem.zeroes(hal.etha.TasQueue));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, null, 0, 0, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_tas_schedule(@intCast(soc.etha.k_ra8_etha_port_count), &queues, 0, 0, 0),
    );

    queues[soc.etha.k_ra8_etha_tc_1].count = 1;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, &queues, 0, 0, 0),
    );

    const too_long = [_]hal.etha.TasEntry{
        .{ .gate_time_ns = 0x10000000, .gate_open = true },
    };
    queues[soc.etha.k_ra8_etha_tc_1].entries = &too_long;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, &queues, 0, 0, 0),
    );

    const fine = [_]hal.etha.TasEntry{
        .{ .gate_time_ns = 1, .gate_open = true },
    };
    queues[soc.etha.k_ra8_etha_tc_1].entries = &fine;
    queues[soc.etha.k_ra8_etha_tc_1].count = @intCast(soc.etha.k_ra8_etha_tas_entries_max + 1);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, &queues, 0, 0, 0),
    );
    try std.testing.expectEqual(@as(u32, 0), soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0).*.EATASCTC);
}

test "etha tas entry read back" {
    internalPrep();
    const cfg = internalConfigModeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    const etha = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    etha.*.EATASGRR = (@as(u32, 1) << k_etha_tas_test_gsr_bit) | k_etha_tas_test_gate_ns;
    var got = std.mem.zeroes(hal.etha.TasEntry);
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_read_tas_entry(soc.etha.k_ra8_etha_port_0, 7, &got));
    try std.testing.expectEqual(k_etha_tas_test_gate_ns, got.gate_time_ns);
    try std.testing.expect(got.gate_open);
    try std.testing.expectEqual(@as(u32, 7), etha.*.EATASGR);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.etha.ra8_etha_read_tas_entry(soc.etha.k_ra8_etha_port_0, 0, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_read_tas_entry(@intCast(soc.etha.k_ra8_etha_port_count), 0, &got),
    );
}

test "etha tas ram reset" {
    internalPrep();
    const cfg = internalConfigModeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_tas_ram_reset(soc.etha.k_ra8_etha_port_0));
    const etha = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(@as(u32, 1), etha.*.EATASRIRM & 1);

    const reg_ptr: *const volatile anyopaque = @ptrCast(&etha.*.EATASRIRM);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(reg_ptr));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.etha.ra8_etha_tas_ram_reset(soc.etha.k_ra8_etha_port_0));
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        hal.etha.ra8_etha_tas_ram_reset(@intCast(soc.etha.k_ra8_etha_port_count)),
    );
}

test "etha tas schedule honours TASCI" {
    internalPrep();
    const cfg = internalConfigModeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    const etha = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    etha.*.EATASC = @as(u32, 1) << @intCast(soc.etha.k_ra8_etha_eatasc_tasci_pos);
    var queues: [soc.etha.k_ra8_etha_tc_count]hal.etha.TasQueue = @splat(std.mem.zeroes(hal.etha.TasQueue));
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, &queues, 0, 1234, 0),
    );
    try std.testing.expectEqual(@as(u32, 0), etha.*.EATASCTC);
}

test "etha tas flow timeouts" {
    internalPrep();
    const cfg = internalConfigModeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, hal.etha.ra8_etha_init(soc.etha.k_ra8_etha_port_0, &cfg));

    const entries = [_]hal.etha.TasEntry{
        .{ .gate_time_ns = 1000, .gate_open = true },
    };
    var queues: [soc.etha.k_ra8_etha_tc_count]hal.etha.TasQueue = @splat(std.mem.zeroes(hal.etha.TasQueue));
    queues[soc.etha.k_ra8_etha_tc_0].entries = &entries;
    queues[soc.etha.k_ra8_etha_tc_0].count = 1;

    const etha = soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(@ptrCast(&etha.*.EATASGLR)));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        hal.etha.ra8_etha_set_tas_schedule(soc.etha.k_ra8_etha_port_0, &queues, 0, 4321, 0),
    );
    try std.testing.expectEqual(@as(u32, 0), (etha.*.EATASC >> 0) & 1);
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(@ptrCast(&etha.*.EATASGRR)));
    var got = std.mem.zeroes(hal.etha.TasEntry);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.etha.ra8_etha_read_tas_entry(soc.etha.k_ra8_etha_port_0, 0, &got));
    c.ra8_fake_mmio_reset();
}

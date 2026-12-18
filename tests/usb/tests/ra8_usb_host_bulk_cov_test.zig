//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage unit tests for the USB host-mode bulk engine
//! (libs/ra8_hal/src/internal/usb_host_bulk.zig).
//! Drives ra8_usb_host_set_target, ra8_usb_host_pipe_setup,
//! ra8_usb_host_bulk_out, ra8_usb_host_bulk_in, and ra8_usb_host_line_state
//! against ra8_fake_mmap + ra8_fake_mmio.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_t_payload_b2: u16 = 0x30;
const k_t_payload_b3: u16 = 0x40;
const k_t_got_unset: u16 = 0xFFFF;

const k_thb_pipe: u16 = 1;
const k_thb_pipe_zero: u16 = 0;
const k_thb_pipe_hi: u16 = 99;
const k_thb_dev_addr: u16 = 5;
const k_thb_dev_addr_hi: u16 = 200;
const k_thb_ep: u16 = 1;
const k_thb_ep_zero: u16 = 0;
const k_thb_ep_hi: u16 = 99;
const k_thb_mps: u16 = 64;
const k_thb_mps_zero: u16 = 0;
const k_thb_mps_hi: u16 = 9999;
const k_thb_speed_bogus: u16 = 9;
const k_thb_dtln_short: u16 = 8;
const k_thb_room_small: u16 = 4;
const k_thb_len_ok: u16 = 4;
const k_thb_len_too_big: u16 = 2000;
const k_thb_lnst_j: u16 = 1;
const k_thb_cfifo_seed: u16 = 0xBBAA;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
}

fn pipeBit(pipe_num: u8) u16 {
    return @as(u16, 1) << @intCast(pipe_num);
}

fn thbSetup(speed: c.ra8_usb_speed_t, pipe: u8, dev: u8, ep: u8, mps: u16) c.ra8_err_t {
    return c.ra8_usb_host_pipe_setup(speed, pipe, dev, ep, false, mps);
}

test "ra8_usb_host_set_target rejects bad speed / addr, applies DEVSEL" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_set_target(@intCast(k_thb_speed_bogus), @intCast(k_thb_dev_addr)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_set_target(c.k_ra8_usb_speed_fs, @intCast(k_thb_dev_addr_hi)),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_set_target(c.k_ra8_usb_speed_fs, @intCast(k_thb_dev_addr)),
    );
    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(
        k_thb_dev_addr,
        (reg.*.DCPMAXP >> @intCast(hal.usb.devsel_shift)) & @as(u16, @intCast(hal.usb.devsel_field_mask)),
    );
}

test "ra8_usb_host_pipe_setup validates every argument field" {
    prep();

    const pipe: u8 = @intCast(k_thb_pipe);
    const dev: u8 = @intCast(k_thb_dev_addr);
    const ep: u8 = @intCast(k_thb_ep);
    const mps: u16 = k_thb_mps;

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(@intCast(k_thb_speed_bogus), pipe, dev, ep, mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe_zero), dev, ep, mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe_hi), dev, ep, mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, @intCast(k_thb_dev_addr_hi), ep, mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, dev, @intCast(k_thb_ep_zero), mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, dev, @intCast(k_thb_ep_hi), mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, dev, ep, k_thb_mps_zero));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, dev, ep, k_thb_mps_hi));
}

test "ra8_usb_host_pipe_setup configures a bulk pipe and clears status" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_pipe_setup(
            c.k_ra8_usb_speed_fs,
            @intCast(k_thb_pipe),
            @intCast(k_thb_dev_addr),
            @intCast(k_thb_ep),
            true,
            k_thb_mps,
        ),
    );

    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(@as(u16, 0), reg.*.PIPESEL);
    try std.testing.expectEqual(k_thb_ep, reg.*.PIPECFG & @as(u16, @intCast(soc.usb.k_ra8_pipecfg_epnum_mask)));
    try std.testing.expect((reg.*.PIPECFG & @as(u16, @intCast(soc.usb.k_ra8_pipecfg_type_mask))) == @as(u16, @intCast(soc.usb.k_ra8_pipecfg_type_bulk)));
    try std.testing.expectEqual(k_thb_mps, reg.*.PIPEMAXP & @as(u16, @intCast(hal.usb.pipemaxp_mxps)));
    const pbit = pipeBit(@intCast(k_thb_pipe));
    try std.testing.expectEqual(@as(u16, 0), reg.*.BRDYSTS & pbit);
    try std.testing.expectEqual(@as(u16, 0), reg.*.BEMPSTS & pbit);
}

test "ra8_usb_host_bulk_out rejects bad pointer / speed / pipe / length" {
    prep();

    var data = [k_thb_len_ok]u8{ 1, 2, 3, 4 };

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), null, k_thb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_out(@intCast(k_thb_speed_bogus), @intCast(k_thb_pipe), &data, k_thb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe_zero), &data, k_thb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe_hi), &data, k_thb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &data, k_thb_len_too_big),
    );
}

test "ra8_usb_host_bulk_out arms BEMP then times out with no BEMP event" {
    prep();

    var data = [k_thb_len_ok]u8{ 0x10, 0x20, @intCast(k_t_payload_b2), @intCast(k_t_payload_b3) };

    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &data, k_thb_len_ok),
    );

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(k_thb_pipe));
    try std.testing.expect((reg.*.BEMPENB & pbit) != 0);
}

test "ra8_usb_host_bulk_in rejects bad pointers / speed / pipe / unconfigured pipe" {
    prep();

    var buf: [k_thb_mps]u8 = @splat(0);
    var got: u16 = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), null, k_thb_mps, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &buf, k_thb_mps, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_in(@intCast(k_thb_speed_bogus), @intCast(k_thb_pipe), &buf, k_thb_mps, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe_zero), &buf, k_thb_mps, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe_hi), &buf, k_thb_mps, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &buf, k_thb_mps, &got),
    );
}

test "ra8_usb_host_bulk_in consumes one short packet and ends the transfer" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(k_thb_pipe));
    reg.*.PIPEMAXP = k_thb_mps;
    reg.*.BRDYSTS = pbit;
    reg.*.CFIFOCTR = k_thb_dtln_short;
    reg.*.CFIFO = k_thb_cfifo_seed;

    var buf: [k_thb_mps]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &buf, k_thb_mps, &got),
    );
    try std.testing.expectEqual(k_thb_dtln_short, got);
    try std.testing.expectEqual(@as(u16, 0), reg.*.BRDYSTS & pbit);
}

test "ra8_usb_host_bulk_in clamps a packet larger than the destination" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(k_thb_pipe));
    reg.*.PIPEMAXP = k_thb_mps;
    reg.*.BRDYSTS = pbit;
    reg.*.CFIFOCTR = k_thb_dtln_short;
    reg.*.CFIFO = k_thb_cfifo_seed;

    var buf: [k_thb_room_small]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &buf, k_thb_room_small, &got),
    );
    try std.testing.expectEqual(k_thb_room_small, got);
}

test "ra8_usb_host_bulk_in releases a zero-length packet and ends" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(k_thb_pipe));
    reg.*.PIPEMAXP = k_thb_mps;
    reg.*.BRDYSTS = pbit;
    reg.*.CFIFOCTR = 0;

    var buf: [k_thb_mps]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &buf, k_thb_mps, &got),
    );
    try std.testing.expectEqual(@as(u16, 0), got);
    try std.testing.expect((reg.*.CFIFOCTR & @as(u16, @intCast(soc.usb.k_ra8_fifoctr_bclr))) != 0);
}

test "ra8_usb_host_bulk_in times out when no packet ever arrives" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    reg.*.PIPEMAXP = k_thb_mps;
    reg.*.BRDYSTS = 0;

    var buf: [k_thb_mps]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &buf, k_thb_mps, &got),
    );
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_host_bulk_in surfaces the rx-packet FRDY timeout" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(k_thb_pipe));
    reg.*.PIPEMAXP = k_thb_mps;
    reg.*.BRDYSTS = pbit;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.CFIFOCTR));

    var buf: [k_thb_mps]u8 = @splat(0);
    var got: u16 = k_t_got_unset;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &buf, k_thb_mps, &got),
    );
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_host_bulk_in ends when the destination buffer fills" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(k_thb_pipe));
    reg.*.PIPEMAXP = k_thb_room_small;
    reg.*.BRDYSTS = pbit;
    reg.*.CFIFOCTR = k_thb_room_small;
    reg.*.CFIFO = k_thb_cfifo_seed;

    var buf: [k_thb_room_small]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(k_thb_pipe), &buf, k_thb_room_small, &got),
    );
    try std.testing.expectEqual(k_thb_room_small, got);
}

test "ra8_usb_host_line_state returns 0 for bad speed, LNST otherwise" {
    prep();

    try std.testing.expectEqual(@as(u16, 0), c.ra8_usb_host_line_state(@intCast(k_thb_speed_bogus)));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.SYSSTS0 = k_thb_lnst_j;
    try std.testing.expectEqual(k_thb_lnst_j, c.ra8_usb_host_line_state(c.k_ra8_usb_speed_fs));
}

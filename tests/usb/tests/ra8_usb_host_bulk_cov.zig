//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage unit tests for the USB host-mode bulk engine
//! (libs/hal/ra8_hal/src/internal/usb_host_bulk.zig).
//! Drives ra8_usb_host_set_target, ra8_usb_host_pipe_setup,
//! ra8_usb_host_bulk_out, ra8_usb_host_bulk_in, and ra8_usb_host_line_state
//! against ra8_fake_mmap + ra8_fake_mmio.

const std = @import("std");
const c = @import("usb_api");
const soc = @import("ra8_regs");
const hal = @import("ra8_hal");

const t_payload_b2: u16 = 0x30;
const t_payload_b3: u16 = 0x40;
const t_got_unset: u16 = 0xFFFF;

const thb_pipe: u16 = 1;
const thb_pipe_zero: u16 = 0;
const thb_pipe_hi: u16 = 99;
const thb_dev_addr: u16 = 5;
const thb_dev_addr_hi: u16 = 200;
const thb_ep: u16 = 1;
const thb_ep_zero: u16 = 0;
const thb_ep_hi: u16 = 99;
const thb_mps: u16 = 64;
const thb_mps_zero: u16 = 0;
const thb_mps_hi: u16 = 9999;
const thb_speed_bogus: u16 = 9;
const thb_dtln_short: u16 = 8;
const thb_room_small: u16 = 4;
const thb_len_ok: u16 = 4;
const thb_len_too_big: u16 = 2000;
const thb_lnst_j: u16 = 1;
const thb_cfifo_seed: u16 = 0xBBAA;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
}

fn pipeBit(pipe_num: u8) u16 {
    return @as(u16, 1) << @intCast(pipe_num);
}

fn thbSetup(speed: c.Ra8UsbSpeed, pipe: u8, dev: u8, ep: u8, mps: u16) c.Ra8Err {
    return c.ra8_usb_host_pipe_setup(speed, pipe, dev, ep, false, mps);
}

test "ra8_usb_host_set_target rejects bad speed / addr, applies DEVSEL" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_set_target(@intCast(thb_speed_bogus), @intCast(thb_dev_addr)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_set_target(c.k_ra8_usb_speed_fs, @intCast(thb_dev_addr_hi)),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_set_target(c.k_ra8_usb_speed_fs, @intCast(thb_dev_addr)),
    );
    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(
        thb_dev_addr,
        (reg.*.DCPMAXP >> @intCast(hal.usb.devsel_shift)) & @as(u16, @intCast(hal.usb.devsel_field_mask)),
    );
}

test "ra8_usb_host_pipe_setup validates every argument field" {
    prep();

    const pipe: u8 = @intCast(thb_pipe);
    const dev: u8 = @intCast(thb_dev_addr);
    const ep: u8 = @intCast(thb_ep);
    const mps: u16 = thb_mps;

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(@intCast(thb_speed_bogus), pipe, dev, ep, mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, @intCast(thb_pipe_zero), dev, ep, mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, @intCast(thb_pipe_hi), dev, ep, mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, @intCast(thb_dev_addr_hi), ep, mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, dev, @intCast(thb_ep_zero), mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, dev, @intCast(thb_ep_hi), mps));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, dev, ep, thb_mps_zero));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, thbSetup(c.k_ra8_usb_speed_fs, pipe, dev, ep, thb_mps_hi));
}

test "ra8_usb_host_pipe_setup configures a bulk pipe and clears status" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_pipe_setup(
            c.k_ra8_usb_speed_fs,
            @intCast(thb_pipe),
            @intCast(thb_dev_addr),
            @intCast(thb_ep),
            true,
            thb_mps,
        ),
    );

    const reg = soc.usb.ra8_usb_fs();
    try std.testing.expectEqual(@as(u16, 0), reg.*.PIPESEL);
    try std.testing.expectEqual(thb_ep, reg.*.PIPECFG & @as(u16, @intCast(soc.usb.k_ra8_pipecfg_epnum_mask)));
    try std.testing.expect((reg.*.PIPECFG & @as(u16, @intCast(soc.usb.k_ra8_pipecfg_type_mask))) == @as(u16, @intCast(soc.usb.k_ra8_pipecfg_type_bulk)));
    try std.testing.expectEqual(thb_mps, reg.*.PIPEMAXP & @as(u16, @intCast(hal.usb.pipemaxp_mxps)));
    const pbit = pipeBit(@intCast(thb_pipe));
    try std.testing.expectEqual(@as(u16, 0), reg.*.BRDYSTS & pbit);
    try std.testing.expectEqual(@as(u16, 0), reg.*.BEMPSTS & pbit);
}

test "ra8_usb_host_bulk_out rejects bad pointer / speed / pipe / length" {
    prep();

    var data = [thb_len_ok]u8{ 1, 2, 3, 4 };

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), null, thb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_out(@intCast(thb_speed_bogus), @intCast(thb_pipe), &data, thb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(thb_pipe_zero), &data, thb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(thb_pipe_hi), &data, thb_len_ok),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &data, thb_len_too_big),
    );
}

test "ra8_usb_host_bulk_out arms BEMP then times out with no BEMP event" {
    prep();

    var data = [thb_len_ok]u8{ 0x10, 0x20, @intCast(t_payload_b2), @intCast(t_payload_b3) };

    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_bulk_out(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &data, thb_len_ok),
    );

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(thb_pipe));
    try std.testing.expect((reg.*.BEMPENB & pbit) != 0);
}

test "ra8_usb_host_bulk_in rejects bad pointers / speed / pipe / unconfigured pipe" {
    prep();

    var buf: [thb_mps]u8 = @splat(0);
    var got: u16 = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), null, thb_mps, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &buf, thb_mps, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_in(@intCast(thb_speed_bogus), @intCast(thb_pipe), &buf, thb_mps, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe_zero), &buf, thb_mps, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe_hi), &buf, thb_mps, &got),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &buf, thb_mps, &got),
    );
}

test "ra8_usb_host_bulk_in consumes one short packet and ends the transfer" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(thb_pipe));
    reg.*.PIPEMAXP = thb_mps;
    reg.*.BRDYSTS = pbit;
    reg.*.CFIFOCTR = thb_dtln_short;
    reg.*.CFIFO = thb_cfifo_seed;

    var buf: [thb_mps]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &buf, thb_mps, &got),
    );
    try std.testing.expectEqual(thb_dtln_short, got);
    try std.testing.expectEqual(@as(u16, 0), reg.*.BRDYSTS & pbit);
}

test "ra8_usb_host_bulk_in clamps a packet larger than the destination" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(thb_pipe));
    reg.*.PIPEMAXP = thb_mps;
    reg.*.BRDYSTS = pbit;
    reg.*.CFIFOCTR = thb_dtln_short;
    reg.*.CFIFO = thb_cfifo_seed;

    var buf: [thb_room_small]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &buf, thb_room_small, &got),
    );
    try std.testing.expectEqual(thb_room_small, got);
}

test "ra8_usb_host_bulk_in releases a zero-length packet and ends" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(thb_pipe));
    reg.*.PIPEMAXP = thb_mps;
    reg.*.BRDYSTS = pbit;
    reg.*.CFIFOCTR = 0;

    var buf: [thb_mps]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &buf, thb_mps, &got),
    );
    try std.testing.expectEqual(@as(u16, 0), got);
    try std.testing.expect((reg.*.CFIFOCTR & @as(u16, @intCast(soc.usb.k_ra8_fifoctr_bclr))) != 0);
}

test "ra8_usb_host_bulk_in times out when no packet ever arrives" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    reg.*.PIPEMAXP = thb_mps;
    reg.*.BRDYSTS = 0;

    var buf: [thb_mps]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &buf, thb_mps, &got),
    );
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_host_bulk_in surfaces the rx-packet FRDY timeout" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(thb_pipe));
    reg.*.PIPEMAXP = thb_mps;
    reg.*.BRDYSTS = pbit;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&reg.*.CFIFOCTR));

    var buf: [thb_mps]u8 = @splat(0);
    var got: u16 = t_got_unset;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &buf, thb_mps, &got),
    );
    try std.testing.expectEqual(@as(u16, 0), got);
}

test "ra8_usb_host_bulk_in ends when the destination buffer fills" {
    prep();

    const reg = soc.usb.ra8_usb_fs();
    const pbit = pipeBit(@intCast(thb_pipe));
    reg.*.PIPEMAXP = thb_room_small;
    reg.*.BRDYSTS = pbit;
    reg.*.CFIFOCTR = thb_room_small;
    reg.*.CFIFO = thb_cfifo_seed;

    var buf: [thb_room_small]u8 = @splat(0);
    var got: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_bulk_in(c.k_ra8_usb_speed_fs, @intCast(thb_pipe), &buf, thb_room_small, &got),
    );
    try std.testing.expectEqual(thb_room_small, got);
}

test "ra8_usb_host_line_state returns 0 for bad speed, LNST otherwise" {
    prep();

    try std.testing.expectEqual(@as(u16, 0), c.ra8_usb_host_line_state(@intCast(thb_speed_bogus)));

    const reg = soc.usb.ra8_usb_fs();
    reg.*.SYSSTS0 = thb_lnst_j;
    try std.testing.expectEqual(thb_lnst_j, c.ra8_usb_host_line_state(c.k_ra8_usb_speed_fs));
}

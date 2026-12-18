//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Black-box line-coverage tests for the USB host control-transfer engine
//! (libs/ra8_hal/src/ra8_usb_host_ctrl.c).

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_t_out_b4: u8 = 5;
const k_t_out_b6: u8 = 7;
const k_t_out_b8: u8 = 9;
const k_t_out_b9: u8 = 10;
const k_t_short_b0: u8 = 0xA1;
const k_t_short_b1: u8 = 0xB2;
const k_t_short_b2: u8 = 0xC3;
const k_t_rx_poison: u16 = 0xFFFF;

const k_thc_speed_bogus: u16 = 9;
const k_thc_sack_bit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_int1_bit_sack);
const k_thc_sign_bit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_int1_bit_sign);
const k_thc_sureq_bit: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_dcpctr_bit_sureq);
const k_thc_dcp_bit: u16 = hal.usb.dcp_pipe0_bit;
const k_thc_dir_in: u8 = hal.usb.setup_dir_in;
const k_thc_dir_out: u8 = 0;
const k_thc_mps_dcp: u16 = 64;
const k_thc_mps_multi: u16 = 4;
const k_thc_wlen_out: u16 = 10;
const k_thc_wlen_step1: u16 = 3;
const k_thc_wlen_in: u16 = 64;
const k_thc_buf_in: u16 = 8;
const k_thc_dtln: u16 = 4;
const k_thc_cap: u16 = 8;
const k_thc_cfifo_seed: u16 = 0xBBAA;
const k_thc_breq_out: u8 = 0x09;
const k_thc_breq_in: u8 = 0x06;

const k_thc_stage_begin: u8 = 0;
const k_thc_stage_data_in: u8 = 2;
const k_thc_stage_data_pkt: u8 = 3;
const k_thc_stage_status: u8 = 5;
const k_thc_stage_done: u8 = 6;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
}

test "control_xfer rejects NULL setup and a bogus speed" {
    prep();

    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    var buf: [k_thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, null, &buf, k_thc_buf_in, &rx),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_host_control_xfer(@intCast(k_thc_speed_bogus), &setup, &buf, k_thc_buf_in, &rx),
    );
}

test "control_xfer surfaces the SETUP SIGN error and timeout legs" {
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_thc_dir_in;
    setup.b_request = k_thc_breq_in;
    setup.w_length = k_thc_buf_in;
    var buf: [k_thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sign_bit;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.INTSTS1));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_error,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &setup, &buf, k_thc_buf_in, &rx),
    );
    try std.testing.expectEqual(k_thc_stage_begin, c.ra8_usb_host_ctrl_stage());

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.INTSTS1));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &setup, &buf, k_thc_buf_in, &rx),
    );
}

test "control_xfer aborts busy when DCPCTR.SUREQ is already set (FS + HS)" {
    var setup = std.mem.zeroes(c.ra8_usb_setup_t);
    setup.bm_request_type = k_thc_dir_in;
    setup.b_request = k_thc_breq_in;
    setup.w_length = k_thc_buf_in;
    var buf: [k_thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;

    prep();
    soc.usb.ra8_usb_fs().*.DCPCTR = k_thc_sureq_bit;
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &setup, &buf, k_thc_buf_in, &rx),
    );

    prep();
    soc.usb.ra8_usb_hs().*.DCPCTR = k_thc_sureq_bit;
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_hs, &setup, &buf, k_thc_buf_in, &rx),
    );
}

fn thcVectorWriteData(data: [*]u8) !void {
    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sack_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = k_thc_mps_multi;
    var wr = std.mem.zeroes(c.ra8_usb_setup_t);
    wr.bm_request_type = k_thc_dir_out;
    wr.b_request = k_thc_breq_out;
    wr.w_length = k_thc_wlen_out;
    var rx: u16 = k_t_rx_poison;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &wr, data, k_thc_wlen_out, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);
    try std.testing.expectEqual(k_thc_stage_status, c.ra8_usb_host_ctrl_stage());
}

fn thcVectorRead() !void {
    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sack_bit;
    soc.usb.ra8_usb_fs().*.NRDYSTS = k_thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = k_thc_mps_dcp;
    var rd = std.mem.zeroes(c.ra8_usb_setup_t);
    rd.bm_request_type = k_thc_dir_in;
    rd.b_request = k_thc_breq_in;
    rd.w_length = k_thc_wlen_in;
    var inbuf: [k_thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &rd, &inbuf, k_thc_buf_in, &rx),
    );
    try std.testing.expectEqual(k_thc_stage_data_in, c.ra8_usb_host_ctrl_stage());
}

test "control_xfer DATA-phase direction MC/DC (write / no-data / read / null)" {
    var data = [k_thc_wlen_out]u8{ 1, 2, 3, 4, k_t_out_b4, 6, k_t_out_b6, 8, k_t_out_b8, k_t_out_b9 };
    var rx: u16 = 0;

    try thcVectorWriteData(&data);

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sack_bit;
    var nd = std.mem.zeroes(c.ra8_usb_setup_t);
    nd.bm_request_type = k_thc_dir_in;
    nd.b_request = k_thc_breq_in;
    nd.w_length = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &nd, &data, 0, &rx),
    );
    try std.testing.expectEqual(k_thc_stage_status, c.ra8_usb_host_ctrl_stage());

    try thcVectorRead();

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sack_bit;
    var wn = std.mem.zeroes(c.ra8_usb_setup_t);
    wn.bm_request_type = k_thc_dir_out;
    wn.b_request = k_thc_breq_out;
    wn.w_length = k_thc_wlen_out;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &wn, null, 0, &rx),
    );
    try std.testing.expectEqual(k_thc_stage_status, c.ra8_usb_host_ctrl_stage());
}

test "control_xfer DATA-OUT falls back to step==1 when DCPMAXP.MXPS is 0" {
    prep();

    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sack_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = 0;

    var wr = std.mem.zeroes(c.ra8_usb_setup_t);
    wr.bm_request_type = k_thc_dir_out;
    wr.b_request = k_thc_breq_out;
    wr.w_length = k_thc_wlen_step1;
    var data = [k_thc_wlen_step1]u8{ k_t_short_b0, k_t_short_b1, k_t_short_b2 };
    var rx: u16 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &wr, &data, k_thc_wlen_step1, &rx),
    );
}

test "control_xfer control-READ completes through the OUT-ZLP status stage" {
    var buf: [k_thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sack_bit;
    soc.usb.ra8_usb_fs().*.BRDYSTS = k_thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = k_thc_mps_dcp;
    var rd = std.mem.zeroes(c.ra8_usb_setup_t);
    rd.bm_request_type = k_thc_dir_in;
    rd.b_request = k_thc_breq_in;
    rd.w_length = k_thc_buf_in;
    rx = k_t_rx_poison;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &rd, &buf, k_thc_buf_in, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);
    try std.testing.expectEqual(k_thc_stage_done, c.ra8_usb_host_ctrl_stage());

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sack_bit;
    soc.usb.ra8_usb_fs().*.BRDYSTS = k_thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = k_thc_mps_dcp;
    var rd0 = std.mem.zeroes(c.ra8_usb_setup_t);
    rd0.bm_request_type = k_thc_dir_in;
    rd0.b_request = k_thc_breq_in;
    rd0.w_length = k_thc_buf_in;
    rx = k_t_rx_poison;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &rd0, &buf, 0, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);
    try std.testing.expectEqual(k_thc_stage_done, c.ra8_usb_host_ctrl_stage());
}

test "control_xfer DATA-IN drain surfaces the FRDY timeout leg" {
    prep();

    var buf: [k_thc_buf_in]u8 = @splat(0);
    var rx: u16 = k_t_rx_poison;
    soc.usb.ra8_usb_fs().*.INTSTS1 = k_thc_sack_bit;
    soc.usb.ra8_usb_fs().*.BRDYSTS = k_thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = k_thc_mps_dcp;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.CFIFOCTR));

    var rd = std.mem.zeroes(c.ra8_usb_setup_t);
    rd.bm_request_type = k_thc_dir_in;
    rd.b_request = k_thc_breq_in;
    rd.w_length = k_thc_buf_in;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_host_control_xfer(c.k_ra8_usb_speed_fs, &rd, &buf, k_thc_buf_in, &rx),
    );
    try std.testing.expectEqual(k_thc_stage_data_pkt, c.ra8_usb_host_ctrl_stage());
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.k_ra8_pid_nak)),
        soc.usb.ra8_usb_fs().*.DCPCTR & @as(u16, @intCast(soc.usb.k_ra8_pid_mask)),
    );
}

test "dcp_out_arm rejects a bad speed and arms the DCP on FS + HS" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_dcp_out_arm(@intCast(k_thc_speed_bogus)));

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_dcp_out_arm(c.k_ra8_usb_speed_fs));
    try std.testing.expect((soc.usb.ra8_usb_fs().*.BRDYENB & k_thc_dcp_bit) != 0);
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.k_ra8_pid_buf)),
        soc.usb.ra8_usb_fs().*.DCPCTR & @as(u16, @intCast(soc.usb.k_ra8_pid_mask)),
    );

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_dcp_out_arm(c.k_ra8_usb_speed_hs));
    try std.testing.expect((soc.usb.ra8_usb_hs().*.BRDYENB & k_thc_dcp_bit) != 0);
}

test "dcp_out_read: arg-guard MC/DC + no-data / ZLP / DTLN drain legs" {
    var buf: [k_thc_cap]u8 = @splat(0);
    var rx: u16 = 0;

    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_dcp_out_read(@intCast(k_thc_speed_bogus), &buf, k_thc_cap, &rx),
    );

    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_dcp_out_read(c.k_ra8_usb_speed_fs, null, k_thc_cap, &rx),
    );

    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_dcp_out_read(c.k_ra8_usb_speed_fs, &buf, k_thc_cap, null),
    );

    prep();
    soc.usb.ra8_usb_fs().*.BRDYSTS = 0;
    rx = k_t_rx_poison;
    try std.testing.expectEqual(
        c.k_ra8_err_no_data,
        c.ra8_usb_dcp_out_read(c.k_ra8_usb_speed_fs, &buf, k_thc_cap, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);

    prep();
    soc.usb.ra8_usb_fs().*.BRDYSTS = k_thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.CFIFOCTR = 0;
    rx = k_t_rx_poison;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_dcp_out_read(c.k_ra8_usb_speed_fs, &buf, k_thc_cap, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);

    prep();
    soc.usb.ra8_usb_fs().*.BRDYSTS = k_thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.CFIFOCTR = k_thc_dtln;
    soc.usb.ra8_usb_fs().*.CFIFO = k_thc_cfifo_seed;
    rx = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_dcp_out_read(c.k_ra8_usb_speed_fs, &buf, k_thc_cap, &rx),
    );
    try std.testing.expectEqual(k_thc_dtln, rx);
    try std.testing.expectEqual(@as(u16, 0), soc.usb.ra8_usb_fs().*.BRDYSTS & k_thc_dcp_bit);
}

test "dcp_out_read surfaces the FRDY timeout leg" {
    prep();

    var buf: [k_thc_cap]u8 = @splat(0);
    var rx: u16 = k_t_rx_poison;
    soc.usb.ra8_usb_fs().*.BRDYSTS = k_thc_dcp_bit;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.CFIFOCTR));

    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_dcp_out_read(c.k_ra8_usb_speed_fs, &buf, k_thc_cap, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.k_ra8_pid_nak)),
        soc.usb.ra8_usb_fs().*.DCPCTR & @as(u16, @intCast(soc.usb.k_ra8_pid_mask)),
    );
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Black-box line-coverage tests for the USB host control-transfer engine
//! (libs/hal/ra8_hal/src/ra8_usb_host_ctrl).

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const t_out_b4: u8 = 5;
const t_out_b6: u8 = 7;
const t_out_b8: u8 = 9;
const t_out_b9: u8 = 10;
const t_short_b0: u8 = 0xA1;
const t_short_b1: u8 = 0xB2;
const t_short_b2: u8 = 0xC3;
const t_rx_poison: u16 = 0xFFFF;

const thc_speed_bogus: u16 = 9;
const thc_sack_bit: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_int1_bit_sack);
const thc_sign_bit: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_int1_bit_sign);
const thc_sureq_bit: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_dcpctr_bit_sureq);
const thc_dcp_bit: u16 = hal.usb.dcp_pipe0_bit;
const thc_dir_in: u8 = hal.usb.setup_dir_in;
const thc_dir_out: u8 = 0;
const thc_mps_dcp: u16 = 64;
const thc_mps_multi: u16 = 4;
const thc_wlen_out: u16 = 10;
const thc_wlen_step1: u16 = 3;
const thc_wlen_in: u16 = 64;
const thc_buf_in: u16 = 8;
const thc_dtln: u16 = 4;
const thc_cap: u16 = 8;
const thc_cfifo_seed: u16 = 0xBBAA;
const thc_breq_out: u8 = 0x09;
const thc_breq_in: u8 = 0x06;

const thc_stage_begin: u8 = 0;
const thc_stage_data_in: u8 = 2;
const thc_stage_data_pkt: u8 = 3;
const thc_stage_status: u8 = 5;
const thc_stage_done: u8 = 6;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
}

test "control_xfer rejects NULL setup and a bogus speed" {
    prep();

    var setup: hal.usb.Setup = .{};
    var buf: [thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;

    try std.testing.expectEqual(
        fw_err.null_ptr,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, null, &buf, thc_buf_in, &rx),
    );
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_host_control_xfer(@intCast(thc_speed_bogus), &setup, &buf, thc_buf_in, &rx),
    );
}

test "control_xfer surfaces the SETUP SIGN error and timeout legs" {
    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = thc_dir_in;
    setup.b_request = thc_breq_in;
    setup.w_length = thc_buf_in;
    var buf: [thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sign_bit;
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.INTSTS1));
    try std.testing.expectEqual(
        fw_err.hw_error,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &setup, &buf, thc_buf_in, &rx),
    );
    try std.testing.expectEqual(thc_stage_begin, hal.abi.ra8_usb_host_ctrl_stage());

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = 0;
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.INTSTS1));
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &setup, &buf, thc_buf_in, &rx),
    );
}

test "control_xfer aborts busy when DCPCTR.SUREQ is already set (FS + HS)" {
    var setup: hal.usb.Setup = .{};
    setup.bm_request_type = thc_dir_in;
    setup.b_request = thc_breq_in;
    setup.w_length = thc_buf_in;
    var buf: [thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;

    prep();
    soc.usb.ra8_usb_fs().*.DCPCTR = thc_sureq_bit;
    try std.testing.expectEqual(
        fw_err.busy,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &setup, &buf, thc_buf_in, &rx),
    );

    prep();
    soc.usb.ra8_usb_hs().*.DCPCTR = thc_sureq_bit;
    try std.testing.expectEqual(
        fw_err.busy,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_hs, &setup, &buf, thc_buf_in, &rx),
    );
}

fn thcVectorWriteData(data: [*]u8) !void {
    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sack_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = thc_mps_multi;
    var wr: hal.usb.Setup = .{};
    wr.bm_request_type = thc_dir_out;
    wr.b_request = thc_breq_out;
    wr.w_length = thc_wlen_out;
    var rx: u16 = t_rx_poison;
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &wr, data, thc_wlen_out, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);
    try std.testing.expectEqual(thc_stage_status, hal.abi.ra8_usb_host_ctrl_stage());
}

fn thcVectorRead() !void {
    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sack_bit;
    soc.usb.ra8_usb_fs().*.NRDYSTS = thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = thc_mps_dcp;
    var rd: hal.usb.Setup = .{};
    rd.bm_request_type = thc_dir_in;
    rd.b_request = thc_breq_in;
    rd.w_length = thc_wlen_in;
    var inbuf: [thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &rd, &inbuf, thc_buf_in, &rx),
    );
    try std.testing.expectEqual(thc_stage_data_in, hal.abi.ra8_usb_host_ctrl_stage());
}

test "control_xfer DATA-phase direction MC/DC (write / no-data / read / null)" {
    var data = [thc_wlen_out]u8{ 1, 2, 3, 4, t_out_b4, 6, t_out_b6, 8, t_out_b8, t_out_b9 };
    var rx: u16 = 0;

    try thcVectorWriteData(&data);

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sack_bit;
    var nd: hal.usb.Setup = .{};
    nd.bm_request_type = thc_dir_in;
    nd.b_request = thc_breq_in;
    nd.w_length = 0;
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &nd, &data, 0, &rx),
    );
    try std.testing.expectEqual(thc_stage_status, hal.abi.ra8_usb_host_ctrl_stage());

    try thcVectorRead();

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sack_bit;
    var wn: hal.usb.Setup = .{};
    wn.bm_request_type = thc_dir_out;
    wn.b_request = thc_breq_out;
    wn.w_length = thc_wlen_out;
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &wn, null, 0, &rx),
    );
    try std.testing.expectEqual(thc_stage_status, hal.abi.ra8_usb_host_ctrl_stage());
}

test "control_xfer DATA-OUT falls back to step==1 when DCPMAXP.MXPS is 0" {
    prep();

    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sack_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = 0;

    var wr: hal.usb.Setup = .{};
    wr.bm_request_type = thc_dir_out;
    wr.b_request = thc_breq_out;
    wr.w_length = thc_wlen_step1;
    var data = [thc_wlen_step1]u8{ t_short_b0, t_short_b1, t_short_b2 };
    var rx: u16 = 0;
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &wr, &data, thc_wlen_step1, &rx),
    );
}

test "control_xfer control-READ completes through the OUT-ZLP status stage" {
    var buf: [thc_buf_in]u8 = @splat(0);
    var rx: u16 = 0;

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sack_bit;
    soc.usb.ra8_usb_fs().*.BRDYSTS = thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = thc_mps_dcp;
    var rd: hal.usb.Setup = .{};
    rd.bm_request_type = thc_dir_in;
    rd.b_request = thc_breq_in;
    rd.w_length = thc_buf_in;
    rx = t_rx_poison;
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &rd, &buf, thc_buf_in, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);
    try std.testing.expectEqual(thc_stage_done, hal.abi.ra8_usb_host_ctrl_stage());

    prep();
    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sack_bit;
    soc.usb.ra8_usb_fs().*.BRDYSTS = thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = thc_mps_dcp;
    var rd0: hal.usb.Setup = .{};
    rd0.bm_request_type = thc_dir_in;
    rd0.b_request = thc_breq_in;
    rd0.w_length = thc_buf_in;
    rx = t_rx_poison;
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &rd0, &buf, 0, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);
    try std.testing.expectEqual(thc_stage_done, hal.abi.ra8_usb_host_ctrl_stage());
}

test "control_xfer DATA-IN drain surfaces the FRDY timeout leg" {
    prep();

    var buf: [thc_buf_in]u8 = @splat(0);
    var rx: u16 = t_rx_poison;
    soc.usb.ra8_usb_fs().*.INTSTS1 = thc_sack_bit;
    soc.usb.ra8_usb_fs().*.BRDYSTS = thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.DCPMAXP = thc_mps_dcp;
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.CFIFOCTR));

    var rd: hal.usb.Setup = .{};
    rd.bm_request_type = thc_dir_in;
    rd.b_request = thc_breq_in;
    rd.w_length = thc_buf_in;
    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_host_control_xfer(hal.usb.speed_fs, &rd, &buf, thc_buf_in, &rx),
    );
    try std.testing.expectEqual(thc_stage_data_pkt, hal.abi.ra8_usb_host_ctrl_stage());
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.ra8_pid_nak)),
        soc.usb.ra8_usb_fs().*.DCPCTR & @as(u16, @intCast(soc.usb.ra8_pid_mask)),
    );
}

test "dcp_out_arm rejects a bad speed and arms the DCP on FS + HS" {
    prep();
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_dcp_out_arm(@intCast(thc_speed_bogus)));

    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_dcp_out_arm(hal.usb.speed_fs));
    try std.testing.expect((soc.usb.ra8_usb_fs().*.BRDYENB & thc_dcp_bit) != 0);
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.ra8_pid_buf)),
        soc.usb.ra8_usb_fs().*.DCPCTR & @as(u16, @intCast(soc.usb.ra8_pid_mask)),
    );

    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_dcp_out_arm(hal.usb.speed_hs));
    try std.testing.expect((soc.usb.ra8_usb_hs().*.BRDYENB & thc_dcp_bit) != 0);
}

test "dcp_out_read: arg-guard MC/DC + no-data / ZLP / DTLN drain legs" {
    var buf: [thc_cap]u8 = @splat(0);
    var rx: u16 = 0;

    prep();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_dcp_out_read(@intCast(thc_speed_bogus), &buf, thc_cap, &rx),
    );

    prep();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_dcp_out_read(hal.usb.speed_fs, null, thc_cap, &rx),
    );

    prep();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_dcp_out_read(hal.usb.speed_fs, &buf, thc_cap, null),
    );

    prep();
    soc.usb.ra8_usb_fs().*.BRDYSTS = 0;
    rx = t_rx_poison;
    try std.testing.expectEqual(
        fw_err.no_data,
        hal.abi.ra8_usb_dcp_out_read(hal.usb.speed_fs, &buf, thc_cap, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);

    prep();
    soc.usb.ra8_usb_fs().*.BRDYSTS = thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.CFIFOCTR = 0;
    rx = t_rx_poison;
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_dcp_out_read(hal.usb.speed_fs, &buf, thc_cap, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);

    prep();
    soc.usb.ra8_usb_fs().*.BRDYSTS = thc_dcp_bit;
    soc.usb.ra8_usb_fs().*.CFIFOCTR = thc_dtln;
    soc.usb.ra8_usb_fs().*.CFIFO = thc_cfifo_seed;
    rx = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_dcp_out_read(hal.usb.speed_fs, &buf, thc_cap, &rx),
    );
    try std.testing.expectEqual(thc_dtln, rx);
    try std.testing.expectEqual(@as(u16, 0), soc.usb.ra8_usb_fs().*.BRDYSTS & thc_dcp_bit);
}

test "dcp_out_read surfaces the FRDY timeout leg" {
    prep();

    var buf: [thc_cap]u8 = @splat(0);
    var rx: u16 = t_rx_poison;
    soc.usb.ra8_usb_fs().*.BRDYSTS = thc_dcp_bit;
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&soc.usb.ra8_usb_fs().*.CFIFOCTR));

    try std.testing.expectEqual(
        fw_err.hw_timeout,
        hal.abi.ra8_usb_dcp_out_read(hal.usb.speed_fs, &buf, thc_cap, &rx),
    );
    try std.testing.expectEqual(@as(u16, 0), rx);
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.usb.ra8_pid_nak)),
        soc.usb.ra8_usb_fs().*.DCPCTR & @as(u16, @intCast(soc.usb.ra8_pid_mask)),
    );
}

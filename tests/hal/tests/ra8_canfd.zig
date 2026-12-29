//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_canfd (RA8D2 CANFD driver).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const canfd_test_dlc_bad: u8 = 15;
const canfd_test_shift_dlc: u5 = 28;
const canfd_test_df0: u8 = 0x11;
const canfd_test_df1: u8 = 0x22;
const canfd_test_df2: u8 = 0x33;
const canfd_test_df3: u8 = 0x44;

const ra8_canfd_test_channel_0: u8 = 0;
const ra8_canfd_test_channel_1: u8 = 1;
const ra8_canfd_test_channel_bad: u8 = 2;

const ra8_test_bitrate_500k: u32 = 500000;
const ra8_test_bitrate_1m: u32 = 1000000;
const ra8_test_bitrate_250k: u32 = 250000;
const ra8_test_bitrate_zero: u32 = 0;
const ra8_test_bitrate_invalid: u32 = 999999;
const ra8_test_bitrate_bad_data: u32 = 1234567;
const ra8_test_ext_id: u32 = 0x1FABCDEF;
const ra8_test_std_id: u32 = 0x123;
const ra8_test_oversized_std_id: u32 = 0x800;
const ra8_test_invalid_ext_id: u32 = 0x40000000;
const ra8_test_sts_encoded: u32 = 0x55AA0000;
const ra8_test_expected_tec: u8 = 0x55;
const ra8_test_expected_rec: u8 = 0xAA;

test "canfd init channel 0 happy" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));

    const err = hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0);
    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expectEqual(
        @as(u32, soc.canfd.ra8_chmdc_operation),
        reg.?.*.CFDC[0].CTR & soc.canfd.ra8_cnctr_mask_chmdc,
    );
}

test "canfd init channel 0 timeout path" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));

    const err = hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0);
    try std.testing.expectEqual(fw_core.err.ok, err);
}

test "canfd init exhausts the staged RAM-init poll" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    reg.?.*.CFDGSTS = @as(u32, 1) << @intCast(soc.canfd.ra8_gsts_bit_graminit);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0));
}

test "canfd init channel 1" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_1);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));
    const err = hal.abi.ra8_canfd_init(ra8_canfd_test_channel_1);
    try std.testing.expectEqual(fw_core.err.ok, err);
}

test "canfd init bad channel" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_canfd_init(ra8_canfd_test_channel_bad));
}

test "canfd deinit happy" {
    mocks.ra8_fake_mmap_reset();

    const err = hal.abi.ra8_canfd_deinit(ra8_canfd_test_channel_0);
    try std.testing.expectEqual(fw_core.err.ok, err);

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expectEqual(
        @as(u32, soc.canfd.ra8_chmdc_reset),
        reg.?.*.CFDC[0].CTR & soc.canfd.ra8_cnctr_mask_chmdc,
    );
}

test "canfd deinit bad channel" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_canfd_deinit(ra8_canfd_test_channel_bad));
}

test "canfd set_bitrate 500k happy" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));

    const err = hal.direct.ra8_canfd_set_bitrate(ra8_canfd_test_channel_0, ra8_test_bitrate_500k, 0);
    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expect(reg.?.*.CFDC[0].NCFG != 0);
}

test "canfd set_bitrate 250k nominal + 1M data" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));

    const err = hal.direct.ra8_canfd_set_bitrate(
        ra8_canfd_test_channel_0,
        ra8_test_bitrate_250k,
        ra8_test_bitrate_1m,
    );
    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expect(reg.?.*.CFDC[0].NCFG != 0);
    try std.testing.expect(reg.?.*.CFDC2[0].DCFG != 0);
}

test "canfd set_bitrate rejects zero" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_bitrate(ra8_canfd_test_channel_0, ra8_test_bitrate_zero, 0),
    );
}

test "canfd set_bitrate rejects unresolvable rate" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_bitrate(ra8_canfd_test_channel_0, ra8_test_bitrate_invalid, 0),
    );
}

test "canfd set_bitrate rejects rate needing prescaler > 1024" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_bitrate(ra8_canfd_test_channel_0, 1, 0),
    );
}

test "canfd set_bitrate rejects bad data rate" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_mmio_satisfy_after(&soc.canfd.ra8_canfd(ra8_canfd_test_channel_0).?.*.CFDC[0].STS, 0),
    );

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_bitrate(
            ra8_canfd_test_channel_0,
            ra8_test_bitrate_250k,
            ra8_test_bitrate_bad_data,
        ),
    );
}

test "canfd set_bitrate rejects bad channel" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_set_bitrate(ra8_canfd_test_channel_bad, ra8_test_bitrate_500k, 0),
    );
}

test "canfd transmit standard frame happy" {
    mocks.ra8_fake_mmap_reset();

    var frame: ht.Ra8CanfdFrame = .{};
    frame.id = ra8_test_std_id;
    frame.dlc = 8;
    frame.is_extended = 0;
    frame.is_fd = 0;
    frame.is_brs = 0;
    for (0..8) |i| {
        frame.data[i] = @intCast(i + 1);
    }

    const err = hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &frame);
    try std.testing.expectEqual(fw_core.err.ok, err);

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expectEqual(ra8_test_std_id, reg.?.*.CFDTM[0].ID);
    try std.testing.expectEqual(soc.canfd.ra8_canfd_tmc_txreq, reg.?.*.CFDTMC[0]);
    try std.testing.expectEqual(@as(u8, 1), reg.?.*.CFDTM[0].DF[0]);
    try std.testing.expectEqual(@as(u8, 8), reg.?.*.CFDTM[0].DF[7]);
}

test "canfd transmit TMTRF spin retry / full-budget legs" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    var frame: ht.Ra8CanfdFrame = .{};
    frame.id = ra8_test_std_id;
    frame.dlc = 8;
    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);

    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDTMSTS[0], 3),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &frame));
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_mmio_fail_wait(&reg.?.*.CFDTMSTS[0]),
    );
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &frame));
    mocks.ra8_fake_mmio_reset();
}

test "canfd transmit extended CAN-FD frame" {
    mocks.ra8_fake_mmap_reset();

    var frame: ht.Ra8CanfdFrame = .{};
    frame.id = ra8_test_ext_id;
    frame.dlc = canfd_test_dlc_bad;
    frame.is_extended = 1;
    frame.is_fd = 1;
    frame.is_brs = 1;

    const err = hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_1, &frame);
    try std.testing.expectEqual(fw_core.err.ok, err);

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_1);
    try std.testing.expect((reg.?.*.CFDTM[0].ID & soc.canfd.ra8_canfd_id_ide) != 0);
    try std.testing.expect((reg.?.*.CFDTM[0].FDCTR & soc.canfd.ra8_canfd_fd_fdf) != 0);
    try std.testing.expect((reg.?.*.CFDTM[0].FDCTR & soc.canfd.ra8_canfd_fd_brs) != 0);
}

test "canfd transmit rejects NULL frame" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, null),
    );
}

test "canfd transmit rejects bad channel" {
    mocks.ra8_fake_mmap_reset();
    var frame: ht.Ra8CanfdFrame = .{};
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_bad, &frame),
    );
}

test "canfd transmit rejects DLC > 15" {
    mocks.ra8_fake_mmap_reset();
    var frame: ht.Ra8CanfdFrame = .{};
    frame.dlc = 16;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &frame),
    );
}

test "canfd transmit rejects 11-bit overflow" {
    mocks.ra8_fake_mmap_reset();
    var frame: ht.Ra8CanfdFrame = .{};
    frame.id = ra8_test_oversized_std_id;
    frame.is_extended = 0;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &frame),
    );
}

test "canfd transmit rejects 29-bit overflow" {
    mocks.ra8_fake_mmap_reset();
    var frame: ht.Ra8CanfdFrame = .{};
    frame.id = ra8_test_invalid_ext_id;
    frame.is_extended = 1;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &frame),
    );
}

test "canfd transmit rejects BRS without FD" {
    mocks.ra8_fake_mmap_reset();
    var frame: ht.Ra8CanfdFrame = .{};
    frame.is_fd = 0;
    frame.is_brs = 1;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &frame),
    );
}

test "canfd receive returns no_data on empty FIFO" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    reg.?.*.CFDRFSTS[0] = soc.canfd.ra8_rfsts_bit_empty;

    var out: ht.Ra8CanfdFrame = .{};
    try std.testing.expectEqual(
        fw_core.err.no_data,
        hal.direct.ra8_canfd_receive(ra8_canfd_test_channel_0, &out),
    );
}

test "canfd receive decodes standard frame" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    reg.?.*.CFDRFSTS[0] = 0;
    reg.?.*.CFDRF[0].ID = ra8_test_std_id;
    reg.?.*.CFDRF[0].PTR = @as(u32, 8) << canfd_test_shift_dlc;
    reg.?.*.CFDRF[0].FDSTS = 0;
    reg.?.*.CFDRF[0].DF[0] = canfd_test_df0;
    reg.?.*.CFDRF[0].DF[1] = canfd_test_df1;
    reg.?.*.CFDRF[0].DF[2] = canfd_test_df2;
    reg.?.*.CFDRF[0].DF[3] = canfd_test_df3;

    var out: ht.Ra8CanfdFrame = .{};
    const err = hal.direct.ra8_canfd_receive(ra8_canfd_test_channel_0, &out);
    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expectEqual(ra8_test_std_id, out.id);
    try std.testing.expectEqual(@as(u8, 0), out.is_extended);
    try std.testing.expectEqual(@as(u8, 8), out.dlc);
    try std.testing.expectEqual(@as(u8, 0x11), out.data[0]);
    try std.testing.expectEqual(@as(u8, 0x22), out.data[1]);
    try std.testing.expectEqual(@as(u8, 0x33), out.data[2]);
    try std.testing.expectEqual(@as(u8, 0x44), out.data[3]);
}

test "canfd receive decodes extended FD frame" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_1);
    reg.?.*.CFDRFSTS[0] = 0;
    reg.?.*.CFDRF[0].ID = ra8_test_ext_id | soc.canfd.ra8_canfd_id_ide;
    reg.?.*.CFDRF[0].PTR = @as(u32, canfd_test_dlc_bad) << canfd_test_shift_dlc;
    reg.?.*.CFDRF[0].FDSTS = soc.canfd.ra8_canfd_fd_fdf | soc.canfd.ra8_canfd_fd_brs;

    var out: ht.Ra8CanfdFrame = .{};
    const err = hal.direct.ra8_canfd_receive(ra8_canfd_test_channel_1, &out);
    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expectEqual(@as(u8, 1), out.is_extended);
    try std.testing.expectEqual(ra8_test_ext_id, out.id);
    try std.testing.expectEqual(@as(u8, 1), out.is_fd);
    try std.testing.expectEqual(@as(u8, 1), out.is_brs);
    try std.testing.expectEqual(@as(u8, 15), out.dlc);
}

test "canfd receive rejects NULL out" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_receive(ra8_canfd_test_channel_0, null),
    );
}

test "canfd receive rejects bad channel" {
    mocks.ra8_fake_mmap_reset();
    var out: ht.Ra8CanfdFrame = .{};
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_receive(ra8_canfd_test_channel_bad, &out),
    );
}

test "canfd get_error_state happy" {
    mocks.ra8_fake_mmap_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    reg.?.*.CFDC[0].STS = ra8_test_sts_encoded;

    var tx_err: u8 = 0;
    var rx_err: u8 = 0;
    const err = hal.direct.ra8_canfd_get_error_state(ra8_canfd_test_channel_0, &tx_err, &rx_err);
    try std.testing.expectEqual(fw_core.err.ok, err);
    try std.testing.expectEqual(ra8_test_expected_tec, tx_err);
    try std.testing.expectEqual(ra8_test_expected_rec, rx_err);
}

test "canfd get_error_state rejects NULL tx_err" {
    mocks.ra8_fake_mmap_reset();

    var rx_err: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_get_error_state(ra8_canfd_test_channel_0, null, &rx_err),
    );
}

test "canfd get_error_state rejects NULL rx_err" {
    mocks.ra8_fake_mmap_reset();

    var tx_err: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_get_error_state(ra8_canfd_test_channel_0, &tx_err, null),
    );
}

test "canfd get_error_state rejects bad channel" {
    mocks.ra8_fake_mmap_reset();

    var tx_err: u8 = 0;
    var rx_err: u8 = 0;
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_get_error_state(ra8_canfd_test_channel_bad, &tx_err, &rx_err),
    );
}

test "canfd init GRAMINIT timeout returns hw_timeout and does not leak MSTP" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0).?;
    reg.*.CFDGSTS = @as(u32, 1) << @intCast(soc.canfd.ra8_gsts_bit_graminit);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.*.CFDGSTS));

    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0));
    var stopped: bool = false;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_canfd0, &stopped));
    try std.testing.expect(stopped);
}

test "canfd init + deinit balances MSTP refcount" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0).?;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.*.CFDGSTS, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.*.CFDC[0].STS, 0));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0));
    var stopped: bool = true;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_canfd0, &stopped));
    try std.testing.expect(!stopped);

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_canfd_deinit(ra8_canfd_test_channel_0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_is_stopped(soc.mstp.ra8_mstp_canfd0, &stopped));
    try std.testing.expect(stopped);
}

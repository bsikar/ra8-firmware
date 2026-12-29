//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_canfd control surface: status + IRQ dispatch +
//! power transitions, GAFL filters, BRS/ISO mode, CANFD clock-handshake and
//! mode-transition timeout legs, and driver MC/DC vectors.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const canfd_ctrl_stamp_cfdc: u32 = 0xDEADBEEF;
const canfd_ctrl_stamp_cfdc2: u32 = 0xFFFFFFFF;
const canfd_ctrl_stamp_cfdc3: u32 = 0xCAFE;

const ra8_canfd_test_channel_0: u8 = 0;
const ra8_canfd_test_channel_1: u8 = 1;
const ra8_canfd_test_channel_bad: u8 = 2;

const ra8_test_bitrate_500k: u32 = 500000;
const ra8_test_bitrate_1m: u32 = 1000000;
const ra8_test_bitrate_250k: u32 = 250000;
const ra8_test_std_id: u32 = 0x123;

var canfd_cb_count: u32 = 0;
var canfd_cb_last_mask: u32 = 0;
var canfd_cb_last_channel: u8 = 0;

fn stubCanfdCb(ctx: ?*anyopaque, ch: u8, mask: u32) void {
    _ = ctx;
    canfd_cb_count += 1;
    canfd_cb_last_mask = mask;
    canfd_cb_last_channel = ch;
}

fn prepW53() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    canfd_cb_count = 0;
    canfd_cb_last_mask = 0;
    canfd_cb_last_channel = 0;
}

// Clock-handshake timeout legs MUST run before any successful ra8_canfd_init:
// the CANFD clock block latches a one-shot static "already inited" guard on
// the first successful handshake, after which the handshake (and its timeout
// legs) is skipped. A timeout leaves the guard unlatched.

test "canfd init CANFDCKSRDY=1 handshake timeout" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(soc.system.ra8_sys_canfdckcr()));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0),
    );
}

test "canfd init CANFDCKSRDY=0 handshake timeout" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_canfdckcr(), 1),
    );
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0),
    );
}

test "canfd get_status" {
    prepW53();
    soc.canfd.ra8_canfd(ra8_canfd_test_channel_0).?.*.CFDC[0].STS = canfd_ctrl_stamp_cfdc;
    var mask: u32 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_get_status(ra8_canfd_test_channel_0, &mask),
    );
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), mask);
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_get_status(ra8_canfd_test_channel_0, null),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_get_status(ra8_canfd_test_channel_bad, &mask),
    );
}

test "canfd clear_status" {
    prepW53();
    soc.canfd.ra8_canfd(ra8_canfd_test_channel_0).?.*.CFDC[0].ERFL = canfd_ctrl_stamp_cfdc2;
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_clear_status(ra8_canfd_test_channel_0, 0x0000FF00),
    );
    try std.testing.expectEqual(
        @as(u32, 0xFFFF00FF),
        soc.canfd.ra8_canfd(ra8_canfd_test_channel_0).?.*.CFDC[0].ERFL,
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_clear_status(ra8_canfd_test_channel_bad, 0),
    );
}

test "canfd attach + dispatch" {
    prepW53();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_attach_handler(stubCanfdCb, @ptrFromInt(0xAB)),
    );
    soc.canfd.ra8_canfd(ra8_canfd_test_channel_1).?.*.CFDC[0].ERFL = canfd_ctrl_stamp_cfdc3;
    hal.direct.ra8_canfd_dispatch(ra8_canfd_test_channel_1);
    try std.testing.expectEqual(@as(u32, 1), canfd_cb_count);
    try std.testing.expectEqual(@as(u32, 0xCAFE), canfd_cb_last_mask);
    try std.testing.expectEqual(ra8_canfd_test_channel_1, canfd_cb_last_channel);

    hal.direct.ra8_canfd_dispatch(ra8_canfd_test_channel_bad);
    try std.testing.expectEqual(@as(u32, 1), canfd_cb_count);
}

test "canfd power transition" {
    prepW53();
    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_enter_stop(ra8_canfd_test_channel_0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_exit_stop(ra8_canfd_test_channel_0));
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_enter_stop(ra8_canfd_test_channel_bad),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_exit_stop(ra8_canfd_test_channel_bad),
    );
}

test "canfd filter_set programs CFDGAFL slot" {
    prepW53();

    const reg = soc.canfd.ra8_canfd(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));

    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_canfd_filter_set(0, 0x123, 0x7FF, 8));
    try std.testing.expectEqual(@as(u32, 0x123), reg.?.*.CFDGAFL[0].ID);
    try std.testing.expectEqual(@as(u32, 0x7FF) | (@as(u32, 1) << 29), reg.?.*.CFDGAFL[0].M);
    try std.testing.expectEqual(@as(u32, 0x80000001), reg.?.*.CFDGAFL[0].P1);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDGAFLECTR);
}

test "canfd filter_set rejects out-of-range args" {
    prepW53();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_canfd_filter_set(0xFFFF, 0x123, 0x7FF, 0),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_canfd_filter_set(0, 0x123, 0x7FF, 16),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.abi.ra8_canfd_filter_set(0, 0x40000000, 0xFFFF, 0),
    );
}

test "canfd set_brs reprograms CFDC2[0].DCFG" {
    prepW53();
    const reg_init = soc.canfd.ra8_canfd(0);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg_init.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg_init.?.*.CFDC[0].STS, 0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_canfd_init(0));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_set_brs(0, 1000000));
    const reg = soc.canfd.ra8_canfd(0);
    try std.testing.expect(reg.?.*.CFDC2[0].DCFG != 0);
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_canfd_set_brs(2, 1000000));
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_canfd_set_brs(0, 0));
}

test "canfd set_iso_mode toggles CFDGFDCFG.NISO" {
    prepW53();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_set_iso_mode(true));
    const reg = soc.canfd.ra8_canfd(0);
    try std.testing.expect((reg.?.*.CFDGFDCFG & soc.canfd.ra8_gfdcfg_bit_niso) != 0);

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_set_iso_mode(false));
    try std.testing.expect((reg.?.*.CFDGFDCFG & soc.canfd.ra8_gfdcfg_bit_niso) == 0);
}

test "canfd set_bitrate MC/DC: data_bitrate!=0 && data>nominal" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(
        fw_core.err.ok,
        mocks.ra8_fake_mmio_satisfy_after(&soc.canfd.ra8_canfd(ra8_canfd_test_channel_0).?.*.CFDC[0].STS, 0),
    );

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_set_bitrate(ra8_canfd_test_channel_0, ra8_test_bitrate_500k, 0),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_set_bitrate(
            ra8_canfd_test_channel_0,
            ra8_test_bitrate_500k,
            ra8_test_bitrate_500k,
        ),
    );
    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_set_bitrate(
            ra8_canfd_test_channel_0,
            ra8_test_bitrate_250k,
            ra8_test_bitrate_1m,
        ),
    );
}

test "canfd validate_frame MC/DC: is_brs && !is_fd" {
    mocks.ra8_fake_mmap_reset();

    var f1: ht.Ra8CanfdFrame = .{};
    f1.id = ra8_test_std_id;
    f1.dlc = 4;
    f1.is_extended = 0;
    f1.is_fd = 0;
    f1.is_brs = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &f1));

    var f2: ht.Ra8CanfdFrame = .{};
    f2.id = ra8_test_std_id;
    f2.dlc = 4;
    f2.is_extended = 0;
    f2.is_fd = 1;
    f2.is_brs = 1;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &f2));

    var f3: ht.Ra8CanfdFrame = .{};
    f3.is_brs = 1;
    f3.is_fd = 0;
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_transmit(ra8_canfd_test_channel_0, &f3),
    );
}

test "canfd init GL_OPERATION timeout" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(soc.system.ra8_sys_canfdckcr(), 0));
    // Wait 0 is GRAMINIT, wait 1 is GL_RESET, wait 2 is GL_OPERATION.
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.CFDGSTS, 2));

    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_canfd_init(ra8_canfd_test_channel_0),
    );
}

test "canfd set_test_mode happy + validation" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_canfd_set_test_mode(ra8_canfd_test_channel_0, soc.canfd.ra8_ctms_self_test_1),
    );
    try std.testing.expect((reg.?.*.CFDC[0].CTR & soc.canfd.ra8_cnctr_mask_ctme) != 0);

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_canfd_set_test_mode(ra8_canfd_test_channel_0, @as(soc.canfd.Ra8CtmsMode, 4)),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_canfd_set_test_mode(ra8_canfd_test_channel_bad, soc.canfd.ra8_ctms_basic),
    );
}

test "canfd set_test_mode CH_HALT timeout" {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();

    const reg = soc.canfd.ra8_canfd(ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.CFDC[0].STS, 0));

    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.direct.ra8_canfd_set_test_mode(ra8_canfd_test_channel_0, soc.canfd.ra8_ctms_self_test_1),
    );
}

test "canfd filter_set page-1 bump-skip + GL-mode timeouts" {
    const reg = soc.canfd.ra8_canfd(0);
    try std.testing.expect(reg != null);

    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_canfd_filter_set(16, 0x123, 0x7FF, 8));
    try std.testing.expectEqual(@as(u32, 0x123), reg.?.*.CFDGAFL[0].ID);

    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_canfd_filter_set(0, 0x123, 0x7FF, 8),
    );

    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(&reg.?.*.CFDGSTS, 1));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        hal.abi.ra8_canfd_filter_set(0, 0x123, 0x7FF, 8),
    );
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the ra8_canfd control surface: status + IRQ dispatch +
//! power transitions, GAFL filters, BRS/ISO mode, CANFD clock-handshake and
//! mode-transition timeout legs, and driver MC/DC vectors.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_canfd_ctrl_stamp_cfdc: u32 = 0xDEADBEEF;
const k_canfd_ctrl_stamp_cfdc2: u32 = 0xFFFFFFFF;
const k_canfd_ctrl_stamp_cfdc3: u32 = 0xCAFE;

const k_ra8_canfd_test_channel_0: u8 = 0;
const k_ra8_canfd_test_channel_1: u8 = 1;
const k_ra8_canfd_test_channel_bad: u8 = 2;

const k_ra8_test_bitrate_500k: u32 = 500000;
const k_ra8_test_bitrate_1m: u32 = 1000000;
const k_ra8_test_bitrate_250k: u32 = 250000;
const k_ra8_test_std_id: u32 = 0x123;

var s_canfd_cb_count: u32 = 0;
var s_canfd_cb_last_mask: u32 = 0;
var s_canfd_cb_last_channel: u8 = 0;

fn internalStubCanfdCb(ctx: ?*anyopaque, ch: u8, mask: u32) callconv(.c) void {
    _ = ctx;
    s_canfd_cb_count += 1;
    s_canfd_cb_last_mask = mask;
    s_canfd_cb_last_channel = ch;
}

fn internalPrepW53() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    s_canfd_cb_count = 0;
    s_canfd_cb_last_mask = 0;
    s_canfd_cb_last_channel = 0;
}

// Clock-handshake timeout legs MUST run before any successful ra8_canfd_init:
// the CANFD clock block latches a one-shot static "already inited" guard on
// the first successful handshake, after which the handshake (and its timeout
// legs) is skipped. A timeout leaves the guard unlatched.

test "canfd init CANFDCKSRDY=1 handshake timeout" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_sys_canfdckcr()));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_canfd_init(k_ra8_canfd_test_channel_0),
    );
}

test "canfd init CANFDCKSRDY=0 handshake timeout" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fake_mmio_fail_nth_wait(c.ra8_sys_canfdckcr(), 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_canfd_init(k_ra8_canfd_test_channel_0),
    );
}

test "canfd get_status" {
    internalPrepW53();
    c.ra8_canfd(k_ra8_canfd_test_channel_0).?.*.CFDC[0].STS = k_canfd_ctrl_stamp_cfdc;
    var mask: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_get_status(k_ra8_canfd_test_channel_0, &mask),
    );
    try std.testing.expectEqual(@as(u32, 0xDEADBEEF), mask);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_canfd_get_status(k_ra8_canfd_test_channel_0, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_canfd_get_status(k_ra8_canfd_test_channel_bad, &mask),
    );
}

test "canfd clear_status" {
    internalPrepW53();
    c.ra8_canfd(k_ra8_canfd_test_channel_0).?.*.CFDC[0].ERFL = k_canfd_ctrl_stamp_cfdc2;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_clear_status(k_ra8_canfd_test_channel_0, 0x0000FF00),
    );
    try std.testing.expectEqual(
        @as(u32, 0xFFFF00FF),
        c.ra8_canfd(k_ra8_canfd_test_channel_0).?.*.CFDC[0].ERFL,
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_canfd_clear_status(k_ra8_canfd_test_channel_bad, 0),
    );
}

test "canfd attach + dispatch" {
    internalPrepW53();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_attach_handler(internalStubCanfdCb, @ptrFromInt(0xAB)),
    );
    c.ra8_canfd(k_ra8_canfd_test_channel_1).?.*.CFDC[0].ERFL = k_canfd_ctrl_stamp_cfdc3;
    c.ra8_canfd_dispatch(k_ra8_canfd_test_channel_1);
    try std.testing.expectEqual(@as(u32, 1), s_canfd_cb_count);
    try std.testing.expectEqual(@as(u32, 0xCAFE), s_canfd_cb_last_mask);
    try std.testing.expectEqual(k_ra8_canfd_test_channel_1, s_canfd_cb_last_channel);

    c.ra8_canfd_dispatch(k_ra8_canfd_test_channel_bad);
    try std.testing.expectEqual(@as(u32, 1), s_canfd_cb_count);
}

test "canfd power transition" {
    internalPrepW53();
    const reg = c.ra8_canfd(k_ra8_canfd_test_channel_0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(c.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(k_ra8_canfd_test_channel_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_enter_stop(k_ra8_canfd_test_channel_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_exit_stop(k_ra8_canfd_test_channel_0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_enter_stop(k_ra8_canfd_test_channel_bad),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_exit_stop(k_ra8_canfd_test_channel_bad),
    );
}

test "canfd filter_set programs CFDGAFL slot" {
    internalPrepW53();

    const reg = c.ra8_canfd(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_filter_set(0, 0x123, 0x7FF, 8));
    try std.testing.expectEqual(@as(u32, 0x123), reg.?.*.CFDGAFL[0].ID);
    try std.testing.expectEqual(@as(u32, 0x7FF) | (@as(u32, 1) << 29), reg.?.*.CFDGAFL[0].M);
    try std.testing.expectEqual(@as(u32, 0x80000001), reg.?.*.CFDGAFL[0].P1);
    try std.testing.expectEqual(@as(u32, 0), reg.?.*.CFDGAFLECTR);
}

test "canfd filter_set rejects out-of-range args" {
    internalPrepW53();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_filter_set(0xFFFF, 0x123, 0x7FF, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_filter_set(0, 0x123, 0x7FF, 16),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_filter_set(0, 0x40000000, 0xFFFF, 0),
    );
}

test "canfd set_brs reprograms CFDC2[0].DCFG" {
    internalPrepW53();
    const reg_init = c.ra8_canfd(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(c.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg_init.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg_init.?.*.CFDC[0].STS, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_init(0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_set_brs(0, 1000000));
    const reg = c.ra8_canfd(0);
    try std.testing.expect(reg.?.*.CFDC2[0].DCFG != 0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_canfd_set_brs(2, 1000000));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_canfd_set_brs(0, 0));
}

test "canfd set_iso_mode toggles CFDGFDCFG.NISO" {
    internalPrepW53();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_set_iso_mode(true));
    const reg = c.ra8_canfd(0);
    try std.testing.expect((reg.?.*.CFDGFDCFG & c.k_ra8_gfdcfg_bit_niso) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_set_iso_mode(false));
    try std.testing.expect((reg.?.*.CFDGFDCFG & c.k_ra8_gfdcfg_bit_niso) == 0);
}

test "canfd set_bitrate MC/DC: data_bitrate!=0 && data>nominal" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fake_mmio_satisfy_after(&c.ra8_canfd(k_ra8_canfd_test_channel_0).?.*.CFDC[0].STS, 0),
    );

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_bitrate(k_ra8_canfd_test_channel_0, k_ra8_test_bitrate_500k, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_bitrate(
            k_ra8_canfd_test_channel_0,
            k_ra8_test_bitrate_500k,
            k_ra8_test_bitrate_500k,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_bitrate(
            k_ra8_canfd_test_channel_0,
            k_ra8_test_bitrate_250k,
            k_ra8_test_bitrate_1m,
        ),
    );
}

test "canfd validate_frame MC/DC: is_brs && !is_fd" {
    c.ra8_fake_mmap_reset();

    var f1: c.ra8_canfd_frame_t = .{};
    f1.id = k_ra8_test_std_id;
    f1.dlc = 4;
    f1.is_extended = 0;
    f1.is_fd = 0;
    f1.is_brs = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_transmit(k_ra8_canfd_test_channel_0, &f1));

    var f2: c.ra8_canfd_frame_t = .{};
    f2.id = k_ra8_test_std_id;
    f2.dlc = 4;
    f2.is_extended = 0;
    f2.is_fd = 1;
    f2.is_brs = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_transmit(k_ra8_canfd_test_channel_0, &f2));

    var f3: c.ra8_canfd_frame_t = .{};
    f3.is_brs = 1;
    f3.is_fd = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_transmit(k_ra8_canfd_test_channel_0, &f3),
    );
}

test "canfd init GL_OPERATION timeout" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    const reg = c.ra8_canfd(k_ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(c.ra8_sys_canfdckcr(), 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.?.*.CFDGSTS, 1));

    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_canfd_init(k_ra8_canfd_test_channel_0),
    );
}

test "canfd set_test_mode happy + validation" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    const reg = c.ra8_canfd(k_ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDC[0].STS, 0));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_canfd_set_test_mode(k_ra8_canfd_test_channel_0, c.k_ra8_ctms_self_test_1),
    );
    try std.testing.expect((reg.?.*.CFDC[0].CTR & c.k_ra8_cnctr_mask_ctme) != 0);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_canfd_set_test_mode(k_ra8_canfd_test_channel_0, @as(c.ra8_ctms_mode_t, 4)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_canfd_set_test_mode(k_ra8_canfd_test_channel_bad, c.k_ra8_ctms_basic),
    );
}

test "canfd set_test_mode CH_HALT timeout" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();

    const reg = c.ra8_canfd(k_ra8_canfd_test_channel_0);
    try std.testing.expect(reg != null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.?.*.CFDC[0].STS, 0));

    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_canfd_set_test_mode(k_ra8_canfd_test_channel_0, c.k_ra8_ctms_self_test_1),
    );
}

test "canfd filter_set page-1 bump-skip + GL-mode timeouts" {
    const reg = c.ra8_canfd(0);
    try std.testing.expect(reg != null);

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_canfd_filter_set(16, 0x123, 0x7FF, 8));
    try std.testing.expectEqual(@as(u32, 0x123), reg.?.*.CFDGAFL[0].ID);

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.?.*.CFDGSTS, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_canfd_filter_set(0, 0x123, 0x7FF, 8),
    );

    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(&reg.?.*.CFDGSTS, 1));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_canfd_filter_set(0, 0x123, 0x7FF, 8),
    );
}

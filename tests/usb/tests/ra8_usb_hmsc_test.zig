//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB host-side MSC class layer.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");

const k_t_csw_sig_b0: u8 = 0x55;
const k_t_csw_sig_b1: u8 = 0x53;
const k_t_csw_sig_b2: u8 = 0x42;
const k_t_tag_b0: u8 = 0xBE;
const k_t_tag_b1: u8 = 0xBA;
const k_t_tag_b2: u8 = 0xFE;
const k_t_tag_b3: u8 = 0xCA;
const k_t_status_bad: u8 = 0x99;
const k_t_scsi_read10: u8 = 0x28;
const k_t_cdb_len_10: usize = 10;
const k_t_le32_hi_shift: u5 = 24;
const k_t_byte_mask: u8 = 0xFF;
const k_t_csw_off_tag_b1: usize = 5;
const k_t_csw_off_tag_b3: usize = 7;

const k_test_cbw_off_signature: usize = 0;
const k_test_cbw_off_data_length: usize = 8;
const k_test_cbw_off_flags: usize = 12;
const k_test_cbw_off_lun: usize = 13;
const k_test_cbw_off_cdb_length: usize = 14;
const k_test_cbw_off_cdb: usize = 15;
const k_test_cbw_len: usize = 31;
const k_test_csw_off_signature: usize = 0;
const k_test_csw_off_tag: usize = 4;
const k_test_csw_off_status: usize = 12;
const k_test_csw_len: usize = 13;

const k_test_lnst_j_state: u16 = 0x0001;
const k_test_hmsc_ctx_token: usize = 0xDEADBEEF;

var s_attach_count: u32 = 0;
var s_attach_last_device: c.ra8_usb_hmsc_device_t = .{};
var s_attach_last_ctx: ?*anyopaque = null;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_hmsc_close();
    s_attach_count = 0;
    s_attach_last_device = .{};
    s_attach_last_ctx = null;
}

fn stubOnAttach(ctx: ?*anyopaque, device: [*c]const c.ra8_usb_hmsc_device_t) callconv(.c) void {
    s_attach_count += 1;
    s_attach_last_ctx = ctx;
    s_attach_last_device = device.*;
}

test "ra8_usb_hmsc_init FS returns k_ra8_ok" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    const dcfm: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dcfm);
    const drpd: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_drpd);
    const dprpu: u16 = @as(u16, 1) << @intCast(soc.usb.k_ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dcfm) != 0);
    try std.testing.expect((reg.*.SYSCFG & drpd) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dprpu);
}

test "ra8_usb_hmsc_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_init(@as(c.ra8_usb_speed_t, 9)),
    );
}

test "ra8_usb_hmsc_init propagates USBFS MSTP saturation" {
    prep();

    for (0..std.math.maxInt(u8)) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_enable(soc.mstp.k_ra8_mstp_usbfs));
    }

    try std.testing.expectEqual(c.k_ra8_err_hw_init_failed, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
}

test "ra8_usb_hmsc_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_close());
}

test "enumerate fails cleanly when nothing answers, callback never fires" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_hmsc_attach_callback(stubOnAttach, @ptrFromInt(k_test_hmsc_ctx_token)),
    );

    soc.usb.ra8_usb_fs().*.SYSSTS0 = k_test_lnst_j_state;

    var device: c.ra8_usb_hmsc_device_t = .{};
    try std.testing.expect(c.ra8_usb_hmsc_enumerate(&device) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(u32, 0), s_attach_count);

    var resp: c.ra8_usb_hmsc_inquiry_response_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_inquiry(0, &resp));
}

test "attach_callback / enumerate / SCSI ops reject pre-init" {
    prep();

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_attach_callback(stubOnAttach, null));
    var device: c.ra8_usb_hmsc_device_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_enumerate(&device));

    var resp: c.ra8_usb_hmsc_inquiry_response_t = .{};
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var buf: [16]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_inquiry(0, &resp));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_usb_hmsc_read_capacity(0, &block_count, &block_size),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_read10(0, 0, 1, &buf));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_write10(0, 0, 1, &buf));
}

test "SCSI ops reject pre-attach (post-init)" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));

    var resp: c.ra8_usb_hmsc_inquiry_response_t = .{};
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var buf: [16]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_inquiry(0, &resp));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_usb_hmsc_read_capacity(0, &block_count, &block_size),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_read10(0, 0, 1, &buf));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_hmsc_write10(0, 0, 1, &buf));
}

test "inquiry / read_capacity / read10 / write10 reject NULL / zero count" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));

    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var buf: [16]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_inquiry(0, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_read_capacity(0, null, &block_size));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_read_capacity(0, &block_count, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_read10(0, 0, 1, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_write10(0, 0, 1, null));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_read10(0, 0, 0, &buf));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_write10(0, 0, 0, &buf));
}

test "ra8_usb_hmsc_build_cbw lays out CBW per BBB rev 1.0 sec 5.1" {
    var cdb: [k_t_cdb_len_10]u8 = @splat(0);
    cdb[0] = k_t_scsi_read10;
    var cbw: [k_test_cbw_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_build_cbw(0, 512, true, &cdb, 10, &cbw));

    try std.testing.expectEqual(@as(u8, 0x55), cbw[k_test_cbw_off_signature + 0]);
    try std.testing.expectEqual(@as(u8, 0x53), cbw[k_test_cbw_off_signature + 1]);
    try std.testing.expectEqual(@as(u8, 0x42), cbw[k_test_cbw_off_signature + 2]);
    try std.testing.expectEqual(@as(u8, 0x43), cbw[k_test_cbw_off_signature + 3]);

    try std.testing.expectEqual(@as(u8, 0x00), cbw[k_test_cbw_off_data_length + 0]);
    try std.testing.expectEqual(@as(u8, 0x02), cbw[k_test_cbw_off_data_length + 1]);
    try std.testing.expectEqual(@as(u8, 0x00), cbw[k_test_cbw_off_data_length + 2]);
    try std.testing.expectEqual(@as(u8, 0x00), cbw[k_test_cbw_off_data_length + 3]);

    try std.testing.expectEqual(@as(u8, 0x80), cbw[k_test_cbw_off_flags]);
    try std.testing.expectEqual(@as(u8, 0x00), cbw[k_test_cbw_off_lun]);
    try std.testing.expectEqual(@as(u8, 0x0A), cbw[k_test_cbw_off_cdb_length]);
    try std.testing.expectEqual(@as(u8, 0x28), cbw[k_test_cbw_off_cdb + 0]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_build_cbw(1, 256, false, &cdb, 10, &cbw));
    try std.testing.expectEqual(@as(u8, 0x00), cbw[k_test_cbw_off_flags]);
    try std.testing.expectEqual(@as(u8, 0x01), cbw[k_test_cbw_off_lun]);
}

test "ra8_usb_hmsc_build_cbw rejects NULL / out-of-range" {
    var cdb: [k_t_cdb_len_10]u8 = @splat(0);
    var cbw: [k_test_cbw_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_build_cbw(0, 0, true, null, 10, &cbw));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_build_cbw(0, 0, true, &cdb, 10, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_build_cbw(99, 0, true, &cdb, 10, &cbw));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_build_cbw(0, 0, true, &cdb, 0, &cbw));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_build_cbw(0, 0, true, &cdb, 99, &cbw));
}

test "ra8_usb_hmsc_decode_csw decodes status bytes" {
    var csw: [k_test_csw_len]u8 = @splat(0);
    var status_out: c.ra8_usb_hmsc_csw_status_t = c.k_ra8_hmsc_csw_status_passed;

    csw[k_test_csw_off_signature + 0] = k_t_csw_sig_b0;
    csw[k_test_csw_off_signature + 1] = k_t_csw_sig_b1;
    csw[k_test_csw_off_signature + 2] = k_t_csw_sig_b2;
    csw[k_test_csw_off_signature + 3] = k_t_csw_sig_b1;
    csw[k_test_csw_off_tag + 0] = k_t_tag_b0;
    csw[k_test_csw_off_tag + 1] = k_t_tag_b1;
    csw[k_test_csw_off_tag + 2] = k_t_tag_b2;
    csw[k_test_csw_off_tag + 3] = k_t_tag_b3;

    csw[k_test_csw_off_status] = 0x00;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));
    try std.testing.expectEqual(c.k_ra8_hmsc_csw_status_passed, status_out);

    csw[k_test_csw_off_status] = 0x01;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));
    try std.testing.expectEqual(c.k_ra8_hmsc_csw_status_failed, status_out);

    csw[k_test_csw_off_status] = 0x02;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));
    try std.testing.expectEqual(c.k_ra8_hmsc_csw_status_phase_error, status_out);

    csw[k_test_csw_off_status] = k_t_status_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));

    csw[k_test_csw_off_status] = 0x00;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_decode_csw(&csw, 0xDEADBEEF, &status_out));

    csw[k_test_csw_off_signature + 0] = 0x00;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_decode_csw(null, 0, &status_out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_hmsc_decode_csw(&csw, 0, null));
}

test "hmsc MC/DC: init / build_cbw / decode_csw status OR chain" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_hs));
    prep();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_init(@as(c.ra8_usb_speed_t, 9)),
    );

    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    var cbw: [k_test_cbw_len]u8 = @splat(0);
    const cdb6 = [6]u8{ 0x12, 0, 0, 0, 16, 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_build_cbw(0, 36, true, &cdb6, 6, &cbw));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_build_cbw(0, 0, false, &cdb6, 0, &cbw));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_build_cbw(0, 0, false, &cdb6, 20, &cbw));

    var csw: [k_test_csw_len]u8 = @splat(0);
    const tag: u32 = 0x12345678;
    csw[k_test_csw_off_signature + 0] = k_t_csw_sig_b0;
    csw[k_test_csw_off_signature + 1] = k_t_csw_sig_b1;
    csw[k_test_csw_off_signature + 2] = k_t_csw_sig_b2;
    csw[k_test_csw_off_signature + 3] = k_t_csw_sig_b1;
    csw[k_test_csw_off_tag + 0] = @truncate(tag);
    csw[k_test_csw_off_tag + 1] = @truncate(tag >> 8);
    csw[k_test_csw_off_tag + 2] = @truncate(tag >> 16);
    csw[k_test_csw_off_tag + 3] = @truncate(tag >> k_t_le32_hi_shift);
    var out_status: c.ra8_usb_hmsc_csw_status_t = @intCast(k_t_byte_mask);

    csw[k_test_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_passed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, tag, &out_status));
    csw[k_test_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_failed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, tag, &out_status));
    csw[k_test_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_phase_error);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, tag, &out_status));
    csw[k_test_csw_off_status] = k_t_byte_mask;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_decode_csw(&csw, tag, &out_status));
}

test "hmsc MC/DC: decode_csw 3-cond status AND-chain" {
    var csw: [k_test_csw_len]u8 = @splat(0);
    csw[0] = k_t_csw_sig_b0;
    csw[1] = k_t_csw_sig_b1;
    csw[2] = k_t_csw_sig_b2;
    csw[3] = k_t_csw_sig_b1;
    csw[4] = k_t_tag_b0;
    csw[k_t_csw_off_tag_b1] = k_t_tag_b1;
    csw[6] = k_t_tag_b2;
    csw[k_t_csw_off_tag_b3] = k_t_tag_b3;

    var out: c.ra8_usb_hmsc_csw_status_t = c.k_ra8_hmsc_csw_status_passed;

    csw[k_test_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_passed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &out));
    try std.testing.expectEqual(c.k_ra8_hmsc_csw_status_passed, out);

    csw[k_test_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_failed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &out));
    try std.testing.expectEqual(c.k_ra8_hmsc_csw_status_failed, out);

    csw[k_test_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_phase_error);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &out));
    try std.testing.expectEqual(c.k_ra8_hmsc_csw_status_phase_error, out);

    csw[k_test_csw_off_status] = k_t_status_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &out));
}

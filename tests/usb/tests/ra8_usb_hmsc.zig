//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the native USB host-side MSC class layer.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_csw_sig_b0: u8 = 0x55;
const t_csw_sig_b1: u8 = 0x53;
const t_csw_sig_b2: u8 = 0x42;
const t_tag_b0: u8 = 0xBE;
const t_tag_b1: u8 = 0xBA;
const t_tag_b2: u8 = 0xFE;
const t_tag_b3: u8 = 0xCA;
const t_status_bad: u8 = 0x99;
const t_scsi_read10: u8 = 0x28;
const t_cdb_len_10: usize = 10;
const t_le32_hi_shift: u5 = 24;
const t_byte_mask: u8 = 0xFF;
const t_csw_off_tag_b1: usize = 5;
const t_csw_off_tag_b3: usize = 7;

const test_cbw_off_signature: usize = 0;
const test_cbw_off_data_length: usize = 8;
const test_cbw_off_flags: usize = 12;
const test_cbw_off_lun: usize = 13;
const test_cbw_off_cdb_length: usize = 14;
const test_cbw_off_cdb: usize = 15;
const test_cbw_len: usize = 31;
const test_csw_off_signature: usize = 0;
const test_csw_off_tag: usize = 4;
const test_csw_off_status: usize = 12;
const test_csw_len: usize = 13;

const test_lnst_j_state: u16 = 0x0001;
const test_hmsc_ctx_token: usize = 0xDEADBEEF;

var attach_count: u32 = 0;
var attach_last_device: hal.usb.HmscDevice = .{};
var attach_last_ctx: ?*anyopaque = null;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_hmsc_close();
    attach_count = 0;
    attach_last_device = .{};
    attach_last_ctx = null;
}

fn stubOnAttach(ctx: ?*anyopaque, device: *const hal.usb.HmscDevice) callconv(.c) void {
    attach_count += 1;
    attach_last_ctx = ctx;
    attach_last_device = device.*;
}

test "ra8_usb_hmsc_init FS returns k_ra8_ok" {
    prep();

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(hal.usb.speed_fs));

    const reg = soc.usb.ra8_usb_fs();
    const dcfm: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_dcfm);
    const drpd: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_drpd);
    const dprpu: u16 = @as(u16, 1) << @intCast(soc.usb.ra8_syscfg_bit_dprpu);
    try std.testing.expect((reg.*.SYSCFG & dcfm) != 0);
    try std.testing.expect((reg.*.SYSCFG & drpd) != 0);
    try std.testing.expectEqual(@as(u16, 0), reg.*.SYSCFG & dprpu);
}

test "ra8_usb_hmsc_init rejects bogus speed" {
    prep();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_hmsc_init(@as(u8, 9)),
    );
}

test "ra8_usb_hmsc_init propagates USBFS MSTP saturation" {
    prep();

    for (0..std.math.maxInt(u8)) |_| {
        try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_usbfs));
    }

    try std.testing.expectEqual(fw_err.hw_init_failed, hal.abi.ra8_usb_hmsc_init(hal.usb.speed_fs));
}

test "ra8_usb_hmsc_close before init returns invalid_state" {
    prep();
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_close());
}

test "enumerate fails cleanly when nothing answers, callback never fires" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(hal.usb.speed_fs));
    try std.testing.expectEqual(
        fw_err.ok,
        hal.abi.ra8_usb_hmsc_attach_callback(&stubOnAttach, @ptrFromInt(test_hmsc_ctx_token)),
    );

    soc.usb.ra8_usb_fs().*.SYSSTS0 = test_lnst_j_state;

    var device: hal.usb.HmscDevice = .{};
    try std.testing.expect(hal.abi.ra8_usb_hmsc_enumerate(&device) != fw_err.ok);
    try std.testing.expectEqual(@as(u32, 0), attach_count);

    var resp: defs.HmscInquiryResponse = .{};
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_inquiry(0, &resp));
}

test "attach_callback / enumerate / SCSI ops reject pre-init" {
    prep();

    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_attach_callback(&stubOnAttach, null));
    var device: hal.usb.HmscDevice = .{};
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_enumerate(&device));

    var resp: defs.HmscInquiryResponse = .{};
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var buf: [16]u8 = @splat(0);

    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_inquiry(0, &resp));
    try std.testing.expectEqual(
        fw_err.invalid_state,
        hal.abi.ra8_usb_hmsc_read_capacity(0, &block_count, &block_size),
    );
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_read10(0, 0, 1, &buf));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_write10(0, 0, 1, &buf));
}

test "SCSI ops reject pre-attach (post-init)" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(hal.usb.speed_fs));

    var resp: defs.HmscInquiryResponse = .{};
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var buf: [16]u8 = @splat(0);

    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_inquiry(0, &resp));
    try std.testing.expectEqual(
        fw_err.invalid_state,
        hal.abi.ra8_usb_hmsc_read_capacity(0, &block_count, &block_size),
    );
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_read10(0, 0, 1, &buf));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_hmsc_write10(0, 0, 1, &buf));
}

test "inquiry / read_capacity / read10 / write10 reject NULL / zero count" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(hal.usb.speed_fs));

    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var buf: [16]u8 = @splat(0);

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_inquiry(0, null));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_read_capacity(0, null, &block_size));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_read_capacity(0, &block_count, null));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_read10(0, 0, 1, null));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_write10(0, 0, 1, null));

    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_read10(0, 0, 0, &buf));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_write10(0, 0, 0, &buf));
}

test "ra8_usb_hmsc_build_cbw lays out CBW per BBB rev 1.0 sec 5.1" {
    var cdb: [t_cdb_len_10]u8 = @splat(0);
    cdb[0] = t_scsi_read10;
    var cbw: [test_cbw_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_build_cbw(0, 512, true, &cdb, 10, &cbw));

    try std.testing.expectEqual(@as(u8, 0x55), cbw[test_cbw_off_signature + 0]);
    try std.testing.expectEqual(@as(u8, 0x53), cbw[test_cbw_off_signature + 1]);
    try std.testing.expectEqual(@as(u8, 0x42), cbw[test_cbw_off_signature + 2]);
    try std.testing.expectEqual(@as(u8, 0x43), cbw[test_cbw_off_signature + 3]);

    try std.testing.expectEqual(@as(u8, 0x00), cbw[test_cbw_off_data_length + 0]);
    try std.testing.expectEqual(@as(u8, 0x02), cbw[test_cbw_off_data_length + 1]);
    try std.testing.expectEqual(@as(u8, 0x00), cbw[test_cbw_off_data_length + 2]);
    try std.testing.expectEqual(@as(u8, 0x00), cbw[test_cbw_off_data_length + 3]);

    try std.testing.expectEqual(@as(u8, 0x80), cbw[test_cbw_off_flags]);
    try std.testing.expectEqual(@as(u8, 0x00), cbw[test_cbw_off_lun]);
    try std.testing.expectEqual(@as(u8, 0x0A), cbw[test_cbw_off_cdb_length]);
    try std.testing.expectEqual(@as(u8, 0x28), cbw[test_cbw_off_cdb + 0]);

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_build_cbw(1, 256, false, &cdb, 10, &cbw));
    try std.testing.expectEqual(@as(u8, 0x00), cbw[test_cbw_off_flags]);
    try std.testing.expectEqual(@as(u8, 0x01), cbw[test_cbw_off_lun]);
}

test "ra8_usb_hmsc_build_cbw rejects NULL / out-of-range" {
    var cdb: [t_cdb_len_10]u8 = @splat(0);
    var cbw: [test_cbw_len]u8 = @splat(0);
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_build_cbw(0, 0, true, null, 10, &cbw));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_build_cbw(0, 0, true, &cdb, 10, null));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_build_cbw(99, 0, true, &cdb, 10, &cbw));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_build_cbw(0, 0, true, &cdb, 0, &cbw));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_build_cbw(0, 0, true, &cdb, 99, &cbw));
}

test "ra8_usb_hmsc_decode_csw decodes status bytes" {
    var csw: [test_csw_len]u8 = @splat(0);
    var status_out: u8 = defs.hmsc_csw_status_passed;

    csw[test_csw_off_signature + 0] = t_csw_sig_b0;
    csw[test_csw_off_signature + 1] = t_csw_sig_b1;
    csw[test_csw_off_signature + 2] = t_csw_sig_b2;
    csw[test_csw_off_signature + 3] = t_csw_sig_b1;
    csw[test_csw_off_tag + 0] = t_tag_b0;
    csw[test_csw_off_tag + 1] = t_tag_b1;
    csw[test_csw_off_tag + 2] = t_tag_b2;
    csw[test_csw_off_tag + 3] = t_tag_b3;

    csw[test_csw_off_status] = 0x00;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));
    try std.testing.expectEqual(defs.hmsc_csw_status_passed, status_out);

    csw[test_csw_off_status] = 0x01;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));
    try std.testing.expectEqual(defs.hmsc_csw_status_failed, status_out);

    csw[test_csw_off_status] = 0x02;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));
    try std.testing.expectEqual(defs.hmsc_csw_status_phase_error, status_out);

    csw[test_csw_off_status] = t_status_bad;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));

    csw[test_csw_off_status] = 0x00;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xDEADBEEF, &status_out));

    csw[test_csw_off_signature + 0] = 0x00;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &status_out));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_decode_csw(null, 0, &status_out));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0, null));
}

test "hmsc MC/DC: init / build_cbw / decode_csw status OR chain" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(hal.usb.speed_fs));
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(hal.usb.speed_hs));
    prep();
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        hal.abi.ra8_usb_hmsc_init(@as(u8, 9)),
    );

    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_init(hal.usb.speed_fs));
    var cbw: [test_cbw_len]u8 = @splat(0);
    const cdb6 = [6]u8{ 0x12, 0, 0, 0, 16, 0 };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_build_cbw(0, 36, true, &cdb6, 6, &cbw));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_build_cbw(0, 0, false, &cdb6, 0, &cbw));
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_build_cbw(0, 0, false, &cdb6, 20, &cbw));

    var csw: [test_csw_len]u8 = @splat(0);
    const tag: u32 = 0x12345678;
    csw[test_csw_off_signature + 0] = t_csw_sig_b0;
    csw[test_csw_off_signature + 1] = t_csw_sig_b1;
    csw[test_csw_off_signature + 2] = t_csw_sig_b2;
    csw[test_csw_off_signature + 3] = t_csw_sig_b1;
    csw[test_csw_off_tag + 0] = @truncate(tag);
    csw[test_csw_off_tag + 1] = @truncate(tag >> 8);
    csw[test_csw_off_tag + 2] = @truncate(tag >> 16);
    csw[test_csw_off_tag + 3] = @truncate(tag >> t_le32_hi_shift);
    var out_status: u8 = @intCast(t_byte_mask);

    csw[test_csw_off_status] = @intCast(defs.hmsc_csw_status_passed);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, tag, &out_status));
    csw[test_csw_off_status] = @intCast(defs.hmsc_csw_status_failed);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, tag, &out_status));
    csw[test_csw_off_status] = @intCast(defs.hmsc_csw_status_phase_error);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, tag, &out_status));
    csw[test_csw_off_status] = t_byte_mask;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_decode_csw(&csw, tag, &out_status));
}

test "hmsc MC/DC: decode_csw 3-cond status AND-chain" {
    var csw: [test_csw_len]u8 = @splat(0);
    csw[0] = t_csw_sig_b0;
    csw[1] = t_csw_sig_b1;
    csw[2] = t_csw_sig_b2;
    csw[3] = t_csw_sig_b1;
    csw[4] = t_tag_b0;
    csw[t_csw_off_tag_b1] = t_tag_b1;
    csw[6] = t_tag_b2;
    csw[t_csw_off_tag_b3] = t_tag_b3;

    var out: u8 = defs.hmsc_csw_status_passed;

    csw[test_csw_off_status] = @intCast(defs.hmsc_csw_status_passed);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &out));
    try std.testing.expectEqual(defs.hmsc_csw_status_passed, out);

    csw[test_csw_off_status] = @intCast(defs.hmsc_csw_status_failed);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &out));
    try std.testing.expectEqual(defs.hmsc_csw_status_failed, out);

    csw[test_csw_off_status] = @intCast(defs.hmsc_csw_status_phase_error);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &out));
    try std.testing.expectEqual(defs.hmsc_csw_status_phase_error, out);

    csw[test_csw_off_status] = t_status_bad;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_usb_hmsc_decode_csw(&csw, 0xCAFEBABE, &out));
}

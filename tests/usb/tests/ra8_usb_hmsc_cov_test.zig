//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for the native USB host-side MSC SCSI path.

const std = @import("std");
const c = @import("usb_test_compat");
const hal = @import("ra8_hal");

const k_test_lun_ok: u8 = 0;
const k_test_lun_bad: u8 = 5;
const k_test_block_count: u16 = 1;
const k_test_scratch_len: usize = 16;

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_hmsc_close();
}

fn markAttached() void {
    hal.usb.g_usb_hmsc_state.attached = true;
}

test "inquiry (attached) builds CDB + pushes CBW, bulk-OUT wait times out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var resp: c.ra8_usb_hmsc_inquiry_response_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_hmsc_inquiry(k_test_lun_ok, &resp));
}

test "read_capacity (attached) builds CDB + pushes CBW, bulk-OUT wait times out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var block_count: u32 = 0;
    var block_size: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_read_capacity(k_test_lun_ok, &block_count, &block_size),
    );
}

test "read10 (attached) builds READ(10) CDB + pushes CBW, bulk-OUT wait times out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var buf: [k_test_scratch_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_read10(k_test_lun_ok, 0, k_test_block_count, &buf),
    );
}

test "write10 (attached) builds WRITE(10) CDB + pushes CBW, bulk-OUT wait times out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var buf: [k_test_scratch_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_write10(k_test_lun_ok, 0, k_test_block_count, &buf),
    );
}

test "attached SCSI ops reject an out-of-range LUN via internal_check_ready" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var resp: c.ra8_usb_hmsc_inquiry_response_t = .{};
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var buf: [k_test_scratch_len]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_inquiry(k_test_lun_bad, &resp));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_read_capacity(k_test_lun_bad, &block_count, &block_size),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_read10(k_test_lun_bad, 0, k_test_block_count, &buf),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_write10(k_test_lun_bad, 0, k_test_block_count, &buf),
    );
}

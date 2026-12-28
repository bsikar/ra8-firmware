//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-focused unit tests for the native USB host-side MSC SCSI path.

const std = @import("std");
const c = @import("usb_api");
const hal = @import("ra8_hal");

const test_lun_ok: u8 = 0;
const test_lun_bad: u8 = 5;
const test_block_count: u16 = 1;
const test_scratch_len: usize = 16;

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

    var resp: c.Ra8UsbHmscInquiryResponse = .{};
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_hmsc_inquiry(test_lun_ok, &resp));
}

test "read_capacity (attached) builds CDB + pushes CBW, bulk-OUT wait times out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var block_count: u32 = 0;
    var block_size: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_read_capacity(test_lun_ok, &block_count, &block_size),
    );
}

test "read10 (attached) builds READ(10) CDB + pushes CBW, bulk-OUT wait times out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var buf: [test_scratch_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_read10(test_lun_ok, 0, test_block_count, &buf),
    );
}

test "write10 (attached) builds WRITE(10) CDB + pushes CBW, bulk-OUT wait times out" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var buf: [test_scratch_len]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_write10(test_lun_ok, 0, test_block_count, &buf),
    );
}

test "attached SCSI ops reject an out-of-range LUN via internal_check_ready" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init(c.k_ra8_usb_speed_fs));
    markAttached();

    var resp: c.Ra8UsbHmscInquiryResponse = .{};
    var block_count: u32 = 0;
    var block_size: u32 = 0;
    var buf: [test_scratch_len]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_usb_hmsc_inquiry(test_lun_bad, &resp));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_read_capacity(test_lun_bad, &block_count, &block_size),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_read10(test_lun_bad, 0, test_block_count, &buf),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_write10(test_lun_bad, 0, test_block_count, &buf),
    );
}

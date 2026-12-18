//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Argument- and state-guard rejection vectors for the device-MSC public API
//! in libs/ra8_hal/src/ra8_usb_pmsc.c.

const std = @import("std");
const c = @import("usb_test_compat");

const k_test_pmsc_cbw_len: usize = 31;
const k_test_pmsc_data_len: u32 = 16;
const k_test_pmsc_blk_size: u32 = 512;
const k_test_pmsc_blk_count: u32 = 64;
const k_test_pmsc_fill_byte: u8 = 0xA5;

const k_test_pmsc_vendor_len: usize = 8;
const k_test_pmsc_product_len: usize = 16;
const k_test_pmsc_revision_len: usize = 4;

fn stubReadBlock(ctx: ?*anyopaque, lba: u32, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    const total: usize = @as(usize, count) * @as(usize, k_test_pmsc_blk_size);
    var i: usize = 0;
    while (i < total) : (i += 1) {
        buf[i] = k_test_pmsc_fill_byte;
    }
    return c.k_ra8_ok;
}

fn stubWriteBlock(ctx: ?*anyopaque, lba: u32, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    _ = count;
    _ = buf;
    return c.k_ra8_ok;
}

fn stubGetCapacity(ctx: ?*anyopaque, block_count: [*c]u32, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    block_count.* = k_test_pmsc_blk_count;
    block_size.* = k_test_pmsc_blk_size;
    return c.k_ra8_ok;
}

fn stubGetInquiry(ctx: ?*anyopaque, vendor8: [*c]u8, product16: [*c]u8, revision4: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    @memset(vendor8[0..k_test_pmsc_vendor_len], ' ');
    @memset(product16[0..k_test_pmsc_product_len], ' ');
    @memset(revision4[0..k_test_pmsc_revision_len], ' ');
    return c.k_ra8_ok;
}

const s_test_storage = c.ra8_usb_pmsc_storage_t{
    .read_block = stubReadBlock,
    .write_block = stubWriteBlock,
    .get_capacity = stubGetCapacity,
    .get_inquiry = stubGetInquiry,
    .ctx = null,
};

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_pmsc_close();
}

test "attach_storage / step / feed_cbw / dispatch / build_csw reject pre-init" {
    prep();

    var buf: [k_test_pmsc_cbw_len]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_passed;

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_pmsc_attach_storage(&s_test_storage));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_pmsc_step());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_pmsc_feed_cbw(&buf));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_usb_pmsc_dispatch_command(&buf, k_test_pmsc_cbw_len, &data_len, &status),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_usb_pmsc_build_csw(c.k_ra8_pmsc_csw_status_passed, 0, &buf),
    );
}

test "step / feed_cbw / dispatch reject pre-attach (post-init)" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));

    var buf: [k_test_pmsc_cbw_len]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_passed;

    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_pmsc_step());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_usb_pmsc_feed_cbw(&buf));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.ra8_usb_pmsc_dispatch_command(&buf, k_test_pmsc_cbw_len, &data_len, &status),
    );
}

test "attach_storage rejects NULL struct + NULL callbacks" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_pmsc_attach_storage(null));

    var bad = s_test_storage;
    bad.read_block = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_pmsc_attach_storage(&bad));

    bad = s_test_storage;
    bad.write_block = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_pmsc_attach_storage(&bad));

    bad = s_test_storage;
    bad.get_capacity = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_pmsc_attach_storage(&bad));

    bad = s_test_storage;
    bad.get_inquiry = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_pmsc_attach_storage(&bad));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));
}

test "feed_cbw rejects NULL pointer" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_pmsc_feed_cbw(null));
}

test "dispatch_command rejects NULL output pointers" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(&s_test_storage));

    var data: [k_test_pmsc_data_len]u8 = @splat(0);
    var dl: u32 = 0;
    var status: c.ra8_usb_pmsc_csw_status_t = c.k_ra8_pmsc_csw_status_passed;

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_pmsc_dispatch_command(null, k_test_pmsc_data_len, &dl, &status),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_data_len, null, &status),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_usb_pmsc_dispatch_command(&data, k_test_pmsc_data_len, &dl, null),
    );
}

test "build_csw rejects NULL output" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_usb_pmsc_build_csw(c.k_ra8_pmsc_csw_status_passed, 0, null));
}

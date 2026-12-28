//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Argument- and state-guard rejection vectors for the device-MSC public API
//! in libs/hal/ra8_hal/src/ra8_usb_pmsc.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const test_pmsc_cbw_len: usize = 31;
const test_pmsc_data_len: u32 = 16;
const test_pmsc_blk_size: u32 = 512;
const test_pmsc_blk_count: u32 = 64;
const test_pmsc_fill_byte: u8 = 0xA5;

const test_pmsc_vendor_len: usize = 8;
const test_pmsc_product_len: usize = 16;
const test_pmsc_revision_len: usize = 4;

fn stubReadBlock(ctx: ?*anyopaque, lba: u32, count: u32, buf: [*]u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = lba;
    const total: usize = @as(usize, count) * @as(usize, test_pmsc_blk_size);
    var i: usize = 0;
    while (i < total) : (i += 1) {
        buf[i] = test_pmsc_fill_byte;
    }
    return fw_err.ok;
}

fn stubWriteBlock(ctx: ?*anyopaque, lba: u32, count: u32, buf: [*]const u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = lba;
    _ = count;
    _ = buf;
    return fw_err.ok;
}

fn stubGetCapacity(ctx: ?*anyopaque, block_count: *u32, block_size: *u32) callconv(.c) fw_err.Err {
    _ = ctx;
    block_count.* = test_pmsc_blk_count;
    block_size.* = test_pmsc_blk_size;
    return fw_err.ok;
}

fn stubGetInquiry(ctx: ?*anyopaque, vendor8: [*]u8, product16: [*]u8, revision4: [*]u8) callconv(.c) fw_err.Err {
    _ = ctx;
    @memset(vendor8[0..test_pmsc_vendor_len], ' ');
    @memset(product16[0..test_pmsc_product_len], ' ');
    @memset(revision4[0..test_pmsc_revision_len], ' ');
    return fw_err.ok;
}

const test_storage = hal.usb.PmscStorage{
    .read_block = stubReadBlock,
    .write_block = stubWriteBlock,
    .get_capacity = stubGetCapacity,
    .get_inquiry = stubGetInquiry,
    .ctx = null,
};

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_pmsc_close();
}

test "attach_storage / step / feed_cbw / dispatch / build_csw reject pre-init" {
    prep();

    var buf: [test_pmsc_cbw_len]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: u8 = defs.pmsc_csw_status_passed;

    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_pmsc_attach_storage(&test_storage));
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_pmsc_step());
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_pmsc_feed_cbw(&buf));
    try std.testing.expectEqual(
        fw_err.invalid_state,
        hal.abi.ra8_usb_pmsc_dispatch_command(&buf, test_pmsc_cbw_len, &data_len, &status),
    );
    try std.testing.expectEqual(
        fw_err.invalid_state,
        hal.abi.ra8_usb_pmsc_build_csw(defs.pmsc_csw_status_passed, 0, &buf),
    );
}

test "step / feed_cbw / dispatch reject pre-attach (post-init)" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_init(hal.usb.speed_fs));

    var buf: [test_pmsc_cbw_len]u8 = @splat(0);
    var data_len: u32 = 0;
    var status: u8 = defs.pmsc_csw_status_passed;

    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_pmsc_step());
    try std.testing.expectEqual(fw_err.invalid_state, hal.abi.ra8_usb_pmsc_feed_cbw(&buf));
    try std.testing.expectEqual(
        fw_err.invalid_state,
        hal.abi.ra8_usb_pmsc_dispatch_command(&buf, test_pmsc_cbw_len, &data_len, &status),
    );
}

test "attach_storage rejects NULL struct + NULL callbacks" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_init(hal.usb.speed_fs));

    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_pmsc_attach_storage(null));

    var bad = test_storage;
    bad.read_block = null;
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_pmsc_attach_storage(&bad));

    bad = test_storage;
    bad.write_block = null;
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_pmsc_attach_storage(&bad));

    bad = test_storage;
    bad.get_capacity = null;
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_pmsc_attach_storage(&bad));

    bad = test_storage;
    bad.get_inquiry = null;
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_pmsc_attach_storage(&bad));

    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_attach_storage(&test_storage));
}

test "feed_cbw rejects NULL pointer" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_init(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_attach_storage(&test_storage));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_pmsc_feed_cbw(null));
}

test "dispatch_command rejects NULL output pointers" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_init(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_attach_storage(&test_storage));

    var data: [test_pmsc_data_len]u8 = @splat(0);
    var dl: u32 = 0;
    var status: u8 = defs.pmsc_csw_status_passed;

    try std.testing.expectEqual(
        fw_err.null_ptr,
        hal.abi.ra8_usb_pmsc_dispatch_command(null, test_pmsc_data_len, &dl, &status),
    );
    try std.testing.expectEqual(
        fw_err.null_ptr,
        hal.abi.ra8_usb_pmsc_dispatch_command(&data, test_pmsc_data_len, null, &status),
    );
    try std.testing.expectEqual(
        fw_err.null_ptr,
        hal.abi.ra8_usb_pmsc_dispatch_command(&data, test_pmsc_data_len, &dl, null),
    );
}

test "build_csw rejects NULL output" {
    prep();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_init(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_usb_pmsc_build_csw(defs.pmsc_csw_status_passed, 0, null));
}

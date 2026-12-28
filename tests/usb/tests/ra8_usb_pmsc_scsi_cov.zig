//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Branch-coverage tests for the device-MSC SCSI command handlers in
//! libs/hal/ra8_hal/src/ra8_usb_pmsc_scsi.

const std = @import("std");
const fw_err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const defs = @import("usb_test_defs.zig");

const t_be32_hi_shift: u5 = 24;
const t_byte_mask: u32 = 0xFF;

const test_buf_capacity: u32 = 1024;
const test_block_count: u32 = 1000;
const test_block_size: u32 = 512;

const test_cdb_lba_msb: usize = 2;
const test_cdb_lba_b1: usize = 3;
const test_cdb_lba_b2: usize = 4;
const test_cdb_lba_lsb: usize = 5;
const test_cdb_cnt_msb: usize = 7;
const test_cdb_cnt_lsb: usize = 8;

const test_small_cap: u32 = 4;
const test_tiny_cap: u32 = 2;
const test_partial_read: u32 = 100;

const test_error: fw_err.Err = fw_err.hw_error;

fn cbReadOk(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*]u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = lba;
    _ = block_count;
    _ = buf;
    return fw_err.ok;
}

fn cbReadErr(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*]u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = lba;
    _ = block_count;
    _ = buf;
    return fw_err.hw_error;
}

fn cbWriteOk(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*]const u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = lba;
    _ = block_count;
    _ = buf;
    return fw_err.ok;
}

fn cbWriteErr(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*]const u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = lba;
    _ = block_count;
    _ = buf;
    return fw_err.hw_error;
}

fn cbCapNormal(ctx: ?*anyopaque, block_count: *u32, block_size: *u32) callconv(.c) fw_err.Err {
    _ = ctx;
    block_count.* = test_block_count;
    block_size.* = test_block_size;
    return fw_err.ok;
}

fn cbCapErr(ctx: ?*anyopaque, block_count: *u32, block_size: *u32) callconv(.c) fw_err.Err {
    _ = ctx;
    block_count.* = 0;
    block_size.* = 0;
    return fw_err.hw_error;
}

fn cbCapBsZero(ctx: ?*anyopaque, block_count: *u32, block_size: *u32) callconv(.c) fw_err.Err {
    _ = ctx;
    block_count.* = test_block_count;
    block_size.* = 0;
    return fw_err.ok;
}

fn cbCapCountZero(ctx: ?*anyopaque, block_count: *u32, block_size: *u32) callconv(.c) fw_err.Err {
    _ = ctx;
    block_count.* = 0;
    block_size.* = test_block_size;
    return fw_err.ok;
}

fn cbInqOk(ctx: ?*anyopaque, vendor8: [*]u8, product16: [*]u8, revision4: [*]u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = vendor8;
    _ = product16;
    _ = revision4;
    return fw_err.ok;
}

fn cbInqErr(ctx: ?*anyopaque, vendor8: [*]u8, product16: [*]u8, revision4: [*]u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = vendor8;
    _ = product16;
    _ = revision4;
    return fw_err.hw_error;
}

const ok_storage = hal.usb.PmscStorage{
    .read_block = cbReadOk,
    .write_block = cbWriteOk,
    .get_capacity = cbCapNormal,
    .get_inquiry = cbInqOk,
    .ctx = null,
};

fn setupWith(storage: *const hal.usb.PmscStorage) !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    _ = hal.abi.ra8_usb_pmsc_close();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_init(hal.usb.speed_fs));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_usb_pmsc_attach_storage(storage));
}

fn seedRwCdb(lba: u32, block_count: u16) void {
    var i: usize = 0;
    while (i < hal.usb.pmsc_cdb_max_len) : (i += 1) {
        hal.usb.g_usb_pmsc_state.cbw_cdb[i] = 0;
    }
    hal.usb.g_usb_pmsc_state.cbw_cdb[test_cdb_lba_msb] = @intCast((lba >> t_be32_hi_shift) & t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[test_cdb_lba_b1] = @intCast((lba >> 16) & t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[test_cdb_lba_b2] = @intCast((lba >> 8) & t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[test_cdb_lba_lsb] = @intCast(lba & t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[test_cdb_cnt_msb] = @intCast((block_count >> 8) & t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[test_cdb_cnt_lsb] = @intCast(block_count & t_byte_mask);
}

test "INQUIRY rejects a buffer smaller than the 36-byte response" {
    try setupWith(&ok_storage);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(fw_err.invalid_size, hal.usb.priv_handle_inquiry(&buf, test_small_cap, &out_len));
}

test "INQUIRY propagates a get_inquiry backend error" {
    var st = ok_storage;
    st.get_inquiry = cbInqErr;
    try setupWith(&st);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(test_error, hal.usb.priv_handle_inquiry(&buf, test_buf_capacity, &out_len));
}

test "INQUIRY happy path yields a 36-byte response" {
    try setupWith(&ok_storage);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.priv_handle_inquiry(&buf, test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, @intCast(defs.pmsc_inquiry_resp_len)), out_len);
    try std.testing.expectEqual(@as(u8, 0x80), buf[1]);
}

test "READ_CAPACITY(10) rejects a buffer smaller than 8 bytes" {
    try setupWith(&ok_storage);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(
        fw_err.invalid_size,
        hal.usb.priv_handle_read_capacity(&buf, test_small_cap, &out_len),
    );
}

test "READ_CAPACITY(10) propagates a get_capacity backend error" {
    var st = ok_storage;
    st.get_capacity = cbCapErr;
    try setupWith(&st);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(test_error, hal.usb.priv_handle_read_capacity(&buf, test_buf_capacity, &out_len));
}

test "READ_CAPACITY(10) reports last LBA 0 when block count is 0" {
    var st = ok_storage;
    st.get_capacity = cbCapCountZero;
    try setupWith(&st);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.priv_handle_read_capacity(&buf, test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, @intCast(defs.pmsc_read_capacity_resp_len)), out_len);
    try std.testing.expectEqual(@as(u8, 0x00), buf[0]);
    try std.testing.expectEqual(@as(u8, 0x00), buf[1]);
    try std.testing.expectEqual(@as(u8, 0x00), buf[2]);
    try std.testing.expectEqual(@as(u8, 0x00), buf[3]);
}

test "REQUEST SENSE rejects a buffer smaller than 18 bytes" {
    try setupWith(&ok_storage);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(
        fw_err.invalid_size,
        hal.usb.priv_handle_request_sense(&buf, test_small_cap, &out_len),
    );
}

test "REQUEST SENSE returns a canned no-sense response" {
    try setupWith(&ok_storage);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.priv_handle_request_sense(&buf, test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, @intCast(defs.pmsc_request_sense_resp_len)), out_len);
    try std.testing.expectEqual(@as(u8, 0x70), buf[0]);
    try std.testing.expectEqual(@as(u8, 0x0A), buf[7]);
}

test "MODE SENSE(6) rejects a buffer smaller than 4 bytes" {
    try setupWith(&ok_storage);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(fw_err.invalid_size, hal.usb.priv_handle_mode_sense(&buf, test_tiny_cap, &out_len));
}

test "MODE SENSE(6) returns a header-only 4-byte response" {
    try setupWith(&ok_storage);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.priv_handle_mode_sense(&buf, test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, @intCast(defs.pmsc_mode_sense_resp_len)), out_len);
    try std.testing.expectEqual(@as(u8, 0x03), buf[0]);
}

test "READ(10) with zero block count is a no-op" {
    try setupWith(&ok_storage);
    seedRwCdb(0, 0);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(fw_err.ok, hal.usb.priv_handle_read10(&buf, test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, 0), out_len);
}

test "READ(10) propagates a get_capacity backend error" {
    var st = ok_storage;
    st.get_capacity = cbCapErr;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(test_error, hal.usb.priv_handle_read10(&buf, test_buf_capacity, &out_len));
}

test "READ(10) falls back to 512-byte blocks when backend reports 0" {
    var st = ok_storage;
    st.get_capacity = cbCapBsZero;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.priv_handle_read10(&buf, test_buf_capacity, &out_len));
    try std.testing.expectEqual(test_block_size, out_len);
}

test "READ(10) rejects a request larger than the destination buffer" {
    try setupWith(&ok_storage);
    seedRwCdb(0, 1);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(fw_err.invalid_size, hal.usb.priv_handle_read10(&buf, test_partial_read, &out_len));
}

test "READ(10) propagates a read_block backend error" {
    var st = ok_storage;
    st.read_block = cbReadErr;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(test_error, hal.usb.priv_handle_read10(&buf, test_buf_capacity, &out_len));
}

test "WRITE(10) with zero block count is a no-op" {
    try setupWith(&ok_storage);
    seedRwCdb(0, 0);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(fw_err.ok, hal.usb.priv_handle_write10(&buf, &out_len));
    try std.testing.expectEqual(@as(u32, 0), out_len);
}

test "WRITE(10) propagates a get_capacity backend error" {
    var st = ok_storage;
    st.get_capacity = cbCapErr;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(test_error, hal.usb.priv_handle_write10(&buf, &out_len));
}

test "WRITE(10) falls back to 512-byte blocks when backend reports 0" {
    var st = ok_storage;
    st.get_capacity = cbCapBsZero;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.usb.priv_handle_write10(&buf, &out_len));
    try std.testing.expectEqual(test_block_size, out_len);
}

test "WRITE(10) propagates a write_block backend error" {
    var st = ok_storage;
    st.write_block = cbWriteErr;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = t_byte_mask;
    try std.testing.expectEqual(test_error, hal.usb.priv_handle_write10(&buf, &out_len));
}

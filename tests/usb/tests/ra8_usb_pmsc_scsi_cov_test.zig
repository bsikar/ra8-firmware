//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Branch-coverage tests for the device-MSC SCSI command handlers in
//! libs/ra8_hal/src/ra8_usb_pmsc_scsi.c.

const std = @import("std");
const c = @import("usb_test_compat");
const hal = @import("ra8_hal");

const k_t_be32_hi_shift: u5 = 24;
const k_t_byte_mask: u32 = 0xFF;

const k_test_buf_capacity: u32 = 1024;
const k_test_block_count: u32 = 1000;
const k_test_block_size: u32 = 512;

const k_test_cdb_lba_msb: usize = 2;
const k_test_cdb_lba_b1: usize = 3;
const k_test_cdb_lba_b2: usize = 4;
const k_test_cdb_lba_lsb: usize = 5;
const k_test_cdb_cnt_msb: usize = 7;
const k_test_cdb_cnt_lsb: usize = 8;

const k_test_small_cap: u32 = 4;
const k_test_tiny_cap: u32 = 2;
const k_test_partial_read: u32 = 100;

const s_test_error: c.ra8_err_t = c.k_ra8_err_hw_error;

fn cbReadOk(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    _ = block_count;
    _ = buf;
    return c.k_ra8_ok;
}

fn cbReadErr(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    _ = block_count;
    _ = buf;
    return c.k_ra8_err_hw_error;
}

fn cbWriteOk(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    _ = block_count;
    _ = buf;
    return c.k_ra8_ok;
}

fn cbWriteErr(ctx: ?*anyopaque, lba: u32, block_count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    _ = block_count;
    _ = buf;
    return c.k_ra8_err_hw_error;
}

fn cbCapNormal(ctx: ?*anyopaque, block_count: [*c]u32, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    block_count.* = k_test_block_count;
    block_size.* = k_test_block_size;
    return c.k_ra8_ok;
}

fn cbCapErr(ctx: ?*anyopaque, block_count: [*c]u32, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    block_count.* = 0;
    block_size.* = 0;
    return c.k_ra8_err_hw_error;
}

fn cbCapBsZero(ctx: ?*anyopaque, block_count: [*c]u32, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    block_count.* = k_test_block_count;
    block_size.* = 0;
    return c.k_ra8_ok;
}

fn cbCapCountZero(ctx: ?*anyopaque, block_count: [*c]u32, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    block_count.* = 0;
    block_size.* = k_test_block_size;
    return c.k_ra8_ok;
}

fn cbInqOk(ctx: ?*anyopaque, vendor8: [*c]u8, product16: [*c]u8, revision4: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = vendor8;
    _ = product16;
    _ = revision4;
    return c.k_ra8_ok;
}

fn cbInqErr(ctx: ?*anyopaque, vendor8: [*c]u8, product16: [*c]u8, revision4: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = vendor8;
    _ = product16;
    _ = revision4;
    return c.k_ra8_err_hw_error;
}

const s_ok_storage = c.ra8_usb_pmsc_storage_t{
    .read_block = cbReadOk,
    .write_block = cbWriteOk,
    .get_capacity = cbCapNormal,
    .get_inquiry = cbInqOk,
    .ctx = null,
};

fn setupWith(storage: *const c.ra8_usb_pmsc_storage_t) !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_usb_pmsc_close();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pmsc_attach_storage(storage));
}

fn seedRwCdb(lba: u32, block_count: u16) void {
    var i: usize = 0;
    while (i < hal.usb.pmsc_cdb_max_len) : (i += 1) {
        hal.usb.g_usb_pmsc_state.cbw_cdb[i] = 0;
    }
    hal.usb.g_usb_pmsc_state.cbw_cdb[k_test_cdb_lba_msb] = @intCast((lba >> k_t_be32_hi_shift) & k_t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[k_test_cdb_lba_b1] = @intCast((lba >> 16) & k_t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[k_test_cdb_lba_b2] = @intCast((lba >> 8) & k_t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[k_test_cdb_lba_lsb] = @intCast(lba & k_t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[k_test_cdb_cnt_msb] = @intCast((block_count >> 8) & k_t_byte_mask);
    hal.usb.g_usb_pmsc_state.cbw_cdb[k_test_cdb_cnt_lsb] = @intCast(block_count & k_t_byte_mask);
}

test "INQUIRY rejects a buffer smaller than the 36-byte response" {
    try setupWith(&s_ok_storage);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, hal.usb.priv_handle_inquiry(&buf, k_test_small_cap, &out_len));
}

test "INQUIRY propagates a get_inquiry backend error" {
    var st = s_ok_storage;
    st.get_inquiry = cbInqErr;
    try setupWith(&st);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(s_test_error, hal.usb.priv_handle_inquiry(&buf, k_test_buf_capacity, &out_len));
}

test "INQUIRY happy path yields a 36-byte response" {
    try setupWith(&s_ok_storage);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.usb.priv_handle_inquiry(&buf, k_test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_pmsc_inquiry_resp_len)), out_len);
    try std.testing.expectEqual(@as(u8, 0x80), buf[1]);
}

test "READ_CAPACITY(10) rejects a buffer smaller than 8 bytes" {
    try setupWith(&s_ok_storage);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        hal.usb.priv_handle_read_capacity(&buf, k_test_small_cap, &out_len),
    );
}

test "READ_CAPACITY(10) propagates a get_capacity backend error" {
    var st = s_ok_storage;
    st.get_capacity = cbCapErr;
    try setupWith(&st);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(s_test_error, hal.usb.priv_handle_read_capacity(&buf, k_test_buf_capacity, &out_len));
}

test "READ_CAPACITY(10) reports last LBA 0 when block count is 0" {
    var st = s_ok_storage;
    st.get_capacity = cbCapCountZero;
    try setupWith(&st);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.usb.priv_handle_read_capacity(&buf, k_test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_pmsc_read_capacity_resp_len)), out_len);
    try std.testing.expectEqual(@as(u8, 0x00), buf[0]);
    try std.testing.expectEqual(@as(u8, 0x00), buf[1]);
    try std.testing.expectEqual(@as(u8, 0x00), buf[2]);
    try std.testing.expectEqual(@as(u8, 0x00), buf[3]);
}

test "REQUEST SENSE rejects a buffer smaller than 18 bytes" {
    try setupWith(&s_ok_storage);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        hal.usb.priv_handle_request_sense(&buf, k_test_small_cap, &out_len),
    );
}

test "REQUEST SENSE returns a canned no-sense response" {
    try setupWith(&s_ok_storage);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.usb.priv_handle_request_sense(&buf, k_test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_pmsc_request_sense_resp_len)), out_len);
    try std.testing.expectEqual(@as(u8, 0x70), buf[0]);
    try std.testing.expectEqual(@as(u8, 0x0A), buf[7]);
}

test "MODE SENSE(6) rejects a buffer smaller than 4 bytes" {
    try setupWith(&s_ok_storage);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, hal.usb.priv_handle_mode_sense(&buf, k_test_tiny_cap, &out_len));
}

test "MODE SENSE(6) returns a header-only 4-byte response" {
    try setupWith(&s_ok_storage);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.usb.priv_handle_mode_sense(&buf, k_test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_pmsc_mode_sense_resp_len)), out_len);
    try std.testing.expectEqual(@as(u8, 0x03), buf[0]);
}

test "READ(10) with zero block count is a no-op" {
    try setupWith(&s_ok_storage);
    seedRwCdb(0, 0);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(c.k_ra8_ok, hal.usb.priv_handle_read10(&buf, k_test_buf_capacity, &out_len));
    try std.testing.expectEqual(@as(u32, 0), out_len);
}

test "READ(10) propagates a get_capacity backend error" {
    var st = s_ok_storage;
    st.get_capacity = cbCapErr;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(s_test_error, hal.usb.priv_handle_read10(&buf, k_test_buf_capacity, &out_len));
}

test "READ(10) falls back to 512-byte blocks when backend reports 0" {
    var st = s_ok_storage;
    st.get_capacity = cbCapBsZero;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.usb.priv_handle_read10(&buf, k_test_buf_capacity, &out_len));
    try std.testing.expectEqual(k_test_block_size, out_len);
}

test "READ(10) rejects a request larger than the destination buffer" {
    try setupWith(&s_ok_storage);
    seedRwCdb(0, 1);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, hal.usb.priv_handle_read10(&buf, k_test_partial_read, &out_len));
}

test "READ(10) propagates a read_block backend error" {
    var st = s_ok_storage;
    st.read_block = cbReadErr;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(s_test_error, hal.usb.priv_handle_read10(&buf, k_test_buf_capacity, &out_len));
}

test "WRITE(10) with zero block count is a no-op" {
    try setupWith(&s_ok_storage);
    seedRwCdb(0, 0);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(c.k_ra8_ok, hal.usb.priv_handle_write10(&buf, &out_len));
    try std.testing.expectEqual(@as(u32, 0), out_len);
}

test "WRITE(10) propagates a get_capacity backend error" {
    var st = s_ok_storage;
    st.get_capacity = cbCapErr;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(s_test_error, hal.usb.priv_handle_write10(&buf, &out_len));
}

test "WRITE(10) falls back to 512-byte blocks when backend reports 0" {
    var st = s_ok_storage;
    st.get_capacity = cbCapBsZero;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.usb.priv_handle_write10(&buf, &out_len));
    try std.testing.expectEqual(k_test_block_size, out_len);
}

test "WRITE(10) propagates a write_block backend error" {
    var st = s_ok_storage;
    st.write_block = cbWriteErr;
    try setupWith(&st);
    seedRwCdb(0, 1);

    var buf: [k_test_buf_capacity]u8 = @splat(0);
    var out_len: u32 = k_t_byte_mask;
    try std.testing.expectEqual(s_test_error, hal.usb.priv_handle_write10(&buf, &out_len));
}

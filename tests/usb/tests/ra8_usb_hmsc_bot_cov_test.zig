//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic white-box coverage for the host-MSC BOT command tail.

const std = @import("std");
const c = @import("c");

const k_t_script_cap: usize = 16;
const k_t_cdb_len: usize = 6;
const k_t_data_len: usize = 8;
const k_t_csw_len: usize = 13;
const k_t_small_payload_len: usize = 4;

const k_t_initial_tag: u32 = 0x10203040;
const k_t_last_lba: u8 = 3;
const k_t_block_count: u32 = 4;
const k_t_block_size: u32 = 512;

var s_out_results: [k_t_script_cap]c.ra8_err_t = @splat(c.k_ra8_err_hw_error);
var s_out_count: u8 = 0;
var s_out_index: u8 = 0;
var s_in_results: [k_t_script_cap]c.ra8_err_t = @splat(c.k_ra8_err_hw_error);
var s_in_payloads: [k_t_script_cap][*c]const u8 = @splat(null);
var s_in_lengths: [k_t_script_cap]u16 = @splat(0);
var s_in_count: u8 = 0;
var s_in_index: u8 = 0;

export fn internal_mock_bulk_out(
    speed: c.ra8_usb_speed_t,
    pipe_num: u8,
    data: [*c]const u8,
    len: u16,
) callconv(.c) c.ra8_err_t {
    _ = speed;
    _ = pipe_num;
    _ = data;
    _ = len;
    if (s_out_index >= s_out_count) {
        return c.k_ra8_err_hw_error;
    }
    const result = s_out_results[s_out_index];
    s_out_index += 1;
    return result;
}

export fn internal_mock_bulk_in(
    speed: c.ra8_usb_speed_t,
    pipe_num: u8,
    buf: [*c]u8,
    max_len: u16,
    out_received: [*c]u16,
) callconv(.c) c.ra8_err_t {
    _ = speed;
    _ = pipe_num;
    if (s_in_index >= s_in_count) {
        out_received.* = 0;
        return c.k_ra8_err_hw_error;
    }
    const index = s_in_index;
    const result = s_in_results[index];
    s_in_index += 1;
    if (result != c.k_ra8_ok) {
        out_received.* = 0;
        return result;
    }
    var copy_len = s_in_lengths[index];
    if (copy_len > max_len) {
        copy_len = max_len;
    }
    for (0..copy_len) |i| {
        buf[i] = s_in_payloads[index][i];
    }
    out_received.* = copy_len;
    return c.k_ra8_ok;
}

fn resetScript() void {
    s_out_results = @splat(c.k_ra8_err_hw_error);
    s_in_results = @splat(c.k_ra8_err_hw_error);
    s_in_payloads = @splat(null);
    s_in_lengths = @splat(0);
    s_out_count = 0;
    s_out_index = 0;
    s_in_count = 0;
    s_in_index = 0;
    c.g_usb_hmsc_state_bot_cov = .{};
    c.g_usb_hmsc_state_bot_cov.initialized = true;
    c.g_usb_hmsc_state_bot_cov.attached = true;
    c.g_usb_hmsc_state_bot_cov.speed = c.k_ra8_usb_speed_fs;
    c.g_usb_hmsc_state_bot_cov.device.bulk_out_max_packet = 64;
    c.g_usb_hmsc_state_bot_cov.next_cbw_tag = k_t_initial_tag;
}

fn pushOutResult(result: c.ra8_err_t) !void {
    try std.testing.expect(s_out_count < k_t_script_cap);
    s_out_results[s_out_count] = result;
    s_out_count += 1;
}

fn pushInResult(result: c.ra8_err_t, payload: [*c]const u8, len: u16) !void {
    try std.testing.expect(s_in_count < k_t_script_cap);
    s_in_results[s_in_count] = result;
    s_in_payloads[s_in_count] = payload;
    s_in_lengths[s_in_count] = len;
    s_in_count += 1;
}

fn buildValidCsw(csw: [*c]u8, tag: u32) void {
    c.internal_zero_bytes(csw, k_t_csw_len);
    c.internal_pack_u32_le(c.k_ra8_hmsc_csw_signature, &csw[c.k_ra8_hmsc_csw_off_signature]);
    c.internal_pack_u32_le(tag, &csw[c.k_ra8_hmsc_csw_off_tag]);
    csw[c.k_ra8_hmsc_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_passed);
}

test "BOT issue-CBW propagates builder rejection" {
    resetScript();
    var cdb: [1]u8 = @splat(0);
    var tag: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.internal_issue_cbw(0, 0, true, &cdb, 0, &tag));
    try std.testing.expectEqual(@as(u8, 0), s_out_index);
}

test "BOT CSW receive and decode errors propagate" {
    resetScript();
    try pushInResult(c.k_ra8_err_hw_timeout, null, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_read_csw(k_t_initial_tag));

    resetScript();
    var malformed_csw: [k_t_csw_len]u8 = @splat(0);
    try pushInResult(c.k_ra8_ok, &malformed_csw, malformed_csw.len);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.internal_read_csw(k_t_initial_tag));

    resetScript();
    var short_csw: [k_t_csw_len]u8 = @splat(0);
    try pushInResult(c.k_ra8_ok, &short_csw, short_csw.len - 1);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.internal_read_csw(k_t_initial_tag));

    resetScript();
    var failed_csw: [k_t_csw_len]u8 = @splat(0);
    buildValidCsw(&failed_csw, k_t_initial_tag);
    failed_csw[c.k_ra8_hmsc_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_failed);
    try pushInResult(c.k_ra8_ok, &failed_csw, failed_csw.len);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.internal_read_csw(k_t_initial_tag));
}

test "BOT data-IN propagates CBW and data errors" {
    var cdb: [k_t_cdb_len]u8 = @splat(0);
    var data: [k_t_small_payload_len]u8 = @splat(0);
    var len: u16 = data.len;

    resetScript();
    try pushOutResult(c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_run_data_in(0, &cdb, cdb.len, &data, &len));

    resetScript();
    try pushOutResult(c.k_ra8_ok);
    try pushInResult(c.k_ra8_err_hw_timeout, null, 0);
    len = data.len;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_run_data_in(0, &cdb, cdb.len, &data, &len));
}

test "BOT data-OUT drives CBW, data, and CSW outcomes" {
    var cdb: [k_t_cdb_len]u8 = @splat(0);
    var data: [k_t_small_payload_len]u8 = @splat(0);
    var valid_csw: [k_t_csw_len]u8 = @splat(0);

    resetScript();
    try pushOutResult(c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_run_data_out(0, &cdb, cdb.len, &data, data.len));

    resetScript();
    try pushOutResult(c.k_ra8_ok);
    try pushOutResult(c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.internal_run_data_out(0, &cdb, cdb.len, &data, data.len));

    resetScript();
    c.g_usb_hmsc_state_bot_cov.device.bulk_out_max_packet = 0;
    buildValidCsw(&valid_csw, k_t_initial_tag);
    try pushOutResult(c.k_ra8_ok);
    try pushOutResult(c.k_ra8_ok);
    try pushInResult(c.k_ra8_ok, &valid_csw, valid_csw.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.internal_run_data_out(0, &cdb, cdb.len, &data, data.len));
}

test "READ CAPACITY propagates BOT failure and decodes success" {
    var block_count: u32 = 0;
    var block_size: u32 = 0;

    resetScript();
    try pushOutResult(c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_read_capacity_bot_cov(0, &block_count, &block_size),
    );

    resetScript();
    const capacity = [k_t_data_len]u8{ 0, 0, 0, k_t_last_lba, 0, 0, 2, 0 };
    var valid_csw: [k_t_csw_len]u8 = @splat(0);
    buildValidCsw(&valid_csw, k_t_initial_tag);
    try pushOutResult(c.k_ra8_ok);
    try pushInResult(c.k_ra8_ok, &capacity, capacity.len);
    try pushInResult(c.k_ra8_ok, &valid_csw, valid_csw.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_read_capacity_bot_cov(0, &block_count, &block_size));
    try std.testing.expectEqual(k_t_block_count, block_count);
    try std.testing.expectEqual(k_t_block_size, block_size);

    resetScript();
    const zero_capacity: [k_t_data_len]u8 = @splat(0);
    buildValidCsw(&valid_csw, k_t_initial_tag);
    try pushOutResult(c.k_ra8_ok);
    try pushInResult(c.k_ra8_ok, &zero_capacity, zero_capacity.len);
    try pushInResult(c.k_ra8_ok, &valid_csw, valid_csw.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_read_capacity_bot_cov(0, &block_count, &block_size));
    try std.testing.expectEqual(@as(u32, 1), block_count);
    try std.testing.expectEqual(k_t_block_size, block_size);
}

test "INQUIRY propagates failure and decodes success" {
    var response: c.ra8_usb_hmsc_inquiry_response_t = .{};

    resetScript();
    try pushOutResult(c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_hmsc_inquiry_bot_cov(0, &response));

    resetScript();
    var inquiry: [c.k_ra8_hmsc_inquiry_resp_len]u8 = @splat(0);
    inquiry[c.k_ra8_hmsc_inq_off_dev_type] = 0x65;
    inquiry[c.k_ra8_hmsc_inq_off_removable] = 0x80;
    inquiry[c.k_ra8_hmsc_inq_off_version] = 0x06;
    inquiry[c.k_ra8_hmsc_inq_off_vendor_id] = 'R';
    inquiry[c.k_ra8_hmsc_inq_off_vendor_id + 7] = '8';
    inquiry[c.k_ra8_hmsc_inq_off_product_id] = 'B';
    inquiry[c.k_ra8_hmsc_inq_off_product_id + 15] = 'K';
    inquiry[c.k_ra8_hmsc_inq_off_product_rev] = '0';
    inquiry[c.k_ra8_hmsc_inq_off_product_rev + 3] = '1';
    var valid_csw: [k_t_csw_len]u8 = @splat(0);
    buildValidCsw(&valid_csw, k_t_initial_tag);
    try pushOutResult(c.k_ra8_ok);
    try pushInResult(c.k_ra8_ok, &inquiry, inquiry.len);
    try pushInResult(c.k_ra8_ok, &valid_csw, valid_csw.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_inquiry_bot_cov(0, &response));
    try std.testing.expectEqual(@as(u8, 3), response.peripheral_qualifier);
    try std.testing.expectEqual(@as(u8, 5), response.peripheral_device_type);
    try std.testing.expectEqual(@as(u8, 1), response.removable);
    try std.testing.expectEqual(@as(u8, 6), response.version);
    try std.testing.expectEqual(@as(u8, 'R'), response.vendor_id[0]);
    try std.testing.expectEqual(@as(u8, '8'), response.vendor_id[7]);
    try std.testing.expectEqual(@as(u8, 'B'), response.product_id[0]);
    try std.testing.expectEqual(@as(u8, 'K'), response.product_id[15]);
    try std.testing.expectEqual(@as(u8, '0'), response.product_revision[0]);
    try std.testing.expectEqual(@as(u8, '1'), response.product_revision[3]);
}

test "READ(10) propagates data failure and completes" {
    var block: [c.k_ra8_hmsc_block_size_default]u8 = @splat(0);

    resetScript();
    try pushOutResult(c.k_ra8_ok);
    try pushInResult(c.k_ra8_err_hw_timeout, null, 0);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_hmsc_read10_bot_cov(0, 7, 1, &block));

    resetScript();
    try pushOutResult(c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_read10_bot_cov(0, 7, std.math.maxInt(u16), &block),
    );

    resetScript();
    const payload = [k_t_small_payload_len]u8{ 1, 2, 3, 4 };
    var valid_csw: [k_t_csw_len]u8 = @splat(0);
    buildValidCsw(&valid_csw, k_t_initial_tag);
    try pushOutResult(c.k_ra8_ok);
    try pushInResult(c.k_ra8_ok, &payload, payload.len);
    try pushInResult(c.k_ra8_ok, &valid_csw, valid_csw.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_read10_bot_cov(0, 7, 1, &block));
    try std.testing.expectEqual(payload[0], block[0]);
    try std.testing.expectEqual(payload[3], block[3]);
}

test "WRITE(10) propagates data failure and completes" {
    var block: [c.k_ra8_hmsc_block_size_default]u8 = @splat(0);

    resetScript();
    try pushOutResult(c.k_ra8_ok);
    try pushOutResult(c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_usb_hmsc_write10_bot_cov(0, 9, 1, &block));

    resetScript();
    try pushOutResult(c.k_ra8_err_hw_timeout);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_usb_hmsc_write10_bot_cov(0, 9, std.math.maxInt(u16), &block),
    );

    resetScript();
    var valid_csw: [k_t_csw_len]u8 = @splat(0);
    buildValidCsw(&valid_csw, k_t_initial_tag);
    for (0..9) |_| {
        try pushOutResult(c.k_ra8_ok);
    }
    try pushInResult(c.k_ra8_ok, &valid_csw, valid_csw.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_write10_bot_cov(0, 9, 1, &block));
    try std.testing.expectEqual(@as(u8, 9), s_out_index);
}

test "host MSC private copy has complete MC/DC vectors" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init_bot_cov(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_close_bot_cov());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_init_bot_cov(c.k_ra8_usb_speed_hs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_close_bot_cov());
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_init_bot_cov(@as(c.ra8_usb_speed_t, 9)),
    );
    try std.testing.expectEqual(c.k_ra8_hmsc_bulk_max_packet_fs, c.internal_bulk_max_packet(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_hmsc_bulk_max_packet_hs, c.internal_bulk_max_packet(c.k_ra8_usb_speed_hs));

    const cdb = [k_t_cdb_len]u8{ 0x12, 0, 0, 0, 0, 0 };
    var cbw: [c.k_ra8_hmsc_cbw_len]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_build_cbw_bot_cov(0, 0, false, &cdb, k_t_cdb_len, &cbw));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_build_cbw_bot_cov(0, 0, false, &cdb, 0, &cbw),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_build_cbw_bot_cov(0, 0, false, &cdb, @intCast(c.k_ra8_hmsc_cdb_max_len + 1), &cbw),
    );

    const expected_tag = k_t_initial_tag;
    var csw: [c.k_ra8_hmsc_csw_len]u8 = @splat(0);
    c.internal_pack_u32_le(c.k_ra8_hmsc_csw_signature, &csw[c.k_ra8_hmsc_csw_off_signature]);
    c.internal_pack_u32_le(expected_tag, &csw[c.k_ra8_hmsc_csw_off_tag]);
    var status: c.ra8_usb_hmsc_csw_status_t = c.k_ra8_hmsc_csw_status_passed;
    csw[c.k_ra8_hmsc_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_passed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw_bot_cov(&csw, expected_tag, &status));
    csw[c.k_ra8_hmsc_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_failed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw_bot_cov(&csw, expected_tag, &status));
    csw[c.k_ra8_hmsc_csw_off_status] = @intCast(c.k_ra8_hmsc_csw_status_phase_error);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_hmsc_decode_csw_bot_cov(&csw, expected_tag, &status));
    csw[c.k_ra8_hmsc_csw_off_status] = 0xFF;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_usb_hmsc_decode_csw_bot_cov(&csw, expected_tag, &status),
    );
    resetScript();
}

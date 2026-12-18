// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_ble.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const hal = @import("ra8_hal");

const k_test_byte_pkt_cmd: u8 = 0x01;
const k_test_byte_pkt_acl: u8 = 0x02;
const k_test_byte_pkt_event: u8 = 0x04;
const k_test_byte_evt_le_meta: u8 = 0x3E;
const k_test_byte_evt_subev_cc: u8 = 0x01;
const k_test_addr_byte_0: u8 = 0x11;
const k_test_addr_byte_1: u8 = 0x22;
const k_test_addr_byte_2: u8 = 0x33;
const k_test_addr_byte_3: u8 = 0x44;
const k_test_addr_byte_4: u8 = 0x55;
const k_test_addr_byte_5: u8 = 0x66;
const k_test_cfg_flag_bad: u8 = 2;

const k_test_op_le_set_adv_enable: u16 = 0x200A;
const k_test_scan_interval: u16 = 0x0040;
const k_test_scan_window: u16 = 0x0020;
const k_test_scan_bad: u16 = 0x0001;
const k_test_acl_handle: u16 = 0x0042;

var s_evt_count: i32 = 0;
var s_evt_last_code: u8 = 0;
var s_evt_last_plen: u8 = 0;
var s_evt_last_param0: u8 = 0;
var s_evt_last_ctx: ?*anyopaque = null;

fn stubEvtCb(ctx: ?*anyopaque, code: u8, params: [*c]const u8, plen: u8) callconv(.c) void {
    s_evt_count += 1;
    s_evt_last_code = code;
    s_evt_last_plen = plen;
    s_evt_last_param0 = if (plen > 0) params[0] else 0;
    s_evt_last_ctx = ctx;
}

var s_acl_count: i32 = 0;
var s_acl_last_handle: u16 = 0;
var s_acl_last_len: u16 = 0;
var s_acl_last_payload0: u8 = 0;

fn stubAclCb(ctx: ?*anyopaque, handle: u16, payload: [*c]const u8, len: u16) callconv(.c) void {
    _ = ctx;
    s_acl_count += 1;
    s_acl_last_handle = handle;
    s_acl_last_len = len;
    s_acl_last_payload0 = if (len > 0) payload[0] else 0;
}

fn prepOpen() !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ble_close();
    _ = c.ra8_ble_unbind_transport();
    const cfg: c.ra8_ble_config_t = .{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, hal.ble.ra8_ble_test_bind_loopback());
    hal.ble.ra8_ble_test_reset_capture();
}

const BleTestExt = struct {
    last_tx: [300]u8 = @splat(0),
    last_tx_len: u16 = 0,
    tx_calls: u32 = 0,
    poll_calls: u32 = 0,
    push_on_poll: bool = false,
    send_ret: c.ra8_err_t = c.k_ra8_ok,
    poll_ret: c.ra8_err_t = c.k_ra8_ok,
    push_err: c.ra8_err_t = c.k_ra8_ok,
};

fn extSend(ctx: ?*anyopaque, h4_pkt: [*c]const u8, len: u16) callconv(.c) c.ra8_err_t {
    const ext: *BleTestExt = @ptrCast(@alignCast(ctx.?));
    ext.tx_calls += 1;
    ext.last_tx_len = len;
    const take: usize = @min(@as(usize, len), ext.last_tx.len);
    @memcpy(ext.last_tx[0..take], h4_pkt[0..take]);
    return ext.send_ret;
}

fn extPoll(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const ext: *BleTestExt = @ptrCast(@alignCast(ctx.?));
    ext.poll_calls += 1;
    if (ext.push_on_poll) {
        const cc_evt = [_]u8{ 0x04, 0x0E, 0x03, 0x01, 0x0A, 0x20 };
        ext.push_err = c.ra8_ble_rx_push(&cc_evt, cc_evt.len);
        ext.push_on_poll = false;
    }
    return ext.poll_ret;
}

test "ble unbound refuses implicit loopback" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ble_close();
    _ = c.ra8_ble_unbind_transport();
    const cfg: c.ra8_ble_config_t = .{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_open(&cfg));
    hal.ble.ra8_ble_test_reset_capture();

    const param = [_]u8{0x01};
    const acl_body = [_]u8{ 0xAA, 0xBB };
    const addr = [_]u8{ 0x01, 0x02, 0x03, 0x04, 0x05, 0xC6 };
    const evt = [_]u8{ 0x04, 0x0E, 0x00 };
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, &param, 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_ble_hci_send_acl_data(k_test_acl_handle, &acl_body, acl_body.len),
    );
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ble_rx_push(&evt, evt.len));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ble_dispatch());
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ble_set_random_address(&addr));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ble_set_advertising_data(&param, 1));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ble_set_advertising_enable(1));
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_ble_scan_start(1, k_test_scan_interval, k_test_scan_window),
    );

    var cap_len: u16 = 99;
    _ = hal.ble.ra8_ble_test_tx_capture(&cap_len);
    try std.testing.expectEqual(@as(u16, 0), cap_len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_close());
}

test "ble open + close" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ble_close();
    const cfg: c.ra8_ble_config_t = .{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_close());
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_close());
}

test "ble open validates its descriptor" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ble_close();

    const bad_osc_range: c.ra8_ble_config_t = .{ .use_external_osc = k_test_cfg_flag_bad, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_open(&bad_osc_range));
    const bad_sleep_range: c.ra8_ble_config_t = .{ .use_external_osc = 0, .deep_sleep_enable = k_test_cfg_flag_bad };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_open(&bad_sleep_range));

    const osc_requested: c.ra8_ble_config_t = .{ .use_external_osc = 1, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_ble_open(&osc_requested));
    const sleep_requested: c.ra8_ble_config_t = .{ .use_external_osc = 0, .deep_sleep_enable = 1 };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_ble_open(&sleep_requested));

    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, null, 0),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_close());

    const good: c.ra8_ble_config_t = .{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_open(&good));

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_ble_open(&osc_requested));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_open(&good));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_close());
}

test "ble open NULL cfg" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ble_close();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ble_open(null));
}

test "ble cmd before open rejected" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ble_close();
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, null, 0),
    );
}

test "ble hci_send_command framing" {
    try prepOpen();
    const params = [_]u8{ 0xAA, 0xBB, 0xCC };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, &params, params.len),
    );
    var cap_len: u16 = 0;
    const cap = hal.ble.ra8_ble_test_tx_capture(&cap_len);
    try std.testing.expectEqual(@as(u16, 7), cap_len);
    try std.testing.expectEqual(k_test_byte_pkt_cmd, cap[0]);
    try std.testing.expectEqual(@as(u8, 0x0A), cap[1]);
    try std.testing.expectEqual(@as(u8, 0x20), cap[2]);
    try std.testing.expectEqual(@as(u8, 3), cap[3]);
    try std.testing.expectEqual(@as(u8, 0xAA), cap[4]);
    try std.testing.expectEqual(@as(u8, 0xBB), cap[5]);
    try std.testing.expectEqual(@as(u8, 0xCC), cap[6]);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, null, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, null, 1),
    );
}

test "ble hci_send_acl_data framing" {
    try prepOpen();
    const payload = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ble_hci_send_acl_data(k_test_acl_handle, &payload, payload.len),
    );
    var cap_len: u16 = 0;
    const cap = hal.ble.ra8_ble_test_tx_capture(&cap_len);
    try std.testing.expectEqual(@as(u16, 9), cap_len);
    try std.testing.expectEqual(k_test_byte_pkt_acl, cap[0]);
    try std.testing.expectEqual(@as(u8, 0x42), cap[1]);
    try std.testing.expectEqual(@as(u8, 0x00), cap[2]);
    try std.testing.expectEqual(@as(u8, 0x04), cap[3]);
    try std.testing.expectEqual(@as(u8, 0x00), cap[4]);
    try std.testing.expectEqual(@as(u8, 0xDE), cap[5]);
}

test "ble event dispatch synthesises LE_Connection_Complete" {
    try prepOpen();
    s_evt_count = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_attach_event_handler(stubEvtCb, @ptrFromInt(0xCD)));
    const inj = [_]u8{
        k_test_byte_pkt_event,
        k_test_byte_evt_le_meta,
        2,
        k_test_byte_evt_subev_cc,
        0x77,
    };
    hal.ble.ra8_ble_test_inject_rx(&inj, inj.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_dispatch());
    try std.testing.expectEqual(@as(i32, 1), s_evt_count);
    try std.testing.expectEqual(k_test_byte_evt_le_meta, s_evt_last_code);
    try std.testing.expectEqual(@as(u8, 2), s_evt_last_plen);
    try std.testing.expectEqual(k_test_byte_evt_subev_cc, s_evt_last_param0);
    try std.testing.expectEqual(@as(usize, 0xCD), @intFromPtr(s_evt_last_ctx.?));
}

test "ble acl dispatch" {
    try prepOpen();
    s_acl_count = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_attach_acl_handler(stubAclCb, null));
    const inj = [_]u8{ k_test_byte_pkt_acl, 0x42, 0x00, 0x02, 0x00, 0xA5, 0x5A };
    hal.ble.ra8_ble_test_inject_rx(&inj, inj.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_dispatch());
    try std.testing.expectEqual(@as(i32, 1), s_acl_count);
    try std.testing.expectEqual(@as(u16, 0x0042), s_acl_last_handle);
    try std.testing.expectEqual(@as(u16, 2), s_acl_last_len);
    try std.testing.expectEqual(@as(u8, 0xA5), s_acl_last_payload0);
}

test "ble set_random_address" {
    try prepOpen();
    const addr = [_]u8{
        k_test_addr_byte_0,
        k_test_addr_byte_1,
        k_test_addr_byte_2,
        k_test_addr_byte_3,
        k_test_addr_byte_4,
        k_test_addr_byte_5,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_set_random_address(&addr));
    var cap_len: u16 = 0;
    const cap = hal.ble.ra8_ble_test_tx_capture(&cap_len);
    try std.testing.expectEqual(@as(u16, 10), cap_len);
    try std.testing.expectEqual(@as(u8, 0x05), cap[1]);
    try std.testing.expectEqual(@as(u8, 0x20), cap[2]);
    try std.testing.expectEqual(@as(u8, 6), cap[3]);
    try std.testing.expectEqual(k_test_addr_byte_0, cap[4]);
    try std.testing.expectEqual(k_test_addr_byte_5, cap[9]);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ble_set_random_address(null));
}

test "ble set_advertising_data" {
    try prepOpen();
    const data = [_]u8{ 0x02, 0x01, 0x06, 0x00, 0x00 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_set_advertising_data(&data, data.len));
    var cap_len: u16 = 0;
    const cap = hal.ble.ra8_ble_test_tx_capture(&cap_len);
    try std.testing.expectEqual(@as(u16, 36), cap_len);
    try std.testing.expectEqual(@as(u8, 0x08), cap[1]);
    try std.testing.expectEqual(@as(u8, 0x20), cap[2]);
    try std.testing.expectEqual(@as(u8, 32), cap[3]);
    try std.testing.expectEqual(@as(u8, 5), cap[4]);
    try std.testing.expectEqual(@as(u8, 0x02), cap[5]);
    try std.testing.expectEqual(@as(u8, 0x00), cap[35]);

    const big: [c.k_ra8_ble_adv_data_max + 1]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_set_advertising_data(&big, big.len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ble_set_advertising_data(null, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_set_advertising_data(null, 0));
}

test "ble set_advertising_enable" {
    try prepOpen();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_set_advertising_enable(1));
    var cap_len: u16 = 0;
    const cap = hal.ble.ra8_ble_test_tx_capture(&cap_len);
    try std.testing.expectEqual(@as(u16, 5), cap_len);
    try std.testing.expectEqual(@as(u8, 0x0A), cap[1]);
    try std.testing.expectEqual(@as(u8, 0x20), cap[2]);
    try std.testing.expectEqual(@as(u8, 1), cap[3]);
    try std.testing.expectEqual(@as(u8, 1), cap[4]);
}

test "ble scan_start emits two HCI commands" {
    try prepOpen();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_scan_start(1, k_test_scan_interval, k_test_scan_window));
    var cap_len: u16 = 0;
    const cap = hal.ble.ra8_ble_test_tx_capture(&cap_len);
    try std.testing.expectEqual(@as(u16, 17), cap_len);
    try std.testing.expectEqual(@as(u8, 0x0B), cap[1]);
    try std.testing.expectEqual(@as(u8, 0x20), cap[2]);
    try std.testing.expectEqual(@as(u8, 7), cap[3]);
    try std.testing.expectEqual(@as(u8, 1), cap[4]);
    try std.testing.expectEqual(@as(u8, k_test_scan_interval & 0xFF), cap[5]);
    try std.testing.expectEqual(@as(u8, k_test_scan_interval >> 8), cap[6]);
    try std.testing.expectEqual(@as(u8, k_test_scan_window & 0xFF), cap[7]);
    try std.testing.expectEqual(@as(u8, k_test_scan_window >> 8), cap[8]);
    try std.testing.expectEqual(k_test_byte_pkt_cmd, cap[11]);
    try std.testing.expectEqual(@as(u8, 0x0C), cap[12]);
    try std.testing.expectEqual(@as(u8, 0x20), cap[13]);
    try std.testing.expectEqual(@as(u8, 2), cap[14]);
    try std.testing.expectEqual(@as(u8, 1), cap[15]);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_scan_start(0, k_test_scan_bad, k_test_scan_bad));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ble_scan_start(0, k_test_scan_window, k_test_scan_interval),
    );
}

test "ble dispatch before open rejected" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ble_close();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ble_dispatch());
}

test "ble attach handlers detach + reattach" {
    try prepOpen();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_attach_event_handler(null, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_attach_acl_handler(null, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_dispatch());
}

test "ble MC/DC: hci_send_command + scan_start range decisions" {
    try prepOpen();
    const pbuf = [_]u8{ 0, 0, 0, 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, null, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, &pbuf, 0));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, null, 4),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_scan_start(0, k_test_scan_interval, k_test_scan_window));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ble_scan_start(0, k_test_scan_bad, k_test_scan_window),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_scan_start(0, 0xFFFF, k_test_scan_window));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_ble_scan_start(0, k_test_scan_interval, k_test_scan_bad),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_scan_start(0, k_test_scan_interval, 0xFFFF));
}

test "ble MC/DC: send_acl_data + inject_rx arg pairs" {
    try prepOpen();
    const pl = [_]u8{ 0, 0, 0, 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_hci_send_acl_data(k_test_acl_handle, &pl, pl.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_hci_send_acl_data(k_test_acl_handle, null, 0));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ble_hci_send_acl_data(k_test_acl_handle, null, 4));

    const inj = [_]u8{ 0xAA, 0xBB };
    hal.ble.ra8_ble_test_inject_rx(&inj, inj.len);
    hal.ble.ra8_ble_test_inject_rx(null, 4);
    hal.ble.ra8_ble_test_inject_rx(&inj, 0);
}

test "ble external transport bind, rx_push and unbind" {
    _ = c.ra8_ble_unbind_transport();

    const bad_no_send: c.ra8_ble_transport_t = .{ .send = null, .poll = null, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ble_bind_transport(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ble_bind_transport(&bad_no_send));
    _ = c.ra8_ble_close();
    const closed_evt = [_]u8{ 0x04, 0x0F, 0x00 };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ble_rx_push(null, 3));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ble_rx_push(&closed_evt, 3));

    try prepOpen();
    s_evt_count = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_attach_event_handler(stubEvtCb, null));

    var ext: BleTestExt = .{ .send_ret = c.k_ra8_ok, .poll_ret = c.k_ra8_ok, .push_on_poll = true };
    const tr: c.ra8_ble_transport_t = .{ .send = extSend, .poll = extPoll, .ctx = &ext };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_bind_transport(&tr));

    const param = [_]u8{0x01};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, &param, 1),
    );
    try std.testing.expectEqual(@as(u32, 1), ext.tx_calls);
    try std.testing.expectEqual(@as(u16, 5), ext.last_tx_len);
    try std.testing.expectEqual(k_test_byte_pkt_cmd, ext.last_tx[0]);

    const acl_body = [_]u8{ 0xAA, 0xBB };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_hci_send_acl_data(k_test_acl_handle, &acl_body, 2));
    try std.testing.expectEqual(@as(u32, 2), ext.tx_calls);
    try std.testing.expectEqual(@as(u16, 7), ext.last_tx_len);
    try std.testing.expectEqual(k_test_byte_pkt_acl, ext.last_tx[0]);

    var loop_tx_len: u16 = 99;
    _ = hal.ble.ra8_ble_test_tx_capture(&loop_tx_len);
    try std.testing.expectEqual(@as(u16, 0), loop_tx_len);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_dispatch());
    try std.testing.expectEqual(c.k_ra8_ok, ext.push_err);
    try std.testing.expectEqual(@as(u32, 1), ext.poll_calls);
    try std.testing.expectEqual(@as(i32, 1), s_evt_count);
    try std.testing.expectEqual(@as(u8, 0x0E), s_evt_last_code);

    const bad_cmd = [_]u8{ 0x01, 0x03, 0x0C, 0x00 };
    const bad_trunc = [_]u8{ 0x04, 0x0E, 0x03, 0x01 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_rx_push(&bad_cmd, bad_cmd.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ble_rx_push(&bad_trunc, bad_trunc.len));

    ext.send_ret = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, &param, 1),
    );
    ext.poll_ret = c.k_ra8_err_hw_error;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_ble_dispatch());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_unbind_transport());
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, &param, 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_ble_hci_send_acl_data(k_test_acl_handle, &acl_body, 2),
    );
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_ble_dispatch());
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_ble_rx_push(&closed_evt, closed_evt.len),
    );
    _ = hal.ble.ra8_ble_test_tx_capture(&loop_tx_len);
    try std.testing.expectEqual(@as(u16, 0), loop_tx_len);

    try std.testing.expectEqual(c.k_ra8_ok, hal.ble.ra8_ble_test_bind_loopback());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ble_hci_send_command(k_test_op_le_set_adv_enable, &param, 1),
    );
    _ = hal.ble.ra8_ble_test_tx_capture(&loop_tx_len);
    try std.testing.expectEqual(@as(u16, 5), loop_tx_len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ble_close());
}

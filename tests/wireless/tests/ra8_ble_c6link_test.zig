// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: `ra8_ble` over `libs/ra8_ble_host/src/ble_hci_c6link.zig` and `fw_c6link`.

const std = @import("std");
const c = @import("wireless_test_compat");
const c6m = @import("c6_model_api").forC(c);
const hal = @import("ra8_hal");

const k_scan_interval: u16 = 0x0040;
const k_scan_window: u16 = 0x0020;
const k_acl_handle: u16 = 0x0042;

var s_evt_count: i32 = 0;
var s_evt_code: u8 = 0;
var s_evt_plen: u8 = 0;
var s_evt_param0: u8 = 0;
var s_acl_count: i32 = 0;
var s_acl_handle: u16 = 0;
var s_acl_len: u16 = 0;
var s_acl_first: u8 = 0;

fn errCode(val: anytype) c.ra8_err_t {
    return @intCast(val);
}

fn onHciEvt(ctx: ?*anyopaque, evt_code: u8, params: [*c]const u8, len: u8) callconv(.c) void {
    _ = ctx;
    s_evt_count += 1;
    s_evt_code = evt_code;
    s_evt_plen = len;
    s_evt_param0 = if (len > 0) params[0] else 0;
}

fn onHciAcl(ctx: ?*anyopaque, handle: u16, payload: [*c]const u8, len: u16) callconv(.c) void {
    _ = ctx;
    s_acl_count += 1;
    s_acl_handle = handle;
    s_acl_len = len;
    s_acl_first = if (len > 0) payload[0] else 0;
}

fn prepStack() !void {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ble_hci_c6link_deinit());
    _ = c.ra8_ble_close();
    c6m.priv_c6link_test_bringup();

    const cfg = c.ra8_ble_config_t{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_open(&cfg));
    hal.ble.ra8_ble_test_reset_capture();
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ble_hci_c6link_init(c6m.priv_c6link_test_link()));
    try std.testing.expect(c.ble_hci_c6link_is_bound());

    s_evt_count = 0;
    s_evt_code = 0;
    s_evt_plen = 0;
    s_evt_param0 = 0;
    s_acl_count = 0;
    s_acl_handle = 0;
    s_acl_len = 0;
    s_acl_first = 0;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_attach_event_handler(onHciEvt, null));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_attach_acl_handler(onHciAcl, null));
}

// MC/DC: exercises error guards in `ble_hci_c6link_init` for null and closed link.
test "ble_hci_c6link init/deinit guards" {
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ble_hci_c6link_deinit());
    try std.testing.expect(!c.ble_hci_c6link_is_bound());
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ble_hci_c6link_init(null));

    var closed_link = std.mem.zeroes(c.fw_c6link_t);
    try std.testing.expectEqual(errCode(c.k_ra8_err_not_initialized), c.ble_hci_c6link_init(&closed_link));
    try std.testing.expect(!c.ble_hci_c6link_is_bound());

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model().*.fail_req = @intCast(c.RPC_ID__Req_FeatureControl);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_protocol_error),
        c.ble_hci_c6link_init(c6m.priv_c6link_test_link()),
    );
    try std.testing.expect(!c.ble_hci_c6link_is_bound());
    try std.testing.expect(!c6m.ra8_c6_model().*.bt_inited);
    try std.testing.expect(!c6m.ra8_c6_model().*.bt_enabled);

    c6m.ra8_c6_model().*.fail_req = 0;
    c6m.ra8_c6_model().*.bt_already_inited = true;
    const cfg = c.ra8_ble_config_t{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_open(&cfg));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ble_hci_c6link_init(c6m.priv_c6link_test_link()));
    try std.testing.expect(c.ble_hci_c6link_is_bound());
    try std.testing.expect(c6m.ra8_c6_model().*.bt_inited);
    try std.testing.expect(c6m.ra8_c6_model().*.bt_enabled);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ble_hci_c6link_deinit());
    try std.testing.expect(!c6m.ra8_c6_model().*.bt_inited);
    try std.testing.expect(!c6m.ra8_c6_model().*.bt_enabled);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_close());
}

// MC/DC: exercises full TX path from `ra8_ble` commands and ACL packets into
// `ra8_c6_model` SPI framing with valid esp-hosted checksums and H4 octet 11.
test "ble_hci_c6link outbound command and ACL framing" {
    try prepStack();

    const bd_addr = [6]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0xC6 };
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_set_random_address(&bd_addr));
    const model = &c6m.ra8_c6_model()[0];
    try std.testing.expectEqual(@as(u8, 0x01), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 9), model.hci_tx_len);
    try std.testing.expectEqual(@as(u8, 0x05), model.hci_tx[0]);
    try std.testing.expectEqual(@as(u8, 0x20), model.hci_tx[1]);
    try std.testing.expectEqual(@as(u8, 6), model.hci_tx[2]);
    try std.testing.expectEqualSlices(u8, &bd_addr, model.hci_tx[3..9]);

    const adv_payload = [3]u8{ 0x02, 0x01, 0x06 };
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_ble_set_advertising_data(&adv_payload, adv_payload.len),
    );
    try std.testing.expectEqual(@as(u8, 0x01), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 35), model.hci_tx_len);
    try std.testing.expectEqual(@as(u8, 0x08), model.hci_tx[0]);
    try std.testing.expectEqual(@as(u8, 0x20), model.hci_tx[1]);
    try std.testing.expectEqual(@as(u8, 32), model.hci_tx[2]);
    try std.testing.expectEqual(@as(u8, 3), model.hci_tx[3]);
    try std.testing.expectEqual(@as(u8, 0x00), model.hci_tx[34]);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_scan_start(1, k_scan_interval, k_scan_window));
    try std.testing.expectEqual(@as(u8, 0x01), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u8, 0x0C), model.hci_tx[0]);
    try std.testing.expectEqual(@as(u8, 0x20), model.hci_tx[1]);
    try std.testing.expectEqual(@as(u8, 2), model.hci_tx[2]);
    try std.testing.expectEqual(@as(u8, 1), model.hci_tx[3]);

    const acl_data = [3]u8{ 0xDE, 0xAD, 0xBE };
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_ble_hci_send_acl_data(k_acl_handle, &acl_data, acl_data.len),
    );
    try std.testing.expectEqual(@as(u8, 0x02), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 7), model.hci_tx_len);
    try std.testing.expectEqual(@as(u8, 0x42), model.hci_tx[0]);
    try std.testing.expectEqual(@as(u8, 0x00), model.hci_tx[1]);
    try std.testing.expectEqual(@as(u8, 3), model.hci_tx[2]);
    try std.testing.expectEqualSlices(u8, &acl_data, model.hci_tx[4..7]);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ble_hci_c6link_deinit());
    try std.testing.expect(!c.ble_hci_c6link_is_bound());
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_close());
}

// MC/DC: exercises inbound H4 event and ACL delivery via `ra8_ble_dispatch`,
// idle handshake timeout suppression on poll, and SPI error propagation.
test "ble_hci_c6link inbound dispatch and transport faults" {
    try prepStack();

    const evt_cc = [7]u8{ 0x04, 0x0E, 0x04, 0x01, 0x0A, 0x20, 0x00 };
    const acl_rx = [8]u8{ 0x02, 0x42, 0x00, 0x03, 0x00, 0x5A, 0x6B, 0x7C };
    c6m.ra8_c6_model_emit_hci(&evt_cc, evt_cc.len);
    c6m.ra8_c6_model_emit_hci(&acl_rx, acl_rx.len);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_dispatch());
    try std.testing.expectEqual(@as(i32, 1), s_evt_count);
    try std.testing.expectEqual(@as(u8, 0x0E), s_evt_code);
    try std.testing.expectEqual(@as(u8, 4), s_evt_plen);
    try std.testing.expectEqual(@as(u8, 0x01), s_evt_param0);
    try std.testing.expectEqual(@as(i32, 1), s_acl_count);
    try std.testing.expectEqual(k_acl_handle, s_acl_handle);
    try std.testing.expectEqual(@as(u16, 3), s_acl_len);
    try std.testing.expectEqual(@as(u8, 0x5A), s_acl_first);

    // Idle handshake miss during dispatch poll returns k_ra8_ok cleanly.
    const model = &c6m.ra8_c6_model()[0];
    model.handshake = false;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_dispatch());
    // Outbound TX preserves handshake timeout error so callers know TX failed.
    try std.testing.expectEqual(errCode(c.k_ra8_err_hw_timeout), c.ra8_ble_set_advertising_enable(1));

    // Real SPI bus faults propagate on both poll and TX paths.
    model.handshake = true;
    model.fail_transfer = true;
    try std.testing.expectEqual(errCode(c.k_ra8_err_spi_error), c.ra8_ble_dispatch());
    try std.testing.expectEqual(errCode(c.k_ra8_err_spi_error), c.ra8_ble_set_advertising_enable(0));

    // After deinit, ra8_ble stays unbound and does not fall back to loopback.
    model.fail_transfer = false;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ble_hci_c6link_deinit());
    try std.testing.expect(!c.ble_hci_c6link_is_bound());
    try std.testing.expectEqual(errCode(c.k_ra8_err_not_initialized), c.ra8_ble_set_advertising_enable(1));
    try std.testing.expectEqual(errCode(c.k_ra8_err_not_initialized), c.ra8_ble_dispatch());
    var loop_len: u16 = 0;
    _ = hal.ble.ra8_ble_test_tx_capture(&loop_len);
    try std.testing.expectEqual(@as(u16, 0), loop_len);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_ble_close());
}

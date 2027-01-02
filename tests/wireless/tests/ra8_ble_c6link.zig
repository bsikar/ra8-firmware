// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: `ra8_ble` over `libs/net/ra8_ble_host/src/ble_hci_c6link.zig` and `fw_c6link`.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_c6proto = @import("ra8_c6proto");
const fw_c6link = @import("fw_c6link");
const ble_host = @import("ra8_ble_host");
const mocks = @import("ra8_test_mocks");
const c6_model = @import("ra8_c6_model");
const c6link_model = @import("ra8_c6link_model");
const fw_err = fw_core.err;
const ext_ic = @import("ra8_ext_ic");

const scan_interval: u16 = 0x0040;
const scan_window: u16 = 0x0020;
const acl_handle: u16 = 0x0042;

var evt_count: i32 = 0;
var test_evt_code: u8 = 0;
var evt_plen: u8 = 0;
var evt_param0: u8 = 0;
var acl_count: i32 = 0;
var test_acl_handle: u16 = 0;
var acl_len: u16 = 0;
var acl_first: u8 = 0;

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn onHciEvt(ctx: ?*anyopaque, evt_code: u8, params: ?[*]const u8, len: u8) void {
    _ = ctx;
    evt_count += 1;
    test_evt_code = evt_code;
    evt_plen = len;
    evt_param0 = if (len > 0) params.?[0] else 0;
}

fn onHciAcl(ctx: ?*anyopaque, handle: u16, payload: ?[*]const u8, len: u16) void {
    _ = ctx;
    acl_count += 1;
    test_acl_handle = handle;
    acl_len = len;
    acl_first = if (len > 0) payload.?[0] else 0;
}

fn prepStack() !void {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(errCode(fw_err.ok), ble_host.hci_c6link.ble_hci_c6link_deinit());
    _ = ext_ic.abi.ra8_ble_close();
    c6link_model.bringup();

    const cfg = ext_ic.ble.Config{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_open(&cfg));
    ext_ic.ble.ra8_ble_test_reset_capture();
    try std.testing.expectEqual(errCode(fw_err.ok), ble_host.hci_c6link.ble_hci_c6link_init(c6link_model.link()));
    try std.testing.expect(ble_host.hci_c6link.ble_hci_c6link_is_bound());

    evt_count = 0;
    test_evt_code = 0;
    evt_plen = 0;
    evt_param0 = 0;
    acl_count = 0;
    test_acl_handle = 0;
    acl_len = 0;
    acl_first = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_attach_event_handler(onHciEvt, null));
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_attach_acl_handler(onHciAcl, null));
}

// MC/DC: exercises error guards in `ble_hci_c6link_init` for null and closed link.
test "ble_hci_c6link init/deinit guards" {
    try std.testing.expectEqual(errCode(fw_err.ok), ble_host.hci_c6link.ble_hci_c6link_deinit());
    try std.testing.expect(!ble_host.hci_c6link.ble_hci_c6link_is_bound());
    try std.testing.expectEqual(errCode(fw_err.null_ptr), ble_host.hci_c6link.ble_hci_c6link_init(null));

    var closed_link: fw_c6link.Link = .{};
    try std.testing.expectEqual(errCode(fw_err.not_initialized), ble_host.hci_c6link.ble_hci_c6link_init(&closed_link));
    try std.testing.expect(!ble_host.hci_c6link.ble_hci_c6link_is_bound());

    c6link_model.bringup();
    c6_model.ra8_c6_model().*.fail_req = @intCast(@as(i32, @intCast(@backingInt(ra8_c6proto.RpcId.req_feature_control))));
    try std.testing.expectEqual(
        errCode(fw_err.protocol_error),
        ble_host.hci_c6link.ble_hci_c6link_init(c6link_model.link()),
    );
    try std.testing.expect(!ble_host.hci_c6link.ble_hci_c6link_is_bound());
    try std.testing.expect(!c6_model.ra8_c6_model().*.bt_inited);
    try std.testing.expect(!c6_model.ra8_c6_model().*.bt_enabled);

    c6_model.ra8_c6_model().*.fail_req = 0;
    c6_model.ra8_c6_model().*.bt_already_inited = true;
    const cfg = ext_ic.ble.Config{ .use_external_osc = 0, .deep_sleep_enable = 0 };
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_open(&cfg));
    try std.testing.expectEqual(errCode(fw_err.ok), ble_host.hci_c6link.ble_hci_c6link_init(c6link_model.link()));
    try std.testing.expect(ble_host.hci_c6link.ble_hci_c6link_is_bound());
    try std.testing.expect(c6_model.ra8_c6_model().*.bt_inited);
    try std.testing.expect(c6_model.ra8_c6_model().*.bt_enabled);
    try std.testing.expectEqual(errCode(fw_err.ok), ble_host.hci_c6link.ble_hci_c6link_deinit());
    try std.testing.expect(!c6_model.ra8_c6_model().*.bt_inited);
    try std.testing.expect(!c6_model.ra8_c6_model().*.bt_enabled);
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_close());
}

// MC/DC: exercises full TX path from `ra8_ble` commands and ACL packets into
// `ra8_c6_model` SPI framing with valid esp-hosted checksums and H4 octet 11.
test "ble_hci_c6link outbound command and ACL framing" {
    try prepStack();

    const bd_addr = [6]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0xC6 };
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_set_random_address(&bd_addr));
    const model = c6_model.ra8_c6_model();
    try std.testing.expectEqual(@as(u8, 0x01), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 9), model.hci_tx_len);
    try std.testing.expectEqual(@as(u8, 0x05), model.hci_tx[0]);
    try std.testing.expectEqual(@as(u8, 0x20), model.hci_tx[1]);
    try std.testing.expectEqual(@as(u8, 6), model.hci_tx[2]);
    try std.testing.expectEqualSlices(u8, &bd_addr, model.hci_tx[3..9]);

    const adv_payload = [3]u8{ 0x02, 0x01, 0x06 };
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        ext_ic.abi.ra8_ble_set_advertising_data(&adv_payload, adv_payload.len),
    );
    try std.testing.expectEqual(@as(u8, 0x01), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 35), model.hci_tx_len);
    try std.testing.expectEqual(@as(u8, 0x08), model.hci_tx[0]);
    try std.testing.expectEqual(@as(u8, 0x20), model.hci_tx[1]);
    try std.testing.expectEqual(@as(u8, 32), model.hci_tx[2]);
    try std.testing.expectEqual(@as(u8, 3), model.hci_tx[3]);
    try std.testing.expectEqual(@as(u8, 0x00), model.hci_tx[34]);

    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_scan_start(1, scan_interval, scan_window));
    try std.testing.expectEqual(@as(u8, 0x01), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u8, 0x0C), model.hci_tx[0]);
    try std.testing.expectEqual(@as(u8, 0x20), model.hci_tx[1]);
    try std.testing.expectEqual(@as(u8, 2), model.hci_tx[2]);
    try std.testing.expectEqual(@as(u8, 1), model.hci_tx[3]);

    const acl_data = [3]u8{ 0xDE, 0xAD, 0xBE };
    try std.testing.expectEqual(
        errCode(fw_err.ok),
        ext_ic.abi.ra8_ble_hci_send_acl_data(acl_handle, &acl_data, acl_data.len),
    );
    try std.testing.expectEqual(@as(u8, 0x02), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 7), model.hci_tx_len);
    try std.testing.expectEqual(@as(u8, 0x42), model.hci_tx[0]);
    try std.testing.expectEqual(@as(u8, 0x00), model.hci_tx[1]);
    try std.testing.expectEqual(@as(u8, 3), model.hci_tx[2]);
    try std.testing.expectEqualSlices(u8, &acl_data, model.hci_tx[4..7]);

    try std.testing.expectEqual(errCode(fw_err.ok), ble_host.hci_c6link.ble_hci_c6link_deinit());
    try std.testing.expect(!ble_host.hci_c6link.ble_hci_c6link_is_bound());
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_close());
}

// MC/DC: exercises inbound H4 event and ACL delivery via `ra8_ble_dispatch`,
// idle handshake timeout suppression on poll, and SPI error propagation.
test "ble_hci_c6link inbound dispatch and transport faults" {
    try prepStack();

    const evt_cc = [7]u8{ 0x04, 0x0E, 0x04, 0x01, 0x0A, 0x20, 0x00 };
    const acl_rx = [8]u8{ 0x02, 0x42, 0x00, 0x03, 0x00, 0x5A, 0x6B, 0x7C };
    c6_model.ra8_c6_model_emit_hci(&evt_cc, evt_cc.len);
    c6_model.ra8_c6_model_emit_hci(&acl_rx, acl_rx.len);

    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_dispatch());
    try std.testing.expectEqual(@as(i32, 1), evt_count);
    try std.testing.expectEqual(@as(u8, 0x0E), test_evt_code);
    try std.testing.expectEqual(@as(u8, 4), evt_plen);
    try std.testing.expectEqual(@as(u8, 0x01), evt_param0);
    try std.testing.expectEqual(@as(i32, 1), acl_count);
    try std.testing.expectEqual(acl_handle, test_acl_handle);
    try std.testing.expectEqual(@as(u16, 3), acl_len);
    try std.testing.expectEqual(@as(u8, 0x5A), acl_first);

    // Idle handshake miss during dispatch poll returns ra8_ok cleanly.
    const model = c6_model.ra8_c6_model();
    model.handshake = false;
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_dispatch());
    // Outbound TX preserves handshake timeout error so callers know TX failed.
    try std.testing.expectEqual(errCode(fw_err.hw_timeout), ext_ic.abi.ra8_ble_set_advertising_enable(1));

    // Real SPI bus faults propagate on both poll and TX paths.
    model.handshake = true;
    model.fail_transfer = true;
    try std.testing.expectEqual(errCode(fw_err.spi_error), ext_ic.abi.ra8_ble_dispatch());
    try std.testing.expectEqual(errCode(fw_err.spi_error), ext_ic.abi.ra8_ble_set_advertising_enable(0));

    // After deinit, ra8_ble stays unbound and does not fall back to loopback.
    model.fail_transfer = false;
    try std.testing.expectEqual(errCode(fw_err.ok), ble_host.hci_c6link.ble_hci_c6link_deinit());
    try std.testing.expect(!ble_host.hci_c6link.ble_hci_c6link_is_bound());
    try std.testing.expectEqual(errCode(fw_err.not_initialized), ext_ic.abi.ra8_ble_set_advertising_enable(1));
    try std.testing.expectEqual(errCode(fw_err.not_initialized), ext_ic.abi.ra8_ble_dispatch());
    var loop_len: u16 = 0;
    _ = ext_ic.ble.ra8_ble_test_tx_capture(&loop_len);
    try std.testing.expectEqual(@as(u16, 0), loop_len);
    try std.testing.expectEqual(errCode(fw_err.ok), ext_ic.abi.ra8_ble_close());
}

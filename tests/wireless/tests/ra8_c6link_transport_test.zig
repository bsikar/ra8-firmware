// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Transport, framing, RPC-guard, and remote-error facade tests.

const std = @import("std");
const c = @import("c");
const c6m = @import("c6_model_api").forC(c);

const k_stray_len: u16 = 16;
const k_junk_len: u16 = 3;
const k_hdr_off_lo: usize = 4;
const k_stray_first: u16 = 0xF0;
const k_junk_octet: u8 = 0xFF;

var s_oversize: [c.k_ra8_c6link_frame_bytes]u8 = @splat(0);

const HciRxCap = struct {
    calls: u8 = 0,
    last_len: u16 = 0,
    last_pkt: [32]u8 = @splat(0),
};

fn errCode(val: anytype) c.ra8_err_t {
    return @intCast(val);
}

fn captureHciRx(ctx: ?*anyopaque, frame: [*c]const u8, len: u16) callconv(.c) void {
    const cap: *HciRxCap = @ptrCast(@alignCast(ctx));
    cap.calls += 1;
    cap.last_len = len;
    const take: usize = @min(@as(usize, len), cap.last_pkt.len);
    @memcpy(cap.last_pkt[0..take], frame[0..take]);
}

// MC/DC: `(len == 0) || (len > k_ra8_c6link_max_payload)` in `ra8_c6link_eth_send`.
test "c6link Ethernet data plane" {
    c6m.priv_c6link_test_bringup();
    var frame: [c6m.k_c6m_eth_len]u8 = @splat(0);
    for (&frame, 0..) |*b, i| {
        b.* = @truncate(0x20 + i);
    }
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_eth_send(c6m.priv_c6link_test_link(), &frame, frame.len),
    );
    try std.testing.expectEqual(@as(u16, @intCast(c6m.k_c6m_eth_len)), c6m.ra8_c6_model().*.eth_tx_len);
    try std.testing.expectEqualSlices(u8, &frame, c6m.ra8_c6_model().*.eth_tx[0..frame.len]);

    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.ra8_c6link_eth_send(c6m.priv_c6link_test_link(), &frame, 0),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.ra8_c6link_eth_send(c6m.priv_c6link_test_link(), &frame, @as(u16, @intCast(c.k_ra8_c6link_max_payload)) + 1),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_eth_send(c6m.priv_c6link_test_link(), null, 1),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_eth_send(null, &frame, 1));

    c6m.priv_c6link_test_bringup();
    c6m.ra8_c6_model_emit_eth();
    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 2, &stats));
    try std.testing.expectEqual(@as(u16, @intCast(c6m.k_c6m_eth_len)), c6m.priv_c6link_test_rx_len());
    try std.testing.expectEqual(@as(u32, 1), stats.eth_in);

    c6m.priv_c6link_test_bringup();
    const slot = c6m.ra8_c6_model_slot();
    c.priv_c6link_frame_seal(slot, @intCast(c.ESP_PRIV_IF), 0, 4);
    stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 2, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.unrouted);
    try std.testing.expectEqual(@as(u16, 0), c6m.priv_c6link_test_rx_len());

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_close(c6m.priv_c6link_test_link()));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_initialized),
        c.ra8_c6link_eth_send(c6m.priv_c6link_test_link(), &frame, frame.len),
    );
}

test "c6link HCI data plane" {
    c6m.priv_c6link_test_bringup();

    const cmd_reset = [4]u8{ 0x01, 0x03, 0x0C, 0x00 };
    const acl_pkt = [7]u8{ 0x02, 0x42, 0x00, 0x02, 0x00, 0xAA, 0xBB };
    const bad_evt = [4]u8{ 0x04, 0x0E, 0x01, 0x00 };

    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_hci_send(c6m.priv_c6link_test_link(), &cmd_reset, cmd_reset.len),
    );
    const model = &c6m.ra8_c6_model()[0];
    try std.testing.expectEqual(@as(u8, 0x01), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 3), model.hci_tx_len);
    try std.testing.expectEqualSlices(u8, cmd_reset[1..], model.hci_tx[0..3]);

    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_hci_send(c6m.priv_c6link_test_link(), &acl_pkt, acl_pkt.len),
    );
    try std.testing.expectEqual(@as(u8, 0x02), model.hci_tx_pkt_type);
    try std.testing.expectEqual(@as(u16, 6), model.hci_tx_len);
    try std.testing.expectEqualSlices(u8, acl_pkt[1..], model.hci_tx[0..6]);

    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_hci_send(null, &cmd_reset, 4));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_hci_send(c6m.priv_c6link_test_link(), null, 4),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.ra8_c6link_hci_send(c6m.priv_c6link_test_link(), &cmd_reset, 1),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.ra8_c6link_hci_send(
            c6m.priv_c6link_test_link(),
            &cmd_reset,
            @as(u16, @intCast(c.k_ra8_c6link_hci_max_packet)) + 1,
        ),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.ra8_c6link_hci_send(c6m.priv_c6link_test_link(), &bad_evt, 4),
    );

    c6m.priv_c6link_test_bringup();
    var cap: HciRxCap = .{};
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_set_hci_rx(null, captureHciRx, &cap));
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.ra8_c6link_set_hci_rx(c6m.priv_c6link_test_link(), captureHciRx, &cap),
    );

    const evt_cc = [7]u8{ 0x04, 0x0E, 0x04, 0x01, 0x03, 0x0C, 0x00 };
    c6m.ra8_c6_model_emit_hci(&evt_cc, evt_cc.len);
    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 2, &stats));
    try std.testing.expectEqual(@as(u8, 1), cap.calls);
    try std.testing.expectEqual(@as(u16, evt_cc.len), cap.last_len);
    try std.testing.expectEqualSlices(u8, &evt_cc, cap.last_pkt[0..evt_cc.len]);
    try std.testing.expectEqual(@as(u16, 0), c6m.priv_c6link_test_rx_len());
    try std.testing.expectEqual(@as(u32, 0), stats.eth_in);
    try std.testing.expectEqual(@as(u32, 0), stats.unrouted);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_set_hci_rx(c6m.priv_c6link_test_link(), null, null));
    c6m.ra8_c6_model_emit_hci(&evt_cc, evt_cc.len);
    stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 2, &stats));
    try std.testing.expectEqual(@as(u8, 1), cap.calls);
    try std.testing.expectEqual(@as(u32, 0), stats.unrouted);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_close(c6m.priv_c6link_test_link()));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_initialized),
        c.ra8_c6link_set_hci_rx(c6m.priv_c6link_test_link(), captureHciRx, &cap),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_initialized),
        c.ra8_c6link_hci_send(c6m.priv_c6link_test_link(), &cmd_reset, 4),
    );
}

test "c6link transport faults" {
    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model().*.handshake = false;
    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_hw_timeout),
        c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 8, &stats),
    );
    try std.testing.expectEqual(@as(u32, 0), stats.transfers);
    try std.testing.expectEqual(@as(u32, @intCast(c.k_ra8_c6link_hs_giveup)), stats.hs_timeouts);

    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model().*.fail_transfer = true;
    stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_spi_error),
        c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 8, &stats),
    );

    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model().*.fail_transfer = true;
    var fw = std.mem.zeroes(c.ra8_c6link_fw_version_t);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_spi_error),
        c.ra8_c6link_fw_version(c6m.priv_c6link_test_link(), &fw),
    );

    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model().*.fail_transfer = true;
    const frame: [c6m.k_c6m_eth_len]u8 = @splat(0);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_spi_error),
        c.ra8_c6link_eth_send(c6m.priv_c6link_test_link(), &frame, frame.len),
    );

    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model().*.handshake = false;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_hw_timeout),
        c.ra8_c6link_eth_send(c6m.priv_c6link_test_link(), &frame, frame.len),
    );

    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_poll(null, 1, null));
    c6m.priv_c6link_test_reset();
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 0, null),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_close(c6m.priv_c6link_test_link()));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_initialized),
        c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 1, null),
    );
}

test "c6link undecodable control frames" {
    c6m.priv_c6link_test_reset();
    var slot = c6m.ra8_c6_model_slot();
    const hdr_bytes: usize = @intCast(c.k_ra8_c6link_header_bytes);
    for (0..k_stray_len) |i| {
        slot[hdr_bytes + i] = @truncate(k_stray_first + i);
    }
    c.priv_c6link_frame_seal(slot, @intCast(c.ESP_SERIAL_IF), 0, k_stray_len);

    slot = c6m.ra8_c6_model_slot();
    const payload = slot + hdr_bytes;
    var body_at: u16 = 0;
    try std.testing.expectEqual(
        errCode(c.k_ra8_ok),
        c.priv_c6link_tlv_open(payload, @intCast(c.k_ra8_c6link_max_payload), k_junk_len, &body_at),
    );
    for (0..k_junk_len) |i| {
        payload[body_at + i] = k_junk_octet;
    }
    c.priv_c6link_frame_seal(slot, @intCast(c.ESP_SERIAL_IF), 0, body_at + k_junk_len);

    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 4, &stats));
    try std.testing.expectEqual(@as(u32, 2), stats.undecodable);
    try std.testing.expectEqual(@as(u8, 0), c6m.priv_c6link_test_event_count());
}

test "c6link rejected and unmodelled frames" {
    c6m.priv_c6link_test_reset();

    var slot = c6m.ra8_c6_model_slot();
    c.priv_c6link_frame_seal(slot, @intCast(c.ESP_SERIAL_IF), 0, k_junk_len);
    slot[k_hdr_off_lo] = 0;

    slot = c6m.ra8_c6_model_slot();
    c.priv_c6link_frame_seal(slot, @intCast(c.ESP_SERIAL_IF), 0, k_junk_len);
    slot[@intCast(c.k_ra8_c6link_header_bytes)] +%= 1;

    c6m.ra8_c6_model_emit_unmodelled_event();
    c6m.ra8_c6_model_emit_inbound_request();

    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 8, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.malformed);
    try std.testing.expectEqual(@as(u32, 1), stats.bad_checksum);
    try std.testing.expectEqual(@as(u32, 2), stats.rpc_in);
    try std.testing.expectEqual(@as(u32, 1), stats.undecodable);
    try std.testing.expectEqual(@as(u8, 0), c6m.priv_c6link_test_event_count());

    c6m.priv_c6link_test_reset();
    c6m.ra8_c6_model_emit_hollow_events();
    stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 4, &stats));
    try std.testing.expectEqual(@as(u8, 2), c6m.priv_c6link_test_event_count());
    const ev0 = &c6m.priv_c6link_test_event(0)[0];
    const ev1 = &c6m.priv_c6link_test_event(1)[0];
    try std.testing.expectEqual(@as(c.ra8_c6link_event_kind_t, @intCast(c.k_ra8_c6link_event_sta_connected)), ev0.kind);
    try std.testing.expectEqual(@as(u8, 0), ev0.ssid_len);
    try std.testing.expectEqual(@as(c.ra8_c6link_event_kind_t, @intCast(c.k_ra8_c6link_event_sta_disconnected)), ev1.kind);
    try std.testing.expectEqual(@as(u16, 0), ev1.reason);
}

// MC/DC: `(link == nullptr) || (req == nullptr) || (take == nullptr)`.
test "c6link request guards" {
    c6m.priv_c6link_test_bringup();

    var req = std.mem.zeroes(c.Rpc);
    var take = c.ra8_c6link_take_ctx_t{
        .link = c6m.priv_c6link_test_link(),
        .out = null,
        .rpc_id = 0,
    };
    c.rpc__init(&req);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.priv_c6link_rpc_call(null, &req, 0, c.priv_c6link_take_resp, &take),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.priv_c6link_rpc_call(c6m.priv_c6link_test_link(), null, 0, c.priv_c6link_take_resp, &take),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.priv_c6link_rpc_call(c6m.priv_c6link_test_link(), &req, 0, null, &take),
    );

    const link = &c6m.priv_c6link_test_link()[0];
    link.tx_len = 1;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_busy),
        c.priv_c6link_rpc_call(link, &req, 0, c.priv_c6link_take_resp, &take),
    );
    link.tx_len = 0;

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_close(link));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_initialized),
        c.priv_c6link_rpc_call(link, &req, 0, c.priv_c6link_take_resp, &take),
    );

    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.priv_c6link_pump(null, 1, &stats));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.priv_c6link_pump(link, 1, null));

    c6m.priv_c6link_test_bringup();
    var huge = std.mem.zeroes(c.RpcEventESPInit);
    c.rpc__event__espinit__init(&huge);
    huge.init_data.data = &s_oversize;
    huge.init_data.len = s_oversize.len;

    var big = std.mem.zeroes(c.Rpc);
    c.rpc__init(&big);
    big.msg_type = c.RPC_TYPE__Req;
    big.msg_id = c.RPC_ID__Req_GetCoprocessorFwVersion;
    big.payload_case = c.RPC__PAYLOAD_EVENT_ESP_INIT;
    big.unnamed_0.event_esp_init = &huge;
    const link2 = &c6m.priv_c6link_test_link()[0];
    @memset(&link2.tx, k_junk_octet);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.priv_c6link_rpc_call(link2, &big, 0, c.priv_c6link_take_resp, &take),
    );
    try std.testing.expect(std.mem.allEqual(u8, &link2.tx, 0));
}

// MC/DC: private entry-point null guards, `(if_type == ESP_STA_IF) || (if_type == ESP_AP_IF)`,
// and `armed || (tx_len != 0U)`.
test "c6link facade guard vectors" {
    c6m.priv_c6link_test_reset();

    var ev = std.mem.zeroes(c.ra8_c6link_event_t);
    ev.kind = @intCast(c.k_ra8_c6link_event_boot);
    var view = std.mem.zeroes(c.ra8_c6link_rx_view_t);
    view.offset = @intCast(c.k_ra8_c6link_header_bytes);
    view.len = 1;
    view.if_type = @intCast(c.ESP_STA_IF);
    var payload: [4]u8 = @splat(0);

    c.priv_c6link_emit(c6m.priv_c6link_test_link(), &ev);
    try std.testing.expectEqual(@as(u8, 1), c6m.priv_c6link_test_event_count());
    c.priv_c6link_emit(null, &ev);
    c.priv_c6link_emit(c6m.priv_c6link_test_link(), null);
    try std.testing.expectEqual(@as(u8, 1), c6m.priv_c6link_test_event_count());

    try std.testing.expect(!c.priv_c6link_dispatch(c6m.priv_c6link_test_link(), &view));
    try std.testing.expect(!c.priv_c6link_dispatch(null, &view));
    try std.testing.expect(!c.priv_c6link_dispatch(c6m.priv_c6link_test_link(), null));

    try std.testing.expect(!c.priv_c6link_rpc_consume(c6m.priv_c6link_test_link(), &payload, payload.len));
    try std.testing.expect(!c.priv_c6link_rpc_consume(null, &payload, payload.len));
    try std.testing.expect(!c.priv_c6link_rpc_consume(c6m.priv_c6link_test_link(), null, payload.len));

    var fault = std.mem.zeroes(c.ra8_c6link_fault_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_last_fault(c6m.priv_c6link_test_link(), &fault));
    try std.testing.expectEqual(errCode(c.k_ra8_err_null_ptr), c.ra8_c6link_last_fault(null, &fault));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.ra8_c6link_last_fault(c6m.priv_c6link_test_link(), null),
    );

    c6m.priv_c6link_test_reset();
    const slot = c6m.ra8_c6_model_slot();
    c.priv_c6link_frame_seal(slot, @intCast(c.ESP_AP_IF), 0, @intCast(c6m.k_c6m_eth_len));
    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(c6m.priv_c6link_test_link(), 2, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.eth_in);
    try std.testing.expectEqual(@as(u16, @intCast(c6m.k_c6m_eth_len)), c6m.priv_c6link_test_rx_len());

    c6m.priv_c6link_test_reset();
    var req = std.mem.zeroes(c.Rpc);
    var take = c.ra8_c6link_take_ctx_t{
        .link = c6m.priv_c6link_test_link(),
        .out = null,
        .rpc_id = 0,
    };
    c.rpc__init(&req);
    const link = &c6m.priv_c6link_test_link()[0];
    link.wait.armed = true;
    link.tx_len = 0;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_busy),
        c.priv_c6link_rpc_call(link, &req, 0, c.priv_c6link_take_resp, &take),
    );
    link.wait.armed = false;
}

test "c6link remote error mapping" {
    c6m.priv_c6link_test_reset();
    const link = c6m.priv_c6link_test_link();
    try std.testing.expectEqual(errCode(c.k_ra8_err_no_mem), c.priv_c6link_resp(link, 1, c.ESP_ERR_NO_MEM));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_arg),
        c.priv_c6link_resp(link, 2, c.ESP_ERR_INVALID_ARG),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_state),
        c.priv_c6link_resp(link, 3, c.ESP_ERR_INVALID_STATE),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.priv_c6link_resp(link, 4, c.ESP_ERR_INVALID_SIZE),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_not_found), c.priv_c6link_resp(link, 5, c.ESP_ERR_NOT_FOUND));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_not_supported),
        c.priv_c6link_resp(link, 6, c.ESP_ERR_NOT_SUPPORTED),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_timeout), c.priv_c6link_resp(link, 7, c.ESP_ERR_TIMEOUT));
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_protocol_error),
        c.priv_c6link_resp(link, 8, c.ESP_ERR_INVALID_RESPONSE),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_checksum_mismatch),
        c.priv_c6link_resp(link, 9, c.ESP_ERR_INVALID_CRC),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_access_denied),
        c.priv_c6link_resp(link, 10, c.ESP_ERR_NOT_ALLOWED),
    );
    try std.testing.expectEqual(errCode(c.k_ra8_err_protocol_error), c.priv_c6link_resp(link, 11, c.ESP_FAIL));
    var fault = std.mem.zeroes(c.ra8_c6link_fault_t);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_last_fault(link, &fault));
    try std.testing.expectEqual(@as(u32, 11), fault.rpc_id);
    try std.testing.expectEqual(@as(i32, @intCast(c.ESP_FAIL)), fault.resp);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.priv_c6link_resp(link, 12, c.ESP_OK));
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_last_fault(link, &fault));
    try std.testing.expectEqual(@as(u32, 0), fault.rpc_id);
    try std.testing.expectEqual(@as(i32, @intCast(c.ESP_OK)), fault.resp);
}

test "c6link RA8FW-276 bootup PRIV INIT tolerance" {
    const boot_init = [14]u8{
        @intCast(c.ESP_PRIV_EVENT_INIT),
        12,
        @intCast(c.ESP_PRIV_FIRMWARE_CHIP_ID),
        1,
        0x0D,
        @intCast(c.ESP_PRIV_CAPABILITY),
        1,
        0x60,
        @intCast(c.ESP_PRIV_FIRMWARE_VERSION),
        4,
        11,
        12,
        2,
        0,
    };

    c6m.priv_c6link_test_reset();
    var slot = c6m.ra8_c6_model_slot();
    const hdr_bytes: usize = @intCast(c.k_ra8_c6link_header_bytes);
    @memcpy(slot[hdr_bytes .. hdr_bytes + boot_init.len], &boot_init);
    c.priv_c6link_frame_seal(slot, @intCast(c.ESP_PRIV_IF), 0, boot_init.len);
    slot[0] = @intCast((@as(u8, @intCast(c.ESP_PRIV_IF)) & 0x0F) | (1 << 4));

    var stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    var link = &c6m.priv_c6link_test_link()[0];
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(link, 2, &stats));
    try std.testing.expectEqual(@as(u32, 1), stats.data);
    try std.testing.expectEqual(@as(u32, 0), stats.bad_checksum);
    try std.testing.expectEqual(@as(u32, 0), stats.unrouted);
    try std.testing.expectEqual(@as(u32, 1), stats.events);
    try std.testing.expect(link.boot_seen);
    try std.testing.expectEqual(@as(u8, 1), c6m.priv_c6link_test_event_count());
    try std.testing.expectEqual(
        @as(c.ra8_c6link_event_kind_t, @intCast(c.k_ra8_c6link_event_boot)),
        c6m.priv_c6link_test_event(0).*.kind,
    );

    c6m.priv_c6link_test_reset();
    slot = c6m.ra8_c6_model_slot();
    const non_init = [2]u8{ 0x23, 0 };
    @memcpy(slot[hdr_bytes .. hdr_bytes + non_init.len], &non_init);
    c.priv_c6link_frame_seal(slot, @intCast(c.ESP_PRIV_IF), 0, non_init.len);
    slot[0] = @intCast((@as(u8, @intCast(c.ESP_PRIV_IF)) & 0x0F) | (1 << 4));

    stats = std.mem.zeroes(c.ra8_c6link_stats_t);
    link = &c6m.priv_c6link_test_link()[0];
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_poll(link, 1, &stats));
    try std.testing.expectEqual(@as(u32, 0), stats.data);
    try std.testing.expectEqual(@as(u32, 1), stats.bad_checksum);
    try std.testing.expectEqual(@as(u32, 0), stats.events);
    try std.testing.expect(!link.boot_seen);
    try std.testing.expectEqual(@as(u8, 0), c6m.priv_c6link_test_event_count());
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Golden wire-parity, full RPC round-trip, unknown-field forward-compat, and
//! end-to-end SPI transport loopback tests for `ra8_zig_c6proto`.

const std = @import("std");
const testing = std.testing;
const c6 = @import("ra8_zig_c6proto");
const schema = c6.schema;
const spi = c6.spi_frame;

fn roundTrip(msg: *const schema.RpcMessage) !schema.RpcMessage {
    var buf: [2048]u8 = undefined;
    const expected_len = try c6.encodedRpcSize(msg);
    const encoded = try c6.encodeRpc(msg, &buf);
    try testing.expectEqual(expected_len, encoded.len);
    return try c6.decodeRpc(encoded);
}

test "golden protobuf wire bytes match esp_hosted_rpc.proto / protobuf-c" {
    var buf: [64]u8 = undefined;

    // 1) Req_WifiStart (msg_type=1, msg_id=280, uid=1, field 280 len=0)
    // field 280, wire_type 2 => (280<<3)|2 = 2242 = 0x8C2 => varint [0xC2, 0x11]
    const req_start = schema.RpcMessage.initCmd(1, .wifi_start);
    const enc_start = try c6.encodeRpc(&req_start, &buf);
    const golden_start = [_]u8{
        0x08, 0x01, // field 1: msg_type = Req (1)
        0x10, 0x98, 0x02, // field 2: msg_id = Req_WifiStart (280)
        0x18, 0x01, // field 3: uid = 1
        0xC2, 0x11, 0x00, // field 280: req_wifi_start = {} (len 0)
    };
    try testing.expectEqualSlices(u8, &golden_start, enc_start);

    // 2) Req_SetWifiMode (msg_type=1, msg_id=260, uid=2, mode=1)
    // field 260, wire_type 2 => (260<<3)|2 = 2082 = 0x822 => varint [0xA2, 0x10]
    const req_mode = schema.RpcMessage.initCmd(2, .{ .set_wifi_mode = .{ .mode = 1 } });
    const enc_mode = try c6.encodeRpc(&req_mode, &buf);
    const golden_mode = [_]u8{
        0x08, 0x01,
        0x10, 0x84,
        0x02, 0x18,
        0x02, 0xA2,
        0x10, 0x02,
        0x08, 0x01,
    };
    try testing.expectEqualSlices(u8, &golden_mode, enc_mode);

    // 3) Resp_WifiStaGetRssi with negative RSSI (-65)
    // field 597, wire_type 2 => (597<<3)|2 = 4778 = 0x12AA => varint [0xAA, 0x25]
    const resp_rssi = schema.RpcMessage.initResp(9, .{ .wifi_sta_get_rssi = .{ .resp = 0, .rssi = -65 } });
    const enc_rssi = try c6.encodeRpc(&resp_rssi, &buf);
    const dec_rssi = try c6.decodeRpc(enc_rssi);
    try testing.expectEqual(schema.RpcType.resp, dec_rssi.msg_type);
    try testing.expectEqual(schema.RpcId.resp_wifi_sta_get_rssi, dec_rssi.msg_id);
    try testing.expectEqual(@as(u32, 9), dec_rssi.uid);
    try testing.expectEqual(@as(i32, -65), dec_rssi.payload.resp.wifi_sta_get_rssi.rssi);
}

test "all bare ctrl_cmd and status-only ctrl_resp round-trip" {
    const bare_cmds = [_]schema.CtrlCmd{
        .get_wifi_mode,
        .ota_activate,
        .wifi_get_ps,
        .ota_begin,
        .ota_end,
        .wifi_get_max_tx_power,
        .wifi_deinit,
        .wifi_start,
        .wifi_stop,
        .wifi_connect,
        .wifi_disconnect,
        .wifi_scan_stop,
        .wifi_scan_get_ap_num,
        .wifi_clear_ap_list,
        .wifi_sta_get_ap_info,
        .wifi_get_channel,
        .wifi_get_country,
        .wifi_sta_get_rssi,
        .get_coprocessor_fw_version,
        .wifi_scan_get_ap_record,
    };
    for (bare_cmds, 1..) |cmd, idx| {
        const msg = schema.RpcMessage.initCmd(@intCast(idx), cmd);
        const got = try roundTrip(&msg);
        try testing.expectEqual(msg.msg_type, got.msg_type);
        try testing.expectEqual(msg.msg_id, got.msg_id);
        try testing.expectEqual(msg.uid, got.uid);
        try testing.expectEqual(std.meta.activeTag(cmd), std.meta.activeTag(got.payload.cmd));
        try testing.expect(schema.respIdForReq(msg.msg_id) != null);
    }

    const status_resps = [_]schema.CtrlResp{
        .{ .set_mac_address = .{ .resp = 0 } },
        .{ .set_wifi_mode = .{ .resp = -1 } },
        .{ .ota_activate = .{ .resp = 0 } },
        .{ .wifi_set_ps = .{ .resp = 0 } },
        .{ .ota_begin = .{ .resp = 0 } },
        .{ .ota_write = .{ .resp = -259 } },
        .{ .ota_end = .{ .resp = 0 } },
        .{ .wifi_set_max_tx_power = .{ .resp = 0 } },
        .{ .config_heartbeat = .{ .resp = 0 } },
        .{ .wifi_init = .{ .resp = 0 } },
        .{ .wifi_deinit = .{ .resp = 0 } },
        .{ .wifi_start = .{ .resp = 0 } },
        .{ .wifi_stop = .{ .resp = 0 } },
        .{ .wifi_connect = .{ .resp = -12 } },
        .{ .wifi_disconnect = .{ .resp = 0 } },
        .{ .wifi_set_config = .{ .resp = 0 } },
        .{ .wifi_scan_start = .{ .resp = 0 } },
        .{ .wifi_scan_stop = .{ .resp = 0 } },
        .{ .wifi_clear_ap_list = .{ .resp = 0 } },
        .{ .wifi_set_channel = .{ .resp = 0 } },
        .{ .wifi_set_country = .{ .resp = 0 } },
    };
    for (status_resps, 100..) |resp, idx| {
        const msg = schema.RpcMessage.initResp(@intCast(idx), resp);
        const got = try roundTrip(&msg);
        try testing.expectEqual(msg.msg_id, got.msg_id);
        try testing.expectEqual(resp.status(), got.payload.resp.status());
    }
}

test "nested Wi-Fi init, STA/AP config, scan config, and feature control round-trip" {
    // 1) WifiInit with all 24 fields populated
    const init_msg = schema.RpcMessage.initCmd(10, .{
        .wifi_init = .{ .cfg = .{
            .static_rx_buf_num = 10,
            .dynamic_rx_buf_num = 32,
            .tx_buf_type = 1,
            .static_tx_buf_num = 0,
            .dynamic_tx_buf_num = 32,
            .cache_tx_buf_num = 4,
            .csi_enable = 1,
            .ampdu_rx_enable = 1,
            .ampdu_tx_enable = 1,
            .amsdu_tx_enable = 0,
            .nvs_enable = 1,
            .nano_enable = 0,
            .rx_ba_win = 6,
            .wifi_task_core_id = 0,
            .beacon_max_len = 752,
            .mgmt_sbuf_num = 32,
            .feature_caps = 0xDEAD_BEEF_1234_5678,
            .sta_disconnected_pm = true,
            .espnow_max_encrypt_num = 7,
            .magic = 0x1F2F3F4F,
            .rx_mgmt_buf_type = 1,
            .rx_mgmt_buf_num = 5,
            .tx_hetb_queue_num = 2,
            .dump_hesigb_enable = 1,
        } },
    });
    const got_init = try roundTrip(&init_msg);
    try testing.expectEqual(init_msg.payload.cmd.wifi_init.cfg.?, got_init.payload.cmd.wifi_init.cfg.?);

    // 2) WifiSetConfig (STA)
    const sta_msg = schema.RpcMessage.initCmd(11, .{
        .wifi_set_config = .{
            .iface = 0,
            .cfg = .{ .sta = .{
                .ssid = try schema.BoundedBytes(33).fromSlice("LabWiFi-5G"),
                .password = try schema.BoundedBytes(65).fromSlice("hunter2-secret-pass"),
                .scan_method = 1,
                .bssid_set = true,
                .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xAA, 0xBB, 0xCC, 0x11, 0x22, 0x33 }),
                .channel = 6,
                .listen_interval = 3,
                .sort_method = 1,
                .threshold = .{ .rssi = -85, .authmode = 3, .rssi_5g_adjustment = 5 },
                .pmf_cfg = .{ .capable = true, .required = false },
                .bitmask = 0x05,
                .sae_pwe_h2e = 2,
                .failure_retry_cnt = 4,
                .he_bitmask = 0x11,
                .sae_h2e_identifier = try schema.BoundedBytes(32).fromSlice("h2e-id"),
                .sae_pk_mode = 1,
            } },
        },
    });
    const got_sta = try roundTrip(&sta_msg);
    const decoded_sta = got_sta.payload.cmd.wifi_set_config.cfg.?.sta;
    try testing.expectEqualSlices(u8, "LabWiFi-5G", decoded_sta.ssid.slice());
    try testing.expectEqualSlices(u8, "hunter2-secret-pass", decoded_sta.password.slice());
    try testing.expectEqual(@as(i32, -85), decoded_sta.threshold.?.rssi);
    try testing.expect(decoded_sta.pmf_cfg.?.capable);
    try testing.expectEqualSlices(u8, "h2e-id", decoded_sta.sae_h2e_identifier.slice());

    // 3) WifiGetConfig response (AP)
    const ap_resp = schema.RpcMessage.initResp(12, .{
        .wifi_get_config = .{
            .resp = 0,
            .iface = 1,
            .cfg = .{ .ap = .{
                .ssid = try schema.BoundedBytes(33).fromSlice("RA8-SoftAP"),
                .ssid_len = 10,
                .channel = 11,
                .authmode = 3,
                .max_connection = 4,
                .beacon_interval = 100,
                .ftm_responder = true,
                .bss_max_idle_cfg = .{ .period = 30, .protected_keep_alive = true },
                .gtk_rekey_interval = 600,
            } },
        },
    });
    const got_ap = try roundTrip(&ap_resp);
    try testing.expectEqualSlices(u8, "RA8-SoftAP", got_ap.payload.resp.wifi_get_config.cfg.?.ap.ssid.slice());
    try testing.expectEqual(@as(u32, 30), got_ap.payload.resp.wifi_get_config.cfg.?.ap.bss_max_idle_cfg.?.period);

    // 4) FeatureControl (BLE init/enable)
    const bt_req = schema.RpcMessage.initCmd(13, .{
        .feature_control = .{
            .feature = .bluetooth,
            .command = .bt_init,
            .option = .bt_deinit_release_memory,
        },
    });
    const got_bt = try roundTrip(&bt_req);
    try testing.expectEqual(schema.RpcFeature.bluetooth, got_bt.payload.cmd.feature_control.feature);
    try testing.expectEqual(schema.RpcFeatureCommand.bt_init, got_bt.payload.cmd.feature_control.command);
    try testing.expectEqual(schema.RpcFeatureOption.bt_deinit_release_memory, got_bt.payload.cmd.feature_control.option);
}

test "scan AP records response, firmware version, and all ctrl_event variants round-trip" {
    // 1) Scan AP records
    var scan_resp: schema.CtrlResp = .{ .wifi_scan_get_ap_records = .{ .resp = 0, .number = 2 } };
    _ = scan_resp.wifi_scan_get_ap_records.ap_records.append(.{
        .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 1, 2, 3, 4, 5, 6 }),
        .ssid = try schema.BoundedBytes(33).fromSlice("AP-One"),
        .primary = 1,
        .rssi = -48,
        .authmode = 3,
        .country = .{ .cc = try schema.BoundedBytes(4).fromSlice("US"), .schan = 1, .nchan = 11, .max_tx_power = 20 },
        .he_ap = .{ .bitmask = 0x3F, .bssid_index = 2 },
    });
    _ = scan_resp.wifi_scan_get_ap_records.ap_records.append(.{
        .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 6, 5, 4, 3, 2, 1 }),
        .ssid = try schema.BoundedBytes(33).fromSlice("AP-Two"),
        .primary = 11,
        .rssi = -79,
        .authmode = 6,
    });
    const scan_msg = schema.RpcMessage.initResp(20, scan_resp);
    const got_scan = try roundTrip(&scan_msg);
    const recs = got_scan.payload.resp.wifi_scan_get_ap_records.ap_records.slice();
    try testing.expectEqual(@as(usize, 2), recs.len);
    try testing.expectEqualSlices(u8, "AP-One", recs[0].ssid.slice());
    try testing.expectEqual(@as(i32, -48), recs[0].rssi);
    try testing.expectEqualSlices(u8, "US", recs[0].country.?.cc.slice());
    try testing.expectEqualSlices(u8, "AP-Two", recs[1].ssid.slice());

    // 2) Coprocessor FW Version
    const fw_msg = schema.RpcMessage.initResp(21, .{
        .get_coprocessor_fw_version = .{
            .resp = 0,
            .major1 = 2,
            .minor1 = 12,
            .patch1 = 11,
            .revision = 1,
            .chip_id = 13,
            .idf_target = try schema.BoundedBytes(16).fromSlice("esp32c6"),
        },
    });
    const got_fw = try roundTrip(&fw_msg);
    try testing.expectEqual(@as(u32, 2), got_fw.payload.resp.get_coprocessor_fw_version.major1);
    try testing.expectEqualSlices(u8, "esp32c6", got_fw.payload.resp.get_coprocessor_fw_version.idf_target.slice());

    // 3) Events
    const events = [_]schema.CtrlEvent{
        .{ .esp_init = .{ .init_data = "boot", .cp_reset_reason = 3 } },
        .{ .heartbeat = .{ .hb_num = 77 } },
        .{ .ap_sta_connected = .{ .resp = 0, .mac = try schema.BoundedBytes(18).fromSlice(&[_]u8{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60 }), .aid = 1, .is_mesh_child = false } },
        .{ .ap_sta_disconnected = .{ .resp = 0, .mac = try schema.BoundedBytes(18).fromSlice(&[_]u8{ 0x10, 0x20, 0x30, 0x40, 0x50, 0x60 }), .aid = 1, .reason = 8 } },
        .{ .wifi_event_no_args = .{ .resp = 0, .event_id = 2 } },
        .{ .sta_scan_done = .{ .resp = 0, .scan_done = .{ .status = 0, .number = 5, .scan_id = 2 } } },
        .{ .sta_connected = .{ .resp = 0, .sta_connected = .{
            .ssid = try schema.BoundedBytes(33).fromSlice("HomeNet"),
            .ssid_len = 7,
            .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01 }),
            .channel = 6,
            .authmode = 3,
            .aid = 2,
        } } },
        .{ .sta_disconnected = .{ .resp = 0, .sta_disconnected = .{
            .ssid = try schema.BoundedBytes(33).fromSlice("HomeNet"),
            .ssid_len = 7,
            .bssid = try schema.BoundedBytes(6).fromSlice(&[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01 }),
            .reason = 201,
            .rssi = -90,
        } } },
        .{ .dhcp_dns_status = .{
            .iface = 0,
            .net_link_up = 1,
            .dhcp_up = 1,
            .dhcp_ip = try schema.BoundedBytes(16).fromSlice("192.168.1.42"),
            .dhcp_nm = try schema.BoundedBytes(16).fromSlice("255.255.255.0"),
            .dhcp_gw = try schema.BoundedBytes(16).fromSlice("192.168.1.1"),
            .dns_up = 1,
            .dns_ip = try schema.BoundedBytes(16).fromSlice("1.1.1.1"),
            .dns_type = 0,
            .resp = 0,
        } },
        .{ .custom_rpc = .{ .resp = 0, .custom_event_id = 9001, .data = "custom-bytes" } },
    };
    for (events, 30..) |ev, idx| {
        const msg = schema.RpcMessage.initEvent(@intCast(idx), ev);
        const got = try roundTrip(&msg);
        try testing.expectEqual(schema.RpcType.event, got.msg_type);
        try testing.expectEqual(ev.rpcId(), got.msg_id);
        try testing.expectEqual(std.meta.activeTag(ev), std.meta.activeTag(got.payload.event));
    }
}

test "forward compatibility: unknown fields skipped and unknown oneof captured" {
    var buf: [128]u8 = undefined;
    var enc = c6.Encoder.init(&buf);
    try enc.writeUint32(1, @backingInt(schema.RpcType.resp));
    try enc.writeUint32(2, 650); // unmodelled Resp_GpioInputEnable
    try enc.writeUint32(3, 55);
    try enc.writeFixed64(99, 0xCAFEBABE12345678); // unknown top-level field
    try enc.writeBytesAlways(650, &[_]u8{ 0x08, 0x00 });

    const decoded = try c6.decodeRpc(enc.written());
    try testing.expectEqual(@as(u32, 55), decoded.uid);
    try testing.expectEqual(@as(u32, 650), @backingInt(decoded.msg_id));
    try testing.expectEqual(@as(u29, 650), decoded.payload.unknown.field_number);
    try testing.expectEqualSlices(u8, &[_]u8{ 0x08, 0x00 }, decoded.payload.unknown.raw);
}

test "end-to-end Transport loopback: caps, RPC UID match, throttle, HCI, and fragmented RPC" {
    var host = c6.Transport.init();
    var slave = c6.Transport.init();
    var wire_buf: [spi.Frame.bytes]u8 = undefined;

    // 1) Host -> Slave capabilities announcement
    const caps_span = host.prepareCapsInitTx(&wire_buf, .{}) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(usize, spi.Frame.header_bytes + 17), caps_span);
    switch (slave.processRxFrame(&wire_buf)) {
        .priv_init => |pi| {
            try testing.expect(!pi.had_ra8fw276_quirk);
            try testing.expectEqual(@as(?u8, spi.PrivInit.chip_esp32c6), pi.caps.chip_id);
        },
        else => return error.TestUnexpectedResult,
    }

    // 2) Host -> Slave RPC request with armed PendingRpc
    const uid = host.allocateUid();
    const req = schema.RpcMessage.initCmd(uid, .{ .get_mac_address = .{ .mode = 0 } });
    _ = try host.prepareRpcTx(&wire_buf, &req, true);
    try testing.expect(host.pending.armed);

    const slave_rx = slave.processRxFrame(&wire_buf);
    try testing.expectEqual(schema.RpcId.req_get_mac_address, slave_rx.rpc.message.msg_id);

    // 3) Unsolicited event does NOT disarm pending RPC
    const ev = schema.RpcMessage.initEvent(0, .{ .heartbeat = .{ .hb_num = 1 } });
    _ = try slave.prepareRpcTx(&wire_buf, &ev, false);
    const host_ev = host.processRxFrame(&wire_buf);
    try testing.expectEqual(spi.SerialTlv.Endpoint.evt, host_ev.rpc.endpoint);
    try testing.expect(!host_ev.rpc.matched_pending);
    try testing.expect(host.pending.armed);

    // 4) Matching response disarms pending RPC
    const resp = schema.RpcMessage.initResp(uid, .{
        .get_mac_address = .{
            .mac = try schema.BoundedBytes(18).fromSlice(&[_]u8{ 0x24, 0xEC, 0x4A, 0x01, 0x02, 0x03 }),
            .resp = 0,
        },
    });
    _ = try slave.prepareRpcTx(&wire_buf, &resp, false);
    const host_resp = host.processRxFrame(&wire_buf);
    try testing.expect(host_resp.rpc.matched_pending);
    try testing.expect(!host.pending.armed);
    try testing.expectEqualSlices(
        u8,
        &[_]u8{ 0x24, 0xEC, 0x4A, 0x01, 0x02, 0x03 },
        host_resp.rpc.message.payload.resp.get_mac_address.mac.slice(),
    );

    // 5) Throttle flow-control ON/OFF blocks Ethernet TX
    var eth_pkt = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x08, 0x06 };
    try testing.expect(spi.packFrame(&wire_buf, .{ .if_type = .sta, .throttle_cmd = .on }, &eth_pkt));
    _ = host.processRxFrame(&wire_buf);
    try testing.expect(host.wifi_tx_throttled);
    try testing.expect(host.prepareEthTx(&wire_buf, .sta, 0, &eth_pkt, true) == null);

    try testing.expect(spi.packFrame(&wire_buf, .{ .if_type = .sta, .throttle_cmd = .off }, &eth_pkt));
    _ = host.processRxFrame(&wire_buf);
    try testing.expect(!host.wifi_tx_throttled);
    try testing.expect(host.prepareEthTx(&wire_buf, .sta, 0, &eth_pkt, true) != null);

    // 6) HCI H4 packet preserves pkt_type
    const hci_cmd = [_]u8{ 0x03, 0x0C, 0x00 }; // HCI_Reset
    _ = host.prepareHciTx(&wire_buf, 0x01, &hci_cmd) orelse return error.TestUnexpectedResult;
    const hci_rx = slave.processRxFrame(&wire_buf).hci;
    try testing.expectEqual(@as(u8, 0x01), hci_rx.pkt_type);
    try testing.expectEqualSlices(u8, &hci_cmd, hci_rx.data);

    // 7) Fragmented SPI RPC across 2 fragments
    const big_custom = schema.RpcMessage.initCmd(99, .{
        .custom_rpc = .{ .custom_msg_id = 7, .data = "0123456789abcdef0123456789abcdef" },
    });
    var proto_buf: [128]u8 = undefined;
    var tlv_buf: [160]u8 = undefined;
    const proto_bytes = try c6.encodeRpc(&big_custom, &proto_buf);
    const tlv_bytes = spi.SerialTlv.encode(&tlv_buf, .rsp, proto_bytes) orelse return error.TestUnexpectedResult;
    const split = tlv_bytes.len / 2;

    try testing.expect(spi.packFrame(&wire_buf, .{ .if_type = .serial, .flags = spi.Flags.more_fragment }, tlv_bytes[0..split]));
    try testing.expectEqual(c6.RxEvent.fragment_pending, slave.processRxFrame(&wire_buf));
    try testing.expect(spi.packFrame(&wire_buf, .{ .if_type = .serial, .flags = spi.Flags.none }, tlv_bytes[split..]));
    const reasm_rpc = slave.processRxFrame(&wire_buf).rpc;
    try testing.expectEqual(@as(u32, 99), reasm_rpc.message.uid);
    try testing.expectEqualSlices(u8, "0123456789abcdef0123456789abcdef", reasm_rpc.message.payload.cmd.custom_rpc.data);
}

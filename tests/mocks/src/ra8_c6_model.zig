// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Implementation of the modelled ESP32-C6 co-processor behind `ra8_c6link`.

const std = @import("std");
const c = @import("c");
const c6m = @import("c6_model_api").forC(c);

var s_c6: c6m.ra8_c6_model_t = .{};

const RichStorage = struct {
    fw: c.RpcRespGetCoprocessorFwVersion = .{},
    mac: c.RpcRespGetMacAddress = .{},
    ap: c.RpcRespWifiStaGetApInfo = .{},
    rec: c.WifiApRecord = .{},
    feature_ctl: c.RpcRespFeatureControl = .{},
    scan_start: c.RpcRespWifiScanStart = .{},
    scan_num: c.RpcRespWifiScanGetApNum = .{},
    scan_recs: c.RpcRespWifiScanGetApRecords = .{},
    scan_ap: [c6m.k_c6m_scan_count]c.WifiApRecord = @splat(.{}),
    scan_ptrs: [c6m.k_c6m_scan_count]?*c.WifiApRecord = @splat(null),
    octets: [c.k_ra8_c6link_mac_bytes]u8 = @splat(0),
    scan_bssid1: [c.k_ra8_c6link_mac_bytes]u8 = @splat(0),
    ssid: [4]u8 = @splat(0),
    scan_ssid1: [4]u8 = @splat(0),
    target: [8]u8 = @splat(0),
};

var s_rich: RichStorage = .{};

fn assertCond(ok: bool, msg: []const u8) void {
    if (!ok) {
        std.debug.print("ra8_c6_model assertion failed: {s}\n", .{msg});
        std.process.exit(1);
    }
}

export fn ra8_c6_model() callconv(.c) *c6m.ra8_c6_model_t {
    return &s_c6;
}

export fn ra8_c6_model_reset() callconv(.c) void {
    s_c6 = .{};
    s_c6.handshake = true;
}

export fn ra8_c6_model_slot() callconv(.c) ?[*]u8 {
    if (s_c6.head > 0 and s_c6.head == s_c6.tail) {
        s_c6.head = 0;
        s_c6.tail = 0;
    } else if (s_c6.head > 0 and s_c6.tail >= c6m.k_c6m_queue) {
        const rem: u8 = s_c6.tail - s_c6.head;
        const bytes: usize = @as(usize, rem) * @as(usize, c.k_ra8_c6link_frame_bytes);
        const dst: [*]u8 = @ptrCast(&s_c6.queue[0]);
        const src: [*]const u8 = @ptrCast(&s_c6.queue[s_c6.head]);
        std.mem.copyForwards(u8, dst[0..bytes], src[0..bytes]);
        s_c6.head = 0;
        s_c6.tail = rem;
    }
    if (s_c6.tail >= c6m.k_c6m_queue) {
        return null;
    }
    const slot: [*]u8 = &s_c6.queue[s_c6.tail];
    s_c6.tail += 1;
    @memset(slot[0..c.k_ra8_c6link_frame_bytes], 0);
    return slot;
}

fn internalEmit(msg: *c.Rpc) void {
    const slot = ra8_c6_model_slot() orelse return;
    const payload = slot + c.k_ra8_c6link_header_bytes;
    const packed_len = c.rpc__get_packed_size(msg);
    var body_at: u16 = 0;
    assertCond(
        c.priv_c6link_tlv_open(payload, c.k_ra8_c6link_max_payload, @intCast(packed_len), &body_at) == c.k_ra8_ok,
        "priv_c6link_tlv_open",
    );
    assertCond(c.rpc__pack(msg, payload + body_at) == packed_len, "rpc__pack");
    c.priv_c6link_frame_seal(slot, c.ESP_SERIAL_IF, 0, @intCast(@as(u32, body_at) + @as(u32, @intCast(packed_len))));
}

fn internalFillBssid(bssid: *[c.k_ra8_c6link_mac_bytes]u8) void {
    for (0..c.k_ra8_c6link_mac_bytes) |i| {
        bssid[i] = @intCast(c6m.k_c6m_bssid_first + i);
    }
}

export fn ra8_c6_model_emit_boot() callconv(.c) void {
    var body: c.RpcEventESPInit = undefined;
    c.rpc__event__espinit__init(&body);

    var msg: c.Rpc = undefined;
    c.rpc__init(&msg);
    msg.msg_type = c.RPC_TYPE__Event;
    msg.msg_id = c.RPC_ID__Event_ESPInit;
    msg.payload_case = c.RPC__PAYLOAD_EVENT_ESP_INIT;
    msg.unnamed_0.event_esp_init = &body;
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_connected() callconv(.c) void {
    var ssid = [4]u8{ 'b', 'e', 'n', 'c' };
    var bssid: [c.k_ra8_c6link_mac_bytes]u8 = @splat(0);
    internalFillBssid(&bssid);

    var inner: c.WifiEventStaConnected = undefined;
    c.wifi_event_sta_connected__init(&inner);
    inner.ssid.data = &ssid;
    inner.ssid.len = ssid.len;
    inner.bssid.data = &bssid;
    inner.bssid.len = bssid.len;
    inner.channel = c6m.k_c6m_channel;

    var body: c.RpcEventStaConnected = undefined;
    c.rpc__event__sta_connected__init(&body);
    body.sta_connected = &inner;

    var msg: c.Rpc = undefined;
    c.rpc__init(&msg);
    msg.msg_type = c.RPC_TYPE__Event;
    msg.msg_id = c.RPC_ID__Event_StaConnected;
    msg.payload_case = c.RPC__PAYLOAD_EVENT_STA_CONNECTED;
    msg.unnamed_0.event_sta_connected = &body;
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_wifi_event() callconv(.c) void {
    var body: c.RpcEventWifiEventNoArgs = undefined;
    c.rpc__event__wifi_event_no_args__init(&body);
    body.event_id = @intCast(c6m.k_c6m_wifi_ev);

    var msg: c.Rpc = undefined;
    c.rpc__init(&msg);
    msg.msg_type = c.RPC_TYPE__Event;
    msg.msg_id = c.RPC_ID__Event_WifiEventNoArgs;
    msg.payload_case = c.RPC__PAYLOAD_EVENT_WIFI_EVENT_NO_ARGS;
    msg.unnamed_0.event_wifi_event_no_args = &body;
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_disconnected() callconv(.c) void {
    var ssid = [4]u8{ 'b', 'e', 'n', 'c' };
    var bssid: [c.k_ra8_c6link_mac_bytes]u8 = @splat(0);
    internalFillBssid(&bssid);

    var inner: c.WifiEventStaDisconnected = undefined;
    c.wifi_event_sta_disconnected__init(&inner);
    inner.ssid.data = &ssid;
    inner.ssid.len = ssid.len;
    inner.bssid.data = &bssid;
    inner.bssid.len = bssid.len;
    inner.reason = c6m.k_c6m_reason;
    inner.rssi = -@as(i32, @intCast(c6m.k_c6m_rssi_mag));

    var body: c.RpcEventStaDisconnected = undefined;
    c.rpc__event__sta_disconnected__init(&body);
    body.sta_disconnected = &inner;

    var msg: c.Rpc = undefined;
    c.rpc__init(&msg);
    msg.msg_type = c.RPC_TYPE__Event;
    msg.msg_id = c.RPC_ID__Event_StaDisconnected;
    msg.payload_case = c.RPC__PAYLOAD_EVENT_STA_DISCONNECTED;
    msg.unnamed_0.event_sta_disconnected = &body;
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_scan_done(count: u32) callconv(.c) void {
    var inner: c.WifiEventStaScanDone = undefined;
    c.wifi_event_sta_scan_done__init(&inner);
    inner.status = 0;
    inner.number = count;
    inner.scan_id = 1;

    var body: c.RpcEventStaScanDone = undefined;
    c.rpc__event__sta_scan_done__init(&body);
    body.scan_done = &inner;

    var msg: c.Rpc = undefined;
    c.rpc__init(&msg);
    msg.msg_type = c.RPC_TYPE__Event;
    msg.msg_id = c.RPC_ID__Event_StaScanDone;
    msg.payload_case = c.RPC__PAYLOAD_EVENT_STA_SCAN_DONE;
    msg.unnamed_0.event_sta_scan_done = &body;
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_eth() callconv(.c) void {
    const slot = ra8_c6_model_slot() orelse return;
    for (0..c6m.k_c6m_eth_len) |i| {
        slot[c.k_ra8_c6link_header_bytes + i] = @intCast(c6m.k_c6m_eth_first + i);
    }
    c.priv_c6link_frame_seal(slot, c.ESP_STA_IF, 0, c6m.k_c6m_eth_len);
}

export fn ra8_c6_model_emit_hci(h4_pkt: ?[*]const u8, len: u16) callconv(.c) void {
    const pkt = h4_pkt orelse return;
    if (len == 0 or len > c.k_ra8_c6link_max_payload) return;
    const slot = ra8_c6_model_slot() orelse return;
    @memcpy((slot + c.k_ra8_c6link_header_bytes)[0..len], pkt[0..len]);
    c.priv_c6link_frame_seal(slot, c.ESP_HCI_IF, 0, len);
}

export fn ra8_c6_model_emit_hollow_events() callconv(.c) void {
    var connected: c.RpcEventStaConnected = undefined;
    c.rpc__event__sta_connected__init(&connected);

    var first: c.Rpc = undefined;
    c.rpc__init(&first);
    first.msg_type = c.RPC_TYPE__Event;
    first.msg_id = c.RPC_ID__Event_StaConnected;
    first.payload_case = c.RPC__PAYLOAD_EVENT_STA_CONNECTED;
    first.unnamed_0.event_sta_connected = &connected;
    internalEmit(&first);

    var disconnected: c.RpcEventStaDisconnected = undefined;
    c.rpc__event__sta_disconnected__init(&disconnected);

    var second: c.Rpc = undefined;
    c.rpc__init(&second);
    second.msg_type = c.RPC_TYPE__Event;
    second.msg_id = c.RPC_ID__Event_StaDisconnected;
    second.payload_case = c.RPC__PAYLOAD_EVENT_STA_DISCONNECTED;
    second.unnamed_0.event_sta_disconnected = &disconnected;
    internalEmit(&second);
}

export fn ra8_c6_model_emit_unmodelled_event() callconv(.c) void {
    var msg: c.Rpc = undefined;
    c.rpc__init(&msg);
    msg.msg_type = c.RPC_TYPE__Event;
    msg.msg_id = c.RPC_ID__Event_Heartbeat;
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_inbound_request() callconv(.c) void {
    var body: c.RpcReqGetCoprocessorFwVersion = undefined;
    c.rpc__req__get_coprocessor_fw_version__init(&body);

    var msg: c.Rpc = undefined;
    c.rpc__init(&msg);
    msg.msg_type = c.RPC_TYPE__Req;
    msg.msg_id = c.RPC_ID__Req_GetCoprocessorFwVersion;
    msg.uid = 1;
    msg.payload_case = c.RPC__PAYLOAD_REQ_GET_COPROCESSOR_FWVERSION;
    msg.unnamed_0.req_get_coprocessor_fwversion = &body;
    internalEmit(&msg);
}

export fn ra8_c6_model_emit_stray() callconv(.c) void {
    var body: c.RpcRespGetCoprocessorFwVersion = undefined;
    c.rpc__resp__get_coprocessor_fw_version__init(&body);

    var msg: c.Rpc = undefined;
    c.rpc__init(&msg);
    msg.msg_type = c.RPC_TYPE__Resp;
    msg.msg_id = c.RPC_ID__Resp_GetCoprocessorFwVersion;
    msg.uid = 1;
    msg.payload_case = c.RPC__PAYLOAD_RESP_GET_COPROCESSOR_FWVERSION;
    msg.unnamed_0.resp_get_coprocessor_fwversion = &body;
    internalEmit(&msg);
}

fn internalBare(out: *c.Rpc, req_id: u32, body: *c.RpcRespWifiStart, resp: i32) bool {
    c.rpc__resp__wifi_start__init(body);
    body.resp = resp;

    switch (req_id) {
        c.RPC_ID__Req_WifiInit => {
            out.msg_id = c.RPC_ID__Resp_WifiInit;
            out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_INIT;
        },
        c.RPC_ID__Req_SetWifiMode => {
            out.msg_id = c.RPC_ID__Resp_SetWifiMode;
            out.payload_case = c.RPC__PAYLOAD_RESP_SET_WIFI_MODE;
        },
        c.RPC_ID__Req_WifiSetConfig => {
            out.msg_id = c.RPC_ID__Resp_WifiSetConfig;
            out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_SET_CONFIG;
        },
        c.RPC_ID__Req_WifiStart => {
            out.msg_id = c.RPC_ID__Resp_WifiStart;
            out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_START;
        },
        c.RPC_ID__Req_WifiStop => {
            out.msg_id = c.RPC_ID__Resp_WifiStop;
            out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_STOP;
        },
        c.RPC_ID__Req_WifiDeinit => {
            out.msg_id = c.RPC_ID__Resp_WifiDeinit;
            out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_DEINIT;
        },
        c.RPC_ID__Req_WifiConnect => {
            out.msg_id = c.RPC_ID__Resp_WifiConnect;
            out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_CONNECT;
        },
        c.RPC_ID__Req_WifiDisconnect => {
            out.msg_id = c.RPC_ID__Resp_WifiDisconnect;
            out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_DISCONNECT;
        },
        else => return false,
    }
    out.unnamed_0.resp_wifi_start = body;
    return true;
}

fn internalTakeConfig(body: *const c.RpcReqWifiSetConfig) void {
    s_c6.ssid_len = 0;
    s_c6.pass_len = 0;
    const cfg = body.cfg orelse return;
    const sta = cfg.*.unnamed_0.sta orelse return;
    s_c6.ssid_len = c.priv_c6link_copy_str(&s_c6.ssid, s_c6.ssid.len, &sta.*.ssid);
    s_c6.pass_len = c.priv_c6link_copy_str(&s_c6.pass, s_c6.pass.len, &sta.*.password);
    assertCond(sta.*.threshold != null, "sta->threshold");
    assertCond(sta.*.pmf_cfg != null, "sta->pmf_cfg");
}

fn internalApAnswer(out: *c.Rpc, resp: i32) void {
    c.wifi_ap_record__init(&s_rich.rec);
    s_rich.rec.ssid.data = &s_rich.ssid;
    s_rich.rec.ssid.len = s_rich.ssid.len;
    s_rich.rec.bssid.data = &s_rich.octets;
    s_rich.rec.bssid.len = s_rich.octets.len;
    s_rich.rec.primary = c6m.k_c6m_channel;
    s_rich.rec.rssi = -@as(i32, @intCast(c6m.k_c6m_rssi_mag));
    c.rpc__resp__wifi_sta_get_ap_info__init(&s_rich.ap);
    s_rich.ap.resp = resp;
    s_rich.ap.ap_record = &s_rich.rec;
    out.msg_id = c.RPC_ID__Resp_WifiStaGetApInfo;
    out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_STA_GET_AP_INFO;
    out.unnamed_0.resp_wifi_sta_get_ap_info = &s_rich.ap;
}

fn internalRichAnswer(out: *c.Rpc, req_id: u32, resp: i32) bool {
    for (0..c.k_ra8_c6link_mac_bytes) |i| {
        s_rich.octets[i] = @intCast(c6m.k_c6m_mac_first - i);
    }
    @memcpy(&s_rich.ssid, "benc");
    @memcpy(&s_rich.target, "esp32c6\x00");

    if (req_id == c.RPC_ID__Req_GetCoprocessorFwVersion) {
        c.rpc__resp__get_coprocessor_fw_version__init(&s_rich.fw);
        s_rich.fw.resp = resp;
        s_rich.fw.major1 = c6m.k_c6m_fw_major;
        s_rich.fw.minor1 = c6m.k_c6m_fw_minor;
        s_rich.fw.patch1 = c6m.k_c6m_fw_patch;
        s_rich.fw.chip_id = c6m.k_c6m_chip_id;
        s_rich.fw.idf_target.data = &s_rich.target;
        s_rich.fw.idf_target.len = 7;
        out.msg_id = c.RPC_ID__Resp_GetCoprocessorFwVersion;
        out.payload_case = c.RPC__PAYLOAD_RESP_GET_COPROCESSOR_FWVERSION;
        out.unnamed_0.resp_get_coprocessor_fwversion = &s_rich.fw;
        return true;
    }
    if (req_id == c.RPC_ID__Req_GetMACAddress) {
        c.rpc__resp__get_mac_address__init(&s_rich.mac);
        s_rich.mac.resp = resp;
        s_rich.mac.mac.data = &s_rich.octets;
        s_rich.mac.mac.len = s_rich.octets.len;
        out.msg_id = c.RPC_ID__Resp_GetMACAddress;
        out.payload_case = c.RPC__PAYLOAD_RESP_GET_MAC_ADDRESS;
        out.unnamed_0.resp_get_mac_address = &s_rich.mac;
        return true;
    }
    if (req_id != c.RPC_ID__Req_WifiStaGetApInfo) {
        return false;
    }
    internalApAnswer(out, resp);
    return true;
}

fn internalFillScanAp() void {
    for (0..c.k_ra8_c6link_mac_bytes) |i| {
        s_rich.octets[i] = @intCast(c6m.k_c6m_mac_first - i);
        s_rich.scan_bssid1[i] = @intCast(c6m.k_c6m_scan_alt_first + i);
    }
    @memcpy(&s_rich.ssid, "benc");
    @memcpy(&s_rich.scan_ssid1, "ra8b");

    c.wifi_ap_record__init(&s_rich.scan_ap[0]);
    s_rich.scan_ap[0].ssid.data = &s_rich.ssid;
    s_rich.scan_ap[0].ssid.len = s_rich.ssid.len;
    s_rich.scan_ap[0].bssid.data = &s_rich.octets;
    s_rich.scan_ap[0].bssid.len = s_rich.octets.len;
    s_rich.scan_ap[0].primary = c6m.k_c6m_channel;
    s_rich.scan_ap[0].rssi = -@as(i32, @intCast(c6m.k_c6m_rssi_mag));
    s_rich.scan_ap[0].authmode = @intCast(c6m.k_c6m_scan_wpa2);

    c.wifi_ap_record__init(&s_rich.scan_ap[1]);
    s_rich.scan_ap[1].ssid.data = &s_rich.scan_ssid1;
    s_rich.scan_ap[1].ssid.len = s_rich.scan_ssid1.len;
    s_rich.scan_ap[1].bssid.data = &s_rich.scan_bssid1;
    s_rich.scan_ap[1].bssid.len = s_rich.scan_bssid1.len;
    s_rich.scan_ap[1].primary = c6m.k_c6m_scan_alt_ch;
    s_rich.scan_ap[1].rssi = -@as(i32, @intCast(c6m.k_c6m_scan_alt_rssi));
    s_rich.scan_ap[1].authmode = 0;

    s_rich.scan_ptrs[0] = &s_rich.scan_ap[0];
    s_rich.scan_ptrs[1] = &s_rich.scan_ap[1];
}

fn internalScanAnswer(out: *c.Rpc, req: *const c.Rpc, resp: i32) bool {
    const req_id: u32 = @intCast(req.msg_id);
    if (req_id == c.RPC_ID__Req_WifiScanStart) {
        c.rpc__resp__wifi_scan_start__init(&s_rich.scan_start);
        s_rich.scan_start.resp = resp;
        out.msg_id = c.RPC_ID__Resp_WifiScanStart;
        out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_SCAN_START;
        out.unnamed_0.resp_wifi_scan_start = &s_rich.scan_start;
        return true;
    }
    if (req_id == c.RPC_ID__Req_WifiScanGetApNum) {
        c.rpc__resp__wifi_scan_get_ap_num__init(&s_rich.scan_num);
        s_rich.scan_num.resp = resp;
        s_rich.scan_num.number = if (s_c6.scan_empty) 0 else @intCast(c6m.k_c6m_scan_count);
        out.msg_id = c.RPC_ID__Resp_WifiScanGetApNum;
        out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_SCAN_GET_AP_NUM;
        out.unnamed_0.resp_wifi_scan_get_ap_num = &s_rich.scan_num;
        return true;
    }
    if (req_id != c.RPC_ID__Req_WifiScanGetApRecords) {
        return false;
    }
    internalFillScanAp();
    const asked: i32 = if (req.unnamed_0.req_wifi_scan_get_ap_records) |r| r.*.number else 0;
    const avail: usize = if (s_c6.scan_empty) 0 else c6m.k_c6m_scan_count;
    const give: usize = if (asked > 0 and @as(usize, @intCast(asked)) < avail) @intCast(asked) else avail;
    c.rpc__resp__wifi_scan_get_ap_records__init(&s_rich.scan_recs);
    s_rich.scan_recs.resp = resp;
    s_rich.scan_recs.number = @intCast(give);
    s_rich.scan_recs.n_ap_records = give;
    s_rich.scan_recs.ap_records = if (give > 0) @ptrCast(&s_rich.scan_ptrs[0]) else null;
    out.msg_id = c.RPC_ID__Resp_WifiScanGetApRecords;
    out.payload_case = c.RPC__PAYLOAD_RESP_WIFI_SCAN_GET_AP_RECORDS;
    out.unnamed_0.resp_wifi_scan_get_ap_records = &s_rich.scan_recs;
    return true;
}

fn internalBtFeature(command: c.RpcFeatureCommand) i32 {
    if (command == c.RPC_FEATURE_COMMAND__Feature_Command_BT_Init) {
        if (s_c6.bt_already_inited) {
            s_c6.bt_already_inited = false;
            s_c6.bt_inited = true;
            s_c6.bt_enabled = true;
            return c6m.k_c6m_esp_invalid_state;
        }
        if (s_c6.bt_inited) {
            return c6m.k_c6m_esp_invalid_state;
        }
        s_c6.bt_inited = true;
        s_c6.bt_enabled = false;
        return 0;
    }
    if (command == c.RPC_FEATURE_COMMAND__Feature_Command_BT_Deinit) {
        s_c6.bt_inited = false;
        s_c6.bt_enabled = false;
        return 0;
    }
    if (command == c.RPC_FEATURE_COMMAND__Feature_Command_BT_Enable) {
        s_c6.bt_enabled = true;
        return 0;
    }
    if (command == c.RPC_FEATURE_COMMAND__Feature_Command_BT_Disable) {
        s_c6.bt_enabled = false;
        return 0;
    }
    return c6m.k_c6m_esp_fail;
}

fn internalFeatureAnswer(out: *c.Rpc, req: *const c.Rpc, resp: i32) bool {
    if (@as(u32, @intCast(req.msg_id)) != c.RPC_ID__Req_FeatureControl) {
        return false;
    }
    c.rpc__resp__feature_control__init(&s_rich.feature_ctl);
    var verdict: i32 = resp;
    if (req.unnamed_0.req_feature_control) |body| {
        s_rich.feature_ctl.feature = body.*.feature;
        s_rich.feature_ctl.command = body.*.command;
        s_rich.feature_ctl.option = body.*.option;
        if (verdict == 0) {
            verdict = if (body.*.feature == c.RPC_FEATURE__Feature_Bluetooth)
                internalBtFeature(body.*.command)
            else
                c6m.k_c6m_esp_fail;
        }
    } else {
        verdict = c6m.k_c6m_esp_fail;
    }
    s_rich.feature_ctl.resp = verdict;
    out.msg_id = c.RPC_ID__Resp_FeatureControl;
    out.payload_case = c.RPC__PAYLOAD_RESP_FEATURE_CONTROL;
    out.unnamed_0.resp_feature_control = &s_rich.feature_ctl;
    return true;
}

fn internalAnswer(req: *const c.Rpc) void {
    const req_id: u32 = @intCast(req.msg_id);
    if (s_c6.seen_n < c6m.k_c6m_seen) {
        s_c6.seen[s_c6.seen_n] = req_id;
        s_c6.seen_n += 1;
    }
    if (s_c6.mute or !s_c6.caps_seen) {
        return;
    }
    const resp: i32 = if (s_c6.fail_req == req_id) c6m.k_c6m_esp_fail else 0;

    var out: c.Rpc = undefined;
    c.rpc__init(&out);
    out.msg_type = c.RPC_TYPE__Resp;
    out.uid = if (s_c6.wrong_uid) (req.uid + 1) else req.uid;

    if (req_id == c.RPC_ID__Req_WifiSetConfig) {
        if (req.unnamed_0.req_wifi_set_config) |cfg_req| {
            internalTakeConfig(cfg_req);
        }
    }

    var bare: c.RpcRespWifiStart = undefined;
    if (!internalRichAnswer(&out, req_id, resp) and
        !internalScanAnswer(&out, req, resp) and
        !internalFeatureAnswer(&out, req, resp) and
        !internalBare(&out, req_id, &bare, resp))
    {
        return;
    }

    if (s_c6.wrong_id) {
        out.msg_id = c.RPC_ID__Resp_WifiStop;
    }
    internalEmit(&out);
    if (req_id == c.RPC_ID__Req_WifiScanStart and resp == 0 and !s_c6.wrong_id and !s_c6.wrong_uid and !s_c6.silent_scan) {
        ra8_c6_model_emit_scan_done(if (s_c6.scan_empty) 0 else c6m.k_c6m_scan_count);
    }
}

const PayloadHeader = struct {
    if_type: u8,
    len: u16,
    offset: u16,
    checksum: u16,
    hci_pkt_type: u8,

    fn decode(tx: [*]const u8) PayloadHeader {
        return .{
            .if_type = tx[0] & 0x0F,
            .len = std.mem.readInt(u16, tx[2..4], .little),
            .offset = std.mem.readInt(u16, tx[4..6], .little),
            .checksum = std.mem.readInt(u16, tx[6..8], .little),
            .hci_pkt_type = tx[11],
        };
    }
};

fn internalVerifyFraming(tx: [*]const u8, hdr: PayloadHeader) void {
    var copy: [c.k_ra8_c6link_frame_bytes]u8 = undefined;
    @memcpy(&copy, tx[0..copy.len]);
    copy[6] = 0;
    copy[7] = 0;
    const total_len: u16 = @intCast(hdr.offset + hdr.len);
    assertCond(hdr.checksum == c.compute_checksum(&copy, total_len), "checksum");
    assertCond(c.k_ra8_c6link_header_bytes == hdr.offset, "header_bytes == offset");
}

fn internalObserve(tx: [*]const u8) void {
    const hdr = PayloadHeader.decode(tx);
    if (hdr.len == 0) return;
    internalVerifyFraming(tx, hdr);

    if (hdr.if_type == c.ESP_STA_IF) {
        s_c6.eth_tx_len = hdr.len;
        const take: usize = @min(hdr.len, c6m.k_c6m_eth_len);
        @memcpy(s_c6.eth_tx[0..take], (tx + hdr.offset)[0..take]);
        return;
    }
    if (hdr.if_type == c.ESP_HCI_IF) {
        s_c6.hci_tx_len = hdr.len;
        s_c6.hci_tx_pkt_type = hdr.hci_pkt_type;
        const take: usize = @min(hdr.len, c6m.k_c6m_hci_cap);
        @memcpy(s_c6.hci_tx[0..take], (tx + hdr.offset)[0..take]);
        return;
    }
    if (hdr.if_type == c.ESP_PRIV_IF) {
        s_c6.caps_seen = true;
        const take: usize = @min(hdr.len, c6m.k_c6m_caps_bytes);
        @memcpy(s_c6.caps[0..take], (tx + hdr.offset)[0..take]);
        s_c6.caps_len = @intCast(take);
        if (!s_c6.silent_boot) {
            ra8_c6_model_emit_boot();
        }
        return;
    }
    if (hdr.if_type != c.ESP_SERIAL_IF) return;

    var proto_len: u16 = 0;
    const proto = c.priv_c6link_tlv_body(tx + hdr.offset, hdr.len, &proto_len);
    assertCond(proto != null, "priv_c6link_tlv_body");
    const req = c.rpc__unpack(null, proto_len, proto) orelse {
        assertCond(false, "rpc__unpack");
        unreachable;
    };
    assertCond(req.*.msg_type == c.RPC_TYPE__Req, "RPC_TYPE__Req");
    internalAnswer(req);
    c.rpc__free_unpacked(req, null);
}

fn internalTransfer(ctx: ?*anyopaque, tx: [*c]const u8, rx: [*c]u8, len: u16) callconv(.c) c.ra8_err_t {
    _ = ctx;
    assertCond(len == c.k_ra8_c6link_frame_bytes, "frame_bytes == len");
    if (s_c6.fail_transfer) {
        return c.k_ra8_err_spi_error;
    }
    s_c6.transfers += 1;
    if (s_c6.head < s_c6.tail) {
        @memcpy(rx[0..len], s_c6.queue[s_c6.head][0..len]);
        s_c6.head += 1;
        if (s_c6.head == s_c6.tail) {
            s_c6.head = 0;
            s_c6.tail = 0;
        }
    } else {
        c.priv_c6link_frame_filler(rx);
    }
    internalObserve(tx);
    return c.k_ra8_ok;
}

fn internalHandshake(ctx: ?*anyopaque) callconv(.c) bool {
    _ = ctx;
    if (s_c6.hs_quiet_polls != 0) {
        s_c6.hs_quiet_polls -= 1;
        return false;
    }
    return s_c6.handshake;
}

fn internalDelay(ctx: ?*anyopaque, ms: u16) callconv(.c) void {
    _ = ctx;
    s_c6.delays += 1;
    s_c6.last_delay_ms = ms;
}

export fn ra8_c6_model_bind(out: ?*c.ra8_c6link_transport_t) callconv(.c) void {
    const t = out orelse return;
    t.transfer = &internalTransfer;
    t.handshake_active = &internalHandshake;
    t.delay_ms = &internalDelay;
    t.ctx = &s_c6;
}

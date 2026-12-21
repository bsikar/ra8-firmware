//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C-ABI runtime bridge (retained for fw_c6link until post-PR#4545 native migration) for `esp_hosted_rpc.pb-c.h` and `protobuf-c.h`,
//! backed by the pure-Zig `ra8_c6proto` protobuf encoder/decoder.

const std = @import("std");
const builtin = @import("builtin");
const proto = @import("ra8_c6proto");
const schema = proto.schema;
const codec_rpc = proto.codec_rpc;
const wire = proto.wire;
pub const ct = proto.rpc_types;

const k_null_slots: usize = if (builtin.os.tag == .freestanding) 2 else 8;
const k_null_slot_bytes: usize = if (builtin.os.tag == .freestanding) 2048 else 4096;

var s_null_slots: [k_null_slots][k_null_slot_bytes]u8 align(16) = @splat(@splat(0));
var s_null_used: [k_null_slots]bool = @splat(false);

const BumpBuf = struct {
    mem: []u8,
    pos: usize = 0,

    fn allocStruct(self: *BumpBuf, comptime T: type) ?*T {
        const align_mask: usize = @max(@alignOf(T), 8) - 1;
        const start = (self.pos + align_mask) & ~align_mask;
        if (start + @sizeOf(T) > self.mem.len) return null;
        @memset(self.mem[start..][0..@sizeOf(T)], 0);
        self.pos = start + @sizeOf(T);
        return @ptrCast(@alignCast(&self.mem[start]));
    }

    fn allocBytes(self: *BumpBuf, src: []const u8) ?ct.BinaryData {
        if (src.len == 0) return .{ .len = 0, .data = null };
        if (self.pos + src.len + 1 > self.mem.len) return null;
        const ptr: [*]u8 = @ptrCast(&self.mem[self.pos]);
        @memcpy(ptr[0..src.len], src);
        ptr[src.len] = 0;
        self.pos += src.len + 1;
        return .{ .len = src.len, .data = ptr };
    }

    fn allocPtrArray(self: *BumpBuf, comptime T: type, count: usize) ?[*]?*T {
        if (count == 0) return null;
        const align_mask: usize = 7;
        const start = (self.pos + align_mask) & ~align_mask;
        const bytes = count * @sizeOf(?*T);
        if (start + bytes > self.mem.len) return null;
        @memset(self.mem[start..][0..bytes], 0);
        self.pos = start + bytes;
        return @ptrCast(@alignCast(&self.mem[start]));
    }
};

fn initMsg(comptime T: type, ptr_opt: ?*T) void {
    const ptr = ptr_opt orelse return;
    ptr.* = .{};
}

fn binSlice(b: ct.BinaryData) []const u8 {
    const p = b.data orelse return &.{};
    return p[0..b.len];
}

fn copyBounded(comptime cap: usize, b: ct.BinaryData) !schema.BoundedBytes(cap) {
    return try schema.BoundedBytes(cap).fromSlice(binSlice(b));
}

fn wifiInitToSchema(c_cfg: *const ct.WifiInitConfig) schema.WifiInitConfig {
    return .{
        .static_rx_buf_num = c_cfg.static_rx_buf_num,
        .dynamic_rx_buf_num = c_cfg.dynamic_rx_buf_num,
        .tx_buf_type = c_cfg.tx_buf_type,
        .static_tx_buf_num = c_cfg.static_tx_buf_num,
        .dynamic_tx_buf_num = c_cfg.dynamic_tx_buf_num,
        .cache_tx_buf_num = c_cfg.cache_tx_buf_num,
        .csi_enable = c_cfg.csi_enable,
        .ampdu_rx_enable = c_cfg.ampdu_rx_enable,
        .ampdu_tx_enable = c_cfg.ampdu_tx_enable,
        .amsdu_tx_enable = c_cfg.amsdu_tx_enable,
        .nvs_enable = c_cfg.nvs_enable,
        .nano_enable = c_cfg.nano_enable,
        .rx_ba_win = c_cfg.rx_ba_win,
        .wifi_task_core_id = c_cfg.wifi_task_core_id,
        .beacon_max_len = c_cfg.beacon_max_len,
        .mgmt_sbuf_num = c_cfg.mgmt_sbuf_num,
        .feature_caps = c_cfg.feature_caps,
        .sta_disconnected_pm = c_cfg.sta_disconnected_pm != 0,
        .espnow_max_encrypt_num = c_cfg.espnow_max_encrypt_num,
        .magic = c_cfg.magic,
        .rx_mgmt_buf_type = c_cfg.rx_mgmt_buf_type,
        .rx_mgmt_buf_num = c_cfg.rx_mgmt_buf_num,
        .tx_hetb_queue_num = c_cfg.tx_hetb_queue_num,
        .dump_hesigb_enable = c_cfg.dump_hesigb_enable,
    };
}

fn staCfgToSchema(c_sta: *const ct.WifiStaConfig) !schema.WifiStaConfig {
    return .{
        .ssid = try copyBounded(33, c_sta.ssid),
        .password = try copyBounded(65, c_sta.password),
        .scan_method = c_sta.scan_method,
        .bssid_set = c_sta.bssid_set != 0,
        .bssid = try copyBounded(6, c_sta.bssid),
        .channel = c_sta.channel,
        .listen_interval = c_sta.listen_interval,
        .sort_method = c_sta.sort_method,
        .threshold = if (c_sta.threshold) |t| .{
            .rssi = t.rssi,
            .authmode = t.authmode,
            .rssi_5g_adjustment = t.rssi_5g_adjustment,
        } else null,
        .pmf_cfg = if (c_sta.pmf_cfg) |p| .{
            .capable = p.capable != 0,
            .required = p.required != 0,
        } else null,
        .bitmask = c_sta.bitmask,
        .sae_pwe_h2e = c_sta.sae_pwe_h2e,
        .failure_retry_cnt = c_sta.failure_retry_cnt,
        .he_bitmask = c_sta.he_bitmask,
        .sae_h2e_identifier = try copyBounded(32, c_sta.sae_h2e_identifier),
        .sae_pk_mode = c_sta.sae_pk_mode,
    };
}

fn apRecordToSchema(r: *const ct.WifiApRecord) !schema.WifiApRecord {
    return .{
        .bssid = try copyBounded(6, r.bssid),
        .ssid = try copyBounded(33, r.ssid),
        .primary = r.primary,
        .second = r.second,
        .rssi = r.rssi,
        .authmode = r.authmode,
        .pairwise_cipher = r.pairwise_cipher,
        .group_cipher = r.group_cipher,
        .ant = r.ant,
        .bitmask = r.bitmask,
        .bandwidth = r.bandwidth,
        .vht_ch_freq1 = r.vht_ch_freq1,
        .vht_ch_freq2 = r.vht_ch_freq2,
    };
}

fn apRecordFromSchema(b: *BumpBuf, r: *const schema.WifiApRecord) ?*ct.WifiApRecord {
    const out = b.allocStruct(ct.WifiApRecord) orelse return null;
    out.bssid = b.allocBytes(r.bssid.slice()) orelse return null;
    out.ssid = b.allocBytes(r.ssid.slice()) orelse return null;
    out.primary = r.primary;
    out.second = r.second;
    out.rssi = r.rssi;
    out.authmode = r.authmode;
    out.pairwise_cipher = r.pairwise_cipher;
    out.group_cipher = r.group_cipher;
    out.ant = r.ant;
    out.bitmask = r.bitmask;
    out.bandwidth = r.bandwidth;
    out.vht_ch_freq1 = r.vht_ch_freq1;
    out.vht_ch_freq2 = r.vht_ch_freq2;
    return out;
}

fn rpcFromC(msg: *const ct.Rpc) !schema.RpcMessage {
    var out: schema.RpcMessage = .{
        .msg_type = if (msg.msg_type >= 0) @fromBackingInt(@intCast(@as(u32, @intCast(msg.msg_type)))) else .invalid,
        .msg_id = if (msg.msg_id >= 0) @fromBackingInt(@intCast(@as(u32, @intCast(msg.msg_id)))) else .invalid,
        .uid = msg.uid,
    };
    switch (msg.payload_case) {
        0 => {},
        257 => if (msg.u.req_get_mac_address) |p| {
            out.payload = .{ .cmd = .{ .get_mac_address = .{ .mode = p.mode } } };
        },
        260 => if (msg.u.req_set_wifi_mode) |p| {
            out.payload = .{ .cmd = .{ .set_wifi_mode = .{ .mode = p.mode } } };
        },
        278 => if (msg.u.req_wifi_init) |p| {
            out.payload = .{ .cmd = .{ .wifi_init = .{
                .cfg = if (p.cfg) |c_cfg| wifiInitToSchema(c_cfg) else null,
            } } };
        },
        279 => if (msg.u.req_wifi_deinit != null) {
            out.payload = .{ .cmd = .wifi_deinit };
        },
        280 => if (msg.u.req_wifi_start != null) {
            out.payload = .{ .cmd = .wifi_start };
        },
        281 => if (msg.u.req_wifi_stop != null) {
            out.payload = .{ .cmd = .wifi_stop };
        },
        282 => if (msg.u.req_wifi_connect != null) {
            out.payload = .{ .cmd = .wifi_connect };
        },
        283 => if (msg.u.req_wifi_disconnect != null) {
            out.payload = .{ .cmd = .wifi_disconnect };
        },
        284 => if (msg.u.req_wifi_set_config) |p| {
            var wcfg: ?schema.WifiConfig = null;
            if (p.cfg) |ccfg| {
                if (ccfg.u_case == 2) {
                    if (ccfg.u.sta) |csta| {
                        wcfg = .{ .sta = try staCfgToSchema(csta) };
                    }
                }
            }
            out.payload = .{ .cmd = .{ .wifi_set_config = .{ .iface = p.iface, .cfg = wcfg } } };
        },
        286 => if (msg.u.req_wifi_scan_start) |p| {
            var sc: ?schema.WifiScanConfig = null;
            if (p.config) |c_sc| {
                sc = .{
                    .ssid = try copyBounded(33, c_sc.ssid),
                    .bssid = try copyBounded(6, c_sc.bssid),
                    .channel = c_sc.channel,
                    .show_hidden = c_sc.show_hidden != 0,
                    .scan_type = c_sc.scan_type,
                    .home_chan_dwell_time = c_sc.home_chan_dwell_time,
                };
            }
            out.payload = .{ .cmd = .{ .wifi_scan_start = .{
                .config = sc,
                .block = p.block != 0,
                .config_set = p.config_set,
            } } };
        },
        288 => if (msg.u.req_wifi_scan_get_ap_num != null) {
            out.payload = .{ .cmd = .wifi_scan_get_ap_num };
        },
        289 => if (msg.u.req_wifi_scan_get_ap_records) |p| {
            out.payload = .{ .cmd = .{ .wifi_scan_get_ap_records = .{ .number = p.number } } };
        },
        294 => if (msg.u.req_wifi_sta_get_ap_info != null) {
            out.payload = .{ .cmd = .wifi_sta_get_ap_info };
        },
        350 => if (msg.u.req_get_coprocessor_fwversion != null) {
            out.payload = .{ .cmd = .get_coprocessor_fw_version };
        },
        387 => if (msg.u.req_feature_control) |p| {
            out.payload = .{ .cmd = .{ .feature_control = .{
                .feature = @fromBackingInt(@intCast(@as(u32, @intCast(p.feature)))),
                .command = @fromBackingInt(@intCast(@as(u32, @intCast(p.command)))),
                .option = @fromBackingInt(@intCast(@as(u32, @intCast(p.option)))),
            } } };
        },
        513 => if (msg.u.resp_get_mac_address) |p| {
            out.payload = .{ .resp = .{ .get_mac_address = .{
                .mac = try copyBounded(18, p.mac),
                .resp = p.resp,
            } } };
        },
        516 => if (msg.u.resp_set_wifi_mode) |p| {
            out.payload = .{ .resp = .{ .set_wifi_mode = .{ .resp = p.resp } } };
        },
        534 => if (msg.u.resp_wifi_init) |p| {
            out.payload = .{ .resp = .{ .wifi_init = .{ .resp = p.resp } } };
        },
        535 => if (msg.u.resp_wifi_deinit) |p| {
            out.payload = .{ .resp = .{ .wifi_deinit = .{ .resp = p.resp } } };
        },
        536 => if (msg.u.resp_wifi_start) |p| {
            out.payload = .{ .resp = .{ .wifi_start = .{ .resp = p.resp } } };
        },
        537 => if (msg.u.resp_wifi_stop) |p| {
            out.payload = .{ .resp = .{ .wifi_stop = .{ .resp = p.resp } } };
        },
        538 => if (msg.u.resp_wifi_connect) |p| {
            out.payload = .{ .resp = .{ .wifi_connect = .{ .resp = p.resp } } };
        },
        539 => if (msg.u.resp_wifi_disconnect) |p| {
            out.payload = .{ .resp = .{ .wifi_disconnect = .{ .resp = p.resp } } };
        },
        540 => if (msg.u.resp_wifi_set_config) |p| {
            out.payload = .{ .resp = .{ .wifi_set_config = .{ .resp = p.resp } } };
        },
        542 => if (msg.u.resp_wifi_scan_start) |p| {
            out.payload = .{ .resp = .{ .wifi_scan_start = .{ .resp = p.resp } } };
        },
        544 => if (msg.u.resp_wifi_scan_get_ap_num) |p| {
            out.payload = .{ .resp = .{ .wifi_scan_get_ap_num = .{ .resp = p.resp, .number = p.number } } };
        },
        545 => if (msg.u.resp_wifi_scan_get_ap_records) |p| {
            var list: schema.BoundedList(schema.WifiApRecord, schema.max_scan_ap_records) = .empty();
            if (p.ap_records) |arr| {
                for (0..p.n_ap_records) |idx| {
                    if (arr[idx]) |rec| {
                        _ = list.append(try apRecordToSchema(rec));
                    }
                }
            }
            out.payload = .{ .resp = .{ .wifi_scan_get_ap_records = .{
                .resp = p.resp,
                .number = p.number,
                .ap_records = list,
            } } };
        },
        550 => if (msg.u.resp_wifi_sta_get_ap_info) |p| {
            out.payload = .{ .resp = .{ .wifi_sta_get_ap_info = .{
                .resp = p.resp,
                .ap_record = if (p.ap_record) |r| try apRecordToSchema(r) else null,
            } } };
        },
        606 => if (msg.u.resp_get_coprocessor_fwversion) |p| {
            out.payload = .{ .resp = .{ .get_coprocessor_fw_version = .{
                .resp = p.resp,
                .major1 = p.major1,
                .minor1 = p.minor1,
                .patch1 = p.patch1,
                .revision = p.revision,
                .prerelease = p.prerelease,
                .build = p.build,
                .chip_id = p.chip_id,
                .idf_target = try copyBounded(16, p.idf_target),
            } } };
        },
        643 => if (msg.u.resp_feature_control) |p| {
            out.payload = .{ .resp = .{ .feature_control = .{
                .resp = p.resp,
                .feature = @fromBackingInt(@intCast(@as(u32, @intCast(p.feature)))),
                .command = @fromBackingInt(@intCast(@as(u32, @intCast(p.command)))),
                .option = @fromBackingInt(@intCast(@as(u32, @intCast(p.option)))),
            } } };
        },
        769 => if (msg.u.event_esp_init) |p| {
            out.payload = .{ .event = .{ .esp_init = .{
                .init_data = binSlice(p.init_data),
                .cp_reset_reason = p.cp_reset_reason,
            } } };
        },
        773 => if (msg.u.event_wifi_event_no_args) |p| {
            out.payload = .{ .event = .{ .wifi_event_no_args = .{
                .resp = p.resp,
                .event_id = p.event_id,
            } } };
        },
        774 => if (msg.u.event_sta_scan_done) |p| {
            out.payload = .{ .event = .{ .sta_scan_done = .{
                .resp = p.resp,
                .scan_done = if (p.scan_done) |sd| .{
                    .status = sd.status,
                    .number = sd.number,
                    .scan_id = sd.scan_id,
                } else null,
            } } };
        },
        775 => if (msg.u.event_sta_connected) |p| {
            out.payload = .{ .event = .{ .sta_connected = .{
                .resp = p.resp,
                .sta_connected = if (p.sta_connected) |sc| .{
                    .ssid = try copyBounded(33, sc.ssid),
                    .ssid_len = sc.ssid_len,
                    .bssid = try copyBounded(6, sc.bssid),
                    .channel = sc.channel,
                    .authmode = sc.authmode,
                    .aid = sc.aid,
                } else null,
            } } };
        },
        776 => if (msg.u.event_sta_disconnected) |p| {
            out.payload = .{ .event = .{ .sta_disconnected = .{
                .resp = p.resp,
                .sta_disconnected = if (p.sta_disconnected) |sd| .{
                    .ssid = try copyBounded(33, sd.ssid),
                    .ssid_len = sd.ssid_len,
                    .bssid = try copyBounded(6, sd.bssid),
                    .reason = sd.reason,
                    .rssi = sd.rssi,
                } else null,
            } } };
        },
        else => {},
    }
    return out;
}

fn fillCmdPayload(b: *BumpBuf, rpc: *ct.Rpc, cmd: schema.CtrlCmd) bool {
    switch (cmd) {
        .get_mac_address => |v| {
            const sub = b.allocStruct(ct.RpcReqGetMacAddress) orelse return false;
            sub.mode = v.mode;
            rpc.payload_case = 257;
            rpc.u.req_get_mac_address = sub;
        },
        .get_wifi_mode => {
            const sub = b.allocStruct(ct.RpcReqGetMode) orelse return false;
            rpc.payload_case = 259;
            rpc.u.req_get_wifi_mode = sub;
        },
        .set_wifi_mode => |v| {
            const sub = b.allocStruct(ct.RpcReqSetMode) orelse return false;
            sub.mode = v.mode;
            rpc.payload_case = 260;
            rpc.u.req_set_wifi_mode = sub;
        },
        .wifi_init => |v| {
            const sub = b.allocStruct(ct.RpcReqWifiInit) orelse return false;
            if (v.cfg) |c0| {
                const wc = b.allocStruct(ct.WifiInitConfig) orelse return false;
                wc.magic = c0.magic;
                wc.sta_disconnected_pm = @intFromBool(c0.sta_disconnected_pm);
                wc.static_rx_buf_num = c0.static_rx_buf_num;
                wc.dynamic_rx_buf_num = c0.dynamic_rx_buf_num;
                sub.cfg = wc;
            }
            rpc.payload_case = 278;
            rpc.u.req_wifi_init = sub;
        },
        .wifi_deinit => {
            rpc.payload_case = 279;
            rpc.u.req_wifi_deinit = b.allocStruct(ct.RpcReqWifiDeinit) orelse return false;
        },
        .wifi_start => {
            rpc.payload_case = 280;
            rpc.u.req_wifi_start = b.allocStruct(ct.RpcReqWifiStart) orelse return false;
        },
        .wifi_stop => {
            rpc.payload_case = 281;
            rpc.u.req_wifi_stop = b.allocStruct(ct.RpcReqWifiStop) orelse return false;
        },
        .wifi_connect => {
            rpc.payload_case = 282;
            rpc.u.req_wifi_connect = b.allocStruct(ct.RpcReqWifiConnect) orelse return false;
        },
        .wifi_disconnect => {
            rpc.payload_case = 283;
            rpc.u.req_wifi_disconnect = b.allocStruct(ct.RpcReqWifiDisconnect) orelse return false;
        },
        .wifi_set_config => |v| {
            const sub = b.allocStruct(ct.RpcReqWifiSetConfig) orelse return false;
            sub.iface = v.iface;
            if (v.cfg) |wc| switch (wc) {
                .sta => |st| {
                    const cw = b.allocStruct(ct.WifiConfig) orelse return false;
                    const cs = b.allocStruct(ct.WifiStaConfig) orelse return false;
                    cs.ssid = b.allocBytes(st.ssid.slice()) orelse return false;
                    cs.password = b.allocBytes(st.password.slice()) orelse return false;
                    cs.scan_method = st.scan_method;
                    cs.bssid_set = @intFromBool(st.bssid_set);
                    cs.bssid = b.allocBytes(st.bssid.slice()) orelse return false;
                    cs.channel = st.channel;
                    cs.listen_interval = st.listen_interval;
                    cs.sort_method = st.sort_method;
                    if (st.threshold) |th| {
                        const ct_th = b.allocStruct(ct.WifiScanThreshold) orelse return false;
                        ct_th.rssi = th.rssi;
                        ct_th.authmode = th.authmode;
                        ct_th.rssi_5g_adjustment = th.rssi_5g_adjustment;
                        cs.threshold = ct_th;
                    }
                    if (st.pmf_cfg) |pmf| {
                        const ct_pmf = b.allocStruct(ct.WifiPmfConfig) orelse return false;
                        ct_pmf.capable = @intFromBool(pmf.capable);
                        ct_pmf.required = @intFromBool(pmf.required);
                        cs.pmf_cfg = ct_pmf;
                    }
                    cs.bitmask = st.bitmask;
                    cs.sae_pwe_h2e = st.sae_pwe_h2e;
                    cs.failure_retry_cnt = st.failure_retry_cnt;
                    cs.he_bitmask = st.he_bitmask;
                    cs.sae_h2e_identifier = b.allocBytes(st.sae_h2e_identifier.slice()) orelse return false;
                    cs.sae_pk_mode = st.sae_pk_mode;
                    cw.u_case = 2;
                    cw.u.sta = cs;
                    sub.cfg = cw;
                },
                else => {},
            };
            rpc.payload_case = 284;
            rpc.u.req_wifi_set_config = sub;
        },
        .wifi_scan_start => |v| {
            const sub = b.allocStruct(ct.RpcReqWifiScanStart) orelse return false;
            if (v.config) |sc0| {
                const csc = b.allocStruct(ct.WifiScanConfig) orelse return false;
                csc.ssid = b.allocBytes(sc0.ssid.slice()) orelse return false;
                csc.bssid = b.allocBytes(sc0.bssid.slice()) orelse return false;
                csc.channel = sc0.channel;
                csc.show_hidden = @intFromBool(sc0.show_hidden);
                csc.scan_type = sc0.scan_type;
                csc.home_chan_dwell_time = sc0.home_chan_dwell_time;
                sub.config = csc;
            }
            sub.block = @intFromBool(v.block);
            sub.config_set = v.config_set;
            rpc.payload_case = 286;
            rpc.u.req_wifi_scan_start = sub;
        },
        .wifi_scan_get_ap_num => {
            rpc.payload_case = 288;
            rpc.u.req_wifi_scan_get_ap_num = b.allocStruct(ct.RpcReqWifiScanGetApNum) orelse return false;
        },
        .wifi_scan_get_ap_records => |v| {
            const sub = b.allocStruct(ct.RpcReqWifiScanGetApRecords) orelse return false;
            sub.number = v.number;
            rpc.payload_case = 289;
            rpc.u.req_wifi_scan_get_ap_records = sub;
        },
        .wifi_sta_get_ap_info => {
            rpc.payload_case = 294;
            rpc.u.req_wifi_sta_get_ap_info = b.allocStruct(ct.RpcReqWifiStaGetApInfo) orelse return false;
        },
        .get_coprocessor_fw_version => {
            rpc.payload_case = 350;
            rpc.u.req_get_coprocessor_fwversion = b.allocStruct(ct.RpcReqGetCoprocessorFwVersion) orelse return false;
        },
        .feature_control => |v| {
            const sub = b.allocStruct(ct.RpcReqFeatureControl) orelse return false;
            sub.feature = @intCast(@backingInt(v.feature));
            sub.command = @intCast(@backingInt(v.command));
            sub.option = @intCast(@backingInt(v.option));
            rpc.payload_case = 387;
            rpc.u.req_feature_control = sub;
        },
        else => {},
    }
    return true;
}

fn fillRespPayload(b: *BumpBuf, rpc: *ct.Rpc, resp: schema.CtrlResp) bool {
    switch (resp) {
        .get_mac_address => |v| {
            const sub = b.allocStruct(ct.RpcRespGetMacAddress) orelse return false;
            sub.resp = v.resp;
            sub.mac = b.allocBytes(v.mac.slice()) orelse return false;
            rpc.payload_case = 513;
            rpc.u.resp_get_mac_address = sub;
        },
        .set_wifi_mode => |v| {
            const sub = b.allocStruct(ct.RpcRespSetMode) orelse return false;
            sub.resp = v.resp;
            rpc.payload_case = 516;
            rpc.u.resp_set_wifi_mode = sub;
        },
        .wifi_init, .wifi_deinit, .wifi_start, .wifi_stop, .wifi_connect, .wifi_disconnect, .wifi_set_config, .wifi_scan_start => |v| {
            const sub = b.allocStruct(ct.RpcRespWifiStart) orelse return false;
            sub.resp = v.resp;
            rpc.payload_case = @intCast(@backingInt(resp.rpcId()));
            rpc.u.resp_wifi_start = sub;
        },
        .wifi_scan_get_ap_num => |v| {
            const sub = b.allocStruct(ct.RpcRespWifiScanGetApNum) orelse return false;
            sub.resp = v.resp;
            sub.number = v.number;
            rpc.payload_case = 544;
            rpc.u.resp_wifi_scan_get_ap_num = sub;
        },
        .wifi_scan_get_ap_records => |v| {
            const sub = b.allocStruct(ct.RpcRespWifiScanGetApRecords) orelse return false;
            sub.resp = v.resp;
            sub.number = v.number;
            const recs = v.ap_records.slice();
            sub.n_ap_records = recs.len;
            sub.ap_records = b.allocPtrArray(ct.WifiApRecord, recs.len);
            if (recs.len > 0 and sub.ap_records == null) return false;
            for (recs, 0..) |*r, idx| {
                sub.ap_records.?[idx] = apRecordFromSchema(b, r) orelse return false;
            }
            rpc.payload_case = 545;
            rpc.u.resp_wifi_scan_get_ap_records = sub;
        },
        .wifi_sta_get_ap_info => |v| {
            const sub = b.allocStruct(ct.RpcRespWifiStaGetApInfo) orelse return false;
            sub.resp = v.resp;
            if (v.ap_record) |*r| sub.ap_record = apRecordFromSchema(b, r) orelse return false;
            rpc.payload_case = 550;
            rpc.u.resp_wifi_sta_get_ap_info = sub;
        },
        .get_coprocessor_fw_version => |v| {
            const sub = b.allocStruct(ct.RpcRespGetCoprocessorFwVersion) orelse return false;
            sub.resp = v.resp;
            sub.major1 = v.major1;
            sub.minor1 = v.minor1;
            sub.patch1 = v.patch1;
            sub.revision = v.revision;
            sub.prerelease = v.prerelease;
            sub.build = v.build;
            sub.chip_id = v.chip_id;
            sub.idf_target = b.allocBytes(v.idf_target.slice()) orelse return false;
            rpc.payload_case = 606;
            rpc.u.resp_get_coprocessor_fwversion = sub;
        },
        .feature_control => |v| {
            const sub = b.allocStruct(ct.RpcRespFeatureControl) orelse return false;
            sub.resp = v.resp;
            sub.feature = @intCast(@backingInt(v.feature));
            sub.command = @intCast(@backingInt(v.command));
            sub.option = @intCast(@backingInt(v.option));
            rpc.payload_case = 643;
            rpc.u.resp_feature_control = sub;
        },
        else => {},
    }
    return true;
}

fn fillEventPayload(b: *BumpBuf, rpc: *ct.Rpc, ev: schema.CtrlEvent) bool {
    switch (ev) {
        .esp_init => |v| {
            const sub = b.allocStruct(ct.RpcEventESPInit) orelse return false;
            sub.init_data = b.allocBytes(v.init_data) orelse return false;
            sub.cp_reset_reason = v.cp_reset_reason;
            rpc.payload_case = 769;
            rpc.u.event_esp_init = sub;
        },
        .wifi_event_no_args => |v| {
            const sub = b.allocStruct(ct.RpcEventWifiEventNoArgs) orelse return false;
            sub.resp = v.resp;
            sub.event_id = v.event_id;
            rpc.payload_case = 773;
            rpc.u.event_wifi_event_no_args = sub;
        },
        .sta_scan_done => |v| {
            const sub = b.allocStruct(ct.RpcEventStaScanDone) orelse return false;
            sub.resp = v.resp;
            if (v.scan_done) |sd| {
                const csd = b.allocStruct(ct.WifiEventStaScanDone) orelse return false;
                csd.status = sd.status;
                csd.number = sd.number;
                csd.scan_id = sd.scan_id;
                sub.scan_done = csd;
            }
            rpc.payload_case = 774;
            rpc.u.event_sta_scan_done = sub;
        },
        .sta_connected => |v| {
            const sub = b.allocStruct(ct.RpcEventStaConnected) orelse return false;
            sub.resp = v.resp;
            if (v.sta_connected) |sc| {
                const csc = b.allocStruct(ct.WifiEventStaConnected) orelse return false;
                csc.ssid = b.allocBytes(sc.ssid.slice()) orelse return false;
                csc.ssid_len = sc.ssid_len;
                csc.bssid = b.allocBytes(sc.bssid.slice()) orelse return false;
                csc.channel = sc.channel;
                csc.authmode = sc.authmode;
                csc.aid = sc.aid;
                sub.sta_connected = csc;
            }
            rpc.payload_case = 775;
            rpc.u.event_sta_connected = sub;
        },
        .sta_disconnected => |v| {
            const sub = b.allocStruct(ct.RpcEventStaDisconnected) orelse return false;
            sub.resp = v.resp;
            if (v.sta_disconnected) |sd| {
                const csd = b.allocStruct(ct.WifiEventStaDisconnected) orelse return false;
                csd.ssid = b.allocBytes(sd.ssid.slice()) orelse return false;
                csd.ssid_len = sd.ssid_len;
                csd.bssid = b.allocBytes(sd.bssid.slice()) orelse return false;
                csd.reason = sd.reason;
                csd.rssi = sd.rssi;
                sub.sta_disconnected = csd;
            }
            rpc.payload_case = 776;
            rpc.u.event_sta_disconnected = sub;
        },
        else => {},
    }
    return true;
}

fn allocDecodeBuf(alloc_opt: ?*ct.Allocator, want_bytes: usize) ?[]u8 {
    if (alloc_opt) |alloc| {
        const alloc_fn = alloc.alloc orelse return null;
        const raw = alloc_fn(alloc.allocator_data, want_bytes) orelse return null;
        return @as([*]u8, @ptrCast(raw))[0..want_bytes];
    }
    for (&s_null_used, 0..) |*used, idx| {
        if (!used.* and want_bytes <= k_null_slot_bytes) {
            used.* = true;
            return &s_null_slots[idx];
        }
    }
    return null;
}

fn freeDecodeBuf(alloc_opt: ?*ct.Allocator, ptr_opt: ?*anyopaque) void {
    const ptr = ptr_opt orelse return;
    if (alloc_opt) |alloc| {
        if (alloc.free) |free_fn| free_fn(alloc.allocator_data, ptr);
        return;
    }
    const addr = @intFromPtr(ptr);
    for (&s_null_slots, &s_null_used) |*slot, *used| {
        if (addr == @intFromPtr(slot)) {
            used.* = false;
            return;
        }
    }
}

pub export fn protobuf_c_message_init(desc_opt: ?*const ct.MessageDescriptor, msg_opt: ?*anyopaque) callconv(.c) void {
    const desc = desc_opt orelse return;
    const msg = msg_opt orelse return;
    if (desc.sizeof_message < @sizeOf(ct.Message)) return;
    const dst: [*]u8 = @ptrCast(msg);
    @memset(dst[0..desc.sizeof_message], 0);
    const base: *ct.Message = @ptrCast(@alignCast(msg));
    base.descriptor = desc;
}

pub export fn rpc__init(m: ?*ct.Rpc) callconv(.c) void {
    initMsg(ct.Rpc, m);
}
pub export fn rpc__req__get_mac_address__init(m: ?*ct.RpcReqGetMacAddress) callconv(.c) void {
    initMsg(ct.RpcReqGetMacAddress, m);
}
pub export fn rpc__req__set_mode__init(m: ?*ct.RpcReqSetMode) callconv(.c) void {
    initMsg(ct.RpcReqSetMode, m);
}
pub export fn rpc__req__wifi_init__init(m: ?*ct.RpcReqWifiInit) callconv(.c) void {
    initMsg(ct.RpcReqWifiInit, m);
}
pub export fn rpc__req__wifi_deinit__init(m: ?*ct.RpcReqWifiDeinit) callconv(.c) void {
    initMsg(ct.RpcReqWifiDeinit, m);
}
pub export fn rpc__req__wifi_start__init(m: ?*ct.RpcReqWifiStart) callconv(.c) void {
    initMsg(ct.RpcReqWifiStart, m);
}
pub export fn rpc__req__wifi_stop__init(m: ?*ct.RpcReqWifiStop) callconv(.c) void {
    initMsg(ct.RpcReqWifiStop, m);
}
pub export fn rpc__req__wifi_connect__init(m: ?*ct.RpcReqWifiConnect) callconv(.c) void {
    initMsg(ct.RpcReqWifiConnect, m);
}
pub export fn rpc__req__wifi_disconnect__init(m: ?*ct.RpcReqWifiDisconnect) callconv(.c) void {
    initMsg(ct.RpcReqWifiDisconnect, m);
}
pub export fn rpc__req__wifi_set_config__init(m: ?*ct.RpcReqWifiSetConfig) callconv(.c) void {
    initMsg(ct.RpcReqWifiSetConfig, m);
}
pub export fn rpc__req__wifi_scan_start__init(m: ?*ct.RpcReqWifiScanStart) callconv(.c) void {
    initMsg(ct.RpcReqWifiScanStart, m);
}
pub export fn rpc__req__wifi_scan_get_ap_num__init(m: ?*ct.RpcReqWifiScanGetApNum) callconv(.c) void {
    initMsg(ct.RpcReqWifiScanGetApNum, m);
}
pub export fn rpc__req__wifi_scan_get_ap_records__init(m: ?*ct.RpcReqWifiScanGetApRecords) callconv(.c) void {
    initMsg(ct.RpcReqWifiScanGetApRecords, m);
}
pub export fn rpc__req__wifi_sta_get_ap_info__init(m: ?*ct.RpcReqWifiStaGetApInfo) callconv(.c) void {
    initMsg(ct.RpcReqWifiStaGetApInfo, m);
}
pub export fn rpc__req__get_coprocessor_fw_version__init(m: ?*ct.RpcReqGetCoprocessorFwVersion) callconv(.c) void {
    initMsg(ct.RpcReqGetCoprocessorFwVersion, m);
}
pub export fn rpc__req__feature_control__init(m: ?*ct.RpcReqFeatureControl) callconv(.c) void {
    initMsg(ct.RpcReqFeatureControl, m);
}
pub export fn rpc__resp__get_mac_address__init(m: ?*ct.RpcRespGetMacAddress) callconv(.c) void {
    initMsg(ct.RpcRespGetMacAddress, m);
}
pub export fn rpc__resp__wifi_start__init(m: ?*ct.RpcRespWifiStart) callconv(.c) void {
    initMsg(ct.RpcRespWifiStart, m);
}
pub export fn rpc__resp__wifi_scan_start__init(m: ?*ct.RpcRespWifiScanStart) callconv(.c) void {
    initMsg(ct.RpcRespWifiScanStart, m);
}
pub export fn rpc__resp__wifi_scan_get_ap_num__init(m: ?*ct.RpcRespWifiScanGetApNum) callconv(.c) void {
    initMsg(ct.RpcRespWifiScanGetApNum, m);
}
pub export fn rpc__resp__wifi_scan_get_ap_records__init(m: ?*ct.RpcRespWifiScanGetApRecords) callconv(.c) void {
    initMsg(ct.RpcRespWifiScanGetApRecords, m);
}
pub export fn rpc__resp__wifi_sta_get_ap_info__init(m: ?*ct.RpcRespWifiStaGetApInfo) callconv(.c) void {
    initMsg(ct.RpcRespWifiStaGetApInfo, m);
}
pub export fn rpc__resp__get_coprocessor_fw_version__init(m: ?*ct.RpcRespGetCoprocessorFwVersion) callconv(.c) void {
    initMsg(ct.RpcRespGetCoprocessorFwVersion, m);
}
pub export fn rpc__resp__feature_control__init(m: ?*ct.RpcRespFeatureControl) callconv(.c) void {
    initMsg(ct.RpcRespFeatureControl, m);
}
pub export fn rpc__event__espinit__init(m: ?*ct.RpcEventESPInit) callconv(.c) void {
    initMsg(ct.RpcEventESPInit, m);
}
pub export fn rpc__event__wifi_event_no_args__init(m: ?*ct.RpcEventWifiEventNoArgs) callconv(.c) void {
    initMsg(ct.RpcEventWifiEventNoArgs, m);
}
pub export fn rpc__event__sta_scan_done__init(m: ?*ct.RpcEventStaScanDone) callconv(.c) void {
    initMsg(ct.RpcEventStaScanDone, m);
}
pub export fn rpc__event__sta_connected__init(m: ?*ct.RpcEventStaConnected) callconv(.c) void {
    initMsg(ct.RpcEventStaConnected, m);
}
pub export fn rpc__event__sta_disconnected__init(m: ?*ct.RpcEventStaDisconnected) callconv(.c) void {
    initMsg(ct.RpcEventStaDisconnected, m);
}
pub export fn wifi_init_config__init(m: ?*ct.WifiInitConfig) callconv(.c) void {
    initMsg(ct.WifiInitConfig, m);
}
pub export fn wifi_scan_config__init(m: ?*ct.WifiScanConfig) callconv(.c) void {
    initMsg(ct.WifiScanConfig, m);
}
pub export fn wifi_ap_record__init(m: ?*ct.WifiApRecord) callconv(.c) void {
    initMsg(ct.WifiApRecord, m);
}
pub export fn wifi_sta_config__init(m: ?*ct.WifiStaConfig) callconv(.c) void {
    initMsg(ct.WifiStaConfig, m);
}
pub export fn wifi_ap_config__init(m: ?*ct.WifiApConfig) callconv(.c) void {
    initMsg(ct.WifiApConfig, m);
}
pub export fn wifi_config__init(m: ?*ct.WifiConfig) callconv(.c) void {
    initMsg(ct.WifiConfig, m);
}
pub export fn wifi_event_sta_scan_done__init(m: ?*ct.WifiEventStaScanDone) callconv(.c) void {
    initMsg(ct.WifiEventStaScanDone, m);
}
pub export fn wifi_event_sta_connected__init(m: ?*ct.WifiEventStaConnected) callconv(.c) void {
    initMsg(ct.WifiEventStaConnected, m);
}
pub export fn wifi_event_sta_disconnected__init(m: ?*ct.WifiEventStaDisconnected) callconv(.c) void {
    initMsg(ct.WifiEventStaDisconnected, m);
}
pub export fn wifi_scan_threshold__init(m: ?*ct.WifiScanThreshold) callconv(.c) void {
    initMsg(ct.WifiScanThreshold, m);
}
pub export fn wifi_pmf_config__init(m: ?*ct.WifiPmfConfig) callconv(.c) void {
    initMsg(ct.WifiPmfConfig, m);
}

pub export fn rpc__get_packed_size(msg_opt: ?*const ct.Rpc) callconv(.c) usize {
    const msg = msg_opt orelse return 0;
    const s = rpcFromC(msg) catch return 0;
    return codec_rpc.encodedRpcSize(&s) catch 0;
}

pub export fn rpc__pack(msg_opt: ?*const ct.Rpc, out_opt: ?[*]u8) callconv(.c) usize {
    const msg = msg_opt orelse return 0;
    const out = out_opt orelse return 0;
    const s = rpcFromC(msg) catch return 0;
    const sz = codec_rpc.encodedRpcSize(&s) catch return 0;
    const written = codec_rpc.encodeRpc(&s, out[0..sz]) catch return 0;
    return written.len;
}

fn decodeRpcCompat(slice: []const u8) !schema.RpcMessage {
    return codec_rpc.decodeRpc(slice) catch |err| switch (err) {
        error.InvalidFieldNumber => {
            var dec = wire.Decoder.init(slice);
            var pos: usize = 0;
            while (pos < slice.len) {
                var count: u8 = 0;
                var raw: u64 = 0;
                var shift: u6 = 0;
                var done = false;
                while (count < 5 and pos < slice.len) : (count += 1) {
                    const b = slice[pos];
                    pos += 1;
                    raw |= @as(u64, b & 0x7F) << shift;
                    if ((b & 0x80) == 0) {
                        done = true;
                        break;
                    }
                    shift += 7;
                }
                if (!done) return error.UnexpectedEof;
                const tag32: u32 = @truncate(raw);
                if ((tag32 >> 3) == 0) return error.InvalidFieldNumber;
                const wt: wire.WireType = switch (@as(u3, @truncate(tag32 & 0x07))) {
                    0 => .varint,
                    1 => .fixed64,
                    2 => .len,
                    3 => .sgroup,
                    4 => .egroup,
                    5 => .fixed32,
                    else => return error.InvalidWireType,
                };
                dec.pos = pos;
                try dec.skipField(.{ .field_number = 1, .wire_type = wt });
                pos = dec.pos;
            }
            return .{};
        },
        else => return err,
    };
}

pub export fn rpc__unpack(alloc_opt: ?*ct.Allocator, len: usize, data_opt: ?[*]const u8) callconv(.c) ?*ct.Rpc {
    if (len > 0 and data_opt == null) return null;
    const slice: []const u8 = if (len == 0) &.{} else data_opt.?[0..len];
    const decoded = decodeRpcCompat(slice) catch return null;
    const need: usize = switch (decoded.payload) {
        .resp => |r| switch (r) {
            .wifi_scan_get_ap_records => @sizeOf(ct.Rpc) + @sizeOf(ct.RpcRespWifiScanGetApRecords) +
                schema.max_scan_ap_records * (@sizeOf(?*ct.WifiApRecord) + @sizeOf(ct.WifiApRecord) + 64) + 64,
            else => 1024,
        },
        .event => |e| switch (e) {
            .esp_init => |ei| @sizeOf(ct.Rpc) + @sizeOf(ct.RpcEventESPInit) + ei.init_data.len + 32,
            else => 512,
        },
        else => 512,
    };
    const buf = allocDecodeBuf(alloc_opt, need) orelse return null;
    var bump = BumpBuf{ .mem = buf };
    const out = bump.allocStruct(ct.Rpc) orelse {
        freeDecodeBuf(alloc_opt, buf.ptr);
        return null;
    };
    out.msg_type = @intCast(@backingInt(decoded.msg_type));
    out.msg_id = @intCast(@backingInt(decoded.msg_id));
    out.uid = decoded.uid;
    const ok = switch (decoded.payload) {
        .none, .unknown => true,
        .cmd => |cmd| fillCmdPayload(&bump, out, cmd),
        .resp => |resp| fillRespPayload(&bump, out, resp),
        .event => |ev| fillEventPayload(&bump, out, ev),
    };
    if (!ok) {
        freeDecodeBuf(alloc_opt, buf.ptr);
        return null;
    }
    return out;
}

pub export fn rpc__free_unpacked(msg_opt: ?*ct.Rpc, alloc_opt: ?*ct.Allocator) callconv(.c) void {
    freeDecodeBuf(alloc_opt, msg_opt);
}

pub export fn rpc__req__get_mode__unpack(alloc_opt: ?*ct.Allocator, len: usize, data_opt: ?[*]const u8) callconv(.c) ?*ct.RpcReqGetMode {
    if (len > 0 and data_opt == null) return null;
    if (len > 0) {
        var dec = wire.Decoder.init(data_opt.?[0..len]);
        while (dec.nextTag() catch return null) |tag| dec.skipField(tag) catch return null;
    }
    const buf = allocDecodeBuf(alloc_opt, @sizeOf(ct.RpcReqGetMode)) orelse return null;
    var bump = BumpBuf{ .mem = buf };
    return bump.allocStruct(ct.RpcReqGetMode);
}

pub export fn rpc__req__get_mode__free_unpacked(msg_opt: ?*ct.RpcReqGetMode, alloc_opt: ?*ct.Allocator) callconv(.c) void {
    freeDecodeBuf(alloc_opt, msg_opt);
}

pub export fn rpc__event__sta_itwt_suspend__unpack(alloc_opt: ?*ct.Allocator, len: usize, data_opt: ?[*]const u8) callconv(.c) ?*ct.RpcEventStaItwtSuspend {
    if (len > 0 and data_opt == null) return null;
    var resp_v: i32 = 0;
    var status_v: i32 = 0;
    var bitmap_v: u32 = 0;
    var times_buf: [16]u32 = undefined;
    var n_times: usize = 0;
    if (len > 0) {
        var dec = wire.Decoder.init(data_opt.?[0..len]);
        while (dec.nextTag() catch return null) |tag| {
            switch (tag.field_number) {
                1 => resp_v = dec.readInt32() catch return null,
                2 => status_v = dec.readInt32() catch return null,
                3 => bitmap_v = dec.readUint32() catch return null,
                4 => if (tag.wire_type == .len) {
                    var sub = dec.subDecoder() catch return null;
                    while (sub.pos < sub.buf.len) {
                        const val = sub.readUint32() catch return null;
                        if (n_times < times_buf.len) {
                            times_buf[n_times] = val;
                            n_times += 1;
                        }
                    }
                } else {
                    const val = dec.readUint32() catch return null;
                    if (n_times < times_buf.len) {
                        times_buf[n_times] = val;
                        n_times += 1;
                    }
                },
                else => dec.skipField(tag) catch return null,
            }
        }
    }
    const need = @sizeOf(ct.RpcEventStaItwtSuspend) + n_times * @sizeOf(u32) + 16;
    const buf = allocDecodeBuf(alloc_opt, need) orelse return null;
    var bump = BumpBuf{ .mem = buf };
    const out = bump.allocStruct(ct.RpcEventStaItwtSuspend) orelse {
        freeDecodeBuf(alloc_opt, buf.ptr);
        return null;
    };
    out.resp = resp_v;
    out.status = status_v;
    out.flow_id_bitmap = bitmap_v;
    out.n_actual_suspend_time_ms = n_times;
    if (n_times > 0) {
        const align_mask: usize = 7;
        const start = (bump.pos + align_mask) & ~align_mask;
        const ptr: [*]u32 = @ptrCast(@alignCast(&bump.mem[start]));
        @memcpy(ptr[0..n_times], times_buf[0..n_times]);
        out.actual_suspend_time_ms = ptr;
    }
    return out;
}

pub export fn rpc__event__sta_itwt_suspend__free_unpacked(msg_opt: ?*ct.RpcEventStaItwtSuspend, alloc_opt: ?*ct.Allocator) callconv(.c) void {
    freeDecodeBuf(alloc_opt, msg_opt);
}

// --- tests ---

// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

var s_test_buf: [4096]u8 align(16) = @splat(0);
var s_used: bool = false;

fn testAlloc(_: ?*anyopaque, sz: usize) callconv(.c) ?*anyopaque {
    if (s_used or sz > s_test_buf.len) return null;
    s_used = true;
    return &s_test_buf;
}

fn testFree(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) void {
    s_used = false;
}

test "rpc_runtime pack/unpack round-trip with custom and null allocator" {
    var fw_req: ct.RpcReqGetCoprocessorFwVersion = undefined;
    rpc__req__get_coprocessor_fw_version__init(&fw_req);

    var req: ct.Rpc = undefined;
    rpc__init(&req);
    req.msg_type = 1;
    req.msg_id = 350;
    req.uid = 42;
    req.payload_case = 350;
    req.u.req_get_coprocessor_fwversion = &fw_req;

    const sz = rpc__get_packed_size(&req);
    try std.testing.expect(sz > 0);
    var wire_buf: [128]u8 = undefined;
    try std.testing.expectEqual(sz, rpc__pack(&req, &wire_buf));

    var alloc = ct.Allocator{ .alloc = testAlloc, .free = testFree, .allocator_data = null };
    const decoded = rpc__unpack(&alloc, sz, &wire_buf) orelse return error.DecodeFailed;
    try std.testing.expect(s_used);
    try std.testing.expectEqual(@as(i32, 1), decoded.msg_type);
    try std.testing.expectEqual(@as(i32, 350), decoded.msg_id);
    try std.testing.expectEqual(@as(u32, 42), decoded.uid);
    rpc__free_unpacked(decoded, &alloc);
    try std.testing.expect(!s_used);

    const decoded_null = rpc__unpack(null, sz, &wire_buf) orelse return error.DecodeFailed;
    try std.testing.expectEqual(@as(u32, 42), decoded_null.uid);
    rpc__free_unpacked(decoded_null, null);
}

test "rpc_runtime UB regression vectors" {
    const k_tag5_cont = [_]u8{ 0x88, 0x80, 0x80, 0x80, 0xC0 };
    try std.testing.expect(rpc__unpack(null, k_tag5_cont.len, &k_tag5_cont) == null);

    const k_tag5_fin = [_]u8{ 0x88, 0x80, 0x80, 0x80, 0x40, 0x00 };
    const big = rpc__unpack(null, k_tag5_fin.len, &k_tag5_fin) orelse return error.DecodeFailed;
    rpc__free_unpacked(big, null);

    const k_packed_zero = [_]u8{ 0x22, 0x00 };
    const ev = rpc__event__sta_itwt_suspend__unpack(null, k_packed_zero.len, &k_packed_zero) orelse return error.DecodeFailed;
    try std.testing.expectEqual(@as(usize, 0), ev.n_actual_suspend_time_ms);
    try std.testing.expect(ev.actual_suspend_time_ms == null);
    rpc__event__sta_itwt_suspend__free_unpacked(ev, null);

    const gm = rpc__req__get_mode__unpack(null, 0, &k_packed_zero) orelse return error.DecodeFailed;
    rpc__req__get_mode__free_unpacked(gm, null);
}

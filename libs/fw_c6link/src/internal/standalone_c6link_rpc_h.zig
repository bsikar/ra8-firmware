//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone type, constant and prototype stand-in for `c6link_rpc_h`
//! during isolated production-source checks (`check_zig.py`). Real library
//! pure-Zig `c6link_rpc_h` ABI module used by `fw_c6link`.

const std = @import("std");
const c6 = @import("c6link_h");

pub const ra8_err_t = c6.ra8_err_t;
pub const fw_c6link_t = c6.fw_c6link_t;
pub const fw_c6link_mac_t = c6.fw_c6link_mac_t;
pub const fw_c6link_fw_version_t = c6.fw_c6link_fw_version_t;
pub const fw_c6link_event_t = c6.fw_c6link_event_t;
pub const fw_c6link_stats_t = c6.fw_c6link_stats_t;
pub const fw_c6link_wait_t = c6.fw_c6link_wait_t;
pub const fw_c6link_take_fn_t = c6.fw_c6link_take_fn_t;

pub const k_ra8_c6link_event_boot = c6.k_ra8_c6link_event_boot;
pub const k_ra8_c6link_event_sta_connected = c6.k_ra8_c6link_event_sta_connected;
pub const k_ra8_c6link_event_sta_disconnected = c6.k_ra8_c6link_event_sta_disconnected;
pub const k_ra8_c6link_event_wifi = c6.k_ra8_c6link_event_wifi;
pub const k_ra8_c6link_event_scan_done = c6.k_ra8_c6link_event_scan_done;
pub const k_ra8_c6link_header_bytes = c6.k_ra8_c6link_header_bytes;
pub const k_ra8_c6link_max_payload = c6.k_ra8_c6link_max_payload;
pub const k_ra8_c6link_rpc_transfers = c6.k_ra8_c6link_rpc_transfers;

pub const ESP_SERIAL_IF: c_int = 3;
pub const WIFI_CONFIG__U_STA: c_int = 2;

pub const RPC_TYPE__Req: c_int = 1;
pub const RPC_TYPE__Resp: c_int = 2;
pub const RPC_TYPE__Event: c_int = 3;

pub const RpcFeature = c_uint;
pub const RpcFeatureCommand = c_uint;
pub const RpcFeatureOption = c_uint;

pub const RPC_FEATURE__Feature_None: RpcFeature = 0;
pub const RPC_FEATURE__Feature_Bluetooth: RpcFeature = 1;
pub const RPC_FEATURE_COMMAND__Feature_Command_None: RpcFeatureCommand = 0;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Init: RpcFeatureCommand = 1;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Deinit: RpcFeatureCommand = 2;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Enable: RpcFeatureCommand = 3;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Disable: RpcFeatureCommand = 4;
pub const RPC_FEATURE_OPTION__Feature_Option_None: RpcFeatureOption = 0;

pub const RPC_ID__Req_GetMACAddress: c_int = 257;
pub const RPC_ID__Req_SetWifiMode: c_int = 260;
pub const RPC_ID__Req_WifiInit: c_int = 278;
pub const RPC_ID__Req_WifiDeinit: c_int = 279;
pub const RPC_ID__Req_WifiStart: c_int = 280;
pub const RPC_ID__Req_WifiStop: c_int = 281;
pub const RPC_ID__Req_WifiConnect: c_int = 282;
pub const RPC_ID__Req_WifiDisconnect: c_int = 283;
pub const RPC_ID__Req_WifiSetConfig: c_int = 284;
pub const RPC_ID__Req_WifiScanStart: c_int = 286;
pub const RPC_ID__Req_WifiScanGetApNum: c_int = 288;
pub const RPC_ID__Req_WifiScanGetApRecords: c_int = 289;
pub const RPC_ID__Req_WifiStaGetApInfo: c_int = 294;
pub const RPC_ID__Req_GetCoprocessorFwVersion: c_int = 350;
pub const RPC_ID__Req_FeatureControl: c_int = 387;

pub const RPC_ID__Resp_GetMACAddress: c_int = 513;
pub const RPC_ID__Resp_SetWifiMode: c_int = 516;
pub const RPC_ID__Resp_WifiInit: c_int = 534;
pub const RPC_ID__Resp_WifiDeinit: c_int = 535;
pub const RPC_ID__Resp_WifiStart: c_int = 536;
pub const RPC_ID__Resp_WifiStop: c_int = 537;
pub const RPC_ID__Resp_WifiConnect: c_int = 538;
pub const RPC_ID__Resp_WifiDisconnect: c_int = 539;
pub const RPC_ID__Resp_WifiSetConfig: c_int = 540;
pub const RPC_ID__Resp_WifiScanStart: c_int = 542;
pub const RPC_ID__Resp_WifiScanGetApNum: c_int = 544;
pub const RPC_ID__Resp_WifiScanGetApRecords: c_int = 545;
pub const RPC_ID__Resp_WifiStaGetApInfo: c_int = 550;
pub const RPC_ID__Resp_GetCoprocessorFwVersion: c_int = 606;
pub const RPC_ID__Resp_FeatureControl: c_int = 643;

pub const RPC_ID__Event_ESPInit: c_int = 769;
pub const RPC_ID__Event_WifiEventNoArgs: c_int = 773;
pub const RPC_ID__Event_StaScanDone: c_int = 774;
pub const RPC_ID__Event_StaConnected: c_int = 775;
pub const RPC_ID__Event_StaDisconnected: c_int = 776;

pub const RPC__PAYLOAD_REQ_GET_MAC_ADDRESS: c_int = 257;
pub const RPC__PAYLOAD_REQ_SET_WIFI_MODE: c_int = 260;
pub const RPC__PAYLOAD_REQ_WIFI_INIT: c_int = 278;
pub const RPC__PAYLOAD_REQ_WIFI_DEINIT: c_int = 279;
pub const RPC__PAYLOAD_REQ_WIFI_START: c_int = 280;
pub const RPC__PAYLOAD_REQ_WIFI_STOP: c_int = 281;
pub const RPC__PAYLOAD_REQ_WIFI_CONNECT: c_int = 282;
pub const RPC__PAYLOAD_REQ_WIFI_DISCONNECT: c_int = 283;
pub const RPC__PAYLOAD_REQ_WIFI_SET_CONFIG: c_int = 284;
pub const RPC__PAYLOAD_REQ_WIFI_SCAN_START: c_int = 286;
pub const RPC__PAYLOAD_REQ_WIFI_SCAN_GET_AP_NUM: c_int = 288;
pub const RPC__PAYLOAD_REQ_WIFI_SCAN_GET_AP_RECORDS: c_int = 289;
pub const RPC__PAYLOAD_REQ_WIFI_STA_GET_AP_INFO: c_int = 294;
pub const RPC__PAYLOAD_REQ_GET_COPROCESSOR_FWVERSION: c_int = 350;
pub const RPC__PAYLOAD_REQ_FEATURE_CONTROL: c_int = 387;

pub const protobuf_c_boolean = c_int;
pub const ProtobufCMessageDescriptor = opaque {};
pub const ProtobufCMessageUnknownField = opaque {};

pub const ProtobufCBinaryData = extern struct {
    len: usize = 0,
    data: [*c]u8 = null,
};

pub const ProtobufCAllocator = extern struct {
    alloc: ?*const fn (allocator_data: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque = null,
    free: ?*const fn (allocator_data: ?*anyopaque, pointer: ?*anyopaque) callconv(.c) void = null,
    allocator_data: ?*anyopaque = null,
};

pub const ProtobufCMessage = extern struct {
    descriptor: ?*const ProtobufCMessageDescriptor = null,
    n_unknown_fields: c_uint = 0,
    unknown_fields: ?*ProtobufCMessageUnknownField = null,
};

pub const fw_c6link_sta_cfg_t = extern struct {
    ssid: [33]u8 = std.mem.zeroes([33]u8),
    pass: [65]u8 = std.mem.zeroes([65]u8),
    bssid: fw_c6link_mac_t = std.mem.zeroes(fw_c6link_mac_t),
    ssid_len: u8 = 0,
    pass_len: u8 = 0,
    channel: u8 = 0,
    bssid_set: bool = false,
};

pub const fw_c6link_ap_info_t = extern struct {
    bssid: fw_c6link_mac_t = std.mem.zeroes(fw_c6link_mac_t),
    ssid: [33]u8 = std.mem.zeroes([33]u8),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

pub const fw_c6link_take_ctx_t = extern struct {
    link: [*c]fw_c6link_t = null,
    out: ?*anyopaque = null,
    rpc_id: u32 = 0,
};

pub const WifiApRecord = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    bssid: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    ssid: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    primary: u32 = 0,
    second: i32 = 0,
    rssi: i32 = 0,
    authmode: i32 = 0,
    pairwise_cipher: i32 = 0,
    group_cipher: i32 = 0,
    ant: i32 = 0,
    bitmask: u32 = 0,
    country: ?*anyopaque = null,
    he_ap: ?*anyopaque = null,
    bandwidth: u32 = 0,
    vht_ch_freq1: u32 = 0,
    vht_ch_freq2: u32 = 0,
};

pub const WifiEventStaConnected = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    ssid: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    ssid_len: u32 = 0,
    bssid: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    channel: u32 = 0,
    authmode: i32 = 0,
    aid: i32 = 0,
};

pub const WifiEventStaDisconnected = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    ssid: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    ssid_len: u32 = 0,
    bssid: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    reason: u32 = 0,
    rssi: i32 = 0,
};

pub const WifiInitConfig = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    static_rx_buf_num: i32 = 0,
    dynamic_rx_buf_num: i32 = 0,
    tx_buf_type: i32 = 0,
    static_tx_buf_num: i32 = 0,
    dynamic_tx_buf_num: i32 = 0,
    cache_tx_buf_num: i32 = 0,
    csi_enable: i32 = 0,
    ampdu_rx_enable: i32 = 0,
    ampdu_tx_enable: i32 = 0,
    amsdu_tx_enable: i32 = 0,
    nvs_enable: i32 = 0,
    nano_enable: i32 = 0,
    rx_ba_win: i32 = 0,
    wifi_task_core_id: i32 = 0,
    beacon_max_len: i32 = 0,
    mgmt_sbuf_num: i32 = 0,
    feature_caps: u64 = 0,
    sta_disconnected_pm: protobuf_c_boolean = 0,
    espnow_max_encrypt_num: i32 = 0,
    magic: i32 = 0,
    rx_mgmt_buf_type: i32 = 0,
    rx_mgmt_buf_num: i32 = 0,
    tx_hetb_queue_num: i32 = 0,
    dump_hesigb_enable: i32 = 0,
};

pub const WifiPmfConfig = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    capable: protobuf_c_boolean = 0,
    required: protobuf_c_boolean = 0,
};

pub const WifiScanThreshold = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    rssi: i32 = 0,
    authmode: i32 = 0,
    rssi_5g_adjustment: u32 = 0,
};

pub const WifiStaConfig = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    ssid: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    password: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    scan_method: i32 = 0,
    bssid_set: protobuf_c_boolean = 0,
    bssid: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    channel: u32 = 0,
    listen_interval: u32 = 0,
    sort_method: i32 = 0,
    threshold: [*c]WifiScanThreshold = null,
    pmf_cfg: [*c]WifiPmfConfig = null,
    bitmask: u32 = 0,
    sae_pwe_h2e: i32 = 0,
    failure_retry_cnt: u32 = 0,
    he_bitmask: u32 = 0,
    sae_h2e_identifier: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    sae_pk_mode: u32 = 0,
};

pub const WifiConfigPayload = extern union {
    ap: ?*anyopaque,
    sta: [*c]WifiStaConfig,
};

pub const WifiConfig = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    u_case: c_uint = 0,
    unnamed_0: WifiConfigPayload = std.mem.zeroes(WifiConfigPayload),
};

pub const RpcReqGetCoprocessorFwVersion = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
};
pub const RpcReqGetMacAddress = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    mode: i32 = 0,
};
pub const RpcReqSetMode = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    mode: i32 = 0,
};
pub const RpcReqWifiConnect = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
};
pub const RpcReqWifiDeinit = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
};
pub const RpcReqWifiDisconnect = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
};
pub const RpcReqWifiInit = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    cfg: [*c]WifiInitConfig = null,
};
pub const RpcReqWifiScanGetApNum = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
};
pub const RpcReqWifiScanGetApRecords = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    number: i32 = 0,
};
pub const RpcReqWifiScanStart = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    config: ?*anyopaque = null,
    block: protobuf_c_boolean = 0,
    config_set: i32 = 0,
};
pub const RpcReqWifiSetConfig = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    iface: i32 = 0,
    cfg: [*c]WifiConfig = null,
};
pub const RpcReqWifiStaGetApInfo = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
};
pub const RpcReqWifiStart = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
};
pub const RpcReqWifiStop = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
};
pub const RpcReqFeatureControl = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    feature: RpcFeature = 0,
    command: RpcFeatureCommand = 0,
    option: RpcFeatureOption = 0,
};

pub const RpcRespStatus = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
};
pub const RpcRespFeatureControl = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    feature: RpcFeature = 0,
    command: RpcFeatureCommand = 0,
    option: RpcFeatureOption = 0,
};

pub const RpcRespGetCoprocessorFwVersion = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    major1: u32 = 0,
    minor1: u32 = 0,
    patch1: u32 = 0,
    revision: i32 = 0,
    prerelease: i32 = 0,
    build: i32 = 0,
    chip_id: u32 = 0,
    idf_target: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
};
pub const RpcRespGetMacAddress = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    mac: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    resp: i32 = 0,
};
pub const RpcRespWifiScanGetApNum = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    number: i32 = 0,
};
pub const RpcRespWifiScanGetApRecords = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    number: i32 = 0,
    n_ap_records: usize = 0,
    ap_records: [*c][*c]WifiApRecord = null,
};
pub const RpcRespWifiScanStart = RpcRespStatus;
pub const RpcRespWifiStaGetApInfo = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    ap_record: [*c]WifiApRecord = null,
};

pub const RpcEventESPInit = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    init_data: ProtobufCBinaryData = std.mem.zeroes(ProtobufCBinaryData),
    cp_reset_reason: u32 = 0,
};
pub const RpcEventWifiEventNoArgs = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    event_id: i32 = 0,
};
pub const RpcEventStaScanDone = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    scan_done: ?*anyopaque = null,
};
pub const RpcEventStaConnected = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    sta_connected: [*c]WifiEventStaConnected = null,
};
pub const RpcEventStaDisconnected = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    resp: i32 = 0,
    sta_disconnected: [*c]WifiEventStaDisconnected = null,
};

pub const RpcPayload = extern union {
    req_get_mac_address: [*c]RpcReqGetMacAddress,
    req_set_wifi_mode: [*c]RpcReqSetMode,
    req_wifi_init: [*c]RpcReqWifiInit,
    req_wifi_deinit: [*c]RpcReqWifiDeinit,
    req_wifi_start: [*c]RpcReqWifiStart,
    req_wifi_stop: [*c]RpcReqWifiStop,
    req_wifi_connect: [*c]RpcReqWifiConnect,
    req_wifi_disconnect: [*c]RpcReqWifiDisconnect,
    req_wifi_set_config: [*c]RpcReqWifiSetConfig,
    req_wifi_scan_start: [*c]RpcReqWifiScanStart,
    req_wifi_scan_get_ap_num: [*c]RpcReqWifiScanGetApNum,
    req_wifi_scan_get_ap_records: [*c]RpcReqWifiScanGetApRecords,
    req_wifi_sta_get_ap_info: [*c]RpcReqWifiStaGetApInfo,
    req_get_coprocessor_fwversion: [*c]RpcReqGetCoprocessorFwVersion,
    req_feature_control: [*c]RpcReqFeatureControl,
    resp_set_wifi_mode: [*c]RpcRespStatus,
    resp_wifi_init: [*c]RpcRespStatus,
    resp_wifi_deinit: [*c]RpcRespStatus,
    resp_wifi_start: [*c]RpcRespStatus,
    resp_wifi_stop: [*c]RpcRespStatus,
    resp_wifi_connect: [*c]RpcRespStatus,
    resp_wifi_disconnect: [*c]RpcRespStatus,
    resp_wifi_set_config: [*c]RpcRespStatus,
    resp_get_mac_address: [*c]RpcRespGetMacAddress,
    resp_wifi_scan_start: [*c]RpcRespWifiScanStart,
    resp_wifi_scan_get_ap_num: [*c]RpcRespWifiScanGetApNum,
    resp_wifi_scan_get_ap_records: [*c]RpcRespWifiScanGetApRecords,
    resp_wifi_sta_get_ap_info: [*c]RpcRespWifiStaGetApInfo,
    resp_get_coprocessor_fwversion: [*c]RpcRespGetCoprocessorFwVersion,
    resp_feature_control: [*c]RpcRespFeatureControl,
    event_esp_init: [*c]RpcEventESPInit,
    event_wifi_event_no_args: [*c]RpcEventWifiEventNoArgs,
    event_sta_scan_done: [*c]RpcEventStaScanDone,
    event_sta_connected: [*c]RpcEventStaConnected,
    event_sta_disconnected: [*c]RpcEventStaDisconnected,
};

pub const Rpc = extern struct {
    base: ProtobufCMessage = std.mem.zeroes(ProtobufCMessage),
    msg_type: c_uint = 0,
    msg_id: c_uint = 0,
    uid: u32 = 0,
    payload_case: c_uint = 0,
    unnamed_0: RpcPayload = std.mem.zeroes(RpcPayload),
};

pub extern fn priv_c6link_arena_bind(out: [*c]ProtobufCAllocator, link: [*c]fw_c6link_t) void;
pub extern fn priv_c6link_arena_reset(link: [*c]fw_c6link_t) void;
pub extern fn priv_c6link_bare_req(link: [*c]fw_c6link_t, req_id: u32) ra8_err_t;
pub extern fn priv_c6link_copy_mac(dst: [*c]fw_c6link_mac_t, src: [*c]const ProtobufCBinaryData) bool;
pub extern fn priv_c6link_copy_str(dst: [*c]u8, cap: u8, src: [*c]const ProtobufCBinaryData) u8;
pub extern fn priv_c6link_emit(link: [*c]fw_c6link_t, ev: [*c]const fw_c6link_event_t) void;
pub extern fn priv_c6link_pump(link: [*c]fw_c6link_t, max_transactions: u16, stats: [*c]fw_c6link_stats_t) ra8_err_t;
pub extern fn priv_c6link_resp(link: [*c]fw_c6link_t, rpc_id: u32, resp: i32) ra8_err_t;
pub extern fn priv_c6link_rpc_answers(armed: bool, wait_uid: u32, wait_resp_id: u32, msg_uid: u32, msg_id: u32) bool;
pub extern fn priv_c6link_rpc_call(link: [*c]fw_c6link_t, req: [*c]Rpc, resp_id: u32, take: fw_c6link_take_fn_t, take_ctx: ?*anyopaque) ra8_err_t;
pub extern fn priv_c6link_rpc_event(link: [*c]fw_c6link_t, msg_v: ?*const anyopaque) void;
pub extern fn priv_c6link_rpc_issuable(open: bool, armed: bool, tx_len: u16) ra8_err_t;
pub extern fn priv_c6link_take_resp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) ra8_err_t;
pub extern fn priv_c6link_tlv_body(payload: [*c]const u8, len: u16, proto_len: [*c]u16) [*c]const u8;
pub extern fn priv_c6link_tlv_open(out: [*c]u8, cap: u16, proto_len: u16, body_at: [*c]u16) ra8_err_t;
pub extern fn rpc__free_unpacked(message: [*c]Rpc, allocator: [*c]ProtobufCAllocator) void;
pub extern fn rpc__get_packed_size(message: [*c]const Rpc) usize;
pub extern fn rpc__init(message: [*c]Rpc) void;
pub extern fn rpc__pack(message: [*c]const Rpc, out: [*c]u8) usize;
pub extern fn rpc__req__feature_control__init(message: [*c]RpcReqFeatureControl) void;
pub extern fn rpc__req__get_coprocessor_fw_version__init(message: [*c]RpcReqGetCoprocessorFwVersion) void;
pub extern fn rpc__req__get_mac_address__init(message: [*c]RpcReqGetMacAddress) void;
pub extern fn rpc__req__set_mode__init(message: [*c]RpcReqSetMode) void;
pub extern fn rpc__req__wifi_connect__init(message: [*c]RpcReqWifiConnect) void;
pub extern fn rpc__req__wifi_deinit__init(message: [*c]RpcReqWifiDeinit) void;
pub extern fn rpc__req__wifi_disconnect__init(message: [*c]RpcReqWifiDisconnect) void;
pub extern fn rpc__req__wifi_init__init(message: [*c]RpcReqWifiInit) void;
pub extern fn rpc__req__wifi_scan_get_ap_num__init(message: [*c]RpcReqWifiScanGetApNum) void;
pub extern fn rpc__req__wifi_scan_get_ap_records__init(message: [*c]RpcReqWifiScanGetApRecords) void;
pub extern fn rpc__req__wifi_scan_start__init(message: [*c]RpcReqWifiScanStart) void;
pub extern fn rpc__req__wifi_set_config__init(message: [*c]RpcReqWifiSetConfig) void;
pub extern fn rpc__req__wifi_sta_get_ap_info__init(message: [*c]RpcReqWifiStaGetApInfo) void;
pub extern fn rpc__req__wifi_start__init(message: [*c]RpcReqWifiStart) void;
pub extern fn rpc__req__wifi_stop__init(message: [*c]RpcReqWifiStop) void;
pub extern fn rpc__unpack(allocator: [*c]ProtobufCAllocator, len: usize, data: [*c]const u8) [*c]Rpc;
pub extern fn wifi_config__init(message: [*c]WifiConfig) void;
pub extern fn wifi_init_config__init(message: [*c]WifiInitConfig) void;
pub extern fn wifi_pmf_config__init(message: [*c]WifiPmfConfig) void;
pub extern fn wifi_scan_threshold__init(message: [*c]WifiScanThreshold) void;
pub extern fn wifi_sta_config__init(message: [*c]WifiStaConfig) void;

pub const fw_c6link_event_kind_t = c6.fw_c6link_event_kind_t;
pub const RPC_ID__Event_Heartbeat: c_int = 770;
pub const RpcRespWifiInit = RpcRespStatus;
pub const RpcRespWifiStop = RpcRespStatus;
pub const RpcRespSetMode = RpcRespStatus;
pub const RpcRespWifiSetConfig = RpcRespStatus;
pub const RpcRespWifiStart = RpcRespStatus;
pub const RpcRespWifiDeinit = RpcRespStatus;
pub const RpcRespWifiConnect = RpcRespStatus;
pub const RpcRespWifiDisconnect = RpcRespStatus;

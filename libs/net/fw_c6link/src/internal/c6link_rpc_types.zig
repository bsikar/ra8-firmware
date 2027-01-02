//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP-Hosted RPC constants and public station/AP/take types for `fw_c6link`.

const c6 = @import("c6link_h");

pub const Ra8Err = c6.Ra8Err;
pub const Link = c6.Link;
pub const Mac = c6.Mac;
pub const FwVersion = c6.FwVersion;
pub const Event = c6.Event;
pub const EventKind = c6.EventKind;
pub const Stats = c6.Stats;
pub const Wait = c6.Wait;
pub const TakeFn = c6.TakeFn;

pub const ra8_c6link_event_boot = c6.ra8_c6link_event_boot;
pub const ra8_c6link_event_sta_connected = c6.ra8_c6link_event_sta_connected;
pub const ra8_c6link_event_sta_disconnected = c6.ra8_c6link_event_sta_disconnected;
pub const ra8_c6link_event_wifi = c6.ra8_c6link_event_wifi;
pub const ra8_c6link_event_scan_done = c6.ra8_c6link_event_scan_done;
pub const ra8_c6link_header_bytes = c6.ra8_c6link_header_bytes;
pub const ra8_c6link_max_payload = c6.ra8_c6link_max_payload;
pub const ra8_c6link_rpc_transfers = c6.ra8_c6link_rpc_transfers;

pub const ESP_SERIAL_IF: i32 = 3;
pub const WIFI_CONFIG__U_STA: i32 = 2;

pub const RPC_TYPE__Req: i32 = 1;
pub const RPC_TYPE__Resp: i32 = 2;
pub const RPC_TYPE__Event: i32 = 3;

pub const RpcFeature = u32;
pub const RpcFeatureCommand = u32;
pub const RpcFeatureOption = u32;

pub const RPC_FEATURE__Feature_None: RpcFeature = 0;
pub const RPC_FEATURE__Feature_Bluetooth: RpcFeature = 1;
pub const RPC_FEATURE_COMMAND__Feature_Command_None: RpcFeatureCommand = 0;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Init: RpcFeatureCommand = 1;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Deinit: RpcFeatureCommand = 2;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Enable: RpcFeatureCommand = 3;
pub const RPC_FEATURE_COMMAND__Feature_Command_BT_Disable: RpcFeatureCommand = 4;
pub const RPC_FEATURE_OPTION__Feature_Option_None: RpcFeatureOption = 0;

pub const RPC_ID__Req_GetMACAddress: i32 = 257;
pub const RPC_ID__Req_SetWifiMode: i32 = 260;
pub const RPC_ID__Req_WifiInit: i32 = 278;
pub const RPC_ID__Req_WifiDeinit: i32 = 279;
pub const RPC_ID__Req_WifiStart: i32 = 280;
pub const RPC_ID__Req_WifiStop: i32 = 281;
pub const RPC_ID__Req_WifiConnect: i32 = 282;
pub const RPC_ID__Req_WifiDisconnect: i32 = 283;
pub const RPC_ID__Req_WifiSetConfig: i32 = 284;
pub const RPC_ID__Req_WifiScanStart: i32 = 286;
pub const RPC_ID__Req_WifiScanGetApNum: i32 = 288;
pub const RPC_ID__Req_WifiScanGetApRecords: i32 = 289;
pub const RPC_ID__Req_WifiStaGetApInfo: i32 = 294;
pub const RPC_ID__Req_GetCoprocessorFwVersion: i32 = 350;
pub const RPC_ID__Req_FeatureControl: i32 = 387;

pub const RPC_ID__Resp_GetMACAddress: i32 = 513;
pub const RPC_ID__Resp_SetWifiMode: i32 = 516;
pub const RPC_ID__Resp_WifiInit: i32 = 534;
pub const RPC_ID__Resp_WifiDeinit: i32 = 535;
pub const RPC_ID__Resp_WifiStart: i32 = 536;
pub const RPC_ID__Resp_WifiStop: i32 = 537;
pub const RPC_ID__Resp_WifiConnect: i32 = 538;
pub const RPC_ID__Resp_WifiDisconnect: i32 = 539;
pub const RPC_ID__Resp_WifiSetConfig: i32 = 540;
pub const RPC_ID__Resp_WifiScanStart: i32 = 542;
pub const RPC_ID__Resp_WifiScanGetApNum: i32 = 544;
pub const RPC_ID__Resp_WifiScanGetApRecords: i32 = 545;
pub const RPC_ID__Resp_WifiStaGetApInfo: i32 = 550;
pub const RPC_ID__Resp_GetCoprocessorFwVersion: i32 = 606;
pub const RPC_ID__Resp_FeatureControl: i32 = 643;

pub const RPC_ID__Event_ESPInit: i32 = 769;
pub const RPC_ID__Event_Heartbeat: i32 = 770;
pub const RPC_ID__Event_WifiEventNoArgs: i32 = 773;
pub const RPC_ID__Event_StaScanDone: i32 = 774;
pub const RPC_ID__Event_StaConnected: i32 = 775;
pub const RPC_ID__Event_StaDisconnected: i32 = 776;

pub const RPC__PAYLOAD_REQ_GET_MAC_ADDRESS: i32 = 257;
pub const RPC__PAYLOAD_REQ_SET_WIFI_MODE: i32 = 260;
pub const RPC__PAYLOAD_REQ_WIFI_INIT: i32 = 278;
pub const RPC__PAYLOAD_REQ_WIFI_DEINIT: i32 = 279;
pub const RPC__PAYLOAD_REQ_WIFI_START: i32 = 280;
pub const RPC__PAYLOAD_REQ_WIFI_STOP: i32 = 281;
pub const RPC__PAYLOAD_REQ_WIFI_CONNECT: i32 = 282;
pub const RPC__PAYLOAD_REQ_WIFI_DISCONNECT: i32 = 283;
pub const RPC__PAYLOAD_REQ_WIFI_SET_CONFIG: i32 = 284;
pub const RPC__PAYLOAD_REQ_WIFI_SCAN_START: i32 = 286;
pub const RPC__PAYLOAD_REQ_WIFI_SCAN_GET_AP_NUM: i32 = 288;
pub const RPC__PAYLOAD_REQ_WIFI_SCAN_GET_AP_RECORDS: i32 = 289;
pub const RPC__PAYLOAD_REQ_WIFI_STA_GET_AP_INFO: i32 = 294;
pub const RPC__PAYLOAD_REQ_GET_COPROCESSOR_FWVERSION: i32 = 350;
pub const RPC__PAYLOAD_REQ_FEATURE_CONTROL: i32 = 387;

pub const StaCfg = extern struct {
    ssid: [33]u8 = @splat(0),
    pass: [65]u8 = @splat(0),
    bssid: Mac = .{},
    ssid_len: u8 = 0,
    pass_len: u8 = 0,
    channel: u8 = 0,
    bssid_set: bool = false,
};

pub const ApInfo = extern struct {
    bssid: Mac = .{},
    ssid: [33]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

pub const TakeCtx = extern struct {
    link: ?*Link = null,
    out: ?*anyopaque = null,
    rpc_id: u32 = 0,
};

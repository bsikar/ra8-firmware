//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C-ABI extern struct definitions mirroring `esp_hosted_rpc.pb-c.h.in` and
//! `protobuf-c.h.in` for `rpc_compat.zig`.

pub const Allocator = extern struct {
    alloc: ?*const fn (?*anyopaque, usize) callconv(.c) ?*anyopaque = null,
    free: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void = null,
    allocator_data: ?*anyopaque = null,
};

pub const BinaryData = extern struct {
    len: usize = 0,
    data: ?[*]u8 = null,
};

pub const MessageDescriptor = extern struct {
    magic: u32 = 0x28aaeef9,
    name: ?[*:0]const u8 = null,
    short_name: ?[*:0]const u8 = null,
    c_name: ?[*:0]const u8 = null,
    package_name: ?[*:0]const u8 = null,
    sizeof_message: usize = 0,
    n_fields: c_uint = 0,
    fields: ?*const anyopaque = null,
    fields_sorted_by_name: ?*const c_uint = null,
    n_field_ranges: c_uint = 0,
    field_ranges: ?*const anyopaque = null,
    message_init: ?*const fn (?*Message) callconv(.c) void = null,
    reserved1: ?*anyopaque = null,
    reserved2: ?*anyopaque = null,
    reserved3: ?*anyopaque = null,
};

pub const Message = extern struct {
    descriptor: ?*const MessageDescriptor = null,
    n_unknown_fields: c_uint = 0,
    unknown_fields: ?*anyopaque = null,
};

pub const WifiCountry = extern struct {
    base: Message = .{},
    cc: BinaryData = .{},
    schan: u32 = 0,
    nchan: u32 = 0,
    max_tx_power: i32 = 0,
    policy: i32 = 0,
};

pub const WifiHeApInfo = extern struct {
    base: Message = .{},
    bitmask: u32 = 0,
    bssid_index: u32 = 0,
};

pub const WifiActiveScanTime = extern struct {
    base: Message = .{},
    min: u32 = 0,
    max: u32 = 0,
};

pub const WifiScanTime = extern struct {
    base: Message = .{},
    active: ?*WifiActiveScanTime = null,
    passive: u32 = 0,
};

pub const WifiScanChannelBitmap = extern struct {
    base: Message = .{},
    ghz_2_channels: u32 = 0,
    ghz_5_channels: u32 = 0,
};

pub const WifiScanThreshold = extern struct {
    base: Message = .{},
    rssi: i32 = 0,
    authmode: i32 = 0,
    rssi_5g_adjustment: u32 = 0,
};

pub const WifiPmfConfig = extern struct {
    base: Message = .{},
    capable: c_int = 0,
    required: c_int = 0,
};

pub const WifiBssMaxIdleConfig = extern struct {
    base: Message = .{},
    period: u32 = 0,
    protected_keep_alive: c_int = 0,
};

pub const WifiInitConfig = extern struct {
    base: Message = .{},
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
    sta_disconnected_pm: c_int = 0,
    espnow_max_encrypt_num: i32 = 0,
    magic: i32 = 0,
    rx_mgmt_buf_type: i32 = 0,
    rx_mgmt_buf_num: i32 = 0,
    tx_hetb_queue_num: i32 = 0,
    dump_hesigb_enable: i32 = 0,
};

pub const WifiScanConfig = extern struct {
    base: Message = .{},
    ssid: BinaryData = .{},
    bssid: BinaryData = .{},
    channel: u32 = 0,
    show_hidden: c_int = 0,
    scan_type: i32 = 0,
    scan_time: ?*WifiScanTime = null,
    home_chan_dwell_time: u32 = 0,
    channel_bitmap: ?*WifiScanChannelBitmap = null,
};

pub const WifiApRecord = extern struct {
    base: Message = .{},
    bssid: BinaryData = .{},
    ssid: BinaryData = .{},
    primary: u32 = 0,
    second: i32 = 0,
    rssi: i32 = 0,
    authmode: i32 = 0,
    pairwise_cipher: i32 = 0,
    group_cipher: i32 = 0,
    ant: i32 = 0,
    bitmask: u32 = 0,
    country: ?*WifiCountry = null,
    he_ap: ?*WifiHeApInfo = null,
    bandwidth: u32 = 0,
    vht_ch_freq1: u32 = 0,
    vht_ch_freq2: u32 = 0,
};

pub const WifiApConfig = extern struct {
    base: Message = .{},
    ssid: BinaryData = .{},
    password: BinaryData = .{},
    ssid_len: u32 = 0,
    channel: u32 = 0,
    authmode: i32 = 0,
    ssid_hidden: u32 = 0,
    max_connection: u32 = 0,
    beacon_interval: u32 = 0,
    pairwise_cipher: i32 = 0,
    ftm_responder: c_int = 0,
    pmf_cfg: ?*WifiPmfConfig = null,
    sae_pwe_h2e: i32 = 0,
    csa_count: u32 = 0,
    dtim_period: u32 = 0,
    transition_disable: u32 = 0,
    sae_ext: u32 = 0,
    bss_max_idle_cfg: ?*WifiBssMaxIdleConfig = null,
    gtk_rekey_interval: u32 = 0,
};

pub const WifiStaConfig = extern struct {
    base: Message = .{},
    ssid: BinaryData = .{},
    password: BinaryData = .{},
    scan_method: i32 = 0,
    bssid_set: c_int = 0,
    bssid: BinaryData = .{},
    channel: u32 = 0,
    listen_interval: u32 = 0,
    sort_method: i32 = 0,
    threshold: ?*WifiScanThreshold = null,
    pmf_cfg: ?*WifiPmfConfig = null,
    bitmask: u32 = 0,
    sae_pwe_h2e: i32 = 0,
    failure_retry_cnt: u32 = 0,
    he_bitmask: u32 = 0,
    sae_h2e_identifier: BinaryData = .{},
    sae_pk_mode: u32 = 0,
};

pub const WifiConfig = extern struct {
    base: Message = .{},
    u_case: c_int = 0,
    u: extern union {
        ap: ?*WifiApConfig,
        sta: ?*WifiStaConfig,
    } = .{ .ap = null },
};

pub const WifiEventStaScanDone = extern struct {
    base: Message = .{},
    status: u32 = 0,
    number: u32 = 0,
    scan_id: u32 = 0,
};

pub const WifiEventStaConnected = extern struct {
    base: Message = .{},
    ssid: BinaryData = .{},
    ssid_len: u32 = 0,
    bssid: BinaryData = .{},
    channel: u32 = 0,
    authmode: i32 = 0,
    aid: i32 = 0,
};

pub const WifiEventStaDisconnected = extern struct {
    base: Message = .{},
    ssid: BinaryData = .{},
    ssid_len: u32 = 0,
    bssid: BinaryData = .{},
    reason: u32 = 0,
    rssi: i32 = 0,
};

pub const RpcReqGetMacAddress = extern struct { base: Message = .{}, mode: i32 = 0 };
pub const RpcRespGetMacAddress = extern struct { base: Message = .{}, mac: BinaryData = .{}, resp: i32 = 0 };
pub const RpcReqGetMode = extern struct { base: Message = .{} };
pub const RpcRespGetMode = extern struct { base: Message = .{}, mode: i32 = 0, resp: i32 = 0 };
pub const RpcReqSetMode = extern struct { base: Message = .{}, mode: i32 = 0 };
pub const RpcRespSetMode = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiInit = extern struct { base: Message = .{}, cfg: ?*WifiInitConfig = null };
pub const RpcRespWifiInit = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiDeinit = extern struct { base: Message = .{} };
pub const RpcRespWifiDeinit = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiStart = extern struct { base: Message = .{} };
pub const RpcRespWifiStart = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiStop = extern struct { base: Message = .{} };
pub const RpcRespWifiStop = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiConnect = extern struct { base: Message = .{} };
pub const RpcRespWifiConnect = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiDisconnect = extern struct { base: Message = .{} };
pub const RpcRespWifiDisconnect = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiSetConfig = extern struct { base: Message = .{}, iface: i32 = 0, cfg: ?*WifiConfig = null };
pub const RpcRespWifiSetConfig = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiGetConfig = extern struct { base: Message = .{}, iface: i32 = 0 };
pub const RpcRespWifiGetConfig = extern struct { base: Message = .{}, resp: i32 = 0, iface: i32 = 0, cfg: ?*WifiConfig = null };
pub const RpcReqWifiScanStart = extern struct { base: Message = .{}, config: ?*WifiScanConfig = null, block: c_int = 0, config_set: i32 = 0 };
pub const RpcRespWifiScanStart = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiScanStop = extern struct { base: Message = .{} };
pub const RpcRespWifiScanStop = extern struct { base: Message = .{}, resp: i32 = 0 };
pub const RpcReqWifiScanGetApNum = extern struct { base: Message = .{} };
pub const RpcRespWifiScanGetApNum = extern struct { base: Message = .{}, resp: i32 = 0, number: i32 = 0 };
pub const RpcReqWifiScanGetApRecords = extern struct { base: Message = .{}, number: i32 = 0 };
pub const RpcRespWifiScanGetApRecords = extern struct {
    base: Message = .{},
    resp: i32 = 0,
    number: i32 = 0,
    n_ap_records: usize = 0,
    ap_records: ?[*]?*WifiApRecord = null,
};
pub const RpcReqWifiStaGetApInfo = extern struct { base: Message = .{} };
pub const RpcRespWifiStaGetApInfo = extern struct { base: Message = .{}, resp: i32 = 0, ap_record: ?*WifiApRecord = null };
pub const RpcReqGetCoprocessorFwVersion = extern struct { base: Message = .{} };
pub const RpcRespGetCoprocessorFwVersion = extern struct {
    base: Message = .{},
    resp: i32 = 0,
    major1: u32 = 0,
    minor1: u32 = 0,
    patch1: u32 = 0,
    revision: i32 = 0,
    prerelease: i32 = 0,
    build: i32 = 0,
    chip_id: u32 = 0,
    idf_target: BinaryData = .{},
};
pub const RpcReqFeatureControl = extern struct { base: Message = .{}, feature: c_int = 0, command: c_int = 0, option: c_int = 0 };
pub const RpcRespFeatureControl = extern struct { base: Message = .{}, resp: i32 = 0, feature: c_int = 0, command: c_int = 0, option: c_int = 0 };
pub const RpcEventESPInit = extern struct { base: Message = .{}, init_data: BinaryData = .{}, cp_reset_reason: u32 = 0 };
pub const RpcEventHeartbeat = extern struct { base: Message = .{}, hb_num: i32 = 0 };
pub const RpcEventWifiEventNoArgs = extern struct { base: Message = .{}, resp: i32 = 0, event_id: i32 = 0 };
pub const RpcEventStaScanDone = extern struct { base: Message = .{}, resp: i32 = 0, scan_done: ?*WifiEventStaScanDone = null };
pub const RpcEventStaConnected = extern struct { base: Message = .{}, resp: i32 = 0, sta_connected: ?*WifiEventStaConnected = null };
pub const RpcEventStaDisconnected = extern struct { base: Message = .{}, resp: i32 = 0, sta_disconnected: ?*WifiEventStaDisconnected = null };
pub const RpcEventStaItwtSuspend = extern struct {
    base: Message = .{},
    resp: i32 = 0,
    status: i32 = 0,
    flow_id_bitmap: u32 = 0,
    n_actual_suspend_time_ms: usize = 0,
    actual_suspend_time_ms: ?[*]u32 = null,
};

pub const Rpc = extern struct {
    base: Message = .{},
    msg_type: c_int = 0,
    msg_id: c_int = 0,
    uid: u32 = 0,
    payload_case: c_int = 0,
    u: extern union {
        req_get_mac_address: ?*RpcReqGetMacAddress,
        req_get_wifi_mode: ?*RpcReqGetMode,
        req_set_wifi_mode: ?*RpcReqSetMode,
        req_wifi_init: ?*RpcReqWifiInit,
        req_wifi_deinit: ?*RpcReqWifiDeinit,
        req_wifi_start: ?*RpcReqWifiStart,
        req_wifi_stop: ?*RpcReqWifiStop,
        req_wifi_connect: ?*RpcReqWifiConnect,
        req_wifi_disconnect: ?*RpcReqWifiDisconnect,
        req_wifi_set_config: ?*RpcReqWifiSetConfig,
        req_wifi_get_config: ?*RpcReqWifiGetConfig,
        req_wifi_scan_start: ?*RpcReqWifiScanStart,
        req_wifi_scan_stop: ?*RpcReqWifiScanStop,
        req_wifi_scan_get_ap_num: ?*RpcReqWifiScanGetApNum,
        req_wifi_scan_get_ap_records: ?*RpcReqWifiScanGetApRecords,
        req_wifi_sta_get_ap_info: ?*RpcReqWifiStaGetApInfo,
        req_get_coprocessor_fwversion: ?*RpcReqGetCoprocessorFwVersion,
        req_feature_control: ?*RpcReqFeatureControl,
        resp_get_mac_address: ?*RpcRespGetMacAddress,
        resp_get_wifi_mode: ?*RpcRespGetMode,
        resp_set_wifi_mode: ?*RpcRespSetMode,
        resp_wifi_init: ?*RpcRespWifiInit,
        resp_wifi_deinit: ?*RpcRespWifiDeinit,
        resp_wifi_start: ?*RpcRespWifiStart,
        resp_wifi_stop: ?*RpcRespWifiStop,
        resp_wifi_connect: ?*RpcRespWifiConnect,
        resp_wifi_disconnect: ?*RpcRespWifiDisconnect,
        resp_wifi_set_config: ?*RpcRespWifiSetConfig,
        resp_wifi_get_config: ?*RpcRespWifiGetConfig,
        resp_wifi_scan_start: ?*RpcRespWifiScanStart,
        resp_wifi_scan_stop: ?*RpcRespWifiScanStop,
        resp_wifi_scan_get_ap_num: ?*RpcRespWifiScanGetApNum,
        resp_wifi_scan_get_ap_records: ?*RpcRespWifiScanGetApRecords,
        resp_wifi_sta_get_ap_info: ?*RpcRespWifiStaGetApInfo,
        resp_get_coprocessor_fwversion: ?*RpcRespGetCoprocessorFwVersion,
        resp_feature_control: ?*RpcRespFeatureControl,
        event_esp_init: ?*RpcEventESPInit,
        event_heartbeat: ?*RpcEventHeartbeat,
        event_wifi_event_no_args: ?*RpcEventWifiEventNoArgs,
        event_sta_scan_done: ?*RpcEventStaScanDone,
        event_sta_connected: ?*RpcEventStaConnected,
        event_sta_disconnected: ?*RpcEventStaDisconnected,
        event_sta_itwt_suspend: ?*RpcEventStaItwtSuspend,
        raw: ?*anyopaque,
    } = .{ .raw = null },
};

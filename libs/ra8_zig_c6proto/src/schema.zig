//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-schema ESP-Hosted RPC protobuf types, enums, and bounded value
//! containers matching pinned `common/proto/esp_hosted_rpc.proto`.
//!
//! Zero heap allocation: variable-length fields use either fixed-capacity
//! inline buffers (`BoundedBytes`, `BoundedList`) or zero-copy slices backed
//! by the caller's wire buffer (for large opaque payloads such as OTA chunks
//! and CustomRpc).

const std = @import("std");
const wire = @import("wire.zig");

/// Maximum AP records decoded inline in `Rpc_Resp_WifiScanGetApRecords`.
/// Any additional records beyond this bound are parsed and counted in
/// `truncated_count` without failing or allocating.
pub const max_scan_ap_records: usize = 16;

/// Fixed-capacity inline byte buffer (zero heap allocation).
pub fn BoundedBytes(comptime cap: usize) type {
    return struct {
        const Self = @This();
        pub const capacity: usize = cap;

        data: [cap]u8 = @splat(0),
        len: usize = 0,

        pub fn empty() Self {
            return .{};
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.data[0..self.len];
        }

        pub fn fromSlice(src: []const u8) wire.Error!Self {
            var out: Self = .{};
            try out.copyFrom(src);
            return out;
        }

        pub fn copyFrom(self: *Self, src: []const u8) wire.Error!void {
            if (src.len > cap) return error.FieldCapacityExceeded;
            @memcpy(self.data[0..src.len], src);
            if (src.len < cap) {
                @memset(self.data[src.len..], 0);
            }
            self.len = src.len;
        }

        pub fn eql(self: *const Self, other: *const Self) bool {
            return std.mem.eql(u8, self.slice(), other.slice());
        }
    };
}

/// Fixed-capacity inline list for repeated submessages (zero heap allocation).
pub fn BoundedList(comptime T: type, comptime cap: usize) type {
    return struct {
        const Self = @This();
        pub const capacity: usize = cap;

        items: [cap]T = undefined,
        len: usize = 0,
        truncated_count: u32 = 0,

        pub fn empty() Self {
            return .{ .items = undefined, .len = 0, .truncated_count = 0 };
        }

        pub fn slice(self: *const Self) []const T {
            return self.items[0..self.len];
        }

        pub fn append(self: *Self, item: T) bool {
            if (self.len >= cap) {
                self.truncated_count +|= 1;
                return false;
            }
            self.items[self.len] = item;
            self.len += 1;
            return true;
        }
    };
}

// ---------------------------------------------------------------------------
// Proto3 Enums (wire-exact ordinals from esp_hosted_rpc.proto)
// ---------------------------------------------------------------------------

pub const RpcWifiBw = enum(u32) {
    bw_invalid = 0,
    ht20 = 1,
    ht40 = 2,
    _,
};

pub const RpcWifiPowerSave = enum(u32) {
    ps_invalid = 0,
    min_modem = 1,
    max_modem = 2,
    _,
};

pub const RpcWifiSecProt = enum(u32) {
    open = 0,
    wep = 1,
    wpa_psk = 2,
    wpa2_psk = 3,
    wpa_wpa2_psk = 4,
    wpa2_enterprise = 5,
    wpa3_psk = 6,
    wpa2_wpa3_psk = 7,
    _,
};

pub const RpcStatus = enum(u32) {
    connected = 0,
    not_connected = 1,
    no_ap_found = 2,
    connection_fail = 3,
    invalid_argument = 4,
    out_of_range = 5,
    _,
};

pub const RpcType = enum(u32) {
    invalid = 0,
    req = 1,
    resp = 2,
    event = 3,
    max = 4,
    _,
};

pub const RpcFeature = enum(u32) {
    none = 0,
    bluetooth = 1,
    openthread_rcp = 2,
    _,
};

pub const RpcFeatureCommand = enum(u32) {
    none = 0,
    bt_init = 1,
    bt_deinit = 2,
    bt_enable = 3,
    bt_disable = 4,
    init = 5,
    deinit = 6,
    enable = 7,
    disable = 8,
    query = 9,
    _,
};

pub const RpcFeatureOption = enum(u32) {
    none = 0,
    bt_deinit_release_memory = 1,
    query_configured = 2,
    query_inited = 3,
    query_enabled = 4,
    query_ready = 5,
    _,
};

pub const RpcId = enum(u32) {
    invalid = 0,

    // Requests (256..397)
    req_base = 256,
    req_get_mac_address = 257,
    req_set_mac_address = 258,
    req_get_wifi_mode = 259,
    req_set_wifi_mode = 260,
    req_ota_activate = 266,
    req_wifi_set_ps = 270,
    req_wifi_get_ps = 271,
    req_ota_begin = 272,
    req_ota_write = 273,
    req_ota_end = 274,
    req_wifi_set_max_tx_power = 275,
    req_wifi_get_max_tx_power = 276,
    req_config_heartbeat = 277,
    req_wifi_init = 278,
    req_wifi_deinit = 279,
    req_wifi_start = 280,
    req_wifi_stop = 281,
    req_wifi_connect = 282,
    req_wifi_disconnect = 283,
    req_wifi_set_config = 284,
    req_wifi_get_config = 285,
    req_wifi_scan_start = 286,
    req_wifi_scan_stop = 287,
    req_wifi_scan_get_ap_num = 288,
    req_wifi_scan_get_ap_records = 289,
    req_wifi_clear_ap_list = 290,
    req_wifi_sta_get_ap_info = 294,
    req_wifi_set_channel = 301,
    req_wifi_get_channel = 302,
    req_wifi_set_country = 303,
    req_wifi_get_country = 304,
    req_wifi_sta_get_rssi = 341,
    req_get_coprocessor_fw_version = 350,
    req_wifi_scan_get_ap_record = 351,
    req_feature_control = 387,
    req_custom_rpc = 388,
    req_max = 397,

    // Responses (512..653)
    resp_base = 512,
    resp_get_mac_address = 513,
    resp_set_mac_address = 514,
    resp_get_wifi_mode = 515,
    resp_set_wifi_mode = 516,
    resp_ota_activate = 522,
    resp_wifi_set_ps = 526,
    resp_wifi_get_ps = 527,
    resp_ota_begin = 528,
    resp_ota_write = 529,
    resp_ota_end = 530,
    resp_wifi_set_max_tx_power = 531,
    resp_wifi_get_max_tx_power = 532,
    resp_config_heartbeat = 533,
    resp_wifi_init = 534,
    resp_wifi_deinit = 535,
    resp_wifi_start = 536,
    resp_wifi_stop = 537,
    resp_wifi_connect = 538,
    resp_wifi_disconnect = 539,
    resp_wifi_set_config = 540,
    resp_wifi_get_config = 541,
    resp_wifi_scan_start = 542,
    resp_wifi_scan_stop = 543,
    resp_wifi_scan_get_ap_num = 544,
    resp_wifi_scan_get_ap_records = 545,
    resp_wifi_clear_ap_list = 546,
    resp_wifi_sta_get_ap_info = 550,
    resp_wifi_set_channel = 557,
    resp_wifi_get_channel = 558,
    resp_wifi_set_country = 559,
    resp_wifi_get_country = 560,
    resp_wifi_sta_get_rssi = 597,
    resp_get_coprocessor_fw_version = 606,
    resp_wifi_scan_get_ap_record = 607,
    resp_feature_control = 643,
    resp_custom_rpc = 644,
    resp_max = 653,

    // Events (768..790)
    event_base = 768,
    event_esp_init = 769,
    event_heartbeat = 770,
    event_ap_sta_connected = 771,
    event_ap_sta_disconnected = 772,
    event_wifi_event_no_args = 773,
    event_sta_scan_done = 774,
    event_sta_connected = 775,
    event_sta_disconnected = 776,
    event_dhcp_dns_status = 777,
    event_custom_rpc = 788,
    event_mem_monitor = 789,
    event_max = 790,
    _,
};

/// Return the expected `Resp_*` ID for a given `Req_*` ID.
pub fn respIdForReq(req_id: RpcId) ?RpcId {
    return switch (req_id) {
        .req_get_mac_address => .resp_get_mac_address,
        .req_set_mac_address => .resp_set_mac_address,
        .req_get_wifi_mode => .resp_get_wifi_mode,
        .req_set_wifi_mode => .resp_set_wifi_mode,
        .req_ota_activate => .resp_ota_activate,
        .req_wifi_set_ps => .resp_wifi_set_ps,
        .req_wifi_get_ps => .resp_wifi_get_ps,
        .req_ota_begin => .resp_ota_begin,
        .req_ota_write => .resp_ota_write,
        .req_ota_end => .resp_ota_end,
        .req_wifi_set_max_tx_power => .resp_wifi_set_max_tx_power,
        .req_wifi_get_max_tx_power => .resp_wifi_get_max_tx_power,
        .req_config_heartbeat => .resp_config_heartbeat,
        .req_wifi_init => .resp_wifi_init,
        .req_wifi_deinit => .resp_wifi_deinit,
        .req_wifi_start => .resp_wifi_start,
        .req_wifi_stop => .resp_wifi_stop,
        .req_wifi_connect => .resp_wifi_connect,
        .req_wifi_disconnect => .resp_wifi_disconnect,
        .req_wifi_set_config => .resp_wifi_set_config,
        .req_wifi_get_config => .resp_wifi_get_config,
        .req_wifi_scan_start => .resp_wifi_scan_start,
        .req_wifi_scan_stop => .resp_wifi_scan_stop,
        .req_wifi_scan_get_ap_num => .resp_wifi_scan_get_ap_num,
        .req_wifi_scan_get_ap_records => .resp_wifi_scan_get_ap_records,
        .req_wifi_clear_ap_list => .resp_wifi_clear_ap_list,
        .req_wifi_sta_get_ap_info => .resp_wifi_sta_get_ap_info,
        .req_wifi_set_channel => .resp_wifi_set_channel,
        .req_wifi_get_channel => .resp_wifi_get_channel,
        .req_wifi_set_country => .resp_wifi_set_country,
        .req_wifi_get_country => .resp_wifi_get_country,
        .req_wifi_sta_get_rssi => .resp_wifi_sta_get_rssi,
        .req_get_coprocessor_fw_version => .resp_get_coprocessor_fw_version,
        .req_wifi_scan_get_ap_record => .resp_wifi_scan_get_ap_record,
        .req_feature_control => .resp_feature_control,
        .req_custom_rpc => .resp_custom_rpc,
        else => null,
    };
}

// ---------------------------------------------------------------------------
// Wi-Fi & Event Submessages
// ---------------------------------------------------------------------------

pub const WifiInitConfig = struct {
    static_rx_buf_num: i32 = 0, // 1
    dynamic_rx_buf_num: i32 = 0, // 2
    tx_buf_type: i32 = 0, // 3
    static_tx_buf_num: i32 = 0, // 4
    dynamic_tx_buf_num: i32 = 0, // 5
    cache_tx_buf_num: i32 = 0, // 6
    csi_enable: i32 = 0, // 7
    ampdu_rx_enable: i32 = 0, // 8
    ampdu_tx_enable: i32 = 0, // 9
    amsdu_tx_enable: i32 = 0, // 10
    nvs_enable: i32 = 0, // 11
    nano_enable: i32 = 0, // 12
    rx_ba_win: i32 = 0, // 13
    wifi_task_core_id: i32 = 0, // 14
    beacon_max_len: i32 = 0, // 15
    mgmt_sbuf_num: i32 = 0, // 16
    feature_caps: u64 = 0, // 17
    sta_disconnected_pm: bool = false, // 18
    espnow_max_encrypt_num: i32 = 0, // 19
    magic: i32 = 0, // 20
    rx_mgmt_buf_type: i32 = 0, // 21
    rx_mgmt_buf_num: i32 = 0, // 22
    tx_hetb_queue_num: i32 = 0, // 23
    dump_hesigb_enable: i32 = 0, // 24
};

pub const WifiCountry = struct {
    cc: BoundedBytes(4) = .{}, // 1 (3 chars + optional NUL)
    schan: u32 = 0, // 2
    nchan: u32 = 0, // 3
    max_tx_power: i32 = 0, // 4
    policy: i32 = 0, // 5
};

pub const WifiActiveScanTime = struct {
    min: u32 = 0, // 1
    max: u32 = 0, // 2
};

pub const WifiScanTime = struct {
    active: ?WifiActiveScanTime = null, // 1
    passive: u32 = 0, // 2
};

pub const WifiScanChannelBitmap = struct {
    ghz_2_channels: u32 = 0, // 1
    ghz_5_channels: u32 = 0, // 2
};

pub const WifiScanConfig = struct {
    ssid: BoundedBytes(33) = .{}, // 1
    bssid: BoundedBytes(6) = .{}, // 2
    channel: u32 = 0, // 3
    show_hidden: bool = false, // 4
    scan_type: i32 = 0, // 5
    scan_time: ?WifiScanTime = null, // 6
    home_chan_dwell_time: u32 = 0, // 7
    channel_bitmap: ?WifiScanChannelBitmap = null, // 8
};

pub const WifiHeApInfo = struct {
    bitmask: u32 = 0, // 1
    bssid_index: u32 = 0, // 2
};

pub const WifiApRecord = struct {
    bssid: BoundedBytes(6) = .{}, // 1
    ssid: BoundedBytes(33) = .{}, // 2
    primary: u32 = 0, // 3
    second: i32 = 0, // 4
    rssi: i32 = 0, // 5
    authmode: i32 = 0, // 6
    pairwise_cipher: i32 = 0, // 7
    group_cipher: i32 = 0, // 8
    ant: i32 = 0, // 9
    bitmask: u32 = 0, // 10
    country: ?WifiCountry = null, // 11
    he_ap: ?WifiHeApInfo = null, // 12
    bandwidth: u32 = 0, // 13
    vht_ch_freq1: u32 = 0, // 14
    vht_ch_freq2: u32 = 0, // 15
};

pub const WifiScanThreshold = struct {
    rssi: i32 = 0, // 1
    authmode: i32 = 0, // 2
    rssi_5g_adjustment: u32 = 0, // 3
};

pub const WifiPmfConfig = struct {
    capable: bool = false, // 1
    required: bool = false, // 2
};

pub const WifiBssMaxIdleConfig = struct {
    period: u32 = 0, // 1
    protected_keep_alive: bool = false, // 2
};

pub const WifiStaConfig = struct {
    ssid: BoundedBytes(33) = .{}, // 1
    password: BoundedBytes(65) = .{}, // 2
    scan_method: i32 = 0, // 3
    bssid_set: bool = false, // 4
    bssid: BoundedBytes(6) = .{}, // 5
    channel: u32 = 0, // 6
    listen_interval: u32 = 0, // 7
    sort_method: i32 = 0, // 8
    threshold: ?WifiScanThreshold = null, // 9
    pmf_cfg: ?WifiPmfConfig = null, // 10
    bitmask: u32 = 0, // 11
    sae_pwe_h2e: i32 = 0, // 12
    failure_retry_cnt: u32 = 0, // 13
    he_bitmask: u32 = 0, // 14
    sae_h2e_identifier: BoundedBytes(32) = .{}, // 15
    sae_pk_mode: u32 = 0, // 16
};

pub const WifiApConfig = struct {
    ssid: BoundedBytes(33) = .{}, // 1
    password: BoundedBytes(65) = .{}, // 2
    ssid_len: u32 = 0, // 3
    channel: u32 = 0, // 4
    authmode: i32 = 0, // 5
    ssid_hidden: u32 = 0, // 6
    max_connection: u32 = 0, // 7
    beacon_interval: u32 = 0, // 8
    pairwise_cipher: i32 = 0, // 9
    ftm_responder: bool = false, // 10
    pmf_cfg: ?WifiPmfConfig = null, // 11
    sae_pwe_h2e: i32 = 0, // 12
    csa_count: u32 = 0, // 13
    dtim_period: u32 = 0, // 14
    transition_disable: u32 = 0, // 15
    sae_ext: u32 = 0, // 16
    bss_max_idle_cfg: ?WifiBssMaxIdleConfig = null, // 17
    gtk_rekey_interval: u32 = 0, // 18
};

pub const WifiConfig = union(enum) {
    none,
    ap: WifiApConfig, // field 1
    sta: WifiStaConfig, // field 2
};

pub const WifiEventStaScanDone = struct {
    status: u32 = 0, // 1
    number: u32 = 0, // 2
    scan_id: u32 = 0, // 3
};

pub const WifiEventStaConnected = struct {
    ssid: BoundedBytes(33) = .{}, // 1
    ssid_len: u32 = 0, // 2
    bssid: BoundedBytes(6) = .{}, // 3
    channel: u32 = 0, // 4
    authmode: i32 = 0, // 5
    aid: i32 = 0, // 6
};

pub const WifiEventStaDisconnected = struct {
    ssid: BoundedBytes(33) = .{}, // 1
    ssid_len: u32 = 0, // 2
    bssid: BoundedBytes(6) = .{}, // 3
    reason: u32 = 0, // 4
    rssi: i32 = 0, // 5
};

// ---------------------------------------------------------------------------
// Control Command (`ctrl_cmd` / `Req_*`) Payloads
// ---------------------------------------------------------------------------

pub const CtrlCmd = union(enum) {
    get_mac_address: struct { mode: i32 = 0 },
    set_mac_address: struct { mac: BoundedBytes(18) = .{}, mode: i32 = 0 },
    get_wifi_mode: void,
    set_wifi_mode: struct { mode: i32 = 0 },
    ota_activate: void,
    wifi_set_ps: struct { ps_type: i32 = 0 },
    wifi_get_ps: void,
    ota_begin: void,
    ota_write: struct { ota_data: []const u8 = &.{} },
    ota_end: void,
    wifi_set_max_tx_power: struct { power: i32 = 0 },
    wifi_get_max_tx_power: void,
    config_heartbeat: struct { enable: bool = false, duration: i32 = 0 },
    wifi_init: struct { cfg: ?WifiInitConfig = null },
    wifi_deinit: void,
    wifi_start: void,
    wifi_stop: void,
    wifi_connect: void,
    wifi_disconnect: void,
    wifi_set_config: struct { iface: i32 = 0, cfg: ?WifiConfig = null },
    wifi_get_config: struct { iface: i32 = 0 },
    wifi_scan_start: struct { config: ?WifiScanConfig = null, block: bool = false, config_set: i32 = 0 },
    wifi_scan_stop: void,
    wifi_scan_get_ap_num: void,
    wifi_scan_get_ap_records: struct { number: i32 = 0 },
    wifi_clear_ap_list: void,
    wifi_sta_get_ap_info: void,
    wifi_set_channel: struct { primary: i32 = 0, second: i32 = 0 },
    wifi_get_channel: void,
    wifi_set_country: struct { country: ?WifiCountry = null },
    wifi_get_country: void,
    wifi_sta_get_rssi: void,
    get_coprocessor_fw_version: void,
    wifi_scan_get_ap_record: void,
    feature_control: struct {
        feature: RpcFeature = .none,
        command: RpcFeatureCommand = .none,
        option: RpcFeatureOption = .none,
    },
    custom_rpc: struct { custom_msg_id: u32 = 0, data: []const u8 = &.{} },

    pub fn rpcId(self: CtrlCmd) RpcId {
        return switch (self) {
            .get_mac_address => .req_get_mac_address,
            .set_mac_address => .req_set_mac_address,
            .get_wifi_mode => .req_get_wifi_mode,
            .set_wifi_mode => .req_set_wifi_mode,
            .ota_activate => .req_ota_activate,
            .wifi_set_ps => .req_wifi_set_ps,
            .wifi_get_ps => .req_wifi_get_ps,
            .ota_begin => .req_ota_begin,
            .ota_write => .req_ota_write,
            .ota_end => .req_ota_end,
            .wifi_set_max_tx_power => .req_wifi_set_max_tx_power,
            .wifi_get_max_tx_power => .req_wifi_get_max_tx_power,
            .config_heartbeat => .req_config_heartbeat,
            .wifi_init => .req_wifi_init,
            .wifi_deinit => .req_wifi_deinit,
            .wifi_start => .req_wifi_start,
            .wifi_stop => .req_wifi_stop,
            .wifi_connect => .req_wifi_connect,
            .wifi_disconnect => .req_wifi_disconnect,
            .wifi_set_config => .req_wifi_set_config,
            .wifi_get_config => .req_wifi_get_config,
            .wifi_scan_start => .req_wifi_scan_start,
            .wifi_scan_stop => .req_wifi_scan_stop,
            .wifi_scan_get_ap_num => .req_wifi_scan_get_ap_num,
            .wifi_scan_get_ap_records => .req_wifi_scan_get_ap_records,
            .wifi_clear_ap_list => .req_wifi_clear_ap_list,
            .wifi_sta_get_ap_info => .req_wifi_sta_get_ap_info,
            .wifi_set_channel => .req_wifi_set_channel,
            .wifi_get_channel => .req_wifi_get_channel,
            .wifi_set_country => .req_wifi_set_country,
            .wifi_get_country => .req_wifi_get_country,
            .wifi_sta_get_rssi => .req_wifi_sta_get_rssi,
            .get_coprocessor_fw_version => .req_get_coprocessor_fw_version,
            .wifi_scan_get_ap_record => .req_wifi_scan_get_ap_record,
            .feature_control => .req_feature_control,
            .custom_rpc => .req_custom_rpc,
        };
    }
};

// ---------------------------------------------------------------------------
// Control Response (`ctrl_resp` / `Resp_*`) Payloads
// ---------------------------------------------------------------------------

pub const StatusOnly = struct {
    resp: i32 = 0,
};

pub const CtrlResp = union(enum) {
    get_mac_address: struct { mac: BoundedBytes(18) = .{}, resp: i32 = 0 },
    set_mac_address: StatusOnly,
    get_wifi_mode: struct { mode: i32 = 0, resp: i32 = 0 },
    set_wifi_mode: StatusOnly,
    ota_activate: StatusOnly,
    wifi_set_ps: StatusOnly,
    wifi_get_ps: struct { resp: i32 = 0, ps_type: i32 = 0 },
    ota_begin: StatusOnly,
    ota_write: StatusOnly,
    ota_end: StatusOnly,
    wifi_set_max_tx_power: StatusOnly,
    wifi_get_max_tx_power: struct { power: i32 = 0, resp: i32 = 0 },
    config_heartbeat: StatusOnly,
    wifi_init: StatusOnly,
    wifi_deinit: StatusOnly,
    wifi_start: StatusOnly,
    wifi_stop: StatusOnly,
    wifi_connect: StatusOnly,
    wifi_disconnect: StatusOnly,
    wifi_set_config: StatusOnly,
    wifi_get_config: struct { resp: i32 = 0, iface: i32 = 0, cfg: ?WifiConfig = null },
    wifi_scan_start: StatusOnly,
    wifi_scan_stop: StatusOnly,
    wifi_scan_get_ap_num: struct { resp: i32 = 0, number: i32 = 0 },
    wifi_scan_get_ap_records: struct {
        resp: i32 = 0,
        number: i32 = 0,
        ap_records: BoundedList(WifiApRecord, max_scan_ap_records) = .empty(),
    },
    wifi_clear_ap_list: StatusOnly,
    wifi_sta_get_ap_info: struct { resp: i32 = 0, ap_record: ?WifiApRecord = null },
    wifi_set_channel: StatusOnly,
    wifi_get_channel: struct { resp: i32 = 0, primary: i32 = 0, second: i32 = 0 },
    wifi_set_country: StatusOnly,
    wifi_get_country: struct { resp: i32 = 0, country: ?WifiCountry = null },
    wifi_sta_get_rssi: struct { resp: i32 = 0, rssi: i32 = 0 },
    get_coprocessor_fw_version: struct {
        resp: i32 = 0,
        major1: u32 = 0,
        minor1: u32 = 0,
        patch1: u32 = 0,
        revision: i32 = 0,
        prerelease: i32 = 0,
        build: i32 = 0,
        chip_id: u32 = 0,
        idf_target: BoundedBytes(16) = .{},
    },
    wifi_scan_get_ap_record: struct { resp: i32 = 0, ap_record: ?WifiApRecord = null },
    feature_control: struct {
        resp: i32 = 0,
        feature: RpcFeature = .none,
        command: RpcFeatureCommand = .none,
        option: RpcFeatureOption = .none,
    },
    custom_rpc: struct { resp: i32 = 0, custom_msg_id: u32 = 0, data: []const u8 = &.{} },

    pub fn rpcId(self: CtrlResp) RpcId {
        return switch (self) {
            .get_mac_address => .resp_get_mac_address,
            .set_mac_address => .resp_set_mac_address,
            .get_wifi_mode => .resp_get_wifi_mode,
            .set_wifi_mode => .resp_set_wifi_mode,
            .ota_activate => .resp_ota_activate,
            .wifi_set_ps => .resp_wifi_set_ps,
            .wifi_get_ps => .resp_wifi_get_ps,
            .ota_begin => .resp_ota_begin,
            .ota_write => .resp_ota_write,
            .ota_end => .resp_ota_end,
            .wifi_set_max_tx_power => .resp_wifi_set_max_tx_power,
            .wifi_get_max_tx_power => .resp_wifi_get_max_tx_power,
            .config_heartbeat => .resp_config_heartbeat,
            .wifi_init => .resp_wifi_init,
            .wifi_deinit => .resp_wifi_deinit,
            .wifi_start => .resp_wifi_start,
            .wifi_stop => .resp_wifi_stop,
            .wifi_connect => .resp_wifi_connect,
            .wifi_disconnect => .resp_wifi_disconnect,
            .wifi_set_config => .resp_wifi_set_config,
            .wifi_get_config => .resp_wifi_get_config,
            .wifi_scan_start => .resp_wifi_scan_start,
            .wifi_scan_stop => .resp_wifi_scan_stop,
            .wifi_scan_get_ap_num => .resp_wifi_scan_get_ap_num,
            .wifi_scan_get_ap_records => .resp_wifi_scan_get_ap_records,
            .wifi_clear_ap_list => .resp_wifi_clear_ap_list,
            .wifi_sta_get_ap_info => .resp_wifi_sta_get_ap_info,
            .wifi_set_channel => .resp_wifi_set_channel,
            .wifi_get_channel => .resp_wifi_get_channel,
            .wifi_set_country => .resp_wifi_set_country,
            .wifi_get_country => .resp_wifi_get_country,
            .wifi_sta_get_rssi => .resp_wifi_sta_get_rssi,
            .get_coprocessor_fw_version => .resp_get_coprocessor_fw_version,
            .wifi_scan_get_ap_record => .resp_wifi_scan_get_ap_record,
            .feature_control => .resp_feature_control,
            .custom_rpc => .resp_custom_rpc,
        };
    }

    pub fn status(self: *const CtrlResp) i32 {
        return switch (self.*) {
            .get_mac_address => |v| v.resp,
            .set_mac_address => |v| v.resp,
            .get_wifi_mode => |v| v.resp,
            .set_wifi_mode => |v| v.resp,
            .ota_activate => |v| v.resp,
            .wifi_set_ps => |v| v.resp,
            .wifi_get_ps => |v| v.resp,
            .ota_begin => |v| v.resp,
            .ota_write => |v| v.resp,
            .ota_end => |v| v.resp,
            .wifi_set_max_tx_power => |v| v.resp,
            .wifi_get_max_tx_power => |v| v.resp,
            .config_heartbeat => |v| v.resp,
            .wifi_init => |v| v.resp,
            .wifi_deinit => |v| v.resp,
            .wifi_start => |v| v.resp,
            .wifi_stop => |v| v.resp,
            .wifi_connect => |v| v.resp,
            .wifi_disconnect => |v| v.resp,
            .wifi_set_config => |v| v.resp,
            .wifi_get_config => |v| v.resp,
            .wifi_scan_start => |v| v.resp,
            .wifi_scan_stop => |v| v.resp,
            .wifi_scan_get_ap_num => |v| v.resp,
            .wifi_scan_get_ap_records => |v| v.resp,
            .wifi_clear_ap_list => |v| v.resp,
            .wifi_sta_get_ap_info => |v| v.resp,
            .wifi_set_channel => |v| v.resp,
            .wifi_get_channel => |v| v.resp,
            .wifi_set_country => |v| v.resp,
            .wifi_get_country => |v| v.resp,
            .wifi_sta_get_rssi => |v| v.resp,
            .get_coprocessor_fw_version => |v| v.resp,
            .wifi_scan_get_ap_record => |v| v.resp,
            .feature_control => |v| v.resp,
            .custom_rpc => |v| v.resp,
        };
    }
};

// ---------------------------------------------------------------------------
// Control Event (`ctrl_event` / `Event_*`) Payloads
// ---------------------------------------------------------------------------

pub const CtrlEvent = union(enum) {
    esp_init: struct { init_data: []const u8 = &.{}, cp_reset_reason: u32 = 0 },
    heartbeat: struct { hb_num: i32 = 0 },
    ap_sta_connected: struct {
        resp: i32 = 0,
        mac: BoundedBytes(18) = .{},
        aid: u32 = 0,
        is_mesh_child: bool = false,
    },
    ap_sta_disconnected: struct {
        resp: i32 = 0,
        mac: BoundedBytes(18) = .{},
        aid: u32 = 0,
        is_mesh_child: bool = false,
        reason: u32 = 0,
    },
    wifi_event_no_args: struct { resp: i32 = 0, event_id: i32 = 0 },
    sta_scan_done: struct { resp: i32 = 0, scan_done: ?WifiEventStaScanDone = null },
    sta_connected: struct { resp: i32 = 0, sta_connected: ?WifiEventStaConnected = null },
    sta_disconnected: struct { resp: i32 = 0, sta_disconnected: ?WifiEventStaDisconnected = null },
    dhcp_dns_status: struct {
        iface: i32 = 0,
        net_link_up: i32 = 0,
        dhcp_up: i32 = 0,
        dhcp_ip: BoundedBytes(16) = .{},
        dhcp_nm: BoundedBytes(16) = .{},
        dhcp_gw: BoundedBytes(16) = .{},
        dns_up: i32 = 0,
        dns_ip: BoundedBytes(16) = .{},
        dns_type: i32 = 0,
        resp: i32 = 0,
    },
    custom_rpc: struct { resp: i32 = 0, custom_event_id: u32 = 0, data: []const u8 = &.{} },

    pub fn rpcId(self: CtrlEvent) RpcId {
        return switch (self) {
            .esp_init => .event_esp_init,
            .heartbeat => .event_heartbeat,
            .ap_sta_connected => .event_ap_sta_connected,
            .ap_sta_disconnected => .event_ap_sta_disconnected,
            .wifi_event_no_args => .event_wifi_event_no_args,
            .sta_scan_done => .event_sta_scan_done,
            .sta_connected => .event_sta_connected,
            .sta_disconnected => .event_sta_disconnected,
            .dhcp_dns_status => .event_dhcp_dns_status,
            .custom_rpc => .event_custom_rpc,
        };
    }
};

/// Top-level `message Rpc` oneof payload.
pub const RpcPayload = union(enum) {
    none,
    cmd: CtrlCmd,
    resp: CtrlResp,
    event: CtrlEvent,
    /// Forward-compatible capture for unmodelled oneof payload fields (`>= 257`).
    unknown: struct {
        field_number: u29,
        raw: []const u8,
    },
};

/// Top-level `message Rpc` envelope matching `esp_hosted_rpc.proto`.
pub const RpcMessage = struct {
    msg_type: RpcType = .invalid,
    msg_id: RpcId = .invalid,
    uid: u32 = 0,
    payload: RpcPayload = .none,

    pub fn initCmd(uid: u32, cmd: CtrlCmd) RpcMessage {
        return .{
            .msg_type = .req,
            .msg_id = cmd.rpcId(),
            .uid = uid,
            .payload = .{ .cmd = cmd },
        };
    }

    pub fn initResp(uid: u32, resp: CtrlResp) RpcMessage {
        return .{
            .msg_type = .resp,
            .msg_id = resp.rpcId(),
            .uid = uid,
            .payload = .{ .resp = resp },
        };
    }

    pub fn initEvent(uid: u32, event: CtrlEvent) RpcMessage {
        return .{
            .msg_type = .event,
            .msg_id = event.rpcId(),
            .uid = uid,
            .payload = .{ .event = event },
        };
    }
};

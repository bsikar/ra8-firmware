//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for `tests/wireless/tests/*.zig`,
//! replacing C header imports (`translate_c`) with canonical `fw_core`,
//! `host_common_compat`, `ra8_c6proto`, and exact C-ABI declarations.

const common = @import("host_common_compat");
const c6proto = @import("ra8_c6proto");

// ---- Shared error codes & fake MMAP ----------------------------------------
pub const ra8_err_t = common.ra8_err_t;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_fail = common.k_ra8_fail;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_timeout = common.k_ra8_err_timeout;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_exists = common.k_ra8_err_exists;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_access_denied = common.k_ra8_err_access_denied;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_hw_error = common.k_ra8_err_hw_error;
pub const k_ra8_err_spi_error = common.k_ra8_err_spi_error;
pub const k_ra8_err_protocol_error = common.k_ra8_err_protocol_error;
pub const k_ra8_err_checksum_mismatch = common.k_ra8_err_checksum_mismatch;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;

// ---- Net PAL (`ra8_net_pal.h`) ---------------------------------------------
pub const k_ra8_net_pal_mac_addr_len: u16 = 6;
pub const k_ra8_net_pal_mtu: u16 = 1500;
pub const k_ra8_net_pal_frame_max: u16 = 1518;

pub const ra8_net_pal_link_state_t = u8;
pub const k_ra8_net_pal_link_down: ra8_net_pal_link_state_t = 0;
pub const k_ra8_net_pal_link_up: ra8_net_pal_link_state_t = 1;

pub const ra8_net_pal_mac_t = extern struct {
    bytes: [k_ra8_net_pal_mac_addr_len]u8 = @splat(0),
};

pub extern fn ra8_net_pal_init(mac: ?*const ra8_net_pal_mac_t) callconv(.c) ra8_err_t;
pub extern fn ra8_net_pal_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_net_pal_link_status(out_state: ?*ra8_net_pal_link_state_t) callconv(.c) ra8_err_t;
pub extern fn ra8_net_pal_send_frame(frame: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_net_pal_recv_frame(out_buf: [*c]u8, inout_len: ?*u16) callconv(.c) ra8_err_t;

// ---- TLS (`fw_tls.h`) ------------------------------------------------------
pub const k_ra8_tls_max_sessions: u8 = 4;
pub const k_ra8_tls_cipher_name_cap: u8 = 48;
pub const k_ra8_tls_ipv4_hdr_bytes: u16 = 20;
pub const k_ra8_tls_tcp_hdr_bytes: u16 = 20;
pub const k_ra8_tls_mtu_min: u16 = 128;
pub const k_ra8_tls_mss_min: u16 = 64;

pub const fw_tls_verify_mode_t = u8;
pub const k_ra8_tls_verify_default: fw_tls_verify_mode_t = 0;
pub const k_ra8_tls_verify_none: fw_tls_verify_mode_t = 1;
pub const k_ra8_tls_verify_optional: fw_tls_verify_mode_t = 2;
pub const k_ra8_tls_verify_required: fw_tls_verify_mode_t = 3;

pub const fw_tls_transport_send_fn = ?*const fn (?*anyopaque, [*c]const u8, usize, [*c]usize) callconv(.c) ra8_err_t;
pub const fw_tls_transport_recv_fn = ?*const fn (?*anyopaque, [*c]u8, usize, [*c]usize) callconv(.c) ra8_err_t;

pub const fw_tls_transport_t = extern struct {
    send: fw_tls_transport_send_fn = null,
    recv: fw_tls_transport_recv_fn = null,
    ctx: ?*anyopaque = null,
};

pub const fw_tls_session_cfg_t = extern struct {
    transport: fw_tls_transport_t = .{},
    server_name: [*c]const u8 = null,
    verify_mode: fw_tls_verify_mode_t = 0,
    ca_pem: [*c]const u8 = null,
    ca_pem_len: usize = 0,
};

pub const struct_fw_tls_session_handle = opaque {};
pub const fw_tls_session_t = ?*struct_fw_tls_session_handle;

pub extern fn fw_tls_global_init() callconv(.c) ra8_err_t;
pub extern fn fw_tls_global_deinit() callconv(.c) ra8_err_t;
pub extern fn fw_tls_session_open(out_session: ?*fw_tls_session_t, cfg: ?*const fw_tls_session_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_tls_session_close(session: fw_tls_session_t) callconv(.c) ra8_err_t;
pub extern fn fw_tls_handshake(session: fw_tls_session_t) callconv(.c) ra8_err_t;
pub extern fn fw_tls_send(session: fw_tls_session_t, buf: [*c]const u8, len: usize, out_sent: ?*usize) callconv(.c) ra8_err_t;
pub extern fn fw_tls_recv(session: fw_tls_session_t, buf: [*c]u8, len: usize, out_received: ?*usize) callconv(.c) ra8_err_t;
pub extern fn fw_tls_get_cipher_suite(session: fw_tls_session_t, out_id: ?*u16, out_name: [*c]u8, name_cap: usize) callconv(.c) ra8_err_t;
pub extern fn fw_tls_get_verify_result(session: fw_tls_session_t, out_flags: ?*u32) callconv(.c) ra8_err_t;
pub extern fn fw_tls_mss_clamp(mtu: u16, out_mss: ?*u16) callconv(.c) ra8_err_t;

// ---- ESP-Hosted / Protobuf-C / IDF Compat (`ra8_c6proto`) ------------------
pub const ESP_OK: i32 = 0;
pub const ESP_FAIL: i32 = -1;
pub const ESP_ERR_NO_MEM: i32 = 0x101;
pub const ESP_ERR_INVALID_ARG: i32 = 0x102;
pub const ESP_ERR_INVALID_STATE: i32 = 0x103;
pub const ESP_ERR_INVALID_SIZE: i32 = 0x104;
pub const ESP_ERR_NOT_FOUND: i32 = 0x105;
pub const ESP_ERR_NOT_SUPPORTED: i32 = 0x106;
pub const ESP_ERR_TIMEOUT: i32 = 0x107;
pub const ESP_ERR_INVALID_RESPONSE: i32 = 0x108;
pub const ESP_ERR_INVALID_CRC: i32 = 0x109;
pub const ESP_ERR_INVALID_VERSION: i32 = 0x10A;
pub const ESP_ERR_INVALID_MAC: i32 = 0x10B;
pub const ESP_ERR_NOT_FINISHED: i32 = 0x10C;
pub const ESP_ERR_NOT_ALLOWED: i32 = 0x10D;

pub const ESP_STA_IF: c_uint = @backingInt(c6proto.IfType.sta);
pub const ESP_AP_IF: c_uint = @backingInt(c6proto.IfType.ap);
pub const ESP_SERIAL_IF: c_uint = @backingInt(c6proto.IfType.serial);
pub const ESP_PRIV_IF: c_uint = @backingInt(c6proto.IfType.priv);
pub const ESP_MAX_IF: c_uint = @backingInt(c6proto.IfType.max);

pub const ESP_PRIV_EVENT_INIT: c_uint = c6proto.PrivInit.event_init;
pub const ESP_PRIV_CAPABILITY: c_uint = 0x11;
pub const ESP_PRIV_FIRMWARE_CHIP_ID: c_uint = 0x12;
pub const ESP_PRIV_TEST_RAW_TP: c_uint = 0x13;
pub const ESP_PRIV_RX_Q_SIZE: c_uint = 0x14;
pub const ESP_PRIV_TX_Q_SIZE: c_uint = 0x15;
pub const ESP_PRIV_CAP_EXT: c_uint = 0x16;
pub const ESP_PRIV_FIRMWARE_VERSION: c_uint = 0x17;

pub const HOST_CAPABILITIES: c_uint = @backingInt(c6proto.PrivInit.Tag.host_capabilities);
pub const RCVD_ESP_FIRMWARE_CHIP_ID: c_uint = @backingInt(c6proto.PrivInit.Tag.chip_id);
pub const SLV_CONFIG_TEST_RAW_TP: c_uint = @backingInt(c6proto.PrivInit.Tag.test_raw_tp);
pub const SLV_CONFIG_THROTTLE_HIGH_THRESHOLD: c_uint = @backingInt(c6proto.PrivInit.Tag.throttle_high);
pub const SLV_CONFIG_THROTTLE_LOW_THRESHOLD: c_uint = @backingInt(c6proto.PrivInit.Tag.throttle_low);

pub const RPC_TYPE__Req: c_int = @intCast(@backingInt(c6proto.RpcType.req));
pub const RPC__PAYLOAD_EVENT_ESP_INIT: c_int = 769;

pub const RPC_ID__Req_GetMACAddress: c_int = @intCast(@backingInt(c6proto.RpcId.req_get_mac_address));
pub const RPC_ID__Req_SetWifiMode: c_int = @intCast(@backingInt(c6proto.RpcId.req_set_wifi_mode));
pub const RPC_ID__Req_WifiInit: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_init));
pub const RPC_ID__Req_WifiDeinit: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_deinit));
pub const RPC_ID__Req_WifiStart: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_start));
pub const RPC_ID__Req_WifiStop: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_stop));
pub const RPC_ID__Req_WifiConnect: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_connect));
pub const RPC_ID__Req_WifiDisconnect: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_disconnect));
pub const RPC_ID__Req_WifiSetConfig: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_set_config));
pub const RPC_ID__Req_WifiScanStart: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_scan_start));
pub const RPC_ID__Req_WifiScanGetApNum: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_scan_get_ap_num));
pub const RPC_ID__Req_WifiScanGetApRecords: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_scan_get_ap_records));
pub const RPC_ID__Req_WifiStaGetApInfo: c_int = @intCast(@backingInt(c6proto.RpcId.req_wifi_sta_get_ap_info));
pub const RPC_ID__Req_GetCoprocessorFwVersion: c_int = @intCast(@backingInt(c6proto.RpcId.req_get_coprocessor_fw_version));
pub const RPC_ID__Req_FeatureControl: c_int = @intCast(@backingInt(c6proto.RpcId.req_feature_control));

pub const ProtobufCAllocator = extern struct {
    alloc: ?*const fn (?*anyopaque, usize) callconv(.c) ?*anyopaque = null,
    free: ?*const fn (?*anyopaque, ?*anyopaque) callconv(.c) void = null,
    allocator_data: ?*anyopaque = null,
};

pub const ProtobufCBinaryData = extern struct {
    len: usize = 0,
    data: [*c]u8 = null,
};

pub const ProtobufCMessage = extern struct {
    descriptor: ?*const anyopaque = null,
    n_unknown_fields: c_uint = 0,
    unknown_fields: ?*anyopaque = null,
};

pub const RpcEventESPInit = extern struct {
    base: ProtobufCMessage = .{},
    init_data: ProtobufCBinaryData = .{},
    cp_reset_reason: u32 = 0,
};

pub const RpcReqGetMode = extern struct {
    base: ProtobufCMessage = .{},
};

pub const RpcEventStaItwtSuspend = extern struct {
    base: ProtobufCMessage = .{},
    resp: i32 = 0,
    status: i32 = 0,
    flow_id_bitmap: u32 = 0,
    n_actual_suspend_time_ms: usize = 0,
    actual_suspend_time_ms: [*c]u32 = null,
};

pub const Rpc = extern struct {
    base: ProtobufCMessage = .{},
    msg_type: c_int = 0,
    msg_id: c_int = 0,
    uid: u32 = 0,
    payload_case: c_int = 0,
    unnamed_0: extern union {
        raw: ?*anyopaque,
        event_esp_init: ?*RpcEventESPInit,
    } = .{ .raw = null },
};

pub extern fn rpc__init(message: ?*Rpc) callconv(.c) void;
pub extern fn rpc__event__espinit__init(message: ?*RpcEventESPInit) callconv(.c) void;
pub extern fn rpc__unpack(allocator: ?*ProtobufCAllocator, len: usize, data: [*c]const u8) callconv(.c) ?*Rpc;
pub extern fn rpc__free_unpacked(message: ?*Rpc, allocator: ?*ProtobufCAllocator) callconv(.c) void;
pub extern fn rpc__req__get_mode__unpack(allocator: ?*ProtobufCAllocator, len: usize, data: [*c]const u8) callconv(.c) ?*RpcReqGetMode;
pub extern fn rpc__req__get_mode__free_unpacked(message: ?*RpcReqGetMode, allocator: ?*ProtobufCAllocator) callconv(.c) void;
pub extern fn rpc__event__sta_itwt_suspend__unpack(allocator: ?*ProtobufCAllocator, len: usize, data: [*c]const u8) callconv(.c) ?*RpcEventStaItwtSuspend;
pub extern fn rpc__event__sta_itwt_suspend__free_unpacked(message: ?*RpcEventStaItwtSuspend, allocator: ?*ProtobufCAllocator) callconv(.c) void;

// ---- fw_c6link (`fw_c6link.h`, `fw_c6link_wifi.h`, `fw_c6link_internal.h`) --
pub const k_ra8_c6link_frame_bytes: u16 = 1600;
pub const k_ra8_c6link_header_bytes: u16 = 12;
pub const k_ra8_c6link_max_payload: u16 = 1588;
pub const k_ra8_c6link_hci_max_packet: u16 = k_ra8_c6link_max_payload + 1;
pub const k_ra8_c6link_mac_bytes: u16 = 6;
pub const k_ra8_c6link_ssid_max: u16 = 32;
pub const k_ra8_c6link_dma_align: u16 = 64;
pub const k_ra8_c6link_arena_min: u16 = 2048;

pub const k_ra8_c6link_hs_wait_ms: u16 = 200;
pub const k_ra8_c6link_hs_poll_ms: u16 = 1;
pub const k_ra8_c6link_hs_giveup: u16 = 3;
pub const k_ra8_c6link_gap_ms: u16 = 2;
pub const k_ra8_c6link_rpc_transfers: u16 = 64;
pub const k_ra8_c6link_announce_transfers: u16 = 8;
pub const k_ra8_c6link_ready_attempts: u16 = 2;

pub const k_ra8_c6link_pass_max: u8 = 64;
pub const k_ra8_c6link_channel_max: u8 = 14;

pub const k_ra8_c6link_caps_bytes: u8 = 17;

pub const k_ra8_c6link_tlv_t_epname: u16 = 0x01;
pub const k_ra8_c6link_tlv_t_data: u16 = 0x02;
pub const k_ra8_c6link_tlv_type: u16 = 0;
pub const k_ra8_c6link_tlv_len_lo: u16 = 1;
pub const k_ra8_c6link_tlv_len_hi: u16 = 2;
pub const k_ra8_c6link_tlv_value: u16 = 3;
pub const k_ra8_c6link_tlv_ep_len: u16 = c6proto.SerialTlv.ep_len;
pub const k_ra8_c6link_tlv_overhead: u16 = c6proto.SerialTlv.overhead;

pub const fw_c6link_event_kind_t = u8;
pub const k_ra8_c6link_event_boot: fw_c6link_event_kind_t = 0;
pub const k_ra8_c6link_event_sta_connected: fw_c6link_event_kind_t = 1;
pub const k_ra8_c6link_event_sta_disconnected: fw_c6link_event_kind_t = 2;
pub const k_ra8_c6link_event_wifi: fw_c6link_event_kind_t = 3;
pub const k_ra8_c6link_event_scan_done: fw_c6link_event_kind_t = 4;

pub const fw_c6link_frame_class_t = u8;
pub const k_ra8_c6link_frame_data: fw_c6link_frame_class_t = 0;
pub const k_ra8_c6link_frame_idle: fw_c6link_frame_class_t = 1;
pub const k_ra8_c6link_frame_malformed: fw_c6link_frame_class_t = 2;
pub const k_ra8_c6link_frame_bad_checksum: fw_c6link_frame_class_t = 3;

pub const fw_c6link_transport_t = extern struct {
    transfer: ?*const fn (?*anyopaque, [*c]const u8, [*c]u8, u16) callconv(.c) ra8_err_t = null,
    handshake_active: ?*const fn (?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const fw_c6link_mac_t = extern struct {
    octet: [k_ra8_c6link_mac_bytes]u8 = @splat(0),
};

pub const fw_c6link_fw_version_t = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [16]u8 = @splat(0),
    target_len: u8 = 0,
};

pub const fw_c6link_event_t = extern struct {
    kind: fw_c6link_event_kind_t = 0,
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    reason: u16 = 0,
    wifi_event_id: i32 = 0,
    reset_reason: u32 = 0,
    bssid: fw_c6link_mac_t = .{},
    ssid: [k_ra8_c6link_ssid_max + 1]u8 = @splat(0),
};

pub const fw_c6link_fault_t = extern struct {
    rpc_id: u32 = 0,
    resp: i32 = 0,
};

pub const fw_c6link_stats_t = extern struct {
    transfers: u16 = 0,
    data: u16 = 0,
    idle: u16 = 0,
    bad_checksum: u16 = 0,
    malformed: u16 = 0,
    rpc_in: u16 = 0,
    events: u16 = 0,
    eth_in: u16 = 0,
    undecodable: u16 = 0,
    unrouted: u16 = 0,
    hs_timeouts: u16 = 0,
};

pub const fw_c6link_event_cb_t = ?*const fn (?*anyopaque, [*c]const fw_c6link_event_t) callconv(.c) void;
pub const fw_c6link_rx_cb_t = ?*const fn (?*anyopaque, [*c]const u8, u16) callconv(.c) void;
pub const fw_c6link_take_fn_t = ?*const fn (?*anyopaque, ?*const anyopaque) callconv(.c) ra8_err_t;

pub const fw_c6link_cfg_t = extern struct {
    transport: fw_c6link_transport_t = .{},
    arena: [*c]u8 = null,
    arena_bytes: u32 = 0,
    event_cb: fw_c6link_event_cb_t = null,
    rx_cb: fw_c6link_rx_cb_t = null,
    cb_ctx: ?*anyopaque = null,
};

pub const fw_c6link_wait_t = extern struct {
    uid: u32 = 0,
    resp_id: u32 = 0,
    take: fw_c6link_take_fn_t = null,
    take_ctx: ?*anyopaque = null,
    result: ra8_err_t = 0,
    armed: bool = false,
    satisfied: bool = false,
};

pub const fw_c6link_t = extern struct {
    transport: fw_c6link_transport_t align(k_ra8_c6link_dma_align) = .{},
    event_cb: fw_c6link_event_cb_t = null,
    rx_cb: fw_c6link_rx_cb_t = null,
    cb_ctx: ?*anyopaque = null,
    arena: [*c]u8 = null,
    arena_bytes: u32 = 0,
    arena_used: u32 = 0,
    arena_last: u32 = 0,
    next_uid: u32 = 0,
    wait: fw_c6link_wait_t = .{},
    fault: fw_c6link_fault_t = .{},
    stats: [*c]fw_c6link_stats_t = null,
    tx: [k_ra8_c6link_frame_bytes]u8 align(k_ra8_c6link_dma_align) = @splat(0),
    rx: [k_ra8_c6link_frame_bytes]u8 align(k_ra8_c6link_dma_align) = @splat(0),
    hci_rx_cb: fw_c6link_rx_cb_t = null,
    hci_ctx: ?*anyopaque = null,
    tx_len: u16 = 0,
    tx_if: u8 = 0,
    tx_pkt_type: u8 = 0,
    open: bool = false,
    boot_seen: bool = false,
    scan_done: bool = false,
};

pub const fw_c6link_sta_cfg_t = extern struct {
    ssid: [k_ra8_c6link_ssid_max + 1]u8 = @splat(0),
    pass: [k_ra8_c6link_pass_max + 1]u8 = @splat(0),
    bssid: fw_c6link_mac_t = .{},
    ssid_len: u8 = 0,
    pass_len: u8 = 0,
    channel: u8 = 0,
    bssid_set: bool = false,
};

pub const fw_c6link_ap_info_t = extern struct {
    bssid: fw_c6link_mac_t = .{},
    ssid: [k_ra8_c6link_ssid_max + 1]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

pub const fw_c6link_rx_view_t = extern struct {
    offset: u16 = 0,
    len: u16 = 0,
    if_type: u8 = 0,
    if_num: u8 = 0,
};

pub const fw_c6link_take_ctx_t = extern struct {
    link: ?*fw_c6link_t = null,
    out: ?*anyopaque = null,
    rpc_id: u32 = 0,
};

pub extern fn fw_c6link_open(link: ?*fw_c6link_t, cfg: ?*const fw_c6link_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_close(link: ?*fw_c6link_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_is_open(link: ?*const fw_c6link_t) callconv(.c) bool;
pub extern fn fw_c6link_poll(link: ?*fw_c6link_t, max_transactions: u16, stats: ?*fw_c6link_stats_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_await_ready(link: ?*fw_c6link_t, max_transactions: u16, out: ?*fw_c6link_fw_version_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_fw_version(link: ?*fw_c6link_t, out: ?*fw_c6link_fw_version_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_eth_send(link: ?*fw_c6link_t, frame: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_set_hci_rx(link: ?*fw_c6link_t, cb: fw_c6link_rx_cb_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_hci_send(link: ?*fw_c6link_t, h4_pkt: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_last_fault(link: ?*const fw_c6link_t, out: ?*fw_c6link_fault_t) callconv(.c) ra8_err_t;

pub extern fn fw_c6link_sta_cfg_set(cfg: ?*fw_c6link_sta_cfg_t, ssid: [*c]const u8, pass: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_start(link: ?*fw_c6link_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_stop(link: ?*fw_c6link_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_join(link: ?*fw_c6link_t, cfg: ?*const fw_c6link_sta_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_leave(link: ?*fw_c6link_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_mac(link: ?*fw_c6link_t, out: ?*fw_c6link_mac_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_ap_info(link: ?*fw_c6link_t, out: ?*fw_c6link_ap_info_t) callconv(.c) ra8_err_t;
pub extern fn fw_c6link_wifi_scan(link: ?*fw_c6link_t, out: [*c]fw_c6link_ap_info_t, max: u16, count: ?*u16) callconv(.c) ra8_err_t;

pub extern fn priv_c6link_arena_alloc(ctx: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque;
pub extern fn priv_c6link_arena_free(ctx: ?*anyopaque, pointer: ?*anyopaque) callconv(.c) void;
pub extern fn priv_c6link_arena_reset(link: ?*fw_c6link_t) callconv(.c) void;
pub extern fn priv_c6link_arena_bind(out: ?*ProtobufCAllocator, link: ?*fw_c6link_t) callconv(.c) void;
pub extern fn priv_c6link_frame_filler(tx: [*c]u8) callconv(.c) void;
pub extern fn priv_c6link_frame_seal(tx: [*c]u8, if_type: u8, if_num: u8, len: u16) callconv(.c) void;
pub extern fn priv_c6link_frame_classify(rx: [*c]u8, view: ?*fw_c6link_rx_view_t) callconv(.c) fw_c6link_frame_class_t;
pub extern fn priv_c6link_caps(out: [*c]u8, cap: u8) callconv(.c) u8;
pub extern fn priv_c6link_tlv_open(out: [*c]u8, cap: u16, proto_len: u16, body_at: ?*u16) callconv(.c) ra8_err_t;
pub extern fn priv_c6link_tlv_body(payload: [*c]const u8, len: u16, proto_len: ?*u16) callconv(.c) [*c]const u8;
pub extern fn priv_c6link_take_resp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) ra8_err_t;
pub extern fn priv_c6link_bare_req(link: ?*fw_c6link_t, req_id: u32) callconv(.c) ra8_err_t;
pub extern fn priv_c6link_rpc_call(link: ?*fw_c6link_t, req: ?*Rpc, resp_id: u32, take: fw_c6link_take_fn_t, take_ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn priv_c6link_rpc_consume(link: ?*fw_c6link_t, payload: [*c]const u8, len: u16) callconv(.c) bool;
pub extern fn priv_c6link_resp(link: ?*fw_c6link_t, rpc_id: u32, resp: i32) callconv(.c) ra8_err_t;
pub extern fn priv_c6link_pump(link: ?*fw_c6link_t, max_transactions: u16, stats: ?*fw_c6link_stats_t) callconv(.c) ra8_err_t;
pub extern fn priv_c6link_dispatch(link: ?*fw_c6link_t, view: ?*const fw_c6link_rx_view_t) callconv(.c) bool;
pub extern fn priv_c6link_emit(link: ?*fw_c6link_t, ev: ?*const fw_c6link_event_t) callconv(.c) void;
pub extern fn priv_c6link_copy_str(dst: [*c]u8, cap: u8, src: ?*const ProtobufCBinaryData) callconv(.c) u8;
pub extern fn priv_c6link_copy_mac(dst: ?*fw_c6link_mac_t, src: ?*const ProtobufCBinaryData) callconv(.c) bool;

// ---- fw_wifi (`fw_wifi.h`, `fw_wifi_backend.h`, `fw_wifi_c6link.h`) --------
pub const k_ra8_wifi_mac_bytes: u8 = 6;
pub const k_ra8_wifi_ssid_max: u8 = 32;
pub const k_ra8_wifi_join_polls: u16 = 200;
pub const k_ra8_wifi_poll_gap_ms: u16 = 50;

pub const fw_wifi_state_t = u8;
pub const k_ra8_wifi_state_down: fw_wifi_state_t = 0;
pub const k_ra8_wifi_state_associating: fw_wifi_state_t = 1;
pub const k_ra8_wifi_state_associated: fw_wifi_state_t = 2;
pub const k_ra8_wifi_state_ip_bound: fw_wifi_state_t = 3;

pub const fw_wifi_link_t = u8;
pub const k_ra8_wifi_link_down: fw_wifi_link_t = 0;
pub const k_ra8_wifi_link_up: fw_wifi_link_t = 1;

pub const fw_wifi_mac_t = extern struct {
    octet: [k_ra8_wifi_mac_bytes]u8 = @splat(0),
};

pub const fw_wifi_lease_t = extern struct {
    ip: u32 = 0,
    mask: u32 = 0,
    gateway: u32 = 0,
    dhcp_server: u32 = 0,
    bound: bool = false,
};

pub const fw_wifi_ap_t = extern struct {
    bssid: fw_wifi_mac_t = .{},
    ssid: [k_ra8_wifi_ssid_max + 1]u8 = @splat(0),
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    authmode: i32 = 0,
};

pub const fw_wifi_status_t = extern struct {
    state: fw_wifi_state_t = 0,
    associated: bool = false,
    ip_bound: bool = false,
    rssi: i8 = 0,
    ip: fw_wifi_lease_t = .{},
};

pub const fw_wifi_ip_bind_fn = ?*const fn (?*anyopaque, ?*const fw_wifi_mac_t, ?*fw_wifi_lease_t) callconv(.c) ra8_err_t;

pub const fw_wifi_backend_t = extern struct {
    open: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    close: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    radio_up: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    radio_down: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    join: ?*const fn (?*anyopaque, [*c]const u8, [*c]const u8) callconv(.c) ra8_err_t = null,
    leave: ?*const fn (?*anyopaque) callconv(.c) ra8_err_t = null,
    service: ?*const fn (?*anyopaque, ?*fw_wifi_link_t) callconv(.c) ra8_err_t = null,
    get_mac: ?*const fn (?*anyopaque, ?*fw_wifi_mac_t) callconv(.c) ra8_err_t = null,
    get_ap: ?*const fn (?*anyopaque, ?*fw_wifi_ap_t) callconv(.c) ra8_err_t = null,
    scan: ?*const fn (?*anyopaque, [*c]fw_wifi_ap_t, u16, ?*u16) callconv(.c) ra8_err_t = null,
    idle: ?*const fn (?*anyopaque, u16) callconv(.c) void = null,
};

pub const fw_wifi_cfg_t = extern struct {
    backend: ?*const fw_wifi_backend_t = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: fw_wifi_ip_bind_fn = null,
    ip_ctx: ?*anyopaque = null,
};

pub const fw_wifi_t = extern struct {
    backend: ?*const fw_wifi_backend_t = null,
    backend_ctx: ?*anyopaque = null,
    ip_bind: fw_wifi_ip_bind_fn = null,
    ip_ctx: ?*anyopaque = null,
    mac: fw_wifi_mac_t = .{},
    lease: fw_wifi_lease_t = .{},
    state: fw_wifi_state_t = 0,
    rssi: i8 = 0,
    open: bool = false,
    radio_on: bool = false,
    mac_valid: bool = false,
};

pub const fw_wifi_c6link_cfg_t = extern struct {
    link: ?*fw_c6link_t = null,
    transport: fw_c6link_transport_t = .{},
    arena: [*c]u8 = null,
    arena_bytes: u32 = 0,
    rx_cb: fw_c6link_rx_cb_t = null,
};

pub const fw_wifi_c6link_t = extern struct {
    link: ?*fw_c6link_t = null,
    transport: fw_c6link_transport_t = .{},
    arena: [*c]u8 = null,
    arena_bytes: u32 = 0,
    rx_cb: fw_c6link_rx_cb_t = null,
    connected: bool = false,
    disconnected: bool = false,
    reason: u16 = 0,
};

pub extern const k_ra8_wifi_backend_c6link: fw_wifi_backend_t;
pub extern fn fw_wifi_c6link_setup(self: ?*fw_wifi_c6link_t, cfg: ?*const fw_wifi_c6link_cfg_t, out_wcfg: ?*fw_wifi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_init(wifi: ?*fw_wifi_t, cfg: ?*const fw_wifi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_deinit(wifi: ?*fw_wifi_t) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_connect(wifi: ?*fw_wifi_t, ssid: [*c]const u8, psk: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_disconnect(wifi: ?*fw_wifi_t) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_wait_ip(wifi: ?*fw_wifi_t, out: ?*fw_wifi_lease_t) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_status(wifi: ?*const fw_wifi_t, out: ?*fw_wifi_status_t) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_poll(wifi: ?*fw_wifi_t, out: ?*fw_wifi_link_t) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_get_ap(wifi: ?*fw_wifi_t, out: ?*fw_wifi_ap_t) callconv(.c) ra8_err_t;
pub extern fn fw_wifi_scan(wifi: ?*fw_wifi_t, out: [*c]fw_wifi_ap_t, max: u16, count: ?*u16) callconv(.c) ra8_err_t;

// ---- BLE & NimBLE (`ra8_ble.h`, `ble_hci_*.h`, `nimble_npl*.h`) ------------
pub const ra8_ble_config_t = extern struct {
    use_external_osc: u8 = 0,
    deep_sleep_enable: u8 = 0,
};

pub const ra8_ble_event_fn_t = ?*const fn (?*anyopaque, u8, [*c]const u8, u8) callconv(.c) void;
pub const ra8_ble_acl_fn_t = ?*const fn (?*anyopaque, u16, [*c]const u8, u16) callconv(.c) void;

pub extern fn ra8_ble_open(cfg: ?*const ra8_ble_config_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_close() callconv(.c) ra8_err_t;
pub extern fn ra8_ble_hci_send_acl_data(handle: u16, payload: [*c]const u8, len: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_attach_event_handler(fn_cb: ra8_ble_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_attach_acl_handler(fn_cb: ra8_ble_acl_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_dispatch() callconv(.c) ra8_err_t;
pub extern fn ra8_ble_set_random_address(addr: [*c]const u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_set_advertising_data(data: [*c]const u8, len: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_set_advertising_enable(enable: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ble_scan_start(active: u8, interval: u16, window: u16) callconv(.c) ra8_err_t;

pub extern fn ble_hci_c6link_init(link: ?*fw_c6link_t) callconv(.c) ra8_err_t;
pub extern fn ble_hci_c6link_deinit() callconv(.c) ra8_err_t;
pub extern fn ble_hci_c6link_is_bound() callconv(.c) bool;
pub extern fn ble_hci_ra8_ble_dispatch() callconv(.c) ra8_err_t;

pub const ble_npl_time_t = u32;
pub const ble_npl_stime_t = i32;
pub const k_nimble_host_evq_cap: u16 = 64;

pub const ble_npl_error_t = c_uint;
pub const BLE_NPL_OK: ble_npl_error_t = 0;
pub const BLE_NPL_INVALID_PARAM: ble_npl_error_t = 3;
pub const BLE_NPL_TIMEOUT: ble_npl_error_t = 6;

pub const ble_npl_event_fn = fn (?*struct_ble_npl_event) callconv(.c) void;

pub const struct_ble_npl_event = extern struct {
    queued: u8 = 0,
    @"fn": ?*const ble_npl_event_fn = null,
    arg: ?*anyopaque = null,
};

pub const struct_ble_npl_eventq = extern struct {
    ring: [k_nimble_host_evq_cap]?*struct_ble_npl_event = @splat(null),
    head: u16 = 0,
    tail: u16 = 0,
    count: u16 = 0,
};

pub const struct_ble_npl_callout = extern struct {
    evq: ?*struct_ble_npl_eventq = null,
    ev: struct_ble_npl_event = .{},
    ticks: ble_npl_time_t = 0,
    active: bool = false,
};

pub const struct_ble_npl_mutex = extern struct {
    depth: u32 = 0,
};

pub const struct_ble_npl_sem = extern struct {
    count: u16 = 0,
};

pub const nimble_npl_host_pump_fn_t = ?*const fn (?*anyopaque) callconv(.c) void;

pub extern fn nimble_npl_host_set_pump(pump_cb: nimble_npl_host_pump_fn_t, ctx: ?*anyopaque) callconv(.c) void;
pub extern fn nimble_npl_host_reset() callconv(.c) void;
pub extern fn ble_npl_eventq_get(evq: ?*struct_ble_npl_eventq, tmo: ble_npl_time_t) callconv(.c) ?*struct_ble_npl_event;
pub extern fn ble_npl_eventq_is_empty(evq: ?*struct_ble_npl_eventq) callconv(.c) bool;
pub extern fn ble_npl_event_run(ev: ?*struct_ble_npl_event) callconv(.c) void;
pub extern fn nimble_port_get_dflt_eventq() callconv(.c) ?*struct_ble_npl_eventq;
pub extern fn nimble_port_malloc(size: usize) callconv(.c) ?*anyopaque;
pub extern fn nimble_port_free(ptr: ?*anyopaque) callconv(.c) void;
pub extern fn nimble_port_realloc(ptr: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque;

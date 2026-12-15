// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared Zig API and C-ABI types for `ra8_c6_model` and `ra8_c6link_model_test`.

pub fn forC(comptime C: type) type {
    return struct {
        pub const k_c6m_queue: u32 = 10;
        pub const k_c6m_seen: u32 = 16;
        pub const k_c6m_fw_major: u32 = 2;
        pub const k_c6m_fw_minor: u32 = 12;
        pub const k_c6m_fw_patch: u32 = 11;
        pub const k_c6m_chip_id: u32 = 0x0D;
        pub const k_c6m_channel: u32 = 6;
        pub const k_c6m_reason: u32 = 15;
        pub const k_c6m_rssi_mag: u32 = 55;
        pub const k_c6m_eth_len: u32 = 64;
        pub const k_c6m_wifi_ev: u32 = 2;
        pub const k_c6m_bssid_first: u32 = 2;
        pub const k_c6m_mac_first: u32 = 9;
        pub const k_c6m_eth_first: u32 = 0x80;
        pub const k_c6m_caps_bytes: u32 = 17;
        pub const k_c6m_scan_count: u32 = 2;
        pub const k_c6m_scan_alt_ch: u32 = 11;
        pub const k_c6m_scan_alt_rssi: u32 = 62;
        pub const k_c6m_scan_wpa2: u32 = 3;
        pub const k_c6m_scan_alt_first: u32 = 3;
        pub const k_c6m_hci_cap: u32 = 264;

        pub const k_c6m_esp_fail: i32 = -1;
        pub const k_c6m_esp_invalid_state: i32 = 0x103;

        pub const ra8_c6_model_t = extern struct {
            handshake: bool = false,
            fail_transfer: bool = false,
            fail_req: u32 = 0,
            wrong_uid: bool = false,
            wrong_id: bool = false,
            mute: bool = false,
            silent_boot: bool = false,
            silent_scan: bool = false,
            scan_empty: bool = false,
            hs_quiet_polls: u16 = 0,
            transfers: u16 = 0,
            delays: u32 = 0,
            last_delay_ms: u16 = 0,
            seen: [k_c6m_seen]u32 = @splat(0),
            seen_n: u8 = 0,
            bt_already_inited: bool = false,
            bt_inited: bool = false,
            bt_enabled: bool = false,
            ssid: [(if (@hasDecl(C, "k_ra8_c6link_ssid_max")) C.k_ra8_c6link_ssid_max else 32) + 1]u8 = @splat(0),
            ssid_len: u8 = 0,
            pass: [(if (@hasDecl(C, "k_ra8_c6link_pass_max")) C.k_ra8_c6link_pass_max else 64) + 1]u8 = @splat(0),
            pass_len: u8 = 0,
            caps_seen: bool = false,
            caps: [k_c6m_caps_bytes]u8 = @splat(0),
            caps_len: u8 = 0,
            eth_tx_len: u16 = 0,
            eth_tx: [k_c6m_eth_len]u8 = @splat(0),
            hci_tx_len: u16 = 0,
            hci_tx_pkt_type: u8 = 0,
            hci_tx: [k_c6m_hci_cap]u8 = @splat(0),
            queue: [k_c6m_queue][if (@hasDecl(C, "k_ra8_c6link_frame_bytes")) C.k_ra8_c6link_frame_bytes else 1600]u8 = @splat(@splat(0)),
            head: u8 = 0,
            tail: u8 = 0,
        };

        pub extern fn ra8_c6_model() callconv(.c) [*c]ra8_c6_model_t;
        pub extern fn ra8_c6_model_reset() callconv(.c) void;
        pub extern fn ra8_c6_model_bind(out: ?*C.ra8_c6link_transport_t) callconv(.c) void;
        pub extern fn ra8_c6_model_slot() callconv(.c) [*c]u8;
        pub extern fn ra8_c6_model_emit_boot() callconv(.c) void;
        pub extern fn ra8_c6_model_emit_connected() callconv(.c) void;
        pub extern fn ra8_c6_model_emit_wifi_event() callconv(.c) void;
        pub extern fn ra8_c6_model_emit_disconnected() callconv(.c) void;
        pub extern fn ra8_c6_model_emit_scan_done(count: u32) callconv(.c) void;
        pub extern fn ra8_c6_model_emit_eth() callconv(.c) void;
        pub extern fn ra8_c6_model_emit_hci(h4_pkt: ?[*]const u8, len: u16) callconv(.c) void;
        pub extern fn ra8_c6_model_emit_hollow_events() callconv(.c) void;
        pub extern fn ra8_c6_model_emit_unmodelled_event() callconv(.c) void;
        pub extern fn ra8_c6_model_emit_inbound_request() callconv(.c) void;
        pub extern fn ra8_c6_model_emit_stray() callconv(.c) void;

        pub extern fn priv_c6link_test_cfg(config: ?*C.ra8_c6link_cfg_t) callconv(.c) void;
        pub extern fn priv_c6link_test_reset() callconv(.c) void;
        pub extern fn priv_c6link_test_bringup() callconv(.c) void;
        pub extern fn priv_c6link_test_link() callconv(.c) [*c]C.ra8_c6link_t;
        pub extern fn priv_c6link_test_event_count() callconv(.c) u8;
        pub extern fn priv_c6link_test_event(index: u8) callconv(.c) [*c]const C.ra8_c6link_event_t;
        pub extern fn priv_c6link_test_rx_len() callconv(.c) u16;
    };
}

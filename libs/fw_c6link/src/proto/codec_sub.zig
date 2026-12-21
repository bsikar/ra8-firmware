//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-schema Protobuf3 encoders and decoders for ESP-Hosted Wi-Fi and event
//! submessages (`wifi_init_config`, `wifi_country`, `wifi_scan_config`,
//! `wifi_ap_record`, `wifi_sta_config`, `wifi_ap_config`, `wifi_config`,
//! `wifi_event_sta_*`). Every decoder skips unknown fields cleanly.

const wire = @import("wire.zig");
const schema = @import("schema.zig");

const Encoder = wire.Encoder;
const Decoder = wire.Decoder;
const Error = wire.Error;

pub fn encodeWifiInitConfig(enc: *Encoder, v: *const schema.WifiInitConfig) Error!void {
    try enc.writeInt32(1, v.static_rx_buf_num);
    try enc.writeInt32(2, v.dynamic_rx_buf_num);
    try enc.writeInt32(3, v.tx_buf_type);
    try enc.writeInt32(4, v.static_tx_buf_num);
    try enc.writeInt32(5, v.dynamic_tx_buf_num);
    try enc.writeInt32(6, v.cache_tx_buf_num);
    try enc.writeInt32(7, v.csi_enable);
    try enc.writeInt32(8, v.ampdu_rx_enable);
    try enc.writeInt32(9, v.ampdu_tx_enable);
    try enc.writeInt32(10, v.amsdu_tx_enable);
    try enc.writeInt32(11, v.nvs_enable);
    try enc.writeInt32(12, v.nano_enable);
    try enc.writeInt32(13, v.rx_ba_win);
    try enc.writeInt32(14, v.wifi_task_core_id);
    try enc.writeInt32(15, v.beacon_max_len);
    try enc.writeInt32(16, v.mgmt_sbuf_num);
    try enc.writeUint64(17, v.feature_caps);
    try enc.writeBool(18, v.sta_disconnected_pm);
    try enc.writeInt32(19, v.espnow_max_encrypt_num);
    try enc.writeInt32(20, v.magic);
    try enc.writeInt32(21, v.rx_mgmt_buf_type);
    try enc.writeInt32(22, v.rx_mgmt_buf_num);
    try enc.writeInt32(23, v.tx_hetb_queue_num);
    try enc.writeInt32(24, v.dump_hesigb_enable);
}

pub fn decodeWifiInitConfig(dec: *Decoder) Error!schema.WifiInitConfig {
    var out: schema.WifiInitConfig = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.static_rx_buf_num = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.dynamic_rx_buf_num = try dec.readInt32();
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.tx_buf_type = try dec.readInt32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.static_tx_buf_num = try dec.readInt32();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.dynamic_tx_buf_num = try dec.readInt32();
            },
            6 => {
                try Decoder.expectWireType(tag, .varint);
                out.cache_tx_buf_num = try dec.readInt32();
            },
            7 => {
                try Decoder.expectWireType(tag, .varint);
                out.csi_enable = try dec.readInt32();
            },
            8 => {
                try Decoder.expectWireType(tag, .varint);
                out.ampdu_rx_enable = try dec.readInt32();
            },
            9 => {
                try Decoder.expectWireType(tag, .varint);
                out.ampdu_tx_enable = try dec.readInt32();
            },
            10 => {
                try Decoder.expectWireType(tag, .varint);
                out.amsdu_tx_enable = try dec.readInt32();
            },
            11 => {
                try Decoder.expectWireType(tag, .varint);
                out.nvs_enable = try dec.readInt32();
            },
            12 => {
                try Decoder.expectWireType(tag, .varint);
                out.nano_enable = try dec.readInt32();
            },
            13 => {
                try Decoder.expectWireType(tag, .varint);
                out.rx_ba_win = try dec.readInt32();
            },
            14 => {
                try Decoder.expectWireType(tag, .varint);
                out.wifi_task_core_id = try dec.readInt32();
            },
            15 => {
                try Decoder.expectWireType(tag, .varint);
                out.beacon_max_len = try dec.readInt32();
            },
            16 => {
                try Decoder.expectWireType(tag, .varint);
                out.mgmt_sbuf_num = try dec.readInt32();
            },
            17 => {
                try Decoder.expectWireType(tag, .varint);
                out.feature_caps = try dec.readUint64();
            },
            18 => {
                try Decoder.expectWireType(tag, .varint);
                out.sta_disconnected_pm = try dec.readBool();
            },
            19 => {
                try Decoder.expectWireType(tag, .varint);
                out.espnow_max_encrypt_num = try dec.readInt32();
            },
            20 => {
                try Decoder.expectWireType(tag, .varint);
                out.magic = try dec.readInt32();
            },
            21 => {
                try Decoder.expectWireType(tag, .varint);
                out.rx_mgmt_buf_type = try dec.readInt32();
            },
            22 => {
                try Decoder.expectWireType(tag, .varint);
                out.rx_mgmt_buf_num = try dec.readInt32();
            },
            23 => {
                try Decoder.expectWireType(tag, .varint);
                out.tx_hetb_queue_num = try dec.readInt32();
            },
            24 => {
                try Decoder.expectWireType(tag, .varint);
                out.dump_hesigb_enable = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiCountry(enc: *Encoder, v: *const schema.WifiCountry) Error!void {
    try enc.writeBytes(1, v.cc.slice());
    try enc.writeUint32(2, v.schan);
    try enc.writeUint32(3, v.nchan);
    try enc.writeInt32(4, v.max_tx_power);
    try enc.writeInt32(5, v.policy);
}

pub fn decodeWifiCountry(dec: *Decoder) Error!schema.WifiCountry {
    var out: schema.WifiCountry = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.cc.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.schan = try dec.readUint32();
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.nchan = try dec.readUint32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.max_tx_power = try dec.readInt32();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.policy = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiActiveScanTime(enc: *Encoder, v: *const schema.WifiActiveScanTime) Error!void {
    try enc.writeUint32(1, v.min);
    try enc.writeUint32(2, v.max);
}

pub fn decodeWifiActiveScanTime(dec: *Decoder) Error!schema.WifiActiveScanTime {
    var out: schema.WifiActiveScanTime = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.min = try dec.readUint32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.max = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiScanTime(enc: *Encoder, v: *const schema.WifiScanTime) Error!void {
    if (v.active) |*act| try enc.writeSubmessage(1, act, encodeWifiActiveScanTime);
    try enc.writeUint32(2, v.passive);
}

pub fn decodeWifiScanTime(dec: *Decoder) Error!schema.WifiScanTime {
    var out: schema.WifiScanTime = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.active = try decodeWifiActiveScanTime(&sub);
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.passive = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiScanChannelBitmap(enc: *Encoder, v: *const schema.WifiScanChannelBitmap) Error!void {
    try enc.writeUint32(1, v.ghz_2_channels);
    try enc.writeUint32(2, v.ghz_5_channels);
}

pub fn decodeWifiScanChannelBitmap(dec: *Decoder) Error!schema.WifiScanChannelBitmap {
    var out: schema.WifiScanChannelBitmap = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.ghz_2_channels = try dec.readUint32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.ghz_5_channels = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiScanConfig(enc: *Encoder, v: *const schema.WifiScanConfig) Error!void {
    try enc.writeBytes(1, v.ssid.slice());
    try enc.writeBytes(2, v.bssid.slice());
    try enc.writeUint32(3, v.channel);
    try enc.writeBool(4, v.show_hidden);
    try enc.writeInt32(5, v.scan_type);
    if (v.scan_time) |*st| try enc.writeSubmessage(6, st, encodeWifiScanTime);
    try enc.writeUint32(7, v.home_chan_dwell_time);
    if (v.channel_bitmap) |*bm| try enc.writeSubmessage(8, bm, encodeWifiScanChannelBitmap);
}

pub fn decodeWifiScanConfig(dec: *Decoder) Error!schema.WifiScanConfig {
    var out: schema.WifiScanConfig = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.ssid.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                try out.bssid.copyFrom(try dec.readBytes());
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.channel = try dec.readUint32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.show_hidden = try dec.readBool();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.scan_type = try dec.readInt32();
            },
            6 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.scan_time = try decodeWifiScanTime(&sub);
            },
            7 => {
                try Decoder.expectWireType(tag, .varint);
                out.home_chan_dwell_time = try dec.readUint32();
            },
            8 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.channel_bitmap = try decodeWifiScanChannelBitmap(&sub);
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiHeApInfo(enc: *Encoder, v: *const schema.WifiHeApInfo) Error!void {
    try enc.writeUint32(1, v.bitmask);
    try enc.writeUint32(2, v.bssid_index);
}

pub fn decodeWifiHeApInfo(dec: *Decoder) Error!schema.WifiHeApInfo {
    var out: schema.WifiHeApInfo = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.bitmask = try dec.readUint32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.bssid_index = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiApRecord(enc: *Encoder, v: *const schema.WifiApRecord) Error!void {
    try enc.writeBytes(1, v.bssid.slice());
    try enc.writeBytes(2, v.ssid.slice());
    try enc.writeUint32(3, v.primary);
    try enc.writeInt32(4, v.second);
    try enc.writeInt32(5, v.rssi);
    try enc.writeInt32(6, v.authmode);
    try enc.writeInt32(7, v.pairwise_cipher);
    try enc.writeInt32(8, v.group_cipher);
    try enc.writeInt32(9, v.ant);
    try enc.writeUint32(10, v.bitmask);
    if (v.country) |*co| try enc.writeSubmessage(11, co, encodeWifiCountry);
    if (v.he_ap) |*he| try enc.writeSubmessage(12, he, encodeWifiHeApInfo);
    try enc.writeUint32(13, v.bandwidth);
    try enc.writeUint32(14, v.vht_ch_freq1);
    try enc.writeUint32(15, v.vht_ch_freq2);
}

pub fn decodeWifiApRecord(dec: *Decoder) Error!schema.WifiApRecord {
    var out: schema.WifiApRecord = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.bssid.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                try out.ssid.copyFrom(try dec.readBytes());
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.primary = try dec.readUint32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.second = try dec.readInt32();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.rssi = try dec.readInt32();
            },
            6 => {
                try Decoder.expectWireType(tag, .varint);
                out.authmode = try dec.readInt32();
            },
            7 => {
                try Decoder.expectWireType(tag, .varint);
                out.pairwise_cipher = try dec.readInt32();
            },
            8 => {
                try Decoder.expectWireType(tag, .varint);
                out.group_cipher = try dec.readInt32();
            },
            9 => {
                try Decoder.expectWireType(tag, .varint);
                out.ant = try dec.readInt32();
            },
            10 => {
                try Decoder.expectWireType(tag, .varint);
                out.bitmask = try dec.readUint32();
            },
            11 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.country = try decodeWifiCountry(&sub);
            },
            12 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.he_ap = try decodeWifiHeApInfo(&sub);
            },
            13 => {
                try Decoder.expectWireType(tag, .varint);
                out.bandwidth = try dec.readUint32();
            },
            14 => {
                try Decoder.expectWireType(tag, .varint);
                out.vht_ch_freq1 = try dec.readUint32();
            },
            15 => {
                try Decoder.expectWireType(tag, .varint);
                out.vht_ch_freq2 = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiScanThreshold(enc: *Encoder, v: *const schema.WifiScanThreshold) Error!void {
    try enc.writeInt32(1, v.rssi);
    try enc.writeInt32(2, v.authmode);
    try enc.writeUint32(3, v.rssi_5g_adjustment);
}

pub fn decodeWifiScanThreshold(dec: *Decoder) Error!schema.WifiScanThreshold {
    var out: schema.WifiScanThreshold = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.rssi = try dec.readInt32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.authmode = try dec.readInt32();
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.rssi_5g_adjustment = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiPmfConfig(enc: *Encoder, v: *const schema.WifiPmfConfig) Error!void {
    try enc.writeBool(1, v.capable);
    try enc.writeBool(2, v.required);
}

pub fn decodeWifiPmfConfig(dec: *Decoder) Error!schema.WifiPmfConfig {
    var out: schema.WifiPmfConfig = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.capable = try dec.readBool();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.required = try dec.readBool();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiBssMaxIdleConfig(enc: *Encoder, v: *const schema.WifiBssMaxIdleConfig) Error!void {
    try enc.writeUint32(1, v.period);
    try enc.writeBool(2, v.protected_keep_alive);
}

pub fn decodeWifiBssMaxIdleConfig(dec: *Decoder) Error!schema.WifiBssMaxIdleConfig {
    var out: schema.WifiBssMaxIdleConfig = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.period = try dec.readUint32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.protected_keep_alive = try dec.readBool();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiStaConfig(enc: *Encoder, v: *const schema.WifiStaConfig) Error!void {
    try enc.writeBytes(1, v.ssid.slice());
    try enc.writeBytes(2, v.password.slice());
    try enc.writeInt32(3, v.scan_method);
    try enc.writeBool(4, v.bssid_set);
    try enc.writeBytes(5, v.bssid.slice());
    try enc.writeUint32(6, v.channel);
    try enc.writeUint32(7, v.listen_interval);
    try enc.writeInt32(8, v.sort_method);
    if (v.threshold) |*th| try enc.writeSubmessage(9, th, encodeWifiScanThreshold);
    if (v.pmf_cfg) |*pmf| try enc.writeSubmessage(10, pmf, encodeWifiPmfConfig);
    try enc.writeUint32(11, v.bitmask);
    try enc.writeInt32(12, v.sae_pwe_h2e);
    try enc.writeUint32(13, v.failure_retry_cnt);
    try enc.writeUint32(14, v.he_bitmask);
    try enc.writeBytes(15, v.sae_h2e_identifier.slice());
    try enc.writeUint32(16, v.sae_pk_mode);
}

pub fn decodeWifiStaConfig(dec: *Decoder) Error!schema.WifiStaConfig {
    var out: schema.WifiStaConfig = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.ssid.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                try out.password.copyFrom(try dec.readBytes());
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.scan_method = try dec.readInt32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.bssid_set = try dec.readBool();
            },
            5 => {
                try Decoder.expectWireType(tag, .len);
                try out.bssid.copyFrom(try dec.readBytes());
            },
            6 => {
                try Decoder.expectWireType(tag, .varint);
                out.channel = try dec.readUint32();
            },
            7 => {
                try Decoder.expectWireType(tag, .varint);
                out.listen_interval = try dec.readUint32();
            },
            8 => {
                try Decoder.expectWireType(tag, .varint);
                out.sort_method = try dec.readInt32();
            },
            9 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.threshold = try decodeWifiScanThreshold(&sub);
            },
            10 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.pmf_cfg = try decodeWifiPmfConfig(&sub);
            },
            11 => {
                try Decoder.expectWireType(tag, .varint);
                out.bitmask = try dec.readUint32();
            },
            12 => {
                try Decoder.expectWireType(tag, .varint);
                out.sae_pwe_h2e = try dec.readInt32();
            },
            13 => {
                try Decoder.expectWireType(tag, .varint);
                out.failure_retry_cnt = try dec.readUint32();
            },
            14 => {
                try Decoder.expectWireType(tag, .varint);
                out.he_bitmask = try dec.readUint32();
            },
            15 => {
                try Decoder.expectWireType(tag, .len);
                try out.sae_h2e_identifier.copyFrom(try dec.readBytes());
            },
            16 => {
                try Decoder.expectWireType(tag, .varint);
                out.sae_pk_mode = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiApConfig(enc: *Encoder, v: *const schema.WifiApConfig) Error!void {
    try enc.writeBytes(1, v.ssid.slice());
    try enc.writeBytes(2, v.password.slice());
    try enc.writeUint32(3, v.ssid_len);
    try enc.writeUint32(4, v.channel);
    try enc.writeInt32(5, v.authmode);
    try enc.writeUint32(6, v.ssid_hidden);
    try enc.writeUint32(7, v.max_connection);
    try enc.writeUint32(8, v.beacon_interval);
    try enc.writeInt32(9, v.pairwise_cipher);
    try enc.writeBool(10, v.ftm_responder);
    if (v.pmf_cfg) |*pmf| try enc.writeSubmessage(11, pmf, encodeWifiPmfConfig);
    try enc.writeInt32(12, v.sae_pwe_h2e);
    try enc.writeUint32(13, v.csa_count);
    try enc.writeUint32(14, v.dtim_period);
    try enc.writeUint32(15, v.transition_disable);
    try enc.writeUint32(16, v.sae_ext);
    if (v.bss_max_idle_cfg) |*idle| try enc.writeSubmessage(17, idle, encodeWifiBssMaxIdleConfig);
    try enc.writeUint32(18, v.gtk_rekey_interval);
}

pub fn decodeWifiApConfig(dec: *Decoder) Error!schema.WifiApConfig {
    var out: schema.WifiApConfig = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.ssid.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                try out.password.copyFrom(try dec.readBytes());
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.ssid_len = try dec.readUint32();
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.channel = try dec.readUint32();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.authmode = try dec.readInt32();
            },
            6 => {
                try Decoder.expectWireType(tag, .varint);
                out.ssid_hidden = try dec.readUint32();
            },
            7 => {
                try Decoder.expectWireType(tag, .varint);
                out.max_connection = try dec.readUint32();
            },
            8 => {
                try Decoder.expectWireType(tag, .varint);
                out.beacon_interval = try dec.readUint32();
            },
            9 => {
                try Decoder.expectWireType(tag, .varint);
                out.pairwise_cipher = try dec.readInt32();
            },
            10 => {
                try Decoder.expectWireType(tag, .varint);
                out.ftm_responder = try dec.readBool();
            },
            11 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.pmf_cfg = try decodeWifiPmfConfig(&sub);
            },
            12 => {
                try Decoder.expectWireType(tag, .varint);
                out.sae_pwe_h2e = try dec.readInt32();
            },
            13 => {
                try Decoder.expectWireType(tag, .varint);
                out.csa_count = try dec.readUint32();
            },
            14 => {
                try Decoder.expectWireType(tag, .varint);
                out.dtim_period = try dec.readUint32();
            },
            15 => {
                try Decoder.expectWireType(tag, .varint);
                out.transition_disable = try dec.readUint32();
            },
            16 => {
                try Decoder.expectWireType(tag, .varint);
                out.sae_ext = try dec.readUint32();
            },
            17 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out.bss_max_idle_cfg = try decodeWifiBssMaxIdleConfig(&sub);
            },
            18 => {
                try Decoder.expectWireType(tag, .varint);
                out.gtk_rekey_interval = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeWifiConfig(enc: *Encoder, v: *const schema.WifiConfig) Error!void {
    switch (v.*) {
        .none => {},
        .ap => |*ap| try enc.writeSubmessage(1, ap, encodeWifiApConfig),
        .sta => |*sta| try enc.writeSubmessage(2, sta, encodeWifiStaConfig),
    }
}

pub fn decodeWifiConfig(dec: *Decoder) Error!schema.WifiConfig {
    var out: schema.WifiConfig = .none;
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out = .{ .ap = try decodeWifiApConfig(&sub) };
            },
            2 => {
                try Decoder.expectWireType(tag, .len);
                var sub = try dec.subDecoder();
                out = .{ .sta = try decodeWifiStaConfig(&sub) };
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeEventStaScanDone(enc: *Encoder, v: *const schema.WifiEventStaScanDone) Error!void {
    try enc.writeUint32(1, v.status);
    try enc.writeUint32(2, v.number);
    try enc.writeUint32(3, v.scan_id);
}

pub fn decodeEventStaScanDone(dec: *Decoder) Error!schema.WifiEventStaScanDone {
    var out: schema.WifiEventStaScanDone = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .varint);
                out.status = try dec.readUint32();
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.number = try dec.readUint32();
            },
            3 => {
                try Decoder.expectWireType(tag, .varint);
                out.scan_id = try dec.readUint32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeEventStaConnected(enc: *Encoder, v: *const schema.WifiEventStaConnected) Error!void {
    try enc.writeBytes(1, v.ssid.slice());
    try enc.writeUint32(2, v.ssid_len);
    try enc.writeBytes(3, v.bssid.slice());
    try enc.writeUint32(4, v.channel);
    try enc.writeInt32(5, v.authmode);
    try enc.writeInt32(6, v.aid);
}

pub fn decodeEventStaConnected(dec: *Decoder) Error!schema.WifiEventStaConnected {
    var out: schema.WifiEventStaConnected = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.ssid.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.ssid_len = try dec.readUint32();
            },
            3 => {
                try Decoder.expectWireType(tag, .len);
                try out.bssid.copyFrom(try dec.readBytes());
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.channel = try dec.readUint32();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.authmode = try dec.readInt32();
            },
            6 => {
                try Decoder.expectWireType(tag, .varint);
                out.aid = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

pub fn encodeEventStaDisconnected(enc: *Encoder, v: *const schema.WifiEventStaDisconnected) Error!void {
    try enc.writeBytes(1, v.ssid.slice());
    try enc.writeUint32(2, v.ssid_len);
    try enc.writeBytes(3, v.bssid.slice());
    try enc.writeUint32(4, v.reason);
    try enc.writeInt32(5, v.rssi);
}

pub fn decodeEventStaDisconnected(dec: *Decoder) Error!schema.WifiEventStaDisconnected {
    var out: schema.WifiEventStaDisconnected = .{};
    while (try dec.nextTag()) |tag| {
        switch (tag.field_number) {
            1 => {
                try Decoder.expectWireType(tag, .len);
                try out.ssid.copyFrom(try dec.readBytes());
            },
            2 => {
                try Decoder.expectWireType(tag, .varint);
                out.ssid_len = try dec.readUint32();
            },
            3 => {
                try Decoder.expectWireType(tag, .len);
                try out.bssid.copyFrom(try dec.readBytes());
            },
            4 => {
                try Decoder.expectWireType(tag, .varint);
                out.reason = try dec.readUint32();
            },
            5 => {
                try Decoder.expectWireType(tag, .varint);
                out.rssi = try dec.readInt32();
            },
            else => try dec.skipField(tag),
        }
    }
    return out;
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP_PRIV_IF control channel for c6_fw_version: host capabilities out, INIT in.

const con = @import("c6_fwver_console.zig");

const k_ra8_ok: u16 = 0;
const k_ra8_err_invalid_size: u16 = 0x105;
const k_ra8_err_null_ptr: u16 = 0x504;

const ESP_PRIV_IF: u8 = 5;
const ESP_PRIV_EVENT_INIT: u8 = 0x22;
const HOST_CAPABILITIES: u8 = 0x44;
const RCVD_ESP_FIRMWARE_CHIP_ID: u8 = 0x45;
const SLV_CONFIG_TEST_RAW_TP: u8 = 0x46;
const SLV_CONFIG_THROTTLE_HIGH_THRESHOLD: u8 = 0x47;
const SLV_CONFIG_THROTTLE_LOW_THRESHOLD: u8 = 0x48;
const ESP_PRIV_FIRMWARE_CHIP_ESP32C6: u8 = 0x0D;
const ESP_PRIV_FIRMWARE_VERSION: u8 = 23;
const H_TEST_RAW_TP_DIR: u8 = 0;
const H_WIFI_TX_DATA_THROTTLE_HIGH_THRESHOLD: u8 = 80;
const H_WIFI_TX_DATA_THROTTLE_LOW_THRESHOLD: u8 = 60;

const k_priv_evt_type: usize = 0;
const k_priv_evt_len: usize = 1;
const k_priv_evt_hdr: usize = 2;
const k_priv_tlv_tag: usize = 0;
const k_priv_tlv_size: usize = 1;
const k_priv_tlv_value: usize = 2;
const k_priv_tlv_len: u8 = 1;
const k_priv_tlv_stride: usize = 3;
const k_priv_tag_count: usize = 5;
const k_priv_host_cap: u8 = 0;
const k_priv_ver_bytes: u8 = 4;

var s_c6_fwver_priv_version: u32 = 0;

fn putTlv(out: [*]u8, at: usize, tag: u8, value: u8) usize {
    out[at + k_priv_tlv_tag] = tag;
    out[at + k_priv_tlv_size] = k_priv_tlv_len;
    out[at + k_priv_tlv_value] = value;
    return at + k_priv_tlv_stride;
}

pub export fn c6_fwver_priv_host_caps(out_opt: ?[*]u8, cap: u16, out_len_opt: ?*u16) callconv(.c) u16 {
    const out = out_opt orelse return k_ra8_err_null_ptr;
    const out_len = out_len_opt orelse return k_ra8_err_null_ptr;
    const tlv_bytes: usize = k_priv_tag_count * k_priv_tlv_stride;
    const total: usize = tlv_bytes + k_priv_evt_hdr;
    if (cap < total) {
        out_len.* = 0;
        return k_ra8_err_invalid_size;
    }
    out[k_priv_evt_type] = ESP_PRIV_EVENT_INIT;
    out[k_priv_evt_len] = @intCast(tlv_bytes);
    var at: usize = k_priv_evt_hdr;
    at = putTlv(out, at, HOST_CAPABILITIES, k_priv_host_cap);
    at = putTlv(out, at, RCVD_ESP_FIRMWARE_CHIP_ID, ESP_PRIV_FIRMWARE_CHIP_ESP32C6);
    at = putTlv(out, at, SLV_CONFIG_TEST_RAW_TP, H_TEST_RAW_TP_DIR);
    at = putTlv(out, at, SLV_CONFIG_THROTTLE_HIGH_THRESHOLD, H_WIFI_TX_DATA_THROTTLE_HIGH_THRESHOLD);
    at = putTlv(out, at, SLV_CONFIG_THROTTLE_LOW_THRESHOLD, H_WIFI_TX_DATA_THROTTLE_LOW_THRESHOLD);
    out_len.* = @intCast(at);
    return k_ra8_ok;
}

fn decodeTlv(tag: u8, value: [*]const u8, len: u8) void {
    con.c6_fwver_puts("c6_fwver: priv tlv tag=0x");
    con.c6_fwver_put_hex(tag, con.k_c6_fwver_hex_byte);
    if (tag == ESP_PRIV_FIRMWARE_VERSION and len == k_priv_ver_bytes) {
        const v: u32 = @as(u32, value[0]) |
            (@as(u32, value[1]) << 8) |
            (@as(u32, value[2]) << 16) |
            (@as(u32, value[3]) << 24);
        s_c6_fwver_priv_version = v;
        con.c6_fwver_puts(" firmware_version=");
        con.c6_fwver_put_u32((v >> 16) & 0xFF);
        con.c6_fwver_puts(".");
        con.c6_fwver_put_u32((v >> 8) & 0xFF);
        con.c6_fwver_puts(".");
        con.c6_fwver_put_u32(v & 0xFF);
    } else if (len == k_priv_tlv_len) {
        con.c6_fwver_puts(" value=0x");
        con.c6_fwver_put_hex(value[0], con.k_c6_fwver_hex_byte);
    } else {
        con.c6_fwver_puts(" len=");
        con.c6_fwver_put_u32(len);
    }
    con.c6_fwver_puts("\r\n");
}

pub export fn c6_fwver_priv_consume(if_type: u8, if_num: u8, payload_opt: ?[*]const u8, len: u16) callconv(.c) bool {
    _ = if_num;
    const payload = payload_opt orelse return false;
    if (if_type != ESP_PRIV_IF or len < k_priv_evt_hdr) return false;
    const event_type = payload[k_priv_evt_type];
    const event_len: u16 = payload[k_priv_evt_len];
    con.c6_fwver_puts("c6_fwver: priv event type=0x");
    con.c6_fwver_put_hex(event_type, con.k_c6_fwver_hex_byte);
    con.c6_fwver_puts(" tlv_bytes=");
    con.c6_fwver_put_u32(event_len);
    con.c6_fwver_puts("\r\n");
    if (event_type != ESP_PRIV_EVENT_INIT or event_len > len - k_priv_evt_hdr) return false;

    var at: usize = k_priv_evt_hdr;
    var seen: u16 = 0;
    while (seen < event_len) : (seen += 1) {
        if (at + k_priv_tlv_value > len) break;
        const tag = payload[at + k_priv_tlv_tag];
        const tag_len = payload[at + k_priv_tlv_size];
        const next = at + k_priv_tlv_value + tag_len;
        if (next > len) break;
        decodeTlv(tag, payload + at + k_priv_tlv_value, tag_len);
        at = next;
        if (at >= event_len + k_priv_evt_hdr) break;
    }
    return false;
}

pub export fn c6_fwver_priv_init_version() callconv(.c) u32 {
    return s_c6_fwver_priv_version;
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone type and constant stand-in for `c6link_h` during isolated
//! production-source checks (`check_zig.py`). Real library and test builds use
//! the `c6link_h` ABI module used by `fw_c6link`.

const std = @import("std");

pub const Ra8ErrCode = u16;
pub const Ra8Err = Ra8ErrCode;

pub const k_ra8_ok: u16 = 0;
pub const k_ra8_err_invalid_arg: u16 = 259;
pub const k_ra8_err_invalid_state: u16 = 260;
pub const k_ra8_err_invalid_size: u16 = 261;
pub const k_ra8_err_busy: u16 = 265;
pub const k_ra8_err_not_initialized: u16 = 271;
pub const k_ra8_err_hw_timeout: u16 = 515;
pub const k_ra8_err_spi_error: u16 = 1026;
pub const k_ra8_err_null_ptr: u16 = 1284;

pub const k_ra8_c6link_arena_min: u16 = 2048;
pub const k_ra8_c6link_frame_bytes: u16 = 1600;
pub const k_ra8_c6link_header_bytes: u16 = 12;
pub const k_ra8_c6link_max_payload: u16 = 1588;
pub const k_ra8_c6link_hci_max_packet: u16 = 1589;
pub const k_ra8_c6link_gap_ms: u16 = 2;
pub const k_ra8_c6link_hs_poll_ms: u16 = 1;
pub const k_ra8_c6link_hs_wait_ms: u16 = 200;
pub const k_ra8_c6link_hs_giveup: u16 = 3;
pub const k_ra8_c6link_ready_attempts: u16 = 2;
pub const k_ra8_c6link_rpc_transfers: u16 = 64;

pub const k_ra8_c6link_event_boot: u8 = 0;
pub const k_ra8_c6link_event_sta_connected: u8 = 1;
pub const k_ra8_c6link_event_sta_disconnected: u8 = 2;
pub const k_ra8_c6link_event_wifi: u8 = 3;
pub const k_ra8_c6link_event_scan_done: u8 = 4;

pub const Transport = extern struct {
    transfer: ?*const fn (ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u16) callconv(.c) Ra8Err = null,
    handshake_active: ?*const fn (ctx: ?*anyopaque) callconv(.c) bool = null,
    delay_ms: ?*const fn (ctx: ?*anyopaque, ms: u16) callconv(.c) void = null,
    ctx: ?*anyopaque = null,
};

pub const Mac = extern struct {
    octet: [6]u8 = std.mem.zeroes([6]u8),
};

pub const FwVersion = extern struct {
    major: u32 = 0,
    minor: u32 = 0,
    patch: u32 = 0,
    chip_id: u32 = 0,
    target: [16]u8 = std.mem.zeroes([16]u8),
    target_len: u8 = 0,
};

pub const EventKind = u8;

pub const Event = extern struct {
    kind: EventKind = 0,
    ssid_len: u8 = 0,
    channel: u8 = 0,
    rssi: i8 = 0,
    reason: u16 = 0,
    wifi_event_id: i32 = 0,
    reset_reason: u32 = 0,
    bssid: Mac = std.mem.zeroes(Mac),
    ssid: [33]u8 = std.mem.zeroes([33]u8),
};

pub const Fault = extern struct {
    rpc_id: u32 = 0,
    resp: i32 = 0,
};

pub const Stats = extern struct {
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

pub const EventCb = ?*const fn (ctx: ?*anyopaque, ev: ?*const Event) callconv(.c) void;
pub const RxCb = ?*const fn (ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) void;

pub const Cfg = extern struct {
    transport: Transport = std.mem.zeroes(Transport),
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    event_cb: EventCb = null,
    rx_cb: RxCb = null,
    cb_ctx: ?*anyopaque = null,
};

pub const TakeFn = ?*const fn (ctx: ?*anyopaque, msg: ?*const anyopaque) callconv(.c) Ra8Err;

pub const Wait = extern struct {
    uid: u32 = 0,
    resp_id: u32 = 0,
    take: TakeFn = null,
    take_ctx: ?*anyopaque = null,
    result: Ra8Err = 0,
    armed: bool = false,
    satisfied: bool = false,
};

pub const Link = extern struct {
    transport: Transport align(64) = std.mem.zeroes(Transport),
    event_cb: EventCb = null,
    rx_cb: RxCb = null,
    cb_ctx: ?*anyopaque = null,
    arena: ?[*]u8 = null,
    arena_bytes: u32 = 0,
    arena_used: u32 = 0,
    arena_last: u32 = 0,
    next_uid: u32 = 0,
    wait: Wait = std.mem.zeroes(Wait),
    fault: Fault = std.mem.zeroes(Fault),
    stats: ?*Stats = null,
    tx: [1600]u8 = std.mem.zeroes([1600]u8),
    rx: [1600]u8 = std.mem.zeroes([1600]u8),
    hci_rx_cb: RxCb = null,
    hci_ctx: ?*anyopaque = null,
    tx_len: u16 = 0,
    tx_if: u8 = 0,
    tx_pkt_type: u8 = 0,
    open: bool = false,
    boot_seen: bool = false,
    scan_done: bool = false,
};

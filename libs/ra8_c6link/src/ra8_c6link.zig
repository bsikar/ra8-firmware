//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_c6link` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_c6link_open(link: ?*anyopaque, cfg: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_close(link: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_poll(link: ?*anyopaque, max_transactions: u16, stats: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_await_ready(link: ?*anyopaque, max_transactions: u16, out: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_sta_cfg_set(cfg: ?*anyopaque, ssid: ?[*:0]const u8, pass: ?[*:0]const u8) callconv(.c) u16;
    pub extern fn ra8_c6link_wifi_start(link: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_wifi_stop(link: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_wifi_join(link: ?*anyopaque, cfg: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_wifi_leave(link: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_wifi_mac(link: ?*anyopaque, out: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_wifi_ap_info(link: ?*anyopaque, out: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_c6link_wifi_scan(link: ?*anyopaque, out: ?*anyopaque, max: u16, count: ?*u16) callconv(.c) u16;
};

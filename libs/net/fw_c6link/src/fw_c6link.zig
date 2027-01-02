//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig module facade for `fw_c6link` (zero internal C-ABI externs/exports).

pub const lib = @import("fw_c6link_lib.zig");
pub const types = @import("c6link_h");
pub const rpc_types = @import("c6link_rpc_h");
pub const proto = @import("c6proto");

pub const Link = types.Link;
pub const Cfg = types.Cfg;
pub const Transport = types.Transport;
pub const Stats = types.Stats;
pub const Mac = types.Mac;
pub const FwVersion = types.FwVersion;
pub const ApInfo = rpc_types.ApInfo;
pub const StaCfg = rpc_types.StaCfg;
pub const Event = types.Event;
pub const Fault = types.Fault;

pub const abi = struct {
    pub fn fw_c6link_open(link: ?*anyopaque, cfg: ?*const anyopaque) u16 {
        return lib.lifecycle.fw_c6link_open(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(cfg)));
    }
    pub fn fw_c6link_close(link: ?*anyopaque) u16 {
        return lib.lifecycle.fw_c6link_close(@ptrCast(@alignCast(link)));
    }
    pub fn fw_c6link_is_open(link: ?*const anyopaque) bool {
        return lib.lifecycle.fw_c6link_is_open(@ptrCast(@alignCast(link)));
    }
    pub fn fw_c6link_last_fault(link: ?*const anyopaque, out: ?*anyopaque) u16 {
        return lib.lifecycle.fw_c6link_last_fault(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_c6link_poll(link: ?*anyopaque, max_transactions: u16, stats: ?*anyopaque) u16 {
        return lib.ready.fw_c6link_poll(@ptrCast(@alignCast(link)), max_transactions, @ptrCast(@alignCast(stats)));
    }
    pub fn fw_c6link_eth_send(link: ?*anyopaque, frame: ?[*]const u8, len: u16) u16 {
        return lib.eth.fw_c6link_eth_send(@ptrCast(@alignCast(link)), frame, len);
    }
    pub fn fw_c6link_await_ready(link: ?*anyopaque, max_transactions: u16, out: ?*anyopaque) u16 {
        return lib.ready.fw_c6link_await_ready(@ptrCast(@alignCast(link)), max_transactions, @ptrCast(@alignCast(out)));
    }
    pub fn fw_c6link_fw_version(link: ?*anyopaque, out: ?*anyopaque) u16 {
        return lib.fw.fw_c6link_fw_version(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_c6link_sta_cfg_set(cfg: ?*anyopaque, ssid: ?[*]const u8, pass: ?[*]const u8) u16 {
        return lib.sta.fw_c6link_sta_cfg_set(@ptrCast(@alignCast(cfg)), ssid, pass);
    }
    pub fn fw_c6link_wifi_start(link: ?*anyopaque) u16 {
        return lib.wifi.fw_c6link_wifi_start(@ptrCast(@alignCast(link)));
    }
    pub fn fw_c6link_wifi_stop(link: ?*anyopaque) u16 {
        return lib.wifi.fw_c6link_wifi_stop(@ptrCast(@alignCast(link)));
    }
    pub fn fw_c6link_wifi_join(link: ?*anyopaque, cfg: ?*const anyopaque) u16 {
        return lib.sta.fw_c6link_wifi_join(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(cfg)));
    }
    pub fn fw_c6link_wifi_leave(link: ?*anyopaque) u16 {
        return lib.wifi.fw_c6link_wifi_leave(@ptrCast(@alignCast(link)));
    }
    pub fn fw_c6link_wifi_mac(link: ?*anyopaque, out: ?*anyopaque) u16 {
        return lib.mac.fw_c6link_wifi_mac(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_c6link_wifi_ap_info(link: ?*anyopaque, out: ?*anyopaque) u16 {
        return lib.ap_info.fw_c6link_wifi_ap_info(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(out)));
    }
    pub fn fw_c6link_wifi_scan(link: ?*anyopaque, out: ?*anyopaque, max: u16, count: ?*u16) u16 {
        return lib.scan.fw_c6link_wifi_scan(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(out)), max, count);
    }
    pub fn fw_c6link_hci_send(link: ?*anyopaque, h4_pkt: ?[*]const u8, len: u16) u16 {
        return lib.hci.fw_c6link_hci_send(@ptrCast(@alignCast(link)), h4_pkt, len);
    }
    pub fn fw_c6link_set_hci_rx(link: ?*anyopaque, cb: ?*const anyopaque, ctx: ?*anyopaque) u16 {
        return lib.hci.fw_c6link_set_hci_rx(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(cb)), ctx);
    }
    pub fn fw_c6link_bt_start(link: ?*anyopaque) u16 {
        return lib.bt.fw_c6link_bt_start(@ptrCast(@alignCast(link)));
    }
    pub fn fw_c6link_bt_stop(link: ?*anyopaque) u16 {
        return lib.bt.fw_c6link_bt_stop(@ptrCast(@alignCast(link)));
    }
    pub fn fw_c6link_capture_bind(
        cap: ?*anyopaque,
        inner: ?*const anyopaque,
        sink: lib.capture.CaptureSink,
        sink_ctx: ?*anyopaque,
        out: ?*anyopaque,
    ) u16 {
        return lib.capture.fw_c6link_capture_bind(
            @ptrCast(@alignCast(cap)),
            @ptrCast(@alignCast(inner)),
            sink,
            sink_ctx,
            @ptrCast(@alignCast(out)),
        );
    }
};

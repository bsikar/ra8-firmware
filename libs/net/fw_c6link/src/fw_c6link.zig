//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `fw_c6link` (zero `export fn` / `extern fn`).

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
pub const ApInfo = types.ApInfo;
pub const StaCfg = types.StaCfg;
pub const Event = types.Event;
pub const Fault = types.Fault;

/// Compatibility namespace (direct Zig functions, zero C-ABI indirection).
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
    pub fn fw_c6link_capture_bind(out: ?*anyopaque, inner: ?*const anyopaque, state: ?*anyopaque) u16 {
        return lib.capture.fw_c6link_capture_bind(@ptrCast(@alignCast(out)), @ptrCast(@alignCast(inner)), @ptrCast(@alignCast(state)));
    }

    pub const priv_c6link_arena_alloc = lib.arena.priv_c6link_arena_alloc;
    pub const priv_c6link_arena_free = lib.arena.priv_c6link_arena_free;
    pub fn priv_c6link_arena_reset(link: ?*anyopaque) void {
        lib.arena.priv_c6link_arena_reset(link);
    }
    pub fn priv_c6link_arena_bind(out: ?*anyopaque, link: ?*anyopaque) void {
        lib.arena.priv_c6link_arena_bind(@ptrCast(@alignCast(out)), link);
    }
    pub const priv_c6link_frame_filler = lib.wire.priv_c6link_frame_filler;
    pub const priv_c6link_frame_seal = lib.wire.priv_c6link_frame_seal;
    pub fn priv_c6link_frame_classify(rx: ?[*]const u8, view: ?*anyopaque) u8 {
        return lib.wire.priv_c6link_frame_classify(rx, @ptrCast(@alignCast(view)));
    }
    pub const priv_c6link_caps = lib.wire.priv_c6link_caps;
    pub const priv_c6link_tlv_open = lib.wire.priv_c6link_tlv_open;
    pub const priv_c6link_tlv_body = lib.wire.priv_c6link_tlv_body;
    pub const priv_c6link_take_resp = lib.take.priv_c6link_take_resp;
    pub fn priv_c6link_bare_req(link: ?*anyopaque, req_id: u32) u16 {
        return lib.bare.priv_c6link_bare_req(@ptrCast(@alignCast(link)), req_id);
    }
    pub fn priv_c6link_rpc_call(link: ?*anyopaque, req: ?*anyopaque, resp_id: u32, take: ?*const anyopaque, take_ctx: ?*anyopaque) u16 {
        return lib.call.priv_c6link_rpc_call(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(req)), resp_id, @ptrCast(@alignCast(take)), take_ctx);
    }
    pub fn priv_c6link_rpc_consume(link: ?*anyopaque, payload: ?[*]const u8, len: u16) bool {
        return lib.consume.priv_c6link_rpc_consume(@ptrCast(@alignCast(link)), payload, len);
    }
    pub fn priv_c6link_resp(link: ?*anyopaque, rpc_id: u32, resp: i32) u16 {
        return lib.resp.priv_c6link_resp(@ptrCast(@alignCast(link)), rpc_id, resp);
    }
    pub fn priv_c6link_pump(link: ?*anyopaque, max_transactions: u16, stats: ?*anyopaque) u16 {
        return lib.pump.priv_c6link_pump(@ptrCast(@alignCast(link)), max_transactions, @ptrCast(@alignCast(stats)));
    }
    pub fn priv_c6link_dispatch(link: ?*anyopaque, view: ?*const anyopaque) bool {
        return lib.dispatch.priv_c6link_dispatch(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(view)));
    }
    pub fn priv_c6link_emit(link: ?*anyopaque, ev: ?*const anyopaque) void {
        lib.emit.priv_c6link_emit(@ptrCast(@alignCast(link)), @ptrCast(@alignCast(ev)));
    }
    pub fn priv_c6link_copy_str(dst: ?[*]u8, cap: u8, src: ?*const anyopaque) u8 {
        return lib.field.priv_c6link_copy_str(dst, cap, @ptrCast(@alignCast(src)));
    }
    pub fn priv_c6link_copy_mac(dst: ?*anyopaque, src: ?*const anyopaque) bool {
        return lib.field.priv_c6link_copy_mac(@ptrCast(@alignCast(dst)), @ptrCast(@alignCast(src)));
    }
};

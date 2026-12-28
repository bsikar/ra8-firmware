//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for Wi-Fi driver lifecycle: `fw_c6link_wifi_start`,
//! `fw_c6link_wifi_stop`, and `fw_c6link_wifi_leave`.

const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const bare_mod = @import("fw_c6link_bare.zig");
const rpc_call = @import("fw_c6link_call.zig");
const take_mod = @import("fw_c6link_take.zig");
const header = @import("c6link_rpc_c.zig");
const wifi_init = @import("internal/wifi_init.zig");

const c = header.c;
const schema = c6proto.schema;

pub const Id = struct {
    pub const init: u32 = @backingInt(schema.RpcId.req_wifi_init);
    pub const init_resp: u32 = @backingInt(schema.RpcId.resp_wifi_init);
    pub const set_mode: u32 = @backingInt(schema.RpcId.req_set_wifi_mode);
    pub const set_mode_resp: u32 = @backingInt(schema.RpcId.resp_set_wifi_mode);
    pub const start: u32 = @backingInt(schema.RpcId.req_wifi_start);
    pub const stop: u32 = @backingInt(schema.RpcId.req_wifi_stop);
    pub const deinit: u32 = @backingInt(schema.RpcId.req_wifi_deinit);
    pub const disconnect: u32 = @backingInt(schema.RpcId.req_wifi_disconnect);
};

pub const mode_sta: i32 = 1;

fn opened(link: ?*c.Link) error{ Null, Closed }!*c.Link {
    const handle = link orelse return error.Null;
    if (!handle.open) return error.Closed;
    return handle;
}

fn guardCode(err: error{ Null, Closed }) c.Ra8Err {
    return switch (err) {
        error.Null => Err.null_ptr,
        error.Closed => Err.not_initialized,
    };
}

/// `fw_c6link_wifi_stop`: stop the station, then deinit the Wi-Fi driver.
pub export fn fw_c6link_wifi_stop(link: ?*c.Link) callconv(.c) c.Ra8Err {
    const handle = opened(link) catch |err| return guardCode(err);
    const stopped = bare_mod.bareReq(handle, Id.stop);
    const deinit = bare_mod.bareReq(handle, Id.deinit);
    return if (stopped != Err.ok) stopped else deinit;
}

/// `fw_c6link_wifi_leave`: disconnect from the current access point.
pub export fn fw_c6link_wifi_leave(link: ?*c.Link) callconv(.c) c.Ra8Err {
    const handle = opened(link) catch |err| return guardCode(err);
    return bare_mod.bareReq(handle, Id.disconnect);
}

fn call(handle: *c.Link, req: *schema.RpcMessage, req_id: u32, resp_id: schema.RpcId) c.Ra8Err {
    var take = c.TakeCtx{ .link = handle, .out = null, .rpc_id = req_id };
    return rpc_call.call(handle, req, resp_id, take_mod.priv_c6link_take_resp, &take);
}

fn doInit(handle: *c.Link) c.Ra8Err {
    const set = wifi_init.cfg();
    const cfg = schema.WifiInitConfig{
        .static_rx_buf_num = set.static_rx_buf_num,
        .dynamic_rx_buf_num = set.dynamic_rx_buf_num,
        .tx_buf_type = set.tx_buf_type,
        .static_tx_buf_num = set.static_tx_buf_num,
        .dynamic_tx_buf_num = set.dynamic_tx_buf_num,
        .rx_mgmt_buf_type = set.rx_mgmt_buf_type,
        .rx_mgmt_buf_num = set.rx_mgmt_buf_num,
        .ampdu_rx_enable = set.ampdu_rx_enable,
        .ampdu_tx_enable = set.ampdu_tx_enable,
        .nvs_enable = set.nvs_enable,
        .rx_ba_win = set.rx_ba_win,
        .beacon_max_len = set.beacon_max_len,
        .mgmt_sbuf_num = set.mgmt_sbuf_num,
        .feature_caps = set.feature_caps,
        .sta_disconnected_pm = set.sta_disconnected_pm != 0,
        .espnow_max_encrypt_num = set.espnow_max_encrypt_num,
        .tx_hetb_queue_num = set.tx_hetb_queue_num,
        .magic = set.magic,
    };
    var req = schema.RpcMessage.initCmd(0, .{ .wifi_init = .{ .cfg = cfg } });
    return call(handle, &req, Id.init, .resp_wifi_init);
}

fn doMode(handle: *c.Link) c.Ra8Err {
    var req = schema.RpcMessage.initCmd(0, .{ .set_wifi_mode = .{ .mode = mode_sta } });
    return call(handle, &req, Id.set_mode, .resp_set_wifi_mode);
}

/// `fw_c6link_wifi_start`: initialise Wi-Fi, select station mode, then start.
pub export fn fw_c6link_wifi_start(link: ?*c.Link) callconv(.c) c.Ra8Err {
    const handle = opened(link) catch |err| return guardCode(err);
    const inited = doInit(handle);
    if (inited != Err.ok) return inited;
    const moded = doMode(handle);
    if (moded != Err.ok) return moded;
    return bare_mod.bareReq(handle, Id.start);
}

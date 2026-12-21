//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for station credential packing and association:
//! `fw_c6link_sta_cfg_set` and `fw_c6link_wifi_join`.

const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const Err = @import("abi_err.zig");
const rpc_call = @import("fw_c6link_call.zig");
const header = @import("c6link_rpc_c.zig");
const field_copy = @import("internal/field_copy.zig");
const sta_cfg = @import("internal/sta_cfg.zig");
const sta_policy = @import("internal/sta_policy.zig");

const c = header.c;
const schema = ra8_c6proto.schema;

pub const Id = struct {
    pub const set_config: u32 = @backingInt(schema.RpcId.req_wifi_set_config);
    pub const set_config_resp: u32 = @backingInt(schema.RpcId.resp_wifi_set_config);
    pub const connect: u32 = @backingInt(schema.RpcId.req_wifi_connect);
};

fn wipeCfg(cfg: *c.fw_c6link_sta_cfg_t) void {
    std.crypto.secureZero(u8, std.mem.asBytes(cfg));
}

/// `fw_c6link_sta_cfg_set`: fill a station record from two strings.
pub export fn fw_c6link_sta_cfg_set(
    cfg: ?*c.fw_c6link_sta_cfg_t,
    ssid: ?[*]const u8,
    pass: ?[*]const u8,
) callconv(.c) c.ra8_err_t {
    const dst = cfg orelse return Err.null_ptr;
    wipeCfg(dst);
    const name = ssid orelse return Err.null_ptr;

    const ssid_len = sta_cfg.length(name[0..dst.ssid.len]);
    const pass_len: u8 = if (pass) |p| sta_cfg.length(p[0..dst.pass.len]) else 0;
    sta_cfg.credentialsValid(ssid_len, pass_len) catch return Err.invalid_size;

    const ssid_out: [*]u8 = @ptrCast(&dst.ssid);
    const pass_out: [*]u8 = @ptrCast(&dst.pass);
    @memcpy(ssid_out[0..ssid_len], name[0..ssid_len]);
    if (pass) |p| @memcpy(pass_out[0..pass_len], p[0..pass_len]);
    dst.ssid_len = ssid_len;
    dst.pass_len = pass_len;
    return Err.ok;
}

fn setConfig(link: *c.fw_c6link_t, cfg: *const c.fw_c6link_sta_cfg_t) c.ra8_err_t {
    const policy = sta_policy.policy();
    const ssid_bytes: [*]const u8 = @ptrCast(&cfg.ssid);
    const pass_bytes: [*]const u8 = @ptrCast(&cfg.pass);
    const bssid_len = sta_policy.bssidLen(cfg.bssid_set);

    var sta: schema.WifiStaConfig = .{
        .scan_method = policy.scan_method,
        .sort_method = policy.sort_method,
        .channel = cfg.channel,
        .bssid_set = cfg.bssid_set,
        .threshold = .{ .authmode = policy.auth_threshold },
        .pmf_cfg = .{ .capable = policy.pmf_capable != 0 },
    };
    sta.ssid.copyFrom(ssid_bytes[0..cfg.ssid_len]) catch return Err.invalid_size;
    sta.password.copyFrom(pass_bytes[0..cfg.pass_len]) catch return Err.invalid_size;
    if (bssid_len > 0) {
        sta.bssid.copyFrom(cfg.bssid.octet[0..field_copy.Bound.mac_octets]) catch return Err.invalid_size;
    }

    var req = schema.RpcMessage.initCmd(0, .{ .wifi_set_config = .{
        .iface = policy.iface,
        .cfg = .{ .sta = sta },
    } });
    defer std.crypto.secureZero(u8, std.mem.asBytes(&req));

    var take = c.fw_c6link_take_ctx_t{ .link = link, .out = null, .rpc_id = Id.set_config };
    return rpc_call.call(link, &req, .resp_wifi_set_config, c.priv_c6link_take_resp, &take);
}

/// `fw_c6link_wifi_join`: store the credentials, then ask to connect.
pub export fn fw_c6link_wifi_join(link: ?*c.fw_c6link_t, cfg: ?*const c.fw_c6link_sta_cfg_t) callconv(.c) c.ra8_err_t {
    const handle = link orelse return Err.null_ptr;
    const record = cfg orelse return Err.null_ptr;
    if (!handle.open) return Err.not_initialized;
    sta_cfg.credentialsValid(record.ssid_len, record.pass_len) catch return Err.invalid_size;

    const configured = setConfig(handle, record);
    if (configured != Err.ok) return configured;
    return c.priv_c6link_bare_req(handle, Id.connect);
}

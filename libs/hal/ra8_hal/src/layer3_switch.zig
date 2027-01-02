//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_layer3_switch` â€” ESWM MFWD Layer-3 Ethernet switch forwarding table driver.

const common = @import("hal_common.zig");
const l3 = @import("internal/layer3_switch.zig");

const ok = common.ok;
const tag = "ra8_layer3_switch";

pub const Cfg = l3.Cfg;
pub const Route = l3.Route;
pub const HwState = l3.HwState;
pub const DefaultHw = l3.DefaultHw;

var state: l3.HwState = .{};

fn mapErr(err: l3.Error) u16 {
    return switch (err) {
        error.InvalidArg => common.err_invalid_arg,
        error.InvalidState => common.err_invalid_state,
        error.Exists => common.err_exists,
        error.NotInitialized => common.err_not_initialized,
        error.NotSupported => common.err_not_supported,
    };
}

pub fn ra8_layer3_switch_open(cfg_opt: ?*const Cfg) u16 {
    const cfg = cfg_opt orelse return common.nullPtr(tag, "open: null cfg");
    state.open(DefaultHw{}, cfg.*) catch |e| return mapErr(e);
    return ok;
}

pub fn ra8_layer3_switch_close() u16 {
    state.close(DefaultHw{}) catch |e| return mapErr(e);
    return ok;
}

pub fn ra8_layer3_switch_route_add(route_opt: ?*const Route) u16 {
    const route = route_opt orelse return common.nullPtr(tag, "route_add: null route");
    state.routeAdd(DefaultHw{}, route.*) catch |e| return mapErr(e);
    return ok;
}

pub fn ra8_layer3_switch_route_delete(dst_ip: u32, mask: u32) u16 {
    state.routeDelete(DefaultHw{}, dst_ip, mask) catch |e| return mapErr(e);
    return ok;
}

pub fn ra8_layer3_switch_route_lookup(dst_ip: u32, out_port_opt: ?*u8) u16 {
    const out_port = out_port_opt orelse return common.nullPtr(tag, "route_lookup: null out_port");
    if (!state.opened) return common.err_not_initialized;
    const port = state.lookup(dst_ip) orelse return common.err_not_found;
    out_port.* = port;
    return ok;
}

pub fn ra8_layer3_switch_status_get(out_open_opt: ?*u8, out_promisc_opt: ?*u8) u16 {
    const out_open = out_open_opt orelse return common.nullPtr(tag, "status: null out");
    const out_promisc = out_promisc_opt orelse return common.nullPtr(tag, "status: null out");
    out_open.* = @intFromBool(state.opened);
    out_promisc.* = @intFromBool(state.promiscuous);
    return ok;
}

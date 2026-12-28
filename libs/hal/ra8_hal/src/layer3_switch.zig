//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_layer3_switch_* (internal/layer3_switch.zig, RA8FW-535). Built as its own object in
//! libra8_hal.a (RA8FW-542) so an image links only the units it calls.

const common = @import("hal_common.zig");
const layer3_switch = @import("internal/layer3_switch.zig");
const val_ok = common.ok;
const val_err_invalid_arg = common.err_invalid_arg;
const val_err_null_ptr = common.err_null_ptr;
const val_err_invalid_state = common.err_invalid_state;
const val_err_not_supported = common.err_not_supported;
const val_err_exists = common.err_exists;
const val_err_not_initialized = common.err_not_initialized;
const ra8_log_emit_info_val = common.logInfoVal;
const ra8_log_emit_error = common.logError;

const l3sw_tag = "L3SW";
pub const l3sw_state_slot = common.SharedVar(layer3_switch.State, "__ra8_hal_layer3_switch_l3sw_state", .{});

fn l3swStatus(err: layer3_switch.Error) u16 {
    return switch (err) {
        error.InvalidArg => val_err_invalid_arg,
        error.Exists => val_err_exists,
        error.NotInitialized => val_err_not_initialized,
        error.NotSupported => val_err_not_supported,
        error.InvalidState => val_err_invalid_state,
    };
}

/// `ra8_err_t ra8_layer3_switch_open(const ra8_layer3_switch_cfg_t* cfg)`.
pub fn ra8_layer3_switch_open(cfg: ?*const layer3_switch.Cfg) u16 {
    const config = cfg orelse {
        ra8_log_emit_error(l3sw_tag, "cfg must not be nullptr");
        return val_err_null_ptr;
    };
    l3sw_state_slot.ptr().*.open(config.*) catch |err| return l3swStatus(err);
    ra8_log_emit_info_val(l3sw_tag, "l3sw open ports", config.port_count);
    return val_ok;
}

/// `ra8_err_t ra8_layer3_switch_route_add(const ra8_layer3_switch_route_t* route)`.
pub fn ra8_layer3_switch_route_add(route: ?*const layer3_switch.Route) u16 {
    if (route == null) {
        ra8_log_emit_error(l3sw_tag, "route must not be nullptr");
        return val_err_null_ptr;
    }
    l3sw_state_slot.ptr().*.route() catch |err| return l3swStatus(err);
    return val_ok;
}

/// `ra8_err_t ra8_layer3_switch_route_delete(uint32_t dst_ip, uint32_t mask)`.
pub fn ra8_layer3_switch_route_delete(dst_ip: u32, mask: u32) u16 {
    _ = dst_ip;
    _ = mask;
    l3sw_state_slot.ptr().*.route() catch |err| return l3swStatus(err);
    return val_ok;
}

/// `ra8_err_t ra8_layer3_switch_status_get(uint8_t* out_open, uint8_t* out_promisc)`.
pub fn ra8_layer3_switch_status_get(out_open: ?*u8, out_promisc: ?*u8) u16 {
    const open_out = out_open orelse {
        ra8_log_emit_error(l3sw_tag, "out_open must not be nullptr");
        return val_err_null_ptr;
    };
    const promisc_out = out_promisc orelse {
        ra8_log_emit_error(l3sw_tag, "out_promisc must not be nullptr");
        return val_err_null_ptr;
    };
    open_out.* = @intFromBool(l3sw_state_slot.ptr().*.opened);
    promisc_out.* = @intFromBool(l3sw_state_slot.ptr().*.promiscuous);
    return val_ok;
}

/// `ra8_err_t ra8_layer3_switch_close(void)`.
pub fn ra8_layer3_switch_close() u16 {
    l3sw_state_slot.ptr().*.close() catch |err| return l3swStatus(err);
    return val_ok;
}

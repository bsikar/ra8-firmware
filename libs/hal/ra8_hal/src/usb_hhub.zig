//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the USB host hub class driver (RA8FW-771), which replaces
//! ra8_usb_hhub. Same symbols, guard order, error codes and log strings.
//! Logic is in internal/usb_hhub.zig.

const common = @import("hal_common.zig");
const h = @import("internal/usb_hhub.zig");

const tag = "USBHHUB";
const ok = common.ok;
const invalid_state = common.err_invalid_state;
const hw_init_failed: u16 = 0x201;

inline fn ra8_usb_host_init(_p0: u8) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_host_deinit(_p0: u8) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_host_set_uact(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_set_uact;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_usb_host_bus_reset(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_bus_reset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_usb_host_setup_request(_p0: u8, _p1: *const h.Setup) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_setup_request;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_usb_set_address(_p0: u8, _p1: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_set_address;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

const Host = struct {
    pub fn busReset(_: Host, speed: u8, assert_reset: bool) u16 {
        return ra8_usb_host_bus_reset(speed, assert_reset);
    }
    pub fn setAddress(_: Host, speed: u8, address: u8) u16 {
        return ra8_usb_set_address(speed, address);
    }
    pub fn setup(_: Host, speed: u8, s: h.Setup) u16 {
        return ra8_usb_host_setup_request(speed, &s);
    }
};

var state: h.Hub = .{};

/// Initialised and attached, else invalid_state.
fn ready() ?u16 {
    if (!state.initialized or !state.attached) return invalid_state;
    return null;
}

fn portGuard(port: u8) ?u16 {
    if (ready()) |e| return e;
    if (!state.portOk(port)) return common.err_invalid_arg;
    return null;
}

pub fn ra8_usb_hhub_init(speed: u8) u16 {
    if (speed != 0 and speed != 1) return common.err_invalid_arg;
    const usb_err = ra8_usb_host_init(speed);
    if (usb_err != ok) {
        common.logErrorVal(tag, "ra8_usb_host_init failed", usb_err);
        return hw_init_failed;
    }
    state = .{ .initialized = true, .speed = speed };
    common.logInfoVal(tag, "host-HUB ready", speed);
    return ok;
}

pub fn ra8_usb_hhub_close() u16 {
    if (!state.initialized) return invalid_state;
    _ = ra8_usb_host_set_uact(state.speed, false);
    const err = ra8_usb_host_deinit(state.speed);
    state.initialized = false;
    state.attached = false;
    state.attach_cb = null;
    state.attach_ctx = null;
    state.step = .idle;
    return err;
}

pub fn ra8_usb_hhub_attach_callback(on_attach: ?h.AttachFn, ctx: ?*anyopaque) u16 {
    if (!state.initialized) return invalid_state;
    state.attach_cb = on_attach;
    state.attach_ctx = ctx;
    return ok;
}

pub fn ra8_usb_hhub_get_port_count(count: ?*u8) u16 {
    const out = count orelse {
        common.logError(tag, "get_port_count: count");
        return common.err_null_ptr;
    };
    if (ready()) |e| return e;
    out.* = state.device.port_count;
    return ok;
}

pub fn ra8_usb_hhub_get_port_status(port: u8, status: ?*u32) u16 {
    const out = status orelse {
        common.logError(tag, "get_port_status: status");
        return common.err_null_ptr;
    };
    if (portGuard(port)) |e| return e;
    out.* = 0;
    return (Host{}).setup(state.speed, h.portStatus(port));
}

pub fn ra8_usb_hhub_set_port_feature(port: u8, feature: u16) u16 {
    if (portGuard(port)) |e| return e;
    return (Host{}).setup(state.speed, h.portFeature(port, feature, true));
}

pub fn ra8_usb_hhub_clear_port_feature(port: u8, feature: u16) u16 {
    if (portGuard(port)) |e| return e;
    return (Host{}).setup(state.speed, h.portFeature(port, feature, false));
}

pub fn ra8_usb_hhub_step() u16 {
    if (!state.initialized) return invalid_state;
    return state.advance(Host{});
}

//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the USB device HID class (RA8FW-743). The single class
//! state lives here; the ra8_usb_* primitives stay in ra8_usb_device.

const common = @import("hal_common.zig");
const phid = @import("internal/usb_phid.zig");
const pvnd = @import("internal/usb_pvnd.zig");

const tag = "USBPHID";

inline fn ra8_usb_device_init(_p0: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_device_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_device_deinit(_p0: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_device_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_device_attach(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_device.zig").ra8_usb_device_attach;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_usb_configure_endpoint(_p0: u8, _p1: u8, _p2: u8, _p3: u8, _p4: u8, _p5: u16) u16 {
    const target = @import("usb_device.zig").ra8_usb_configure_endpoint;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4), common.coerceArg(P[5].?, _p5)));
}
inline fn ra8_usb_queue_in(_p0: u8, _p1: u8, _p2: [*]const u8, _p3: u16) u16 {
    const target = @import("usb_xfer.zig").ra8_usb_queue_in;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_usb_queue_out(_p0: u8, _p1: u8, _p2: [*]u8, _p3: *u16, _p4: bool) u16 {
    const target = @import("usb_xfer.zig").ra8_usb_queue_out;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_usb_control_response(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_xfer.zig").ra8_usb_control_response;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

pub const state_slot = common.SharedVar(phid.State, "__ra8_hal_usb_phid_state", .{});

/// Binds internal/usb_phid.zig to the C primitives and the log sink.
const C = struct {
    pub fn deviceInit(_: C, speed: u8) u16 {
        return ra8_usb_device_init(speed);
    }
    pub fn deviceDeinit(_: C, speed: u8) u16 {
        return ra8_usb_device_deinit(speed);
    }
    pub fn deviceAttach(_: C, speed: u8, attached: bool) u16 {
        return ra8_usb_device_attach(speed, attached);
    }
    pub fn configureEndpoint(_: C, speed: u8, pipe: u8, ep: u8, dir: u8, kind: u8, mp: u16) u16 {
        return ra8_usb_configure_endpoint(speed, pipe, ep, dir, kind, mp);
    }
    pub fn queueIn(_: C, speed: u8, pipe: u8, data: [*]const u8, len: u16) u16 {
        return ra8_usb_queue_in(speed, pipe, data, len);
    }
    pub fn queueOut(_: C, speed: u8, pipe: u8, buf: [*]u8, inout: *u16, rearm: bool) u16 {
        return ra8_usb_queue_out(speed, pipe, buf, inout, rearm);
    }
    pub fn controlResponse(_: C, speed: u8, accept: bool) u16 {
        return ra8_usb_control_response(speed, accept);
    }
    pub const logError = common.Log(tag).logError;
    pub const logErrorVal = common.Log(tag).logErrorVal;
    pub const logInfoVal = common.Log(tag).logInfoVal;
};

pub fn ra8_usb_phid_init(speed: u8) u16 {
    return state_slot.ptr().*.init(C{}, speed);
}

pub fn ra8_usb_phid_close() u16 {
    return state_slot.ptr().*.close(C{});
}

pub fn ra8_usb_phid_set_descriptors(report: ?[*]const u8, report_len: u16, hid: ?[*]const u8, hid_len: u16) u16 {
    return state_slot.ptr().*.setDescriptors(C{}, report, report_len, hid, hid_len);
}

pub fn ra8_usb_phid_send_report(report_id: u8, payload: ?[*]const u8, len: u16) u16 {
    return state_slot.ptr().*.sendReport(C{}, report_id, payload, len);
}

pub fn ra8_usb_phid_recv_report(report_id: u8, buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    _ = report_id; // informational: the Report descriptor declares the IDs
    return state_slot.ptr().*.recvReport(C{}, buf, max_len, got_len);
}

pub fn ra8_usb_phid_attach_setup_handler(cb: ?pvnd.SetupFn, ctx: ?*anyopaque) u16 {
    return state_slot.ptr().*.attachSetupHandler(cb, ctx);
}

pub fn ra8_usb_phid_handle_setup(setup: ?*const pvnd.Setup) u16 {
    return state_slot.ptr().*.handleSetup(C{}, setup);
}

pub fn ra8_usb_phid_get_idle(out: ?*u8) u16 {
    return state_slot.ptr().*.getIdle(C{}, out);
}

pub fn ra8_usb_phid_get_protocol(out: ?*u8) u16 {
    return state_slot.ptr().*.getProtocol(C{}, out);
}

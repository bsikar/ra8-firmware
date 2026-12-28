//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB CDC-ACM (RA8FW-623). The USB device stack lives in
//! usb_device.zig and is bound here as the `usb` ops value.

const common = @import("hal_common.zig");
const cdc = @import("internal/usb_cdc.zig");

const tag = "USBCDC";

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
inline fn ra8_usb_queue_in(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u16) u16 {
    const target = @import("usb_xfer.zig").ra8_usb_queue_in;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_usb_queue_out(_p0: u8, _p1: u8, _p2: [*]u8, _p3: *u16, _p4: bool) u16 {
    const target = @import("usb_xfer.zig").ra8_usb_queue_out;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_usb_dcp_out_arm(_p0: u8) u16 {
    const target = @import("usb_host_ctrl.zig").ra8_usb_dcp_out_arm;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_usb_dcp_out_read(_p0: u8, _p1: [*]u8, _p2: u16, _p3: *u16) u16 {
    const target = @import("usb_host_ctrl.zig").ra8_usb_dcp_out_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_usb_control_response(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_xfer.zig").ra8_usb_control_response;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

const Usb = struct {
    pub fn deviceInit(_: Usb, speed: u8) u16 {
        return ra8_usb_device_init(speed);
    }
    pub fn deviceDeinit(_: Usb, speed: u8) u16 {
        return ra8_usb_device_deinit(speed);
    }
    pub fn attach(_: Usb, speed: u8, attached: bool) u16 {
        return ra8_usb_device_attach(speed, attached);
    }
    pub fn configureEndpoint(_: Usb, speed: u8, pipe: u8, ep: u8, dir: u8, ty: u8, mp: u16) u16 {
        return ra8_usb_configure_endpoint(speed, pipe, ep, dir, ty, mp);
    }
    pub fn queueIn(_: Usb, speed: u8, pipe: u8, data: ?[*]const u8, len: u16) u16 {
        return ra8_usb_queue_in(speed, pipe, data, len);
    }
    pub fn queueOut(_: Usb, speed: u8, pipe: u8, buf: [*]u8, inout_len: *u16, rearm: bool) u16 {
        return ra8_usb_queue_out(speed, pipe, buf, inout_len, rearm);
    }
    pub fn dcpOutArm(_: Usb, speed: u8) u16 {
        return ra8_usb_dcp_out_arm(speed);
    }
    pub fn dcpOutRead(_: Usb, speed: u8, buf: [*]u8, cap: u16, out_rx: *u16) u16 {
        return ra8_usb_dcp_out_read(speed, buf, cap, out_rx);
    }
    pub fn controlResponse(_: Usb, speed: u8, accept: bool) u16 {
        return ra8_usb_control_response(speed, accept);
    }
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub const state_slot = common.SharedVar(cdc.State, "__ra8_hal_usb_cdc_state", .{});

fn fail(msg: [:0]const u8) u16 {
    common.logError(tag, msg);
    return common.err_null_ptr;
}

/// Test-only helper exported for host integration tests.
pub fn ra8_usb_cdc_test_apply_line_coding(data: ?[*]const u8, len: u16) void {
    cdc.applyLineCoding(&state_slot.ptr().*, data, len);
}

pub fn ra8_usb_cdc_init(speed: u8) u16 {
    return cdc.init(&state_slot.ptr().*, Usb{}, speed);
}

pub fn ra8_usb_cdc_deinit() u16 {
    return cdc.deinit(&state_slot.ptr().*, Usb{});
}

pub fn ra8_usb_cdc_attach(attached: bool) u16 {
    return cdc.attach(&state_slot.ptr().*, Usb{}, attached);
}

pub fn ra8_usb_cdc_send(data: ?[*]const u8, len: u16) u16 {
    return cdc.send(&state_slot.ptr().*, Usb{}, data, len);
}

pub fn ra8_usb_cdc_recv(out_buf: ?[*]u8, inout_len: ?*u16) u16 {
    const buf = out_buf orelse return fail("cdc_recv: out_buf");
    const len = inout_len orelse return fail("cdc_recv: inout_len");
    return cdc.recv(&state_slot.ptr().*, Usb{}, buf, len);
}

pub fn ra8_usb_cdc_handle_setup(setup: ?*const cdc.Setup) u16 {
    const s = setup orelse return fail("handle_setup: setup");
    return cdc.handleSetup(&state_slot.ptr().*, Usb{}, s);
}

pub fn ra8_usb_cdc_get_line_coding(out: ?*cdc.LineCoding) u16 {
    const o = out orelse return fail("get_line_coding: out");
    if (!state_slot.ptr().*.initialized) return common.err_invalid_state;
    o.* = state_slot.ptr().*.coding;
    return common.ok;
}

pub fn ra8_usb_cdc_get_line_state(out_dtr: ?*bool, out_rts: ?*bool) u16 {
    const d = out_dtr orelse return fail("get_line_state: out_dtr");
    const r = out_rts orelse return fail("get_line_state: out_rts");
    if (!state_slot.ptr().*.initialized) return common.err_invalid_state;
    d.* = state_slot.ptr().*.dtr;
    r.* = state_slot.ptr().*.rts;
    return common.ok;
}

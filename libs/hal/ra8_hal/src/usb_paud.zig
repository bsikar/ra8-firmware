//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_usb_paud (RA8FW-614). The ra8_usb_* device core stays
//! in C; this file binds it as the ops value and keeps the one state.

const common = @import("hal_common.zig");
const pa = @import("internal/usb_paud.zig");

const tag = "USBPAUD";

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

const Usb = struct {
    pub fn deviceInit(_: Usb, speed: u8) u16 {
        return ra8_usb_device_init(speed);
    }
    pub fn deviceDeinit(_: Usb, speed: u8) u16 {
        return ra8_usb_device_deinit(speed);
    }
    pub fn deviceAttach(_: Usb, speed: u8, attached: bool) u16 {
        return ra8_usb_device_attach(speed, attached);
    }
    pub fn configureEndpoint(_: Usb, speed: u8, pipe: u8, ep: u8, dir: u8, ty: u8, mp: u16) u16 {
        return ra8_usb_configure_endpoint(speed, pipe, ep, dir, ty, mp);
    }
    pub fn queueIn(_: Usb, speed: u8, pipe: u8, data: [*]const u8, len: u16) u16 {
        return ra8_usb_queue_in(speed, pipe, data, len);
    }
    pub fn queueOut(_: Usb, speed: u8, pipe: u8, buf: [*]u8, inout: *u16, rearm: bool) u16 {
        return ra8_usb_queue_out(speed, pipe, buf, inout, rearm);
    }
    pub fn controlResponse(_: Usb, speed: u8, accept: bool) u16 {
        return ra8_usb_control_response(speed, accept);
    }
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
    pub const infoVal = common.Log(tag).infoVal;
};

pub const state_slot = common.SharedVar(pa.State, "__ra8_hal_usb_paud_state", .{});
const usb = Usb{};

pub fn ra8_usb_paud_init(speed: u8) u16 {
    return pa.init(&state_slot.ptr().*, usb, speed);
}

pub fn ra8_usb_paud_close() u16 {
    return pa.close(&state_slot.ptr().*, usb);
}

pub fn ra8_usb_paud_set_descriptors(desc: ?[*]const u8, desc_len: u16) u16 {
    return pa.setDescriptors(&state_slot.ptr().*, usb, desc, desc_len);
}

pub fn ra8_usb_paud_send_frame(frame: ?[*]const u8, len: u16) u16 {
    return pa.sendFrame(&state_slot.ptr().*, usb, frame, len);
}

pub fn ra8_usb_paud_recv_frame(buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    return pa.recvFrame(&state_slot.ptr().*, usb, buf, max_len, got_len);
}

pub fn ra8_usb_paud_set_format(format: pa.Format) u16 {
    return pa.setFormat(&state_slot.ptr().*, format);
}

pub fn ra8_usb_paud_get_format(out_format: ?*pa.Format) u16 {
    const out = out_format orelse {
        usb.err("get_format: out_format");
        return pa.null_ptr;
    };
    if (!state_slot.ptr().*.initialized) return pa.invalid_state;
    out.* = state_slot.ptr().*.format;
    return pa.ok;
}

pub fn ra8_usb_paud_set_volume(volume_q8_8: i16) u16 {
    if (!state_slot.ptr().*.initialized) return pa.invalid_state;
    state_slot.ptr().*.volume_q8_8 = volume_q8_8;
    return pa.ok;
}

pub fn ra8_usb_paud_get_volume(out_volume: ?*i16) u16 {
    const out = out_volume orelse {
        usb.err("get_volume: out_volume");
        return pa.null_ptr;
    };
    if (!state_slot.ptr().*.initialized) return pa.invalid_state;
    out.* = state_slot.ptr().*.volume_q8_8;
    return pa.ok;
}

pub fn ra8_usb_paud_attach_setup_handler(setup_fn: ?pa.SetupFn, ctx: ?*anyopaque) u16 {
    if (!state_slot.ptr().*.initialized) return pa.invalid_state;
    state_slot.ptr().*.setup_cb = setup_fn;
    state_slot.ptr().*.setup_ctx = ctx;
    return pa.ok;
}

pub fn ra8_usb_paud_handle_setup(setup: ?*const pa.Setup) u16 {
    return pa.handleSetup(&state_slot.ptr().*, usb, setup);
}

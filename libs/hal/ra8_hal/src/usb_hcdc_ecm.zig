//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB host CDC-ECM class driver.

const common = @import("hal_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const ecm = @import("internal/usb_hcdc_ecm.zig");

const tag = "USBHCDCECM";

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
inline fn ra8_usb_host_setup_request(_p0: u8, _p1: *const hc.SetupPacket) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_setup_request;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_usb_set_address(_p0: u8, _p1: u8) u16 {
    const target = @import("usb_device.zig").ra8_usb_set_address;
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

pub const state_slot = common.SharedVar(ecm.State, "__ra8_hal_usb_hcdc_ecm_state", .{});

const Ops = struct {
    pub fn hostInit(_: Ops, speed: u8) u16 {
        return ra8_usb_host_init(speed);
    }
    pub fn hostDeinit(_: Ops, speed: u8) u16 {
        return ra8_usb_host_deinit(speed);
    }
    pub fn hostSetUact(_: Ops, speed: u8, en: bool) u16 {
        return ra8_usb_host_set_uact(speed, en);
    }
    pub fn hostBusReset(_: Ops, speed: u8, rst: bool) u16 {
        return ra8_usb_host_bus_reset(speed, rst);
    }
    pub fn hostSetupRequest(_: Ops, speed: u8, setup: *const hc.SetupPacket) u16 {
        return ra8_usb_host_setup_request(speed, setup);
    }
    pub fn setAddress(_: Ops, speed: u8, addr: u8) u16 {
        return ra8_usb_set_address(speed, addr);
    }
    pub fn configureEndpoint(_: Ops, speed: u8, pipe: u8, ep: u8, dir: u8, ty: u8, mp: u16) u16 {
        return ra8_usb_configure_endpoint(speed, pipe, ep, dir, ty, mp);
    }
    pub fn queueIn(_: Ops, speed: u8, pipe: u8, data: ?[*]const u8, len: u16) u16 {
        return ra8_usb_queue_in(speed, pipe, data, len);
    }
    pub fn queueOut(_: Ops, speed: u8, pipe: u8, buf: [*]u8, inout_len: *u16, rearm: bool) u16 {
        return ra8_usb_queue_out(speed, pipe, buf, inout_len, rearm);
    }
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_usb_hcdc_ecm_init(speed: u8) u16 {
    return ecm.init(Ops{}, &state_slot.ptr().*, speed);
}
pub fn ra8_usb_hcdc_ecm_close() u16 {
    return ecm.close(Ops{}, &state_slot.ptr().*);
}
pub fn ra8_usb_hcdc_ecm_attach_callback(on_attach: ?ecm.AttachFn, ctx: ?*anyopaque) u16 {
    return ecm.attachCallback(&state_slot.ptr().*, on_attach, ctx);
}
pub fn ra8_usb_hcdc_ecm_send_frame(buf: ?[*]const u8, len: u16) u16 {
    return ecm.sendFrame(Ops{}, &state_slot.ptr().*, buf, len);
}
pub fn ra8_usb_hcdc_ecm_recv_frame(buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    return ecm.recvFrame(Ops{}, &state_slot.ptr().*, buf, max_len, got_len);
}
pub fn ra8_usb_hcdc_ecm_set_packet_filter(filter_mask: u16) u16 {
    return ecm.setPacketFilter(Ops{}, &state_slot.ptr().*, filter_mask);
}
pub fn ra8_usb_hcdc_ecm_get_link_status(out_link: ?*u8) u16 {
    return ecm.getLinkStatus(Ops{}, &state_slot.ptr().*, out_link);
}
pub fn ra8_usb_hcdc_ecm_parse_mac(chars: ?[*]const u8, out_mac: ?[*]u8) u16 {
    return ecm.parseMac(Ops{}, chars, out_mac);
}
pub fn ra8_usb_hcdc_ecm_step() u16 {
    return ecm.step(Ops{}, &state_slot.ptr().*);
}

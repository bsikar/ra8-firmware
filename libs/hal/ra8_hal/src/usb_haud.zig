//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB host Audio 1.0 class driver.

const common = @import("hal_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const haud = @import("internal/usb_haud.zig");

const tag = "USBHAUD";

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

pub const state_slot = common.SharedVar(haud.State, "__ra8_hal_usb_haud_state", .{});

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

pub fn ra8_usb_haud_init(speed: u8) u16 {
    return haud.init(Ops{}, &state_slot.ptr().*, speed);
}
pub fn ra8_usb_haud_close() u16 {
    return haud.close(Ops{}, &state_slot.ptr().*);
}
pub fn ra8_usb_haud_attach_callback(on_attach: ?haud.AttachFn, ctx: ?*anyopaque) u16 {
    return haud.attachCallback(&state_slot.ptr().*, on_attach, ctx);
}
pub fn ra8_usb_haud_set_format(channel_count: u8, bits_per_sample: u8, sample_rate_hz: u32) u16 {
    return haud.setFormat(Ops{}, &state_slot.ptr().*, channel_count, bits_per_sample, sample_rate_hz);
}
pub fn ra8_usb_haud_set_volume(channel: u8, volume: i16) u16 {
    return haud.setVolume(Ops{}, &state_slot.ptr().*, channel, volume);
}
pub fn ra8_usb_haud_set_mute(channel: u8, mute: bool) u16 {
    return haud.setMute(Ops{}, &state_slot.ptr().*, channel, mute);
}
pub fn ra8_usb_haud_send_samples(buf: ?[*]const u8, len_bytes: u16) u16 {
    return haud.sendSamples(Ops{}, &state_slot.ptr().*, buf, len_bytes);
}
pub fn ra8_usb_haud_recv_samples(buf: ?[*]u8, max_len_bytes: u16, got_len_bytes: ?*u16) u16 {
    return haud.recvSamples(Ops{}, &state_slot.ptr().*, buf, max_len_bytes, got_len_bytes);
}
pub fn ra8_usb_haud_step() u16 {
    return haud.step(Ops{}, &state_slot.ptr().*);
}

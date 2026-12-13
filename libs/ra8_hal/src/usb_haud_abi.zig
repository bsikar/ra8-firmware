//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB host Audio 1.0 class driver (was ra8_usb_haud.c).

const common = @import("abi_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const haud = @import("internal/usb_haud.zig");

const tag = "USBHAUD";

extern fn ra8_usb_host_init(speed: u8) u16;
extern fn ra8_usb_host_deinit(speed: u8) u16;
extern fn ra8_usb_host_set_uact(speed: u8, enable: bool) u16;
extern fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) u16;
extern fn ra8_usb_host_setup_request(speed: u8, setup: *const hc.SetupPacket) u16;
extern fn ra8_usb_set_address(speed: u8, addr: u8) u16;
extern fn ra8_usb_configure_endpoint(speed: u8, pipe: u8, ep: u8, dir: u8, ty: u8, mp: u16) u16;
extern fn ra8_usb_queue_in(speed: u8, pipe: u8, data: ?[*]const u8, len: u16) u16;
extern fn ra8_usb_queue_out(speed: u8, pipe: u8, buf: [*]u8, inout_len: *u16, rearm: bool) u16;

var s_state: haud.State = .{};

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
    pub fn infoVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_info_val(tag, msg, val);
    }
    pub fn err(_: Ops, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn errVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

export fn ra8_usb_haud_init(speed: u8) u16 {
    return haud.init(Ops{}, &s_state, speed);
}
export fn ra8_usb_haud_close() u16 {
    return haud.close(Ops{}, &s_state);
}
export fn ra8_usb_haud_attach_callback(on_attach: ?haud.AttachFn, ctx: ?*anyopaque) u16 {
    return haud.attachCallback(&s_state, on_attach, ctx);
}
export fn ra8_usb_haud_set_format(channel_count: u8, bits_per_sample: u8, sample_rate_hz: u32) u16 {
    return haud.setFormat(Ops{}, &s_state, channel_count, bits_per_sample, sample_rate_hz);
}
export fn ra8_usb_haud_set_volume(channel: u8, volume: i16) u16 {
    return haud.setVolume(Ops{}, &s_state, channel, volume);
}
export fn ra8_usb_haud_set_mute(channel: u8, mute: bool) u16 {
    return haud.setMute(Ops{}, &s_state, channel, mute);
}
export fn ra8_usb_haud_send_samples(buf: ?[*]const u8, len_bytes: u16) u16 {
    return haud.sendSamples(Ops{}, &s_state, buf, len_bytes);
}
export fn ra8_usb_haud_recv_samples(buf: ?[*]u8, max_len_bytes: u16, got_len_bytes: ?*u16) u16 {
    return haud.recvSamples(Ops{}, &s_state, buf, max_len_bytes, got_len_bytes);
}
export fn ra8_usb_haud_step() u16 {
    return haud.step(Ops{}, &s_state);
}

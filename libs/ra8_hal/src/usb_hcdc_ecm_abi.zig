//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB host CDC-ECM class driver (was ra8_usb_hcdc_ecm.c).

const common = @import("abi_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const ecm = @import("internal/usb_hcdc_ecm.zig");

const tag = "USBHCDCECM";

extern fn ra8_usb_host_init(speed: u8) u16;
extern fn ra8_usb_host_deinit(speed: u8) u16;
extern fn ra8_usb_host_set_uact(speed: u8, enable: bool) u16;
extern fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) u16;
extern fn ra8_usb_host_setup_request(speed: u8, setup: *const hc.SetupPacket) u16;
extern fn ra8_usb_set_address(speed: u8, addr: u8) u16;
extern fn ra8_usb_configure_endpoint(speed: u8, pipe: u8, ep: u8, dir: u8, ty: u8, mp: u16) u16;
extern fn ra8_usb_queue_in(speed: u8, pipe: u8, data: ?[*]const u8, len: u16) u16;
extern fn ra8_usb_queue_out(speed: u8, pipe: u8, buf: [*]u8, inout_len: *u16, rearm: bool) u16;

var s_state: ecm.State = .{};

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

export fn ra8_usb_hcdc_ecm_init(speed: u8) u16 {
    return ecm.init(Ops{}, &s_state, speed);
}
export fn ra8_usb_hcdc_ecm_close() u16 {
    return ecm.close(Ops{}, &s_state);
}
export fn ra8_usb_hcdc_ecm_attach_callback(on_attach: ?ecm.AttachFn, ctx: ?*anyopaque) u16 {
    return ecm.attachCallback(&s_state, on_attach, ctx);
}
export fn ra8_usb_hcdc_ecm_send_frame(buf: ?[*]const u8, len: u16) u16 {
    return ecm.sendFrame(Ops{}, &s_state, buf, len);
}
export fn ra8_usb_hcdc_ecm_recv_frame(buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    return ecm.recvFrame(Ops{}, &s_state, buf, max_len, got_len);
}
export fn ra8_usb_hcdc_ecm_set_packet_filter(filter_mask: u16) u16 {
    return ecm.setPacketFilter(Ops{}, &s_state, filter_mask);
}
export fn ra8_usb_hcdc_ecm_get_link_status(out_link: ?*u8) u16 {
    return ecm.getLinkStatus(Ops{}, &s_state, out_link);
}
export fn ra8_usb_hcdc_ecm_parse_mac(chars: ?[*]const u8, out_mac: ?[*]u8) u16 {
    return ecm.parseMac(Ops{}, chars, out_mac);
}
export fn ra8_usb_hcdc_ecm_step() u16 {
    return ecm.step(Ops{}, &s_state);
}

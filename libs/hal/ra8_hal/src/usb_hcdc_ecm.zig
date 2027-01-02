//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB host CDC-ECM class driver.

const common = @import("hal_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const ecm = @import("internal/usb_hcdc_ecm.zig");

const tag = "USBHCDCECM";

const ra8_usb_host_init = @import("usb_irq.zig").ra8_usb_host_init;
const ra8_usb_host_deinit = @import("usb_irq.zig").ra8_usb_host_deinit;
const ra8_usb_host_set_uact = @import("usb_irq.zig").ra8_usb_host_set_uact;
const ra8_usb_host_bus_reset = @import("usb_irq.zig").ra8_usb_host_bus_reset;
const ra8_usb_host_setup_request = @import("usb_irq.zig").ra8_usb_host_setup_request;
const ra8_usb_set_address = @import("usb_device.zig").ra8_usb_set_address;
const ra8_usb_configure_endpoint = @import("usb_device.zig").ra8_usb_configure_endpoint;
const ra8_usb_queue_in = @import("usb_xfer.zig").ra8_usb_queue_in;
const ra8_usb_queue_out = @import("usb_xfer.zig").ra8_usb_queue_out;

var state: ecm.State = .{};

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
    return ecm.init(Ops{}, &state, speed);
}
pub fn ra8_usb_hcdc_ecm_close() u16 {
    return ecm.close(Ops{}, &state);
}
pub fn ra8_usb_hcdc_ecm_attach_callback(on_attach: ?ecm.AttachFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return ecm.attachCallback(&state, on_attach, ctx);
}
pub fn ra8_usb_hcdc_ecm_send_frame(buf: ?[*]const u8, len: u16) u16 {
    return ecm.sendFrame(Ops{}, &state, buf, len);
}
pub fn ra8_usb_hcdc_ecm_recv_frame(buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    return ecm.recvFrame(Ops{}, &state, buf, max_len, got_len);
}
pub fn ra8_usb_hcdc_ecm_set_packet_filter(filter_mask: u16) u16 {
    return ecm.setPacketFilter(Ops{}, &state, filter_mask);
}
pub fn ra8_usb_hcdc_ecm_get_link_status(out_link: ?*u8) u16 {
    return ecm.getLinkStatus(Ops{}, &state, out_link);
}
pub fn ra8_usb_hcdc_ecm_parse_mac(chars: ?[*]const u8, out_mac: ?[*]u8) u16 {
    return ecm.parseMac(Ops{}, chars, out_mac);
}
pub fn ra8_usb_hcdc_ecm_step() u16 {
    return ecm.step(Ops{}, &state);
}

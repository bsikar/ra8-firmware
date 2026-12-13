//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB host HID class driver (was ra8_usb_hhid.c).

const common = @import("abi_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const hhid = @import("internal/usb_hhid.zig");

const tag = "USBHHID";

extern fn priv_pick(speed: u8) ?*volatile anyopaque;
extern fn ra8_usb_host_init(speed: u8) u16;
extern fn ra8_usb_host_deinit(speed: u8) u16;
extern fn ra8_usb_host_set_uact(speed: u8, enable: bool) u16;
extern fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) u16;
extern fn ra8_usb_host_setup_request(speed: u8, setup: *const hc.SetupPacket) u16;
extern fn ra8_usb_set_address(speed: u8, addr: u8) u16;
extern fn ra8_usb_configure_endpoint(speed: u8, pipe: u8, ep: u8, dir: u8, ty: u8, mp: u16) u16;
extern fn ra8_usb_queue_out(speed: u8, pipe: u8, buf: [*]u8, inout_len: *u16, rearm: bool) u16;

var s_state: hhid.State = .{};

const Reg = struct {
    ptr: *volatile anyopaque,
    pub fn read16(self: Reg, off: usize) u16 {
        return @as(*volatile u16, @ptrFromInt(@intFromPtr(self.ptr) + off)).*;
    }
    pub fn write16(self: Reg, off: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(@intFromPtr(self.ptr) + off)).* = val;
    }
};

const Ops = struct {
    pub fn pick(_: Ops, speed: u8) ?Reg {
        const ptr = priv_pick(speed) orelse return null;
        return .{ .ptr = ptr };
    }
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

export fn ra8_usb_hhid_init(speed: u8) u16 {
    return hhid.init(Ops{}, &s_state, speed);
}
export fn ra8_usb_hhid_close() u16 {
    return hhid.close(Ops{}, &s_state);
}
export fn ra8_usb_hhid_attach_callback(on_attach: ?hhid.AttachFn, ctx: ?*anyopaque) u16 {
    return hhid.attachCallback(&s_state, on_attach, ctx);
}
export fn ra8_usb_hhid_get_report(target_report_type: u8, target_report_id: u8, out_buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    return hhid.getReport(Ops{}, &s_state, target_report_type, target_report_id, out_buf, max_len, got_len);
}
export fn ra8_usb_hhid_set_report(target_report_type: u8, target_report_id: u8, in_buf: ?[*]const u8, len: u16) u16 {
    return hhid.setReport(Ops{}, &s_state, target_report_type, target_report_id, in_buf, len);
}
export fn ra8_usb_hhid_set_idle(duration: u8, report_id: u8) u16 {
    return hhid.setIdle(Ops{}, &s_state, duration, report_id);
}
export fn ra8_usb_hhid_set_protocol(boot_or_report: u8) u16 {
    return hhid.setProtocol(Ops{}, &s_state, boot_or_report);
}
export fn ra8_usb_hhid_get_input_report(out_buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    return hhid.getInputReport(Ops{}, &s_state, out_buf, max_len, got_len);
}
export fn ra8_usb_hhid_step() u16 {
    return hhid.step(Ops{}, &s_state);
}

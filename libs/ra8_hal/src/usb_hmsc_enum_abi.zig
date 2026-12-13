//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB host Mass Storage Class enumeration (was ra8_usb_hmsc_enum.c).

const common = @import("abi_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const hmsc = @import("internal/usb_hmsc.zig");
const henum = @import("internal/usb_hmsc_enum.zig");

const tag = "USBHMSC";

extern var g_usb_hmsc_state: hmsc.HmscState;
extern fn ra8_delay_ms(ms: u32) void;
extern fn ra8_time_ms() u32;
extern fn ra8_usb_host_line_state(speed: u8) u16;
extern fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) u16;
extern fn ra8_usb_host_set_uact(speed: u8, enable: bool) u16;
extern fn ra8_usb_host_set_target(speed: u8, dev_addr: u8) u16;
extern fn ra8_usb_host_control_xfer(speed: u8, setup: *const hc.SetupPacket, data: ?[*]u8, len: u16, out_rx: ?*u16) u16;
extern fn ra8_usb_host_pipe_setup(speed: u8, pipe: u8, dev_addr: u8, ep_num: u8, d2h: bool, mp: u16) u16;

const Ops = struct {
    pub fn delayMs(_: Ops, ms: u32) void {
        ra8_delay_ms(ms);
    }
    pub fn timeMs(_: Ops) u32 {
        return ra8_time_ms();
    }
    pub fn lineState(_: Ops, speed: u8) u16 {
        return ra8_usb_host_line_state(speed);
    }
    pub fn hostBusReset(_: Ops, speed: u8, rst: bool) u16 {
        return ra8_usb_host_bus_reset(speed, rst);
    }
    pub fn hostSetUact(_: Ops, speed: u8, en: bool) u16 {
        return ra8_usb_host_set_uact(speed, en);
    }
    pub fn hostSetTarget(_: Ops, speed: u8, addr: u8) u16 {
        return ra8_usb_host_set_target(speed, addr);
    }
    pub fn hostControlXfer(_: Ops, speed: u8, setup: *const hc.SetupPacket, data: ?[*]u8, len: u16, out_rx: ?*u16) u16 {
        return ra8_usb_host_control_xfer(speed, setup, data, len, out_rx);
    }
    pub fn hostPipeSetup(_: Ops, speed: u8, pipe: u8, dev_addr: u8, ep_num: u8, d2h: bool, mp: u16) u16 {
        return ra8_usb_host_pipe_setup(speed, pipe, dev_addr, ep_num, d2h, mp);
    }
    pub fn errVal(_: Ops, msg: [*:0]const u8, val: u32) void {
        common.ra8_log_emit_error_val(tag, msg, val);
    }
};

export fn ra8_usb_hmsc_enumerate(out_device: ?*hmsc.HmscDevice) u16 {
    return henum.enumerate(Ops{}, &g_usb_hmsc_state, out_device);
}

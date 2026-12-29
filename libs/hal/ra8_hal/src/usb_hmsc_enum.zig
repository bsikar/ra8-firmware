//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB host Mass Storage Class enumeration.

const common = @import("hal_common.zig");
const hw_bulk = @import("hw_usb_host_bulk.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const hmsc = @import("internal/usb_hmsc.zig");
const henum = @import("internal/usb_hmsc_enum.zig");

const tag = "USBHMSC";

inline fn g_usb_hmsc_state_ptr() *hmsc.HmscState {
    return @ptrCast(@alignCast(@import("usb_hmsc.zig").g_usb_hmsc_state_slot.ptr()));
}
const ra8_delay_ms = common.delayMs;
const ra8_time_ms = common.timeMs;
inline fn ra8_usb_host_bus_reset(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_bus_reset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_usb_host_set_uact(_p0: u8, _p1: bool) u16 {
    const target = @import("usb_irq.zig").ra8_usb_host_set_uact;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_usb_host_control_xfer(_p0: u8, _p1: *const hc.SetupPacket, _p2: ?[*]u8, _p3: u16, _p4: ?*u16) u16 {
    const target = @import("usb_host_ctrl.zig").ra8_usb_host_control_xfer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}

const Ops = struct {
    pub fn delayMs(_: Ops, ms: u32) void {
        ra8_delay_ms(ms);
    }
    pub fn timeMs(_: Ops) u32 {
        return ra8_time_ms();
    }
    pub fn lineState(_: Ops, speed: u8) u16 {
        return hw_bulk.lineState(speed);
    }
    pub fn hostBusReset(_: Ops, speed: u8, rst: bool) u16 {
        return ra8_usb_host_bus_reset(speed, rst);
    }
    pub fn hostSetUact(_: Ops, speed: u8, en: bool) u16 {
        return ra8_usb_host_set_uact(speed, en);
    }
    pub fn hostSetTarget(_: Ops, speed: u8, addr: u8) u16 {
        return hw_bulk.setTarget(speed, addr);
    }
    pub fn hostControlXfer(_: Ops, speed: u8, setup: *const hc.SetupPacket, data: ?[*]u8, len: u16, out_rx: ?*u16) u16 {
        return ra8_usb_host_control_xfer(speed, setup, data, len, out_rx);
    }
    pub fn hostPipeSetup(_: Ops, speed: u8, pipe: u8, dev_addr: u8, ep_num: u8, d2h: bool, mp: u16) u16 {
        return hw_bulk.pipeSetup(speed, pipe, dev_addr, ep_num, d2h, mp);
    }
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_usb_hmsc_enumerate(out_device: ?*hmsc.HmscDevice) u16 {
    return henum.enumerate(Ops{}, &g_usb_hmsc_state_ptr().*, out_device);
}

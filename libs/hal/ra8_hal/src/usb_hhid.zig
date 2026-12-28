//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB host HID class driver.

const common = @import("hal_common.zig");
const hc = @import("internal/usb_host_ctrl.zig");
const hhid = @import("internal/usb_hhid.zig");

const tag = "USBHHID";

const do_pick = @import("usb_core.zig").pick;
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
inline fn ra8_usb_queue_out(_p0: u8, _p1: u8, _p2: [*]u8, _p3: *u16, _p4: bool) u16 {
    const target = @import("usb_xfer.zig").ra8_usb_queue_out;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}

pub const state_slot = common.SharedVar(hhid.State, "__ra8_hal_usb_hhid_state", .{});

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
        const ptr = do_pick(speed) orelse return null;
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
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_usb_hhid_init(speed: u8) u16 {
    return hhid.init(Ops{}, &state_slot.ptr().*, speed);
}
pub fn ra8_usb_hhid_close() u16 {
    return hhid.close(Ops{}, &state_slot.ptr().*);
}
pub fn ra8_usb_hhid_attach_callback(on_attach: ?hhid.AttachFn, ctx: ?*anyopaque) u16 {
    return hhid.attachCallback(&state_slot.ptr().*, on_attach, ctx);
}
pub fn ra8_usb_hhid_get_report(target_report_type: u8, target_report_id: u8, out_buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    return hhid.getReport(Ops{}, &state_slot.ptr().*, target_report_type, target_report_id, out_buf, max_len, got_len);
}
pub fn ra8_usb_hhid_set_report(target_report_type: u8, target_report_id: u8, in_buf: ?[*]const u8, len: u16) u16 {
    return hhid.setReport(Ops{}, &state_slot.ptr().*, target_report_type, target_report_id, in_buf, len);
}
pub fn ra8_usb_hhid_set_idle(duration: u8, report_id: u8) u16 {
    return hhid.setIdle(Ops{}, &state_slot.ptr().*, duration, report_id);
}
pub fn ra8_usb_hhid_set_protocol(boot_or_report: u8) u16 {
    return hhid.setProtocol(Ops{}, &state_slot.ptr().*, boot_or_report);
}
pub fn ra8_usb_hhid_get_input_report(out_buf: ?[*]u8, max_len: u16, got_len: ?*u16) u16 {
    return hhid.getInputReport(Ops{}, &state_slot.ptr().*, out_buf, max_len, got_len);
}
pub fn ra8_usb_hhid_step() u16 {
    return hhid.step(Ops{}, &state_slot.ptr().*);
}

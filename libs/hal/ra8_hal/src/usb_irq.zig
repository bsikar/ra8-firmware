//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB IRQ dispatch, stop-mode, and host bring-up.

const common = @import("hal_common.zig");
const core = @import("internal/usb_core.zig");
const irq = @import("internal/usb_irq.zig");

const tag = "USB";

const do_pick = @import("usb_core.zig").pick;
const usbhs_phy_bringup = @import("usb_phy.zig").usbhsPhyBringup;

pub const handlers_slot = common.SharedVar(irq.HandlerTable, "__ra8_hal_usb_irq_handlers", .{});

const Reg = struct {
    ptr: *volatile anyopaque,

    pub fn read16(self: Reg, off: usize) u16 {
        return @as(*volatile u16, @ptrFromInt(@intFromPtr(self.ptr) + off)).*;
    }
    pub fn write16(self: Reg, off: usize, val: u16) void {
        @as(*volatile u16, @ptrFromInt(@intFromPtr(self.ptr) + off)).* = val;
    }
    pub fn rmw16(self: Reg, off: usize, set_mask: u16, clr_mask: u16) void {
        const r: *volatile u16 = @ptrFromInt(@intFromPtr(self.ptr) + off);
        r.* = (r.* & ~clr_mask) | set_mask;
    }
};

const Ops = struct {
    pub fn pick(_: Ops, speed: u8) ?Reg {
        const ptr = do_pick(speed) orelse return null;
        return .{ .ptr = ptr };
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn usbhsPhyBringup(_: Ops, reg: Reg) u16 {
        return usbhs_phy_bringup(reg.ptr);
    }
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_usb_attach_handler(speed: u8, fn_ptr: ?irq.EventFn, ctx: ?*anyopaque) void {
    irq.attachHandler(&handlers_slot.ptr().*, speed, fn_ptr, ctx);
}

pub fn ra8_usb_dispatch(speed: u8) void {
    irq.dispatch(Ops{}, &handlers_slot.ptr().*, speed);
}

pub fn ra8_usb_intsts0_snapshot(speed: u8) u16 {
    return irq.intsts0Snapshot(Ops{}, speed);
}

pub fn ra8_usb_enter_stop(speed: u8) u16 {
    return irq.enterStop(Ops{}, speed);
}

pub fn ra8_usb_exit_stop(speed: u8) u16 {
    return irq.exitStop(Ops{}, speed);
}

pub fn ra8_usb_host_init(speed: u8) u16 {
    return irq.hostInit(Ops{}, speed);
}

pub fn ra8_usb_host_deinit(speed: u8) u16 {
    return irq.hostDeinit(Ops{}, speed);
}

pub fn ra8_usb_host_bus_reset(speed: u8, assert_reset: bool) u16 {
    return irq.hostBusReset(Ops{}, speed, assert_reset);
}

pub fn ra8_usb_host_set_uact(speed: u8, enable: bool) u16 {
    return irq.hostSetUact(Ops{}, speed, enable);
}

pub fn ra8_usb_host_setup_request(speed: u8, setup: ?*const core.SetupPacket) u16 {
    return irq.hostSetupRequest(Ops{}, speed, setup);
}

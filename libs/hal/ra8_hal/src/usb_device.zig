//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for USB device controller lifecycle & endpoint config.

const common = @import("hal_common.zig");
const options = @import("ra8_hal_options");
const alias = @import("internal/periph_alias.zig");
const core = @import("internal/usb_core.zig");
const dev = @import("internal/usb_device.zig");

const tag = "USB";
const hs_lpsts_addr: usize = alias.of(core.usb_hs_base, options.periph_ns_alias) + core.off_lpsts;

const usb_core = @import("usb_core.zig");
const do_pick = usb_core.pick;
const usb_phy = @import("usb_phy.zig");
const usbhs_phy_bringup = usb_phy.usbhsPhyBringup;
const usbfs_module_bringup = usb_phy.usbfsModuleBringup;
const usb_init_common = usb_phy.usbInitCommon;
const select_cfifo = usb_core.selectCfifo;
const pipe_quiesce = usb_core.pipeQuiesce;
const pipecfg_word = usb_core.pipecfgWord;
const pipebuf_word = usb_core.pipebufWord;
const pipe_pid = usb_core.pipePid;
const dcp_pid = usb_core.dcpPid;

pub const ra8_syscfg_after_phy_bringup_slot = common.SharedVar(u16, "__ra8_hal_usb_device_ra8_syscfg_after_phy_bringup", 0);
pub const ra8_lpsts_after_phy_bringup_slot = common.SharedVar(u16, "__ra8_hal_usb_device_ra8_lpsts_after_phy_bringup", 0);
pub const ra8_syscfg_after_attach_slot = common.SharedVar(u16, "__ra8_hal_usb_device_ra8_syscfg_after_attach", 0);
pub const ra8_lpsts_after_attach_slot = common.SharedVar(u16, "__ra8_hal_usb_device_ra8_lpsts_after_attach", 0);
pub const ra8_syssts0_after_attach_slot = common.SharedVar(u16, "__ra8_hal_usb_device_ra8_syssts0_after_attach", 0);
pub const ra8_syscfg_before_dprpu_slot = common.SharedVar(u16, "__ra8_hal_usb_device_ra8_syscfg_before_dprpu", 0);

pub const probes_slot = common.SharedVar(dev.Probes, "__ra8_hal_usb_device_probes", .{});

fn syncOutProbes() void {
    @as(*volatile u16, @ptrCast(&ra8_syscfg_after_phy_bringup_slot.ptr().*)).* = probes_slot.ptr().*.syscfg_after_phy_bringup;
    @as(*volatile u16, @ptrCast(&ra8_lpsts_after_phy_bringup_slot.ptr().*)).* = probes_slot.ptr().*.lpsts_after_phy_bringup;
    @as(*volatile u16, @ptrCast(&ra8_syscfg_after_attach_slot.ptr().*)).* = probes_slot.ptr().*.syscfg_after_attach;
    @as(*volatile u16, @ptrCast(&ra8_lpsts_after_attach_slot.ptr().*)).* = probes_slot.ptr().*.lpsts_after_attach;
    @as(*volatile u16, @ptrCast(&ra8_syssts0_after_attach_slot.ptr().*)).* = probes_slot.ptr().*.syssts0_after_attach;
    @as(*volatile u16, @ptrCast(&ra8_syscfg_before_dprpu_slot.ptr().*)).* = probes_slot.ptr().*.syscfg_before_dprpu;
}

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
    pub fn usbfsModuleBringup(_: Ops, reg: Reg) u16 {
        return usbfs_module_bringup(reg.ptr);
    }
    pub fn usbInitCommon(_: Ops, reg: Reg) void {
        usb_init_common(reg.ptr);
    }
    pub fn readHsLpsts(_: Ops) u16 {
        return @as(*volatile u16, @ptrFromInt(hs_lpsts_addr)).*;
    }
    pub fn selectCfifo(_: Ops, reg: Reg, pipe_num: u16, is_in_dir: bool) void {
        select_cfifo(reg.ptr, pipe_num, is_in_dir);
    }
    pub fn pipeQuiesce(_: Ops, reg: Reg, pipe_num: u8) void {
        pipe_quiesce(reg.ptr, pipe_num);
    }
    pub fn pipecfgWord(_: Ops, ep_addr: u8, dir: u8, ep_type: u8, dblb_in: bool) u16 {
        return pipecfg_word(ep_addr, dir, ep_type, dblb_in);
    }
    pub fn pipebufWord(_: Ops, pipe_num: u8, max_packet: u16) u16 {
        return pipebuf_word(pipe_num, max_packet);
    }
    pub fn pipePid(_: Ops, reg: Reg, pipe_num: u8, pid: u16) void {
        pipe_pid(reg.ptr, pipe_num, pid);
    }
    pub fn dcpPid(_: Ops, reg: Reg, pid: u16) void {
        dcp_pid(reg.ptr, pid);
    }
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

pub fn ra8_usb_device_init(speed: u8) u16 {
    const r = dev.init(Ops{}, speed, &probes_slot.ptr().*);
    syncOutProbes();
    return r;
}

pub fn ra8_usb_device_deinit(speed: u8) u16 {
    return dev.deinit(Ops{}, speed);
}

pub fn ra8_usb_device_attach(speed: u8, attached: bool) u16 {
    const r = dev.attach(Ops{}, speed, attached, &probes_slot.ptr().*);
    syncOutProbes();
    return r;
}

pub fn ra8_usb_get_status(speed: u8, out_mask: ?*u16) u16 {
    return dev.getStatus(Ops{}, speed, out_mask);
}

pub fn ra8_usb_clear_status(speed: u8, mask: u16) u16 {
    return dev.clearStatus(Ops{}, speed, mask);
}

pub fn ra8_usb_get_device_state(speed: u8, out_state: ?*u8) u16 {
    return dev.getDeviceState(Ops{}, speed, out_state);
}

pub fn ra8_usb_set_address(speed: u8, address: u8) u16 {
    return dev.setAddress(Ops{}, speed, address);
}

pub fn ra8_usb_device_busreset_rearm(speed: u8) u16 {
    return dev.busresetRearm(Ops{}, speed);
}

pub fn ra8_usb_configure_endpoint(
    speed: u8,
    pipe_num: u8,
    ep_addr: u8,
    dir: u8,
    ep_type: u8,
    max_packet: u16,
) u16 {
    return dev.configureEndpoint(Ops{}, speed, pipe_num, ep_addr, dir, ep_type, max_packet);
}

pub fn ra8_usb_stall_endpoint(speed: u8, pipe_num: u8) u16 {
    return dev.stallEndpoint(Ops{}, speed, pipe_num);
}

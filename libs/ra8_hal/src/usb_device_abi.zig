//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for USB device controller lifecycle & endpoint config (was ra8_usb_device.c).

const common = @import("abi_common.zig");
const options = @import("ra8_hal_options");
const alias = @import("internal/periph_alias.zig");
const core = @import("internal/usb_core.zig");
const dev = @import("internal/usb_device.zig");

const tag = "USB";
const hs_lpsts_addr: usize = alias.of(core.usb_hs_base, options.periph_ns_alias) + core.off_lpsts;

extern fn priv_pick(speed: u8) ?*volatile anyopaque;
extern fn priv_usbhs_phy_bringup(reg: *volatile anyopaque) u16;
extern fn priv_usbfs_module_bringup(reg: *volatile anyopaque) u16;
extern fn priv_usb_init_common(reg: *volatile anyopaque) void;
extern fn priv_select_cfifo(reg: *volatile anyopaque, pipe_num: u16, is_in_dir: bool) void;
extern fn priv_pipe_quiesce(reg: *volatile anyopaque, pipe_num: u8) void;
extern fn priv_pipecfg_word(ep_addr: u8, dir: u8, ep_type: u8, dblb_in: bool) u16;
extern fn priv_pipebuf_word(pipe_num: u8, max_packet: u16) u16;
extern fn priv_pipe_pid(reg: *volatile anyopaque, pipe_num: u8, pid: u16) void;
extern fn priv_dcp_pid(reg: *volatile anyopaque, pid: u16) void;
extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

export var g_syscfg_after_phy_bringup: u16 = 0;
export var g_lpsts_after_phy_bringup: u16 = 0;
export var g_syscfg_after_attach: u16 = 0;
export var g_lpsts_after_attach: u16 = 0;
export var g_syssts0_after_attach: u16 = 0;
export var g_syscfg_before_dprpu: u16 = 0;

var s_probes: dev.Probes = .{};

fn syncOutProbes() void {
    @as(*volatile u16, @ptrCast(&g_syscfg_after_phy_bringup)).* = s_probes.syscfg_after_phy_bringup;
    @as(*volatile u16, @ptrCast(&g_lpsts_after_phy_bringup)).* = s_probes.lpsts_after_phy_bringup;
    @as(*volatile u16, @ptrCast(&g_syscfg_after_attach)).* = s_probes.syscfg_after_attach;
    @as(*volatile u16, @ptrCast(&g_lpsts_after_attach)).* = s_probes.lpsts_after_attach;
    @as(*volatile u16, @ptrCast(&g_syssts0_after_attach)).* = s_probes.syssts0_after_attach;
    @as(*volatile u16, @ptrCast(&g_syscfg_before_dprpu)).* = s_probes.syscfg_before_dprpu;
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
        const ptr = priv_pick(speed) orelse return null;
        return .{ .ptr = ptr };
    }
    pub fn mstpEnable(_: Ops, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: Ops, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn usbhsPhyBringup(_: Ops, reg: Reg) u16 {
        return priv_usbhs_phy_bringup(reg.ptr);
    }
    pub fn usbfsModuleBringup(_: Ops, reg: Reg) u16 {
        return priv_usbfs_module_bringup(reg.ptr);
    }
    pub fn usbInitCommon(_: Ops, reg: Reg) void {
        priv_usb_init_common(reg.ptr);
    }
    pub fn readHsLpsts(_: Ops) u16 {
        return @as(*volatile u16, @ptrFromInt(hs_lpsts_addr)).*;
    }
    pub fn selectCfifo(_: Ops, reg: Reg, pipe_num: u16, is_in_dir: bool) void {
        priv_select_cfifo(reg.ptr, pipe_num, is_in_dir);
    }
    pub fn pipeQuiesce(_: Ops, reg: Reg, pipe_num: u8) void {
        priv_pipe_quiesce(reg.ptr, pipe_num);
    }
    pub fn pipecfgWord(_: Ops, ep_addr: u8, dir: u8, ep_type: u8, dblb_in: bool) u16 {
        return priv_pipecfg_word(ep_addr, dir, ep_type, dblb_in);
    }
    pub fn pipebufWord(_: Ops, pipe_num: u8, max_packet: u16) u16 {
        return priv_pipebuf_word(pipe_num, max_packet);
    }
    pub fn pipePid(_: Ops, reg: Reg, pipe_num: u8, pid: u16) void {
        priv_pipe_pid(reg.ptr, pipe_num, pid);
    }
    pub fn dcpPid(_: Ops, reg: Reg, pid: u16) void {
        priv_dcp_pid(reg.ptr, pid);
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

export fn ra8_usb_device_init(speed: u8) u16 {
    const r = dev.init(Ops{}, speed, &s_probes);
    syncOutProbes();
    return r;
}

export fn ra8_usb_device_deinit(speed: u8) u16 {
    return dev.deinit(Ops{}, speed);
}

export fn ra8_usb_device_attach(speed: u8, attached: bool) u16 {
    const r = dev.attach(Ops{}, speed, attached, &s_probes);
    syncOutProbes();
    return r;
}

export fn ra8_usb_get_status(speed: u8, out_mask: ?*u16) u16 {
    return dev.getStatus(Ops{}, speed, out_mask);
}

export fn ra8_usb_clear_status(speed: u8, mask: u16) u16 {
    return dev.clearStatus(Ops{}, speed, mask);
}

export fn ra8_usb_get_device_state(speed: u8, out_state: ?*u8) u16 {
    return dev.getDeviceState(Ops{}, speed, out_state);
}

export fn ra8_usb_set_address(speed: u8, address: u8) u16 {
    return dev.setAddress(Ops{}, speed, address);
}

export fn ra8_usb_device_busreset_rearm(speed: u8) u16 {
    return dev.busresetRearm(Ops{}, speed);
}

export fn ra8_usb_configure_endpoint(
    speed: u8,
    pipe_num: u8,
    ep_addr: u8,
    dir: u8,
    ep_type: u8,
    max_packet: u16,
) u16 {
    return dev.configureEndpoint(Ops{}, speed, pipe_num, ep_addr, dir, ep_type, max_packet);
}

export fn ra8_usb_stall_endpoint(speed: u8, pipe_num: u8) u16 {
    return dev.stallEndpoint(Ops{}, speed, pipe_num);
}

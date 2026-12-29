//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_poeg_* functions in ra8_poeg (RA8FW-598). The
//! register sequences are in internal/poeg.zig; the per-group handler table
//! is this file's state, as the C static was.

const common = @import("../hal_common.zig");
const poeg = @import("../internal/poeg.zig");

pub const ExtCfg = poeg.ExtCfg;

const tag = "POEG";

var slots: [poeg.group_count]poeg.Slot = @splat(.{});

const Mmio = struct {
    fn reg(group: u8) *volatile u32 {
        return @ptrFromInt(poeg.base0 + @as(usize, group) * poeg.stride);
    }
    pub fn read(_: Mmio, group: u8) u32 {
        return reg(group).*;
    }
    pub fn write(_: Mmio, group: u8, value: u32) void {
        reg(group).* = value;
    }
};

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub fn fail(_: C, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_poeg_init(group: u8, cfg: ?*const poeg.Cfg) u16 {
    return poeg.init(Mmio{}, C{}, group, cfg);
}

pub fn ra8_poeg_init_ext(group: u8, cfg: ?*const poeg.ExtCfg) u16 {
    return poeg.initExt(Mmio{}, C{}, group, cfg);
}

pub fn ra8_poeg_set_noise_filter(group: u8, enable: bool, clk_div: u8) u16 {
    return poeg.setNoiseFilter(Mmio{}, C{}, group, enable, clk_div);
}

pub fn ra8_poeg_deinit(group: u8) u16 {
    return poeg.deinit(Mmio{}, C{}, &slots, group);
}

pub fn ra8_poeg_trigger_stop(group: u8) u16 {
    return poeg.triggerStop(Mmio{}, C{}, group);
}

pub fn ra8_poeg_get_status(group: u8, out_mask: ?*u32) u16 {
    return poeg.getStatus(Mmio{}, C{}, group, out_mask);
}

pub fn ra8_poeg_clear_status(group: u8, mask: u32) u16 {
    return poeg.clearStatus(Mmio{}, C{}, group, mask);
}

pub fn ra8_poeg_attach_handler(group: u8, handler: poeg.Handler, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return poeg.attachHandler(&slots, group, handler, ctx);
}

pub fn ra8_poeg_enter_stop(group: u8) u16 {
    return poeg.enterStop(C{}, group);
}

pub fn ra8_poeg_exit_stop(group: u8) u16 {
    return poeg.exitStop(C{}, group);
}

pub fn ra8_poeg_dispatch(group: u8) void {
    poeg.dispatch(Mmio{}, &slots, group);
}

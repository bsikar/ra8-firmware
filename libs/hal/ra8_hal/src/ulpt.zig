//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ten ra8_ulpt_* functions in ra8_ulpt (RA8FW-597). The
//! register sequences are in internal/ulpt.zig; the event handler and its
//! context are this file's state, as the C statics were.

const common = @import("hal_common.zig");
const ulpt = @import("internal/ulpt.zig");

const tag = "ULPT";

pub const mod_fn_slot = common.SharedVar(ulpt.Handler, "__ra8_hal_ulpt_mod_fn", null);
pub const mod_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_ulpt_mod_ctx", null);

const Mmio = struct {
    fn addr(ch: u8, off: usize) usize {
        return ulpt.base0 + @as(usize, ch) * ulpt.stride + off;
    }
    pub fn read8(_: Mmio, ch: u8, off: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(addr(ch, off))).*;
    }
    pub fn write8(_: Mmio, ch: u8, off: usize, value: u8) void {
        @as(*volatile u8, @ptrFromInt(addr(ch, off))).* = value;
    }
    pub fn write32(_: Mmio, ch: u8, off: usize, value: u32) void {
        @as(*volatile u32, @ptrFromInt(addr(ch, off))).* = value;
    }
    pub fn eval(_: Mmio, ch: u8, off: usize, iter: u32, cond: bool) bool {
        const reg: *const volatile u8 = @ptrFromInt(addr(ch, off));
        return common.waitEval(reg, iter, cond);
    }
};

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const info = common.Log(tag).info;
    pub const infoVal = common.Log(tag).infoVal;
    pub const err = common.Log(tag).err;
    pub fn fail(_: C, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_ulpt_init() u16 {
    return ulpt.init(Mmio{}, C{});
}

pub fn ra8_ulpt_start(channel: u8, period: u32) u16 {
    return ulpt.start(Mmio{}, C{}, channel, period);
}

pub fn ra8_ulpt_stop(channel: u8) u16 {
    return ulpt.stop(Mmio{}, channel);
}

pub fn ra8_ulpt_deinit(channel: u8) u16 {
    return ulpt.deinit(Mmio{}, C{}, channel);
}

pub fn ra8_ulpt_set_period(channel: u8, period: u32) u16 {
    return ulpt.setPeriod(Mmio{}, channel, period);
}

pub fn ra8_ulpt_get_status(channel: u8, out_mask: ?*u8) u16 {
    return ulpt.getStatus(Mmio{}, C{}, channel, out_mask);
}

pub fn ra8_ulpt_attach_handler(handler: ulpt.Handler, ctx: ?*anyopaque) u16 {
    mod_fn_slot.ptr().* = handler;
    mod_ctx_slot.ptr().* = ctx;
    return common.ok;
}

pub fn ra8_ulpt_dispatch(channel: u8) void {
    ulpt.dispatch(mod_fn_slot.ptr().*, mod_ctx_slot.ptr().*, channel);
}

pub fn ra8_ulpt_enter_stop(channel: u8) u16 {
    return ulpt.enterStop(C{}, channel);
}

pub fn ra8_ulpt_exit_stop(channel: u8) u16 {
    return ulpt.exitStop(C{}, channel);
}

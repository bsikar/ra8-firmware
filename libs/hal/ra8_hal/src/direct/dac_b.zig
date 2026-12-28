//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ra8_dac_b_* driver (RA8FW-585). The update-handler state
//! lives here; the register sequences are in internal/dac_b.zig.

const common = @import("../hal_common.zig");
const dac = @import("../internal/dac_b.zig");

const tag = "DAC_B";

/// `ra8_dac_b_update_fn_t`.
const UpdateFn = *const fn (ctx: ?*anyopaque, channel: u8) callconv(.c) void;

pub const handler_slot = common.SharedVar(?UpdateFn, "__ra8_hal_direct_dac_b_handler", null);
pub const handler_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_direct_dac_b_handler_ctx", null);

/// One DAC_B instance's registers at base0 + ch * stride.
const Mmio = struct {
    fn addr(ch: u8, off: usize) usize {
        return dac.base0 + @as(usize, ch) * dac.stride + off;
    }
    pub fn read32(_: Mmio, ch: u8, off: usize) u32 {
        return @as(*volatile u32, @ptrFromInt(addr(ch, off))).*;
    }
    pub fn write32(_: Mmio, ch: u8, off: usize, value: u32) void {
        @as(*volatile u32, @ptrFromInt(addr(ch, off))).* = value;
    }
    pub fn write16(_: Mmio, ch: u8, off: usize, value: u16) void {
        @as(*volatile u16, @ptrFromInt(addr(ch, off))).* = value;
    }
};

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const info = common.Log(tag).info;
    pub const infoVal = common.Log(tag).infoVal;
    pub fn fail(_: C, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
};

pub fn ra8_dac_b_init() u16 {
    return dac.init(Mmio{}, C{});
}

pub fn ra8_dac_b_write(channel: u8, value: u16) u16 {
    return dac.write(Mmio{}, C{}, channel, value);
}

pub fn ra8_dac_b_init_configured(cfg: ?*const dac.Cfg) u16 {
    const c = cfg orelse {
        common.logError(tag, "cfg must not be nullptr");
        return common.err_null_ptr;
    };
    return dac.initConfigured(Mmio{}, C{}, c);
}

pub fn ra8_dac_b_deinit() u16 {
    handler_slot.ptr().* = null;
    handler_ctx_slot.ptr().* = null;
    return dac.deinit(Mmio{}, C{});
}

pub fn ra8_dac_b_set_vref(vref: u8) u16 {
    return dac.setVref(Mmio{}, vref);
}

pub fn ra8_dac_b_set_output_enable(channel: u8, enable: bool) u16 {
    return dac.setOutputEnable(Mmio{}, channel, enable);
}

pub fn ra8_dac_b_get_status(out_mask: ?*u8) u16 {
    const out = out_mask orelse {
        common.logError(tag, "out_mask must not be nullptr");
        return common.err_null_ptr;
    };
    out.* = dac.status(Mmio{});
    return common.ok;
}

pub fn ra8_dac_b_clear_status() u16 {
    return dac.clearStatus(Mmio{});
}

pub fn ra8_dac_b_attach_handler(fn_ptr: ?UpdateFn, ctx: ?*anyopaque) u16 {
    handler_slot.ptr().* = fn_ptr;
    handler_ctx_slot.ptr().* = ctx;
    return common.ok;
}

pub fn ra8_dac_b_enter_stop() u16 {
    return dac.enterStop(Mmio{}, C{});
}

pub fn ra8_dac_b_exit_stop() u16 {
    return dac.exitStop(C{});
}

/// ISR-safe: reads the handler once and calls it for an in-range channel.
pub fn ra8_dac_b_dispatch_update(channel: u8) void {
    if (channel >= dac.channel_count) return;
    const f = handler_slot.ptr().* orelse return;
    f(handler_ctx_slot.ptr().*, channel);
}

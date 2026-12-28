//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ra8_pdm_* driver (RA8FW-595). The per-channel stream state
//! lives here; the register sequences are in internal/pdm.zig.

const common = @import("hal_common.zig");
const pdm = @import("internal/pdm.zig");

const tag = "PDM";

const IsrFn = *const fn (ctx: ?*anyopaque) callconv(.c) void;

inline fn ra8_isr_register(_p0: u16, _p1: IsrFn, _p2: ?*anyopaque, _p3: u8, _p4: ?*u16) u16 {
    const target = @import("isr.zig").ra8_isr_register;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_isr_unregister(_p0: u16) u16 {
    const target = @import("isr.zig").ra8_isr_unregister;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}

pub const streams_slot = common.SharedVar([pdm.ch_count]pdm.Stream, "__ra8_hal_pdm_streams", @splat(.{}));

const Mmio = common.FixedMmio(pdm.base);

fn dataIsr(ctx: ?*anyopaque) callconv(.c) void {
    const ch: u8 = @truncate(@intFromPtr(ctx));
    pdm.dataIsr(Mmio{}, &streams_slot.ptr().*, ch);
}

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn isrRegister(_: C, event: u16, ch: u8, priority: u8) u16 {
        return ra8_isr_register(event, dataIsr, @ptrFromInt(ch), priority, null);
    }
    pub fn isrUnregister(_: C, event: u16) u16 {
        return ra8_isr_unregister(event);
    }
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
    pub fn fail(_: C, msg: [:0]const u8, code: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_pdm_init() u16 {
    return pdm.init(Mmio{}, C{});
}

pub fn ra8_pdm_deinit() u16 {
    return pdm.deinit(Mmio{}, C{});
}

pub fn ra8_pdm_configure(ch: u8, cfg: ?*const pdm.Config) u16 {
    return pdm.configure(Mmio{}, C{}, ch, cfg);
}

pub fn ra8_pdm_start(ch: u8) u16 {
    return pdm.start(Mmio{}, C{}, ch);
}

pub fn ra8_pdm_read_enable(ch: u8) u16 {
    return pdm.readEnable(Mmio{}, C{}, ch);
}

pub fn ra8_pdm_read(ch: u8, out: ?[*]i32, max: u32, out_count: ?*u32) u16 {
    return pdm.read(Mmio{}, C{}, ch, out, max, out_count);
}

pub fn ra8_pdm_stream_enable(ch: u8, cb: ?pdm.DataFn, ctx: ?*anyopaque, priority: u8) u16 {
    return pdm.streamEnable(Mmio{}, C{}, &streams_slot.ptr().*, ch, cb, ctx, priority);
}

pub fn ra8_pdm_stream_disable(ch: u8) u16 {
    return pdm.streamDisable(Mmio{}, C{}, &streams_slot.ptr().*, ch);
}

pub fn ra8_pdm_stop(ch: u8) u16 {
    return pdm.stop(Mmio{}, C{}, &streams_slot.ptr().*, ch);
}

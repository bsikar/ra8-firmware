//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ULPT0-backed periodic deep idle in `ra8_lpm` (RA8FW-249).
//! Compiled as its own archive member (`lpm_ulpt`) so images that do not use
//! ULPT self-wake never pull ULPT or ISR symbols into their links.

const common = @import("../hal_common.zig");
const hw_lpm = @import("../hw_lpm.zig");
const impl = @import("../internal/lpm_ulpt.zig");

pub const IsrHandler = ?*const fn (?*anyopaque) callconv(.c) void;

inline fn ra8_ulpt_init() u16 {
    const target = @import("../ulpt.zig").ra8_ulpt_init;
    return common.coerceRet(u16, target());
}
inline fn ra8_ulpt_start(_p0: u8, _p1: u32) u16 {
    const target = @import("../ulpt.zig").ra8_ulpt_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_ulpt_stop(_p0: u8) u16 {
    const target = @import("../ulpt.zig").ra8_ulpt_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_ulpt_get_status(_p0: u8, _p1: ?*u8) u16 {
    const target = @import("../ulpt.zig").ra8_ulpt_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

inline fn ra8_isr_register(_p0: u16, _p1: IsrHandler, _p2: ?*anyopaque, _p3: u8, _p4: ?*u16) u16 {
    const target = @import("../isr.zig").ra8_isr_register;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3), common.coerceArg(P[4].?, _p4)));
}
inline fn ra8_isr_unregister(_p0: u16) u16 {
    const target = @import("../isr.zig").ra8_isr_unregister;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_isr_lookup_slot(_p0: u16, _p1: ?*u16) u16 {
    const target = @import("../isr.zig").ra8_isr_lookup_slot;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

fn defaultWakeIsr(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

const PrepareOps = struct {
    cb: IsrHandler,
    ctx: ?*anyopaque,

    pub fn ulptInit(_: PrepareOps) u16 {
        return ra8_ulpt_init();
    }
    pub fn keepLoco(_: PrepareOps, stop: bool) u16 {
        return hw_lpm.setClockStop(impl.clock_loco, stop);
    }
    pub fn isrLookup(_: PrepareOps, event: u16, out_slot: *?u16) u16 {
        var raw: u16 = 0xFFFF;
        const err = ra8_isr_lookup_slot(event, &raw);
        if (err != common.ok) return err;
        out_slot.* = if (raw == 0xFFFF) null else raw;
        return common.ok;
    }
    pub fn isrUnregister(_: PrepareOps, event: u16) u16 {
        return ra8_isr_unregister(event);
    }
    pub fn isrRegister(self: PrepareOps, event: u16, prio: u8) u16 {
        var slot: u16 = 0;
        const active_cb = self.cb orelse defaultWakeIsr;
        return ra8_isr_register(event, active_cb, self.ctx, prio, &slot);
    }
    pub fn armWupen1(_: PrepareOps, bits: u32) u16 {
        return hw_lpm.armWupen1Bits(bits);
    }
};

const StandbyOps = struct {
    pub fn ulptStart(_: StandbyOps, ch: u8, period: u32) u16 {
        return ra8_ulpt_start(ch, period);
    }
    pub fn ulptStop(_: StandbyOps, ch: u8) u16 {
        return ra8_ulpt_stop(ch);
    }
    pub fn ulptGetStatus(_: StandbyOps, ch: u8, out: *u8) u16 {
        return ra8_ulpt_get_status(ch, out);
    }
    pub fn waitEval(_: StandbyOps, iter: u32, cond: bool) bool {
        const reg: *const volatile u8 = @ptrFromInt(impl.ulpt0_cr_addr);
        return common.waitEval(reg, iter, cond);
    }
    pub fn prcrUnlock(_: StandbyOps) u16 {
        return hw_lpm.prcrUnlock();
    }
    pub fn prcrRelock(_: StandbyOps) u16 {
        return hw_lpm.prcrRelock();
    }
    pub fn enterSleep(_: StandbyOps, mode: u8) u16 {
        return hw_lpm.enterSleep(mode);
    }
};

const DisarmOps = struct {
    pub fn ulptStop(_: DisarmOps, ch: u8) u16 {
        return ra8_ulpt_stop(ch);
    }
    pub fn clearWupen1(_: DisarmOps, bits: u32) u16 {
        return hw_lpm.clearWupen1Bits(bits);
    }
    pub fn isrLookup(_: DisarmOps, event: u16, out_slot: *?u16) u16 {
        var raw: u16 = 0xFFFF;
        const err = ra8_isr_lookup_slot(event, &raw);
        if (err != common.ok) return err;
        out_slot.* = if (raw == 0xFFFF) null else raw;
        return common.ok;
    }
    pub fn isrUnregister(_: DisarmOps, event: u16) u16 {
        return ra8_isr_unregister(event);
    }
};

pub fn ra8_lpm_ulpt_ms_to_ticks(period_ms: u32, out_ticks: ?*u32) u16 {
    return impl.msToTicks(period_ms, out_ticks);
}

pub fn ra8_lpm_ulpt_wake_prepare(isr_cb: IsrHandler, isr_ctx: ?*anyopaque, priority: u8) u16 {
    return impl.prepare(PrepareOps{ .cb = isr_cb, .ctx = isr_ctx }, priority);
}

pub fn ra8_lpm_ulpt_standby_ticks(period_ticks: u32) u16 {
    return impl.standbyTicks(StandbyOps{}, period_ticks);
}

pub fn ra8_lpm_ulpt_standby_ms(period_ms: u32) u16 {
    return impl.standbyMs(StandbyOps{}, period_ms);
}

pub fn ra8_lpm_ulpt_wake_disarm() u16 {
    return impl.disarm(DisarmOps{});
}

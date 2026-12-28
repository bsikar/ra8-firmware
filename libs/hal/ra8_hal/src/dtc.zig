//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ra8_dtc_* driver (RA8FW-588). The handler and vector-base
//! state lives here; the sequences are in internal/dtc.zig.

const common = @import("hal_common.zig");
const dtc = @import("internal/dtc.zig");

const tag = "DTC";

const ra8_cache_dcache_clean_by_addr = @import("direct/cache.zig").ra8_cache_dcache_clean_by_addr;
inline fn ra8_isr_set_dtc(_p0: u16, _p1: bool) u16 {
    const target = @import("isr.zig").ra8_isr_set_dtc;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

/// `ra8_dtc_ti_t`: the TI block at its 16-byte alignment.
const TiSlot = extern struct { ti: dtc.Ti align(dtc.ti_align) };

comptime {
    // The static_asserts from ra8_dtc (HUM Figure 18.4, Ch 18.3.1, 18.2.2).
    if (@sizeOf(dtc.Ti) != dtc.ti_size) @compileError("TI block must be 16 bytes");
    if (@alignOf(TiSlot) != dtc.ti_align) @compileError("TI block must be 16-byte aligned");
    if (@offsetOf(dtc.Ti, "cra") != 0x0E) @compileError("CRA must sit at +0x0E");
}

pub const state_slot = common.SharedVar(dtc.State, "__ra8_hal_dtc_state", .{});

const Mmio = common.FixedMmio(dtc.base_addr);

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub fn cacheClean(_: C, addr: *const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_clean_by_addr(addr, size);
    }
    pub fn isrSetDtc(_: C, slot: u16, enable: bool) u16 {
        return ra8_isr_set_dtc(slot, enable);
    }
    pub const nullPtr = common.Log(tag).nullPtr;
    pub const logError = common.Log(tag).logError;
    pub const logInfo = common.Log(tag).logInfo;
    pub fn fail(_: C, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
};

pub fn ra8_dtc_init(base: ?*anyopaque) u16 {
    return state_slot.ptr().*.init(Mmio{}, C{}, base);
}

pub fn ra8_dtc_deinit() u16 {
    return state_slot.ptr().*.deinit(Mmio{}, C{});
}

pub fn ra8_dtc_enable() u16 {
    return state_slot.ptr().*.enable(Mmio{}, C{});
}

pub fn ra8_dtc_disable() u16 {
    return dtc.disable(Mmio{});
}

pub fn ra8_dtc_reconfigure(base: ?*anyopaque) u16 {
    return state_slot.ptr().*.reconfigure(Mmio{}, C{}, base);
}

pub fn ra8_dtc_get_status(out: ?*u16) u16 {
    const o = out orelse return C.nullPtr(C{}, "out_mask must not be nullptr");
    o.* = dtc.status(Mmio{});
    return common.ok;
}

pub fn ra8_dtc_clear_status(mask: u16) u16 {
    return dtc.clearStatus(Mmio{}, mask);
}

pub fn ra8_dtc_attach_handler(f: ?dtc.EventFn, ctx: ?*anyopaque) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return state_slot.ptr().*.attach(f, ctx);
}

pub fn ra8_dtc_dispatch() void {
    state_slot.ptr().*.dispatch(Mmio{});
}

pub fn ra8_dtc_describe(cfg: ?*const dtc.Cfg, ti: ?*TiSlot) u16 {
    return dtc.describe(C{}, cfg, if (ti) |t| &t.ti else null);
}

pub fn ra8_dtc_bind_activation(slot: u16, cfg: ?*const dtc.Cfg, ti: ?*TiSlot) u16 {
    return state_slot.ptr().*.bind(C{}, slot, cfg, if (ti) |t| &t.ti else null);
}

pub fn ra8_dtc_enter_stop() u16 {
    return dtc.enterStop(Mmio{}, C{});
}

pub fn ra8_dtc_exit_stop() u16 {
    return dtc.exitStop(C{});
}

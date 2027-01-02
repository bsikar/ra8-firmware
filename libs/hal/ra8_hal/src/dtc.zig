//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for CPU0 DTC0 (`0x4000_AC00`, `MSTPA22`) and CPU1 DTC1
//! (`0x4000_AC80`, `MSTPA23`). Existing `ra8_dtc_*` entrypoints target DTC0;
//! `ra8_dtc1_*` targets CPU1 DTC1; `ra8_dtc_unit_*` dispatches unit 0..1.

const regs_dtc = @import("ra8_regs").dtc;
const regs_mstp = @import("ra8_regs").mstp;
const common = @import("hal_common.zig");
const dtc = @import("internal/dtc.zig");

const tag = "DTC";

pub const unit_count = dtc.unit_count;
pub const dtc0_base_addr = dtc.dtc0_base_addr;
pub const dtc1_base_addr = dtc.dtc1_base_addr;
pub const mstp_dmac0_dtc0 = dtc.mstp_dmac0_dtc0;
pub const mstp_dmac1_dtc1 = dtc.mstp_dmac1_dtc1;
pub const baseAddrFor = dtc.baseAddrFor;
pub const mstpIdFor = dtc.mstpIdFor;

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
    if (dtc.dtc0_base_addr != regs_dtc.ra8_dtc_base_addr) @compileError("DTC0 base mismatch");
    if (dtc.dtc1_base_addr != regs_dtc.ra8_dtc1_base_addr) @compileError("DTC1 base mismatch");
    if (dtc.mstp_dmac0_dtc0 != regs_mstp.ra8_mstp_dmac0_dtc0) @compileError("MSTPA22 mismatch");
    if (dtc.mstp_dmac1_dtc1 != regs_mstp.ra8_mstp_dmac1_dtc1) @compileError("MSTPA23 mismatch");
}

var states: [dtc.unit_count]dtc.State = .{ .{ .unit = 0 }, .{ .unit = 1 } };

const Mmio0 = common.FixedMmio(dtc.dtc0_base_addr);
const Mmio1 = common.FixedMmio(dtc.dtc1_base_addr);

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

// ---- Unit-indexed DTC0/DTC1 APIs (unit 0 = CPU0 DTC0, unit 1 = CPU1 DTC1) --

pub fn ra8_dtc_unit_init(unit: u8, base: ?*anyopaque) u16 {
    return switch (unit) {
        0 => states[0].init(Mmio0{}, C{}, base),
        1 => states[1].init(Mmio1{}, C{}, base),
        else => dtc.invalid_arg,
    };
}

pub fn ra8_dtc_unit_deinit(unit: u8) u16 {
    return switch (unit) {
        0 => states[0].deinit(Mmio0{}, C{}),
        1 => states[1].deinit(Mmio1{}, C{}),
        else => dtc.invalid_arg,
    };
}

pub fn ra8_dtc_unit_enable(unit: u8) u16 {
    return switch (unit) {
        0 => states[0].enable(Mmio0{}, C{}),
        1 => states[1].enable(Mmio1{}, C{}),
        else => dtc.invalid_arg,
    };
}

pub fn ra8_dtc_unit_disable(unit: u8) u16 {
    return switch (unit) {
        0 => dtc.disable(Mmio0{}),
        1 => dtc.disable(Mmio1{}),
        else => dtc.invalid_arg,
    };
}

pub fn ra8_dtc_unit_reconfigure(unit: u8, base: ?*anyopaque) u16 {
    return switch (unit) {
        0 => states[0].reconfigure(Mmio0{}, C{}, base),
        1 => states[1].reconfigure(Mmio1{}, C{}, base),
        else => dtc.invalid_arg,
    };
}

pub fn ra8_dtc_unit_get_status(unit: u8, out: ?*u16) u16 {
    const o = out orelse return C.nullPtr(C{}, "out_mask must not be nullptr");
    o.* = switch (unit) {
        0 => dtc.status(Mmio0{}),
        1 => dtc.status(Mmio1{}),
        else => return dtc.invalid_arg,
    };
    return common.ok;
}

pub fn ra8_dtc_unit_clear_status(unit: u8, mask: u16) u16 {
    return switch (unit) {
        0 => dtc.clearStatus(Mmio0{}, mask),
        1 => dtc.clearStatus(Mmio1{}, mask),
        else => dtc.invalid_arg,
    };
}

pub fn ra8_dtc_unit_attach_handler(unit: u8, f: ?dtc.EventFn, ctx: ?*anyopaque) u16 {
    if (unit >= dtc.unit_count) return dtc.invalid_arg;
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return states[unit].attach(f, ctx);
}

pub fn ra8_dtc_unit_dispatch(unit: u8) void {
    switch (unit) {
        0 => states[0].dispatch(Mmio0{}),
        1 => states[1].dispatch(Mmio1{}),
        else => {},
    }
}

pub fn ra8_dtc_unit_bind_activation(unit: u8, slot: u16, cfg: ?*const dtc.Cfg, ti: ?*TiSlot) u16 {
    if (unit >= dtc.unit_count) return dtc.invalid_arg;
    return states[unit].bind(C{}, slot, cfg, if (ti) |t| &t.ti else null);
}

pub fn ra8_dtc_unit_enter_stop(unit: u8) u16 {
    return switch (unit) {
        0 => dtc.enterStopUnit(Mmio0{}, C{}, 0),
        1 => dtc.enterStopUnit(Mmio1{}, C{}, 1),
        else => dtc.invalid_arg,
    };
}

pub fn ra8_dtc_unit_exit_stop(unit: u8) u16 {
    return dtc.exitStopUnit(C{}, unit);
}

// ---- CPU0 DTC0 (backwards-compatible entrypoints) --------------------------

pub fn ra8_dtc_init(base: ?*anyopaque) u16 {
    return ra8_dtc_unit_init(0, base);
}

pub fn ra8_dtc_deinit() u16 {
    return ra8_dtc_unit_deinit(0);
}

pub fn ra8_dtc_enable() u16 {
    return ra8_dtc_unit_enable(0);
}

pub fn ra8_dtc_disable() u16 {
    return ra8_dtc_unit_disable(0);
}

pub fn ra8_dtc_reconfigure(base: ?*anyopaque) u16 {
    return ra8_dtc_unit_reconfigure(0, base);
}

pub fn ra8_dtc_get_status(out: ?*u16) u16 {
    return ra8_dtc_unit_get_status(0, out);
}

pub fn ra8_dtc_clear_status(mask: u16) u16 {
    return ra8_dtc_unit_clear_status(0, mask);
}

pub fn ra8_dtc_attach_handler(f: ?dtc.EventFn, ctx: ?*anyopaque) u16 {
    return ra8_dtc_unit_attach_handler(0, f, ctx);
}

pub fn ra8_dtc_dispatch() void {
    ra8_dtc_unit_dispatch(0);
}

pub fn ra8_dtc_describe(cfg: ?*const dtc.Cfg, ti: ?*TiSlot) u16 {
    return dtc.describe(C{}, cfg, if (ti) |t| &t.ti else null);
}

pub fn ra8_dtc_bind_activation(slot: u16, cfg: ?*const dtc.Cfg, ti: ?*TiSlot) u16 {
    return ra8_dtc_unit_bind_activation(0, slot, cfg, ti);
}

pub fn ra8_dtc_enter_stop() u16 {
    return ra8_dtc_unit_enter_stop(0);
}

pub fn ra8_dtc_exit_stop() u16 {
    return ra8_dtc_unit_exit_stop(0);
}

// ---- CPU1 DTC1 (`0x4000_AC80`, `MSTPA23`) ----------------------------------

pub fn ra8_dtc1_init(base: ?*anyopaque) u16 {
    return ra8_dtc_unit_init(1, base);
}

pub fn ra8_dtc1_deinit() u16 {
    return ra8_dtc_unit_deinit(1);
}

pub fn ra8_dtc1_enable() u16 {
    return ra8_dtc_unit_enable(1);
}

pub fn ra8_dtc1_disable() u16 {
    return ra8_dtc_unit_disable(1);
}

pub fn ra8_dtc1_reconfigure(base: ?*anyopaque) u16 {
    return ra8_dtc_unit_reconfigure(1, base);
}

pub fn ra8_dtc1_get_status(out: ?*u16) u16 {
    return ra8_dtc_unit_get_status(1, out);
}

pub fn ra8_dtc1_clear_status(mask: u16) u16 {
    return ra8_dtc_unit_clear_status(1, mask);
}

pub fn ra8_dtc1_attach_handler(f: ?dtc.EventFn, ctx: ?*anyopaque) u16 {
    return ra8_dtc_unit_attach_handler(1, f, ctx);
}

pub fn ra8_dtc1_dispatch() void {
    ra8_dtc_unit_dispatch(1);
}

pub fn ra8_dtc1_bind_activation(slot: u16, cfg: ?*const dtc.Cfg, ti: ?*TiSlot) u16 {
    return ra8_dtc_unit_bind_activation(1, slot, cfg, ti);
}

pub fn ra8_dtc1_enter_stop() u16 {
    return ra8_dtc_unit_enter_stop(1);
}

pub fn ra8_dtc1_exit_stop() u16 {
    return ra8_dtc_unit_exit_stop(1);
}

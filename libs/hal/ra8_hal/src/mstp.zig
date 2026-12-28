//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_mstp (RA8FW-770); replaces ra8_mstp. Logic lives in
//! internal/mstp.zig over the Hw below. The MSTP block sits at 0x40203000
//! (Secure alias) or its IDAU bit[28]=1 Non-secure alias when the archive's
//! `periph_ns_alias` option is set; the PSAR reads stay Secure-only. Hosted
//! builds poll through the fake-MMIO wait seam keyed on the polled MSTPCR
//! register, so the C suites' fault injection is unchanged.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const options = @import("ra8_hal_options");
const alias = @import("internal/periph_alias.zig");
const mstp = @import("internal/mstp.zig");

const tag: [:0]const u8 = "MSTP";
const hosted = builtin.os.tag != .freestanding;

/// The RMstpRegs block: the Secure alias, or the NS alias under the
/// option (the C picked the same base with RA8_PERIPH_NS_ALIAS).
const base: usize = alias.of(0x4020_3000, options.periph_ns_alias);

const Hw = struct {
    pub fn regPtr(reg: u8) *volatile u32 {
        return @ptrFromInt(base + 4 * @as(usize, reg));
    }
    pub fn read(_: Hw, reg: u8) u32 {
        return regPtr(reg).*;
    }
    pub fn write(_: Hw, reg: u8, value: u32) void {
        regPtr(reg).* = value;
    }
    pub fn psar(_: Hw, reg: u8) u32 {
        const addr = mstp.psar_addrs[reg];
        if (addr == 0) return 0;
        return @as(*volatile u32, @ptrFromInt(addr)).*;
    }
    pub fn poll(_: Hw, reg: u8, iter: u32, cond: bool) bool {
        if (!hosted) return cond;
        return common.waitEval(regPtr(reg), iter, cond);
    }
    pub const info = common.Log(tag).info;
    pub const err = common.Log(tag).err;
    pub const errVal = common.Log(tag).errVal;
};

/// The one private gate, as the C kept `s_refcount` file-static.
pub const mod_gate_slot = common.SharedVar(mstp.Gate, "__ra8_hal_mstp_mod_gate", .{});

pub fn ra8_mstp_init() u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return mstp.init(Hw{}, &mod_gate_slot.ptr().*);
}

pub fn ra8_mstp_enable(id: u16) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return mstp.enable(Hw{}, &mod_gate_slot.ptr().*, id);
}

pub fn ra8_mstp_disable(id: u16) u16 {
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    return mstp.disable(Hw{}, &mod_gate_slot.ptr().*, id);
}

pub fn ra8_mstp_get_refcount(id: u16, out_ref: ?*u8) u16 {
    return mstp.refcount(Hw{}, &mod_gate_slot.ptr().*, id, out_ref);
}

pub fn ra8_mstp_is_stopped(id: u16, out_stopped: ?*bool) u16 {
    return mstp.stopped(Hw{}, &mod_gate_slot.ptr().*, id, out_stopped);
}

comptime {
    if (mstp.ok != common.ok) @compileError("k_ra8_ok mismatch");
    if (mstp.err_invalid_arg != common.err_invalid_arg) @compileError("k_ra8_err_invalid_arg mismatch");
    if (mstp.err_invalid_state != common.err_invalid_state) @compileError("k_ra8_err_invalid_state mismatch");
    if (mstp.err_hw_timeout != common.err_hw_timeout) @compileError("k_ra8_err_hw_timeout mismatch");
    if (mstp.err_null_ptr != common.err_null_ptr) @compileError("k_ra8_err_null_ptr mismatch");
}

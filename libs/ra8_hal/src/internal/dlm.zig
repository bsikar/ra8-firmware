//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Device Lifecycle Management (DLM) and debug-port lockdown (HUM 51.8.13,
//! 2.9.5), replacing ra8_dlm.c. Pure: register accesses flow through `DlmHw`.

pub const ok: u16 = 0;
pub const fail: u16 = 0x101;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;
pub const null_ptr: u16 = 0x504;

pub const dlmmon_addr: usize = 0x4020_4038;
pub const dbgstr_addr: usize = 0x4001_B000;
pub const dbgauth0_addr: usize = 0x4001_B020;
pub const alctrl_addr: usize = 0x4001_B100;

pub const dlmmon_state_mask: u32 = 0x0000_000F;
pub const dbgstr_cdbgpwrupreq: u32 = 1 << 28;
pub const dbgauth0_all_enables: u32 = (1 << 0) | (1 << 1) | (1 << 4) | (1 << 5) | (1 << 16);

pub const alctrl_al_mask: u32 = 0x0000_00FF;
pub const alctrl_failcnt_mask: u32 = 0xC000_0000;
pub const alctrl_failcnt_shift: u5 = 30;
pub const alctrl_al0: u32 = 0x0000_0000;
pub const alctrl_al1: u32 = 0x0000_0005;
pub const alctrl_al2: u32 = 0x0000_00A5;

pub const lifecycle_unknown: u8 = 0x00;
pub const lifecycle_oem_open: u8 = 0x01;
pub const lifecycle_oem_auth: u8 = 0x02;
pub const lifecycle_oem_locked: u8 = 0x03;
pub const lifecycle_oem_default: u8 = 0x04;

pub const al0_locked: u8 = 0x00;
pub const al1_auth: u8 = 0x05;
pub const al2_auth: u8 = 0xA5;
pub const al_other: u8 = 0xFF;

pub const DlmStatus = extern struct {
    lifecycle: u8 = 0,
    raw_dlmmon: u32 = 0,
    raw_dbgauth0: u32 = 0,
    raw_dbgstr: u32 = 0,
    raw_alctrl: u32 = 0,
    auth_level: u8 = 0,
    fail_count: u8 = 0,
    debugger_attached: bool = false,
    debug_ports_open: bool = false,
};

pub const DlmHw = extern struct {
    read32: ?*const fn (?*anyopaque, usize) callconv(.c) u32,
    write32: ?*const fn (?*anyopaque, usize, u32) callconv(.c) void,
    ctx: ?*anyopaque,
};

pub fn getStatusHw(hw_opt: ?*const DlmHw, out_opt: ?*DlmStatus) u16 {
    const hw = hw_opt orelse return null_ptr;
    const read32 = hw.read32 orelse return null_ptr;
    const out = out_opt orelse return null_ptr;

    const dlmmon = read32(hw.ctx, dlmmon_addr);
    const dbgauth = read32(hw.ctx, dbgauth0_addr);
    const dbgstr = read32(hw.ctx, dbgstr_addr);
    const alctrl = read32(hw.ctx, alctrl_addr);

    out.raw_dlmmon = dlmmon;
    out.raw_dbgauth0 = dbgauth;
    out.raw_dbgstr = dbgstr;
    out.raw_alctrl = alctrl;

    out.lifecycle = switch (dlmmon & dlmmon_state_mask) {
        0x1 => lifecycle_oem_open,
        0x2 => lifecycle_oem_auth,
        0x3 => lifecycle_oem_locked,
        0x4 => lifecycle_oem_default,
        else => lifecycle_unknown,
    };

    const raw_al = alctrl & alctrl_al_mask;
    out.auth_level = if (raw_al == alctrl_al0)
        al0_locked
    else if (raw_al == alctrl_al1)
        al1_auth
    else if (raw_al == alctrl_al2)
        al2_auth
    else
        al_other;

    out.fail_count = @truncate((alctrl & alctrl_failcnt_mask) >> alctrl_failcnt_shift);
    out.debugger_attached = (dbgstr & dbgstr_cdbgpwrupreq) != 0;
    out.debug_ports_open = (dbgauth & dbgauth0_all_enables) != 0;
    return ok;
}

pub fn lockdownDebugPortsHw(hw_opt: ?*const DlmHw, opt_in: bool) u16 {
    const hw = hw_opt orelse return null_ptr;
    const write32 = hw.write32 orelse return null_ptr;
    const read32 = hw.read32 orelse return null_ptr;
    if (!opt_in) return not_supported;

    write32(hw.ctx, dbgauth0_addr, 0);
    const readback = read32(hw.ctx, dbgauth0_addr);
    if ((readback & dbgauth0_all_enables) != 0) return fail;
    return ok;
}

pub fn transitionRecoverableHw(hw_opt: ?*const DlmHw, target_state: u8, opt_in: bool) u16 {
    _ = hw_opt orelse return null_ptr;
    if (!opt_in) return not_supported;
    if (target_state != lifecycle_oem_auth and
        target_state != lifecycle_oem_locked and
        target_state != lifecycle_oem_open)
    {
        return invalid_arg;
    }
    return ok;
}

pub fn isDebuggerAttachedHw(hw_opt: ?*const DlmHw, out_opt: ?*bool) u16 {
    const hw = hw_opt orelse return null_ptr;
    const read32 = hw.read32 orelse return null_ptr;
    const out = out_opt orelse return null_ptr;
    out.* = (read32(hw.ctx, dbgstr_addr) & dbgstr_cdbgpwrupreq) != 0;
    return ok;
}

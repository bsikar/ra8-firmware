//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Device Lifecycle Management (DLM) and debug-port lockdown (HUM 51.8.13,
//! 2.9.5). Pure: register accesses flow through `DlmHw`.

pub const ok: u16 = 0;
pub const fail: u16 = 0x101;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;
pub const null_ptr: u16 = 0x504;

const dlmmon_addr: usize = 0x4020_4038;
const dbgstr_addr: usize = 0x4001_B000;
const dbgauth0_addr: usize = 0x4001_B020;
const alctrl_addr: usize = 0x4001_B100;

pub const dlmmon_state_mask: u32 = 0x0000_000F;
const dbgstr_cdbgpwrupreq: u32 = 1 << 28;
const dbgauth0_all_enables: u32 = (1 << 0) | (1 << 1) | (1 << 4) | (1 << 5) | (1 << 16);

pub const alctrl_al_mask: u32 = 0x0000_00FF;
pub const alctrl_failcnt_mask: u32 = 0xC000_0000;
const alctrl_failcnt_shift: u5 = 30;
pub const alctrl_al0: u32 = 0x0000_0000;
const alctrl_al1: u32 = 0x0000_0005;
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
    read32: ?*const fn (?*anyopaque, usize) u32,
    write32: ?*const fn (?*anyopaque, usize, u32) void,
    ctx: ?*anyopaque = null,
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

/// Factory debug-authentication challenge/response packet (`RA8FW-A-15` / `RA8FW-2467`).
pub const DebugAuthRequest = extern struct {
    challenge: [16]u8 = @splat(0),
    response: [32]u8 = @splat(0),
    target_level: u8 = 0,
};

/// Recoverable DLM lifecycle transitions require validated silicon-specific
/// serial/SCI-boot authentication sequences on sacrificial hardware (`RA8FW-2467`).
/// Never fake success with zero MMIO writes: validate arguments, then return
/// `not_supported` until the hardware sequence is implemented and verified.
pub fn transitionRecoverableHw(hw_opt: ?*const DlmHw, target_state: u8, opt_in: bool) u16 {
    const hw = hw_opt orelse return null_ptr;
    if (hw.read32 == null or hw.write32 == null) return null_ptr;
    if (!opt_in) return not_supported;
    if (target_state != lifecycle_oem_auth and
        target_state != lifecycle_oem_locked and
        target_state != lifecycle_oem_open)
    {
        return invalid_arg;
    }
    return not_supported;
}

/// Factory debug-authentication challenge-response (`RA8FW-A-15` / `RA8FW-2467`).
/// Fails closed with `not_supported` until validated on sacrificial silicon.
pub fn authenticateDebugHw(hw_opt: ?*const DlmHw, req_opt: ?*const DebugAuthRequest, opt_in: bool) u16 {
    const hw = hw_opt orelse return null_ptr;
    if (hw.read32 == null or hw.write32 == null) return null_ptr;
    const req = req_opt orelse return null_ptr;
    if (!opt_in) return not_supported;
    if (req.target_level != al1_auth and req.target_level != al2_auth) return invalid_arg;
    return not_supported;
}

pub fn isDebuggerAttachedHw(hw_opt: ?*const DlmHw, out_opt: ?*bool) u16 {
    const hw = hw_opt orelse return null_ptr;
    const read32 = hw.read32 orelse return null_ptr;
    const out = out_opt orelse return null_ptr;
    out.* = (read32(hw.ctx, dbgstr_addr) & dbgstr_cdbgpwrupreq) != 0;
    return ok;
}

const std = @import("std");
const d = @This();

const MockCtx = struct {
    dlmmon: u32 = 0,
    dbgauth0: u32 = 0,
    dbgstr: u32 = 0,
    alctrl: u32 = 0,
    write_fault: bool = false,
};

fn mockRead32(ctx: ?*anyopaque, addr: usize) u32 {
    const m: *const MockCtx = @ptrCast(@alignCast(ctx.?));
    if (addr == d.dlmmon_addr) return m.dlmmon;
    if (addr == d.dbgauth0_addr) return m.dbgauth0;
    if (addr == d.dbgstr_addr) return m.dbgstr;
    if (addr == d.alctrl_addr) return m.alctrl;
    return 0;
}

fn mockWrite32(ctx: ?*anyopaque, addr: usize, val: u32) void {
    const m: *MockCtx = @ptrCast(@alignCast(ctx.?));
    if (addr == d.dbgauth0_addr and !m.write_fault) m.dbgauth0 = val;
}

test "dlm status decoding and null guards" {
    var ctx = MockCtx{
        .dlmmon = 0x2,
        .dbgauth0 = d.dbgauth0_all_enables,
        .dbgstr = d.dbgstr_cdbgpwrupreq,
        .alctrl = d.alctrl_al1 | (2 << d.alctrl_failcnt_shift),
    };
    const hw = d.DlmHw{ .read32 = mockRead32, .write32 = mockWrite32, .ctx = &ctx };
    var st = d.DlmStatus{};
    try std.testing.expectEqual(d.null_ptr, d.getStatusHw(null, &st));
    try std.testing.expectEqual(d.null_ptr, d.getStatusHw(&hw, null));
    try std.testing.expectEqual(d.ok, d.getStatusHw(&hw, &st));
    try std.testing.expectEqual(d.lifecycle_oem_auth, st.lifecycle);
    try std.testing.expectEqual(d.al1_auth, st.auth_level);
    try std.testing.expectEqual(@as(u8, 2), st.fail_count);
    try std.testing.expect(st.debugger_attached);
    try std.testing.expect(st.debug_ports_open);

    var attached = false;
    try std.testing.expectEqual(d.ok, d.isDebuggerAttachedHw(&hw, &attached));
    try std.testing.expect(attached);
}

test "dlm lockdown and transition opt-in vs fail-closed" {
    var ctx = MockCtx{ .dbgauth0 = d.dbgauth0_all_enables };
    const hw = d.DlmHw{ .read32 = mockRead32, .write32 = mockWrite32, .ctx = &ctx };
    try std.testing.expectEqual(d.not_supported, d.lockdownDebugPortsHw(&hw, false));
    try std.testing.expectEqual(d.not_supported, d.transitionRecoverableHw(&hw, d.lifecycle_oem_auth, false));
    try std.testing.expectEqual(d.ok, d.lockdownDebugPortsHw(&hw, true));
    try std.testing.expectEqual(@as(u32, 0), ctx.dbgauth0);

    ctx.dbgauth0 = 1;
    ctx.write_fault = true;
    try std.testing.expectEqual(d.fail, d.lockdownDebugPortsHw(&hw, true));
    try std.testing.expectEqual(d.invalid_arg, d.transitionRecoverableHw(&hw, d.lifecycle_oem_default, true));
    try std.testing.expectEqual(d.not_supported, d.transitionRecoverableHw(&hw, d.lifecycle_oem_locked, true));
    var auth_req = d.DebugAuthRequest{ .target_level = d.al1_auth };
    try std.testing.expectEqual(d.not_supported, d.authenticateDebugHw(&hw, &auth_req, false));
    try std.testing.expectEqual(d.not_supported, d.authenticateDebugHw(&hw, &auth_req, true));
    auth_req.target_level = 0xFF;
    try std.testing.expectEqual(d.invalid_arg, d.authenticateDebugHw(&hw, &auth_req, true));
}
